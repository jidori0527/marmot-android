// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/namespage.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow;
import 'names_test.dart' as names show Fake;

const String previewDir = String.fromEnvironment('PREVIEW');

const lanes = [
  Lane(name: 'media', exit: 'osaka', on: 'osaka', loss: 0.031),
  Lane(name: 'work', exit: 'kobe', closed: true, refused: 4),
  Lane(name: 'games', exit: 'sendai', on: 'tokyo'),
];

void main() {
  test('a status lists the lanes, and a lane is set through the core',
      () async {
    final s = Status.fromJson({
      'active': 'tokyo',
      'exits': ['tokyo', 'osaka'],
      'lanes': [
        {'name': 'media', 'exit': 'osaka', 'on': 'osaka', 'loss': 0.031},
        {'name': 'work', 'exit': 'kobe', 'closed': true, 'refused': 4},
      ],
    });
    expect(s.lanes.map((l) => l.name), ['media', 'work']);
    expect(s.lanes[0].service, Service.normal);
    expect(s.lanes[1].closed, isTrue);
    expect(s.lanes[1].service, Service.suspended);
    expect(
        Status.fromJson({
          'active': 'a',
          'exits': ['a']
        }).lanes,
        isEmpty);

    http.Request? asked;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      asked = r;
      return http.Response(
          jsonEncode({
            'active': 'tokyo',
            'exits': ['tokyo', 'osaka'],
            'lanes': [
              {'name': 'work', 'exit': 'osaka', 'on': 'osaka'}
            ],
          }),
          200);
    }));
    addTearDown(api.close);
    final after = await api.switchLane('work', 'osaka');
    expect(asked!.method, 'POST');
    expect(asked!.url.path, '/switch');
    expect(asked!.url.queryParameters, {'exit': 'osaka', 'lane': 'work'});
    expect(after.lanes.single.on, 'osaka');

    final deaf = Api('http://127.0.0.1:9301',
        client: MockClient((r) async => http.Response(
            'could not reach kobe (no session in 20s); still on osaka', 502)));
    addTearDown(deaf.close);
    await expectLater(deaf.switchLane('work', 'kobe'),
        throwsA(predicate((e) => '$e'.startsWith('could not reach'))));
  });

  testWidgets('the board shows each lane, and sets one to the node chosen',
      (tester) async {
    bigWindow(tester, const Size(900, 500));
    final set = <(String, String)>[];
    Widget board({String? busy}) => MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(
            body: Center(
                child: SizedBox(
                    width: 760,
                    child: RepaintBoundary(
                        key: const Key('lanes'),
                        child: LaneBoard(lanes,
                            exits: const ['tokyo', 'osaka', 'kobe'],
                            busy: busy,
                            onSet: (l, e) => set.add((l, e))))))));
    await tester.pumpWidget(board());
    expect(find.text('media'), findsOneWidget);
    // Each lane's words: what it is doing, then what its node loses, or what
    // the lane refused while it was closed.
    expect(find.text('In service  ·  3.1 % lost', findRichText: true),
        findsOneWidget);
    expect(
        find.text('Closed: kobe has not answered  ·  4 refused',
            findRichText: true),
        findsOneWidget);
    expect(find.text('At tokyo until sendai answers', findRichText: true),
        findsOneWidget);
    // And each drawn across its row as it stands: whole, closed, waiting.
    Service drawn(String lane) => (tester
            .widget<CustomPaint>(find.byKey(ValueKey('reach:$lane')))
            .painter! as ReachPainter)
        .service;
    expect(drawn('media'), Service.normal);
    expect(drawn('work'), Service.suspended);
    expect(drawn('games'), Service.delayed);
    // A node the configuration no longer lists is still shown as what the lane is set to.
    expect(find.text('sendai'), findsOneWidget);
    if (previewDir.isNotEmpty) {
      await tester.runAsync(() async {
        final b = tester.firstRenderObject<RenderRepaintBoundary>(
            find.byKey(const Key('lanes')));
        final img = await b.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$previewDir/lanes.png')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    await tester.tap(find.byKey(const ValueKey('lane:media')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('kobe').last);
    await tester.pumpAndSettle();
    expect(set, [('media', 'kobe')]);
    // The node it is set to already: nothing is asked.
    await tester.tap(find.byKey(const ValueKey('lane:media')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('osaka').last);
    await tester.pumpAndSettle();
    expect(set.length, 1);
    // While a lane is being set its choice gives way to a mark of work in hand, and the others wait.
    await tester.pumpWidget(board(busy: 'media'));
    await tester.pump();
    expect(find.byKey(const ValueKey('lane:media')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<String>>(
                find.byKey(const ValueKey('lane:work')))
            .onChanged,
        isNull);
  });

  testWidgets(
      'a rule may name a lane, and the page says which lane a name took',
      (tester) async {
    bigWindow(tester, const Size(1180, 1400));
    final f = names.Fake();
    f.fields = {
      'route_rules': ['suffix,example.org,media', 'suffix,example.com,direct'],
      'lanes': {'media': 'osaka', 'work': 'kobe'},
      'names_auto': true,
    };
    f.rep = NamesReport.fromJson({
      'enabled': true,
      'stats': <String, dynamic>{},
      'recent': [
        {
          'at': '2026-12-16T06:00:00Z',
          'name': 'www.example.org',
          'verdict': 'proxy',
          'lane': 'media',
          'by': 'suffix,example.org,media',
          'addrs': ['203.0.113.4'],
          'count': 2
        },
      ],
    });
    await tester.pumpWidget(f.page());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.text('Tunnel · media'), findsOneWidget);
    // The rule shows its lane, and the choice offers the lanes beside the verdicts.
    await tester.tap(find.text('Rules 2'));
    await tester.pumpAndSettle();
    final choice = find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == 'media');
    expect(choice, findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<String>>(choice)
            .items!
            .map((i) => i.value),
        ['direct', 'proxy', 'block', 'media', 'work']);
    // Edited and saved, the rule still names its lane.
    await tester.enterText(
        find.byKey(const ValueKey('rule-value-1')), 'example.net');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('save-rules')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(f.saved.single['route_rules'],
        ['suffix,example.org,media', 'suffix,example.net,direct']);
    expect(f.saved.single['lanes'], {'media': 'osaka', 'work': 'kobe'});
  });

  testWidgets('the form has each lane as a row, and writes them back',
      (tester) async {
    bigWindow(tester, const Size(1600, 2400));
    Map<String, dynamic>? posted;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config/fields' && r.method == 'POST') {
        posted = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response('saved', 200);
      }
      return http.Response(
          jsonEncode({
            'active': 'tokyo',
            'lanes': {'media': 'osaka'},
            'node_specs': [
              for (final n in ['tokyo', 'osaka', 'kobe'])
                {'name': n, 'server': '198.51.100.1:443', 'transport': 'udp'}
            ],
            'tun_mtu': 1380,
            'mtu': 1452,
            'fec_gen': 16,
            'fec_min': 1,
            'paths': 1,
          }),
          200);
    }));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('to:routing')));
    await tester.pumpAndSettle();
    Future<void> save() async {
      posted = null;
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
    }

    // The lane the file has: its name in a field, its server chosen.
    final names = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'name');
    expect(names, findsOneWidget);
    expect(tester.widget<TextField>(names).controller!.text, 'media');
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('lane-node:media')),
            matching: find.text('osaka')),
        findsOneWidget);
    // Another: a row with a name and no server is no lane, and nothing is
    // sent.
    await tester.tap(find.byKey(const ValueKey('add-lane')));
    await tester.pumpAndSettle();
    await tester.enterText(names.last, 'work');
    await tester.pumpAndSettle();
    await save();
    expect(posted, isNull);
    expect(find.text('A lane needs a name and a server.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lane-node:work')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('kobe').last);
    await tester.pumpAndSettle();
    await save();
    expect(posted?['lanes'], {'media': 'osaka', 'work': 'kobe'});
    // With none left the key goes, so the config has no [lanes].
    while (find.byTooltip('Remove').evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();
    }
    await save();
    expect(posted, isNotNull);
    expect(posted!.containsKey('lanes'), isFalse);
  });
}
