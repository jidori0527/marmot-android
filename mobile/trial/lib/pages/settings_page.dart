// Yamabiko Android client — the 设置 (settings) page.
//
// Kept short since 2.6.0: 外观与主题 on top, then one 分流与代理 card holding
// the three entries that used to have a section each (分流规则, 分应用代理,
// 规则库), then 流量 (IP 归属查询), 运行诊断, 设计 and 版本与更新.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import '../update_ui.dart';
import '../widgets.dart';
import 'design_page.dart';
import 'logs_page.dart';
import 'per_app_page.dart';
import 'split_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  void _push(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      listenable: AppState.instance,
      builder: (context, _) {
        final s = AppState.instance;
        return SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHeader(title: '设置'),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom + 104,
                  ),
                  children: [
                    const _SectionLabel('外观与主题'),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SegmentedControl<String>(
                            values: const ['auto', 'light', 'dark'],
                            labels: const ['自动', '浅色', '深色'],
                            value: s.themeMode,
                            onChanged: s.setThemeMode,
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 62,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: yamabikoPalettes.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 4),
                              itemBuilder: (context, i) {
                                final p = yamabikoPalettes[i];
                                return _PaletteDot(
                                  palette: p,
                                  selected: p.id == s.palette,
                                  onTap: () => s.setPalette(p.id),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const _SectionLabel('分流与代理'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Column(
                          children: [
                            _Entry(
                              icon: Icons.alt_route,
                              title: '分流规则',
                              subtitle: '域名规则 · 通道 · 实时连接',
                              onTap: () => _push(const SplitPage()),
                            ),
                            const Divider(height: 1, indent: 16, endIndent: 16),
                            _Entry(
                              icon: Icons.apps_outlined,
                              title: '分应用代理',
                              subtitle: _perAppLine(s),
                              onTap: () => _push(const PerAppPage()),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const _SectionLabel('省电'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          value: s.batterySaver,
                          onChanged: s.setBatterySaver,
                          title: const Text(
                            '省电模式',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '可选：单路径 · 关 FEC · 不跳端口 · 停用 ip-api（会降速）；默认关，后台也保持满速',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                    const _SectionLabel('流量'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          value: s.ipLookup,
                          onChanged: s.setIpLookup,
                          title: const Text(
                            'IP 归属查询',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: const Text(
                            '把没有域名的地址交给 ip-api.com 标注归属，离线时退回只显示 IP',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ),
                    const _SectionLabel('运行诊断'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: _Entry(
                          icon: Icons.bug_report_outlined,
                          title: '诊断日志',
                          onTap: () => _push(const LogsPage()),
                        ),
                      ),
                    ),
                    const _SectionLabel('设计'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: _Entry(
                          icon: Icons.tune,
                          title: '设计参数',
                          subtitle: '圆角 · 间距 · 字号 · 阴影 · 玻璃材质，随时可调',
                          onTap: () => _push(const DesignPage()),
                        ),
                      ),
                    ),
                    const _SectionLabel('版本与更新'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                          ),
                          leading: Icon(
                            Icons.system_update_outlined,
                            color: YamabikoColors.green,
                            size: 22,
                          ),
                          title: const Text(
                            '检查更新',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            updateLine(s),
                            style: TextStyle(
                              fontSize: 12,
                              color: YamabikoColors.muted(context),
                            ),
                          ),
                          trailing: s.updateChecking
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  Icons.chevron_right,
                                  color: YamabikoColors.muted(context),
                                ),
                          onTap: s.updateChecking
                              ? null
                              : () => onUpdateTap(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Center(
                      child: Text(
                        'Marmot v$kAppVersion',
                        style: TextStyle(
                          fontSize: 13,
                          color: YamabikoColors.muted(context),
                        ),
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

/// A settings row: leading icon, title, optional subtitle, chevron.
class _Entry extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _Entry({
    required this.icon,
    required this.title,
    this.subtitle = '',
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
      subtitle: subtitle.isEmpty
          ? null
          : Text(
              subtitle,
              style: TextStyle(
                fontSize: 12,
                color: YamabikoColors.muted(context),
              ),
            ),
      trailing: Icon(Icons.chevron_right, color: YamabikoColors.muted(context)),
      onTap: onTap,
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

/// One palette swatch: a colour dot over its name, a ring when picked. Seven
/// of them fit one row (they used to be a 4-row grid of cards).
class _PaletteDot extends StatelessWidget {
  final YamabikoPalette palette;
  final bool selected;
  final VoidCallback onTap;
  const _PaletteDot({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? YamabikoColors.green : Colors.transparent,
                  width: 2.5,
                ),
              ),
              padding: const EdgeInsets.all(3),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.accent,
                  shape: BoxShape.circle,
                ),
                child: selected
                    ? const Icon(Icons.check, size: 14, color: Colors.white)
                    : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              palette.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? YamabikoColors.green
                    : YamabikoColors.muted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _perAppLine(AppState s) {
  if (s.perAppMode == 'off' || s.perApp.isEmpty) return '关闭 · 全部应用走隧道';
  return s.perAppMode == 'allow'
      ? '仅选中的 ${s.perApp.length} 个应用走隧道'
      : '${s.perApp.length} 个应用不走隧道';
}
