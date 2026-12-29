// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/settingspage.dart';

// Set with --dart-define=CORE_FORM=<the control address of a real yamabiko,
// http://ADDRESS or unix:PATH>,<its configuration file> to put the form over a real core: one run as a
// proxy with one exit named "a", which needs no rights. Skipped otherwise.
const String coreForm = String.fromEnvironment('CORE_FORM');

const link1 = 'tsubasa://pw1@203.0.113.10:443?obfs=tls#sendai';
const link2 =
    'tsubasa://pw2@203.0.113.7:443?look=quic&sni=www.example.org#tokyo';

/// A configuration as the core gives it to the form. Keys the file may leave
/// out are left out: names_*, streams_*, gateway_*, socks_*.
Map<String, dynamic> fields() => {
      'active': 'tokyo',
      'exits': <String>[],
      'nodes': [link1, link2],
      'node_specs': [
        {
          'name': 'sendai',
          'server': '203.0.113.10:443',
          'password': 'pw1',
          'transport': 'udp',
          'obfs': true,
          'obfs_prefix': 'tls',
          'sni': '',
          'look': ''
        },
        {
          'name': 'tokyo',
          'server': '203.0.113.7:443',
          'password': 'pw2',
          'transport': 'udp',
          'obfs': false,
          'obfs_prefix': '',
          'sni': 'www.example.org',
          'look': 'quic'
        },
      ],
      'has_password': true,
      'defaults': {
        'dns': ['1.1.1.1', '8.8.8.8'],
        'names_domestic': ['223.5.5.5', '119.29.29.29'],
        'names_probe': ['8.8.8.8', '8.8.4.4'],
        'names_subnet': '101.80.0.0/24',
        'names_serve_stale': '1h0m0s',
        'route_refresh': '24h0m0s',
        'countries': ['cn', 'jp', 'us'],
      },
      'tun_addr': '10.9.0.2/24',
      'tun': 'yamabiko0',
      'tun_mtu': 1380,
      'mtu': 1452,
      'mode': '',
      'socks_listen': '',
      'dns': ['1.1.1.1', '8.8.8.8'],
      'fec_enabled': true,
      'fec_gen': 16,
      'fec_min': 1,
      'fec_target': 0.007,
      'fec_harq': true,
      'cc_enabled': false,
      'obfs_enabled': true,
      'obfs_prefix': 'tls',
      'look': 'none',
      'look_name': '',
      'paths': 4,
      'transport': 'udp',
      'tcp_sni': '',
      'tcp_insecure': false,
      'policy': 'auto',
      'window': 'auto',
      'calibrate': true,
      'pmtu': true,
      'reorder': true,
      'keepalive': '15s',
      'hop': '10m',
      'report': '',
      'autotune': '',
      'verbose': false,
      'control': '127.0.0.1:9301',
      'metrics': '',
      'domestic': 'cn',
      'direct': ['192.168.0.0/16'],
      'route_ipv6': 'block',
      'lanes': {'work': 'tokyo'},
      'route_rules': ['suffix,example.org,work', 'cidr,198.51.100.0/24,work'],
      'sub_url': 'https://sub.example/list',
      'sub_updated': '2026-01-01T03:04:05Z',
      'sub_nodes': [link1],
    };

/// The form over a core that gives [given] and keeps what is sent to it.
class Form {
  Map<String, dynamic> given;
  final List<Map<String, dynamic>> sent = [];
  String? refuse; // what the core says of a form it will not take
  late final Api api;

  Form(this.given) {
    api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config/fields' && r.method == 'POST') {
        if (refuse != null) return http.Response(refuse!, 400);
        sent.add(jsonDecode(r.body) as Map<String, dynamic>);
        return http.Response('saved', 200);
      }
      return http.Response(jsonEncode(given), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
  }

  Future<void> open(WidgetTester tester,
      {Size size = const Size(1280, 2400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
  }

  Future<void> to(WidgetTester tester, SettingsSection s) async {
    await tester.tap(find.byKey(ValueKey('to:${s.name}')));
    await tester.pumpAndSettle();
  }

  Future<Map<String, dynamic>?> save(WidgetTester tester) async {
    final before = sent.length;
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    return sent.length > before ? sent.last : null;
  }
}

/// The control of the setting kept under [key], whichever read it shows.
Finder setting(String key) => find.byWidgetPredicate((w) {
      final k = w.key;
      return k is ValueKey<String> &&
          (k.value == 'set:$key' || k.value.startsWith('set:$key#'));
    });

/// The field of the setting kept under [key]: its text, as the form built it.
Finder fieldOf(String key) => find.descendant(
    of: setting(key), matching: find.byType(TextFormField), matchRoot: true);

/// The fields whose hint is [hint]: those of rows, which have no key each.
Finder hinted(String hint) => find
    .byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

Future<void> choose(WidgetTester tester, Finder dropdown, String item) async {
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

Future<void> addTo(WidgetTester tester, String key, String text) async {
  await tester.enterText(
      find.descendant(of: setting(key), matching: find.byType(TextField)),
      text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> takeOut(WidgetTester tester, String item) async {
  await tester.tap(find.descendant(
      of: find.widgetWithText(InputChip, item),
      matching: find.byIcon(Icons.clear)));
  await tester.pumpAndSettle();
}

String note(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('settings-note'))).data!;

void main() {
  test('what the file writes is taken apart for the controls', () {
    // A length of time: one unit, as a person writes it or as the program
    // does; two units are left as written.
    expect(durationParts('15s'), ('15', 's'));
    expect(durationParts('10m'), ('10', 'm'));
    expect(durationParts('1h0m0s'), ('1', 'h'));
    expect(durationParts('15m0s'), ('15', 'm'));
    expect(durationParts('0s'), ('0', 's'));
    expect(durationParts('1h30m'), isNull);
    expect(durationParts('soon'), isNull);
    expect(durationParts(''), isNull);
    // The sizes dropped.
    expect(windowParts('auto'), ('auto', '', ''));
    expect(windowParts('none'), ('none', '', ''));
    expect(windowParts('312-532'), ('range', '312', '532'));
    // A rule about addresses, whatever it calls its kind; a rule about
    // names is not one.
    final rule = addressRule('ip-cidr, 198.51.100.0/24 ,Work')!;
    expect((rule.a, rule.b), ('198.51.100.0/24', 'work'));
    expect(addressRule('suffix,example.org,work'), isNull);
    expect(addressRule('cidr,198.51.100.0/24'), isNull);
    // What a server's fields cannot make.
    Map<String, dynamic> node(Map<String, dynamic> over) => {
          'name': 'n',
          'server': '198.51.100.1:443',
          'transport': 'udp',
          'look': '',
          'sni': '',
          ...over
        };
    expect(nodeProblem(node({})), isNull);
    expect(nodeProblem(node({'name': ' '})), 'A server needs a name.');
    for (final server in ['198.51.100.1', '198.51.100.1:0', 'host:port']) {
      expect(nodeProblem(node({'server': server})),
          'The address is host:port, as in example.org:443.',
          reason: server);
    }
    expect(nodeProblem(node({'server': '[2001:db8::1]:443'})), isNull);
    expect(nodeProblem(node({'look': 'quic'})),
        'Name the site, as the server has it.');
    expect(nodeProblem(node({'look': 'quic', 'sni': 'a.example'})), isNull);
  });

  testWidgets('raw config cannot be saved before loading succeeds',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw = Completer<http.Response>();
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config') return raw.future;
      return http.Response(jsonEncode(<String, dynamic>{}), 200);
    }));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Raw TOML'));
    await tester.pump();
    FilledButton save() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'));
    expect(save().onPressed, isNull);
    raw.complete(http.Response('unavailable', 503));
    await tester.pumpAndSettle();
    expect(save().onPressed, isNull);
    expect(find.textContaining('load failed'), findsOneWidget);
  });

  testWidgets('a form that could not be read cannot be saved', (tester) async {
    final api = Api('http://127.0.0.1:9301',
        client: MockClient((r) async => http.Response('unavailable', 503)));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    expect(find.textContaining('load failed'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull);
  });

  testWidgets('returning from raw config refreshes the form', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var reads = 0;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/config/fields') {
        reads++;
        final name = reads == 1 ? 'old' : 'updated';
        return http.Response(
            jsonEncode({
              'exits': ['$name=198.51.100.1:15300']
            }),
            200);
      }
      return http.Response('exits = ["updated=198.51.100.1:15300"]', 200);
    }));
    addTearDown(api.close);
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await tester.pumpAndSettle();
    expect(find.text('old'), findsOneWidget);
    await tester.tap(find.text('Raw TOML'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Form'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('updated'), findsOneWidget);
    expect(find.text('old'), findsNothing);
  });

  testWidgets(
      'a form nobody touched sends back what it was given, and leaves out '
      'what the file left out', (tester) async {
    final f = Form(fields());
    await f.open(tester);
    // Every section is looked at, and nothing in any is changed.
    for (final s in SettingsSection.values) {
      await f.to(tester, s);
    }
    final sent = (await f.save(tester))!;
    final want = fields()
      ..remove('defaults')
      // The servers go back as fields; links are for ones to add.
      ..['nodes'] = <String>[]
      // The usual resolvers are the file naming none.
      ..['dns'] = null
      // Rules about addresses stand first, as the Names page writes them too.
      ..['route_rules'] = [
        'cidr,198.51.100.0/24,work',
        'suffix,example.org,work'
      ];
    expect(sent, want);
    // Shown as a percentage, and still the file's own figure when sent.
    expect(sent['fec_target'], 0.007);
    for (final absent in [
      'names_enabled',
      'names_auto',
      'names_remember',
      'names_domestic',
      'names_probe',
      'names_subnet',
      'names_serve_stale',
      'route_refresh',
      'streams_tcp',
      'streams_udp',
      'gateway_enabled',
      'gateway_lan',
      'socks_allow',
      'socks_no_key',
      'password',
    ]) {
      expect(sent.containsKey(absent), isFalse, reason: absent);
    }
  });

  testWidgets(
      'servers are rows: added and changed in a dialog, taken away, started '
      'on, and added by their links', (tester) async {
    final f = Form(fields());
    await f.open(tester);
    expect(find.text('sendai'), findsOneWidget);
    expect(
        find.text(
            '203.0.113.10:443 · udp · obfuscated · from the subscription'),
        findsOneWidget);
    expect(find.text('203.0.113.7:443 · udp · as a visit to www.example.org'),
        findsOneWidget);
    // No link is shown, and no password.
    expect(find.textContaining('tsubasa://'), findsNothing);
    expect(find.textContaining('pw1'), findsNothing);

    // A new one. What its fields cannot make is said, and it is not taken.
    await tester.tap(find.byKey(const ValueKey('add-node')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('node-name')), 'tokyo');
    await tester.enterText(
        find.byKey(const ValueKey('node-server')), 'no-port.example');
    await tester.tap(find.byKey(const ValueKey('node-done')));
    await tester.pumpAndSettle();
    expect(find.text('The address is host:port, as in example.org:443.'),
        findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('node-server')), '203.0.113.9:443');
    await tester.tap(find.byKey(const ValueKey('node-done')));
    await tester.pumpAndSettle();
    expect(find.text('Another server has that name.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('node-name')), 'omiya');
    await tester.enterText(find.byKey(const ValueKey('node-password')), 'pw3');
    // Dressed as a visit to a site, which over fake-TCP is TLS, it needs one.
    await choose(
        tester, find.byKey(const ValueKey('node-transport')), 'Fake-TCP');
    await choose(
        tester,
        find.byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('node-disguise')),
        'As a visit to a site');
    await tester.tap(find.byKey(const ValueKey('node-done')));
    await tester.pumpAndSettle();
    expect(find.text('Name the site, as the server has it.'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('node-sni')), 'www.example.com');
    await tester.tap(find.byKey(const ValueKey('node-done')));
    await tester.pumpAndSettle();
    expect(
        find.text('203.0.113.9:443 · faketcp · as a visit to www.example.com'),
        findsOneWidget);

    // The one yamabiko starts on is renamed: it is started on still, and the
    // lane set to it follows.
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('node:tokyo')),
        matching: find.byTooltip('Edit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('node-name')), 'edo');
    await tester.tap(find.byKey(const ValueKey('node-done')));
    await tester.pumpAndSettle();

    // The first is taken away, and a link is given whole.
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('node:sendai')),
        matching: find.byTooltip('Remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-links')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('links')),
        'tsubasa://pw4@203.0.113.20:443#pasted\n\n');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('added when saved'), findsOneWidget);

    var sent = (await f.save(tester))!;
    expect(sent['active'], 'edo');
    expect(sent['lanes'], {'work': 'edo'});
    expect([for (final n in sent['node_specs'] as List) (n as Map)['name']],
        ['edo', 'omiya']);
    expect((sent['node_specs'] as List)[1], {
      'name': 'omiya',
      'server': '203.0.113.9:443',
      'password': 'pw3',
      'transport': 'faketcp',
      'obfs': false,
      'obfs_prefix': '',
      'sni': 'www.example.com',
      'look': 'tls',
    });
    expect(sent['nodes'], ['tsubasa://pw4@203.0.113.20:443#pasted']);

    // Another is marked to start on.
    await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('node:sendai')),
        matching: find.byTooltip('Start on this one')));
    await tester.pumpAndSettle();
    sent = (await f.save(tester))!;
    expect(sent['active'], 'sendai');
  });

  testWidgets(
      'one disguise at a time, named for the transport; with servers it is '
      'theirs', (tester) async {
    final f = Form(fields()
      ..['node_specs'] = <Map<String, dynamic>>[]
      ..['nodes'] = <String>[]
      ..['exits'] = ['a=198.51.100.1:15300']
      ..['active'] = 'a'
      ..remove('lanes'));
    await f.open(tester);
    await tester.tap(find.byKey(const ValueKey('to:wire')));
    await tester.pumpAndSettle();
    for (final (transport, look) in [
      ('UDP, or fake-TCP where it is faster', 'quic'),
      ('Fake-TCP', 'tls'),
      ('UDP', 'quic'),
    ]) {
      // What was saved is read again, and here it is what it was at first.
      await choose(tester, setting('disguise'), 'As a visit to a site');
      await tester.enterText(setting('look_name'), 'www.example.org');
      await choose(tester, setting('transport'), transport);
      final sent = (await f.save(tester))!;
      expect((
        sent['look'],
        sent['look_name'],
        sent['obfs_enabled']
      ), (
        look,
        'www.example.org',
        false
      ), reason: transport);
    }
    await choose(tester, setting('disguise'), 'As a visit to a site');
    await choose(tester, setting('disguise'), 'Obfuscation');
    final sent = (await f.save(tester))!;
    expect((sent['look'], sent['obfs_enabled']), ('none', true));

    // With servers these would do nothing, and are not there to be set.
    await tester.pumpWidget(const SizedBox());
    final g = Form(fields());
    await g.open(tester);
    await tester.tap(find.byKey(const ValueKey('to:wire')));
    await tester.pumpAndSettle();
    expect(setting('disguise'), findsNothing);
    expect(setting('transport'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('to-servers')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('add-node')), findsOneWidget);
  });

  testWidgets(
      'exits are rows of a name and an address, and the password is set by '
      'typing one', (tester) async {
    final f = Form(fields()
      ..['node_specs'] = <Map<String, dynamic>>[]
      ..['nodes'] = <String>[]
      ..['exits'] = ['a=198.51.100.1:15300']
      ..['active'] = 'a'
      ..remove('lanes'));
    await f.open(tester);
    expect(find.text('One is set. It is not shown; type another to change it.'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('add-exit')));
    await tester.pumpAndSettle();
    expect(hinted('name'), findsNWidgets(2));
    // The new row: its name alone is not an exit.
    await tester.enterText(hinted('name').last, 'b');
    expect(await f.save(tester), isNull);
    expect(note(tester), 'An exit needs a name and an address.');
    await tester.enterText(
        hinted('example.org:15300').last, '198.51.100.2:15300');
    // The exit yamabiko starts on is renamed, and is started on still.
    await tester.enterText(hinted('name').first, 'first');
    await tester.enterText(fieldOf('password'), 'another');
    final sent = (await f.save(tester))!;
    expect(sent['exits'], ['first=198.51.100.1:15300', 'b=198.51.100.2:15300']);
    expect(sent['active'], 'first');
    expect(sent['password'], 'another');
    // Saved, the form is read again: the password typed is not sent twice.
    expect((await f.save(tester))!.containsKey('password'), isFalse);
  });

  testWidgets(
      'routing: lists to add to, rules and lanes in rows, and the resolvers '
      'three ways', (tester) async {
    final f = Form(fields());
    await f.open(tester);
    await f.to(tester, SettingsSection.routing);

    // The home country: one of those the core has networks for, or none.
    expect(find.descendant(of: setting('domestic'), matching: find.text('CN')),
        findsOneWidget);
    await choose(tester, setting('domestic'), 'JP');

    // IPv6: refused, left to the network, or through the tunnel.
    await choose(tester, setting('route_ipv6'), 'Through the tunnel');

    // A list: several at once, and one taken out.
    await addTo(tester, 'direct', '10.0.0.0/8, 172.16.0.0/12');
    await takeOut(tester, '192.168.0.0/16');

    // A rule about addresses; a lane, set to a server.
    await tester.tap(find.byKey(const ValueKey('add-address-rule')));
    await tester.pumpAndSettle();
    expect(hinted('203.0.113.0/24'), findsNWidgets(2));
    await tester.enterText(hinted('203.0.113.0/24').last, '203.0.113.0/24');
    await tester.tap(find.byKey(const ValueKey('add-lane')));
    await tester.pumpAndSettle();
    await tester.enterText(hinted('name').last, 'media');
    await tester.pumpAndSettle();
    await choose(
        tester, find.byKey(const ValueKey('lane-node:media')), 'sendai');

    // The resolvers: these, with none named, cannot be sent.
    await choose(tester, setting('dns-mode'), 'These');
    expect(await f.save(tester), isNull);
    expect(note(tester),
        'Name the resolvers the adapter is to have, or choose the usual ones.');
    await addTo(tester, 'dns', '9.9.9.9');

    // How old a list's copy may grow: the program's own figure is the hint,
    // and its unit the one a number typed is in.
    final refresh = find.descendant(
        of: setting('route_refresh'), matching: find.byType(TextFormField));
    expect(tester.widget<TextFormField>(refresh.first).initialValue, '');
    expect(
        find.descendant(of: setting('route_refresh'), matching: hinted('24')),
        findsOneWidget);
    await tester.enterText(refresh.first, '6');

    var sent = (await f.save(tester))!;
    expect(sent['route_refresh'], '6h');
    expect(sent['route_ipv6'], 'tunnel');
    expect(sent['domestic'], 'jp');
    expect(sent.containsKey('china_direct'), isFalse);
    expect(sent['direct'], ['10.0.0.0/8', '172.16.0.0/12']);
    expect(sent['route_rules'], [
      'cidr,198.51.100.0/24,work',
      'cidr,203.0.113.0/24,direct',
      'suffix,example.org,work'
    ]);
    expect(sent['lanes'], {'work': 'tokyo', 'media': 'sendai'});
    expect(sent['dns'], ['9.9.9.9']);

    // The system's own: an empty list, which is not the same as none.
    await choose(tester, setting('dns-mode'), "The system's, left as they are");
    await choose(tester, setting('domestic'), 'None');
    sent = (await f.save(tester))!;
    expect(sent['dns'], <String>[]);
    expect(sent['domestic'], 'none');
  });

  testWidgets(
      'a list emptied is a key left out, and one begun is a key written',
      (tester) async {
    final f = Form(fields()..['names_domestic'] = ['223.5.5.5']);
    await f.open(tester);
    await f.to(tester, SettingsSection.names);
    // What holds where the file names none, in the program's figures.
    expect(find.text('As it is: 8.8.8.8, 8.8.4.4'), findsOneWidget);
    await takeOut(tester, '223.5.5.5');
    expect(find.text('As it is: 223.5.5.5, 119.29.29.29'), findsOneWidget);
    await addTo(tester, 'names_probe', '1.1.1.1');
    // A switch the file did not name shows what holds, and is written once
    // it is turned.
    expect(tester.widget<Switch>(setting('names_auto')).value, isTrue);
    await tester.tap(setting('names_auto'));
    await tester.pumpAndSettle();
    final sent = (await f.save(tester))!;
    expect(sent.containsKey('names_domestic'), isFalse);
    expect(sent['names_probe'], ['1.1.1.1']);
    expect(sent['names_auto'], isFalse);
    expect(sent.containsKey('names_enabled'), isFalse);
  });

  testWidgets('adapter or proxy is a choice, and each shows its own settings',
      (tester) async {
    final f = Form(fields());
    await f.open(tester);
    await f.to(tester, SettingsSection.mode);
    expect(fieldOf('tun_addr'), findsOneWidget);
    expect(fieldOf('socks_listen'), findsNothing);
    await tester.tap(
        find.descendant(of: setting('mode'), matching: find.text('Proxy')));
    await tester.pumpAndSettle();
    expect(fieldOf('tun_addr'), findsNothing);
    expect(tester.widget<TextFormField>(fieldOf('socks_listen')).initialValue,
        '127.0.0.1:1080');
    await tester.enterText(fieldOf('socks_listen'), '0.0.0.0:7890');
    var sent = (await f.save(tester))!;
    expect((sent['mode'], sent['socks_listen']), ('proxy', '0.0.0.0:7890'));
    // What is set for the one is there still after a turn as the other, saved
    // and read again.
    Future<void> turn(String mode) async {
      f.given = sent;
      await tester.tap(find.text('Reload'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.descendant(of: setting('mode'), matching: find.text(mode)));
      await tester.pumpAndSettle();
    }

    await turn('Adapter');
    expect(fieldOf('tun_addr'), findsOneWidget);
    sent = (await f.save(tester))!;
    expect((sent['mode'], sent['socks_listen']), ('adapter', '0.0.0.0:7890'));
    await turn('Proxy');
    expect(tester.widget<TextFormField>(fieldOf('socks_listen')).initialValue,
        '0.0.0.0:7890');
  });

  testWidgets(
      'numbers, lengths of time, the sizes dropped and the loss left are '
      'written as the file takes them; what cannot be sent is said where it '
      'is', (tester) async {
    final f = Form(fields()..['report'] = '1h30m');
    await f.open(tester);
    await f.to(tester, SettingsSection.wire);

    // A length of time: a number and its unit. Emptied, the file names none.
    final hop = find.descendant(
        of: setting('hop'), matching: find.byType(TextFormField));
    expect(tester.widget<TextFormField>(hop.first).initialValue, '10');
    await tester.enterText(hop.first, '90');
    await choose(
        tester,
        find.descendant(
            of: setting('hop'),
            matching: find.byType(DropdownButtonFormField<String>)),
        'seconds');
    await tester.enterText(
        find
            .descendant(
                of: setting('keepalive'), matching: find.byType(TextFormField))
            .first,
        '');

    // The sizes dropped: a range is two numbers, the smaller first.
    await tester.tap(
        find.descendant(of: setting('window'), matching: find.text('These')));
    await tester.pumpAndSettle();
    await tester.enterText(fieldOf('window-lo'), '532');
    await tester.enterText(fieldOf('window-hi'), '312');
    await f.to(tester, SettingsSection.servers);
    expect(await f.save(tester), isNull);
    expect(
        note(tester), 'The sizes dropped are two numbers, the smaller first.');
    // The form has gone to the section that has the fault.
    expect(fieldOf('window-lo'), findsOneWidget);
    await tester.enterText(fieldOf('window-lo'), '312');
    await tester.enterText(fieldOf('window-hi'), '532');

    // A number that is none.
    await tester.enterText(fieldOf('paths'), 'four');
    await f.to(tester, SettingsSection.upkeep);
    expect(await f.save(tester), isNull);
    expect(note(tester), 'Paths takes a whole number.');
    await tester.enterText(fieldOf('paths'), '2');

    // The loss left, as a percentage.
    await f.to(tester, SettingsSection.repair);
    expect(tester.widget<TextFormField>(fieldOf('fec_target')).initialValue,
        '0.7');
    await tester.enterText(fieldOf('fec_target'), '120');
    expect(await f.save(tester), isNull);
    expect(note(tester), 'The loss to be left is a percentage, such as 0.1.');
    await tester.enterText(fieldOf('fec_target'), '0.5');
    await tester.enterText(fieldOf('fec_gen'), '32');

    final sent = (await f.save(tester))!;
    expect(sent['hop'], '90s');
    expect(sent['keepalive'], '');
    expect(sent['window'], '312-532');
    expect(sent['paths'], 2);
    expect(sent['fec_target'], 0.005);
    expect(sent['fec_gen'], 32);
    // A length of time written another way is left as it is written.
    expect(sent['report'], '1h30m');
  });

  testWidgets(
      'what yamabiko starts on is one of what it will have, and a proxy is '
      'told it does not go by servers', (tester) async {
    // Exits alone, started on one of them: a server added by its link makes
    // the servers what there is to start on, and the exit's name is let go.
    final f = Form(fields()
      ..['node_specs'] = <Map<String, dynamic>>[]
      ..['nodes'] = <String>[]
      ..['exits'] = ['a=198.51.100.1:15300']
      ..['active'] = 'a'
      ..['gateway_enabled'] = true
      ..remove('lanes'));
    await f.open(tester);
    await tester.tap(find.byKey(const ValueKey('add-links')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('links')), link1);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    // Before the save as after it: no exit is marked as the one started on.
    expect(find.byTooltip('yamabiko starts on this one'), findsNothing);
    var sent = (await f.save(tester))!;
    expect(sent['nodes'], [link1]);
    expect(sent['active'], '');

    // With servers, a name that is none of them is let go too; one that is
    // stays.
    f.given = fields()..['active'] = 'gone';
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect((await f.save(tester))!['active'], '');
    f.given = fields();
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    expect((await f.save(tester))!['active'], 'tokyo');

    // As a proxy: said where the mode is chosen and where the servers are,
    // and the gateway, which is the adapter's, waits for it.
    f.given = fields()..['gateway_enabled'] = true;
    await tester.tap(find.text('Reload'));
    await tester.pumpAndSettle();
    await f.to(tester, SettingsSection.mode);
    expect(find.byKey(const ValueKey('proxy-needs-exits')), findsNothing);
    await tester.tap(
        find.descendant(of: setting('mode'), matching: find.text('Proxy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('proxy-needs-exits')), findsOneWidget);
    await f.to(tester, SettingsSection.servers);
    expect(find.textContaining('As a proxy yamabiko does not go by servers'),
        findsOneWidget);
    sent = (await f.save(tester))!;
    expect(sent['mode'], 'proxy');
    expect(sent['gateway_enabled'], isTrue);
    expect(sent['socks_listen'], '127.0.0.1:1080');
  });

  testWidgets('what the core refuses is said, and the form stays as it was',
      (tester) async {
    final f = Form(fields())..refuse = 'composed config invalid: paths = 99';
    await f.open(tester);
    await f.to(tester, SettingsSection.wire);
    await tester.enterText(fieldOf('paths'), '99');
    expect(await f.save(tester), isNull);
    expect(note(tester), 'composed config invalid: paths = 99');
    expect(find.text('99'), findsOneWidget);
  });

  testWidgets(
      'a core that gives the nodes as links alone has them edited as links',
      (tester) async {
    final f = Form(fields()..remove('node_specs'));
    await f.open(tester);
    expect(find.byKey(const ValueKey('add-node')), findsNothing);
    final links = find.byWidgetPredicate((w) =>
        w is TextFormField && (w.initialValue ?? '').startsWith('tsubasa://'));
    expect(links, findsOneWidget);
    await tester.enterText(links, '$link2\n');
    final sent = (await f.save(tester))!;
    expect(sent['nodes'], [link2]);
    expect(sent.containsKey('node_specs'), isFalse);
  });

  testWidgets('on a narrow window the sections are chips and every one fits',
      (tester) async {
    final f = Form(fields());
    await f.open(tester, size: const Size(620, 900));
    expect(
        find.byType(ChoiceChip), findsNWidgets(SettingsSection.values.length));
    for (final s in SettingsSection.values) {
      await f.to(tester, s);
      if (s == SettingsSection.mode) {
        await tester.tap(
            find.descendant(of: setting('mode'), matching: find.text('Proxy')));
        await tester.pumpAndSettle();
      }
    }
  });

  testWidgets(
      'over a real yamabiko the form reads, changes, saves, is refused and '
      'reads again', (tester) async {
    final at = coreForm.indexOf(',');
    final file = File(coreForm.substring(at + 1));
    // The test binding answers every HTTP request itself; these are real.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final api = Api.at(coreForm.substring(0, at));
    addTearDown(api.close);
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    // What goes to the core and comes back takes real time.
    // It is over when nothing on the page is waiting any more.
    Future<void> real() async {
      for (var i = 0, quiet = 0; quiet < 3; i++) {
        expect(i, lessThan(60), reason: 'still waiting for the core');
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 20));
        quiet = find.byType(CircularProgressIndicator).evaluate().isEmpty
            ? quiet + 1
            : 0;
      }
    }

    Future<void> to(SettingsSection s) async {
      await tester.tap(find.byKey(ValueKey('to:${s.name}')));
      await tester.pumpAndSettle();
    }

    Future<String> save() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await real();
      return note(tester);
    }

    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: SettingsView(api: api))));
    await real();
    // As the file has it: a proxy, one exit, a password that is not shown.
    expect(hinted('name'), findsOneWidget);
    expect(tester.widget<TextField>(hinted('name')).controller!.text, 'a');
    expect(find.text('One is set. It is not shown; type another to change it.'),
        findsOneWidget);
    final secret = RegExp(r'password = "([^"]+)"')
        .firstMatch(file.readAsStringSync())![1]!;
    expect(find.textContaining(secret), findsNothing);

    // Dressed as a visit to a site, over each transport: the core takes it.
    await to(SettingsSection.wire);
    await choose(tester, setting('disguise'), 'As a visit to a site');
    await tester.enterText(setting('look_name'), 'www.example.org');
    for (final (transport, look) in [
      ('UDP, or fake-TCP where it is faster', 'quic'),
      ('Fake-TCP', 'tls'),
      ('UDP', 'quic'),
    ]) {
      await choose(tester, setting('transport'), transport);
      expect(await save(), startsWith('saved'), reason: transport);
      expect(file.readAsStringSync(), contains('look = "$look"'));
    }
    await choose(tester, setting('disguise'), 'Obfuscation');
    expect(await save(), startsWith('saved'));
    expect(file.readAsStringSync(), isNot(contains('look = ')));

    // The adapter in the proxy's place, and a server given by its link,
    // written in an order of its own.
    await to(SettingsSection.mode);
    await tester.tap(
        find.descendant(of: setting('mode'), matching: find.text('Adapter')));
    await tester.pumpAndSettle();
    await tester.enterText(fieldOf('tun_addr'), '10.9.0.2/24');
    await to(SettingsSection.servers);
    const link =
        'tsubasa://pw1@127.0.0.1:39764?sni=www.example.org&look=quic#sendai';
    await tester.tap(find.byKey(const ValueKey('add-links')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('links')), link);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(await save(), startsWith('saved'));
    // Read again from the core: the link is a server now, taken apart by it.
    expect(find.text('sendai'), findsOneWidget);
    expect(find.text('127.0.0.1:39764 · udp · as a visit to www.example.org'),
        findsOneWidget);
    expect(find.text('added when saved'), findsNothing);
    var written = file.readAsStringSync();
    expect(written, contains('nodes  = ["$link"]'));
    expect(written, contains('tun-addr = "10.9.0.2/24"'));
    expect(written, isNot(contains('socks-listen')));
    expect(written, contains('password = "$secret"'));
    // The exit that was started on is not a server: the first server is.
    expect(written, isNot(contains('active')));

    // A server made in the form beside it: the first keeps its link as it
    // was written.
    await tester.tap(find.byKey(const ValueKey('add-node')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('node-name')), 'omiya');
    await tester.enterText(
        find.byKey(const ValueKey('node-server')), '127.0.0.1:39766');
    await tester.enterText(find.byKey(const ValueKey('node-password')), 'p w');
    await tester.tap(find.byKey(const ValueKey('node-done')));
    await tester.pumpAndSettle();
    expect(await save(), startsWith('saved'));
    written = file.readAsStringSync();
    expect(
        written,
        contains(
            'nodes  = ["$link", "tsubasa://p%20w@127.0.0.1:39766?obfs=tls#omiya"]'));
    expect(find.text('127.0.0.1:39766 · udp · obfuscated'), findsOneWidget);

    // The upload's ceiling, as typed.
    await to(SettingsSection.wire);
    await tester.enterText(fieldOf('max_rate'), '30M');
    await tester.enterText(fieldOf('conn_window'), '64M');
    expect(await save(), startsWith('saved'));
    written = file.readAsStringSync();
    expect(written, contains('max-rate = "30M"'));
    expect(written, contains('conn-window = "64M"'));

    // What the core will not have is said in its words, and the file stays.
    await to(SettingsSection.names);
    await tester.enterText(fieldOf('names_subnet'), 'bogus');
    expect(await save(), contains('names.subnet'));
    expect(file.readAsStringSync(), written);
    await tester.enterText(fieldOf('names_subnet'), '');

    // Another password, by typing it.
    await to(SettingsSection.servers);
    await tester.enterText(fieldOf('password'), 'changed-by-the-form');
    expect(await save(), startsWith('saved'));
    expect(
        file.readAsStringSync(), contains('password = "changed-by-the-form"'));
    expect(file.readAsStringSync(), isNot(contains(secret)));
    // The requests were given a time to answer in, by the test's clock: the
    // form is taken down and that time let pass.
    await real();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  },
      // Without --dart-define=CORE_FORM there is no real core to put it over.
      skip: coreForm.isEmpty);
}
