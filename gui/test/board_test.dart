// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/core.dart';
import 'package:yamabiko_gui/l10n.dart';
import 'package:yamabiko_gui/main.dart';
import 'package:yamabiko_gui/rail.dart';
import 'package:yamabiko_gui/theme.dart';
import 'package:yamabiko_gui/windowbar.dart';

import 'start_test.dart' show Starter;

// Set with --dart-define=PREVIEW=<directory> to write pictures of the panel
// there; the tests that draw them are skipped otherwise.
const String previewDir = String.fromEnvironment('PREVIEW');

const exits = [
  'sendai=203.0.113.10:443',
  'tokyo=203.0.113.7:443',
  'omiya=203.0.113.9:443'
];

/// What is under way after [n] looks, a second apart (GET /flows).
Map<String, dynamic> flowsJson(int n) => {
      'at_ms': 1000 * n,
      'flows': [
        for (final (i, (app, name, site, addr, exit, lane, down, up, problem))
            in const [
          (
            'browser.exe',
            'rr3.video.example',
            'video.example',
            '203.0.113.20:443',
            'tokyo',
            '',
            610000,
            9000,
            ''
          ),
          (
            'browser.exe',
            'rr3.video.example',
            'video.example',
            '203.0.113.21:443',
            'tokyo',
            '',
            12000,
            800,
            ''
          ),
          (
            'browser.exe',
            'www.video.example',
            'video.example',
            '203.0.113.22:443',
            'tokyo',
            '',
            0,
            0,
            ''
          ),
          (
            'browser.exe',
            'docs.example',
            'docs.example',
            '203.0.113.30:443',
            'tokyo',
            '',
            3100,
            5200,
            ''
          ),
          (
            'browser.exe',
            'news.example',
            'news.example',
            '198.51.100.4:443',
            '',
            '',
            0,
            0,
            ''
          ),
          (
            'browser.exe',
            'archive.example',
            'archive.example',
            '203.0.113.77:443',
            'tokyo',
            '',
            0,
            0,
            'stream: reset'
          ),
          (
            'music.exe',
            'audio.stream.example',
            'stream.example',
            '203.0.113.40:4070',
            'sendai',
            'media',
            41000,
            600,
            ''
          ),
          (
            'chat.exe',
            'gateway.chat.example',
            'chat.example',
            '203.0.113.50:443',
            'tokyo',
            '',
            900,
            350,
            ''
          ),
          ('chat.exe', '', '', '203.0.113.51:3478', 'tokyo', '', 0, 0, ''),
          (
            'updater.exe',
            'dl.vendor.example',
            'vendor.example',
            '198.51.100.9:443',
            '',
            '',
            0,
            0,
            ''
          ),
          (
            'updater.exe',
            'dl.vendor.example',
            'vendor.example',
            '198.51.100.10:443',
            '',
            '',
            0,
            0,
            'no answer'
          ),
        ].indexed)
          {
            'id': '$i',
            'app': app,
            'exe': 'C:\\Programs\\$app',
            'name': name,
            'site': site,
            'addr': addr,
            'exit': exit,
            'lane': lane,
            'counted': exit.isNotEmpty,
            'down': 40 * down + n * down,
            'up': 40 * up + n * up,
            'problem': problem,
            'age_ms': 1000 * n,
            'idle_ms': 0
          }
      ]
    };

Map<String, dynamic> statusJson({bool tracks = false, bool hops = false}) => {
      'active': exits[1],
      'exits': exits,
      'version': '310.34',
      'stats': {
        'rtt_ms': 56.2,
        'min_rtt_ms': 53.0,
        'btlbw_mbps': 41.7,
        'loss_pct': 3.42,
        'window_lo': 312,
        'window_hi': 532,
        'max_wire': 1444,
        'recovered': 812,
        'delivered': 23996,
        'bytes_up': 12 * 1024 * 1024,
        'bytes_down': 3 * 1024 * 1024 * 1024,
        'secured': true,
        if (hops)
          'hops': [
            {
              'hop': 1,
              'min_rtt_ms': 21.0,
              'loss_pct': 0.4,
              'btlbw_mbps': 80.0,
              'window_lo': 0,
              'window_hi': 0
            },
            {
              'hop': 2,
              'min_rtt_ms': 32.0,
              'loss_pct': 3.1,
              'btlbw_mbps': 42.0,
              'window_lo': 312,
              'window_hi': 532
            },
          ],
      },
      if (tracks)
        'paths': [
          {
            'id': 0,
            'active': true,
            'dead': false,
            'loss': 0.0,
            'loss_in': 0.031,
            'rtt_ms': 55,
            'sent': 5210,
            'received': 5004
          },
          {
            'id': 1,
            'active': false,
            'dead': false,
            'loss': 0.002,
            'loss_in': 0.147,
            'rtt_ms': 89,
            'sent': 310,
            'received': 262
          },
          {
            'id': 2,
            'active': true,
            'dead': false,
            'loss': 0.0,
            'loss_in': 0.028,
            'rtt_ms': 53,
            'sent': 5198,
            'received': 5011
          },
          {
            'id': 3,
            'active': false,
            'dead': true,
            'rtt_ms': 52,
            'sent': 40,
            'received': 0
          },
        ],
    };

const nodesJson = [
  {
    'name': 'sendai',
    'server': '203.0.113.10:443',
    'transport': 'udp',
    'rtt_ms': 61,
    'ok': true
  },
  {
    'name': 'tokyo',
    'server': '203.0.113.7:443',
    'transport': 'udp',
    'rtt_ms': 56,
    'ok': true
  },
  {
    'name': 'omiya',
    'server': '203.0.113.9:443',
    'transport': 'udp',
    'rtt_ms': 0,
    'ok': false
  },
];

// What the names page shows in a picture.
final namesJson = {
  'enabled': true,
  'stats': {
    'questions': 412,
    'direct': 31,
    'domestic': 208,
    'proxy': 12,
    'foreign': 139,
    'blocked': 22,
    'refused6': 96,
    'probes': 61,
    'routes_direct': 3,
    'routes_tunnel': 1,
  },
  'recent': [
    for (final (name, verdict, by, routed, addr) in [
      ('www.bilibili.com', 'domestic', 'probe', '', '175.4.62.127'),
      ('github.com', 'foreign', 'probe', '', '20.205.243.166'),
      (
        'www.baidu.com',
        'direct',
        'suffix,baidu.com,direct',
        '',
        '180.101.49.44'
      ),
      (
        'download.windowsupdate.com',
        'direct',
        'suffix,windowsupdate.com,direct',
        'direct',
        '184.28.122.49'
      ),
      ('ads.tracker.example', 'block', 'keyword,tracker,block', '', ''),
      (
        'www.youtube.com',
        'proxy',
        'list,proxy.txt,proxy (youtube.com)',
        '',
        '142.251.157.4'
      ),
      ('img.alicdn.com', 'domestic', 'probe', '', '61.170.76.150'),
    ])
      {
        'at': '2026-01-01T12:00:00Z',
        'name': name,
        'verdict': verdict,
        'by': by,
        'routed': routed,
        'addrs': [if (addr.isNotEmpty) addr],
        'count': 1,
      }
  ],
};

// A configuration as the form is given it: three servers taken apart, two
// lanes, rules of both kinds, and what holds where a key is left out.
const fieldsJson = <String, dynamic>{
  'active': 'tokyo',
  'exits': <String>[],
  'nodes': [
    'tsubasa://pw1@203.0.113.10:443?obfs=tls#sendai',
    'tsubasa://pw2@203.0.113.7:443?look=quic&sni=www.example.org#tokyo',
    'tsubasa://pw3@203.0.113.9:443?transport=faketcp&look=tls&sni=www.example.com#omiya',
  ],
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
    {
      'name': 'omiya',
      'server': '203.0.113.9:443',
      'password': 'pw3',
      'transport': 'faketcp',
      'obfs': false,
      'obfs_prefix': '',
      'sni': 'www.example.com',
      'look': 'tls'
    },
  ],
  'sub_url': 'https://sub.example/list',
  'sub_updated': '2026-01-01T03:04:05Z',
  'sub_nodes': ['tsubasa://pw1@203.0.113.10:443?obfs=tls#sendai'],
  'has_password': true,
  'defaults': {
    'dns': ['1.1.1.1', '8.8.8.8'],
    'names_domestic': ['223.5.5.5', '119.29.29.29'],
    'names_probe': ['8.8.8.8', '8.8.4.4'],
    'names_subnet': '101.80.0.0/24',
    'names_serve_stale': '1h0m0s',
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
  'fec_target': 0.001,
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
  'apps_enabled': true,
  'apps_direct': ['game.exe'],
  'apps_smart': ['browser.exe', 'mail.exe'],
  'apps_proxy': ['updater.exe'],
  'apps_smart_dns': '1.1.1.1',
  'lanes': {'media': 'sendai', 'work': 'tokyo', 'games': 'omiya'},
  'route_rules': [
    'cidr,198.51.100.0/24,work',
    'suffix,baidu.com,direct',
    'suffix,windowsupdate.com,direct',
    'keyword,tracker,block',
    'list,media.txt,media',
    'suffix,example.org,work',
    'list,proxy.txt,proxy'
  ],
  'names_auto': true,
};

// How many polls a picture is drawn after, and the log it shows.
const pollsDrawn = 91;
const logLines = [
  '2026/01/01 11:58:29 yamabiko: yamabiko0 up, addr 10.9.0.2/24 mtu 1380',
  '2026/01/01 11:58:29 yamabiko session 2329337544: handshake round trip 56ms, post-quantum keys 55ms after it',
  '2026/01/01 11:58:29 yamabiko tunnel up, session 2329337544 -> 203.0.113.7:443',
  '2026/01/01 11:58:29 yamabiko: control plane at http://127.0.0.1:9301/ (/status · POST /switch?exit=NAME · /logs · POST /quit)',
  '2026/01/01 11:58:30 yamabiko: split tunnel up — 8796 direct CIDRs (china-direct=true), default via yamabiko0',
  '2026/01/01 11:58:30 yamabiko: IPv6 (2000::/3) is refused while the tunnel is up; route.ipv6 = "direct" lets it bypass the tunnel instead',
  '2026/01/01 11:58:30 yamabiko: DNS via the tunnel: [1.1.1.1 8.8.8.8] (dns = [] leaves the system\'s resolvers alone)',
  '2026/01/01 11:58:31 yamabiko calibrate: drop window 312–532 B, sending around it',
  '2026/01/01 11:59:02 yamabiko paths: 4 open, 2 in service (1 and 3), 4 out of service',
];

void bigWindow(WidgetTester tester, [Size size = const Size(1180, 860)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget board(Widget child, {Look l = const Look(0, false)}) =>
    MaterialApp(theme: buildTheme(l), home: Scaffold(body: child));

void main() {
  testWidgets('the bar wears the logo, with light lettering at night',
      (tester) async {
    bigWindow(tester);
    final api = Api('http://127.0.0.1:9301',
        client: MockClient((r) async => http.Response('[]', 503)));
    addTearDown(api.close);
    for (final (night, asset) in [
      (false, 'assets/logo.png'),
      (true, 'assets/logo-night.png')
    ]) {
      await tester.pumpWidget(MaterialApp(
          theme: buildTheme(Look(0, night)),
          home: HomeShell(api: api, findLauncher: false)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // a theme fades in
      final image = tester.widget<Image>(find.byKey(const ValueKey('logo')));
      expect((image.image as AssetImage).assetName, asset);
      // The files are there to be loaded, at every density they are named for.
      for (final variant in ['', '2.0x/', '3.0x/']) {
        final name = asset.replaceFirst('assets/', 'assets/$variant');
        expect(File(name).existsSync(), isTrue, reason: name);
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the version of the core that runs stands by its name',
      (tester) async {
    bigWindow(tester);
    // The panel's own is what pubspec.yaml has, written as a release is.
    await tester.runAsync(loadPanelVersion);
    final own = RegExp(r'version: (\d+)\.(\d+)\.')
        .firstMatch(File('pubspec.yaml').readAsStringSync())!;
    expect(panelVersion, '${own[1]}.${own[2]!.padLeft(2, '0')}');
    addTearDown(() => panelVersion = '');
    panelVersion = '310.07';

    var up = true;
    final api = Api('http://127.0.0.1:9301',
        client: MockClient((r) async => !up
            ? http.Response('', 503)
            : http.Response(
                r.url.path == '/status' ? jsonEncode(statusJson()) : '[]',
                200)));
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(api: api, findLauncher: false)));
    String shown() =>
        tester.widget<Text>(find.byKey(const ValueKey('version'))).data!;
    expect(shown(), '310.07'); // nothing has answered yet
    await tester.pump(const Duration(milliseconds: 60));
    expect(shown(), '310.34');
    expect(find.byTooltip('yamabiko 310.34 · panel 310.07'), findsOneWidget);
    up = false;
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(shown(), '310.07');
    expect(find.byTooltip('panel 310.07'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  addressFromCheck();
  startingTheCore();
  trafficFigures();
  test('an exit is a name and an address, or only an address', () {
    expect(exitParts('tokyo=203.0.113.7:443'), ('tokyo', '203.0.113.7:443'));
    expect(exitParts('203.0.113.7:443'), ('203.0.113.7:443', ''));
    expect(exitParts('=x'), ('=x', ''));
  });

  test('the saved look is read back, and anything else is the default', () {
    final l = parseLook('2 1');
    expect((l.line, l.night), (2, true));
    expect(parseLook('0 0').night, isFalse);
    for (final junk in ['', '4279410088', '9 0', 'x y', '1 1 1']) {
      final d = parseLook(junk);
      expect((d.line, d.night), (0, false), reason: 'for "$junk"');
    }
  });

  test('a status with several paths lists them as tracks', () {
    final s = Status.fromJson(statusJson(tracks: true));
    expect(s.tracks.map((t) => t.state),
        ['In service', 'Standby', 'In service', 'Out of service']);
    expect(s.tracks[3].loss, isNull);
    expect(Status.fromJson(statusJson()).tracks, isEmpty);
    // A core that names no servers: the one in use, with those tracks.
    expect(s.servers.map((r) => (r.name, r.inUse, r.tracks.length)),
        [('tokyo', true, 4)]);
    expect(s.timetabled, isTrue);
    expect(Status.fromJson(statusJson()).servers, isEmpty);
  });

  test('the servers that run are read each with its tracks', () {
    final j = statusJson()
      ..['servers'] = [
        {
          'name': 'tokyo=203.0.113.7:443',
          'in_use': true,
          'rtt_ms': 46,
          'connections': 9,
          'paths': [
            {'id': 0, 'active': true, 'rtt_ms': 46, 'sent': 1, 'received': 2}
          ]
        },
        {
          'name': 'sendai',
          'lanes': ['media', 'work'],
          'rtt_ms': 31,
          'paths': [
            {'id': 0, 'active': true, 'rtt_ms': 31, 'loss': 0.01},
            {'id': 1, 'dead': true},
            // Traffic comes on it and none goes: it is in service.
            {'id': 2, 'active_in': true, 'loss': 0, 'loss_in': 0.062},
          ]
        },
      ];
    final s = Status.fromJson(j);
    expect(
        s.servers.map((r) =>
            (r.name, r.inUse, r.lanes.join(','), r.rttMs, r.connections)),
        [
          ('tokyo', true, '', 46, 9),
          ('sendai', false, 'media,work', 31, null)
        ]);
    expect(s.servers[1].tracks.map((t) => t.state),
        ['In service', 'Out of service', 'In service']);
    expect([s.servers[1].tracks[0].lost, s.servers[1].tracks[2].lost],
        ['1.0 % lost', 'lost ↑0.0 ↓6.2 %']);
    expect(s.servers[1].keyOf(s.servers[1].tracks[1]), 'sendai#1');
    expect(s.timetabled, isTrue);
    // One server of one track: the station sign says all of it.
    j['servers'] = [(j['servers'] as List).first];
    expect(Status.fromJson(j).timetabled, isFalse);
  });

  testWidgets('each server is a column of the timetable, its tracks its rows',
      (tester) async {
    bigWindow(tester);
    Track t(int id, {bool active = true}) => Track(
        id: id,
        active: active,
        dead: false,
        loss: 0,
        rttMs: 40 + id,
        sent: 0,
        received: 0);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(
            body: SizedBox(
                width: 1000,
                child: TrackBoard([
                  ServerRun(name: 'tokyo', inUse: true, tracks: [t(0), t(1)]),
                  ServerRun(
                      name: 'sendai', lanes: const ['media'], tracks: [t(0)]),
                  ServerRun(
                      name: 'omiya',
                      lanes: const ['work'],
                      tracks: [t(0, active: false)]),
                ])))));
    expect(find.byType(TrackBoard), findsOneWidget);
    for (final n in ['tokyo', 'sendai', 'omiya']) {
      expect(find.byKey(ValueKey('timetable:$n')), findsOneWidget);
      expect(find.text('for $n'), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('track:tokyo#1')), findsOneWidget);
    expect(find.text('In use'), findsOneWidget);
    expect(find.text('media'), findsOneWidget);
    // How several tracks are used is remarked on where a server has several.
    expect(find.text('Remarks'), findsOneWidget);
    // Three columns fit 1000 pixels side by side: one row of them.
    final tops = {
      for (final n in ['tokyo', 'sendai', 'omiya'])
        tester.getTopLeft(find.byKey(ValueKey('timetable:$n'))).dy
    };
    expect(tops.length, 1);
    // Narrower, they wrap: two rows, two and one.
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(
            body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: 700,
                    child: TrackBoard([
                      ServerRun(name: 'tokyo', inUse: true, tracks: [t(0)]),
                      ServerRun(name: 'sendai', tracks: [t(0)]),
                      ServerRun(name: 'omiya', tracks: [t(0)]),
                    ]))))));
    final rows = {
      for (final n in ['tokyo', 'sendai', 'omiya'])
        tester.getTopLeft(find.byKey(ValueKey('timetable:$n'))).dy
    };
    expect(rows.length, 2);
    expect(find.text('Remarks'), findsNothing);
  });

  testWidgets('a server\'s band has the score of its line', (tester) async {
    bigWindow(tester);
    Map<String, dynamic> server(String name, int? score) => {
          'name': name,
          'rtt_ms': 53,
          'score': score,
          'paths': [
            {'id': 0, 'active': true, 'rtt_ms': 53}
          ]
        };
    // One server with one track has its timetable once there is a score.
    Status of(List<Map<String, dynamic>> servers) =>
        Status.fromJson(statusJson()..['servers'] = servers);
    expect(of([server('tokyo', null)]).timetabled, isFalse);
    expect(of([server('tokyo', 0)]).timetabled, isTrue);

    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: Scaffold(
            body: TrackBoard(
                of([server('tokyo', 97), server('omiya', null)]).servers))));
    Finder on(String name, String text) => find.descendant(
        of: find.byKey(ValueKey('timetable:$name')),
        matching: find.text(text, findRichText: true));
    expect(on('tokyo', '97 / 100'), findsOneWidget);
    expect(on('omiya', '53 ms'), findsOneWidget); // nothing measured yet
  });

  // A proxy has one server and says how that one is beside the rest.
  test('the score of a core that lists no servers is that of the one in use',
      () {
    final j = statusJson()
      ..['paths'] = [
        {'id': 0, 'active': true, 'rtt_ms': 46}
      ]
      ..['score'] = 88;
    expect(Status.fromJson(j).servers.single.score, 88);
  });

  test('an exit check reads as normal, delayed or suspended', () {
    NodeCheck c(bool ok, int ms) => NodeCheck('n', 's', ok, ms);
    expect(c(true, 56).service, Service.normal);
    expect(c(true, NodeCheck.slowMs).service, Service.delayed);
    expect(c(false, 0).service, Service.suspended);
    expect(c(false, 0).detail, 'no answer');
  });

  testWidgets(
      'the station sign names the exit in use, and its neighbours switch to them',
      (tester) async {
    bigWindow(tester);
    final switched = <String>[];
    await tester.pumpWidget(board(DashboardView(
      status: Status.fromJson(statusJson()),
      error: null,
      switching: false,
      pending: null,
      onSwitch: switched.add,
      onRetry: () async {},
    )));
    final name =
        tester.widget<Text>(find.byKey(const ValueKey('station-name')));
    expect(name.data, 'tokyo');
    expect(find.text('203.0.113.7:443'), findsOneWidget);
    expect(find.text('YB'), findsOneWidget);
    expect(find.text('02'), findsOneWidget);

    // The exits before and after it in the list are the stations either side:
    // the one before on the left, the one after on the right.
    Finder onSign(String text) => find.descendant(
        of: find.byType(StationSign), matching: find.text(text));
    expect(tester.getCenter(onSign('sendai')).dx,
        lessThan(tester.getCenter(onSign('tokyo')).dx));
    expect(tester.getCenter(onSign('omiya')).dx,
        greaterThan(tester.getCenter(onSign('tokyo')).dx));
    await tester.tap(find.widgetWithText(TextButton, 'omiya'));
    await tester.tap(find.widgetWithText(TextButton, 'sendai'));
    expect(switched, [exits[2], exits[0]]);

    // A tile on the service board switches too; the one in use does not.
    await tester.tap(find.byKey(ValueKey('exit:${exits[0]}')));
    await tester.tap(find.byKey(ValueKey('exit:${exits[1]}')));
    expect(switched, [exits[2], exits[0], exits[0]]);
  });

  testWidgets('the service board marks each exit by its last check',
      (tester) async {
    bigWindow(tester);
    final checks = {
      for (final n in nodesJson) n['name'] as String: NodeCheck.fromJson(n),
    };
    await tester.pumpWidget(board(DashboardView(
      status: Status.fromJson(statusJson()),
      error: null,
      switching: false,
      pending: null,
      onSwitch: (_) {},
      onRetry: () async {},
      checks: checks,
    )));
    Service markOf(String exit) => tester
        .widget<ServiceMark>(find.descendant(
            of: find.byKey(ValueKey('exit:$exit')),
            matching: find.byType(ServiceMark)))
        .service;
    expect(markOf(exits[0]), Service.normal);
    expect(markOf(exits[2]), Service.suspended);
    expect(find.text('no answer'), findsOneWidget);
    expect(find.text('56 ms'), findsOneWidget);
  });

  testWidgets('an exit not checked yet has the unknown mark, not a verdict',
      (tester) async {
    bigWindow(tester);
    await tester.pumpWidget(board(DashboardView(
      status: Status.fromJson(statusJson()),
      error: null,
      switching: false,
      pending: null,
      onSwitch: (_) {},
      onRetry: () async {},
    )));
    final marks = tester
        .widgetList<ServiceMark>(find.byType(ServiceMark))
        .map((m) => m.service);
    expect(marks, everyElement(Service.unknown));
    expect(find.text('not checked yet'), findsOneWidget);
  });

  testWidgets('figures that were not measured are dashes, not zeroes',
      (tester) async {
    bigWindow(tester);
    final j = statusJson();
    (j['stats'] as Map<String, dynamic>)
      ..['rtt_ms'] = 0
      ..['min_rtt_ms'] = 0
      ..['btlbw_mbps'] = 0
      ..['window_lo'] = 0
      ..['window_hi'] = 0;
    await tester.pumpWidget(board(DashboardView(
      status: Status.fromJson(j),
      error: null,
      switching: false,
      pending: null,
      onSwitch: (_) {},
      onRetry: () async {},
      rateUp: 0,
      rateDown: 0,
    )));
    expect(find.textContaining('0.0 ms', findRichText: true), findsNothing);
    expect(find.textContaining('— ms', findRichText: true), findsOneWidget);
    expect(find.textContaining('— Mbit/s', findRichText: true), findsOneWidget);
    expect(find.text('none', findRichText: true), findsOneWidget);
    expect(find.text('not measured on this session'), findsOneWidget);
  });

  testWidgets(
      'with no core the board says service is suspended and offers to try again',
      (tester) async {
    bigWindow(tester);
    var retried = 0;
    await tester.pumpWidget(board(DashboardView(
      status: null,
      error: 'Connection refused',
      switching: false,
      pending: null,
      onSwitch: (_) {},
      onRetry: () async => retried++,
    )));
    expect(find.text('Service suspended'), findsOneWidget);
    expect(find.text('Connection refused'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(retried, 1);
    // The panel does not know where yamabiko is: nothing to start it with.
    expect(find.text('Start service'), findsNothing);
  });

  testWidgets(
      'the shell checks every exit once when it opens, and again when asked',
      (tester) async {
    bigWindow(tester);
    var nodeCalls = 0;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/status') {
        return http.Response(jsonEncode(statusJson(tracks: true)), 200);
      }
      if (r.url.path == '/nodes') {
        nodeCalls++;
        return http.Response(jsonEncode(nodesJson), 200);
      }
      return http.Response('{}', 200);
    }));
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)), home: HomeShell(api: api)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(nodeCalls, 1);
    expect(find.text('no answer'), findsOneWidget);
    expect(find.text('2 of 4 in service'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Check'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(nodeCalls, 2);
    // The status poll runs every second; several seconds add no more checks.
    await tester.pump(const Duration(seconds: 3));
    expect(nodeCalls, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'each track is drawn with what it carried between polls, on one scale',
      (tester) async {
    bigWindow(tester);
    // What the tracks have counted at each poll: (sent, received) for the
    // four of statusJson. The third poll is made two seconds after the
    // second; at the fourth the session was made anew and counts from nothing.
    const counts = [
      [(1000, 4000), (10, 10), (500, 1500), (40, 0)],
      [(1100, 4400), (12, 12), (600, 1900), (40, 0)],
      [(1500, 6000), (20, 20), (1700, 3900), (40, 0)],
      [(30, 70), (1, 1), (20, 30), (0, 0)],
    ];
    var poll = 0;
    var at = DateTime(2026, 1, 1, 12);
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/status') {
        final j = statusJson(tracks: true);
        final paths = (j['paths'] as List).cast<Map<String, dynamic>>();
        final now = counts[poll < counts.length ? poll : counts.length - 1];
        for (var i = 0; i < paths.length; i++) {
          paths[i]['sent'] = now[i].$1;
          paths[i]['received'] = now[i].$2;
        }
        poll++;
        return http.Response(jsonEncode(j), 200);
      }
      return http.Response('{}', 200);
    }));
    addTearDown(api.close);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(api: api, now: () => at, findLauncher: false)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    CarriedPainter drawn(int track) => tester
        .widget<CustomPaint>(find.byKey(ValueKey('carried:tokyo#$track')))
        .painter! as CarriedPainter;
    // One poll: nothing to take a difference of.
    expect(drawn(0).samples, isEmpty);
    // The panel asks every second; its clock says how long it has been.
    for (final seconds in [1, 2, 1]) {
      at = at.add(Duration(seconds: seconds));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(poll, 4);
    // A second: datagrams both ways, by the time between the polls. The
    // session made anew gives what it has counted since, not a fall below
    // nothing.
    expect(drawn(0).samples, [500.0, 1000.0, 100.0]);
    expect(drawn(1).samples, [4.0, 8.0, 2.0]);
    expect(drawn(2).samples, [500.0, 1550.0, 50.0]);
    expect(drawn(3).samples, [0.0, 0.0, 0.0]);
    // Every track against the most any of them carried.
    for (var t = 0; t < 4; t++) {
      expect(drawn(t).scale, 1550.0, reason: 'track $t');
    }
    await tester.pumpWidget(const SizedBox());
  });

  group('pictures', () {
    setUpAll(() async {
      final root = Platform.environment['FLUTTER_ROOT'];
      if (root == null) {
        return;
      }
      Future<void> load(String family, List<String> files) async {
        final loader = FontLoader(family);
        for (final f in files) {
          final file = File(f);
          if (!file.existsSync()) {
            continue;
          }
          loader
              .addFont(file.readAsBytes().then((b) => ByteData.view(b.buffer)));
        }
        await loader.load();
      }

      final fonts = '$root/bin/cache/artifacts/material_fonts';
      await load('Roboto', [
        '$fonts/Roboto-Regular.ttf',
        '$fonts/Roboto-Medium.ttf',
        '$fonts/Roboto-Bold.ttf',
        '$fonts/Roboto-Black.ttf'
      ]);
      await load('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
      // Every family asked for before the one that has a sign: one without a
      // font here is drawn in the tests' own, whose few signs include 中.
      const windows = r'C:\Windows\Fonts';
      await load('Segoe UI', ['$windows/segoeui.ttf', '$windows/segoeuib.ttf']);
      await load(
          'Yu Gothic UI', ['$windows/YuGothR.ttc', '$windows/YuGothB.ttc']);
      await load(
          'Microsoft YaHei UI', ['$windows/msyh.ttc', '$windows/msyhbd.ttc']);
      await load('Consolas', ['$windows/consola.ttf']);
    });

    Future<void> picture(WidgetTester tester, String name, Look l,
        {int tab = 0,
        Size size = const Size(1180, 860),
        WindowControls? window,
        CoreLauncher? launcher,
        bool alive = true,
        (String, String)? waiting,
        Future<void> Function(WidgetTester)? then}) async {
      bigWindow(tester, size);
      var polls = 0;
      var down = 3 * 1024 * 1024 * 1024, up = 12 * 1024 * 1024;
      var at = DateTime(2026, 1, 1, 12);
      final counted = List.filled(4, (0, 0)); // each track's (sent, received)
      final counted2 = List.filled(2, 0); // the second server's, received
      void carry2(int track, num received) =>
          counted2[track] += received.round();
      final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
        if (!alive) throw http.ClientException('connection refused');
        switch (r.url.path) {
          case '/status':
            // A minute and a half of traffic that rises and falls, ending on
            // 5.2 MB more down and 0.4 MB more up in the last second.
            polls++;
            final back = (pollsDrawn - polls).clamp(0, pollsDrawn);
            final moreDown =
                (5200000 * (1 - 0.62 * math.sin(back * 0.19).abs())).round();
            final moreUp =
                (400000 * (1 + 1.9 * math.pow(math.sin(back * 0.11), 2)))
                    .round();
            down += moreDown;
            up += moreUp;
            final j = statusJson(tracks: true, hops: true);
            if (waiting != null) {
              j['waiting'] = {'name': waiting.$1, 'problem': waiting.$2};
            }
            (j['stats'] as Map<String, dynamic>)
              ..['bytes_down'] = down
              ..['bytes_up'] = up;
            // The two tracks in service carry that between them, in shares
            // that drift; the one in reserve has its measuring packets alone.
            final share = 0.56 + 0.12 * math.sin(back * 0.07);
            void carry(int track, num sent, num received) {
              counted[track] = (
                counted[track].$1 + sent.round(),
                counted[track].$2 + received.round()
              );
            }

            carry(0, moreUp / 1300 * share, moreDown / 1300 * share);
            carry(
                2, moreUp / 1300 * (1 - share), moreDown / 1300 * (1 - share));
            carry(1, 3, 3);
            final paths = (j['paths'] as List).cast<Map<String, dynamic>>();
            for (var i = 0; i < paths.length; i++) {
              paths[i]['sent'] = (paths[i]['sent'] as int) + counted[i].$1;
              paths[i]['received'] =
                  (paths[i]['received'] as int) + counted[i].$2;
            }
            // The pictures show a configuration with lanes: two in service,
            // and one whose node is the exit that has not answered.
            // Two servers run: the one in use, which the work lane is set
            // to too, and the media lane's, of two tracks of its own.
            carry2(0, moreDown / 1300 * 0.20);
            carry2(1, moreDown / 1300 * 0.04);
            j['servers'] = [
              {
                'name': exits[1],
                'in_use': true,
                'lanes': ['work'],
                'rtt_ms': 53,
                'connections': 37,
                'score': 93,
                'paths': paths
              },
              {
                'name': 'sendai',
                'lanes': ['media'],
                'rtt_ms': 31,
                'connections': 12,
                'score': 98,
                'paths': [
                  for (var i = 0; i < 2; i++)
                    {
                      'id': i,
                      'active': i == 0,
                      'loss': 0.0,
                      'loss_in': i == 0 ? 0.004 : 0.0,
                      'rtt_ms': 31 + 6 * i,
                      'sent': counted2[i] ~/ 8,
                      'received': counted2[i]
                    }
                ]
              },
            ];
            j['lanes'] = [
              {
                'name': 'media',
                'exit': 'sendai',
                'on': 'sendai',
                'loss': 0.004
              },
              {'name': 'work', 'exit': 'tokyo', 'on': 'tokyo', 'loss': 0.034},
              {'name': 'games', 'exit': 'omiya', 'closed': true, 'refused': 4},
            ];
            return http.Response(jsonEncode(j), 200);
          case '/names':
            return http.Response.bytes(utf8.encode(jsonEncode(namesJson)), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          case '/logs':
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'last': logLines.length,
                  'lines': [
                    for (var i = 0; i < logLines.length; i++)
                      {'n': i + 1, 'text': logLines[i]}
                  ]
                })),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          case '/nodes':
            return http.Response(jsonEncode(nodesJson), 200);
          case '/socks/keys':
            const key =
                'yb_0123456789ABCDEFGHJKMNPQRSTVWXYZ0123456789ABCDEFGHJKMNPQRS';
            return http.Response(
                jsonEncode({
                  'listen': '0.0.0.0:1080',
                  'keys': [
                    for (final n in ['laptop', 'phone', 'tv'])
                      {
                        'name': n,
                        'links': [
                          'socks5://$n:$key@192.168.1.20:1080',
                          'http://$n:$key@192.168.1.20:1080'
                        ]
                      }
                  ]
                }),
                200);
          case '/socks/qr':
            return http.Response.bytes(
                File('test/qr-sample.png').readAsBytesSync(), 200);
          case '/flows':
            return http.Response(jsonEncode(flowsJson(polls)), 200);
          case '/config/fields':
            return http.Response(jsonEncode(fieldsJson), 200);
        }
        return http.Response('{}', 200);
      }));
      addTearDown(api.close);
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(l),
              home: HomeShell(
                  api: api,
                  now: () => at,
                  window: window,
                  launcher: launcher,
                  findLauncher: false))));
      await tester.pump();
      // Pictures are decoded off the test's clock: have the logo ready.
      await tester.runAsync(() => precacheImage(
          AssetImage(l.night ? 'assets/logo-night.png' : 'assets/logo.png'),
          tester.element(find.byType(HomeShell))));
      await tester.pump(const Duration(milliseconds: 60));
      for (var i = 1; i < pollsDrawn; i++) {
        at = at.add(
            const Duration(seconds: 1)); // each poll after the first: a rate
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 60));
      }
      if (tab > 0) {
        await tester.tap(find.byType(TopTab).at(tab));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        // A page's buttons take their colours over a moment once it has
        // loaded: the picture is of them settled.
        await tester.pump(const Duration(milliseconds: 400));
      }
      if (then != null) await then(tester);
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final out = File('$previewDir/$name.png');
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(bytes!.buffer.asUint8List());
      });
      await tester.pumpWidget(const SizedBox());
    }

    testWidgets('service, by day',
        (t) => picture(t, 'service-day', const Look(0, false)));
    testWidgets(
        'service, the whole page',
        (t) => picture(t, 'service-whole', const Look(0, false),
            size: const Size(1180, 1240)));
    testWidgets(
        'service, on a wide window',
        (t) => picture(t, 'service-wide', const Look(0, false),
            size: const Size(1680, 1240)));
    for (final l in [Lang.zh, Lang.ja]) {
      testWidgets('service, the whole page in ${l.name}', (t) async {
        lang.value = l;
        addTearDown(() => lang.value = Lang.en);
        await picture(t, 'service-whole-${l.name}', const Look(5, false),
            size: const Size(1180, 1240));
      });
    }
    testWidgets(
        'service, by night',
        (t) => picture(t, 'service-night', const Look(0, true),
            size: const Size(1180, 1040)));
    testWidgets(
        'service, on a narrow window',
        (t) => picture(t, 'service-narrow', const Look(3, false),
            size: const Size(820, 1400)));
    // The panel as its own title bar, in Chinese.
    testWidgets('service, without a title bar of the system\'s', (t) async {
      lang.value = Lang.zh;
      addTearDown(() => lang.value = Lang.en);
      await picture(t, 'service-own-titlebar', const Look(0, false),
          window: WindowControls(
              minimize: () {},
              toggleMaximize: () {},
              close: () {},
              startDrag: () {},
              maximized: ValueNotifier<bool>(false)));
    });
    for (final l in [Lang.en, Lang.zh, Lang.ja]) {
      testWidgets('a first start, in ${l.name}', (t) async {
        lang.value = l;
        addTearDown(() => lang.value = Lang.en);
        await picture(t, 'first-${l.name}', const Look(0, false),
            size: const Size(1180, 640),
            launcher: Starter([], first: true, able: false),
            alive: false);
      });
    }
    testWidgets('service, stopped, in zh', (t) async {
      lang.value = Lang.zh;
      addTearDown(() => lang.value = Lang.en);
      await picture(t, 'service-stopped-zh', const Look(0, false),
          size: const Size(1180, 640), launcher: Starter([]), alive: false);
    });
    testWidgets('service, reaching a server, in zh', (t) async {
      lang.value = Lang.zh;
      addTearDown(() => lang.value = Lang.en);
      await picture(t, 'service-waiting-zh', const Look(0, false),
          size: const Size(1180, 640),
          waiting: ('tokyo', 'no answer'),
          launcher: Starter([]), then: (t) async {
        await t.tap(find.byKey(const ValueKey('core-menu')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
      });
    });
    testWidgets('service, another line',
        (t) => picture(t, 'service-tsubasa', const Look(1, false)));
    testWidgets(
        'apps', (t) => picture(t, 'apps', const Look(0, false), tab: 1));
    testWidgets(
        'names',
        (t) => picture(t, 'names', const Look(0, false),
            tab: 2, size: const Size(1180, 1180)));
    Future<void> openBrowser(WidgetTester t) async {
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(seconds: 1));
        await t.pump(const Duration(milliseconds: 60));
      }
      await t.tap(find.text('browser'));
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets(
        'connections',
        (t) => picture(t, 'connections', const Look(0, false),
            tab: 3, then: openBrowser));
    testWidgets('connections, by night, in zh', (t) async {
      lang.value = Lang.zh;
      addTearDown(() => lang.value = Lang.en);
      await picture(t, 'connections-night-zh', const Look(1, true),
          tab: 3, then: openBrowser);
    });
    testWidgets('log', (t) => picture(t, 'log', const Look(0, false), tab: 4));
    // The devices page, with one key's card open on its code.
    Future<void> openPhone(WidgetTester t) async {
      await t.tap(find.text('phone'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final code = t.widget<Image>(find.byKey(const ValueKey('device-code')));
      await t.runAsync(() => precacheImage(
          code.image, t.element(find.byKey(const ValueKey('device-code')))));
      await t.pump(const Duration(milliseconds: 60));
    }

    testWidgets(
        'devices',
        (t) => picture(t, 'devices', const Look(0, false),
            tab: 5, then: openPhone));
    testWidgets(
        'devices, by night',
        (t) => picture(t, 'devices-night', const Look(0, true),
            tab: 5, then: openPhone));
    testWidgets('settings',
        (t) => picture(t, 'settings', const Look(0, false), tab: 6));
    // Every section of the form, each as tall as it runs.
    for (final (section, height) in [
      ('routing', 1500.0),
      ('names', 1100.0),
      ('mode', 1200.0),
      ('wire', 1700.0),
      ('repair', 1100.0),
      ('upkeep', 860.0)
    ]) {
      testWidgets(
          'settings, $section',
          (t) => picture(t, 'settings-$section', const Look(0, false),
                  tab: 6, size: Size(1180, height), then: (t) async {
                await t.tap(find.byKey(ValueKey('to:$section')));
                await t.pump();
                await t.pump(const Duration(milliseconds: 300));
              }));
    }
    testWidgets(
        'settings, on a narrow window',
        (t) => picture(t, 'settings-narrow', const Look(0, false),
            tab: 6, size: const Size(900, 900)));
    testWidgets('settings, by night',
        (t) => picture(t, 'settings-night', const Look(0, true), tab: 6));
  },
      skip: previewDir.isEmpty
          ? 'pass --dart-define=PREVIEW=<directory> to draw them'
          : null);
}

// The core lists exits configured as name=host:port by name alone; the sign
// then takes the address from the last check of that exit.
void addressFromCheck() {
  testWidgets('a named exit shows the address its check found', (tester) async {
    bigWindow(tester);
    final j = statusJson()
      ..['active'] = 'tokyo'
      ..['exits'] = ['sendai', 'tokyo', 'omiya'];
    Widget dash(Map<String, NodeCheck> checks) => board(DashboardView(
          status: Status.fromJson(j),
          error: null,
          switching: false,
          pending: null,
          onSwitch: (_) {},
          onRetry: () async {},
          checks: checks,
        ));
    await tester.pumpWidget(dash(const {}));
    expect(find.text('203.0.113.7:443'), findsNothing);
    await tester.pumpWidget(dash({
      for (final n in nodesJson) n['name'] as String: NodeCheck.fromJson(n),
    }));
    expect(
        find.descendant(
            of: find.byType(StationSign),
            matching: find.text('203.0.113.7:443')),
        findsOneWidget);
  });
}

// Rates come from the difference between two polls of the core's byte counts;
// there is none to show before the second, and none across a core that was
// restarted and counts from nothing again.
void trafficFigures() {
  test('a rate and an amount read as a person would say them', () {
    expect(rateParts(null), ('—', 'Mbit/s'));
    expect(rateParts(0), ('0', 'kbit/s'));
    expect(rateParts(50000), ('400', 'kbit/s'));
    expect(rateParts(1250000), ('10.0', 'Mbit/s'));
    expect(amount(512), '512 B');
    expect(amount(12 * 1024 * 1024), '12.0 MB');
    expect(amount(3 * 1024 * 1024 * 1024), '3.0 GB');
  });

  testWidgets('the shell turns two polls into a rate', (tester) async {
    bigWindow(tester);
    var down = 1000000, up = 500000;
    final api = Api('http://127.0.0.1:9301', client: MockClient((r) async {
      if (r.url.path == '/status') {
        final j = statusJson();
        (j['stats'] as Map<String, dynamic>)
          ..['bytes_down'] = down
          ..['bytes_up'] = up;
        return http.Response(jsonEncode(j), 200);
      }
      return http.Response('[]', 200);
    }));
    addTearDown(api.close);
    var at = DateTime(2026, 1, 1, 12);
    await tester.pumpWidget(MaterialApp(
        theme: buildTheme(const Look(0, false)),
        home: HomeShell(api: api, now: () => at)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    DashboardView dash() =>
        tester.widget<DashboardView>(find.byType(DashboardView));
    expect(dash().rateDown, isNull, reason: 'one poll is not a rate');
    expect(find.byKey(const ValueKey('secured')), findsOneWidget);

    down += 2500000; // 2.5 MB more by the next poll, a second later
    up += 125000;
    at = at.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(dash().rateDown, isNotNull);
    expect(dash().rateDown, 2500000);
    expect(dash().rateUp, 125000);
    expect(
        find.descendant(
            of: find.byType(Figure),
            matching: find.textContaining('20.0 Mbit/s', findRichText: true)),
        findsOneWidget);
    // The chart has that one sample, and a scale that holds it.
    expect(dash().history, [(2500000.0, 125000.0)]);
    expect(tester.widget<Text>(find.byKey(const ValueKey('chart-scale'))).data,
        'to 20.0 Mbit/s');

    down = 10; // the core was restarted
    up = 10;
    at = at.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(dash().rateDown, isNull);
    expect(dash().history.length, 1, reason: 'no rate, no sample');

    down += 125000; // and counts on from there
    at = at.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(dash().history, [(2500000.0, 125000.0), (125000.0, 0.0)]);

    // The chart holds two minutes: after that the oldest sample makes room.
    for (var i = 0; i < 119; i++) {
      down += 1000;
      at = at.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(dash().history.length, 120);
    expect(dash().history.first, (125000.0, 0.0));
    expect(dash().history.last, (1000.0, 0.0));
    await tester.pumpWidget(const SizedBox());
  });
}

// Set with --dart-define=CORE_SMOKE=<directory holding yamabiko.exe and a
// gui-start.toml that listens as a proxy> to start a real core with the
// launcher. Skipped otherwise.
const String coreSmokeDir = String.fromEnvironment('CORE_SMOKE');

void startingTheCore() {
  test('the launcher finds yamabiko beside the panel, or where it is told', () {
    final files = {
      r'C:\Apps\yamabiko\yamabiko.exe',
      r'C:\Apps\yamabiko\yamabiko.toml',
      '/opt/y/core',
      '/etc/y.toml'
    };
    final beside = CoreLauncher.find(
        environment: const {},
        panelExecutable: r'C:\Apps\yamabiko\yamabiko_gui.exe',
        windows: true,
        exists: files.contains);
    expect((beside?.core, beside?.config),
        (r'C:\Apps\yamabiko\yamabiko.exe', r'C:\Apps\yamabiko\yamabiko.toml'));
    final told = CoreLauncher.find(
        environment: const {
          'YAMABIKO_CORE': '/opt/y/core',
          'YAMABIKO_CONFIG': '/etc/y.toml'
        },
        panelExecutable: '/usr/bin/yamabiko_gui',
        windows: false,
        exists: files.contains);
    expect((told?.core, told?.config), ('/opt/y/core', '/etc/y.toml'));
    expect((beside?.first, beside?.service), (false, false));
    // No yamabiko, and there is nothing to start; no configuration, and a
    // first start makes it.
    expect(
        CoreLauncher.find(
            environment: const {},
            panelExecutable: r'C:\Elsewhere\yamabiko_gui.exe',
            windows: true,
            exists: files.contains),
        isNull);
    final first = CoreLauncher.find(
        environment: const {},
        panelExecutable: r'C:\Apps\yamabiko\yamabiko_gui.exe',
        windows: true,
        exists: (p) => p == beside!.core);
    expect((first?.config, first?.first), (beside?.config, true));
    // A service comes before what is beside the panel, which is what it is
    // brought up to; and answers in its own place, whatever its
    // configuration says.
    CoreLauncher? service(bool Function(String) exists) => CoreLauncher.find(
        environment: const {'ProgramFiles': r'P:\F', 'ProgramData': r'P:\D'},
        panelExecutable: r'C:\Apps\yamabiko\yamabiko_gui.exe',
        windows: true,
        exists: exists);
    final its = service((p) => true);
    expect((its?.core, its?.config, its?.service),
        (beside?.core, r'P:\D\yamabiko\yamabiko.toml', true));
    expect(its?.control(), r'unix:P:\D\yamabiko\yamabiko.sock');
    expect(service((p) => p.startsWith('P:'))?.core,
        r'P:\F\yamabiko\yamabiko.exe');
    expect(service((p) => p != r'P:\F\yamabiko\yamabiko.exe')?.service, isFalse,
        reason: 'a configuration left by a service that was taken away');
  });

  test('the panel asks yamabiko where its configuration says', () {
    String? at(String toml, {bool windows = true}) => CoreLauncher.controlIn(
        toml, windows ? r'C:\Apps\y\yamabiko.toml' : '/home/u/y/yamabiko.toml',
        windows: windows);
    expect(at('control = "unix:yamabiko.sock"\n'),
        r'unix:C:\Apps\y\yamabiko.sock');
    expect(at("control = 'unix:yamabiko.sock'  # beside it\n", windows: false),
        'unix:/home/u/y/yamabiko.sock');
    expect(at(r'control = "unix:D:\s\y.sock"'), r'unix:D:\s\y.sock');
    expect(
        at('control = "unix:/run/y.sock"', windows: false), 'unix:/run/y.sock');
    expect(at('control = "127.0.0.1:9311"\r\n'), 'http://127.0.0.1:9311');
    // None, an empty one, one in a comment or inside a table: none.
    for (final none in [
      'tun-addr = "10.9.0.2/24"\n',
      'control = ""\n',
      '# control = "127.0.0.1:9311"\n',
      '[names]\ncontrol = "127.0.0.1:9311"\n',
    ]) {
      expect(at(none), isNull, reason: none);
    }
  });

  test('a configuration needs rights unless it only listens as a proxy', () {
    expect(CoreLauncher.needsRights('tun-addr = "10.9.0.2/24"\n'), isTrue);
    expect(
        CoreLauncher.needsRights('socks-listen = "127.0.0.1:1080"\n'), isFalse);
    expect(
        CoreLauncher.needsRights(
            "server = \"x:1\"\r\n  socks-listen='127.0.0.1:1080'  # proxy\r\n"),
        isFalse);
    expect(
        CoreLauncher.needsRights(
            'socks-listen = ""\ntun-addr = "10.9.0.2/24"\n'),
        isTrue);
    expect(CoreLauncher.needsRights('# socks-listen = "127.0.0.1:1080"\n'),
        isTrue);
    expect(
        CoreLauncher.needsRights(
            'mode = "adapter"\nsocks-listen = "127.0.0.1:1080"\n'),
        isTrue);
    expect(
        CoreLauncher.needsRights(
            'socks-listen = "127.0.0.1:1080"\nmode = "proxy"\n'),
        isFalse);
    // Only the top-level key counts: one inside a table is another setting.
    expect(
        CoreLauncher.needsRights('[other]\nsocks-listen = "127.0.0.1:1080"\n'),
        isTrue);
  });

  test(
      'the command is yamabiko itself, or the system prompt for rights around it',
      () {
    const l = CoreLauncher(
        r"C:\My Apps\it's\yamabiko.exe", r'C:\My Apps\yamabiko.toml');
    final (plainExe, plainArgs) = l.command(windows: true, withRights: false);
    expect(plainExe, l.core);
    expect(
        plainArgs, ['-config', l.config, '-log', r'C:\My Apps\yamabiko.log']);
    final (exe, args) = l.command(windows: true, withRights: true);
    expect(exe, 'powershell.exe');
    expect(
        args.last,
        "Start-Process -FilePath 'C:\\My Apps\\it''s\\yamabiko.exe' "
        "-ArgumentList '-config','\"C:\\My Apps\\yamabiko.toml\"','-log','\"C:\\My Apps\\yamabiko.log\"' "
        "-Verb RunAs -WindowStyle Hidden");
    const u = CoreLauncher('/opt/y/yamabiko', '/etc/y.toml');
    final (unixExe, unixArgs) = u.command(windows: false, withRights: true);
    expect(unixExe, 'pkexec');
    expect(unixArgs, [
      '/opt/y/yamabiko',
      '-config',
      '/etc/y.toml',
      '-log',
      '/etc/yamabiko.log'
    ]);
  });

  testWidgets('with yamabiko beside it, the suspended board offers to start it',
      (tester) async {
    bigWindow(tester);
    var started = 0;
    Widget suspended({required bool starting}) => board(DashboardView(
          status: null,
          error: null,
          switching: false,
          pending: null,
          onSwitch: (_) {},
          onRetry: () async {},
          onStart: () async => started++,
          starting: starting,
        ));
    await tester.pumpWidget(suspended(starting: false));
    await tester.tap(find.text('Start service'));
    expect(started, 1);
    await tester.pumpWidget(suspended(starting: true));
    await tester.tap(find.text('Start service'));
    expect(started, 1, reason: 'not twice while one start is under way');
  });

  test('a real yamabiko, started by the launcher, answers its control address',
      () async {
    const core = '$coreSmokeDir\\yamabiko.exe',
        config = '$coreSmokeDir\\gui-start.toml';
    final launcher = CoreLauncher.find(
        environment: const {'YAMABIKO_CORE': core, 'YAMABIKO_CONFIG': config},
        panelExecutable: core,
        windows: true);
    expect(launcher, isNotNull);
    await launcher!.start();
    // The test binding answers every HTTP request itself; this one is real.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final api = Api('http://127.0.0.1:9301');
    Status? status;
    for (var i = 0; i < 30 && status == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        status = await api.status();
      } catch (_) {}
    }
    addTearDown(api.close);
    expect(status, isNotNull, reason: 'no /status from the core within 15 s');
    // ignore: avoid_print
    print(
        'core up: active ${status!.active}, secured ${status.secured}, ${status.tracks.length} tracks');

    // Its log can be read, and reading on from the end gives nothing twice.
    final log = await api.logs(0);
    expect(log.lines.map((l) => l.text).join('\n'), contains('control plane'));
    expect((await api.logs(log.last)).lines.where((l) => l.n <= log.last),
        isEmpty);

    // Stopped through the control plane it goes away; started again it is back
    // on the same address, counting its log from one.
    Future<bool> gone() async {
      for (var i = 0; i < 25; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        try {
          await api.status();
        } catch (_) {
          return true;
        }
      }
      return false;
    }

    final asked = DateTime.now();
    await api.quit();
    expect(await gone(), isTrue, reason: 'still answering 5 s after /quit');
    final stopped = DateTime.now().difference(asked);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await launcher.start();
    Status? again;
    for (var i = 0; i < 30 && again == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        again = await api.status();
      } catch (_) {}
    }
    expect(again, isNotNull, reason: 'the second start did not come up');
    final relog = await api.logs(log.last + 1000);
    expect(relog.lines.first.n, 1);
    // ignore: avoid_print
    print(
        'stopped in ${stopped.inMilliseconds} ms, up again, ${relog.lines.length} log lines');
    await api.quit(); // leave nothing running
    expect(await gone(), isTrue);
  },
      skip: coreSmokeDir.isEmpty
          ? 'pass --dart-define=CORE_SMOKE=<directory> to start a real core'
          : null,
      timeout: const Timeout(Duration(seconds: 80)));
}
