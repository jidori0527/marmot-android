// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yamabiko_gui/flowspage.dart';
import 'package:yamabiko_gui/namespage.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow;

/// yamabiko as the page sees it: [flows] at [at], and what it was told.
class FakeFlows {
  int at = 0;
  List<Map<String, dynamic>> flows = [];
  bool sorted = true;
  List<String> rules = [
    'cidr,192.0.2.0/24,direct',
    'suffix,other.example,proxy'
  ];
  final List<String> did = [];

  Widget page() => MaterialApp(
      theme: buildTheme(const Look(0, false)),
      home: Scaffold(
          body: FlowsView(
              read: () async =>
                  FlowPage.fromJson({'at_ms': at, 'flows': flows}),
              cut: (name) async => did.add('cut $name'),
              sorted: () async => sorted,
              tryName: (name) async => ('foreign', 'probe'),
              getFields: () async => {
                    'route_rules': [...rules],
                    'lanes': {'media': 'osaka'}
                  },
              saveFields: (f) async {
                rules = [for (final r in f['route_rules'] as List) '$r'];
                did.add('save');
                return 'saved';
              })));
}

Map<String, dynamic> flow(String id, String app, String name,
        {String? site,
        String addr = '192.0.2.1:443',
        String exit = 'tokyo',
        String lane = '',
        int up = 0,
        int down = 0,
        String problem = '',
        String from = ''}) =>
    {
      'id': id,
      'proto': 'tcp',
      'app': app,
      'name': name,
      'site': site ?? name,
      'addr': addr,
      'exit': exit,
      'lane': lane,
      'counted': exit.isNotEmpty,
      'up': up,
      'down': down,
      'age_ms': 1000,
      'idle_ms': 0,
      'problem': problem,
      'from': from
    };

void main() {
  late FakeFlows core;
  setUp(() => core = FakeFlows());

  Future<void> second(WidgetTester tester) async {
    core.at += 1000;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> open(WidgetTester tester) async {
    bigWindow(tester);
    await tester.pumpWidget(core.page());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
  }

  /// The programs and sites listed, from the top.
  List<String> listed(WidgetTester tester) {
    final titles = find.byWidgetPredicate((w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('flow:'));
    final found = [
      for (final w in tester.widgetList<Text>(titles))
        (tester.getTopLeft(find.byWidget(w)).dy, w.data!)
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, t) in found) t];
  }

  testWidgets('programs by how busy they are, and what each is connected to',
      (tester) async {
    core.flows = [
      flow('1', 'chat.exe', 'chat.example', exit: ''),
      flow('2', 'browser.exe', 'www.video.example', site: 'video.example'),
      flow('3', 'browser.exe', 'img.video.example', site: 'video.example'),
      flow('4', 'browser.exe', 'mail.example', exit: 'osaka', lane: 'media'),
      flow('5', '', '', addr: '203.0.113.9:80', from: '192.168.1.77'),
    ];
    await open(tester);
    for (var i = 1; i <= 7; i++) {
      core.flows[1]['down'] = i * 250000; // 2 Mbit/s
      core.flows[3]['up'] = i * 12500;
      await second(tester);
    }
    // The extension of a program says nothing, and a machine is its address.
    expect(listed(tester), ['browser', 'chat', '192.168.1.77']);
    expect(find.text('video.example, mail.example'), findsOneWidget);
    expect(find.text('↓ 2.0 Mbit/s   ↑ 100 kbit/s'), findsOneWidget);
    expect(find.text('Tunnel 4'), findsOneWidget);
    expect(find.text('Direct 1'), findsNWidgets(1));
    expect(find.textContaining('Not reached'), findsNothing);

    await tester.tap(find.text('browser'));
    await tester.pump();
    expect(listed(tester),
        ['browser', 'video.example', 'mail.example', 'chat', '192.168.1.77']);
    expect(find.text('osaka · media'), findsOneWidget);
    expect(find.text('2.0 Mbit/s'), findsNWidgets(2),
        reason: 'the program and the site that has it');

    await tester.tap(find.text('Direct 1'));
    await tester.pump();
    expect(listed(tester), ['chat']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what is looked for is shown, sites and all', (tester) async {
    core.flows = [
      flow('1', 'browser.exe', 'www.video.example', site: 'video.example'),
      flow('2', 'browser.exe', 'mail.example'),
      flow('3', 'game.exe', '', addr: '203.0.113.9:7000'),
    ];
    await open(tester);
    Future<void> look(String text) async {
      await tester.enterText(find.byKey(const ValueKey('conn-find')), text);
      await tester.pump();
    }

    await look('VIDEO');
    expect(listed(tester), ['browser', 'www.video.example']);
    await look(':7000');
    expect(listed(tester), ['game', '203.0.113.9:7000']);
    await look('zebra');
    expect(find.text('no connection matches'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('what could not be reached is said, and shown by itself',
      (tester) async {
    core.flows = [
      flow('1', 'browser.exe', 'fine.example'),
      flow('2', 'browser.exe', 'gone.example', problem: 'stream: reset'),
      flow('3', 'updater.exe', 'far.example', exit: '', problem: 'no answer'),
      flow('4', 'updater.exe', 'far.example', exit: ''),
    ];
    await open(tester);
    expect(find.text('Not reached 1'), findsNWidgets(2),
        reason: 'said of each program while its sites are not shown');
    await tester.tap(find.text('Not reached 2'));
    await tester.pump();
    expect(listed(tester).toSet(),
        {'browser', 'gone.example', 'updater', 'far.example'});
    expect(find.text('the server could not reach it'), findsOneWidget);
    expect(find.text('no answer'), findsOneWidget);
    // Put right, there is nothing left to show by itself.
    core.flows = [core.flows[0]];
    await second(tester);
    expect(listed(tester), ['browser']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a site is sent another way from its row, at once',
      (tester) async {
    core.flows = [
      flow('1', 'browser.exe', 'www.video.example', site: 'video.example'),
      flow('2', 'browser.exe', '', addr: '203.0.113.9:80'),
    ];
    await open(tester);
    await tester.tap(find.text('browser'));
    await tester.pump();
    expect(find.byIcon(Icons.arrow_drop_down), findsOneWidget,
        reason: 'an address without a name has no rule to change');
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    expect(find.text('video.example and all under it'), findsOneWidget);
    await tester.tap(find.text('media').last);
    await tester.pumpAndSettle();
    expect(core.did, ['save', 'cut video.example']);
    expect(core.rules, [
      'cidr,192.0.2.0/24,direct',
      'suffix,video.example,media',
      'suffix,other.example,proxy'
    ]);
    expect(find.text('video.example → media'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('where names are not sorted, the ways are only shown',
      (tester) async {
    core
      ..sorted = false
      ..flows = [flow('1', 'browser.exe', 'www.video.example')];
    await open(tester);
    await tester.tap(find.text('browser'));
    await tester.pump();
    expect(find.byType(WayChip), findsOneWidget);
    expect(find.byIcon(Icons.arrow_drop_down), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing changes places under the pointer', (tester) async {
    core.flows = [
      flow('1', 'a.exe', 'x.example'),
      flow('2', 'b.exe', 'y.example')
    ];
    await open(tester);
    Future<void> busy(int i, int seconds) async {
      for (var n = 0; n < seconds; n++) {
        core.flows[i]['down'] = (core.flows[i]['down'] as int) + 1000000;
        await second(tester);
      }
    }

    await busy(0, 7);
    expect(listed(tester), ['a', 'b']);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('a')));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await busy(1, 12);
    expect(listed(tester), ['a', 'b'], reason: 'the pointer is over them');
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await busy(1, 7);
    expect(listed(tester), ['b', 'a']);
    await tester.pumpWidget(const SizedBox());
  });
}
