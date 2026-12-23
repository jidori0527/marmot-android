// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/devicespage.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/theme.dart';

import 'board_test.dart' show bigWindow;

/// A key in the form the core makes them, and no one's.
const sampleKey =
    'yb_0123456789ABCDEFGHJKMNPQRSTVWXYZ0123456789ABCDEFGHJKMNPQRS';

/// The links the core gives for a key on a machine with one address.
List<String> linksOf(String name, [String host = '192.168.1.20']) => [
      'socks5://$name:$sampleKey@$host:1080',
      'http://$name:$sampleKey@$host:1080',
    ];

/// GET /socks/keys as the core answers it.
Map<String, dynamic> keysJson(List<String> names,
        {String listen = '0.0.0.0:1080', bool links = true}) =>
    {
      'listen': listen,
      'keys': [
        for (final n in names)
          {'name': n, 'links': links ? linksOf(n) : const <String>[]}
      ],
    };

/// The core, as far as the page asks it.
class Fake {
  List<String> names;
  String listen;
  final made = <String>[], revoked = <String>[];
  final codes = <(String, int)>[];
  final Uint8List png = File('test/qr-sample.png').readAsBytesSync();
  Fake(this.names, {this.listen = '0.0.0.0:1080'});

  DeviceKeys get keys => DeviceKeys.fromJson(keysJson(names,
      listen: listen, links: listen.isNotEmpty && !listen.startsWith('127.')));

  Widget page() => MaterialApp(
      theme: buildTheme(const Look(0, false)),
      home: Scaffold(
          body: DevicesView(
        load: () async => keys,
        add: (n) async {
          if (names.contains(n)) {
            throw 'there is a key named "$n" already: revoke it first to make '
                'a new one';
          }
          made.add(n);
          names = [...names, n]..sort();
          return keys;
        },
        revoke: (n) async {
          revoked.add(n);
          names = names.where((e) => e != n).toList();
          return keys;
        },
        qr: (n, i) async {
          codes.add((n, i));
          return png;
        },
      )));
}

String noteOf(WidgetTester t) =>
    t.widget<Text>(find.byKey(const ValueKey('devices-note'))).data!;

void main() {
  test('what the core says of the entry and its keys is read', () {
    final k = DeviceKeys.fromJson(keysJson(['phone', 'tv']));
    expect(k.listen, '0.0.0.0:1080');
    expect(k.keys.map((e) => e.name), ['phone', 'tv']);
    expect(k.keys.first.links, linksOf('phone'));
    expect(k.hasEntry, isTrue);
    expect(k.thisMachineOnly, isFalse);
    // Nothing configured: no entry, no keys, and no crash on what is absent.
    final none = DeviceKeys.fromJson(const {});
    expect(none.hasEntry, isFalse);
    expect(none.keys, isEmpty);
    for (final (listen, alone) in [
      ('127.0.0.1:1080', true),
      ('127.8.9.10:1080', true),
      ('[::1]:1080', true),
      ('localhost:1080', true),
      ('LocalHost:1080', true),
      ('0.0.0.0:1080', false),
      ('192.168.1.20:1080', false),
      ('[::]:1080', false),
      ('[fd00::1]:1080', false),
    ]) {
      expect(DeviceKeys(listen, const []).thisMachineOnly, alone,
          reason: listen);
    }
  });

  test('a link is taken apart, and shown with its key covered', () {
    final p = LinkParts.parse(linksOf('phone')[0])!;
    expect((p.scheme, p.user, p.key, p.host, p.port),
        ('socks5', 'phone', sampleKey, '192.168.1.20', 1080));
    expect(p.protocol, 'SOCKS5');
    expect(LinkParts.parse(linksOf('phone')[1])!.protocol, 'HTTP');
    final six = LinkParts.parse('socks5://tv:$sampleKey@[fd00::1]:1080')!;
    expect((six.host, six.port), ('fd00::1', 1080));
    expect(six.covered, 'socks5://tv:yb_0123••••••••@[fd00::1]:1080');
    // The covered form keeps the start that tells keys apart, and no more.
    expect(coverKey(sampleKey), 'yb_0123••••••••');
    expect(p.covered.contains(sampleKey.substring(7)), isFalse);
    expect(coverKey('short'), '•••••');
    expect(LinkParts.parse('not a link'), isNull);
    expect(LinkParts.parse('socks5://192.168.1.20:1080'), isNull);
    expect(LinkParts.parse('socks5://phone:key@192.168.1.20'), isNull);
  });

  testWidgets('a key opens on its code and what to type, the key covered',
      (tester) async {
    bigWindow(tester);
    final f = Fake(['phone', 'tv']);
    await tester.pumpWidget(f.page());
    await tester.pump();
    expect(
        tester.widget<Text>(find.byKey(const ValueKey('devices-entry'))).data,
        'SOCKS5 entry at 0.0.0.0:1080');
    expect(find.text('2 devices'), findsOneWidget);
    expect(find.byKey(const ValueKey('devices-no-entry')), findsNothing);
    expect(find.byKey(const ValueKey('devices-loopback')), findsNothing);
    // Closed, a card shows no key and asks for no code.
    expect(find.byKey(const ValueKey('device-key')), findsNothing);
    expect(f.codes, isEmpty);

    await tester.tap(find.text('tv'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.codes, [('tv', 0)]);
    final code =
        tester.widget<Image>(find.byKey(const ValueKey('device-code')));
    expect((code.image as MemoryImage).bytes, f.png);
    expect(find.text('192.168.1.20'), findsOneWidget);
    expect(find.text('1080'), findsOneWidget);
    SelectableText key() =>
        tester.widget<SelectableText>(find.byKey(const ValueKey('device-key')));
    expect(key().data, 'yb_0123••••••••');
    expect(find.text(sampleKey), findsNothing);

    await tester.tap(find.byKey(const ValueKey('show-key')));
    await tester.pump();
    expect(key().data, sampleKey);
    await tester.tap(find.byKey(const ValueKey('show-key')));
    await tester.pump();
    expect(key().data, 'yb_0123••••••••');

    // The other protocol is the other link, with a code of its own.
    expect(find.text('SOCKS5 · 192.168.1.20'), findsOneWidget);
    await tester.tap(find.text('HTTP · 192.168.1.20'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(f.codes, [('tv', 0), ('tv', 1)]);
    // A code fetched once is not fetched again on the way back.
    await tester.tap(find.text('SOCKS5 · 192.168.1.20'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(f.codes, [('tv', 0), ('tv', 1)]);

    // Opening another key closes this one, and shows that key covered again.
    await tester.tap(find.byKey(const ValueKey('show-key')));
    await tester.pump();
    await tester.tap(find.text('phone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.codes.last, ('phone', 0));
    expect(key().data, 'yb_0123••••••••');
    expect(find.byKey(const ValueKey('device-key')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the link and the key are copied whole', (tester) async {
    bigWindow(tester);
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add('${(call.arguments as Map)['text']}');
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
    final f = Fake(['phone']);
    await tester.pumpWidget(f.page());
    await tester.pump();
    await tester.tap(find.text('phone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('copy-link')));
    await tester.pump();
    expect(noteOf(tester), 'The link is copied.');
    await tester.tap(find.byKey(const ValueKey('copy-key')));
    await tester.pump();
    expect(noteOf(tester), 'The key is copied.');
    expect(copied, [linksOf('phone')[0], sampleKey]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a key is made for a name the core will take, and opens',
      (tester) async {
    bigWindow(tester);
    final f = Fake([]);
    await tester.pumpWidget(f.page());
    await tester.pump();
    expect(find.text('No keys yet.'), findsOneWidget);
    expect(noteOf(tester),
        'The first key closes the entry to every device that has none.');

    // A name the core would refuse is not sent to it.
    for (final bad in ['', 'my phone', 'tv!', 'テレビ', 'a' * 65]) {
      await tester.enterText(find.byKey(const ValueKey('device-name')), bad);
      await tester.tap(find.byKey(const ValueKey('make-key')));
      await tester.pump();
      expect(noteOf(tester), startsWith('A name is letters, digits'),
          reason: 'name "$bad"');
    }
    expect(f.made, isEmpty);

    await tester.enterText(
        find.byKey(const ValueKey('device-name')), ' living-room_tv ');
    await tester.tap(find.byKey(const ValueKey('make-key')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.made, ['living-room_tv']);
    expect(noteOf(tester), 'The key for living-room_tv is ready to use.');
    expect(find.text('No keys yet.'), findsNothing);
    expect(find.text('1 devices'), findsOneWidget);
    // Its card is open on the code, and the name is cleared for the next.
    expect(f.codes, [('living-room_tv', 0)]);
    expect(find.byKey(const ValueKey('device-code')), findsOneWidget);
    expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('device-name')))
            .controller!
            .text,
        '');

    // A key in plain sight on one card does not leave the next one made in
    // plain sight too.
    await tester.tap(find.byKey(const ValueKey('show-key')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('device-name')), 'phone');
    await tester.tap(find.byKey(const ValueKey('make-key')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.made, ['living-room_tv', 'phone']);
    expect(f.codes.last, ('phone', 0));
    expect(
        tester
            .widget<SelectableText>(find.byKey(const ValueKey('device-key')))
            .data,
        'yb_0123••••••••');

    // What the core refuses is said as the core says it.
    await tester.enterText(
        find.byKey(const ValueKey('device-name')), 'living-room_tv');
    await tester.tap(find.byKey(const ValueKey('make-key')));
    await tester.pump();
    expect(noteOf(tester), contains('there is a key named "living-room_tv"'));
    expect(f.made, ['living-room_tv', 'phone']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a key is revoked only once that is confirmed', (tester) async {
    bigWindow(tester);
    final f = Fake(['phone', 'tv']);
    await tester.pumpWidget(f.page());
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('revoke-tv')));
    await tester.pump();
    expect(find.text('Revoke the key of tv?'), findsOneWidget);
    expect(
        find.text('The device is shut out within seconds. The other keys '
            'stay as they are.'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.revoked, isEmpty);
    expect(find.byKey(const ValueKey('device-tv')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('revoke-tv')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('confirm-revoke')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.revoked, ['tv']);
    expect(find.byKey(const ValueKey('device-tv')), findsNothing);
    expect(find.byKey(const ValueKey('device-phone')), findsOneWidget);
    expect(noteOf(tester), 'The key of tv is revoked.');

    // The last key: revoking it opens the entry to every device again, and
    // the question says so.
    await tester.tap(find.byKey(const ValueKey('revoke-phone')));
    await tester.pump();
    expect(
        find.text('This is the last key. With no keys, any device on this '
            'network may use the entry without one.'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-revoke')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(f.revoked, ['tv', 'phone']);
    expect(find.text('No keys yet.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the page says when devices cannot reach the entry',
      (tester) async {
    bigWindow(tester);
    // A network adapter: no entry at all.
    var f = Fake(['phone'], listen: '');
    await tester.pumpWidget(f.page());
    await tester.pump();
    expect(find.byKey(const ValueKey('devices-no-entry')), findsOneWidget);
    expect(find.byKey(const ValueKey('devices-loopback')), findsNothing);
    expect(
        tester.widget<Text>(find.byKey(const ValueKey('devices-entry'))).data,
        'no SOCKS5 entry');
    // Its keys are still there to revoke, with no address to give.
    await tester.tap(find.text('phone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('device-no-links')), findsOneWidget);
    expect(find.byKey(const ValueKey('device-code')), findsNothing);
    expect(f.codes, isEmpty);
    await tester.pumpWidget(const SizedBox());

    // An entry on this machine alone.
    f = Fake(['phone'], listen: '127.0.0.1:1080');
    await tester.pumpWidget(f.page());
    await tester.pump();
    expect(find.byKey(const ValueKey('devices-loopback')), findsOneWidget);
    expect(find.byKey(const ValueKey('devices-no-entry')), findsNothing);
    expect(find.textContaining('The entry listens at 127.0.0.1:1080'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a key made elsewhere shows up, and one revoked elsewhere goes',
      (tester) async {
    bigWindow(tester);
    final f = Fake(['phone']);
    await tester.pumpWidget(f.page());
    await tester.pump();
    await tester.tap(find.text('phone'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('device-code')), findsOneWidget);
    // yamabiko -new-key tv, on the command line; then phone's key taken out
    // of the file by hand.
    f.names = ['phone', 'tv'];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byKey(const ValueKey('device-tv')), findsOneWidget);
    expect(find.byKey(const ValueKey('device-code')), findsOneWidget);
    f.names = ['tv'];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('device-phone')), findsNothing);
    expect(find.byKey(const ValueKey('device-code')), findsNothing);
    // A key of the same name made later is another key: its card is closed.
    f.names = ['phone', 'tv'];
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('device-phone')), findsOneWidget);
    expect(find.byKey(const ValueKey('device-code')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  test('the keys are read, made and revoked through the control plane',
      () async {
    final seen = <String>[];
    final client = MockClient((r) async {
      seen.add('${r.method} ${r.url.path} '
          '${jsonEncode(r.url.queryParameters)}');
      if (r.url.path == '/socks/qr') {
        return http.Response.bytes([137, 80, 78, 71], 200,
            headers: {'content-type': 'image/png'});
      }
      if (r.url.queryParameters['name'] == 'bad name') {
        return http.Response("a key's name is letters, digits, - and _\n", 400);
      }
      return http.Response(jsonEncode(keysJson(['phone'])), 200,
          headers: {'content-type': 'application/json'});
    });
    final api = Api('http://127.0.0.1:9301', client: client);
    addTearDown(api.close);

    expect((await api.socksKeys()).keys.single.name, 'phone');
    await api.socksKeys('POST', 'tv & more');
    await api.socksKeys('DELETE', 'tv');
    expect(await api.socksQr('tv & more', 1), [137, 80, 78, 71]);
    expect(seen, [
      'GET /socks/keys {}',
      'POST /socks/keys {"name":"tv & more"}',
      'DELETE /socks/keys {"name":"tv"}',
      'GET /socks/qr {"name":"tv & more","i":"1"}',
    ]);
    // A refusal is thrown as the core worded it.
    await expectLater(api.socksKeys('POST', 'bad name'),
        throwsA("a key's name is letters, digits, - and _"));
  });
}
