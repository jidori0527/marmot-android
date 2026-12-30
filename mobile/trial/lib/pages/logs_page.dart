// Yamabiko Android client — the 诊断日志 (diagnostics log) page.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../widgets.dart';

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    await AppState.instance.pullLogs();
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final s = AppState.instance;
    return Scaffold(
      backgroundColor: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
      appBar: AppBar(
        backgroundColor: dark ? YamabikoColors.fieldDark : YamabikoColors.field,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        title: const Text(
          '诊断日志',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : _refresh,
            icon: Icon(Icons.refresh, color: YamabikoColors.green),
          ),
        ],
      ),
      body: LiveBuilder(
        listenable: AppState.instance,
        builder: (context, _) {
          final logs = s.logBuf;
          if (logs.trim().isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.receipt_long_outlined,
                      size: 40,
                      color: YamabikoColors.muted(context),
                    ),
                    SizedBox(height: 12),
                    Text(
                      '暂无诊断日志',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      '连接隧道后将在此记录运行状态。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                    SizedBox(height: 10),
                    Text(
                      '点击右上角刷新获取最新运行记录。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: dark ? YamabikoColors.cardDark : YamabikoColors.card,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SelectableText(
                  logs,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    height: 1.45,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
