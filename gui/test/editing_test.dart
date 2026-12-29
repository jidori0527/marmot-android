// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
//
// What was typed and not saved is not lost by looking at another page, and a
// save changes what was changed and nothing that was saved elsewhere since.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yamabiko_gui/editing.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow, fieldsJson, namesJson, statusJson;

/// The whole panel over a core that keeps the configuration it is sent.
class Panel {
  Map<String, dynamic> fields = {...fieldsJson};
  String file = 'paths = 4\n';
  int reads = 0;
  int? failRead; // the read of the fields, by its number, that fails
  late final Api api;

  Panel() {
    api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      final post = r.method == 'POST';
      switch (r.url.path) {
        case '/config/fields':
          if (post) {
            fields = {
              'defaults': fieldsJson['defaults'],
              ...jsonDecode(r.body)
            };
            return http.Response('saved', 200);
          }
          if (++reads == failRead) return http.Response('gone', 500);
          return http.Response(jsonEncode(fields), 200);
        case '/config':
          if (post) file = r.body;
          return http.Response(post ? 'saved' : file, 200);
        case '/connections':
          return http.Response(
              jsonEncode([
                for (final app in ['steam.exe', 'game.exe', '', 'steam.exe'])
                  {'proto': 'tcp', 'local': '10.9.0.2:1', 'app': app}
              ]),
              200);
        case '/names':
          return http.Response.bytes(utf8.encode(jsonEncode(namesJson)), 200);
        case '/status':
          return http.Response(jsonEncode(statusJson()), 200);
      }
      return http.Response('[]', 200);
    }));
  }

  Future<void> open(WidgetTester tester) async {
    bigWindow(tester, const Size(1280, 2400));
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(api: api, findLauncher: false)));
    await settle(tester);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> go(WidgetTester tester, int tab) async {
    await tester.tap(find.byType(TopTab).at(tab));
    await settle(tester);
  }

  /// Whether the tab says its page has something to save.
  bool marked(WidgetTester tester, int tab) =>
      tester.widget<TopTab>(find.byType(TopTab).at(tab)).unsaved;
}

Finder setting(String key) => find.byWidgetPredicate((w) =>
    w.key is ValueKey<String> &&
    (w.key as ValueKey<String>).value.startsWith('set:$key'));

// What goes with a letter to make a shortcut (editing.dart).
final commandKey = Platform.isMacOS
    ? LogicalKeyboardKey.metaLeft
    : LogicalKeyboardKey.controlLeft;

void main() {
  test('what was changed is put into the configuration as it is by then', () {
    expect(
        withChanges({
          'a': 1,
          'b': [2],
          'elsewhere': 'new',
          'gone': 1
        }, read: {
          'a': 1,
          'b': [1],
          'elsewhere': 'old',
          'gone': 1
        }, edited: {
          'a': 5,
          'b': [1],
          'elsewhere': 'old',
          'more': true
        }),
        {
          'a': 5,
          'b': [2],
          'elsewhere': 'new',
          'more': true
        });
  });

  testWidgets(
      'what was typed stays while another page is looked at, and is saved '
      'over nothing that was saved there', (tester) async {
    final p = Panel();
    await p.open(tester);
    await p.go(tester, 6);
    await tester.tap(find.byKey(const ValueKey('to:wire')));
    await p.settle(tester);
    await tester.enterText(setting('max_rate'), '30M');

    // On the names page, meanwhile, a rule is added and saved.
    await p.go(tester, 2);
    expect([for (var i = 0; i < 7; i++) p.marked(tester, i)],
        [false, false, false, false, false, false, true]);
    await tester.enterText(
        find.byKey(const ValueKey('try-name')), 'added.example');
    await tester.pump();
    await tester.tap(find.textContaining('Rules'));
    await p.settle(tester);
    await tester.tap(find.byKey(const ValueKey('add-rule')));
    await p.settle(tester);
    await tester.tap(find.byKey(const ValueKey('save-rules')));
    await p.settle(tester);
    expect(p.fields['route_rules'], contains('suffix,added.example,direct'));
    expect(p.fields['max_rate'], isNull);

    // The settings are where they were left. Ctrl+S saves them.
    await p.go(tester, 6);
    expect(find.text('30M'), findsWidgets);
    expect(p.marked(tester, 2), isFalse);
    await tester.tap(setting('max_rate'));
    await tester.sendKeyDownEvent(commandKey);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(commandKey);
    await p.settle(tester);
    expect(p.fields['max_rate'], '30M');
    expect(p.fields['route_rules'], contains('suffix,added.example,direct'));
    expect(p.fields['route_rules'], contains('cidr,198.51.100.0/24,work'));

    // With nothing to save the page is let go, and read again.
    await p.go(tester, 0);
    expect(p.marked(tester, 6), isFalse);
    final reads = p.reads;
    await p.go(tester, 6);
    expect(p.reads, reads + 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'the file as text keeps what was typed too, and is not written over '
      'what was saved since it was read', (tester) async {
    final p = Panel();
    await p.open(tester);
    await p.go(tester, 6);
    await tester.tap(find.text('Raw TOML'));
    await p.settle(tester);
    final text = find.byWidgetPredicate((w) => w is TextField && w.expands);
    await tester.enterText(text, 'paths = 8\n');
    await p.go(tester, 0);
    expect(p.marked(tester, 6), isTrue);
    await p.go(tester, 6);
    expect(tester.widget<TextField>(text).controller!.text, 'paths = 8\n');

    p.file = 'paths = 4\nmtu = 1400\n'; // saved elsewhere
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await p.settle(tester);
    expect(p.file, 'paths = 4\nmtu = 1400\n');
    expect(find.textContaining('changed elsewhere'), findsOneWidget);
    await tester.tap(find.text('Reload'));
    await p.settle(tester);
    expect(tester.widget<TextField>(text).controller!.text, p.file);
    await tester.enterText(text, 'paths = 8\nmtu = 1400\n');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await p.settle(tester);
    expect(p.file, 'paths = 8\nmtu = 1400\n');
    await p.go(tester, 0);
    expect(p.marked(tester, 6), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a save that could not be read again is what the next goes by',
      (tester) async {
    final p = Panel()..fields['max_rate'] = '10M';
    await p.open(tester);
    await p.go(tester, 6);
    await tester.tap(find.byKey(const ValueKey('to:wire')));
    await p.settle(tester);
    Future<void> save(String rate) async {
      await tester.enterText(setting('max_rate'), rate);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await p.settle(tester);
    }

    p.failRead = p.reads + 2; // the first is of the save itself
    await save('30M');
    expect(p.fields['max_rate'], '30M');
    expect(find.textContaining('load failed'), findsOneWidget);
    await save('10M'); // as it was when it was last read
    expect(p.fields['max_rate'], '10M');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an application is picked from those with a connection now',
      (tester) async {
    final p = Panel();
    await p.open(tester);
    await p.go(tester, 1);
    await tester.tap(find.text('Add app'));
    await p.settle(tester);
    // game.exe is on the board already.
    expect(find.widgetWithText(ActionChip, 'game.exe'), findsNothing);
    await tester.tap(find.widgetWithText(ActionChip, 'steam.exe'));
    await p.settle(tester);
    expect(find.text('steam.exe'), findsOneWidget);
    // Not saved yet: kept, and said on the tab.
    await p.go(tester, 0);
    expect(p.marked(tester, 1), isTrue);
    await p.go(tester, 1);
    expect(find.text('steam.exe'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await p.settle(tester);
    expect(p.fields['apps_direct'], ['game.exe', 'steam.exe']);
    await tester.pumpWidget(const SizedBox());
  });
}
