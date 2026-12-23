// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// yamabiko — Flutter control panel for the tsubasa client (yamabiko-core).
//
// A thin UI over yamabiko-core's local HTTP control API:
//   GET  /status              -> { active, exits[], stats{...} }
//   POST /switch?exit=NAME      -> seamless exit switch, returns new status
//   GET  /config/fields        -> structured config JSON (for the form)
//   POST /config/fields (json)  -> compose + persist TOML (password preserved)
//   GET  /config               -> raw TOML  | POST /config (toml) -> save raw
//   GET/POST/DELETE /socks/keys -> the keys of devices | GET /socks/qr -> PNG
// The core owns the TUN + routing (runs elevated); this app only drives it.
// Override the core address with --dart-define=YAMABIKO_CONTROL=http://host:port.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'core.dart';
import 'devicespage.dart';
import 'editing.dart';
import 'firststart.dart';
import 'flowspage.dart';
import 'l10n.dart';
import 'logs.dart';
import 'namespage.dart';
import 'rail.dart';
import 'settingspage.dart';
import 'theme.dart';
import 'windowbar.dart';

export 'settingspage.dart' show SettingsView;

const String _controlGiven = String.fromEnvironment('YAMABIKO_CONTROL');

/// Where the panel asks yamabiko: as YAMABIKO_CONTROL says, or as the
/// configuration it runs with does ([launcher]; without one, that beside the
/// panel).
String controlAddress([CoreLauncher? launcher]) => _controlGiven.isNotEmpty
    ? _controlGiven
    : (launcher ?? CoreLauncher.beside()).control() ?? 'http://127.0.0.1:9301';

bool get _desktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;
bool _desktopReady = false;

/// The window's controls, once the system title bar has been taken off: the
/// panel's top bar is then the title bar. Null where the system keeps its own.
WindowControls? appWindow;
final ValueNotifier<bool> _windowMaximized = ValueNotifier<bool>(false);

WindowControls _realWindow() => WindowControls(
      minimize: () => windowManager.minimize().ignore(),
      toggleMaximize: () async {
        if (await windowManager.isMaximized()) {
          await windowManager.unmaximize();
        } else {
          await windowManager.maximize();
        }
      },
      close: () => windowManager.close().ignore(),
      startDrag: () => windowManager.startDragging().ignore(),
      maximized: _windowMaximized,
    );

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLook();
  await loadLang();
  await loadPanelVersion();
  if (_desktop) {
    try {
      await windowManager.ensureInitialized();
      try {
        // No title bar of the system's: the bar across the top of the panel
        // moves the window and has its buttons. Windows and Linux; macOS
        // keeps its own, whose buttons sit on the other side.
        if (!Platform.isMacOS) {
          await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
          _windowMaximized.value = await windowManager.isMaximized();
          appWindow = _realWindow();
        }
      } catch (_) {/* the system's title bar stays */}
      try {
        launchAtStartup.setup(
            appName: 'yamabiko', appPath: Platform.resolvedExecutable);
      } catch (_) {/* startup integration is optional */}
      if (await _setupTray()) {
        await windowManager
            .setPreventClose(true); // close button -> hide to tray
        _desktopReady = true;
        // The tray's menu is the system's, outside the widget tree: it is
        // written again in the new language.
        lang.addListener(() => rebuildTrayMenu().ignore());
      }
    } catch (_) {
      /* run as a normal window if desktop integration is unavailable */
    }
  }
  runApp(const YamabikoApp());
}

// _setupTray installs the system-tray icon + menu (Show / Run at startup / Quit).
Future<bool> _setupTray() async {
  try {
    // A Mac's menu bar takes a picture, not an icon file.
    await trayManager
        .setIcon(Platform.isMacOS ? 'assets/mark.png' : 'assets/tray.ico');
    await trayManager.setToolTip('yamabiko');
    await rebuildTrayMenu();
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> rebuildTrayMenu() async {
  var startup = false;
  try {
    startup = await launchAtStartup.isEnabled();
  } catch (_) {}
  await trayManager.setContextMenu(Menu(items: [
    MenuItem(key: 'show', label: tr('Show')),
    MenuItem.separator(),
    // On a Mac starting with the system is the system's to set (Login
    // Items): the plugin's way needs code of its own in the runner.
    if (!Platform.isMacOS) ...[
      MenuItem.checkbox(
          key: 'startup', label: tr('Run at startup'), checked: startup),
      MenuItem.separator(),
    ],
    MenuItem(key: 'quit', label: tr('Quit')),
  ]));
}

class YamabikoApp extends StatelessWidget {
  /// The page the app opens on; the panel itself unless a test supplies one
  /// that talks to a core of its own.
  final Widget? home;
  const YamabikoApp({super.key, this.home});
  @override
  Widget build(BuildContext context) {
    // A new line colour or night service comes through the theme; a new
    // language through LangScope, which rebuilds everything under it.
    return LangScope(
      child: ValueListenableBuilder<Look>(
        valueListenable: look,
        builder: (context, l, _) => MaterialApp(
          title: 'yamabiko',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(l),
          home: home ?? HomeShell(window: appWindow),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// API client
// ---------------------------------------------------------------------------

class Api {
  final String base;

  /// Where it is asked, as a person would say it.
  final String address;
  final http.Client _client;
  Api(this.base, {http.Client? client, String? address})
      : _client = client ?? http.Client(),
        address = address ?? base.replaceFirst(RegExp(r'^https?://'), '');

  /// The core at [address]: `unix:PATH`, a socket file, or `http://ADDRESS`.
  factory Api.at(String address) {
    if (!address.startsWith('unix:')) return Api(address);
    final socket =
        InternetAddress(address.substring(5), type: InternetAddressType.unix);
    return Api('http://localhost',
        address: address,
        client: IOClient(HttpClient()
          ..connectionFactory =
              (uri, proxyHost, proxyPort) => Socket.startConnect(socket, 0)));
  }

  void close() => _client.close();

  Future<Status> status() async {
    final r = await _client
        .get(Uri.parse('$base/status'))
        .timeout(const Duration(seconds: 3));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    return Status.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// Moves to [name], an exit or a node, without a restart: the core reaches
  /// it beside the one in use and moves only once it answers (up to 20 s).
  Future<Status> switchExit(String name) async {
    final r = await _client
        .post(Uri.parse('$base/switch?exit=${Uri.encodeQueryComponent(name)}'))
        .timeout(const Duration(seconds: 35));
    if (r.statusCode == 202) throw RestartNeeded(r.body.trim());
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return Status.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// Sets [lane] to the node [exit], without a restart: its new connections
  /// go there once the node answers, and nothing changes if it does not.
  Future<Status> switchLane(String lane, String exit) async {
    final r = await _client
        .post(Uri.parse('$base/switch?exit=${Uri.encodeQueryComponent(exit)}'
            '&lane=${Uri.encodeQueryComponent(lane)}'))
        .timeout(const Duration(seconds: 35));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return Status.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// Records [name], a node in the configuration that the running yamabiko
  /// cannot move to, as the one it starts on. Returns what the core said.
  Future<String> startOn(String name) async {
    final r = await _client
        .post(Uri.parse('$base/switch?exit=${Uri.encodeQueryComponent(name)}'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 202) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return r.body.trim();
  }

  Future<Map<String, dynamic>> getFields() async {
    final r = await _client
        .get(Uri.parse('$base/config/fields'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode} ${r.body}';
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<String> saveFields(Map<String, dynamic> f) async {
    final r = await _client
        .post(Uri.parse('$base/config/fields'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode(f))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return r.body.trim();
  }

  Future<String> getRaw() async {
    final r = await _client
        .get(Uri.parse('$base/config'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    return r.body;
  }

  Future<String> saveRaw(String toml) async {
    final r = await _client
        .post(Uri.parse('$base/config'),
            headers: {'Content-Type': 'text/plain'}, body: toml)
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return r.body.trim();
  }

  Future<String> importSubscription(String url) async {
    final r = await _client
        .post(Uri.parse(
            '$base/subscription?url=${Uri.encodeQueryComponent(url)}'))
        .timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return r.body.trim();
  }

  /// What is under way (GET /flows).
  Future<FlowPage> flows() async {
    final r = await _client
        .get(Uri.parse('$base/flows'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    return FlowPage.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// Closes the connections to [name] and to what is under it, so that who had
  /// them opens others.
  Future<void> cutFlows(String name) async {
    final r = await _client
        .post(
            Uri.parse('$base/flows/cut?name=${Uri.encodeQueryComponent(name)}'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode} ${r.body}';
  }

  Future<List<dynamic>> connections() async {
    final r = await _client
        .get(Uri.parse('$base/connections'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    return (jsonDecode(r.body) as List?) ?? const [];
  }

  /// Asks yamabiko to stop, as an interrupt would; it puts the routes back
  /// and exits.
  Future<void> quit() async {
    final r = await _client
        .post(Uri.parse('$base/quit'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
  }

  /// Whether yamabiko, a service of Windows, starts with it.
  Future<void> startWithSystem(bool yes) async {
    final r = await _client
        .post(Uri.parse('$base/service?auto=${yes ? 1 : 0}'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
  }

  /// Which way names have been going, and why (GET /names).
  Future<NamesReport> names() async {
    final r = await _client
        .get(Uri.parse('$base/names'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    return NamesReport.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// Which way a name would go, asking nobody (GET /names/try).
  Future<(String, String)> tryName(String name) async {
    final r = await _client
        .get(
            Uri.parse('$base/names/try?name=${Uri.encodeQueryComponent(name)}'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    return ('${j['verdict'] ?? ''}', '${j['by'] ?? ''}');
  }

  /// The lines yamabiko logged after the one numbered [after].
  Future<LogPage> logs(int after) async {
    final r = await _client
        .get(Uri.parse('$base/logs?after=$after'))
        .timeout(const Duration(seconds: 5));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    return LogPage.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// The keys devices give at the SOCKS5 entry (GET /socks/keys); with a
  /// [method] of POST or DELETE, after making or revoking the key [name].
  Future<DeviceKeys> socksKeys([String method = 'GET', String? name]) async {
    final uri = Uri.parse(name == null
        ? '$base/socks/keys'
        : '$base/socks/keys?name=${Uri.encodeQueryComponent(name)}');
    final r = await (switch (method) {
      'POST' => _client.post(uri),
      'DELETE' => _client.delete(uri),
      _ => _client.get(uri),
    })
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return DeviceKeys.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
  }

  /// The [link]-th link of the key [name] as a QR code, a PNG (GET /socks/qr).
  Future<Uint8List> socksQr(String name, int link) async {
    final r = await _client
        .get(Uri.parse(
            '$base/socks/qr?name=${Uri.encodeQueryComponent(name)}&i=$link'))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) {
      throw r.body.trim().isEmpty ? 'HTTP ${r.statusCode}' : r.body.trim();
    }
    return r.bodyBytes;
  }

  Future<List<dynamic>> testNodes() async {
    final r = await _client
        .get(Uri.parse('$base/nodes'))
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode} ${r.body}';
    return (jsonDecode(r.body) as List?) ?? const [];
  }
}

/// A core too old to move between nodes without a restart said so.
class RestartNeeded implements Exception {
  final String note;
  RestartNeeded(this.note);
}

/// The panel's own version, or empty when it could not be read.
String panelVersion = '';

/// Reads [panelVersion] from pubspec.yaml, an asset of the panel's: a release
/// 300.04 is 300.4.0 there.
Future<void> loadPanelVersion() async {
  try {
    final m = RegExp(r'^version: (\d+)\.(\d+)', multiLine: true)
        .firstMatch(await rootBundle.loadString('pubspec.yaml'));
    if (m != null) panelVersion = '${m[1]}.${m[2]!.padLeft(2, '0')}';
  } catch (_) {/* the panel does without */}
}

class Status {
  final String active;

  /// The version of the yamabiko that answered.
  final String version;
  final List<String> exits;
  final Map<String, dynamic> stats;
  final List<dynamic> hops;
  final List<Track> tracks; // the session's paths, when it has more than one

  /// Exits or nodes moved from whose connections are finishing there.
  final Map<String, int> finishing;

  /// What the move that answered with this status did (POST /switch).
  final Map<String, dynamic>? moved;

  /// The server that is to answer before anything goes through the tunnel,
  /// and what came of the last try; null once one has.
  final (String name, String problem)? waiting;

  /// Whether yamabiko starts with Windows, where it is a service of it.
  final bool? withSystem;

  /// The lanes of the configuration, each set to a node of its own.
  final List<Lane> lanes;

  /// The servers a client runs for, the one in use first, each with its
  /// session's paths. A core that reports none has the one in use and
  /// [tracks].
  final List<ServerRun> servers;
  Status(this.active, this.exits, this.stats, this.hops,
      [this.tracks = const [],
      this.finishing = const {},
      this.moved,
      this.lanes = const [],
      List<ServerRun>? servers,
      this.version = '',
      this.waiting,
      this.withSystem,
      int? score])
      : servers = servers ??
            [
              if (tracks.isNotEmpty)
                ServerRun(
                    name: exitParts(active).$1,
                    inUse: true,
                    rttMs: _i(stats['min_rtt_ms']),
                    score: score,
                    tracks: tracks)
            ];

  /// Whether the board of tracks says more than the rest of the page: more
  /// than one server, a server with more than one track, or a score.
  bool get timetabled =>
      servers.length > 1 ||
      servers.any((s) => s.tracks.length > 1 || s.score != null);

  /// The application's bytes through the tunnel since the core started.
  int get bytesUp => _i(stats['bytes_up']);
  int get bytesDown => _i(stats['bytes_down']);

  /// The session has moved to its post-quantum keys.
  bool get secured => stats['secured'] == true;

  factory Status.fromJson(Map<String, dynamic> j) {
    final stats = (j['stats'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    return Status(
      (j['active'] as String?) ?? '',
      ((j['exits'] as List?) ?? const []).map((e) => e.toString()).toList(),
      stats,
      (stats['hops'] as List?) ?? const [],
      ((j['paths'] as List?) ?? const [])
          .map((e) => Track.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      {
        for (final f in ((j['finishing'] as List?) ?? const []))
          if (f is Map && f['name'] is String)
            f['name'] as String: (f['connections'] as num?)?.toInt() ?? 0,
      },
      (j['moved'] as Map?)?.cast<String, dynamic>(),
      ((j['lanes'] as List?) ?? const [])
          .map((e) => Lane.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
      j['servers'] is List
          ? (j['servers'] as List)
              .map(
                  (e) => ServerRun.fromJson((e as Map).cast<String, dynamic>()))
              .toList()
          : null,
      (j['version'] as String?) ?? '',
      switch (j['waiting']) {
        {'name': final String name} && final Map m => (
            name,
            '${m['problem'] ?? ''}'
          ),
        _ => null,
      },
      switch (j['service']) { {'auto': final bool auto} => auto, _ => null },
      (j['score'] as num?)?.toInt(),
    );
  }
}

/// A time the core wrote (RFC 3339) as this machine's date and time of day, or
/// "never" when there is none to read.
String whenText(String rfc3339) {
  final t = DateTime.tryParse(rfc3339)?.toLocal();
  if (t == null) return tr('never');
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;
int _i(dynamic v) => (v as num?)?.toInt() ?? 0;

// ---------------------------------------------------------------------------
// Shell with navigation
// ---------------------------------------------------------------------------

class HomeShell extends StatefulWidget {
  /// The core to talk to; the one at [controlBase] unless a test supplies its own.
  final Api? api;

  /// The clock rates are measured by; a test supplies one it can move.
  final DateTime Function() now;

  /// yamabiko itself, when it is installed beside the panel and can be started
  /// from here. Looked for at start unless a test supplies its own.
  final CoreLauncher? launcher;
  final bool findLauncher;

  /// The window's controls when the panel's top bar is its title bar; null
  /// when the system draws one.
  final WindowControls? window;
  const HomeShell(
      {super.key,
      this.api,
      this.now = DateTime.now,
      this.launcher,
      this.findLauncher = true,
      this.window});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with TrayListener, WindowListener {
  late Api _api = widget.api ?? Api.at(controlAddress(_launcher));
  int _index = 0;

  /// The pages whose changes wait for a save, by their place among the tabs.
  final _editing = {
    for (final i in [1, 2, 6]) i: GlobalKey<Editing>()
  };
  Status? _status;
  String? _error;
  bool _switching = false;
  String? _pending; // exit we are switching TO (drives the chip spinner)
  String? _laneBusy; // the lane being set to another node
  Timer? _timer;
  bool _polling = false;
  // What the last check of every exit found, by exit as the core names it.
  Map<String, NodeCheck> _checks = const {};
  // The names it checked, in the configuration's order: with nodes, more of
  // them than the one exit yamabiko is running on.
  List<String> _checked = const [];
  bool _checking = false;
  DateTime? _checkedAt;
  // The rates between the last two polls, in bytes a second.
  double? _rateUp, _rateDown;
  DateTime? _polledAt;
  // The rates of the last two minutes, (down, up), for the chart.
  final List<(double, double)> _history = [];
  static const _historyLength = 120;
  final Map<String, List<double>> _carried = {};
  int _misses = 0; // polls in a row that got no answer
  late CoreLauncher? _launcher =
      widget.launcher ?? (widget.findLauncher ? CoreLauncher.find() : null);
  // The version of the yamabiko beside the panel, where a service runs.
  String _beside = '';
  // Start it with Windows, says the board that offers to start it.
  bool _withSystem = false;
  bool _starting = false;
  bool _stopping = false;
  // yamabiko was stopped from here: the board says that, not that it failed.
  bool _stoppedHere = false;
  // Settings were saved that yamabiko reads only when it starts.
  bool _restartDue = false;

  /// Stops yamabiko and waits for it to be gone. True when it is.
  Future<bool> _stopCore() async {
    if (_stopping) return false;
    setState(() => _stopping = true);
    var gone = false;
    try {
      await _api.quit();
      for (var i = 0; i < 25 && mounted && !gone; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        try {
          await _api.status();
        } catch (_) {
          gone = true;
        }
      }
      if (!gone && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('yamabiko was asked to stop and still answers'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                tr('yamabiko could not be stopped: {error}', {'error': e}))));
      }
    }
    if (mounted) {
      setState(() {
        _stopping = false;
        if (gone) {
          _forget();
          _stoppedHere = true;
          _restartDue = false;
        }
      });
    }
    return gone;
  }

  /// Stops yamabiko and starts it again, which is how it takes new settings.
  Future<void> _restartCore() async {
    if (_launcher == null) return;
    if (!await _stopCore()) return;
    // Let the old one finish closing its adapter and ports.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _startCore();
  }

  /// Drops what was known of a core that is gone.
  void _forget() {
    _status = null;
    _rateUp = _rateDown = null;
    _polledAt = null;
    _history.clear();
    _carried.clear();
    _checks = const {};
    _checked = const [];
    _checkedAt = null;
  }

  /// Starts yamabiko and gives it a few seconds to come up before saying so.
  Future<void> _startCore() => _withSystem
      ? _install()
      : _start((l) async {
          await l.start();
          return l;
        });

  /// Makes yamabiko a service of Windows, with the configuration it has now,
  /// and starts it; one that is a service is brought up to the yamabiko
  /// beside the panel.
  Future<void> _install() =>
      _start((l) => l.install(from: l.service ? null : l.config));

  /// Does [how], which starts yamabiko one way or another, says so if it does
  /// not come about, and gives yamabiko a few seconds to answer.
  Future<void> _start(Future<CoreLauncher?> Function(CoreLauncher) how,
      {bool say = true}) async {
    final launcher = _launcher;
    if (launcher == null || _starting) return;
    setState(() => _starting = true);
    Object? failed;
    try {
      _runBy(await how(launcher));
    } catch (e) {
      failed = e;
      // A first start may have got as far as the configuration.
      if (widget.findLauncher) _runBy(CoreLauncher.find());
      if (mounted && (say || !(_launcher?.first ?? false))) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                tr('yamabiko could not be started: {error}', {'error': e}))));
      }
    }
    for (var i = 0;
        i < 12 && mounted && _status == null && failed == null;
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await _poll();
    }
    if (mounted) setState(() => _starting = false);
    if (failed != null && !say) throw failed;
  }

  /// yamabiko is started by [launcher] from now on, and may answer elsewhere.
  void _runBy(CoreLauncher? launcher) {
    if (!mounted) return;
    setState(() {
      _launcher = launcher;
      _withSystem = false;
      if (widget.api == null) {
        _api.close();
        _api = Api.at(controlAddress(launcher));
      }
    });
    _askVersion();
  }

  Future<void> _askVersion() async {
    if (!(_launcher?.service ?? false)) return;
    final v = await _launcher!.version();
    if (mounted) setState(() => _beside = v);
  }

  /// Whether yamabiko starts with Windows: a service of it is told, and one
  /// that is none is made one.
  Future<void> _startWithSystem(bool yes) async {
    if (!_launcher!.service) return _install();
    try {
      await _api.startWithSystem(yes);
      await _poll();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _removeService() async {
    try {
      final l = await _launcher!.remove();
      _runBy(l);
      if (mounted) setState(() => _stoppedHere = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (_desktopReady) {
      trayManager.addListener(this);
      windowManager.addListener(this);
    }
    _poll().then((_) => _checkExits());
    _askVersion();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  /// Asks the core to try every exit once: a handshake each, so this is done
  /// when the panel opens and when asked, not on a timer.
  Future<void> _checkExits() async {
    if (_checking || _status == null) return;
    setState(() => _checking = true);
    try {
      final res = await _api.testNodes();
      final checks = <String, NodeCheck>{};
      final names = <String>[];
      for (final e in res) {
        final c = NodeCheck.fromJson((e as Map).cast<String, dynamic>());
        checks[c.name] = c;
        checks[c.server] = c;
        if (c.name.isNotEmpty) names.add(c.name);
      }
      if (mounted) {
        setState(() {
          _checked = names;
          _checks = checks;
          _checkedAt = DateTime.now();
        });
      }
    } catch (_) {
      /* the board keeps its last marks */
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  void dispose() {
    if (_desktopReady) {
      trayManager.removeListener(this);
      windowManager.removeListener(this);
    }
    _timer?.cancel();
    if (widget.api == null) _api.close();
    super.dispose();
  }

  // --- system tray / window-to-tray ---
  @override
  void onWindowMaximize() => _windowMaximized.value = true;

  @override
  void onWindowUnmaximize() => _windowMaximized.value = false;

  @override
  void onWindowClose() async {
    await windowManager.hide(); // minimise to tray instead of quitting
  }

  @override
  void onTrayIconMouseDown() {
    windowManager.show();
    windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem item) async {
    switch (item.key) {
      case 'show':
        await windowManager.show();
        await windowManager.focus();
        break;
      case 'startup':
        try {
          if (await launchAtStartup.isEnabled()) {
            await launchAtStartup.disable();
          } else {
            await launchAtStartup.enable();
          }
        } catch (_) {}
        await rebuildTrayMenu();
        break;
      case 'quit':
        await windowManager.setPreventClose(false);
        await windowManager.close();
        break;
    }
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final s = await _api.status();
      final now = widget.now();
      if (mounted) {
        setState(() {
          final prev = _status;
          final secs = _polledAt == null
              ? 0.0
              : now.difference(_polledAt!).inMicroseconds / 1e6;
          // A core that was restarted counts from nothing again: no rate then,
          // rather than a negative one.
          if (prev != null &&
              secs > 0.2 &&
              s.bytesUp >= prev.bytesUp &&
              s.bytesDown >= prev.bytesDown) {
            _rateUp = (s.bytesUp - prev.bytesUp) / secs;
            _rateDown = (s.bytesDown - prev.bytesDown) / secs;
            _history.add((_rateDown!, _rateUp!));
            if (_history.length > _historyLength) _history.removeAt(0);
          } else {
            _rateUp = _rateDown = null;
          }
          if (prev != null && secs > 0.2) {
            final before = {
              for (final r in prev.servers)
                for (final t in r.tracks) r.keyOf(t): t
            };
            final keys = {
              for (final r in s.servers)
                for (final t in r.tracks) r.keyOf(t)
            };
            _carried.removeWhere((key, _) => !keys.contains(key));
            for (final r in s.servers) {
              for (final t in r.tracks) {
                // A session made anew counts from nothing: what it has
                // counted is then what it carried since.
                final b = before[r.keyOf(t)];
                final now = t.sent + t.received;
                final was = b == null ? now : b.sent + b.received;
                final samples = _carried.putIfAbsent(r.keyOf(t), () => []);
                samples.add((now >= was ? now - was : now) / secs);
                if (samples.length > _historyLength) samples.removeAt(0);
              }
            }
          }
          _polledAt = now;
          _status = s;
          _error = null;
          _misses = 0;
          _stoppedHere = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          // One missed answer is a hiccup; three in a row and the figures on
          // the board are no longer anyone's: take them down.
          if (++_misses >= 3 && _status != null) _forget();
        });
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _switchTo(String name) async {
    if (_switching || name == _status?.active) return;
    setState(() {
      _switching = true;
      _pending = name;
    });
    try {
      final s = await _api.switchExit(name);
      if (mounted) {
        setState(() => _status = s);
        final m = s.moved;
        if (m != null && m['already'] != true) {
          final took = ((m['took_ms'] as num?) ?? 0) / 1000;
          final carried = (m['carried'] as num?)?.toInt() ?? 0;
          final from = exitParts('${m['from'] ?? ''}').$1;
          final to = exitParts(name).$1;
          final args = {
            'name': to,
            'secs': took.toStringAsFixed(1),
            'from': from,
            'n': carried
          };
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              behavior: SnackBarBehavior.floating,
              content: Text(switch (carried) {
                0 => tr('Now at {name}, in {secs} s.', args),
                1 => tr(
                    'Now at {name}, in {secs} s. A connection under way '
                    'finishes at {from}.',
                    args),
                _ => tr(
                    'Now at {name}, in {secs} s. {n} connections under way '
                    'finish at {from}.',
                    args),
              })));
        }
      }
    } on RestartNeeded {
      // An older core moves between nodes only when it starts.
      if (mounted) await _startOn(name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('$e'.startsWith('could not reach')
                ? tr('Could not reach {name}: nothing changed.',
                    {'name': exitParts(name).$1})
                : tr('The move failed: {error}', {'error': e}))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _switching = false;
          _pending = null;
        });
      }
    }
  }

  /// Sets a lane to another node.
  Future<void> _setLane(String lane, String exit) async {
    if (_laneBusy != null) return;
    setState(() => _laneBusy = lane);
    try {
      final s = await _api.switchLane(lane, exit);
      if (mounted) {
        setState(() => _status = s);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(tr('Lane {lane} is now at {name}.',
                {'lane': lane, 'name': exit}))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('$e'.startsWith('could not reach')
                ? tr('Could not reach {name}: nothing changed.', {'name': exit})
                : tr('The move failed: {error}', {'error': e}))));
      }
    } finally {
      if (mounted) setState(() => _laneBusy = null);
    }
  }

  /// Moves to a node the running yamabiko cannot switch to: nodes each have
  /// their own password and transport, so this is recorded and takes a restart.
  Future<void> _startOn(String name) async {
    final canRestart = _launcher != null;
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Move to {name}', {'name': name})),
        content: SizedBox(
          width: 400,
          child: Text(canRestart
              ? tr('yamabiko restarts to move between nodes. The tunnel is '
                  'down for a few seconds while it does.')
              : tr(
                  'yamabiko moves between nodes when it starts. This records '
                  '{name} as the node to start on; restart yamabiko to move.',
                  {'name': name})),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(canRestart
                  ? tr('Restart on {name}', {'name': name})
                  : tr('Record'))),
        ],
      ),
    );
    if (go != true || !mounted) return;
    try {
      await _api.startOn(name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(tr('could not move: {error}', {'error': e}))));
      }
      return;
    }
    if (canRestart) {
      await _restartCore();
    } else if (mounted) {
      setState(() => _restartDue = true);
    }
  }

  void _pickLook() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Line colour')),
        content: ValueListenableBuilder<Look>(
          valueListenable: look,
          builder: (c, cur, _) => SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < kLines.length; i++)
                    _LineChoice(
                        line: kLines[i],
                        selected: i == cur.line,
                        onTap: () => saveLook(Look(i, cur.night))),
                ],
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(tr('Night service')),
                subtitle: Text(tr('dark boards')),
                value: cur.night,
                onChanged: (v) => saveLook(Look(cur.line, v)),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Close'))),
        ],
      ),
    );
  }

  Widget _page(int i) => switch (i) {
        _ when _status == null && (_launcher?.first ?? false) => FirstStart(
            canStartWithSystem: _launcher!.canBeService,
            home: _launcher!.home,
            begin: (pasted, home, withSystem) => _start(
                (l) => l.begin(pasted, home: home, withSystem: withSystem),
                say: false)),
        0 => DashboardView(
            status: _status,
            error: _error,
            address: _api.address,
            switching: _switching,
            pending: _pending,
            onSwitch: _switchTo,
            onLane: _setLane,
            laneBusy: _laneBusy,
            onRetry: _poll,
            checks: _checks,
            checking: _checking,
            checkedAt: _checkedAt,
            onCheck: _checkExits,
            checked: _checked,
            onStartOn: _stopping || _starting ? null : _startOn,
            rateUp: _rateUp,
            rateDown: _rateDown,
            history: List.of(_history),
            carried: {
              for (final e in _carried.entries) e.key: List.of(e.value)
            },
            onStart: _launcher == null ? null : _startCore,
            withSystem: _withSystem,
            onWithSystem: (_launcher?.canBeService ?? false)
                ? (v) => setState(() => _withSystem = v)
                : null,
            starting: _starting,
            stoppedHere: _stoppedHere,
          ),
        1 => AppsView(key: _editing[i], api: _api, onSaved: _saved),
        2 => NamesView(
            key: _editing[i],
            report: _api.names,
            tryName: _api.tryName,
            getFields: _api.getFields,
            saveFields: _api.saveFields,
            onSaved: _saved),
        3 => FlowsView(
            read: _api.flows,
            cut: _api.cutFlows,
            sorted: () async => (await _api.names()).enabled,
            tryName: _api.tryName,
            getFields: _api.getFields,
            saveFields: _api.saveFields),
        4 => LogsView(read: _api.logs, onDisk: _launcher?.lastLines),
        5 => DevicesView(
            load: _api.socksKeys,
            add: (name) => _api.socksKeys('POST', name),
            revoke: (name) => _api.socksKeys('DELETE', name),
            qr: _api.socksQr),
        _ => SettingsView(
            key: _editing[i],
            api: _api,
            service: _status?.withSystem != null,
            onSaved: _saved),
      };

  @override
  Widget build(BuildContext context) {
    final connected = _status != null && _error == null;
    // Until there is a configuration there is one thing to do.
    final first = _status == null && (_launcher?.first ?? false);
    // A page with changes not saved stays, as it is, behind the one shown.
    final kept = [
      for (final MapEntry(key: i, value: page) in _editing.entries)
        if (i != _index && (page.currentState?.edited ?? false)) i
    ];
    final tabs = [
      (Icons.train_outlined, tr('Service')),
      (Icons.alt_route, tr('Apps')),
      (Icons.dns_outlined, tr('Names')),
      (Icons.lan_outlined, tr('Connections')),
      (Icons.receipt_long_outlined, tr('Log')),
      (Icons.devices_other_outlined, tr('Devices')),
      (Icons.tune, tr('Settings')),
    ];
    final window = widget.window;
    // Two groups with the bar's free space between them: where to go, and
    // what the core and the panel are set to. The tabs scroll sideways in a
    // window too narrow for them all.
    final bar = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            // The logo: its lettering is dark, so night service has a copy
            // with the lettering light. It takes no clicks: the window is
            // moved by it as by the empty bar around it.
            Stack(children: [
              IgnorePointer(
                child: Image.asset(
                    context.isNight
                        ? 'assets/logo-night.png'
                        : 'assets/logo.png',
                    key: const ValueKey('logo'),
                    width: 105,
                    height: 64,
                    filterQuality: FilterQuality.medium,
                    semanticLabel: 'yamabiko'),
              ),
              // The version after the name, as a train's number is.
              Positioned(
                right: 1,
                bottom: 8,
                child: TrainNumber(
                    core: connected ? _status!.version : '',
                    panel: panelVersion),
              ),
            ]),
            const SizedBox(width: 28),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < (first ? 0 : tabs.length); i++)
                    TopTab(
                        icon: tabs[i].$1,
                        label: tabs[i].$2,
                        selected: _index == i,
                        unsaved: kept.contains(i),
                        onTap: () => setState(() => _index = i)),
                ]),
              ),
            ),
          ]),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 12),
          if (!first)
            CorePill(
              connected,
              busy: _stopping
                  ? tr('Stopping')
                  : (_starting ? tr('Starting') : null),
              reaching: _status?.waiting != null,
              onStop: connected ? _stopCore : null,
              onRestart: connected && _launcher != null ? _restartCore : null,
              withSystem: _status?.withSystem ?? false,
              onWithSystem: connected &&
                      ((_launcher?.canBeService ?? false) ||
                          _status!.withSystem != null)
                  ? _startWithSystem
                  : null,
              onRemove: (_launcher?.service ?? false) ? _removeService : null,
            ),
          const SizedBox(width: 6),
          // Each language is offered in its own words, so that someone who
          // cannot read the one shown can still find theirs. A choice
          // applies at once.
          PopupMenuButton<Lang>(
            key: const ValueKey('lang-menu'),
            icon: const Icon(Icons.translate),
            tooltip: tr('Language'),
            onSelected: saveLang,
            itemBuilder: (context) => [
              for (final l in Lang.values)
                PopupMenuItem<Lang>(
                  key: ValueKey('lang-${l.name}'),
                  value: l,
                  child: Row(children: [
                    SizedBox(
                        width: 26,
                        child: l == lang.value
                            ? Icon(Icons.check,
                                size: 18, color: context.lineColor)
                            : null),
                    Text(langNames[l]!),
                  ]),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.palette_outlined),
            tooltip: tr('Line colour'),
            onPressed: _pickLook,
          ),
        ]),
      ],
    );
    return Scaffold(
      body: Column(children: [
        // The bar across the top: the name, where to go, and whether the core
        // is answering. Where the window has no title bar of the system's it
        // is the title bar too: its empty parts move the window, and the
        // window's buttons sit in its corner.
        Container(
          decoration: BoxDecoration(
              color: context.board,
              border: Border(bottom: BorderSide(color: context.rule))),
          child: window == null
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 16, 4), child: bar)
              : Stack(children: [
                  Positioned.fill(child: WindowDragArea(window)),
                  // Clear of the window's three buttons, 46 wide each.
                  Padding(
                      padding: const EdgeInsets.fromLTRB(22, 8, 146, 4),
                      child: bar),
                  Positioned(top: 0, right: 0, child: CaptionButtons(window)),
                ]),
        ),
        if (_restartDue && connected)
          RestartNotice(
            onRestart: _launcher == null || _stopping || _starting
                ? null
                : _restartCore,
            onDismiss: () => setState(() => _restartDue = false),
          ),
        if (connected &&
            _beside.isNotEmpty &&
            _status!.withSystem != null &&
            _status!.version != _beside)
          RestartNotice(
            says: tr('Version {beside} is beside this panel, and {runs} runs.',
                {'beside': _beside, 'runs': _status!.version}),
            does: tr('Update'),
            onRestart: _stopping || _starting ? null : _update,
            onDismiss: () => setState(() => _beside = ''),
          ),
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            for (final i in [...kept, _index])
              Visibility(
                key: ValueKey('page:$i'),
                visible: i == _index,
                maintainState: true,
                child: ExcludeFocus(excluding: i != _index, child: _page(i)),
              ),
          ]),
        ),
      ]),
    );
  }

  void _saved() {
    if (mounted) setState(() => _restartDue = true);
  }

  /// Puts the yamabiko beside the panel in the service's place.
  Future<void> _update() async {
    await _install();
    await _poll();
  }
}

/// What a check of one exit found.
class NodeCheck {
  final String name;
  final String server;
  final bool ok;
  final int rttMs;
  const NodeCheck(this.name, this.server, this.ok, this.rttMs);

  factory NodeCheck.fromJson(Map<String, dynamic> j) => NodeCheck(
        (j['name'] ?? '').toString(),
        (j['server'] ?? '').toString(),
        j['ok'] == true,
        (j['rtt_ms'] as num?)?.toInt() ?? 0,
      );

  /// An exit that answers within this is running normally; slower is a delay.
  static const slowMs = 400;

  Service get service => !ok
      ? Service.suspended
      : (rttMs >= slowMs ? Service.delayed : Service.normal);

  String get detail => ok ? '$rttMs ms' : tr('no answer');
}

class _LineChoice extends StatelessWidget {
  final Line line;
  final bool selected;
  final VoidCallback onTap;
  const _LineChoice(
      {required this.line, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 118,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: selected ? line.color : context.rule,
                  width: selected ? 2 : 1)),
          child: Row(children: [
            Container(
                width: 8,
                height: 30,
                decoration: BoxDecoration(
                    color: line.color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 9),
            // Cut short rather than overflow the tile, should the system's
            // text be scaled up.
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(line.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w700)),
                    Text(line.kana,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: context.inkSoft)),
                  ]),
            ),
          ]),
        ),
      );
}

// ---------------------------------------------------------------------------
// Dashboard
// ---------------------------------------------------------------------------

class DashboardView extends StatelessWidget {
  final Status? status;
  final String? error;
  final bool switching;
  final String? pending;
  final void Function(String) onSwitch;

  /// Sets a lane to a node; [laneBusy] is the lane being set just now.
  final void Function(String lane, String exit)? onLane;
  final String? laneBusy;
  final Future<void> Function() onRetry;
  final Map<String, NodeCheck> checks;
  final bool checking;
  final DateTime? checkedAt;
  final Future<void> Function()? onCheck;

  /// The names the last check covered, in the configuration's order. Those
  /// that are not among the status's exits are nodes yamabiko can start on
  /// but not switch to; [onStartOn] moves to one.
  final List<String> checked;
  final void Function(String name)? onStartOn;
  final double? rateUp,
      rateDown; // bytes a second, once two polls have been made
  /// The rates before these, (down, up), oldest first.
  final List<(double, double)> history;

  /// What each track carried over the same while, by its id, oldest first.
  final Map<String, List<double>> carried;

  /// yamabiko is not answering because it was stopped from this panel.
  final bool stoppedHere;

  /// Starts yamabiko, when the panel knows where it is; null when it does not.
  final Future<void> Function()? onStart;
  final bool starting;

  /// Whether it is to start with Windows from then on; asked where
  /// [onWithSystem] is there to take the answer.
  final bool withSystem;
  final ValueChanged<bool>? onWithSystem;

  /// Where yamabiko is asked.
  final String address;
  const DashboardView({
    super.key,
    required this.status,
    required this.error,
    required this.switching,
    required this.pending,
    required this.onSwitch,
    this.onLane,
    this.laneBusy,
    required this.onRetry,
    this.checks = const {},
    this.checking = false,
    this.checkedAt,
    this.onCheck,
    this.checked = const [],
    this.onStartOn,
    this.rateUp,
    this.rateDown,
    this.history = const [],
    this.carried = const {},
    this.onStart,
    this.starting = false,
    this.withSystem = false,
    this.onWithSystem,
    this.address = '',
    this.stoppedHere = false,
  });

  @override
  Widget build(BuildContext context) {
    if (status == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ServiceMark(Service.suspended, size: 56),
          const SizedBox(height: 14),
          Text(stoppedHere ? tr('Service stopped') : tr('Service suspended'),
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
              stoppedHere
                  ? tr('yamabiko was stopped from this panel.')
                  : tr('yamabiko does not answer at\n{address}',
                      {'address': address}),
              textAlign: TextAlign.center,
              style: TextStyle(color: context.inkSoft)),
          if (error != null && !stoppedHere) ...[
            const SizedBox(height: 8),
            Text(error!, style: TextStyle(color: context.stopped)),
          ],
          const SizedBox(height: 18),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (onStart != null) ...[
              FilledButton.icon(
                  onPressed: starting ? null : onStart,
                  icon: starting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.play_arrow),
                  label: Text(tr('Start service'))),
              const SizedBox(width: 10),
            ],
            OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: Text(tr('Try again'))),
          ]),
          const SizedBox(height: 16),
          if (onStart == null)
            SizedBox(
              width: 460,
              child: Text(
                  tr('Start yamabiko with control = "unix:yamabiko.sock" in '
                      'its configuration, or put it beside this panel to '
                      'start it from here.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: context.inkFaint)),
            )
          else if (onWithSystem != null)
            WithSystem(withSystem, onChanged: starting ? null : onWithSystem),
        ]),
      );
    }
    final s = status!;
    final st = s.stats;
    final rtt = _d(st['rtt_ms']), minRtt = _d(st['min_rtt_ms']);
    final bw = _d(st['btlbw_mbps']);
    final lo = _i(st['window_lo']), hi = _i(st['window_hi']);
    final running = {for (final e in s.exits) exitParts(e).$1, ...s.exits};
    final elsewhere = [
      for (final name in checked)
        if (!running.contains(name)) name
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
      children: [
        if (s.waiting case (final name, final problem)) ...[
          Waiting(name, problem),
          const SizedBox(height: 14),
        ],
        // Every exit and how it is running, as a railway posts its lines.
        Ground(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(tr('Service status'),
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: context.ink)),
              const SizedBox(width: 12),
              Text(
                  checkedAt == null
                      ? tr('not checked yet')
                      : tr('as of {time}', {'time': _clock(checkedAt!)}),
                  style: TextStyle(fontSize: 12, color: context.inkSoft)),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: checking || onCheck == null ? null : onCheck,
                icon: checking
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh, size: 16),
                label: Text(tr('Check')),
              ),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final e in s.exits)
                Builder(builder: (context) {
                  final (name, address) = exitParts(e);
                  final c = checks[name] ?? checks[address] ?? checks[e];
                  return ServiceTile(
                    key: ValueKey('exit:$e'),
                    name: name,
                    service: c?.service ?? Service.unknown,
                    detail: c?.detail ??
                        (e == s.active ? tr('in use') : tr('not checked')),
                    inUse: e == s.active,
                    busy: switching && e == pending,
                    onTap:
                        switching || e == s.active ? null : () => onSwitch(e),
                  );
                }),
              // Nodes in the configuration that this run is not connected
              // through: moving to one takes a restart.
              for (final name in elsewhere)
                ServiceTile(
                  key: ValueKey('node:$name'),
                  name: name,
                  service: checks[name]?.service ?? Service.unknown,
                  detail: tr('{detail} · restart',
                      {'detail': checks[name]?.detail ?? tr('not checked')}),
                  onTap: onStartOn == null ? null : () => onStartOn!(name),
                ),
            ]),
          ]),
        ),
        const SizedBox(height: 18),
        StationSign(
          exits: s.exits,
          active: s.active,
          pending: switching ? pending : null,
          onSwitch: switching ? null : onSwitch,
          address: checks[exitParts(s.active).$1]?.server,
          secured: s.secured,
          finishing: s.finishing,
        ),
        if (s.lanes.isNotEmpty) ...[
          BarHeading(tr('Lanes')),
          LaneBoard(s.lanes, exits: s.exits, busy: laneBusy, onSet: onLane),
        ],
        if (s.timetabled) ...[
          BarHeading(tr('Tracks'),
              trailing: Text(
                  tr('{n} of {all} in service', {
                    'n': s.servers
                        .expand((r) => r.tracks)
                        .where((t) => t.active)
                        .length,
                    'all': s.servers.expand((r) => r.tracks).length
                  }),
                  style: TextStyle(fontSize: 12, color: context.inkSoft))),
          TrackBoard(s.servers, carried: carried),
        ],
        BarHeading(tr('Line')),
        RateChart(history),
        const SizedBox(height: 12),
        FigureRow([
          (w) => Figure(
              width: w,
              label: tr('Down'),
              value: rateParts(rateDown).$1,
              unit: rateParts(rateDown).$2,
              note: tr('{amount} in all', {'amount': amount(s.bytesDown)})),
          (w) => Figure(
              width: w,
              label: tr('Up'),
              value: rateParts(rateUp).$1,
              unit: rateParts(rateUp).$2,
              note: tr('{amount} in all', {'amount': amount(s.bytesUp)})),
          (w) => Figure(
              width: w,
              label: tr('Round trip'),
              value: rtt > 0 ? rtt.toStringAsFixed(1) : '—',
              unit: 'ms',
              note: minRtt > 0
                  ? tr('shortest {ms} ms', {'ms': minRtt.toStringAsFixed(1)})
                  : tr('not measured on this session')),
          (w) => Figure(
              width: w,
              label: tr('Capacity'),
              value: bw > 0 ? bw.toStringAsFixed(1) : '—',
              unit: 'Mbit/s'),
          (w) => Figure(
              width: w,
              label: tr('Lost inbound'),
              value: _d(st['loss_pct']).toStringAsFixed(2),
              unit: '%'),
          (w) => Figure(
              width: w,
              label: tr('Repaired'),
              value: '${_i(st['recovered'])}',
              unit: tr('of {n}', {'n': _i(st['delivered'])})),
          (w) => Figure(
              width: w,
              label: tr('Sizes dropped'),
              value: lo == 0 && hi == 0 ? tr('none') : '$lo–$hi',
              unit: lo == 0 && hi == 0 ? '' : 'B'),
          (w) => Figure(
              width: w,
              label: tr('Largest datagram'),
              value: '${_i(st['max_wire'])}',
              unit: 'B'),
        ]),
        if (s.hops.isNotEmpty) ...[
          BarHeading(tr('Route')),
          LineMap([
            Stop(tr('here'), ''),
            for (final h in s.hops)
              () {
                final m = (h as Map).cast<String, dynamic>();
                return Stop(
                    tr('hop {n}', {'n': _i(m['hop'])}),
                    '${_d(m['min_rtt_ms']).toStringAsFixed(0)} ms · '
                    '${tr('{pct} % lost', {
                          'pct': _d(m['loss_pct']).toStringAsFixed(1)
                        })}');
              }(),
          ]),
        ],
      ],
    );
  }

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Per-app routing — 3-column drag board (model B)
// ---------------------------------------------------------------------------

/// Asks for an application: one of those with a connection just now, picked, or
/// any by the name of its program.
class _AddApp extends StatefulWidget {
  final Future<List<String>> running;
  const _AddApp({required this.running});
  @override
  State<_AddApp> createState() => _AddAppState();
}

class _AddAppState extends State<_AddApp> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _take(String name) => Navigator.pop(context, name.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Add application')),
        content: SizedBox(
          width: 460,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                    controller: _name,
                    autofocus: true,
                    onSubmitted: _take,
                    decoration: InputDecoration(
                        hintText: tr('executable, e.g. cs2.exe'))),
                FutureBuilder(
                    future: widget.running,
                    builder: (context, now) => (now.data ?? const []).isEmpty
                        ? const SizedBox.shrink()
                        : Flexible(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.only(top: 16),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(tr('Connected now'),
                                        style: TextStyle(
                                            fontSize: 12,
                                            color: context.inkSoft)),
                                    const SizedBox(height: 8),
                                    Wrap(spacing: 6, runSpacing: 6, children: [
                                      for (final app in now.data!)
                                        ActionChip(
                                            label: Text(app),
                                            onPressed: () => _take(app)),
                                    ]),
                                  ]),
                            ),
                          )),
              ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => _take(_name.text), child: Text(tr('Add'))),
        ],
      );
}

class AppsView extends StatefulWidget {
  final Api api;

  /// Called when the board was written to the configuration.
  final VoidCallback? onSaved;
  const AppsView({super.key, required this.api, this.onSaved});
  @override
  State<AppsView> createState() => _AppsViewState();
}

class _AppsViewState extends State<AppsView> with Editing {
  Map<String, dynamic> _f = {}; // the configuration, as it was read
  String _asRead = ''; // and what the page said of it
  final List<String> _direct = [], _smart = [], _proxy = [];
  bool _enabled = false;
  final TextEditingController _dns = TextEditingController(text: '1.1.1.1');
  bool _loading = true, _saving = false;
  String? _note;
  bool _noteOk = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _dns.dispose();
    super.dispose();
  }

  List<String> _strs(dynamic v) =>
      ((v as List?) ?? const []).map((e) => e.toString()).toList();

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final f = await widget.api.getFields();
      if (!mounted) return;
      _f = f;
      _direct
        ..clear()
        ..addAll(_strs(f['apps_direct']));
      _smart
        ..clear()
        ..addAll(_strs(f['apps_smart']));
      _proxy
        ..clear()
        ..addAll(_strs(f['apps_proxy']));
      _enabled = (f['apps_enabled'] as bool?) ?? false;
      _dns.text = (f['apps_smart_dns'] as String?)?.trim().isNotEmpty == true
          ? (f['apps_smart_dns'] as String).trim()
          : '1.1.1.1';
      _asRead = jsonEncode(_compose());
      setState(() {
        _loading = false;
        _note = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _note = tr('load failed: {error}', {'error': e});
        _noteOk = false;
      });
    }
  }

  Map<String, dynamic> _compose() => {
        ..._f,
        'apps_enabled': _enabled,
        'apps_smart_dns':
            _dns.text.trim().isEmpty ? '1.1.1.1' : _dns.text.trim(),
        'apps_direct': [..._direct],
        'apps_smart': [..._smart],
        'apps_proxy': [..._proxy],
      };

  @override
  bool get edited => !_loading && jsonEncode(_compose()) != _asRead;

  void _move(String app, List<String> target) {
    setState(() {
      _direct.remove(app);
      _smart.remove(app);
      _proxy.remove(app);
      if (!target.contains(app)) target.add(app);
    });
  }

  void _removeApp(String app) {
    setState(() {
      _direct.remove(app);
      _smart.remove(app);
      _proxy.remove(app);
    });
  }

  Future<void> _addDialog() async {
    final name = await showDialog<String>(
        context: context,
        builder: (_) => _AddApp(
            running: widget.api.connections().then(
                (all) => ({for (final c in all) '${(c as Map)['app'] ?? ''}'}
                      ..removeAll(['', ..._direct, ..._smart, ..._proxy]))
                    .toList()
                  ..sort(),
                onError: (_) => <String>[])));
    if (!mounted || name == null || name.isEmpty) return;
    if (![..._direct, ..._smart, ..._proxy].contains(name)) {
      setState(() => _direct.add(name));
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final out = _compose();
      final note = await widget.api.saveFields(
          withChanges(await widget.api.getFields(), read: _f, edited: out));
      _f = out;
      _asRead = jsonEncode(out);
      widget.onSaved?.call();
      if (!mounted) return;
      setState(() {
        _note = note.isEmpty ? tr('saved') : note;
        _noteOk = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _note = '$e';
        _noteOk = false;
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Keys(
      save: _saving ? null : _save,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 18, 28, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(tr('Routing by application'),
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: context.ink)),
            const Spacer(),
            TextButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(tr('Reload'))),
            const SizedBox(width: 8),
            OutlinedButton.icon(
                onPressed: _addDialog,
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('Add app'))),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save, size: 18),
              label: Text(tr('Save')),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
              tr('Drag apps between columns. Direct = bypass tunnel · Smart = '
                  'overseas DNS + tunnel · Proxy = fully tunnelled.'),
              style: TextStyle(fontSize: 12, color: context.inkSoft)),
          const SizedBox(height: 10),
          Row(children: [
            Switch(
                value: _enabled,
                onChanged: (v) => setState(() => _enabled = v)),
            const SizedBox(width: 4),
            Text(
                _enabled ? tr('Per-app routing ON') : tr('Per-app routing OFF'),
                style: const TextStyle(fontSize: 13)),
            const SizedBox(width: 24),
            Text(tr('Smart DNS'),
                style: TextStyle(fontSize: 12, color: context.inkSoft)),
            const SizedBox(width: 8),
            SizedBox(
              width: 150,
              child: TextField(
                controller: _dns,
                decoration:
                    const InputDecoration(isDense: true, hintText: '1.1.1.1'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                  tr('Smart apps resolve via this overseas resolver (foreign '
                      'IPs). Direct apps bypass the tunnel, straight out the '
                      'physical NIC.'),
                  style: TextStyle(fontSize: 11, color: context.inkSoft)),
            ),
          ]),
          const SizedBox(height: 12),
          Expanded(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                  child: _column(tr('Direct'), tr('bypass tunnel'), _direct,
                      context.inkSoft)),
              const SizedBox(width: 12),
              Expanded(
                  child: _column(tr('Smart'), tr('overseas DNS + tunnel'),
                      _smart, context.late)),
              const SizedBox(width: 12),
              Expanded(
                  child: _column(tr('Proxy'), tr('fully tunnelled'), _proxy,
                      context.lineColor)),
            ]),
          ),
          if (_note != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Icon(_noteOk ? Icons.check_circle : Icons.error,
                  size: 16, color: _noteOk ? context.running : context.stopped),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(_note!,
                      style: TextStyle(
                          fontSize: 12,
                          color: _noteOk ? context.inkSoft : context.stopped))),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _column(String title, String sub, List<String> list, Color accent) {
    return DragTarget<String>(
      onAcceptWithDetails: (d) => _move(d.data, list),
      builder: (ctx, cand, rej) {
        final hot = cand.isNotEmpty;
        return Card(
          color: hot
              ? Color.alphaBlend(accent.withValues(alpha: 0.14), context.board)
              : null,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
              child: Row(children: [
                Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(
                        color: accent, borderRadius: BorderRadius.circular(2))),
                const SizedBox(width: 8),
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Text('${list.length}',
                    style: TextStyle(fontSize: 12, color: context.inkSoft)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
              child: Text(sub,
                  style: TextStyle(fontSize: 11, color: context.inkSoft)),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: list.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Text(tr('drop apps here'),
                            style: TextStyle(
                                fontSize: 12, color: context.inkFaint)))
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: list.map(_chip).toList()),
              ),
            ),
          ]),
        );
      },
    );
  }

  Widget _chip(String app) => Draggable<String>(
        data: app,
        feedback:
            Material(color: Colors.transparent, child: Chip(label: Text(app))),
        childWhenDragging: Opacity(opacity: 0.3, child: _staticChip(app)),
        child: _staticChip(app),
      );

  Widget _staticChip(String app) => Chip(
        label: Text(app),
        onDeleted: () => _removeApp(app),
        visualDensity: VisualDensity.compact,
      );
}
