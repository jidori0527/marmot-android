// Yamabiko Android client — node and metrics models.
//
// A node is one tsubasa exit: name, server (host:port), the connection key
// (password) and the transport options the iOS client's node form exposes.

import 'dart:convert';

/// How destinations are sorted onto the direct path or the tunnel.
enum SplitMode { rule, global }

String _normTransport(String? v) {
  switch ((v ?? '').trim().toLowerCase()) {
    case 'udp':
      return 'udp';
    case 'tcp':
    case 'faketcp':
      return 'tcp'; // the UI's name for the fake-TCP wire
    case 'auto':
    case 'faketcp-auto':
      return 'auto';
    default:
      return 'auto';
  }
}

/// The transport name the core's config and the tsubasa:// link know this
/// client's choice by: "udp", "faketcp" or "faketcp-auto".
String wireTransport(String t) =>
    t == 'tcp' ? 'faketcp' : (t == 'auto' ? 'faketcp-auto' : 'udp');

class NodeConfig {
  final String name;
  final String server; // host:port
  final String password;
  final String tunAddr; // 内网地址, "" = leave to the core's default
  final int mtu; // 0 = leave to the core's default
  final bool obfs; // 伪装协议 on
  final String obfsPrefix; // 'none' (QUIC) | 'tls'
  final int paths; // 多路径并发
  final String transport; // udp | tcp | auto
  final String hop; // 端口跳跃, e.g. "15000-15999"
  final int hopInterval; // 端口跳跃 interval in seconds
  final bool fec; // FEC on
  final String sni; // TLS 域名 (SNI), "" = none
  final String look; // 握手伪装（Chrome）: '' 关 | 'quic'（UDP 上）| 'tls'（TCP 上）

  const NodeConfig({
    required this.name,
    required this.server,
    required this.password,
    this.tunAddr = '',
    this.mtu = 0,
    this.obfs = true,
    this.obfsPrefix = 'none',
    this.paths = 4,
    this.transport = 'auto',
    this.hop = '',
    this.hopInterval = 30,
    this.fec = true,
    this.sni = '',
    this.look = '',
  });

  /// The small tags under the name on the run page.
  List<String> get featureTags {
    final t = <String>[];
    if (look.isNotEmpty) t.add('Chrome 握手');
    if (look.isEmpty && obfs) {
      t.add(obfsPrefix == 'tls' ? 'TLS 伪装' : 'QUIC 伪装');
    }
    if (paths > 1) t.add('$paths 路并发');
    if (hop.isNotEmpty) t.add('端口跳跃');
    return t;
  }

  /// The inclusive (low, high) port range of 端口跳跃, or null when it is
  /// unset or not a valid 「低-高」 range.
  (int, int)? get hopRange {
    final m = RegExp(r'^\s*(\d{1,5})\s*-\s*(\d{1,5})\s*$').firstMatch(hop);
    if (m == null) return null;
    final lo = int.parse(m.group(1)!);
    final hi = int.parse(m.group(2)!);
    if (lo < 1 || hi > 65535 || lo >= hi) return null;
    return (lo, hi);
  }

  /// [server] with its port replaced by [port]; the host part is kept as
  /// written (IPv6 brackets included).
  String serverAt(int port) {
    final i = server.lastIndexOf(':');
    if (i <= 0) return server;
    return '${server.substring(0, i)}:$port';
  }

  /// Parses `tsubasa://密钥@主机:端口?obfs=quic&hop=15000-15999&sni=域名#名称`.
  static NodeConfig? fromLink(String raw) {
    final s = raw.trim();
    if (s.isEmpty || !s.toLowerCase().startsWith('tsubasa://')) return null;
    final u = Uri.tryParse(s);
    if (u == null || u.scheme.toLowerCase() != 'tsubasa') return null;
    if (u.host.isEmpty || !u.hasPort) return null;

    // Uri.userInfo is percent-encoded; the key is whatever the server uses.
    var pw = u.userInfo;
    try {
      pw = Uri.decodeComponent(pw);
    } catch (_) {}

    final q = u.queryParameters;
    final lookRaw = (q['look'] ?? '').toLowerCase();
    final look = (lookRaw == 'quic' || lookRaw == 'tls') ? lookRaw : '';
    final obfsRaw = (q['obfs'] ?? (look.isEmpty ? 'quic' : 'none'))
        .toLowerCase();
    String name;
    try {
      name = Uri.decodeComponent(u.fragment).trim();
    } catch (_) {
      name = u.fragment.trim();
    }
    final host = u.host.contains(':') ? '[${u.host}]' : u.host;

    return NodeConfig(
      name: name.isEmpty ? u.host : name,
      server: '$host:${u.port}',
      password: pw,
      obfs:
          look.isEmpty &&
          !(obfsRaw == 'none' ||
              obfsRaw == 'off' ||
              obfsRaw == 'false' ||
              obfsRaw == '0'),
      obfsPrefix: obfsRaw == 'tls' ? 'tls' : 'none',
      paths: (int.tryParse(q['paths'] ?? '') ?? 4).clamp(1, 8),
      transport: _normTransport(q['transport']),
      hop: (q['hop'] ?? '').trim(),
      fec: (q['fec'] ?? 'true').toLowerCase() != 'false',
      sni: (q['sni'] ?? '').trim(),
      look: look,
      tunAddr: (q['tun'] ?? q['tunAddr'] ?? '').trim(),
    );
  }

  /// The share link for this node (the reverse of [fromLink]).
  String toLink() {
    final i = server.lastIndexOf(':');
    final host = i > 0
        ? server.substring(0, i).replaceAll('[', '').replaceAll(']', '')
        : server;
    final port = i > 0 ? int.tryParse(server.substring(i + 1)) : null;
    final q = <String, String>{};
    if (look.isNotEmpty) {
      q['look'] = look;
    } else {
      q['obfs'] = obfs ? (obfsPrefix == 'tls' ? 'tls' : 'quic') : 'none';
    }
    q['transport'] = wireTransport(transport);
    if (paths != 4) q['paths'] = '$paths';
    if (hop.isNotEmpty) q['hop'] = hop;
    if (sni.isNotEmpty) q['sni'] = sni;
    if (!fec) q['fec'] = 'false';
    if (tunAddr.isNotEmpty) q['tun'] = tunAddr;
    return Uri(
      scheme: 'tsubasa',
      userInfo: Uri.encodeComponent(password),
      host: host,
      port: port,
      queryParameters: q.isEmpty ? null : q,
      fragment: name,
    ).toString();
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'server': server,
    'password': password,
    'tunAddr': tunAddr,
    'mtu': mtu,
    'obfs': obfs,
    'obfsPrefix': obfsPrefix,
    'paths': paths,
    'transport': transport,
    'hop': hop,
    'hopInterval': hopInterval,
    'fec': fec,
    'sni': sni,
    'look': look,
  };

  factory NodeConfig.fromJson(Map<String, dynamic> j) => NodeConfig(
    name: j['name'] as String? ?? '',
    server: j['server'] as String? ?? '',
    password: j['password'] as String? ?? '',
    tunAddr: j['tunAddr'] as String? ?? '',
    mtu: (j['mtu'] as num?)?.toInt() ?? 0,
    obfs: j['obfs'] as bool? ?? true,
    obfsPrefix: j['obfsPrefix'] as String? ?? 'none',
    paths: (j['paths'] as num?)?.toInt() ?? 4,
    transport: _normTransport(j['transport'] as String?),
    hop: j['hop'] as String? ?? '',
    hopInterval: (j['hopInterval'] as num?)?.toInt() ?? 30,
    fec: j['fec'] as bool? ?? true,
    sni: j['sni'] as String? ?? '',
    look: j['look'] as String? ?? '',
  );

  NodeConfig copyWith({
    String? name,
    String? server,
    String? password,
    String? tunAddr,
    int? mtu,
    bool? obfs,
    String? obfsPrefix,
    int? paths,
    String? transport,
    String? hop,
    int? hopInterval,
    bool? fec,
    String? sni,
    String? look,
  }) => NodeConfig(
    name: name ?? this.name,
    server: server ?? this.server,
    password: password ?? this.password,
    tunAddr: tunAddr ?? this.tunAddr,
    mtu: mtu ?? this.mtu,
    obfs: obfs ?? this.obfs,
    obfsPrefix: obfsPrefix ?? this.obfsPrefix,
    paths: paths ?? this.paths,
    transport: transport ?? this.transport,
    hop: hop ?? this.hop,
    hopInterval: hopInterval ?? this.hopInterval,
    fec: fec ?? this.fec,
    sni: sni ?? this.sni,
    look: look ?? this.look,
  );
}

/// One path's measurement, from the metrics endpoint's `hops` array.
class HopStat {
  final int hop;
  final double minRttMs;
  final double lossPct;
  final double btlBwMbps;
  const HopStat({
    required this.hop,
    required this.minRttMs,
    required this.lossPct,
    required this.btlBwMbps,
  });

  factory HopStat.fromJson(Map<String, dynamic> j) => HopStat(
    hop: (j['hop'] as num?)?.toInt() ?? 0,
    minRttMs: (j['min_rtt_ms'] as num?)?.toDouble() ?? 0,
    lossPct: (j['loss_pct'] as num?)?.toDouble() ?? 0,
    btlBwMbps: (j['btlbw_mbps'] as num?)?.toDouble() ?? 0,
  );
}

/// One path of a multi-path session, from the control plane's `/status`
/// (`paths` array — present when the session has more than one path).
class PathStat {
  final int id;
  final bool active;
  final bool dead;
  final int rttMs;
  final double? loss; // fraction 0..1, null until measured
  final int sent;
  final int received;
  const PathStat({
    required this.id,
    required this.active,
    required this.dead,
    required this.rttMs,
    this.loss,
    required this.sent,
    required this.received,
  });

  factory PathStat.fromJson(Map<String, dynamic> j) => PathStat(
    id: (j['id'] as num?)?.toInt() ?? 0,
    active: j['active'] as bool? ?? false,
    dead: j['dead'] as bool? ?? false,
    rttMs: (j['rtt_ms'] as num?)?.toInt() ?? 0,
    loss: (j['loss'] as num?)?.toDouble(),
    sent: (j['sent'] as num?)?.toInt() ?? 0,
    received: (j['received'] as num?)?.toInt() ?? 0,
  );

  /// The `paths` array of a control-plane `/status` body; empty when the
  /// session has a single path (the core only reports it for > 1).
  static List<PathStat> listFromStatus(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map<String, dynamic> && j['paths'] is List) {
        return [
          for (final p in j['paths'] as List)
            if (p is Map<String, dynamic>) PathStat.fromJson(p),
        ];
      }
    } catch (_) {}
    return const [];
  }
}

/// One snapshot of the metrics endpoint (`GET /` on the metrics listener).
class StatsSnapshot {
  final double rttMs;
  final double minRttMs;
  final double btlBwMbps;
  final double lossPct; // residual loss after FEC, percent
  final int delivered;
  final int recovered; // packets FEC rebuilt
  final int bytesUp;
  final int bytesDown;
  final bool secured;
  final int maxWire; // largest wire packet seen, bytes (PMTU)
  final List<HopStat> hops;
  final DateTime at;

  const StatsSnapshot({
    required this.rttMs,
    required this.minRttMs,
    required this.btlBwMbps,
    required this.lossPct,
    required this.delivered,
    required this.recovered,
    required this.bytesUp,
    required this.bytesDown,
    required this.secured,
    this.maxWire = 0,
    required this.hops,
    required this.at,
  });

  factory StatsSnapshot.fromJson(Map<String, dynamic> j) {
    final hopsRaw = j['hops'];
    final hops = <HopStat>[];
    if (hopsRaw is List) {
      for (final h in hopsRaw) {
        if (h is Map<String, dynamic>) hops.add(HopStat.fromJson(h));
      }
    }
    return StatsSnapshot(
      rttMs: (j['rtt_ms'] as num?)?.toDouble() ?? 0,
      minRttMs: (j['min_rtt_ms'] as num?)?.toDouble() ?? 0,
      btlBwMbps: (j['btlbw_mbps'] as num?)?.toDouble() ?? 0,
      lossPct: (j['loss_pct'] as num?)?.toDouble() ?? 0,
      delivered: (j['delivered'] as num?)?.toInt() ?? 0,
      recovered: (j['recovered'] as num?)?.toInt() ?? 0,
      bytesUp: (j['bytes_up'] as num?)?.toInt() ?? 0,
      bytesDown: (j['bytes_down'] as num?)?.toInt() ?? 0,
      secured: j['secured'] as bool? ?? false,
      maxWire: (j['max_wire'] as num?)?.toInt() ?? 0,
      hops: hops,
      at: DateTime.now(),
    );
  }

  /// A 0..100 link-quality score from residual loss and RTT, the figure the
  /// run page shows as 「N 分」. Lower loss and lower RTT score higher.
  int get score {
    if (lossPct <= 0 && rttMs <= 0) return 0;
    final lossPart = (1 - (lossPct / 5.0)).clamp(0.0, 1.0);
    final rttPart = (1 - (rttMs / 400.0)).clamp(0.0, 1.0);
    return ((0.6 * lossPart + 0.4 * rttPart) * 100).clamp(0, 100).round();
  }

  /// e.g. "UDP+BBR": the wire protocol and the stream congestion control.
  String get transportChannel => 'UDP+BBR';

  /// The letter grade beside the score: A at 90+, B at 80+, C at 70+,
  /// D at 60+, E below that.
  String get grade {
    final s = score;
    if (s >= 90) return 'A';
    if (s >= 80) return 'B';
    if (s >= 70) return 'C';
    if (s >= 60) return 'D';
    return 'E';
  }

  /// RTT over the minimum: how far the path swings around its floor.
  int get jitterMs => (rttMs - minRttMs).clamp(0, 99999).round();

  static StatsSnapshot? tryDecode(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map<String, dynamic>) return StatsSnapshot.fromJson(j);
    } catch (_) {}
    return null;
  }
}

/// Running totals of the core's counters that survive the core starting a new
/// client: an exit move (端口跳跃) through /switch builds a fresh client whose
/// byte and packet counters begin at zero, which is a reset to carry over and
/// not counters running backwards. A value below the last one is read as what
/// the new counter has counted so far.
class MetricTotals {
  int bytesUp = 0;
  int bytesDown = 0;
  int delivered = 0;
  int recovered = 0;
  int _lastUp = 0;
  int _lastDown = 0;
  int _lastDelivered = 0;
  int _lastRecovered = 0;
  bool _haveBase = false;

  /// A new client's counters: moving to another exit (端口跳跃) starts one in
  /// the core, and everything the snapshot holds belongs to the totals.
  /// Unlike [fold], no comparison is made with the last reading — the new
  /// counter may already have passed it if traffic was heavy after the move.
  void startClient(StatsSnapshot s) {
    if (!_haveBase) {
      fold(s);
      return;
    }
    bytesUp += s.bytesUp;
    bytesDown += s.bytesDown;
    delivered += s.delivered;
    recovered += s.recovered;
    _lastUp = s.bytesUp;
    _lastDown = s.bytesDown;
    _lastDelivered = s.delivered;
    _lastRecovered = s.recovered;
  }

  /// Fold one snapshot into the totals.
  void fold(StatsSnapshot s) {
    if (!_haveBase) {
      bytesUp = s.bytesUp;
      bytesDown = s.bytesDown;
      delivered = s.delivered;
      recovered = s.recovered;
      _haveBase = true;
    } else {
      bytesUp += _since(s.bytesUp, _lastUp);
      bytesDown += _since(s.bytesDown, _lastDown);
      delivered += _since(s.delivered, _lastDelivered);
      recovered += _since(s.recovered, _lastRecovered);
    }
    _lastUp = s.bytesUp;
    _lastDown = s.bytesDown;
    _lastDelivered = s.delivered;
    _lastRecovered = s.recovered;
  }

  void reset() {
    bytesUp = 0;
    bytesDown = 0;
    delivered = 0;
    recovered = 0;
    _lastUp = 0;
    _lastDown = 0;
    _lastDelivered = 0;
    _lastRecovered = 0;
    _haveBase = false;
  }

  static int _since(int cur, int prev) => cur >= prev ? cur - prev : cur;
}

/// ---- The day's traffic ledger: control plane GET /traffic. ----

class TrafficHour {
  final int hour;
  final int up;
  final int down;
  final int directUp;
  final int directDown;
  const TrafficHour({
    required this.hour,
    required this.up,
    required this.down,
    required this.directUp,
    required this.directDown,
  });

  int get total => up + down;

  factory TrafficHour.fromJson(Map<String, dynamic> j) => TrafficHour(
    hour: (j['hour'] as num?)?.toInt() ?? 0,
    up: (j['up'] as num?)?.toInt() ?? 0,
    down: (j['down'] as num?)?.toInt() ?? 0,
    directUp: (j['direct_up'] as num?)?.toInt() ?? 0,
    directDown: (j['direct_down'] as num?)?.toInt() ?? 0,
  );
}

class TrafficHost {
  final String host;
  final int up;
  final int down;
  final int directUp;
  final int directDown;
  final bool cn;

  /// Who the address belongs to ("Telegram Messenger Network · AS62014"),
  /// for a host the ledger only knows by address.
  final String label;
  const TrafficHost({
    required this.host,
    required this.up,
    required this.down,
    required this.directUp,
    required this.directDown,
    this.cn = false,
    this.label = '',
  });

  int get total => up + down;
  int get directTotal => directUp + directDown;

  factory TrafficHost.fromJson(Map<String, dynamic> j) => TrafficHost(
    host: (j['host'] as String?) ?? '',
    up: (j['up'] as num?)?.toInt() ?? 0,
    down: (j['down'] as num?)?.toInt() ?? 0,
    directUp: (j['direct_up'] as num?)?.toInt() ?? 0,
    directDown: (j['direct_down'] as num?)?.toInt() ?? 0,
    cn: j['cn'] == true,
    label: (j['label'] as String?) ?? '',
  );
}

/// One application's part of today's traffic, as the system named the owner
/// of its flows.
class TrafficApp {
  final String app;
  final int up;
  final int down;
  final int directUp;
  final int directDown;
  const TrafficApp({
    required this.app,
    required this.up,
    required this.down,
    this.directUp = 0,
    this.directDown = 0,
  });

  int get total => up + down;
  int get directTotal => directUp + directDown;

  factory TrafficApp.fromJson(Map<String, dynamic> j) => TrafficApp(
    app: (j['app'] as String?) ?? '',
    up: (j['up'] as num?)?.toInt() ?? 0,
    down: (j['down'] as num?)?.toInt() ?? 0,
    directUp: (j['direct_up'] as num?)?.toInt() ?? 0,
    directDown: (j['direct_down'] as num?)?.toInt() ?? 0,
  );
}

class TrafficDay {
  final String day;
  final int up;
  final int down;
  final int directUp;
  final int directDown;
  const TrafficDay({
    required this.day,
    required this.up,
    required this.down,
    required this.directUp,
    required this.directDown,
  });

  int get total => up + down;
  int get directTotal => directUp + directDown;

  factory TrafficDay.fromJson(Map<String, dynamic> j) => TrafficDay(
    day: (j['day'] as String?) ?? '',
    up: (j['up'] as num?)?.toInt() ?? 0,
    down: (j['down'] as num?)?.toInt() ?? 0,
    directUp: (j['direct_up'] as num?)?.toInt() ?? 0,
    directDown: (j['direct_down'] as num?)?.toInt() ?? 0,
  );
}

/// The ledger the tunnel keeps for the day: totals, the 24 hours, every
/// destination, and the last days.
class TrafficSnapshot {
  final String day;
  final int up;
  final int down;
  final int directUp;
  final int directDown;
  final List<TrafficHour> hours;
  final List<TrafficHost> hosts;
  final List<TrafficApp> apps;
  final List<TrafficDay> days;

  const TrafficSnapshot({
    required this.day,
    required this.up,
    required this.down,
    required this.directUp,
    required this.directDown,
    this.hours = const [],
    this.hosts = const [],
    this.apps = const [],
    this.days = const [],
  });

  int get total => up + down;
  int get directTotal => directUp + directDown;
  int get proxyTotal => total - directTotal;

  static List<T> _list<T>(dynamic raw, T Function(Map<String, dynamic>) f) {
    final out = <T>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map<String, dynamic>) out.add(f(e));
      }
    }
    return out;
  }

  factory TrafficSnapshot.fromJson(Map<String, dynamic> j) {
    return TrafficSnapshot(
      day: (j['day'] as String?) ?? '',
      up: (j['up'] as num?)?.toInt() ?? 0,
      down: (j['down'] as num?)?.toInt() ?? 0,
      directUp: (j['direct_up'] as num?)?.toInt() ?? 0,
      directDown: (j['direct_down'] as num?)?.toInt() ?? 0,
      hours: _list(j['hours'], TrafficHour.fromJson),
      hosts: _list(j['hosts'], TrafficHost.fromJson),
      apps: _list(j['apps'], TrafficApp.fromJson),
      days: _list(j['days'], TrafficDay.fromJson),
    );
  }

  /// Parses /traffic's body; null when it is not a ledger.
  static TrafficSnapshot? tryDecode(String body) {
    try {
      final j = jsonDecode(body);
      if (j is! Map<String, dynamic>) return null;
      if (!j.containsKey('hours') && !j.containsKey('hosts')) return null;
      return TrafficSnapshot.fromJson(j);
    } catch (_) {
      return null;
    }
  }
}

// ------------------------------------------------------------ 分流: names

/// One rule about names: `suffix,example.com,proxy`, `domain,www.a.com,direct`
/// or `keyword,gift,block`. The verdict is direct, proxy, block, or the name
/// of a lane from [lanes].
class NameRule {
  String kind; // suffix | domain | keyword
  String value;
  String verdict;

  NameRule(this.kind, this.value, this.verdict);

  static const kinds = ['suffix', 'domain', 'keyword'];
  static const listKind = 'list';
  static const verdicts = ['direct', 'proxy', 'block'];
  static const _aliases = {
    'domain-suffix': 'suffix',
    'full': 'domain',
    'domain-keyword': 'keyword',
    'reject': 'block',
  };

  String get line => '$kind,${value.trim()},$verdict';

  /// Whether this rule is a file of names (`list,<path>,<verdict>`) rather
  /// than one name: its value is the file's path.
  bool get isList => kind == listKind;

  /// A route.rules line as a rule about names; null for an address rule.
  static NameRule? parse(String line) {
    final p = line.split(',');
    if (p.length != 3) return null;
    var kind = p[0].trim().toLowerCase();
    kind = _aliases[kind] ?? kind;
    if (!kinds.contains(kind) && kind != listKind) return null;
    var verdict = p[2].trim().toLowerCase();
    verdict = _aliases[verdict] ?? verdict;
    return NameRule(kind, p[1].trim(), verdict);
  }

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'value': value,
    'verdict': verdict,
  };

  static NameRule? fromJson(dynamic j) {
    if (j is! Map) return null;
    final kind = '${j['kind'] ?? ''}';
    final value = '${j['value'] ?? ''}'.trim();
    final verdict = '${j['verdict'] ?? ''}'.trim();
    if ((!kinds.contains(kind) && kind != listKind) ||
        value.isEmpty ||
        verdict.isEmpty) {
      return null;
    }
    return NameRule(kind, value, verdict);
  }
}

/// One list of the rules pack the app keeps on the phone: the file under
/// files/lists/, what it holds in words, and the verdict its names get.
/// The order of [kRuleLists] is the order the rules are written in — later
/// rules win on a conflict (see the pack's README).
class RuleList {
  final String file;
  final String title;
  final String verdict;
  final int count;
  const RuleList(this.file, this.title, this.verdict, this.count);
}

/// The lists in yamabiko's rules pack (dl.1122275.xyz/rules), newest first
/// glance order: specific lists, then the broad tld-not-cn, direct, and
/// reject last so a blocked name is blocked whatever else names it.
const kRuleLists = <RuleList>[
  RuleList('gfw.txt', 'GFW 被墙域名', 'proxy', 4493),
  RuleList('proxy.txt', '代理常用域名', 'proxy', 26858),
  RuleList('apple.txt', 'Apple 服务', 'direct', 165),
  RuleList('google.txt', 'Google 服务', 'proxy', 112),
  RuleList('icloud.txt', 'iCloud', 'direct', 53),
  RuleList('private.txt', '内网域名', 'direct', 132),
  RuleList('greatfire.txt', 'GreatFire 测试域名', 'proxy', 12),
  RuleList('tld-not-cn.txt', '非中国 TLD', 'proxy', 817),
  RuleList('direct.txt', '国内域名直连', 'direct', 108294),
  RuleList('reject.txt', '广告 / 追踪拦截', 'block', 216499),
];

/// What became of one name: one of the names desk's recent decisions.
class NameDecision {
  final String name, verdict, by, asked, routed, note, lane;
  final List<String> addrs;
  final int count;
  final DateTime? at;

  const NameDecision(
    this.name,
    this.verdict,
    this.by,
    this.asked,
    this.routed,
    this.addrs,
    this.count,
    this.at, [
    this.note = '',
    this.lane = '',
  ]);

  factory NameDecision.fromJson(Map<String, dynamic> j) => NameDecision(
    '${j['name'] ?? ''}',
    '${j['verdict'] ?? ''}',
    '${j['by'] ?? ''}',
    '${j['asked'] ?? ''}',
    '${j['routed'] ?? ''}',
    ((j['addrs'] as List?) ?? const []).map((e) => '$e').toList(),
    (j['count'] as num?)?.toInt() ?? 0,
    DateTime.tryParse('${j['at'] ?? ''}')?.toLocal(),
    '${j['note'] ?? ''}',
    '${j['lane'] ?? ''}',
  );
}

/// GET /names: the desk's counters and its recent decisions.
class NamesReport {
  final bool enabled;
  final Map<String, int> stats;
  final List<NameDecision> recent;

  const NamesReport(this.enabled, this.stats, this.recent);

  int stat(String k) => stats[k] ?? 0;

  static NamesReport? tryDecode(String body) {
    try {
      final j = jsonDecode(body);
      if (j is! Map<String, dynamic> || j['enabled'] != true) return null;
      final stats = <String, int>{};
      final raw = j['stats'];
      if (raw is Map) {
        raw.forEach((k, v) {
          if (v is num) stats['$k'] = v.toInt();
        });
      }
      final recent = <NameDecision>[];
      final rl = j['recent'];
      if (rl is List) {
        for (final e in rl) {
          if (e is Map<String, dynamic>) recent.add(NameDecision.fromJson(e));
        }
      }
      return NamesReport(true, stats, recent);
    } catch (_) {
      return null;
    }
  }
}

/// One lane as /status lists it: the node it is set to, the one actually
/// carrying its new connections, and how that node is doing.
class LaneView {
  final String name, exit, on, problem;
  final bool closed, starting;
  final int rttMs, connections, refused;
  final double loss;

  const LaneView({
    required this.name,
    required this.exit,
    this.on = '',
    this.closed = false,
    this.starting = false,
    this.rttMs = 0,
    this.loss = 0,
    this.connections = 0,
    this.refused = 0,
    this.problem = '',
  });

  factory LaneView.fromJson(Map<String, dynamic> j) => LaneView(
    name: '${j['name'] ?? ''}',
    exit: '${j['exit'] ?? ''}',
    on: '${j['on'] ?? ''}',
    closed: j['closed'] == true,
    starting: j['starting'] == true,
    rttMs: (j['rtt_ms'] as num?)?.toInt() ?? 0,
    loss: (j['loss'] as num?)?.toDouble() ?? 0,
    connections: (j['connections'] as num?)?.toInt() ?? 0,
    refused: (j['refused'] as num?)?.toInt() ?? 0,
    problem: '${j['problem'] ?? ''}',
  );

  /// The lanes of a /status body (empty when the run has none).
  static List<LaneView> listFromStatus(String body) {
    try {
      final j = jsonDecode(body);
      if (j is! Map) return const [];
      final raw = j['lanes'];
      if (raw is! List) return const [];
      final out = <LaneView>[];
      for (final e in raw) {
        if (e is Map) {
          out.add(LaneView.fromJson(e.cast<String, dynamic>()));
        }
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}

/// One live connection of the ledger (GET /flows).
class FlowRow {
  final String proto, local, remote, route, app, host;
  final int up, down, seenMs;

  const FlowRow({
    required this.proto,
    required this.local,
    required this.remote,
    this.route = '',
    this.app = '',
    this.host = '',
    this.up = 0,
    this.down = 0,
    this.seenMs = 0,
  });

  int get total => up + down;

  factory FlowRow.fromJson(Map<String, dynamic> j) => FlowRow(
    proto: '${j['proto'] ?? ''}',
    local: '${j['local'] ?? ''}',
    remote: '${j['remote'] ?? j['addr'] ?? ''}',
    route: '${j['route'] ?? ((j['exit'] ?? '') == '' ? 'direct' : j['exit'])}',
    app: '${j['app'] ?? ''}',
    host: '${j['host'] ?? j['name'] ?? ''}',
    up: (j['up'] as num?)?.toInt() ?? 0,
    down: (j['down'] as num?)?.toInt() ?? 0,
    seenMs: ((j['seen_ms'] ?? j['age_ms']) as num?)?.toInt() ?? 0,
  );

  static List<FlowRow> listFrom(String body) {
    try {
      final j = jsonDecode(body);
      final rows = j is Map ? j['flows'] : j;
      if (rows is! List) return const [];
      final out = <FlowRow>[];
      for (final e in rows) {
        if (e is Map) out.add(FlowRow.fromJson(e.cast<String, dynamic>()));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
