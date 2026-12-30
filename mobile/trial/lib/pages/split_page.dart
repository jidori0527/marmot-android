// Yamabiko Android client — the 分流 (split) page: the names desk's rules
// (domain → direct / tunnel / block / lane), the lanes (a rule's own exit)
// and the live connections the ledger counts.
//
// The Windows panel has these as three pages (Names, Lanes on Service,
// Connections). On a phone they sit behind one tab, a segment each.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../custom_rule_sets_page.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class SplitPage extends StatefulWidget {
  const SplitPage({super.key});

  @override
  State<SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<SplitPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(title: const Text('分流')),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: SegmentedControl<int>(
                  values: const [0, 1, 2],
                  labels: const ['域名', '通道', '连接'],
                  value: _tab,
                  onChanged: (v) => setState(() => _tab = v),
                ),
              ),
              Expanded(
                child: switch (_tab) {
                  0 => const _NamesView(),
                  1 => const _LanesView(),
                  _ => const _ConnectionsView(),
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

// --------------------------------------------------------------- 域名 (names)

/// The verdicts a rule may give, in words.
String nameVerdictLabel(String verdict) => switch (verdict) {
  'direct' => '直连',
  'domestic' => '直连·自动',
  'proxy' => '隧道',
  'foreign' => '隧道·自动',
  'block' => '拦截',
  _ => '按地址',
};

/// Why a verdict was reached, in words.
String nameReasonLabel(String verdict, String by) {
  if (by == 'probe') {
    return verdict == 'domestic' ? '探测：国内' : '探测：国外';
  }
  if (by == 'site') return '同站';
  if (by.isEmpty) return '无规则';
  return '规则 $by';
}

Color _verdictColor(BuildContext context, String verdict) => switch (verdict) {
  'direct' || 'domestic' => YamabikoColors.green,
  'proxy' || 'foreign' => YamabikoColors.orange,
  'block' => YamabikoColors.red,
  _ => YamabikoColors.muted(context),
};

class _NamesView extends StatefulWidget {
  const _NamesView();

  @override
  State<_NamesView> createState() => _NamesViewState();
}

class _NamesViewState extends State<_NamesView> {
  final TextEditingController _try = TextEditingController();
  String _tryResult = '';
  bool _trying = false;
  bool _packBusy = false;
  bool _packOpen = false;

  /// 最近判定 is kept folded: the list changes on every tick and nobody
  /// reads it while picking rules; a tap opens it.
  bool _recentOpen = false;

  @override
  void dispose() {
    _try.dispose();
    super.dispose();
  }

  Future<void> _doTry() async {
    final name = _try.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _trying = true;
      _tryResult = '';
    });
    try {
      final (verdict, by) = await AppState.instance.tryName(name);
      if (!mounted) return;
      setState(() {
        _tryResult =
            '$name → ${nameVerdictLabel(verdict)}（${nameReasonLabel(verdict, by)}）';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _tryResult = '查不了：$e');
    } finally {
      if (mounted) setState(() => _trying = false);
    }
  }

  /// Pulls the pack's manifest, downloads what changed, and refreshes the
  /// China network list at the same time.
  Future<void> _updatePack() async {
    if (_packBusy) return;
    final s = AppState.instance;
    setState(() => _packBusy = true);
    final err = await s.refreshRulesPack();
    final rbErr = await s.refreshRuleBook();
    if (!mounted) return;
    setState(() => _packBusy = false);
    final msg = err.isNotEmpty
        ? '规则包更新失败：$err'
        : (rbErr.isNotEmpty
              ? '国内网段更新失败：$rbErr'
              : '规则包已更新（${s.rulesPackVersion.isEmpty ? '—' : s.rulesPackVersion} · '
                    '${_comma(s.rulesPackTotal)} 条）');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _editRule([int? index]) async {
    final s = AppState.instance;
    final lanes = s.lanes.keys.toList();
    final verdicts = <String>[...NameRule.verdicts, ...lanes];
    var kind = index == null ? 'suffix' : s.nameRules[index].kind;
    var verdict = index == null ? 'proxy' : s.nameRules[index].verdict;
    if (!verdicts.contains(verdict)) verdict = 'proxy';
    final valueCtrl = TextEditingController(
      text: index == null ? '' : s.nameRules[index].value,
    );
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(index == null ? '添加域名规则' : '编辑域名规则'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedControl<String>(
                values: NameRule.kinds,
                labels: const ['后缀', '精确', '关键词'],
                value: kind,
                onChanged: (v) => setLocal(() => kind = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: valueCtrl,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  hintText: 'example.com',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: verdict,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  labelText: '走向',
                ),
                items: [
                  for (final v in verdicts)
                    DropdownMenuItem(
                      value: v,
                      child: Text(
                        NameRule.verdicts.contains(v)
                            ? nameVerdictLabel(v)
                            : '通道 $v',
                      ),
                    ),
                ],
                onChanged: (v) => setLocal(() => verdict = v ?? verdict),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.red,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                final value = valueCtrl.text.trim();
                String? err;
                if (value.isEmpty) {
                  err = '请输入域名或关键词';
                } else if (value.contains(',') || value.contains(' ')) {
                  err = '不能包含逗号或空格';
                }
                if (err != null) {
                  setLocal(() => error = err);
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) {
      valueCtrl.dispose();
      return;
    }
    final rule = NameRule(kind, valueCtrl.text.trim(), verdict);
    valueCtrl.dispose();
    final list = [...s.nameRules];
    if (index == null) {
      list.add(rule);
    } else {
      list[index] = rule;
    }
    await s.setNameRules(list);
  }

  Future<void> _removeRule(int index) async {
    final s = AppState.instance;
    final list = [...s.nameRules]..removeAt(index);
    await s.setNameRules(list);
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final rep = s.namesReport;
        // The pack's lists are not shown one by one: only hand-written rules.
        final manual = [
          for (var k = 0; k < s.nameRules.length; k++)
            if (!s.nameRules[k].isList) (k, s.nameRules[k]),
        ];
        return ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            if (rep != null)
              AppCard(
                child: Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  children: [
                    _Num(label: '查询', value: rep.stat('questions')),
                    _Num(
                      label: '直连',
                      value: rep.stat('direct') + rep.stat('domestic'),
                    ),
                    _Num(
                      label: '隧道',
                      value: rep.stat('proxy') + rep.stat('foreign'),
                    ),
                    _Num(label: '拦截', value: rep.stat('blocked')),
                    _Num(label: '规则', value: rep.stat('rules')),
                  ],
                ),
              ),
            AppCard(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _try,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _doTry(),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: '输入域名试一下，如 chatgpt.com',
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _tryResult.isEmpty
                              ? '看这个域名会走哪条路、为什么（不动网络）'
                              : _tryResult,
                          style: TextStyle(
                            fontSize: 12,
                            color: YamabikoColors.muted(context),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _trying ? null : _doTry,
                        child: const Text('查一下'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '常驻规则',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ),
                  if (_packBusy)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    TextButton(
                      onPressed: _updatePack,
                      child: Text(
                        '立即更新',
                        style: TextStyle(
                          color: YamabikoColors.green,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                leading: const Icon(Icons.link, size: 20),
                title: const Text('自定义规则集', style: TextStyle(fontSize: 14)),
                subtitle: Text(
                  s.customSets.files.isEmpty
                      ? '从 URL 下载域名 / IP 规则集，走直连或隧道'
                      : '${s.customSets.files.length} 个规则集 · '
                            '${_comma(s.customSets.totalRules)} 条',
                  style: TextStyle(
                    fontSize: 11,
                    color: YamabikoColors.muted(context),
                  ),
                ),
                trailing: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: YamabikoColors.muted(context),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CustomRuleSetsPage(store: s.customSets),
                  ),
                ),
              ),
            ),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Column(
                children: [
                  InkWell(
                    onTap: () => setState(() => _packOpen = !_packOpen),
                    child: ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      title: Text(
                        '规则包（${kRuleLists.length} 个列表）',
                        style: const TextStyle(fontSize: 14),
                      ),
                      subtitle: Text(
                        s.rulesPackVersion.isEmpty
                            ? '还没有下载 · 点右上角「立即更新」'
                            : '${_comma(s.rulesPackTotal)} 条 · 更新于 ${s.rulesPackVersion} · 每天检查更新',
                        style: TextStyle(
                          fontSize: 11,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                      trailing: Icon(
                        _packOpen ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ),
                  if (_packOpen)
                    for (final l in kRuleLists) ...[
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.title,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              nameVerdictLabel(l.verdict),
                              style: TextStyle(
                                fontSize: 12,
                                color: _verdictColor(context, l.verdict),
                              ),
                            ),
                            SizedBox(
                              width: 68,
                              child: Text(
                                '${_comma(s.rulesPackCounts[l.file] ?? l.count)} 条',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: YamabikoColors.muted(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    title: const Text('国内网段', style: TextStyle(fontSize: 14)),
                    subtitle: Text(
                      '${_comma(s.chnrouteCount)} 条 · '
                      '${s.chnrouteDate.isEmpty ? '—' : s.chnrouteDate} · '
                      '每 7 天自动更新 → 直连',
                      style: TextStyle(
                        fontSize: 11,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '域名规则（${manual.length}）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _editRule(),
                    child: const Text('添加规则'),
                  ),
                ],
              ),
            ),
            if (manual.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 2, 22, 0),
                child: Text(
                  '还没有手写规则：没命中规则包的域名交给探测决定（国内直连 / 国外走隧道）。加一条规则可以固定某个域名的走向。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                    height: 1.4,
                  ),
                ),
              )
            else
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  children: [
                    for (var i = 0; i < manual.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, indent: 16, endIndent: 16),
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        onTap: () => _editRule(manual[i].$1),
                        title: Row(
                          children: [
                            FeatureTag(manual[i].$2.kind),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                manual[i].$2.value,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        subtitle: Text(
                          NameRule.verdicts.contains(manual[i].$2.verdict)
                              ? nameVerdictLabel(manual[i].$2.verdict)
                              : '通道 ${manual[i].$2.verdict}',
                          style: TextStyle(
                            fontSize: 12,
                            color: _verdictColor(context, manual[i].$2.verdict),
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: '删除',
                          icon: Icon(
                            Icons.close,
                            size: 18,
                            color: YamabikoColors.muted(context),
                          ),
                          onPressed: () => _removeRule(manual[i].$1),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            InkWell(
              onTap: () => setState(() => _recentOpen = !_recentOpen),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 14, 16, 6),
                child: Row(
                  children: [
                    Text(
                      '最近判定',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rep == null
                            ? '连接后显示'
                            : (rep.recent.isEmpty
                                  ? '暂无'
                                  : (_recentOpen
                                        ? '${rep.recent.length} 条'
                                        : '${rep.recent.length} 条 · 点开看')),
                        style: TextStyle(
                          fontSize: 12,
                          color: YamabikoColors.muted(context),
                        ),
                      ),
                    ),
                    Icon(
                      _recentOpen ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: YamabikoColors.muted(context),
                    ),
                  ],
                ),
              ),
            ),
            if (!_recentOpen)
              const SizedBox(height: 6)
            else if (rep == null)
              Padding(
                padding: EdgeInsets.fromLTRB(22, 2, 22, 0),
                child: Text(
                  '连接后这里显示最近被问到的域名与它们的走向。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              )
            else if (rep.recent.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(22, 2, 22, 0),
                child: Text(
                  '还没有域名被问过。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              )
            else
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  children: [
                    for (final d in rep.recent.take(40))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              margin: const EdgeInsets.only(top: 5),
                              decoration: BoxDecoration(
                                color: _verdictColor(context, d.verdict),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.name,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      nameVerdictLabel(d.verdict),
                                      nameReasonLabel(d.verdict, d.by),
                                      if (d.lane.isNotEmpty) '通道 ${d.lane}',
                                      if (d.count > 1) '×${d.count}',
                                    ].join(' · '),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: YamabikoColors.muted(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Num extends StatelessWidget {
  final String label;
  final int value;
  const _Num({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$value',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: YamabikoColors.muted(context)),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- 通道 (lanes)

class _LanesView extends StatelessWidget {
  const _LanesView();

  Future<void> _addLane(BuildContext context) async {
    final s = AppState.instance;
    if (s.nodes.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先添加节点，再把通道设到节点上')));
      return;
    }
    final nameCtrl = TextEditingController();
    var node = s.nodes.first.name;
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('新建通道'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameCtrl,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  labelText: '通道名（字母、数字、-、_）',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: node,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  labelText: '节点',
                ),
                items: [
                  for (final n in s.nodes)
                    DropdownMenuItem(
                      value: n.name,
                      child: Text(n.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setLocal(() => node = v ?? node),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.red,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                final name = nameCtrl.text.trim().toLowerCase();
                if (!RegExp(r'^[a-z0-9_-]{1,32}$').hasMatch(name)) {
                  setLocal(() => error = '通道名只能是 1-32 位字母、数字、- 或 _');
                  return;
                }
                if (const [
                  'direct',
                  'proxy',
                  'block',
                  'reject',
                  'smart',
                ].contains(name)) {
                  setLocal(() => error = '这个名字是规则已有的走向，换一个');
                  return;
                }
                if (s.lanes.containsKey(name)) {
                  setLocal(() => error = '已有同名通道');
                  return;
                }
                Navigator.of(ctx).pop(true);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await s.setLane(nameCtrl.text.trim().toLowerCase(), node);
    }
    nameCtrl.dispose();
  }

  Future<void> _pickNode(BuildContext context, String lane) async {
    final s = AppState.instance;
    final cur = s.lanes[lane] ?? '';
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Text(
                '把通道设到哪个节点',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
            for (final n in s.nodes)
              ListTile(
                title: Text(n.name),
                subtitle: Text(
                  n.server,
                  style: const TextStyle(fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: cur == n.name
                    ? Icon(Icons.check, color: YamabikoColors.green, size: 20)
                    : null,
                onTap: () => Navigator.of(ctx).pop(n.name),
              ),
          ],
        ),
      ),
    );
    if (picked == null || picked == cur) return;
    final err = await s.moveLane(lane, picked);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(err.isEmpty ? '通道 $lane 已切到 $picked' : '切换失败：$err'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final live = {for (final l in s.lanesLive) l.name: l};
        final names = s.lanes.keys.toList()..sort();
        return ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(22, 2, 22, 8),
              child: Text(
                '通道（lanes）给一部分域名指定单独出口：规则走到某条通道时，它那条路走通道设定的节点，其余照旧走当前节点。开着通道时不启用端口跳跃。',
                style: TextStyle(
                  fontSize: 12,
                  color: YamabikoColors.muted(context),
                  height: 1.45,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 4, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '通道（${names.length}）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _addLane(context),
                    child: const Text('新建通道'),
                  ),
                ],
              ),
            ),
            if (names.isEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(22, 2, 22, 0),
                child: Text(
                  '还没有通道。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              )
            else
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  children: [
                    for (var i = 0; i < names.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, indent: 16, endIndent: 16),
                      _LaneRow(
                        lane: names[i],
                        node: s.lanes[names[i]] ?? '',
                        live: live[names[i]],
                        onTap: () => _pickNode(context, names[i]),
                        onDelete: () => s.removeLane(names[i]),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LaneRow extends StatelessWidget {
  final String lane;
  final String node;
  final LaneView? live;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _LaneRow({
    required this.lane,
    required this.node,
    required this.live,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l = live;
    final String status;
    if (l == null) {
      status = '未运行';
    } else if (l.problem.isNotEmpty) {
      status = l.problem;
    } else if (l.closed) {
      status = '关闭';
    } else if (l.starting) {
      status = '正在连接…';
    } else {
      final parts = <String>[
        if (l.rttMs > 0) '${l.rttMs} ms',
        if (l.loss > 0) '丢包 ${(l.loss * 100).toStringAsFixed(1)}%',
        '连接 ${l.connections}',
      ];
      status = parts.join(' · ');
    }
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      onTap: onTap,
      title: Row(
        children: [
          Text(
            lane,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.arrow_forward,
            size: 14,
            color: YamabikoColors.muted(context),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              node,
              style: const TextStyle(fontSize: 14),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: Text(
        status,
        style: TextStyle(
          fontSize: 12,
          color: l != null && l.problem.isNotEmpty
              ? YamabikoColors.red
              : YamabikoColors.muted(context),
        ),
      ),
      trailing: IconButton(
        tooltip: '删除通道',
        icon: Icon(Icons.close, size: 18, color: YamabikoColors.muted(context)),
        onPressed: onDelete,
      ),
    );
  }
}

// ------------------------------------------------------------ 连接 (connections)

class _ConnectionsView extends StatefulWidget {
  const _ConnectionsView();

  @override
  State<_ConnectionsView> createState() => _ConnectionsViewState();
}

class _ConnectionsViewState extends State<_ConnectionsView> {
  final TextEditingController _find = TextEditingController();

  @override
  void initState() {
    super.initState();
    AppState.instance.watchFlows = true;
  }

  @override
  void dispose() {
    AppState.instance.watchFlows = false;
    _find.dispose();
    super.dispose();
  }

  static String _bytes(int n) {
    if (n < 1024) return '$n B';
    if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
    if (n < 1024 * 1024 * 1024) {
      return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(n / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        final want = _find.text.trim().toLowerCase();
        final shown = want.isEmpty
            ? s.flows
            : s.flows
                  .where(
                    (f) =>
                        '${f.app} ${f.proto} ${f.local} ${f.remote} ${f.host}'
                            .toLowerCase()
                            .contains(want),
                  )
                  .toList();
        return ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            if (!s.isConnected)
              Padding(
                padding: EdgeInsets.fromLTRB(22, 2, 22, 0),
                child: Text(
                  '连接后这里显示实时连接：哪个应用、到什么地址、走隧道还是直连、用了多少。',
                  style: TextStyle(
                    fontSize: 12,
                    color: YamabikoColors.muted(context),
                    height: 1.45,
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                child: AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: TextField(
                    controller: _find,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 18),
                      prefixIconConstraints: const BoxConstraints(minWidth: 30),
                      hintText: '按应用或地址筛选（${s.flows.length} 条连接）',
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
                  child: Text(
                    s.flows.isEmpty ? '还没有可见的连接。' : '没有匹配的连接。',
                    style: TextStyle(
                      fontSize: 12,
                      color: YamabikoColors.muted(context),
                    ),
                  ),
                )
              else
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    children: [
                      for (var i = 0; i < shown.length; i++) ...[
                        if (i > 0)
                          const Divider(height: 1, indent: 14, endIndent: 14),
                        _FlowRow(flow: shown[i]),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _FlowRow extends StatelessWidget {
  final FlowRow flow;
  const _FlowRow({required this.flow});

  @override
  Widget build(BuildContext context) {
    final dst = flow.host.isNotEmpty ? flow.host : flow.remote;
    final proxy = flow.route != 'direct';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 34,
            child: Text(
              flow.proto.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: YamabikoColors.muted(context),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        flow.app.isEmpty ? '—' : flow.app,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    FeatureTag(proxy ? '隧道' : '直连', green: !proxy),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  dst,
                  style: TextStyle(
                    fontSize: 11,
                    color: YamabikoColors.muted(context),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '↓ ${_ConnectionsViewState._bytes(flow.down)}',
                style: TextStyle(
                  fontSize: 11,
                  color: YamabikoColors.muted(context),
                ),
              ),
              Text(
                '↑ ${_ConnectionsViewState._bytes(flow.up)}',
                style: TextStyle(
                  fontSize: 11,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 4134 -> "4,134".
String _comma(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
