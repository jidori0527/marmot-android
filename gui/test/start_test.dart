// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yamabiko_gui/core.dart';
import 'package:yamabiko_gui/firststart.dart';
import 'package:yamabiko_gui/logs.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow, statusJson;

/// Everything done to start yamabiko, in place of doing it.
class Starter extends CoreLauncher {
  final List<String> did;
  final void Function()? up;
  final bool able;
  String? fails;
  Starter(this.did,
      {super.first, super.service, this.up, this.able = true, this.fails})
      : super('core', 'config');

  void _do(String what) {
    if (fails != null) throw StartFailed(fails!);
    did.add(what);
    up?.call();
  }

  @override
  bool get canBeService => able && !service;
  @override
  Future<String> home() async => 'jp';
  @override
  Future<String> version() async => '310.40';
  @override
  Future<void> start() async => _do('start');
  @override
  Future<CoreLauncher> install({String? from}) async {
    _do('install $from');
    return Starter(did, service: true, up: up);
  }

  @override
  Future<CoreLauncher?> remove() async {
    did.add('remove');
    return Starter(did);
  }

  @override
  Future<CoreLauncher> begin(String pasted,
      {required String home, required bool withSystem}) async {
    _do('begin $pasted $home $withSystem');
    return Starter(did, service: withSystem, up: up);
  }
}

void main() {
  late List<String> did;
  late Map<String, dynamic> status;
  late bool alive;
  late Api api;
  setUp(() {
    did = [];
    alive = false;
    status = statusJson();
    api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (!alive) throw http.ClientException('connection refused');
      if (r.url.path == '/status') {
        return http.Response(jsonEncode(status), 200);
      }
      if (r.method == 'POST') did.add('POST ${r.url.path}?${r.url.query}');
      return http.Response('[]', 200);
    }));
    addTearDown(api.close);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(WidgetTester tester, CoreLauncher? launcher) async {
    bigWindow(tester);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(api: api, launcher: launcher, findLauncher: false)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('a link pasted is all a first start takes', (tester) async {
    final l = Starter(did, first: true, up: () => alive = true)
      ..fails = 'this link has no password';
    await open(tester, l);
    expect(find.byType(FirstStart), findsOneWidget);
    final begin = find.byKey(const ValueKey('first-begin'));
    expect(tester.widget<FilledButton>(begin).onPressed, isNull,
        reason: 'nothing is pasted yet');
    await tester.enterText(
        find.byKey(const ValueKey('first-link')), ' tsubasa://pw@a:1 \n');
    await tester.pump();
    await tester.tap(begin);
    await settle(tester);
    // Refused: what was pasted is still there to be put right.
    expect(find.text('this link has no password'), findsOneWidget);
    expect(find.text(' tsubasa://pw@a:1 \n'), findsOneWidget);
    l.fails = null;
    await tester.tap(begin);
    await settle(tester);
    expect(did, ['begin tsubasa://pw@a:1 jp true'],
        reason: 'the country of this machine, and with Windows');
    expect(find.byType(FirstStart), findsNothing);
    expect(find.byType(StationSign), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('where it cannot start with the system, none is offered',
      (tester) async {
    await open(tester, Starter(did, first: true, able: false));
    expect(find.byKey(const ValueKey('with-system')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a start is as it was, or makes a service of what there is',
      (tester) async {
    await open(tester, Starter(did));
    await tester.tap(find.text('Start service'));
    await settle(tester);
    expect(did, ['start']);
    await tester.pump(const Duration(seconds: 7)); // it did not come up
    await tester.tap(find.byKey(const ValueKey('with-system')));
    await tester.pump();
    alive = true;
    await tester.tap(find.text('Start service'));
    await settle(tester);
    expect(did, ['start', 'install config']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the menu says whether it starts with Windows, and changes it',
      (tester) async {
    alive = true;
    status
      ..['service'] = {'auto': true}
      ..['version'] = '310.40';
    await open(tester, Starter(did, service: true));
    Future<void> choose(String what) async {
      await tester.tap(find.byKey(const ValueKey('core-menu')));
      await settle(tester);
      await tester.tap(find.text(what));
      await settle(tester);
    }

    expect(find.byType(RestartNotice), findsNothing);
    await choose('Start with Windows');
    expect(did, ['POST /service?auto=0']);
    // Another version beside the panel is offered to it.
    status['version'] = '310.34';
    await settle(tester);
    expect(find.text('Version 310.40 is beside this panel, and 310.34 runs.'),
        findsOneWidget);
    await tester.tap(find.text('Update'));
    await settle(tester);
    expect(did.last, 'install null');
    await choose('Remove from the services of Windows');
    expect(did.last, 'remove');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('while no server has answered, the board says which it waits for',
      (tester) async {
    alive = true;
    status['waiting'] = {'name': 'tokyo', 'problem': 'no answer'};
    await open(tester, null);
    expect(find.text('Connecting to tokyo'), findsOneWidget);
    expect(find.text('no answer'), findsOneWidget);
    expect(find.text('Connecting'), findsOneWidget);
    expect(find.byType(ServiceTile), findsWidgets,
        reason: 'another can be chosen');
    status.remove('waiting');
    await settle(tester);
    expect(find.text('Connecting to tokyo'), findsNothing);
    expect(find.text('In service'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('when yamabiko is gone, the log is what it left on disk',
      (tester) async {
    var gone = true;
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(
            body: LogsView(
                read: (after) async => gone
                    ? throw 'refused'
                    : LogPage(1, [if (after < 1) const LogLine(1, 'up again')]),
                onDisk: () async => ['panic: as a bug would']))));
    await settle(tester);
    expect(find.textContaining('panic: as a bug would'), findsOneWidget);
    gone = false;
    await settle(tester);
    expect(find.textContaining('up again'), findsOneWidget);
    expect(find.textContaining('panic: as a bug would'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
