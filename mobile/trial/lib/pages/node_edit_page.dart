// Yamabiko Android client — the 添加节点 / 编辑节点 form (iOS modal page).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

class NodeEditPage extends StatefulWidget {
  /// Index into AppState.nodes; null adds a new node.
  final int? index;
  final NodeConfig? existing;
  const NodeEditPage({super.key, this.index, this.existing});

  @override
  State<NodeEditPage> createState() => _NodeEditPageState();
}

class _NodeEditPageState extends State<NodeEditPage> {
  late final TextEditingController _name;
  late final TextEditingController _server;
  late final TextEditingController _pass;
  late final TextEditingController _hop;
  late final TextEditingController _sni;
  late final TextEditingController _tun;

  String _obfs = 'quic'; // quic | tls | none
  String _look = ''; // '' | chrome — 握手伪装 (Chrome QUIC/TLS handshake)
  String _transport = 'auto'; // auto | udp | tcp
  int _paths = 4;
  bool _advOpen = false;
  bool _obscure = true;

  bool get _editing => widget.index != null;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _name = TextEditingController(text: ex?.name ?? '');
    _server = TextEditingController(text: ex?.server ?? '');
    _pass = TextEditingController(text: ex?.password ?? '');
    _hop = TextEditingController(text: ex?.hop ?? '15000-15999');
    _sni = TextEditingController(text: ex?.sni ?? '');
    _tun = TextEditingController(text: ex?.tunAddr ?? '');
    if (ex != null) {
      _obfs = !ex.obfs ? 'none' : (ex.obfsPrefix == 'tls' ? 'tls' : 'quic');
      _look = ex.look.isNotEmpty ? 'chrome' : '';
      _transport = ex.transport;
      _paths = ex.paths.clamp(1, 8);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _server.dispose();
    _pass.dispose();
    _hop.dispose();
    _sni.dispose();
    _tun.dispose();
    super.dispose();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _save() async {
    final server = _server.text.trim();
    final i = server.lastIndexOf(':');
    final port = i > 0 ? int.tryParse(server.substring(i + 1)) : null;
    if (i <= 0 || port == null || port < 1 || port > 65535) {
      _toast('服务器地址必须为 主机:端口');
      return;
    }
    final pw = _pass.text.trim();
    if (pw.isEmpty) {
      _toast('请先填写连接密钥');
      return;
    }
    final hop = _hop.text.trim();
    if (hop.isNotEmpty && !RegExp(r'^\d{1,5}-\d{1,5}$').hasMatch(hop)) {
      _toast('端口跳跃范围格式应为 起始端口-结束端口（如 15000-15999）');
      return;
    }
    final sni = _sni.text.trim();
    if (_look.isNotEmpty && sni.isEmpty) {
      _toast('Chrome 握手需要填写域名（SNI）');
      return;
    }
    var name = _name.text.trim();
    if (name.isEmpty) name = server.substring(0, i);
    final n = NodeConfig(
      name: name,
      server: server,
      password: pw,
      tunAddr: _tun.text.trim(),
      mtu: widget.existing?.mtu ?? 0,
      obfs: _look.isEmpty && _obfs != 'none',
      obfsPrefix: _obfs == 'tls' ? 'tls' : 'none',
      paths: _paths,
      transport: _transport,
      hop: hop,
      fec: widget.existing?.fec ?? true,
      sni: sni,
      look: _look.isEmpty ? '' : (_transport == 'tcp' ? 'tls' : 'quic'),
    );
    final s = AppState.instance;
    if (_editing) {
      await s.updateNode(widget.index!, n);
    } else {
      await s.addNode(n);
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
      appBar: AppBar(
        backgroundColor: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: Text(
          _editing ? '编辑节点' : '添加节点',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        leading: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(
              fontSize: 15,
              color: YamabikoColors.muted(context),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _save,
            child: Text(
              '保存',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: YamabikoColors.green,
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(22, 12, 22, 6),
            child: Text(
              '基本配置',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: YamabikoColors.muted(context),
              ),
            ),
          ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Column(
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: '节点名称',
                    hintText: '节点名称（如 香港节点）',
                    border: InputBorder.none,
                  ),
                ),
                const Divider(height: 1),
                TextField(
                  controller: _server,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '服务器地址',
                    hintText: '服务器地址（主机或 IP:端口）',
                    border: InputBorder.none,
                  ),
                ),
                const Divider(height: 1),
                TextField(
                  controller: _pass,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: '连接密钥',
                    border: InputBorder.none,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure ? Icons.visibility_off : Icons.visibility,
                        color: YamabikoColors.green,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
              ],
            ),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: Column(
              children: [
                InkWell(
                  onTap: () => setState(() => _advOpen = !_advOpen),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '高级网络选项',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          _advOpen
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          color: YamabikoColors.green,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_advOpen) ...[
                  const Divider(height: 1),
                  _choiceRow(
                    context,
                    '握手伪装',
                    _lookLabel,
                    const ['', 'chrome'],
                    const ['关闭', 'Chrome（QUIC 握手）'],
                    (v) => setState(() => _look = v),
                    _look,
                  ),
                  const Divider(height: 1),
                  if (_look.isEmpty) ...[
                    _choiceRow(
                      context,
                      '伪装协议',
                      _obfsLabel,
                      const ['quic', 'tls', 'none'],
                      const ['QUIC（推荐）', 'TLS', '关闭'],
                      (v) => setState(() => _obfs = v),
                      _obfs,
                    ),
                    const Divider(height: 1),
                  ],
                  _choiceRow(
                    context,
                    '传输策略',
                    _transportLabel,
                    const ['auto', 'udp', 'tcp'],
                    const ['自动（UDP 优先）', 'UDP', 'TCP'],
                    (v) => setState(() => _transport = v),
                    _transport,
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '多路径并发：$_paths 路',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        _stepBtn(Icons.remove, () {
                          if (_paths > 1) setState(() => _paths--);
                        }),
                        const SizedBox(width: 8),
                        _stepBtn(Icons.add, () {
                          if (_paths < 8) setState(() => _paths++);
                        }),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '端口跳跃',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: TextField(
                            controller: _hop,
                            textAlign: TextAlign.right,
                            keyboardType: TextInputType.text,
                            autocorrect: false,
                            decoration: const InputDecoration(
                              hintText: '如 15000-15999',
                              border: InputBorder.none,
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  TextField(
                    controller: _sni,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'TLS 域名 (SNI)',
                      hintText: '可选，TCP 回落校验',
                      border: InputBorder.none,
                    ),
                  ),
                  const Divider(height: 1),
                  TextField(
                    controller: _tun,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '内网地址',
                      hintText: '留空自动分配',
                      border: InputBorder.none,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String get _lookLabel => _look == '' ? '关闭' : 'Chrome 握手';

  String get _obfsLabel =>
      _obfs == 'quic' ? 'QUIC（推荐）' : (_obfs == 'tls' ? 'TLS' : '关闭');

  String get _transportLabel => _transport == 'auto'
      ? '自动（UDP 优先）'
      : (_transport == 'udp' ? 'UDP' : 'TCP');

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: YamabikoColors.greenSoft,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, size: 16, color: YamabikoColors.green),
      ),
    );
  }

  Widget _choiceRow(
    BuildContext context,
    String label,
    String value,
    List<String> values,
    List<String> labels,
    ValueChanged<String> onPick,
    String current,
  ) {
    return InkWell(
      onTap: () async {
        final picked = await showModalBottomSheet<String>(
          context: context,
          builder: (ctx) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < values.length; i++)
                  ListTile(
                    title: Text(labels[i]),
                    trailing: values[i] == current
                        ? Icon(Icons.check, color: YamabikoColors.green)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(values[i]),
                  ),
              ],
            ),
          ),
        );
        if (picked != null) onPick(picked);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                color: YamabikoColors.muted(context),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right,
              size: 18,
              color: YamabikoColors.muted(context),
            ),
          ],
        ),
      ),
    );
  }
}
