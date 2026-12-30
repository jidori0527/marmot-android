// Yamabiko Android client — the 仪表盘 (dashboard) page.
//
// Laid out after the FlClash dashboard: the status card (state pill, exit
// address with its tags, the big round switch, 运行时长 / 节点), 网络速度 as
// one card with two inner tiles, 出站模式, 配置, and 链路详情 folded away until
// asked for. 流量 lives in its own tab.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../geo.dart';
import '../models.dart';
import '../theme.dart';
import '../update_ui.dart';
import '../widgets.dart';

class RunPage extends StatefulWidget {
  const RunPage({super.key});

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final node = s.activeNode;
        final stats = s.stats;
        final dark = Theme.of(context).brightness == Brightness.dark;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (s.switchingTo.isNotEmpty)
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: dark
                          ? YamabikoColors.cardDark
                          : const Color(0xFFE4E4E9),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '正在切换到「${s.switchingTo}」...',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              const PageHeader(title: '仪表盘', trailing: ThemeToggle()),
              Expanded(child: _overview(s, node, stats)),
            ],
          ),
        );
      },
    );
  }

  Widget _overview(AppState s, NodeConfig? node, StatsSnapshot? stats) {
    return ListView(
      padding: const EdgeInsets.only(top: 4, bottom: 104),
      children: [
        if (s.updateAvailable != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: GestureDetector(
              onTap: () => onUpdateTap(context),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: YamabikoColors.greenSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.system_update_outlined,
                      size: 18,
                      color: YamabikoColors.green,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.updatePhase == 'ready'
                            ? '新版本 ${s.updateAvailable!.version} 已下载 · 点击安装'
                            : '发现新版本 ${s.updateAvailable!.version} · 点击更新',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: YamabikoColors.muted(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (node == null)
          const _NoNodeCard()
        else ...[
          _StatusCard(s: s, stats: stats, node: node),
          if (s.conn == ConnState.error && s.lastError.isNotEmpty)
            _ErrorCard(s: s),
          _SpeedCard(s: s),
          _SpeedTestCard(s: s),
          const _OutboundCard(),
          _ConfigCard(s: s, node: node),
          _DetailsToggle(
            open: _details,
            summary: _detailsSummary(s, stats, node.paths),
            onTap: () => setState(() => _details = !_details),
          ),
          if (_details) ...[
            _StatsRow(s: s, stats: stats),
            _LossCard(s: s, stats: stats),
            _TracksCard(
              stats: stats,
              connected: s.isConnected,
              singlePath: node.paths <= 1,
              expected: node.paths,
              paths: s.paths,
            ),
          ],
        ],
      ],
    );
  }
}

String _detailsSummary(AppState s, StatsSnapshot? stats, int expected) {
  if (!s.isConnected || stats == null) return '未运行';
  final list = visibleTracks(s.paths, expected);
  final active = list.where((p) => p.active).length;
  return '${stats.rttMs.toStringAsFixed(0)} ms · $active/${list.length} 活跃';
}

/// The tracks the dashboard shows: at most the session's configured path
/// count. The link keeps a few more flows open on trial while it hunts for
/// better ports (up to 2×paths+2); those extra ones are 待命 probes, not part
/// of the 「N 路并发」 the node is set to, and listing them made the card
/// disagree with the setting (4 路 but 6 条轨道).
List<PathStat> visibleTracks(List<PathStat> all, int expected) {
  if (expected < 1 || all.length <= expected) return all;
  final sorted = [...all]
    ..sort((a, b) {
      final ra = a.active ? 0 : 1;
      final rb = b.active ? 0 : 1;
      if (ra != rb) return ra - rb;
      return a.id.compareTo(b.id);
    });
  return sorted.take(expected).toList()..sort((a, b) => a.id.compareTo(b.id));
}

class _NoNodeCard extends StatelessWidget {
  const _NoNodeCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          Text(
            '尚未添加节点',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 6),
          Text(
            '前往「节点」导入链接或手动添加',
            style: TextStyle(color: YamabikoColors.muted(context)),
          ),
        ],
      ),
    );
  }
}

/// The status card, after the reference dashboard: a white card with the
/// state on top, the exit address and its tags on the left, and the one big
/// round switch on the right.
class _StatusCard extends StatelessWidget {
  final AppState s;
  final StatsSnapshot? stats;
  final NodeConfig node;
  const _StatusCard({required this.s, required this.stats, required this.node});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final connected = s.isConnected;
    final busy = s.isBusy;
    final st = connected ? stats : null;
    final accent = YamabikoColors.green;
    final host = _hostOf(node.server);
    final chips = <String>[
      if (st != null) '质量 ${_qualityOf(st.rttMs)}',
      ...node.featureTags,
    ];

    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.sensors,
                size: 18,
                color: YamabikoColors.muted(context),
              ),
              const SizedBox(width: 6),
              Text(
                '状态',
                style: TextStyle(
                  fontSize: 13,
                  color: YamabikoColors.muted(context),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: connected
                      ? accent.withValues(alpha: 0.12)
                      : (dark ? YamabikoColors.tileDark : YamabikoColors.tile),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  connected ? '运行中' : (busy ? '连接中' : '未运行'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: connected ? accent : YamabikoColors.muted(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  nodeFlag(node.name),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      host,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (chips.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final c in chips)
                            FeatureTag(c, green: c == '质量 优秀' || c == '质量 良好'),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _SwitchButton(
                connected: connected,
                busy: busy,
                onTap: () {
                  HapticFeedback.mediumImpact();
                  connected ? s.stop() : s.start();
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _kv(
                  context,
                  '运行时长',
                  connected ? _fmtDuration(s.uptime) : '—',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _kv(
                  context,
                  '节点',
                  '${nodeFlag(node.name)} ${node.name}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _kv(BuildContext context, String label, String value) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
    ],
  );
}

/// The big round switch of the status card.
class _SwitchButton extends StatelessWidget {
  final bool connected;
  final bool busy;
  final VoidCallback onTap;
  const _SwitchButton({
    required this.connected,
    required this.busy,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = YamabikoColors.green;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : onTap,
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          color: accent,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.38),
              blurRadius: 18,
              spreadRadius: 1,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: busy
            ? const Padding(
                padding: EdgeInsets.all(18),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(
                connected ? Icons.stop_rounded : Icons.play_arrow_rounded,
                color: Colors.white,
                size: 32,
              ),
      ),
    );
  }
}

/// 出站模式: the reference's segment card — 规则 / 全局 — with a line of
/// explanation underneath.
class _OutboundCard extends StatelessWidget {
  const _OutboundCard();

  @override
  Widget build(BuildContext context) {
    final s = AppState.instance;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.alt_route,
                size: 18,
                color: YamabikoColors.muted(context),
              ),
              const SizedBox(width: 6),
              const Text(
                '出站模式',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const SplitControl(),
          const SizedBox(height: 10),
          Text(
            s.split == SplitMode.global ? '所有公网流量均经隧道传输' : '智能分流本地直连与远端隧道流量',
            style: TextStyle(
              fontSize: 12,
              color: YamabikoColors.muted(context),
            ),
          ),
        ],
      ),
    );
  }
}

String _hostOf(String server) {
  final i = server.lastIndexOf(':');
  return i > 0 ? server.substring(0, i) : server;
}

String _qualityOf(double rttMs) {
  if (rttMs <= 80) return '优秀';
  if (rttMs <= 150) return '良好';
  if (rttMs <= 250) return '普通';
  return '较差';
}

String _fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final sec = d.inSeconds.remainder(60);
  if (h > 0) return '$h时${m.toString().padLeft(2, '0')}分';
  if (m > 0) return '$m分${sec.toString().padLeft(2, '0')}秒';
  return '$sec 秒';
}

/// The last start error and the way into the core's log, shown under the
/// status card.
class _ErrorCard extends StatelessWidget {
  final AppState s;
  const _ErrorCard({required this.s});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.lastError,
            style: const TextStyle(fontSize: 12, color: YamabikoColors.red),
          ),
          if (s.errorLogs.isNotEmpty) ...[
            const SizedBox(height: 2),
            GestureDetector(
              onTap: () => _showErrorLogs(context, s.errorLogs),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  '查看核心日志（${s.errorLogs.split('\n').length} 行）',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 配置: the node in use — its name and address.
class _ConfigCard extends StatelessWidget {
  final AppState s;
  final NodeConfig node;
  const _ConfigCard({required this.s, required this.node});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.description_outlined,
                size: 18,
                color: YamabikoColors.muted(context),
              ),
              const SizedBox(width: 6),
              const Text(
                '配置',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '已激活',
                style: TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '${nodeFlag(node.name)} ${node.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            node.server,
            style: TextStyle(
              fontSize: 13,
              color: YamabikoColors.muted(context),
            ),
          ),
        ],
      ),
    );
  }
}

String _fmtRate(double kbps) {
  if (kbps <= 0) return '0 Kbps';
  if (kbps < 1000) return '${kbps.toStringAsFixed(0)} Kbps';
  return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
}

/// 网络速度: one card with the two inner tiles of the reference — ↑ 上传 and
/// ↓ 下载 — each with the rate in big digits, the running total and a mini
/// area chart of the last minute.
class _SpeedCard extends StatelessWidget {
  final AppState s;
  const _SpeedCard({required this.s});

  @override
  Widget build(BuildContext context) {
    final hist = s.speedHistory;
    final recent = hist.length > 60 ? hist.sublist(hist.length - 60) : hist;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.swap_vert,
                size: 18,
                color: YamabikoColors.muted(context),
              ),
              const SizedBox(width: 6),
              const Text(
                '网络速度',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _SpeedMini(
                  label: '↑ 上传',
                  kbps: s.upKbps,
                  total: formatBytes(s.totalBytesUp),
                  points: [for (final p in recent) p.upKbps],
                  color: dark
                      ? const Color(0xFFB9BEC6)
                      : const Color(0xFF6B7280),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SpeedMini(
                  label: '↓ 下载',
                  kbps: s.downKbps,
                  total: formatBytes(s.totalBytesDown),
                  points: [for (final p in recent) p.downKbps],
                  color: YamabikoColors.green,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 节点测速: a download through the tunnel itself — the core's /speed handler
/// dials with the tunnel's own streams and reports the rate it saw. The
/// app's sockets are outside the VPN, so only the core can measure this.
class _SpeedTestCard extends StatelessWidget {
  final AppState s;
  const _SpeedTestCard({required this.s});

  @override
  Widget build(BuildContext context) {
    final on = s.isConnected;
    final busy = s.speedTesting;
    final mbps = s.speedMbps;
    final value = busy
        ? '测速中…'
        : (mbps != null ? '↓ ${mbps.toStringAsFixed(1)} Mbps' : '—');
    final String sub;
    if (s.speedError.isNotEmpty) {
      sub = s.speedError;
    } else if (!on) {
      sub = '连接后测当前节点的下载速度';
    } else if (mbps != null && s.speedTtfbMs > 0) {
      sub = '首字节 ${s.speedTtfbMs} ms · 经隧道下载 10 MB';
    } else {
      sub = '经隧道下载 10 MB，测当前节点的速度';
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speed, size: 18, color: YamabikoColors.muted(context)),
              const SizedBox(width: 6),
              const Text(
                '节点测速',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              if (busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                TextButton(
                  onPressed: on ? () => s.runSpeedTest() : null,
                  child: Text(mbps == null ? '测速' : '重测'),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            style: TextStyle(
              fontSize: 11,
              color: s.speedError.isNotEmpty
                  ? YamabikoColors.red
                  : YamabikoColors.muted(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedMini extends StatelessWidget {
  final String label;
  final double kbps;
  final String total;
  final List<double> points;
  final Color color;
  const _SpeedMini({
    required this.label,
    required this.kbps,
    required this.total,
    required this.points,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final rate = _fmtRate(kbps).split(' ');
    final num = rate.first;
    final unit = rate.length > 1 ? rate[1] : '';

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: YamabikoColors.muted(context),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                num,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '累计 $total',
            style: TextStyle(
              fontSize: 11,
              color: YamabikoColors.muted(context),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 26,
            width: double.infinity,
            child: RepaintBoundary(
              child: CustomPaint(painter: _SparkPainter(points, color)),
            ),
          ),
        ],
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  final List<double> points;
  final Color color;
  const _SparkPainter(this.points, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var maxV = 0.0;
    for (final v in points) {
      if (v > maxV) maxV = v;
    }
    final n = points.length;
    final line = Path();
    for (var i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y = maxV <= 0 ? size.height : size.height * (1 - points[i] / maxV);
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.14));
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.color != color || old.points != points;
}

/// The row that opens 链路详情 — the loss / FEC card, the counters and the
/// track panel — a line of summary stays on the row while it is folded.
class _DetailsToggle extends StatelessWidget {
  final bool open;
  final String summary;
  final VoidCallback onTap;
  const _DetailsToggle({
    required this.open,
    required this.summary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.tune, size: 18, color: YamabikoColors.muted(context)),
            const SizedBox(width: 8),
            const Text(
              '链路详情',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            Text(
              summary,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.muted(context),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: YamabikoColors.muted(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _LossCard extends StatelessWidget {
  final AppState s;
  final StatsSnapshot? stats;
  const _LossCard({required this.s, required this.stats});

  @override
  Widget build(BuildContext context) {
    final st = s.isConnected ? stats : null;
    final dark = Theme.of(context).brightness == Brightness.dark;

    // 公网丢包: the worst hop's loss before FEC recovery.
    String publicLoss = '--';
    if (st != null && st.hops.isNotEmpty) {
      double worst = 0;
      for (final h in st.hops) {
        if (h.lossPct > worst) worst = h.lossPct;
      }
      publicLoss = '${worst.toStringAsFixed(2)}%';
    }

    final delivered = st != null ? s.totalDelivered : 0;
    final recoveredPkts = st != null ? s.totalRecovered : 0;
    final recovered = st != null
        ? (delivered > 0
              ? '${(recoveredPkts * 100 / delivered).toStringAsFixed(1)}%'
              : '0.0%')
        : '--';
    // 应用层残余: what the application still loses after FEC put the
    // reconstructed datagrams back: the channel's loss less the share FEC won
    // back. Without repairs it equals the channel loss.
    final masked = delivered > 0 ? recoveredPkts * 100 / delivered : 0.0;
    final residualPct = ((st?.lossPct ?? 0) - masked).clamp(0.0, 100.0);
    final residual = st != null ? '${residualPct.toStringAsFixed(2)}%' : '--';
    final residualOk = st != null && residualPct <= 0.1;

    // The header note: a 60-second window once there is one, the running
    // total before that. Both come from the app's accumulated counters, which
    // keep counting across exit moves.
    String note;
    if (st == null) {
      note = '未连接';
    } else if (s.uptime.inSeconds >= 60 && s.lossHistory.length >= 2) {
      final first = s.lossHistory.first;
      final dR = (s.totalRecovered - first.recovered).clamp(0, 1 << 30);
      final dD = (s.totalDelivered - first.delivered).clamp(0, 1 << 30);
      note = '60s Δ${formatCount(dR)}/${formatCount(dD)}';
    } else {
      note =
          '累计 ${formatCount(s.totalRecovered)}/${formatCount(s.totalDelivered)}';
    }

    final score = st != null ? '${st.score} 分' : '-- 分';
    final grade = st != null ? st.grade : '-';
    final stripRight = st != null
        ? '链路健康 · 抖动 +${st.jitterMs} ms'
        : '连接后实时评估链路质量';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('抗丢包成效', trailing: note),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: MetricTile('公网丢包', value: publicLoss, sub: '下行恢复前'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricTile(
                  'FEC 补回',
                  value: recovered,
                  sub: '${formatCount(recoveredPkts)} 包',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MetricTile(
                  '应用层残余',
                  value: residual,
                  sub: '目标 ≤ 0.1%',
                  highlight: residualOk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: st != null
                        ? (dark
                              ? const Color(0xFF17301F)
                              : YamabikoColors.greenSoft)
                        : (dark
                              ? YamabikoColors.tileDark
                              : YamabikoColors.tile),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    grade,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: st != null
                          ? YamabikoColors.green
                          : YamabikoColors.muted(context),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  score,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const Spacer(),
                Flexible(
                  child: Text(
                    stripRight,
                    style: TextStyle(
                      fontSize: 11,
                      color: YamabikoColors.muted(context),
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsRow extends StatelessWidget {
  final AppState s;
  final StatsSnapshot? stats;
  const _StatsRow({required this.s, required this.stats});

  @override
  Widget build(BuildContext context) {
    final st = s.isConnected ? stats : null;
    final on = s.isConnected;
    final latency = st != null ? '${st.rttMs.toStringAsFixed(0)} ms' : '-- ms';
    final latencySub = st != null
        ? '最低 ${st.minRttMs.toStringAsFixed(0)} ms'
        : (on ? '最低 -- ms' : '等待测速…');
    final channel = st != null
        ? (s.wireTransport == 'tcp' ? 'TCP/TLS' : st.transportChannel)
        : '--';
    final pmtu = st != null && st.maxWire > 0
        ? 'PMTU ${st.maxWire} B'
        : 'PMTU -- B';
    final down = st != null ? formatBytes(s.totalBytesDown) : '0 B';
    final up = st != null ? formatBytes(s.totalBytesUp) : '0 B';
    final downSub = st != null
        ? '交付 ${formatCount(s.totalDelivered)} 包'
        : '未运行';
    final upSub = st != null ? '运行 ${s.uptime.inSeconds}s' : '未运行';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _statTile(context, '当前延迟', latency, latencySub)),
              const SizedBox(width: 12),
              Expanded(child: _statTile(context, '传输通道', channel, pmtu)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _statTile(context, '累计下行', down, downSub)),
              const SizedBox(width: 12),
              Expanded(child: _statTile(context, '累计上行', up, upSub)),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _statTile(BuildContext context, String label, String value, String sub) {
  return AppCard(
    margin: EdgeInsets.zero,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          sub,
          style: TextStyle(fontSize: 11, color: YamabikoColors.muted(context)),
        ),
      ],
    ),
  );
}

/// 多路径轨道: one row per track — the one carrying traffic is 活跃, the
/// others 待命.
class _TracksCard extends StatelessWidget {
  final StatsSnapshot? stats;
  final bool connected;
  final bool singlePath;
  final int expected;
  final List<PathStat> paths;
  const _TracksCard({
    required this.stats,
    required this.connected,
    required this.singlePath,
    this.expected = 4,
    this.paths = const [],
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // One row per path of a multi-path session, from the control plane; the
    // hops in the metrics snapshot are per hop, not per path (always 1 here).
    // Only the configured number of tracks is shown: the flows the link keeps
    // open on trial while it hunts for better ports are not part of it.
    final all = connected ? paths : const <PathStat>[];
    final list = visibleTracks(all, expected);
    final trials = all.length - list.length;
    final activeCount = list.where((p) => p.active).length;
    final trailing = connected
        ? '${list.isEmpty ? 0 : activeCount}/${list.length} 条活跃'
        : '未运行';
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('多路径轨道', trailing: trailing),
          const SizedBox(height: 10),
          if (singlePath || list.isEmpty)
            Container(
              height: 60,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                singlePath
                    ? '当前为单路径连接'
                    : (connected ? '正在采样…' : '连接后展示各路径实时延迟与丢包'),
                style: TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.muted(context),
                ),
              ),
            )
          else
            for (final p in list)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Text(
                      '轨道 ${p.id + 1}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.circle,
                      size: 6,
                      color: p.active
                          ? YamabikoColors.green
                          : YamabikoColors.muted(context),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      p.active ? '活跃' : '待命',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.active
                            ? YamabikoColors.green
                            : YamabikoColors.muted(context),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 4,
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: dark
                              ? YamabikoColors.tileDark
                              : YamabikoColors.tile,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: FractionallySizedBox(
                          widthFactor: p.rttMs > 0
                              ? ((500 - p.rttMs) / 500).clamp(0.08, 1.0)
                              : 0.2,
                          child: Container(
                            decoration: BoxDecoration(
                              color: p.active
                                  ? YamabikoColors.green
                                  : YamabikoColors.muted(context)
                                        .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${p.rttMs} ms',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 42,
                      child: Text(
                        p.loss == null
                            ? '--'
                            : '${(p.loss! * 100).toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          if (trials > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '另有 $trials 条试探轨道（协议在试别的端口，不计入并发）',
                style: TextStyle(
                  fontSize: 11,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The lines the core logged while the last start failed (handshake retries
/// and the reason it gave up), with a copy button for reporting them.
void _showErrorLogs(BuildContext context, String logs) {
  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('核心日志'),
      content: SizedBox(
        width: double.maxFinite,
        height: 360,
        child: SingleChildScrollView(
          child: SelectableText(
            logs,
            style: const TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              height: 1.4,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: logs));
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
          child: const Text('复制并关闭'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
