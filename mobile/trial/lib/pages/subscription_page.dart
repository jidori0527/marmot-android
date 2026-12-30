// Yamabiko Android client — the 订阅 (subscription) page: a URL that serves
// tsubasa:// links fills the node list, and fetching it again replaces what it
// gave last time while nodes added by hand stay.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key});

  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  late final TextEditingController _url;
  bool _busy = false;
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: AppState.instance.subUrl);
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _update() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _msg = '';
    });
    final err = await AppState.instance.updateSubscription(_url.text.trim());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _msg = err.isEmpty
          ? '已更新：${AppState.instance.subNodes.length} 个节点来自订阅'
          : err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final s = AppState.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: dark
              ? YamabikoColors.fieldDark
              : YamabikoColors.field,
          appBar: AppBar(
            backgroundColor: dark
                ? YamabikoColors.fieldDark
                : YamabikoColors.field,
            elevation: 0,
            scrolledUnderElevation: 0,
            centerTitle: true,
            title: const Text(
              '订阅',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            leading: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                '返回',
                style: TextStyle(
                  fontSize: 15,
                  color: YamabikoColors.muted(context),
                ),
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(22, 14, 22, 0),
                child: Text(
                  '填一个订阅链接（返回 tsubasa:// 节点列表，可直接或 base64 包裹）。更新时替换上次订阅给的节点，手动添加的节点保留。',
                  style: TextStyle(
                    fontSize: 13,
                    color: YamabikoColors.muted(context),
                    height: 1.4,
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(22, 16, 22, 6),
                child: Text(
                  '订阅链接',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: YamabikoColors.muted(context),
                  ),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: TextField(
                  controller: _url,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'https://…',
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _busy ? null : _update,
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('保存并更新'),
                  ),
                ),
              ),
              if (_msg.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
                  child: Text(
                    _msg,
                    style: TextStyle(
                      fontSize: 12,
                      color: _msg.startsWith('已更新')
                          ? YamabikoColors.green
                          : YamabikoColors.red,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '上次更新：${s.subUpdated.isEmpty ? '—' : s.subUpdated}',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '来自订阅的节点：${s.subNodes.length} 个（共 ${s.nodes.length} 个节点）',
                      style: TextStyle(
                        fontSize: 13,
                        color: YamabikoColors.muted(context),
                      ),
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
