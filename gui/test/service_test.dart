// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/core.dart';
import 'package:yamabiko_gui/logs.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow, statusJson;

/// A core that can be stopped and started: it answers while [alive].
class FakeCore {
  bool alive = true;
  int quits = 0;
  final List<String> asked = [];
  late final Api api =
      Api('http://127.0.0.1:9301', client: MockClient((r) async {
    asked.add('${r.method} ${r.url.path}');
    if (!alive) throw http.ClientException('connection refused');
    switch (r.url.path) {
      case '/status':
        return http.Response(jsonEncode(statusJson()), 200);
      case '/quit':
        if (r.method != 'POST') return http.Response('', 405);
        quits++;
        alive = false;
        return http.Response('stopping\n', 200);
      case '/config/fields':
        return http.Response(r.method == 'POST' ? 'saved' : '{}', 200);
    }
    return http.Response('[]', 200);
  }));
}

class FakeLauncher extends CoreLauncher {
  int started = 0;
  void Function()? onStart;
  FakeLauncher() : super('core', 'config');

  @override
  Future<void> start() async {
    started++;
    onStart?.call();
  }
}

Widget shell(FakeCore core,
        {CoreLauncher? launcher, DateTime Function() now = DateTime.now}) =>
    MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(
            api: core.api, now: now, launcher: launcher, findLauncher: false));

DashboardView dashOf(WidgetTester tester) =>
    tester.widget<DashboardView>(find.byType(DashboardView));

Future<void> openMenu(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('core-menu')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test(
      'a chart scale is the next round figure, and never magnifies an idle line',
      () {
    double bits(double bytes) => bytes * 8;
    expect(bits(chartScale(0)), 100e3);
    expect(bits(chartScale(100e3 / 8)), 100e3);
    expect(bits(chartScale(100e3 / 8 + 1)), 200e3);
    expect(bits(chartScale(450e3 / 8)), 500e3);
    expect(bits(chartScale(500e3 / 8)), 500e3);
    expect(bits(chartScale(510e3 / 8)), 1e6);
    expect(bits(chartScale(2.5e6)), 20e6);
    expect(bits(chartScale(70e6 / 8)), 100e6);
    expect(const RateChart([(10.0, 3e6), (2e6, 1.0)]).scale, 50e6 / 8);
  });

  testWidgets('three polls without an answer take the figures down, not one',
      (tester) async {
    bigWindow(tester);
    final core = FakeCore();
    addTearDown(core.api.close);
    await tester.pumpWidget(shell(core));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(dashOf(tester).status, isNotNull);

    core.alive = false;
    for (var miss = 1; miss <= 2; miss++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
      expect(dashOf(tester).status, isNotNull, reason: 'miss $miss');
      expect(find.text('No contact'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(dashOf(tester).status, isNull);
    expect(find.text('Service suspended'), findsOneWidget);

    // An answer in between starts the count again.
    core.alive = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(dashOf(tester).status, isNotNull);
    core.alive = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(dashOf(tester).status, isNotNull,
        reason: 'two misses after an answer');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the pill stops yamabiko, and the board says it was stopped here',
      (tester) async {
    bigWindow(tester);
    final core = FakeCore();
    addTearDown(core.api.close);
    var at = DateTime(2026, 1, 1, 12);
    await tester.pumpWidget(shell(core, now: () => at));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    at = at.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1)); // a second poll: a rate
    await tester.pump(const Duration(milliseconds: 50));
    expect(dashOf(tester).history, isNotEmpty);

    await openMenu(tester);
    expect(find.text('Stop service'), findsOneWidget);
    // Nothing beside the panel to start again with: no restart offered.
    expect(find.text('Restart service'), findsNothing);
    expect(core.quits, 0, reason: 'opening the menu stops nothing');
    await tester.tap(find.text('Stop service'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(core.quits, 1);
    expect(core.asked.where((a) => a.endsWith('/quit')), ['POST /quit']);
    expect(dashOf(tester).status, isNull);
    expect(find.text('Service stopped'), findsOneWidget);
    expect(find.text('yamabiko was stopped from this panel.'), findsOneWidget);
    expect(dashOf(tester).history, isEmpty,
        reason: 'the next run does not draw on from this one');
    expect(find.textContaining('connection refused'), findsNothing);
    // Nothing left to stop: the pill is no menu now.
    expect(find.byKey(const ValueKey('core-menu')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('restart stops yamabiko, waits for it to be gone, starts it once',
      (tester) async {
    bigWindow(tester);
    final core = FakeCore();
    addTearDown(core.api.close);
    final launcher = FakeLauncher();
    var aliveAtStart = true;
    launcher.onStart = () {
      aliveAtStart = core.alive;
      core.alive = true;
    };
    await tester.pumpWidget(shell(core, launcher: launcher));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await openMenu(tester);
    await tester.tap(find.text('Restart service'));
    await tester.pump();
    expect(launcher.started, 0, reason: 'not before the old one is gone');
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(core.quits, 1);
    expect(launcher.started, 1);
    expect(aliveAtStart, isFalse,
        reason: 'started while the old one still answered');
    expect(dashOf(tester).status, isNotNull);
    expect(find.text('Service stopped'), findsNothing);
    expect(find.text('In service'), findsOneWidget);

    // If it then dies by itself, that is a failure, not the stop from before.
    core.alive = false;
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Service suspended'), findsOneWidget);
    expect(find.text('Service stopped'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a core that will not stop is not started a second time',
      (tester) async {
    bigWindow(tester);
    final launcher = FakeLauncher();
    var quits = 0;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/quit') {
        quits++;
        return http.Response('stopping\n', 200); // and goes on answering
      }
      if (r.url.path == '/status') {
        return http.Response(jsonEncode(statusJson()), 200);
      }
      return http.Response('[]', 200);
    }));
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(api: api, launcher: launcher, findLauncher: false)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await openMenu(tester);
    await tester.tap(find.text('Restart service'));
    await tester.pump();
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(quits, 1);
    expect(launcher.started, 0);
    expect(find.textContaining('still answers'), findsOneWidget);
    expect(dashOf(tester).status, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('saved settings wait for a restart, and the panel says so',
      (tester) async {
    bigWindow(tester);
    final core = FakeCore();
    addTearDown(core.api.close);
    final launcher = FakeLauncher()..onStart = () => core.alive = true;
    await tester.pumpWidget(shell(core, launcher: launcher));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(RestartNotice), findsNothing);

    await tester.tap(find.widgetWithText(TopTab, 'Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(core.asked, contains('POST /config/fields'));
    expect(find.byType(RestartNotice), findsOneWidget);

    // Put off, it goes; saved again, it is back.
    await tester.tap(find.byTooltip('Later'));
    await tester.pump();
    expect(find.byType(RestartNotice), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(RestartNotice), findsOneWidget);

    await tester.tap(find.descendant(
        of: find.byType(RestartNotice),
        matching: find.text('Restart service')));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(core.quits, 1);
    expect(launcher.started, 1);
    expect(find.byType(RestartNotice), findsNothing,
        reason: 'restarted: nothing waits any more');
    await tester.pumpWidget(const SizedBox());
  });

  group('nodes', () {
    // yamabiko running on n1 of three nodes: its status lists n1 alone, its
    // check all three.
    (Api, List<String>, void Function(bool)) nodeCore() {
      final asked = <String>[];
      var alive = true;
      final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
        asked.add(
            '${r.method} ${r.url.path}${r.url.hasQuery ? '?${r.url.query}' : ''}');
        if (!alive) throw http.ClientException('connection refused');
        switch (r.url.path) {
          case '/status':
            final j = statusJson();
            j['exits'] = ['n1'];
            j['active'] = 'n1';
            return http.Response(jsonEncode(j), 200);
          case '/nodes':
            return http.Response(
                jsonEncode([
                  for (final (name, ok) in [
                    ('n1', true),
                    ('n2', true),
                    ('n3', false)
                  ])
                    {
                      'name': name,
                      'server': '$name.example:443',
                      'ok': ok,
                      'rtt_ms': 40
                    }
                ]),
                200);
          case '/switch':
            return http.Response(
                'yamabiko starts on "${r.url.queryParameters['exit']}" the next time it starts',
                202);
          case '/quit':
            alive = false;
            return http.Response('stopping\n', 200);
        }
        return http.Response('[]', 200);
      }));
      return (api, asked, (v) => alive = v);
    }

    Future<void> open(WidgetTester tester, Api api,
        {CoreLauncher? launcher}) async {
      bigWindow(tester);
      await tester.pumpWidget(MaterialApp(
          theme: buildTheme(const Look(0, false)),
          home: HomeShell(api: api, launcher: launcher, findLauncher: false)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets(
        'every node is on the board, the others marked as a restart away',
        (tester) async {
      final (api, asked, _) = nodeCore();
      addTearDown(api.close);
      await open(tester, api);
      final tiles =
          tester.widgetList<ServiceTile>(find.byType(ServiceTile)).toList();
      expect(tiles.map((t) => t.name), ['n1', 'n2', 'n3']);
      expect(tiles.map((t) => t.inUse), [true, false, false]);
      expect(tiles[1].detail, '40 ms · restart');
      expect(tiles[2].detail, 'no answer · restart');
      expect(tiles[2].service, Service.suspended);
      expect(tiles[0].detail, '40 ms',
          reason: 'the one in use is not a restart away');

      // Asked and called off: nothing is recorded.
      await tester.tap(find.byKey(const ValueKey('node:n2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Move to n2'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(asked.where((a) => a.startsWith('POST')), isEmpty);

      // With nothing to restart it by, the panel records the choice and says
      // that it waits.
      await tester.tap(find.byKey(const ValueKey('node:n2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Record'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          asked.where((a) => a.startsWith('POST')), ['POST /switch?exit=n2']);
      expect(find.byType(RestartNotice), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'with yamabiko beside the panel, moving to a node restarts on it',
        (tester) async {
      final (api, asked, setAlive) = nodeCore();
      addTearDown(api.close);
      final launcher = FakeLauncher()..onStart = () => setAlive(true);
      await open(tester, api, launcher: launcher);
      await tester.tap(find.byKey(const ValueKey('node:n2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Restart on n2'));
      await tester.pump();
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      final posts = asked.where((a) => a.startsWith('POST')).toList();
      expect(posts, ['POST /switch?exit=n2', 'POST /quit'],
          reason: 'recorded first, then restarted');
      expect(launcher.started, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a refusal to record restarts nothing', (tester) async {
      var quits = 0;
      final launcher = FakeLauncher();
      final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
        switch (r.url.path) {
          case '/status':
            final j = statusJson();
            j['exits'] = ['n1'];
            j['active'] = 'n1';
            return http.Response(jsonEncode(j), 200);
          case '/nodes':
            return http.Response(
                jsonEncode([
                  {'name': 'n1', 'server': 'a:1', 'ok': true, 'rtt_ms': 1},
                  {'name': 'n2', 'server': 'b:1', 'ok': true, 'rtt_ms': 1}
                ]),
                200);
          case '/switch':
            return http.Response('unknown exit n2', 400);
          case '/quit':
            quits++;
            return http.Response('stopping\n', 200);
        }
        return http.Response('[]', 200);
      }));
      addTearDown(api.close);
      await open(tester, api, launcher: launcher);
      await tester.tap(find.byKey(const ValueKey('node:n2')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Restart on n2'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(quits, 0);
      expect(launcher.started, 0);
      expect(find.textContaining('could not move: unknown exit n2'),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets(
      'the subscription the config remembers is shown, and fetched again',
      (tester) async {
    bigWindow(tester);
    const address = 'https://sub.example/list?token=t&x=1';
    const fetchedAt = '2026-12-11T19:04:05Z';
    final posts = <Uri>[];
    var saved = 0;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config/fields') {
        return http.Response(
            jsonEncode({
              'sub_url': address,
              'sub_updated': fetchedAt,
              'sub_nodes': ['tsubasa://a@h:1#n1', 'tsubasa://b@h:2#n2'],
            }),
            200);
      }
      if (r.url.path == '/subscription' && r.method == 'POST') {
        posts.add(r.url);
        return http.Response('2 nodes from the subscription', 200);
      }
      return http.Response('[]', 200);
    }));
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(body: SettingsView(api: api, onSaved: () => saved++))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('Subscription'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('sub-url')))
            .controller!
            .text,
        address);
    expect(tester.widget<Text>(find.byKey(const ValueKey('sub-state'))).data,
        '2 nodes from it, last fetched ${whenText(fetchedAt)}');
    expect(posts, isEmpty, reason: 'opening the dialog fetches nothing');
    await tester.tap(find.widgetWithText(FilledButton, 'Update'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(posts.length, 1);
    expect(posts.single.queryParameters['url'], address,
        reason: 'the address arrives whole, its own query included');
    expect(saved, 1);
    expect(
        find.textContaining('2 nodes from the subscription'), findsOneWidget);

    // Cancelled, nothing is fetched.
    await tester.tap(find.text('Subscription'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(posts.length, 1);
    await tester.pumpWidget(const SizedBox());
  });

  test('a time from the core reads as this machine keeps time', () {
    final t = DateTime.utc(2026, 12, 11, 19, 4, 5).toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    expect(whenText('2026-12-11T19:04:05Z'),
        '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}');
    expect(whenText(''), 'never');
    expect(whenText('soon'), 'never');
  });

  testWidgets('without yamabiko beside the panel the notice only tells',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home:
            Scaffold(body: RestartNotice(onRestart: null, onDismiss: () {}))));
    expect(find.text('Restart service'), findsNothing);
    expect(find.textContaining('Restart yamabiko'), findsOneWidget);
  });

  group('the log page', () {
    Widget page(Future<LogPage> Function(int) read, {int keep = 2000}) =>
        MaterialApp(
            theme: buildTheme(const Look(0, false)),
            home: Scaffold(body: LogsView(read: read, keep: keep)));
    String count(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('log-count'))).data!;

    test('a line gives up its time of day', () {
      expect(const LogLine(1, '2026/12/12 04:16:37 yamabiko: up').parts,
          ('04:16:37', 'yamabiko: up'));
      expect(const LogLine(1, '2026/12/12 04:16:37.123456 x').parts,
          ('04:16:37', 'x'));
      expect(
          const LogLine(1, 'panic: no stamp').parts, ('', 'panic: no stamp'));
    });

    testWidgets('reads on from the last line it was given', (tester) async {
      bigWindow(tester);
      final asked = <int>[];
      var last = 2;
      var lines = const [
        LogLine(1, '2026/12/12 04:16:37 yamabiko: tunnel up'),
        LogLine(2, '2026/12/12 04:16:38 yamabiko: control plane'),
      ];
      await tester.pumpWidget(page((after) async {
        asked.add(after);
        // As yamabiko answers: a number beyond its newest line gets the lot.
        final from = after > last ? 0 : after;
        return LogPage(last, lines.where((l) => l.n > from).toList());
      }));
      await tester.pump();
      expect(asked, [0]);
      expect(count(tester), '2 lines');
      expect(
          find.textContaining('tunnel up', findRichText: true), findsOneWidget);

      last = 3;
      lines = [
        ...lines,
        const LogLine(3, '2026/12/12 04:16:40 yamabiko: third')
      ];
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(asked, [0, 2]);
      expect(count(tester), '3 lines');

      // Nothing new: nothing added twice.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(asked, [0, 2, 3]);
      expect(count(tester), '3 lines');

      // yamabiko was started again and counts from one: its log replaces the
      // old one instead of being added under it.
      last = 1;
      lines = const [LogLine(1, '2026/12/12 05:00:00 yamabiko: a new run')];
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(count(tester), '1 line');
      expect(
          find.textContaining('tunnel up', findRichText: true), findsNothing);
      expect(
          find.textContaining('a new run', findRichText: true), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'finds lines, keeps a bounded number, and says when it cannot read',
        (tester) async {
      bigWindow(tester);
      var fail = false;
      var sent = false;
      await tester.pumpWidget(page((after) async {
        if (fail) throw 'HTTP 503';
        if (sent) return const LogPage(5, []);
        sent = true;
        return const LogPage(5, [
          LogLine(1, 'one handshake'),
          LogLine(2, 'two'),
          LogLine(3, 'three Handshake'),
          LogLine(4, 'four'),
          LogLine(5, 'five'),
        ]);
      }, keep: 4));
      await tester.pump();
      expect(count(tester), '4 lines', reason: 'the oldest is let go');
      expect(find.textContaining('one handshake', findRichText: true),
          findsNothing);

      await tester.enterText(
          find.byKey(const ValueKey('log-filter')), 'HANDSHAKE');
      await tester.pump();
      expect(count(tester), '1 of 4 lines');
      expect(find.textContaining('three Handshake', findRichText: true),
          findsOneWidget);
      expect(find.textContaining('four', findRichText: true), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('log-filter')), 'zebra');
      await tester.pump();
      expect(find.text('no line matches'), findsOneWidget);

      fail = true;
      await tester.enterText(find.byKey(const ValueKey('log-filter')), '');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(count(tester), 'no contact');
      expect(find.textContaining('five', findRichText: true), findsOneWidget,
          reason: 'what was read stays readable');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
