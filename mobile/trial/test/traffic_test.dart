import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_trial/app_state.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/pages/traffic_page.dart';

const _sample = '''
{
  "day": "2026-12-19",
  "up": 160,
  "down": 1020,
  "direct_up": 10,
  "direct_down": 20,
  "hours": [{"hour": 21, "up": 160, "down": 1020, "direct_up": 10, "direct_down": 20}],
  "hosts": [
    {"host": "chatgpt.com", "up": 150, "down": 1000, "direct_up": 0, "direct_down": 0},
    {"host": "dns.alidns.com", "up": 10, "down": 20, "direct_up": 10, "direct_down": 20, "cn": true},
    {"host": "mirrors.aliyun.com", "up": 100, "down": 200, "direct_up": 0, "direct_down": 0, "cn": true},
    {"host": "91.108.56.117", "up": 10, "down": 20, "direct_up": 0, "direct_down": 0, "label": "Telegram Messenger Network · AS62014"}
  ],
  "apps": [{"app": "Telegram", "up": 10, "down": 20}],
  "days": [
    {"day": "2026-12-18", "up": 1, "down": 2, "direct_up": 1, "direct_down": 2},
    {"day": "2026-12-19", "up": 160, "down": 1020, "direct_up": 10, "direct_down": 20}
  ]
}
''';

void main() {
  test('traffic snapshot decodes the control plane ledger', () {
    final t = TrafficSnapshot.tryDecode(_sample)!;
    expect(t.day, '2026-12-19');
    expect(t.total, 1180);
    expect(t.directTotal, 30);
    expect(t.proxyTotal, 1150);
    expect(t.hours.single.hour, 21);
    expect(t.hosts.first.host, 'chatgpt.com');
    expect(t.hosts.firstWhere((h) => h.host == 'dns.alidns.com').cn, true);
    expect(t.days.length, 2);
    expect(
      t.hosts.firstWhere((h) => h.host == '91.108.56.117').label,
      'Telegram Messenger Network · AS62014',
    );
    expect(t.apps.single.app, 'Telegram');
    expect(t.apps.single.total, 30);
  });

  test('a body that is not a ledger is refused', () {
    expect(TrafficSnapshot.tryDecode('{"error":"nope"}'), isNull);
    expect(TrafficSnapshot.tryDecode('not json'), isNull);
  });

  testWidgets('traffic page: totals, distribution and the folded 细目 index', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    AppState.instance.traffic = TrafficSnapshot.tryDecode(_sample);
    AppState.instance.nameRules = [];
    await tester.binding.setSurfaceSize(const Size(1080, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: const TrafficPage(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('流量'), findsOneWidget); // the page title
    expect(find.text('今日流量'), findsOneWidget);
    // 1180 bytes → 1.2 KB
    expect(find.text('1.2 KB'), findsWidgets);
    expect(find.text('流量分布'), findsOneWidget);
    expect(find.text('细目'), findsOneWidget);
    expect(find.text('域名排行'), findsOneWidget);
    expect(find.text('今日 4 个目的地 · 按流量'), findsOneWidget);
    expect(find.text('应用排行'), findsOneWidget);
    expect(find.text('今日 1 个应用 · 系统归属'), findsOneWidget);

    // 域名排行: every destination, with a search box.
    await tester.tap(find.text('域名排行'));
    await tester.pumpAndSettle();
    expect(find.text('chatgpt.com'), findsOneWidget);
    expect(find.text('Telegram Messenger Network · AS62014'), findsWidgets);
    expect(find.text('按域名或归属筛选（4 个目的地）'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 直连候选: the CN host still on the proxy is listed; the one already
    // direct is not. 设为直连 adds a direct name rule.
    await tester.tap(find.text('直连候选'));
    await tester.pumpAndSettle();
    expect(find.text('mirrors.aliyun.com'), findsOneWidget);
    expect(find.text('dns.alidns.com'), findsNothing);
    await tester.tap(find.text('设为直连'));
    await tester.pumpAndSettle();
    expect(
      AppState.instance.nameRules.any(
        (r) => r.value == 'mirrors.aliyun.com' && r.verdict == 'direct',
      ),
      isTrue,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // 直连节省 opens its own page.
    await tester.tap(find.text('直连节省'));
    await tester.pumpAndSettle();
    expect(find.text('直连节省（账本 2 天）'), findsOneWidget);
  });

  testWidgets('traffic page without a ledger says so', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppState.instance.traffic = null;
    await tester.binding.setSurfaceSize(const Size(1080, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: TrafficPage()));
    await tester.pumpAndSettle();
    expect(find.text('还没有流量数据'), findsOneWidget);
  });
}
