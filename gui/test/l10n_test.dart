// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/l10n.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/settingspage.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart'
    show bigWindow, flowsJson, logLines, namesJson, nodesJson, statusJson;

final _call = RegExp(r'(?<![A-Za-z0-9_$.])tr\(');

/// Every tr( call in [source], by line, with the text it is given: its string
/// literals joined, as Dart joins adjacent ones, and their escapes read. The
/// text is null where it is not plain literals -- a variable, a raw string, an
/// interpolation -- and so cannot be looked up in a table.
List<(int, String?)> trCalls(String source) {
  final out = <(int, String?)>[];
  for (final m in _call.allMatches(source)) {
    var i = m.end;
    final parts = <String>[];
    var plain = true;
    while (true) {
      while (i < source.length && ' \t\r\n'.contains(source[i])) {
        i++;
      }
      if (i >= source.length || (source[i] != "'" && source[i] != '"')) break;
      final quote = source[i++];
      final text = StringBuffer();
      while (i < source.length && source[i] != quote) {
        if (source[i] == r'\' && i + 1 < source.length) {
          final c = source[i + 1];
          text.write(switch (c) { 'n' => '\n', 't' => '\t', _ => c });
          i += 2;
        } else {
          if (source[i] == r'$' || source[i] == '\n') plain = false;
          text.write(source[i++]);
        }
      }
      i++;
      parts.add(text.toString());
    }
    final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
    out.add((line, parts.isEmpty || !plain ? null : parts.join()));
  }
  return out;
}

Set<String> placeholders(String text) =>
    {for (final m in RegExp(r'\{(\w+)\}').allMatches(text)) m.group(1)!};

void main() {
  late Directory settings;
  setUpAll(() {
    // Choosing a language saves it: into a directory of this test's own, not
    // over the user's settings.
    settings = Directory.systemTemp.createTempSync('yamabiko-l10n-test');
    settingsDir = settings.path;
  });
  tearDownAll(() {
    settingsDir = null;
    settings.deleteSync(recursive: true);
  });
  tearDown(() => lang.value = Lang.en);

  test('the scan reads what tr() is given, and flags what it cannot check', () {
    const source = r'''
a(tr('One'));
b(tr('Two '
    "parts", {'n': 1}));
c(tr('It\'s\n{x}'));
d(tr(name));
e(tr('Now $x'));
f(str('not a call'), x.tr('nor this'));
g(tr(r'raw'));
''';
    expect(trCalls(source), [
      (1, 'One'),
      (2, 'Two parts'),
      (4, "It's\n{x}"),
      (5, null),
      (6, null),
      (8, null),
    ]);
  });

  test(
      'every text the panel puts through tr() has an entry in each language, '
      'and every entry is used', () {
    expect(tables.keys.toSet(), {Lang.zh, Lang.ja},
        reason: 'every language but English has a table');
    final used = <String>{};
    final problems = <String>[];
    final files = Directory('lib')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        // The table itself, and tr's own definition.
        .where((f) => !f.path.endsWith('l10n.dart'));
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      for (final (line, text) in trCalls(f.readAsStringSync())) {
        if (text == null) {
          problems.add('$name:$line: tr() is not given plain string literals');
          continue;
        }
        used.add(text);
        for (final t in tables.entries) {
          if (!t.value.containsKey(text)) {
            problems.add(
                '$name:$line: nothing in ${t.key.name} for ${jsonEncode(text)}');
          }
        }
      }
    }
    for (final t in tables.entries) {
      for (final k in t.value.keys) {
        if (!used.contains(k)) {
          problems
              .add('the ${t.key.name} entry for ${jsonEncode(k)} is not used');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
    // The scan found the panel's texts, joined and unescaped as Dart reads
    // them: one written across several literals, one with a line break.
    expect(
        used,
        containsAll([
          'Changing to {name} …',
          'yamabiko does not answer at\n{address}',
          'The most specific rule wins: an exact name, then the longest '
              'suffix, then a keyword.',
        ]));
  });

  test('each translation has the placeholders its English has', () {
    for (final t in tables.entries) {
      for (final e in t.value.entries) {
        expect(placeholders(e.value), placeholders(e.key),
            reason: '${t.key.name}: ${e.key}');
        expect(e.value.trim(), isNotEmpty, reason: '${t.key.name}: ${e.key}');
      }
    }
    // A table is another language, not the English again: but for the few
    // texts that are the same in both (a file name, an example), each entry
    // differs from its key.
    for (final t in tables.entries) {
      final same = t.value.entries.where((e) => e.key == e.value).length;
      expect(same, lessThan(10), reason: t.key.name);
    }
  });

  test('placeholders are filled in, in each language', () {
    expect(tr('Move to {name}', {'name': 'osaka'}), 'Move to osaka');
    expect(tr('{name} · {n} connections finishing', {'name': 'tokyo', 'n': 2}),
        'tokyo · 2 connections finishing');
    lang.value = Lang.ja;
    expect(tr('Move to {name}', {'name': 'osaka'}), 'osaka へ乗り換え');
    expect(tr('Changing to {name} …', {'name': 'せんだい'}), 'せんだい へ乗り換え中…');
    expect(
        tr(
            'Now at {name}, in {secs} s. {n} connections under way '
            'finish at {from}.',
            {'name': 'osaka', 'secs': '0.3', 'from': 'tokyo', 'n': 2}),
        'osaka に乗り換えました（0.3 秒）。進行中の接続 2 件は tokyo で完了します。');
    // A value goes in as it is, never read as another placeholder.
    expect(tr('Move to {name}', {'name': r'{n} $1 \0'}), r'{n} $1 \0 へ乗り換え');
    // A placeholder given no value stays, so that the gap shows.
    expect(tr('Move to {name}'), '{name} へ乗り換え');
    // A text the table does not have shows in English.
    expect(tr('not in any table, {x}', {'x': 1}), 'not in any table, 1');
    lang.value = Lang.zh;
    expect(tr('Move to {name}', {'name': 'osaka'}), '换乘到 osaka');
    expect(tr('{name} · {n} connections finishing', {'name': 'tokyo', 'n': 2}),
        'tokyo · 2 个连接尚未结束');
    expect(tr('not in any table, {x}', {'x': 1}), 'not in any table, 1');
  });

  test('the chosen language is kept, and English used until one is chosen',
      () async {
    final file = File(settingsFile('lang'));
    expect(file.path, startsWith(settings.path));
    if (file.existsSync()) file.deleteSync();
    // Nothing chosen: English, whatever the system speaks and whatever was
    // set before.
    lang.value = Lang.ja;
    await loadLang();
    expect(lang.value, Lang.en);

    for (final l in Lang.values) {
      saveLang(l);
      expect(file.readAsStringSync(), l.name);
      lang.value = l == Lang.en ? Lang.zh : Lang.en;
      await loadLang();
      expect(lang.value, l);
    }

    file.writeAsStringSync('tlh');
    await loadLang();
    expect(lang.value, Lang.en, reason: 'a language the panel does not speak');

    expect(parseLang(' ja\n'), Lang.ja);
    expect(parseLang('zh'), Lang.zh);
    expect(parseLang(''), isNull);
    // The picker offers them in this order, each in its own words.
    expect(Lang.values, [Lang.en, Lang.zh, Lang.ja]);
    expect(langNames, {Lang.en: 'English', Lang.zh: '中文', Lang.ja: '日本語'});
  });

  testWidgets(
      'the panel changes language at once, an open dialog included, and back',
      (tester) async {
    bigWindow(tester);
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      final body = switch (r.url.path) {
        '/status' => statusJson(tracks: true, hops: true),
        '/nodes' => nodesJson,
        '/names' => namesJson,
        '/logs' => {
            'last': logLines.length,
            'lines': [
              for (var i = 0; i < logLines.length; i++)
                {'n': i + 1, 'text': logLines[i]}
            ]
          },
        '/connections' => const [],
        '/flows' => flowsJson(1),
        '/socks/keys' => const {
            'listen': '0.0.0.0:1080',
            'keys': [
              {'name': 'phone', 'links': <String>[]}
            ]
          },
        _ => const <String, dynamic>{},
      };
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
          headers: {'content-type': 'application/json'});
    }));
    addTearDown(api.close);
    await tester.pumpWidget(
        YamabikoApp(home: HomeShell(api: api, findLauncher: false)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    /// The other of the names page's two lists, whose words must fit as well.
    Future<void> theRules(WidgetTester tester) async {
      await tester.tap(find.descendant(
          of: find.byType(SegmentedButton<bool>),
          matching: find.textContaining(tr('Rules'))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('add-rule')), findsOneWidget);
    }

    Finder pill(String text) =>
        find.descendant(of: find.byType(CorePill), matching: find.text(text));
    // The settings have a section for each kind of thing: each is opened, in
    // both ways it uses the tunnel, so that its words are laid out too.
    Future<void> everySection(WidgetTester tester) async {
      for (final section in SettingsSection.values) {
        await tester.tap(find.byKey(ValueKey('to:${section.name}')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        if (section == SettingsSection.mode) {
          final modes = find.byKey(const ValueKey('set:mode'));
          expect(modes, findsOneWidget);
          for (final segment in [1, 0]) {
            await tester.tap(find
                .descendant(of: modes, matching: find.byType(Text))
                .at(segment));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 50));
          }
        }
      }
      await tester.tap(find.byKey(const ValueKey('to:servers')));
      await tester.pump();
    }

    void inEnglish() {
      expect(find.text('Service status'), findsOneWidget);
      expect(find.widgetWithText(TopTab, 'Settings'), findsOneWidget);
      expect(pill('In service'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Check'), findsOneWidget);
      expect(find.text('2 of 4 in service'), findsOneWidget);
      expect(find.text('運行状況'), findsNothing);
    }

    void inJapanese() {
      expect(find.text('運行状況'), findsOneWidget);
      expect(find.widgetWithText(TopTab, '設定'), findsOneWidget);
      expect(pill('運行中'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '確認'), findsOneWidget);
      expect(find.text('運行中 2 / 4'), findsOneWidget);
      expect(find.text('Service status'), findsNothing);
      expect(find.text('Settings'), findsNothing);
      // What the core names is shown as it names it.
      expect(
          tester.widget<Text>(find.byKey(const ValueKey('station-name'))).data,
          'tokyo');
      expect(find.text('56 ms'), findsOneWidget);
    }

    inEnglish();
    lang.value = Lang.ja;
    await tester.pump();
    inJapanese();

    // Every page, in Japanese: the test's font gives each character a full
    // em, as Japanese text has, so a page whose words no longer fit fails
    // here with an overflow.
    for (final (tab, text) in [
      (1, 'アプリ別ルーティング'),
      (2, '最近 7'),
      (3, '接続不可 2'),
      (4, 'ログを検索'),
      (5, 'キーを作成'),
      (6, 'パスワードを共有する出口'),
      (0, '運行状況'),
    ]) {
      await tester.tap(find.byType(TopTab).at(tab));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(text), findsOneWidget, reason: 'tab $tab');
      if (tab == 6) await everySection(tester);
      if (tab == 2) await theRules(tester);
    }

    // Every page in Chinese too.
    lang.value = Lang.zh;
    await tester.pump();
    expect(find.text('运行状况'), findsOneWidget);
    expect(pill('运行中'), findsOneWidget);
    expect(find.text('Service status'), findsNothing);
    for (final (tab, text) in [
      (1, '按应用分流'),
      (2, '最近 7'),
      (3, '连不上 2'),
      (4, '在日志中查找'),
      (5, '生成密钥'),
      (6, '共用一个密码的出口'),
      (0, '运行状况'),
    ]) {
      await tester.tap(find.byType(TopTab).at(tab));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text(text), findsOneWidget, reason: 'tab $tab');
      if (tab == 6) await everySection(tester);
      if (tab == 2) await theRules(tester);
    }

    lang.value = Lang.en;
    await tester.pump();
    inEnglish();

    // The same through the menu in the bar, where each language stands in
    // its own words: the choice applies at once and is written down.
    final saved = File(settingsFile('lang'));
    Future<void> choose(String name) async {
      await tester.tap(find.byKey(const ValueKey('lang-menu')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      for (final n in ['English', '中文', '日本語']) {
        expect(find.text(n), findsOneWidget, reason: 'the menu offers $n');
      }
      await tester.tap(find.text(name));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await choose('日本語');
    expect(lang.value, Lang.ja);
    expect(saved.readAsStringSync(), 'ja');
    inJapanese();
    await choose('中文');
    expect(lang.value, Lang.zh);
    expect(saved.readAsStringSync(), 'zh');
    expect(find.text('运行状况'), findsOneWidget);
    await choose('English');
    expect(lang.value, Lang.en);
    expect(saved.readAsStringSync(), 'en');
    inEnglish();

    // A dialog that is open is re-worded with the page under it.
    await tester.tap(find.byTooltip('Line colour'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Night service'), findsOneWidget);
    saveLang(Lang.ja);
    await tester.pump();
    expect(find.text('夜間運行'), findsOneWidget);
    expect(find.text('Night service'), findsNothing);
    inJapanese();
    saveLang(Lang.en);
    await tester.pump();
    expect(find.text('Night service'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    inEnglish();
    await tester.pumpWidget(const SizedBox());
  });
}
