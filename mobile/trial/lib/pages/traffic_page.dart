// Yamabiko Android client — 流量 (traffic): the day's ledger, kept short — a
// total card, the 流量分布 ring, then a 细目 list that opens the full pages:
// 域名排行, 应用排行, 直连候选, 直连节省 and 时段分布. Same shape as the iOS
// client's 流量 tab: the summary is on the page, the lists are one tap away.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// What the chosen span is called: 今日 / 近 7 天 / 近 30 天.
String trafficSpan(int days) => days == 1
    ? '今日'
    : (days == 7 ? '近 7 天' : (days == 30 ? '近 30 天' : '近 $days 天'));

class TrafficPage extends StatelessWidget {
  const TrafficPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        return SafeArea(
          bottom: false,
          child: ListView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.paddingOf(context).bottom + 104,
            ),
            children: [
              const PageHeader(title: '流量'),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: SegmentedControl<int>(
                  values: const [1, 7, 30],
                  labels: const ['日', '周', '月'],
                  value: AppState.instance.trafficRangeDays,
                  onChanged: AppState.instance.setTrafficRangeDays,
                ),
              ),
              if (t == null)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '还没有流量数据',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '连接一次后，这里会按小时、按域名记账。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                _TotalCard(t: t),
                _DistributionCard(t: t),
                const _SectionLabel('细目'),
                _IndexCard(t: t),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: YamabikoColors.muted(context),
        ),
      ),
    );
  }
}

// ---- summary cards ----

class _TotalCard extends StatelessWidget {
  final TrafficSnapshot t;
  const _TotalCard({required this.t});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppState.instance.trafficRangeDays == 1
                ? '今日流量'
                : trafficSpan(AppState.instance.trafficRangeDays),
            style: TextStyle(
              fontSize: 13,
              color: YamabikoColors.muted(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            formatBytes(t.total),
            style: const TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '↓ ${formatBytes(t.down)}   ↑ ${formatBytes(t.up)}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: YamabikoColors.muted(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _DistributionCard extends StatelessWidget {
  final TrafficSnapshot t;
  const _DistributionCard({required this.t});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('流量分布', trailing: '代理 / 直连'),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 124,
                height: 124,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _DonutPainter(
                      proxy: t.proxyTotal,
                      direct: t.directTotal,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            t.total == 0
                                ? '0%'
                                : '${(t.proxyTotal * 100 / t.total).round()}%',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            '代理',
                            style: TextStyle(
                              fontSize: 11,
                              color: YamabikoColors.muted(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Legend(
                      color: YamabikoColors.green,
                      label: '代理',
                      value: formatBytes(t.proxyTotal),
                      share: t.total == 0 ? 0 : t.proxyTotal / t.total,
                    ),
                    const SizedBox(height: 10),
                    _Legend(
                      color: YamabikoColors.muted(context),
                      label: '直连',
                      value: formatBytes(t.directTotal),
                      share: t.total == 0 ? 0 : t.directTotal / t.total,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The 细目 index: one row per fold, each opening its own page.
class _IndexCard extends StatelessWidget {
  final TrafficSnapshot t;
  const _IndexCard({required this.t});

  @override
  Widget build(BuildContext context) {
    final cand = candidatesOf(t);
    void push(Widget page) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            _IndexRow(
              icon: Icons.public,
              title: '域名排行',
              subtitle:
                  '${trafficSpan(AppState.instance.trafficRangeDays)} ${t.hosts.length} 个目的地 · 按流量',
              onTap: () => push(const TrafficHostsPage()),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _IndexRow(
              icon: Icons.apps,
              title: '应用排行',
              subtitle:
                  '${trafficSpan(AppState.instance.trafficRangeDays)} ${t.apps.length} 个应用 · 系统归属',
              onTap: () => push(const TrafficAppsPage()),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _IndexRow(
              icon: Icons.alt_route,
              title: '直连候选',
              subtitle: '${cand.length} 个国内目的地还在走代理',
              onTap: () => push(const TrafficCandidatesPage()),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _IndexRow(
              icon: Icons.savings_outlined,
              title: '直连节省',
              subtitle:
                  '已省 ${formatBytes(t.directTotal)} · 账本 ${t.days.length} 天',
              onTap: () => push(const TrafficSavingsPage()),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            _IndexRow(
              icon: Icons.bar_chart,
              title: '时段分布',
              subtitle: '按小时',
              onTap: () => push(const TrafficHoursPage()),
            ),
          ],
        ),
      ),
    );
  }
}

class _IndexRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _IndexRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: Icon(icon, color: YamabikoColors.green, size: 22),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
      ),
      trailing: Icon(Icons.chevron_right, color: YamabikoColors.muted(context)),
      onTap: onTap,
    );
  }
}

// ---- detail pages ----

class TrafficHostsPage extends StatefulWidget {
  const TrafficHostsPage({super.key});

  @override
  State<TrafficHostsPage> createState() => _TrafficHostsPageState();
}

class _TrafficHostsPageState extends State<TrafficHostsPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        final hosts = t?.hosts ?? const <TrafficHost>[];
        final want = _q.trim().toLowerCase();
        final shown = want.isEmpty
            ? hosts
            : hosts
                  .where(
                    (h) =>
                        h.host.toLowerCase().contains(want) ||
                        h.label.toLowerCase().contains(want),
                  )
                  .toList();
        return Scaffold(
          appBar: AppBar(title: const Text('域名排行')),
          body: t == null || hosts.isEmpty
              ? Center(
                  child: Text(
                    '今天还没有目的地记录。',
                    style: TextStyle(
                      fontSize: 13,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 40),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: AppCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: TextField(
                          onChanged: (v) => setState(() => _q = v),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            prefixIcon: const Icon(Icons.search, size: 18),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 30,
                            ),
                            hintText: '按域名或归属筛选（${hosts.length} 个目的地）',
                          ),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    ),
                    if (shown.isEmpty)
                      Padding(
                        padding: EdgeInsets.fromLTRB(22, 8, 22, 0),
                        child: Text(
                          '没有匹配的目的地。',
                          style: TextStyle(
                            fontSize: 12,
                            color: YamabikoColors.muted(context),
                          ),
                        ),
                      )
                    else
                      AppCard(
                        child: Column(
                          children: [
                            for (final h in shown)
                              _HostRow(
                                host: h,
                                share: t.total == 0 ? 0 : h.total / t.total,
                                showPick: false,
                              ),
                          ],
                        ),
                      ),
                    if (hosts.length >= 200)
                      Padding(
                        padding: EdgeInsets.fromLTRB(22, 8, 22, 0),
                        child: Text(
                          '只列流量前 200 个目的地。',
                          style: TextStyle(
                            fontSize: 12,
                            color: YamabikoColors.muted(context),
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class TrafficAppsPage extends StatelessWidget {
  const TrafficAppsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        final apps = t?.apps ?? const <TrafficApp>[];
        return Scaffold(
          appBar: AppBar(title: const Text('应用排行')),
          body: t == null || apps.isEmpty
              ? Center(
                  child: Text(
                    '今天还没有应用记录。',
                    style: TextStyle(
                      fontSize: 13,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 40),
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(22, 10, 22, 0),
                      child: Text(
                        '按系统归属统计今天每个应用的流量，按流量从大到小。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                    ),
                    AppCard(
                      child: Column(
                        children: [
                          for (final a in apps)
                            _AppRow(
                              app: a,
                              share: t.total == 0 ? 0 : a.total / t.total,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class TrafficCandidatesPage extends StatelessWidget {
  const TrafficCandidatesPage({super.key});

  Future<void> _pinDirect(BuildContext context, String host) async {
    final s = AppState.instance;
    if (s.nameRules.any((r) => r.value == host && r.verdict == 'direct')) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('已经有直连规则：$host')));
      return;
    }
    await s.setNameRules([...s.nameRules, NameRule('domain', host, 'direct')]);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已加直连规则：$host')));
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        final cand = t == null ? const <TrafficHost>[] : candidatesOf(t);
        return Scaffold(
          appBar: AppBar(title: const Text('直连候选')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              AppCard(
                child: Text(
                  '正在走代理、但地址在国内段的目的地。点「设为直连」加一条精确匹配的域名规则，隧道会重连应用。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              ),
              if (cand.isEmpty)
                AppCard(
                  child: Text(
                    '暂无可推荐 —— 没有走代理的国内段域名，分流规则已经把它们送进直连了。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                )
              else
                AppCard(
                  child: Column(
                    children: [
                      for (final h in cand)
                        _HostRow(
                          host: h,
                          share: t == null || t.total == 0
                              ? 0
                              : h.total / t.total,
                          pickLabel: '设为直连',
                          onPick: () => _pinDirect(context, h.host),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class TrafficSavingsPage extends StatelessWidget {
  const TrafficSavingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        final days = t?.days ?? const <TrafficDay>[];
        var totalSaved = 0;
        for (final d in days) {
          totalSaved += d.directTotal;
        }
        return Scaffold(
          appBar: AppBar(title: const Text('直连节省')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '直连节省（账本 ${days.length} 天）',
                      style: TextStyle(
                        fontSize: 13,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatBytes(totalSaved),
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${trafficSpan(AppState.instance.trafficRangeDays)}已省 ${formatBytes(t?.directTotal ?? 0)} · 直连流量不经代理，等量省下',
                      style: TextStyle(
                        fontSize: 12,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader('按天'),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 120,
                      width: double.infinity,
                      child: RepaintBoundary(
                        child: CustomPaint(painter: _DayBarsPainter(days)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final d in days)
                          Text(
                            d.day.length >= 5 ? d.day.substring(5) : d.day,
                            style: TextStyle(
                              fontSize: 10,
                              color: YamabikoColors.muted(context),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class TrafficHoursPage extends StatelessWidget {
  const TrafficHoursPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final t = AppState.instance.traffic;
        final hours = t?.hours ?? const <TrafficHour>[];
        return Scaffold(
          appBar: AppBar(title: const Text('时段分布')),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader('时段分布', trailing: '按小时'),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 118,
                      width: double.infinity,
                      child: RepaintBoundary(
                        child: CustomPaint(painter: _HourBarsPainter(hours)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final h in const ['0', '6', '12', '18', '23'])
                          Text(
                            h,
                            style: TextStyle(
                              fontSize: 10,
                              color: YamabikoColors.muted(context),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---- shared bits ----

/// The 直连候选 rule: a domestic destination (by address) that still goes
/// through the tunnel, and is a name (a bare address cannot carry a rule).
List<TrafficHost> candidatesOf(TrafficSnapshot t) {
  final cand =
      t.hosts
          .where(
            (h) =>
                h.cn &&
                h.total > h.directTotal &&
                h.total > 0 &&
                !_isAddress(h.host),
          )
          .toList()
        ..sort((a, b) => b.total.compareTo(a.total));
  return cand;
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final String value;
  final double share;
  const _Legend({
    required this.color,
    required this.label,
    required this.value,
    required this.share,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '${(share * 100).toStringAsFixed(1)}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
        ),
      ],
    );
  }
}

/// A destination is shown by its name: a domain as is; a bare address with a
/// lookup label (e.g. Telegram Messenger Network · AS62014) shows the label
/// first and the address beneath.
bool _isAddress(String h) =>
    h.contains(':') || RegExp(r'^[0-9.]+$').hasMatch(h);

String _hostTitle(TrafficHost h) =>
    _isAddress(h.host) && h.label.isNotEmpty ? h.label : h.host;

String _hostSub(TrafficHost h) =>
    _isAddress(h.host) && h.label.isNotEmpty ? h.host : h.label;

/// One destination line: name, share bar, bytes, route tag, action button.
class _HostRow extends StatelessWidget {
  final TrafficHost host;
  final double share;
  final VoidCallback? onPick;
  final String pickLabel;

  /// Whether to show the action button. The rows on the 流量 page pass false
  /// so the host name has the full width to wrap.
  final bool showPick;
  const _HostRow({
    required this.host,
    required this.share,
    this.onPick,
    this.pickLabel = '',
    this.showPick = true,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final direct = host.directTotal * 2 > host.up + host.down;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        _hostTitle(host),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    FeatureTag(direct ? '直连' : '代理', green: !direct),
                  ],
                ),
                if (_hostSub(host).isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    _hostSub(host),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                ],
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Stack(
                    children: [
                      Container(
                        height: 3,
                        color: dark
                            ? YamabikoColors.tileDark
                            : YamabikoColors.tile,
                      ),
                      FractionallySizedBox(
                        widthFactor: share.clamp(0.0, 1.0),
                        child: Container(
                          height: 3,
                          color: YamabikoColors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBytes(host.total),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${(share * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 10,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
          if (showPick) ...[
            const SizedBox(width: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPick,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: dark ? YamabikoColors.tileDark : YamabikoColors.tile,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  pickLabel.isNotEmpty ? pickLabel : '设为直连',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: YamabikoColors.muted(context),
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

/// 24 bars: one per hour, the direct part in a lighter tone.
class _HourBarsPainter extends CustomPainter {
  final List<TrafficHour> hours;
  _HourBarsPainter(this.hours);

  @override
  void paint(Canvas canvas, Size size) {
    if (hours.isEmpty) return;
    var maxV = 0;
    for (final h in hours) {
      if (h.total > maxV) maxV = h.total;
    }
    if (maxV == 0) return;
    final n = hours.length;
    final gap = 4.0;
    final w = (size.width - gap * (n - 1)) / n;
    final accent = YamabikoColors.green;
    final soft = accent.withValues(alpha: 0.28);
    for (var i = 0; i < n; i++) {
      final h = hours[i];
      final full = h.total / maxV * (size.height - 4);
      final direct = (h.directUp + h.directDown) / maxV * (size.height - 4);
      final x = i * (w + gap);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - full, w, full),
        const Radius.circular(4),
      );
      canvas.drawRRect(r, Paint()..color = accent);
      if (direct > 0) {
        final dr = RRect.fromRectAndRadius(
          Rect.fromLTWH(x, size.height - direct, w, direct),
          const Radius.circular(4),
        );
        canvas.drawRRect(dr, Paint()..color = soft);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HourBarsPainter old) => old.hours != hours;
}

/// The proxy/direct donut.
class _DonutPainter extends CustomPainter {
  final int proxy;
  final int direct;
  _DonutPainter({required this.proxy, required this.direct});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 14.0;
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final total = proxy + direct;
    bg(canvas, rect, stroke);
    if (total <= 0) return;
    _arc(
      canvas,
      rect,
      stroke,
      -math.pi / 2,
      total == 0 ? 0 : proxy / total * 2 * math.pi,
      YamabikoColors.green,
    );
    _arc(
      canvas,
      rect,
      stroke,
      -math.pi / 2 + proxy / total * 2 * math.pi,
      direct / total * 2 * math.pi,
      YamabikoColors.greyText.withValues(alpha: 0.45),
    );
  }

  void bg(Canvas canvas, Rect rect, double stroke) {
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = YamabikoColors.greyText.withValues(alpha: 0.14),
    );
  }

  void _arc(
    Canvas canvas,
    Rect rect,
    double stroke,
    double start,
    double sweep,
    Color c,
  ) {
    if (sweep <= 0) return;
    canvas.drawArc(
      rect,
      start,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.butt
        ..color = c,
    );
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.proxy != proxy || old.direct != direct;
}

/// The days' saved bytes: one bar per day.
class _DayBarsPainter extends CustomPainter {
  final List<TrafficDay> days;
  _DayBarsPainter(this.days);

  @override
  void paint(Canvas canvas, Size size) {
    if (days.isEmpty) return;
    var maxV = 0;
    for (final d in days) {
      if (d.directTotal > maxV) maxV = d.directTotal;
    }
    if (maxV == 0) maxV = 1;
    final n = days.length;
    final gap = 10.0;
    final w = (size.width - gap * (n - 1)) / n;
    for (var i = 0; i < n; i++) {
      final h = days[i].directTotal / maxV * (size.height - 4);
      final x = i * (w + gap);
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, w, h),
        const Radius.circular(6),
      );
      canvas.drawRRect(r, Paint()..color = YamabikoColors.green);
    }
  }

  @override
  bool shouldRepaint(covariant _DayBarsPainter old) => old.days != days;
}

/// One application's line: name, share bar, bytes, share.
class _AppRow extends StatelessWidget {
  final TrafficApp app;
  final double share;
  const _AppRow({required this.app, required this.share});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  app.app,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: Stack(
                    children: [
                      Container(
                        height: 3,
                        color: dark
                            ? YamabikoColors.tileDark
                            : YamabikoColors.tile,
                      ),
                      FractionallySizedBox(
                        widthFactor: share.clamp(0.0, 1.0),
                        child: Container(
                          height: 3,
                          color: YamabikoColors.green,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBytes(app.total),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${(share * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 10,
                    color: YamabikoColors.muted(context),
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
