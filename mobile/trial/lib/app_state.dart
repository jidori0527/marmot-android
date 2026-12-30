// Yamabiko Android client — application state.
//
// One ChangeNotifier the whole UI listens to. It owns the node list (persisted
// with shared_preferences), the connection lifecycle (the VPN service starts
// the Go core in its adapter mode through the yamabiko_core plugin), the
// chnRoute rule book, and a poller that asks the running tunnel's in-process
// control plane (/status) for the stats that drive the run page's figures.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import 'config.dart';
import 'custom_rule_sets.dart';
import 'models.dart';
import 'theme.dart';
import 'update.dart';

/// One sample of the throughput curve the run page draws.
class SpeedPoint {
  final double t; // seconds since epoch
  final double downKbps;
  final double upKbps;
  const SpeedPoint(this.t, this.downKbps, this.upKbps);
}

/// One sample of the anti-loss counters, kept for the 60-second window.
class LossSample {
  final DateTime at;
  final int recovered;
  final int delivered;
  const LossSample(this.at, this.recovered, this.delivered);
}

/// How much [cur] adds on [prev]; a counter below the last reading is a new
/// client's counter (an exit move), so it starts from zero.
int _delta(int cur, int prev) => cur >= prev ? cur - prev : cur;

enum ConnState { stopped, starting, connected, error }

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState instance = AppState._();

  // ---- persisted user state ----
  List<NodeConfig> nodes = [];
  int activeIndex = 0;
  SplitMode split = SplitMode.rule;
  String themeMode = 'auto'; // auto | light | dark
  String palette = 'nozomi';
  bool ipLookup = true; // name the network behind addresses without a DNS name
  /// 省电模式是可选开关（默认关）：打开后会强制单路径/关 FEC/不跳端口并停
  /// 归属查询，会降速，所以正常默认保持满血。后台只停界面轮询，不停端口跳跃
  /// 这类主要功能，也不改数据面参数。
  bool batterySaver = false;

  // ---- 节点测速 (latency, ms, per node server) ----
  // Missing = not probed yet; null = the probe got no answer.
  final Map<String, int?> latency = {};
  final Set<String> _probing = {};

  /// Probes every saved node in parallel; results land in [latency].
  Future<void> probeLatencies() async {
    await Future.wait([for (final n in nodes) _probeLatency(n.server)]);
  }

  Future<void> _probeLatency(String server) async {
    if (server.isEmpty || _probing.contains(server)) return;
    _probing.add(server);
    final ms = await _rttMs(server);
    _probing.remove(server);
    if (latency[server] != ms) {
      latency[server] = ms;
      notifyListeners();
    }
  }

  /// TCP connect time to the node's host. The tunnel port is UDP only: a
  /// refused reset connect still costs one round trip — but on many paths
  /// that answer is filtered away, so sshd's port (same host, one round
  /// trip) is asked first and the tunnel port stands in when there is none.
  static Future<int?> _rttMs(String server) async {
    final i = server.lastIndexOf(':');
    final host = i > 0 ? server.substring(0, i) : server;
    final port = i > 0 ? int.tryParse(server.substring(i + 1)) ?? 15300 : 15300;
    final ssh = await _connectMs(host, 22);
    if (ssh != null) return ssh;
    return _connectMs(host, port);
  }

  static Future<int?> _connectMs(String host, int port) async {
    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 3),
      );
      sock.destroy();
      return sw.elapsedMilliseconds;
    } on SocketException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('refused') || m.contains('reset')) {
        return sw.elapsedMilliseconds;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ---- 节点测速 (throughput, Mbit/s, through the running tunnel) ----
  double? speedMbps;
  int speedTtfbMs = 0;
  bool speedTesting = false;
  String speedError = '';

  /// GET /speed: the core downloads 10 MiB through the tunnel and answers
  /// with the rate it saw. The app's own sockets are outside the VPN, so
  /// this is the only way to measure the tunnel from inside the app.
  Future<void> runSpeedTest() async {
    if (speedTesting) return;
    speedTesting = true;
    speedError = '';
    notifyListeners();
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/speed', '');
      final w = jsonDecode(raw);
      final status = w is Map ? (w['status'] as num?)?.toInt() ?? 0 : 0;
      final body = w is Map ? '${w['body'] ?? ''}' : '';
      Map<String, dynamic>? m;
      try {
        final d = jsonDecode(body);
        if (d is Map) m = d.cast<String, dynamic>();
      } catch (_) {}
      if (status == 200 && m != null && m['ok'] == true) {
        speedMbps = (m['mbps'] as num?)?.toDouble();
        speedTtfbMs = (m['ttfb_ms'] as num?)?.toInt() ?? 0;
      } else {
        final msg = m?['error'];
        speedError = msg == null || '$msg'.isEmpty
            ? '测速失败（${status == 0 ? '未连接' : status}）'
            : '测速失败：$msg';
      }
    } catch (e) {
      speedError = '测速失败：$e';
    } finally {
      speedTesting = false;
      notifyListeners();
    }
  }

  // ---- per-app routing ----
  String perAppMode = 'off'; // off | allow | block
  List<String> perApp = []; // package names (used by allow / block)

  // ---- 分流: name rules, lanes and the subscription ----
  List<NameRule> nameRules = [];
  late final CustomRuleSetStore customSets = CustomRuleSetStore(
    format: RuleFormat.clash,
    filesDir: YamabikoCore.filesDir,
    notify: notifyListeners,
    onChanged: () async {
      await _syncPackRules();
      if (isConnected) await restart();
    },
  );
  Map<String, String> lanes = {}; // lane name → node name
  String subUrl = '';
  List<String> subNodes = []; // the node names the subscription last gave
  String subUpdated = '';

  // ---- 分流: what the running tunnel reports ----
  NamesReport? namesReport; // GET /names: counters and recent decisions
  List<LaneView> lanesLive = const []; // the lanes of the last /status
  List<FlowRow> flows = const []; // GET /flows: the live connections
  bool watchFlows = false; // the 连接 view is on screen: poll the flows
  int _namesTick = 0;

  // ---- rule book ----
  String chnrouteDate = '';
  int chnrouteCount = 0;

  // ---- live connection state ----
  ConnState conn = ConnState.stopped;
  String lastError = '';
  String errorLogs = ''; // what the core logged while the last start failed
  String listening = ''; // e.g. "127.0.0.1:31980"
  String version = '';
  String logBuf = ''; // 诊断日志 accumulated from the core's ring
  String switchingTo = ''; // node name while a 正在切换 banner is up
  DateTime? connectedAt;
  final List<LossSample> lossHistory = []; // last 60s of loss counters

  // ---- metrics ----
  StatsSnapshot? stats;

  /// The default lane's transport as the core reports it: "udp" or "tcp"
  /// (the TCP/TLS stream transport = auto falls back to). Empty: unknown.
  String wireTransport = '';
  List<PathStat> paths = const []; // multi-path session paths (control /status)
  // The 流量 page's span: 1 (今日) / 7 (近一周) / 30 (近一月). A new span is
  // fetched at once while connected; each span keeps its last ledger, so
  // switching back shows what was already read.
  int trafficRangeDays = 1;
  final Map<int, TrafficSnapshot?> _trafficSpans = {};
  TrafficSnapshot? get traffic => _trafficSpans[trafficRangeDays];
  set traffic(TrafficSnapshot? s) => _trafficSpans[trafficRangeDays] = s;
  int _trafficTick = 0;
  double downKbps = 0;
  double upKbps = 0;
  final List<SpeedPoint> speedHistory = [];
  static const int _historyMax = 90; // ~3 minutes at a 2s poll

  Timer? _pollTimer;
  Timer? _hopTimer;
  List<String> _hopNames = const [];
  int _hopIndex = 0;
  bool _vpnExpected = false;
  int _lastBytesUp = 0;
  int _lastBytesDown = 0;
  // The run page's 累计 counters come from these totals rather than the
  // snapshot: an exit move (端口跳跃) builds a new client in the core and its
  // counters start from zero again (see MetricTotals).
  final MetricTotals totals = MetricTotals();
  int get totalBytesUp => totals.bytesUp;
  int get totalBytesDown => totals.bytesDown;
  int get totalDelivered => totals.delivered;
  int get totalRecovered => totals.recovered;
  DateTime? _lastSample;
  String? _lastActive; // the exit or node in use, from the status body
  bool _polling = false;

  // ---- app update ----
  UpdateInfo? updateAvailable; // a newer build than this one
  bool updateChecking = false;
  String updatePhase = ''; // '' | 'downloading' | 'ready'
  int updateGot = 0;
  int updateTotal = 0;
  String updateError = '';
  String updatePath = ''; // the downloaded package, when ready

  NodeConfig? get activeNode => (activeIndex >= 0 && activeIndex < nodes.length)
      ? nodes[activeIndex]
      : null;

  bool get isConnected => conn == ConnState.connected;
  bool get isBusy => conn == ConnState.starting;

  /// How long the current connection has been up.
  Duration get uptime => connectedAt == null
      ? Duration.zero
      : DateTime.now().difference(connectedAt!);

  // ---------------------------------------------------------------- lifecycle

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString('nodes');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List;
        nodes = list
            .map((e) => NodeConfig.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {
        nodes = <NodeConfig>[];
      }
    } else {
      nodes = <NodeConfig>[];
    }
    activeIndex = sp.getInt('active') ?? 0;
    if (activeIndex >= nodes.length) activeIndex = 0;
    split = (sp.getString('split') ?? 'rule') == 'global'
        ? SplitMode.global
        : SplitMode.rule;
    themeMode = sp.getString('theme') ?? 'auto';
    palette = sp.getString('palette') ?? 'nozomi';
    // 2.3.0 moved the default palette from Yamabiko green to Nozomi navy (the
    // ClashMetaForAndroid look). _persist writes the palette on every save, so
    // an install that never picked one has 'yamabiko' stored: treat it as
    // unpicked once, then remember we did.
    if (!(sp.getBool('paletteNozomi') ?? false)) {
      if (palette == 'yamabiko') palette = 'nozomi';
      await sp.setBool('paletteNozomi', true);
    }
    ipLookup = sp.getBool('ipLookup') ?? true;
    batterySaver = sp.getBool('batterySaver') ?? false;
    perAppMode = sp.getString('perAppMode') ?? 'off';
    perApp = sp.getStringList('perApp') ?? [];
    try {
      final rawRules = sp.getString('nameRules');
      if (rawRules != null && rawRules.isNotEmpty) {
        nameRules = (jsonDecode(rawRules) as List)
            .map(NameRule.fromJson)
            .whereType<NameRule>()
            .toList();
      }
    } catch (_) {
      nameRules = [];
    }
    // A list rule names a file in this app's private files: an install that
    // was cleared (or restored from a backup) has the rule but not the file,
    // and the core refuses the whole config. Drop such rules on load.
    nameRules = [
      for (final r in nameRules)
        if (!r.isList || File(r.value).existsSync()) r,
    ];
    try {
      final rawLanes = sp.getString('lanes');
      if (rawLanes != null && rawLanes.isNotEmpty) {
        final m = jsonDecode(rawLanes);
        if (m is Map) {
          lanes = m.map((k, v) => MapEntry('$k', '$v'));
        }
      }
    } catch (_) {
      lanes = {};
    }
    subUrl = sp.getString('subUrl') ?? '';
    subNodes = sp.getStringList('subNodes') ?? [];
    subUpdated = sp.getString('subUpdated') ?? '';
    rulesPackVersion = sp.getString('rulesPackVersion') ?? '';
    try {
      final c = jsonDecode(sp.getString('rulesPackCounts') ?? '{}');
      if (c is Map) {
        rulesPackCounts = c.map((k, v) => MapEntry('$k', (v as num).toInt()));
      }
    } catch (_) {}
    await _loadRuleBook();
    _autoRefreshRuleBook();
    await customSets.load();
    unawaited(customSets.autoRefresh());
    await _syncPackRules();
    _autoRefreshRulesPack();
    notifyListeners();
    try {
      version = await YamabikoCore.version();
    } catch (_) {
      version = '';
    }
    // A newer build, looked up quietly in the background (the state keeps the
    // last answer for a while: see checkUpdate).
    unawaited(checkUpdate());
    unawaited(_adoptRunningVpn());
  }

  /// The Quick Settings tile can start the VPN while Flutter is not running.
  /// When the UI opens, adopt that tunnel instead of showing "stopped".
  Future<void> _adoptRunningVpn() async {
    if (conn == ConnState.connected) return;
    try {
      if (!await YamabikoCore.vpnActive()) return;
      if (conn == ConnState.starting) return;
      _vpnExpected = true;
      conn = ConnState.connected;
      connectedAt = DateTime.now();
      _startPolling();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persist([SharedPreferences? sp]) async {
    sp ??= await SharedPreferences.getInstance();
    await sp.setString(
      'nodes',
      jsonEncode(nodes.map((n) => n.toJson()).toList()),
    );
    await sp.setInt('active', activeIndex);
    await sp.setString('split', split == SplitMode.global ? 'global' : 'rule');
    await sp.setString('theme', themeMode);
    await sp.setString('palette', palette);
    await sp.setBool('ipLookup', ipLookup);
    await sp.setBool('batterySaver', batterySaver);
    await sp.setString('perAppMode', perAppMode);
    await sp.setStringList('perApp', perApp);
    await sp.setString(
      'nameRules',
      jsonEncode(nameRules.map((r) => r.toJson()).toList()),
    );
    await sp.setString('lanes', jsonEncode(lanes));
    await sp.setString('subUrl', subUrl);
    await sp.setStringList('subNodes', subNodes);
    await sp.setString('subUpdated', subUpdated);
  }

  Future<void> start() async {
    final node = activeNode;
    if (node == null) return;
    if (conn == ConnState.starting || conn == ConnState.connected) return;
    conn = ConnState.starting;
    lastError = '';
    errorLogs = '';
    notifyListeners();
    // 端口跳跃: with a range the exit port is drawn at random from it, and a
    // timed-out attempt is tried once more with a fresh port — the path may
    // drop just the port that was tried.
    final tries = node.hopRange == null ? 1 : 2;
    try {
      var up = false;
      for (var i = 0; i < tries; i++) {
        final toml = buildConfig(
          node,
          split: split,
          ipLookup: ipLookup,
          batterySaver: batterySaver,
          nameRules: nameRules,
          lanes: lanes,
          nodes: nodes,
        );
        // The Quick Settings tile runs outside Flutter: keep the last config
        // where the native tile activity can read it.
        final spire = await SharedPreferences.getInstance();
        await spire.setString('tileToml', toml);
        await spire.setString(
          'tilePerAppMode',
          perAppMode == 'off' ? '' : perAppMode,
        );
        await spire.setString('tilePerAppJson', jsonEncode(perApp));
        // A failed attempt may have left the system VPN up: the service
        // raises the tunnel itself, so the old adapter must be down first.
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        try {
          up = await YamabikoCore.startVpn(
            toml,
            perAppMode: perAppMode == 'off' ? '' : perAppMode,
            perApp: perApp,
          );
          break;
        } catch (e) {
          final msg = _cleanError(e.toString());
          final timedOut = msg.contains('did not come up');
          if (!timedOut || i == tries - 1) rethrow;
        }
      }
      if (up) {
        _vpnExpected = true;
        conn = ConnState.connected;
        connectedAt = DateTime.now();
        final sp = await SharedPreferences.getInstance();
        await sp.setBool('tileAuthorized', true);
        _resetMetrics();
        _startPolling();
        _startHop(node);
      } else {
        _vpnExpected = false;
        conn = ConnState.error;
        lastError = '系统 VPN 未获授权（或另一 VPN 正在运行）—— 再点「连接」并在弹窗里允许';
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        try {
          errorLogs = await YamabikoCore.logs();
        } catch (_) {
          errorLogs = '';
        }
      }
    } catch (e) {
      _vpnExpected = false;
      _stopHop();
      conn = ConnState.error;
      lastError = _cleanError(e.toString());
      // Keep what the core logged up to the failure (handshake retries and
      // the reason it gave up): the error box opens it for reading back.
      try {
        errorLogs = await YamabikoCore.logs();
      } catch (_) {
        errorLogs = '';
      }
      try {
        await YamabikoCore.stopVpn();
      } catch (_) {}
    }
    switchingTo = '';
    notifyListeners();
  }

  Future<void> stop() async {
    _stopPolling();
    _stopHop();
    _vpnExpected = false;
    try {
      await YamabikoCore.stopVpn();
    } catch (_) {}
    _settleStopped();
    notifyListeners();
  }

  /// A tunnel lowered on purpose (the app's button or the notification's 断开
  /// action): everything back to what it was before connecting, no error kept.
  void _settleStopped() {
    conn = ConnState.stopped;
    connectedAt = null;
    lastError = '';
    errorLogs = '';
    listening = '';
    stats = null;
    paths = const [];
    lanesLive = const [];
    namesReport = null;
    flows = const [];
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
  }

  Future<void> restart() async {
    if (conn == ConnState.connected || conn == ConnState.starting) {
      await stop();
      await start();
    }
  }

  // ---------------------------------------------------------------- node edits

  Future<void> addNode(NodeConfig n) async {
    nodes.add(n);
    if (nodes.length == 1) activeIndex = 0;
    await _persist();
    notifyListeners();
  }

  Future<void> updateNode(int index, NodeConfig n) async {
    if (index < 0 || index >= nodes.length) return;
    nodes[index] = n;
    await _persist();
    notifyListeners();
    if (index == activeIndex && conn == ConnState.connected) restart();
  }

  Future<void> removeNode(int index) async {
    if (index < 0 || index >= nodes.length) return;
    nodes.removeAt(index);
    if (activeIndex >= nodes.length) {
      activeIndex = nodes.isEmpty ? 0 : nodes.length - 1;
    }
    await _persist();
    notifyListeners();
  }

  void setActive(int index) {
    if (index < 0 || index >= nodes.length || index == activeIndex) return;
    activeIndex = index;
    _persist();
    if (conn == ConnState.connected) {
      switchingTo = nodes[index].name;
      restart();
    }
    notifyListeners();
  }

  // ------------------------------------------------------------- preferences

  void setSplit(SplitMode mode) {
    if (mode == split) return;
    split = mode;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  // ------------------------------------------------------------- app update

  /// Looks for a newer build than this one. Without [manual] the last answer
  /// is kept six hours before the network is asked again.
  Future<void> checkUpdate({bool manual = false}) async {
    if (updateChecking) return;
    if (!manual) {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('updateCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < 6 * 3600 * 1000) return;
    }
    updateChecking = true;
    updateError = '';
    notifyListeners();
    try {
      final info = await fetchUpdateInfo();
      if (info == null) {
        updateError = '检查更新失败，请检查网络';
      } else {
        updateAvailable = compareVersions(info.version, kAppVersion) > 0
            ? info
            : null;
        if (updateAvailable == null) {
          updatePhase = '';
          updatePath = '';
        }
        final sp = await SharedPreferences.getInstance();
        await sp.setInt(
          'updateCheckedAt',
          DateTime.now().millisecondsSinceEpoch,
        );
      }
    } catch (_) {
      updateError = '检查更新失败，请检查网络';
    } finally {
      updateChecking = false;
      notifyListeners();
    }
  }

  /// Downloads the newer build's package for this device's ABI into the
  /// app's cache, checking its SHA-256, and leaves the path in [updatePath].
  Future<String> downloadUpdate() async {
    final info = updateAvailable;
    if (info == null) throw StateError('没有可用的更新');
    if (updatePhase == 'downloading') return updatePath;
    updatePhase = 'downloading';
    updateGot = 0;
    updateTotal = 0;
    updateError = '';
    notifyListeners();
    try {
      final abi = await YamabikoCore.abi();
      final path = await downloadUpdatePackage(
        info,
        abi,
        onProgress: (got, total) {
          updateGot = got;
          updateTotal = total;
          notifyListeners();
        },
      );
      updatePath = path;
      updatePhase = 'ready';
      notifyListeners();
      return path;
    } catch (e) {
      updatePhase = '';
      updateError = _cleanError(e.toString());
      notifyListeners();
      rethrow;
    }
  }

  /// Hands the downloaded package to the system installer. False when the
  /// system first has to be told that this app may install packages: that
  /// switch's screen was opened, and the answer is to tap 安装 again.
  Future<bool> installUpdate() async {
    if (updatePath.isEmpty) return false;
    if (!await YamabikoCore.canInstall()) {
      await YamabikoCore.openInstallSettings();
      return false;
    }
    return YamabikoCore.installApk(updatePath);
  }

  void setThemeMode(String v) {
    if (themeMode == v) return;
    themeMode = v;
    _persist();
    notifyListeners();
  }

  void setPalette(String v) {
    if (palette == v) return;
    palette = v;
    _persist();
    notifyListeners();
  }

  // ------------------------------------------------------------ per-app routing

  void setPerAppMode(String v) {
    if (perAppMode == v) return;
    perAppMode = v;
    _persist();
    notifyListeners();
  }

  void setPerApp(List<String> packages) {
    perApp = List<String>.from(packages);
    _persist();
    notifyListeners();
  }

  void setIpLookup(bool v) {
    if (ipLookup == v) return;
    ipLookup = v;
    _persist();
    notifyListeners();
  }

  /// 省电模式: one path, no FEC, no port hop, no ip-api lookups. Those cost a
  /// handshake every 30 s, keepalive trains on idle paths and a 25 ms FEC
  /// tick — what drains the battery while the screen is off.
  void setBatterySaver(bool v) {
    if (batterySaver == v) return;
    batterySaver = v;
    _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  // ------------------------------------------------------------- 分流: names

  /// Replaces the name rules; a running tunnel picks them up on a restart.
  Future<void> setNameRules(List<NameRule> rules) async {
    nameRules = rules;
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  // ---- 规则包（10 个域名列表，自动下载，每天检查更新） ----

  /// Where the pack and its manifest live.
  static const rulesPackBase = 'https://dl.1122275.xyz/rules';

  /// The manifest's version (its date) and how many entries its lists hold.
  String rulesPackVersion = '';
  Map<String, int> rulesPackCounts = const {};
  bool rulesPackBusy = false;

  int get rulesPackTotal => rulesPackCounts.values.fold(0, (a, b) => a + b);

  /// Fetches manifest.json, downloads the lists the phone does not have in
  /// that exact form (first run: all of them), then points the list rules
  /// at files/lists/*. Returns "" or why it failed.
  Future<String> refreshRulesPack() async {
    if (rulesPackBusy) return '正在更新中';
    rulesPackBusy = true;
    notifyListeners();
    try {
      final dir = await YamabikoCore.filesDir();
      if (dir.isEmpty) return '取不到应用目录';
      final folder = Directory('$dir/lists');
      await folder.create(recursive: true);
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15)
        ..userAgent = 'yamabiko';
      try {
        final mRaw = await _packFetch(client, '$rulesPackBase/manifest.json');
        final m = jsonDecode(utf8.decode(mRaw));
        if (m is! Map) return '规则包清单格式不对';
        final lists = m['lists'] is List ? m['lists'] as List : const [];
        final counts = <String, int>{};
        for (final e in lists) {
          if (e is! Map) continue;
          final file = '${e['file'] ?? ''}';
          final sha = '${e['sha256'] ?? ''}';
          if (file.isEmpty || sha.isEmpty) continue;
          counts[file] = (e['count'] as num?)?.toInt() ?? 0;
          final f = File('${folder.path}/$file');
          if (f.existsSync() && _shaOf(f) == sha) continue;
          try {
            final bytes = await _packFetch(client, '$rulesPackBase/$file');
            if (bytes.isEmpty) continue;
            if (sha256.convert(bytes).toString() != sha) continue;
            final tmp = File('${f.path}.tmp');
            await tmp.writeAsBytes(bytes, flush: true);
            await tmp.rename(f.path);
          } catch (_) {
            // One list failing keeps the old copy; next refresh picks it up.
          }
        }
        rulesPackVersion = '${m['version'] ?? ''}';
        if (counts.isNotEmpty) rulesPackCounts = counts;
        await _syncPackRules();
        final sp = await SharedPreferences.getInstance();
        await sp.setInt(
          'rulesPackCheckedAt',
          DateTime.now().millisecondsSinceEpoch,
        );
        await sp.setString('rulesPackVersion', rulesPackVersion);
        await sp.setString('rulesPackCounts', jsonEncode(rulesPackCounts));
        return '';
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      return _cleanError('$e');
    } finally {
      rulesPackBusy = false;
      notifyListeners();
    }
  }

  Future<List<int>> _packFetch(HttpClient c, String url) async {
    final req = await c
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 20));
    final resp = await req.close().timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      await resp.drain<void>();
      throw HttpException('HTTP ${resp.statusCode}');
    }
    final out = <int>[];
    await for (final chunk in resp.timeout(const Duration(seconds: 60))) {
      out.addAll(chunk);
    }
    return out;
  }

  static String _shaOf(File f) {
    try {
      return sha256.convert(f.readAsBytesSync()).toString();
    } catch (_) {
      return '';
    }
  }

  /// Makes the list rules match the pack: one `list,<path>,<verdict>` per
  /// list on disk, in [kRuleLists] order (later wins), keeping the
  /// hand-written rules as they are. Writes nothing when already right.
  Future<void> _syncPackRules() async {
    final dir = await YamabikoCore.filesDir();
    if (dir.isEmpty) return;
    final manual = [
      for (final r in nameRules)
        if (!r.isList) r,
    ];
    final want = <NameRule>[
      for (final l in kRuleLists)
        if (File('$dir/lists/${l.file}').existsSync())
          NameRule(NameRule.listKind, '$dir/lists/${l.file}', l.verdict),
    ];
    final custom = <NameRule>[
      for (final f in customSets.files)
        if (File(f.path).existsSync())
          NameRule(NameRule.listKind, f.path, f.verdict),
    ];
    final next = [...manual, ...want, ...custom];
    var same = next.length == nameRules.length;
    if (same) {
      for (var i = 0; i < next.length; i++) {
        final a = next[i], b = nameRules[i];
        if (a.kind != b.kind || a.value != b.value || a.verdict != b.verdict) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    await setNameRules(next);
  }

  /// The pack is checked at most once a day, quietly, when the app opens.
  Future<void> _autoRefreshRulesPack() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('rulesPackCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (last != 0 && now - last < const Duration(days: 1).inMilliseconds) {
        return;
      }
      await refreshRulesPack();
    } catch (_) {}
  }

  /// GET /names/try?name=N — which way a name would go and why.
  Future<(String, String)> tryName(String name) async {
    final raw = await YamabikoCore.tunnelControl(
      'GET',
      '/names/try?name=${Uri.encodeQueryComponent(name)}',
      '',
    );
    final w = jsonDecode(raw);
    if (w is Map && w['status'] == 200) {
      final m = jsonDecode('${w['body'] ?? ''}');
      if (m is Map) return ('${m['verdict'] ?? ''}', '${m['by'] ?? ''}');
    }
    throw StateError('查询失败');
  }

  // ------------------------------------------------------------ 分流: lanes

  /// Adds or replaces a lane; a running tunnel picks it up on a restart.
  Future<void> setLane(String lane, String node) async {
    lanes = {...lanes, lane: node};
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  Future<void> removeLane(String lane) async {
    if (!lanes.containsKey(lane)) return;
    lanes = {...lanes}..remove(lane);
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
  }

  /// POST /switch?exit=NODE&lane=LANE — moves one lane to another node while
  /// the tunnel runs (the new node is reached beside the one in use). Returns
  /// "" on success, else the reason. The lane's choice is kept either way.
  Future<String> moveLane(String lane, String node) async {
    final raw = await YamabikoCore.tunnelControl(
      'POST',
      '/switch?exit=${Uri.encodeQueryComponent(node)}&lane=${Uri.encodeQueryComponent(lane)}',
      '',
    );
    final w = jsonDecode(raw);
    final status = w is Map ? (w['status'] as num?)?.toInt() ?? 0 : 0;
    final body = w is Map ? '${w['body'] ?? ''}' : '';
    if (status != 200) {
      final msg = body.trim();
      return msg.isEmpty ? '切换失败（$status）' : msg;
    }
    final live = LaneView.listFromStatus(body);
    if (live.isNotEmpty) lanesLive = live;
    lanes = {...lanes, lane: node};
    await _persist();
    notifyListeners();
    return '';
  }

  // ------------------------------------------------------ 分流: subscription

  /// Fetches [url] (the saved one when empty), parses its tsubasa:// links
  /// and replaces the nodes the last subscription gave. Returns "" on
  /// success, else the reason.
  Future<String> updateSubscription([String? url]) async {
    final u = (url ?? subUrl).trim();
    if (u.isEmpty) return '订阅链接为空';
    final Uri uri;
    try {
      uri = Uri.parse(u);
    } catch (_) {
      return '订阅链接无效';
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return '订阅链接需要 http(s)://';
    }
    String text;
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 20));
        req.headers.set('User-Agent', 'yamabiko');
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.statusCode != 200) {
          return '订阅服务器返回 ${resp.statusCode}';
        }
        text = await resp
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 20));
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      return '订阅更新失败：${_cleanError('$e')}';
    }

    final parsed = parseSubscriptionText(text);
    if (parsed.isEmpty) return '订阅里没有 tsubasa:// 节点';

    final fresh = <NodeConfig>[];
    final seen = <String>{};
    for (final n in parsed) {
      if (seen.add(n.name)) fresh.add(n);
    }
    final oldNames = subNodes.toSet();
    nodes = [
      for (final n in nodes)
        if (!oldNames.contains(n.name)) n,
      ...fresh,
    ];
    if (nodes.length > 0 && activeIndex >= nodes.length) activeIndex = 0;
    subNodes = fresh.map((n) => n.name).toList();
    subUrl = u;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    subUpdated =
        '${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}:${two(now.minute)}';
    await _persist();
    notifyListeners();
    if (conn == ConnState.connected) restart();
    return '';
  }

  /// The nodes a subscription body holds: plain or base64-wrapped tsubasa://
  /// links, one per line; other lines are skipped.
  static List<NodeConfig> parseSubscriptionText(String text) {
    var body = text.trim();
    if (!body.contains('tsubasa://')) {
      try {
        final dec = utf8.decode(
          base64Decode(body.replaceAll(RegExp(r'\s+'), '')),
        );
        if (dec.contains('tsubasa://')) body = dec;
      } catch (_) {}
    }
    final out = <NodeConfig>[];
    for (final line in body.split(RegExp(r'\r?\n'))) {
      final t = line.trim();
      if (!t.startsWith('tsubasa://')) continue;
      final n = NodeConfig.fromLink(t);
      if (n != null) out.add(n);
    }
    return out;
  }

  // --------------------------------------------------------------- rule book

  Future<void> _loadRuleBook() async {
    try {
      final info = await YamabikoCore.chnrouteInfo(); // "date|count"
      final p = info.split('|');
      chnrouteDate = p.isNotEmpty ? p[0] : '';
      chnrouteCount = p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0;
    } catch (_) {
      chnrouteDate = '';
      chnrouteCount = 0;
    }
  }

  /// Fetch a fresh China IPv4 list from Loyalsoldier/geoip's cn.txt (the
  /// iOS client's source). Returns "" on success, else the reason it failed.
  Future<String> refreshRuleBook() async {
    try {
      await YamabikoCore.updateChnroute();
    } catch (e) {
      return _cleanError(e.toString());
    }
    await _loadRuleBook();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt('ruleCheckedAt', DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
    notifyListeners();
    return '';
  }

  /// The rule book refreshes itself every 7 days: when a launch finds the
  /// last successful fetch older than that, pull a new list quietly.
  Future<void> _autoRefreshRuleBook() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt('ruleCheckedAt') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (last != 0 && now - last < const Duration(days: 7).inMilliseconds) {
        return;
      }
      // A failed refresh stays silent and is retried on the next launch.
      await refreshRuleBook();
    } catch (_) {}
  }

  // ---------------------------------------------------------------- 端口跳跃

  /// Arm the hop timer: every hopInterval seconds the core is switched to the
  /// next exit of the spread through the control plane (relay.Client's
  /// SwitchTo is make-before-break: the TUN and routes never drop).
  void _startHop(NodeConfig node) {
    _stopHop();
    if (batterySaver) return;
    // With lanes the config lists the nodes themselves (the exits' spread is
    // not there to switch between), so there is nothing to hop over.
    if (lanes.isNotEmpty) return;
    _hopNames = hopExitNames(node);
    _hopIndex = 0;
    if (_hopNames.length < 2) return;
    final secs = node.hopInterval < 1 ? 1 : node.hopInterval;
    _hopTimer = Timer.periodic(Duration(seconds: secs), (_) => _hop());
  }

  void _stopHop() {
    _hopTimer?.cancel();
    _hopTimer = null;
    _hopNames = const [];
    _hopIndex = 0;
  }

  Future<void> _hop() async {
    if (_hopNames.length < 2) return;
    _hopIndex = (_hopIndex + 1) % _hopNames.length;
    final name = _hopNames[_hopIndex];
    try {
      await YamabikoCore.tunnelControl(
        'POST',
        '/switch?exit=${Uri.encodeQueryComponent(name)}',
        '',
      );
    } catch (_) {}
  }

  // ---------------------------------------------------------------- log book

  /// Pulls what the core logged since the last call into [logBuf], the
  /// buffer the 诊断日志 page shows.
  Future<String> pullLogs() async {
    try {
      final fresh = await YamabikoCore.logs();
      if (fresh.trim().isNotEmpty) {
        final joined = logBuf.isEmpty ? fresh : '$logBuf\n$fresh';
        final lines = joined.split('\n');
        logBuf = lines.length <= 500
            ? joined
            : lines.sublist(lines.length - 500).join('\n');
      }
    } catch (_) {}
    notifyListeners();
    return logBuf;
  }

  // ------------------------------------------------------------------ metrics

  bool _foreground = true;

  /// Told by the app's lifecycle when it leaves or returns to the screen.
  /// Only the Flutter-side polling stops off screen; the tunnel, port hopping
  /// and every data-plane path keep running at full speed in the background.
  void setForeground(bool v) {
    if (_foreground == v) return;
    _foreground = v;
    if (v) {
      if (conn == ConnState.connected) {
        _startPolling();
      } else {
        unawaited(_adoptRunningVpn());
      }
    } else {
      _stopPolling();
    }
  }

  void _startPolling() {
    _stopPolling();
    _polling = true;
    _pollTimer = Timer.periodic(
      _foreground ? const Duration(seconds: 1) : const Duration(seconds: 15),
      (_) => _poll(),
    );
    _poll(); // first sample immediately
  }

  void _stopPolling() {
    _polling = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  bool _pollBusy = false;

  /// One poll at a time: the control plane is in-process and a slow answer
  /// (the speed test holds it for up to thirty seconds) must not let the
  /// timer stack a second poll on top of the first.
  Future<void> _poll() async {
    if (_pollBusy) return;
    _pollBusy = true;
    try {
      await _pollOnce();
    } finally {
      _pollBusy = false;
    }
  }

  Future<void> _pollOnce() async {
    if (!_polling) return;
    // Detect the tunnel having ended on its own (the core's last path gone).
    try {
      final running = await YamabikoCore.tunnelRunning();
      if (!running) {
        var err = '';
        try {
          err = await YamabikoCore.lastError();
        } catch (_) {}
        // The notification's 断开 action lowers the tunnel without the app
        // knowing: take that as a stop by the user, not as a tunnel failure.
        var byUser = false;
        try {
          byUser = await YamabikoCore.takeUserStop();
        } catch (_) {}
        _stopPolling();
        _stopHop();
        _vpnExpected = false;
        try {
          await YamabikoCore.stopVpn();
        } catch (_) {}
        if (byUser) {
          _settleStopped();
          notifyListeners();
          return;
        }
        conn = ConnState.error;
        paths = const [];
        lastError = err.isNotEmpty ? _cleanError(err) : '连接已断开';
        notifyListeners();
        return;
      }
    } catch (_) {}

    // The system can take the VPN down under us (revoked, another VPN
    // raised): stop saying connected when the interface is gone.
    if (_vpnExpected) {
      try {
        final v = await YamabikoCore.vpnActive();
        if (!v) {
          // The notification's 断开 action also lands here, between the
          // adapter coming down and the core reporting it: a stop, not a fault.
          var byUser = false;
          try {
            byUser = await YamabikoCore.takeUserStop();
          } catch (_) {}
          _stopPolling();
          _stopHop();
          _vpnExpected = false;
          try {
            await YamabikoCore.stopVpn();
          } catch (_) {}
          if (byUser) {
            _settleStopped();
            notifyListeners();
            return;
          }
          conn = ConnState.error;
          paths = const [];
          lastError = '系统 VPN 已断开 —— 再点「连接」重试';
          notifyListeners();
          return;
        }
      } catch (_) {}
    }

    // The tunnel's control plane, in process (no port is open): the status
    // body carries both the stats and the per-path table (multi-path
    // sessions only).
    StatsSnapshot? s;
    String? activeNow;
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/status', '');
      if (raw.isNotEmpty) {
        final w = jsonDecode(raw);
        if (w is Map && w['status'] == 200) {
          final body = (w['body'] as String?) ?? '';
          paths = PathStat.listFromStatus(body);
          lanesLive = LaneView.listFromStatus(body);
          try {
            final m = jsonDecode(body);
            if (m is Map) {
              activeNow = m['active'] as String?;
              if (m['transport'] is String) {
                wireTransport = m['transport'] as String;
              }
              if (m['stats'] is Map) {
                s = StatsSnapshot.tryDecode(jsonEncode(m['stats']));
              }
            }
          } catch (_) {}
        }
      }
    } catch (_) {}

    // The day's ledger (hosts, hours, direct vs proxy) every fourth poll; a
    // multi-day span (7 / 30 days of detail) is heavier to build and to read,
    // so it refreshes every twentieth poll instead (a span is fetched at once
    // when it is chosen).
    _trafficTick++;
    final span = trafficRangeDays;
    if (traffic == null || _trafficTick % (span == 1 ? 4 : 20) == 0) {
      await _pollTraffic();
    }

    // The names desk (counters, recent decisions) every other poll, and the
    // live connections while the 连接 view is on screen.
    _namesTick++;
    if (namesReport == null || _namesTick % 2 == 0) {
      await _pollNames();
    }
    if (watchFlows) await _pollFlows();

    if (s == null) {
      notifyListeners();
      return;
    }

    final now = DateTime.now();
    // Fold the snapshot into the running totals. A counter below the last
    // reading is a fresh client in the core (an exit move through /switch),
    // whose value is what it has counted so far -- not a counter running
    // backwards. When the status names another exit than last time, the move
    // is plain: the snapshot is a new client's counters whatever their size.
    final moved =
        activeNow != null && _lastActive != null && activeNow != _lastActive;
    if (moved) {
      totals.startClient(s);
    } else {
      totals.fold(s);
    }
    _lastActive = activeNow ?? _lastActive;
    if (_lastSample != null) {
      final dt = now.difference(_lastSample!).inMilliseconds / 1000.0;
      if (dt > 0.2) {
        final dUp = _delta(s.bytesUp, _lastBytesUp).clamp(0, 1 << 40);
        final dDown = _delta(s.bytesDown, _lastBytesDown).clamp(0, 1 << 40);
        // smooth toward the new instant value rather than jumping
        final newUp = dUp * 8 / 1000 / dt;
        final newDown = dDown * 8 / 1000 / dt;
        upKbps = upKbps * 0.4 + newUp * 0.6;
        downKbps = downKbps * 0.4 + newDown * 0.6;
        speedHistory.add(
          SpeedPoint(now.millisecondsSinceEpoch / 1000, downKbps, upKbps),
        );
        if (speedHistory.length > _historyMax) {
          speedHistory.removeRange(0, speedHistory.length - _historyMax);
        }
      }
    }
    _lastBytesUp = s.bytesUp;
    _lastBytesDown = s.bytesDown;
    _lastSample = now;
    stats = s;
    lossHistory.add(LossSample(now, totalRecovered, totalDelivered));
    lossHistory.removeWhere(
      (e) => now.difference(e.at) > const Duration(seconds: 61),
    );
    notifyListeners();
  }

  Future<void> _pollNames() async {
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/names', '');
      if (raw.isEmpty) return;
      final w = jsonDecode(raw);
      if (w is Map && w['status'] == 200) {
        final rep = NamesReport.tryDecode('${w['body'] ?? ''}');
        if (rep != null) namesReport = rep;
      }
    } catch (_) {}
  }

  Future<void> _pollFlows() async {
    try {
      final raw = await YamabikoCore.tunnelControl('GET', '/flows', '');
      if (raw.isEmpty) return;
      final w = jsonDecode(raw);
      if (w is Map && w['status'] == 200) {
        flows = FlowRow.listFrom('${w['body'] ?? ''}');
      }
    } catch (_) {}
  }

  Future<void> _pollTraffic() async {
    final days = trafficRangeDays;
    try {
      final raw = await YamabikoCore.tunnelControl(
        'GET',
        days == 1 ? '/traffic' : '/traffic?days=$days',
        '',
      );
      if (raw.isEmpty) return;
      final w = jsonDecode(raw);
      if (w is Map && w['status'] == 200) {
        final snap = TrafficSnapshot.tryDecode((w['body'] as String?) ?? '');
        if (snap != null) {
          _trafficSpans[days] = snap;
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void setTrafficRangeDays(int v) {
    if (trafficRangeDays == v) return;
    trafficRangeDays = v;
    notifyListeners();
    if (conn == ConnState.connected) unawaited(_pollTraffic());
  }

  void _resetMetrics() {
    lossHistory.clear();
    _lastBytesUp = 0;
    _lastBytesDown = 0;
    totals.reset();
    _lastSample = null;
    _lastActive = null;
    downKbps = 0;
    upKbps = 0;
    speedHistory.clear();
  }

  String _cleanError(String e) {
    e = e.replaceAll(RegExp(r'^PlatformException[^:]*:\s*'), '');
    e = e.replaceAll(RegExp(r'\[yamabiko_core\]\s*'), '');
    e = e.trim();
    if (e.contains('UDP timed out') ||
        e.contains('no answer to the handshake')) {
      e = '$e\n提示：节点没有回应——节点的连接密钥可能已更换（重新导入节点链接），或当前网络不通 UDP。';
    }
    return e;
  }

  void dispose() {
    _stopPolling();
    super.dispose();
  }
}
