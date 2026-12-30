// Yamabiko Android client — the 节点 (nodes) page.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../geo.dart';
import '../theme.dart';
import '../widgets.dart';
import 'import_page.dart';
import 'node_edit_page.dart';
import 'subscription_page.dart';

class NodesPage extends StatefulWidget {
  const NodesPage({super.key});

  @override
  State<NodesPage> createState() => _NodesPageState();
}

class _NodesPageState extends State<NodesPage> {
  String _query = '';
  bool _seen = false;

  // Probe every node's latency each time the tab comes on screen: the shell
  // turns TickerMode off for hidden tabs, so this fires again on the next
  // visit and the numbers stay fresh.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.of(context);
    if (active && !_seen) {
      _seen = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => AppState.instance.probeLatencies(),
      );
    } else if (!active) {
      _seen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final q = _query.trim().toLowerCase();
        final shown = <int>[
          for (var i = 0; i < s.nodes.length; i++)
            if (q.isEmpty ||
                s.nodes[i].name.toLowerCase().contains(q) ||
                s.nodes[i].server.toLowerCase().contains(q))
              i,
        ];
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: '代理',
                trailing: PopupMenuButton<String>(
                  icon: Icon(Icons.add, color: YamabikoColors.green, size: 26),
                  tooltip: '',
                  onSelected: (v) {
                    if (v == 'import') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ImportNodePage(),
                        ),
                      );
                    } else if (v == 'sub') {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SubscriptionPage(),
                        ),
                      );
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NodeEditPage(),
                        ),
                      );
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'import',
                      child: Text('导入 tsubasa:// 链接'),
                    ),
                    PopupMenuItem(value: 'sub', child: Text('订阅链接…')),
                    PopupMenuItem(value: 'manual', child: Text('手动添加节点')),
                  ],
                ),
              ),
              if (s.nodes.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      hintText: '搜索节点',
                      prefixIcon: Icon(Icons.search, size: 20),
                      isDense: true,
                    ),
                  ),
                ),
              Expanded(
                child: s.nodes.isEmpty
                    ? const _EmptyNodes()
                    : RefreshIndicator(
                        onRefresh: () => AppState.instance.probeLatencies(),
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.only(
                            bottom: MediaQuery.paddingOf(context).bottom + 104,
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(22, 4, 22, 6),
                              child: Text(
                                q.isEmpty
                                    ? '已保存节点（${s.nodes.length}）'
                                    : '已保存节点（${s.nodes.length}）· 匹配 ${shown.length}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                            if (shown.isEmpty)
                              Padding(
                                padding: EdgeInsets.fromLTRB(22, 16, 22, 0),
                                child: Text(
                                  '没有匹配的节点',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: YamabikoColors.muted(context),
                                  ),
                                ),
                              )
                            else
                              AppCard(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Column(
                                  children: [
                                    for (var k = 0; k < shown.length; k++) ...[
                                      if (k > 0)
                                        const Divider(
                                          height: 1,
                                          indent: 16,
                                          endIndent: 16,
                                        ),
                                      _NodeRow(s: s, index: shown[k]),
                                    ],
                                  ],
                                ),
                              ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(22, 12, 22, 0),
                              child: Text(
                                '轻点选择节点，左滑可删除，或点击操作按钮复制分享链接与编辑参数。',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                          ],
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

class _EmptyNodes extends StatelessWidget {
  const _EmptyNodes();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.dns_outlined,
            size: 44,
            color: YamabikoColors.muted(context),
          ),
          SizedBox(height: 12),
          Text(
            '尚未添加节点',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          SizedBox(height: 6),
          Text(
            '导入链接或手动添加',
            style: TextStyle(color: YamabikoColors.muted(context)),
          ),
        ],
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  final AppState s;
  final int index;
  const _NodeRow({required this.s, required this.index});

  @override
  Widget build(BuildContext context) {
    final n = s.nodes[index];
    final active = index == s.activeIndex;
    final tag = n.look.isNotEmpty
        ? 'Chrome'
        : (n.obfsPrefix == 'tls' ? 'TLS' : 'QUIC');
    final flag = nodeFlag(n.name);
    final latency = s.latency[n.server];
    return Dismissible(
      key: ValueKey('node-$index-${n.server}-${n.name}'),
      direction: DismissDirection.endToStart,
      background: Container(
        color: YamabikoColors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) => s.removeNode(index),
      child: InkWell(
        onTap: () => s.setActive(index),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Icon(
                active ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 20,
                color: active
                    ? YamabikoColors.green
                    : YamabikoColors.muted(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '$flag ${n.name}',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        FeatureTag(tag, green: true),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            n.server,
                            style: TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: YamabikoColors.muted(context),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (s.latency.containsKey(n.server)) ...[
                          const SizedBox(width: 8),
                          _LatencyChip(ms: latency),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '复制节点链接',
                icon: Icon(
                  Icons.copy,
                  size: 18,
                  color: YamabikoColors.muted(context),
                ),
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: n.toLink())),
              ),
              IconButton(
                tooltip: '编辑参数',
                icon: Icon(
                  Icons.tune,
                  size: 18,
                  color: YamabikoColors.muted(context),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => NodeEditPage(index: index, existing: n),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The round trip to a node, from [AppState.latency]: green under 120 ms,
/// orange under 300, red beyond.
class _LatencyChip extends StatelessWidget {
  final int? ms;
  const _LatencyChip({required this.ms});

  @override
  Widget build(BuildContext context) {
    final ms = this.ms;
    if (ms == null) {
      return Text(
        '超时',
        style: TextStyle(fontSize: 12, color: YamabikoColors.muted(context)),
      );
    }
    final color = ms < 120
        ? YamabikoColors.green
        : (ms < 300 ? YamabikoColors.orange : YamabikoColors.red);
    return Text(
      '$ms ms',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
    );
  }
}
