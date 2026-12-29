// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// The screens' side of the self-update: one tap from the 检查更新 row (or the
// run page's banner) checks, downloads, verifies and hands the package to
// the system installer.

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'theme.dart';

/// The subtitle of the 检查更新 tile: what the update state is now.
String updateLine(AppState s) {
  final info = s.updateAvailable;
  if (s.updateChecking) return '正在检查…';
  if (s.updatePhase == 'downloading') {
    final pct = s.updateTotal > 0
        ? (s.updateGot * 100 / s.updateTotal).floor()
        : 0;
    return '正在下载 ${info?.version ?? ''} · $pct%';
  }
  if (s.updatePhase == 'ready' && info != null) {
    return '新版本 ${info.version} 已下载，点击安装';
  }
  if (info != null) return '发现新版本 ${info.version}，点击更新';
  if (s.updateError.isNotEmpty) return s.updateError;
  return '当前版本 $kAppVersion，点击检查';
}

/// What a tap on the update row/banner does: check when nothing is known
/// yet, install when the package is here, otherwise show the update dialog.
Future<void> onUpdateTap(BuildContext context) async {
  final s = AppState.instance;
  if (s.updatePhase == 'downloading') {
    await showUpdateDialog(context);
    return;
  }
  if (s.updatePhase == 'ready') {
    await _install(context, s);
    return;
  }
  if (s.updateAvailable == null) {
    await s.checkUpdate(manual: true);
    if (!context.mounted) return;
    if (s.updateAvailable == null) {
      _snack(context, s.updateError.isNotEmpty ? s.updateError : '已是最新版本');
      return;
    }
  }
  await showUpdateDialog(context);
}

Future<void> _install(BuildContext context, AppState s) async {
  if (s.updatePhase == 'ready') {
    try {
      final started = await s.installUpdate();
      if (!context.mounted) return;
      if (!started) {
        _snack(context, '请在系统设置里允许本应用「安装未知应用」，回来后再次点击安装');
      }
    } catch (e) {
      if (!context.mounted) return;
      _snack(context, '安装失败：$e');
    }
    return;
  }
}

void _snack(BuildContext c, String m) {
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
}

String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

/// The update dialog: the release notes and a 下载并安装 button that turns
/// into 安装 once the package is downloaded and verified.
Future<void> showUpdateDialog(BuildContext context) async {
  final s = AppState.instance;
  final info = s.updateAvailable;
  if (info == null) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return ListenableBuilder(
        listenable: s,
        builder: (ctx, _) {
          final phase = s.updatePhase;
          final pct = s.updateTotal > 0
              ? (s.updateGot / s.updateTotal).clamp(0.0, 1.0)
              : null;
          return AlertDialog(
            title: Text('发现新版本 ${info.version}'),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (info.notes.trim().isNotEmpty)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: SingleChildScrollView(
                        child: Text(
                          info.notes.trim(),
                          style: const TextStyle(fontSize: 13, height: 1.45),
                        ),
                      ),
                    ),
                  if (phase == 'downloading') ...[
                    const SizedBox(height: 16),
                    LinearProgressIndicator(value: pct),
                    const SizedBox(height: 8),
                    Text(
                      '正在下载 ${_mb(s.updateGot)} / ${_mb(s.updateTotal)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: YamabikoColors.muted(context),
                      ),
                    ),
                  ],
                  if (s.updateError.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      s.updateError,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(phase == 'downloading' ? '后台下载' : '稍后'),
              ),
              FilledButton(
                onPressed: phase == 'downloading'
                    ? null
                    : () async {
                        if (phase == 'ready') {
                          await _install(ctx, s);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        } else {
                          try {
                            await s.downloadUpdate();
                          } catch (_) {
                            // The reason is in s.updateError, shown above.
                          }
                        }
                      },
                child: Text(
                  phase == 'ready'
                      ? '安装'
                      : (phase == 'downloading' ? '下载中…' : '下载并安装'),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
