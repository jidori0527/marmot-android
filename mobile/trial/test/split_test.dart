import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/app_state.dart';
import 'package:yamabiko_trial/config.dart';
import 'package:yamabiko_trial/models.dart';

void main() {
  group('name rules', () {
    test('a rule renders its route.rules line and parses back', () {
      final r = NameRule('suffix', 'example.com', 'proxy');
      expect(r.line, 'suffix,example.com,proxy');
      final back = NameRule.parse(r.line);
      expect(back, isNotNull);
      expect(back!.kind, 'suffix');
      expect(back.value, 'example.com');
      expect(back.verdict, 'proxy');
    });

    test('aliases and address rules', () {
      final r = NameRule.parse('domain-suffix,example.org,reject')!;
      expect(r.kind, 'suffix');
      expect(r.verdict, 'block');
      expect(NameRule.parse('cidr,1.0.0.0/8,direct'), isNull);
      expect(NameRule.parse('nonsense'), isNull);
    });

    test('a list rule keeps its path and says it is a list', () {
      final r = NameRule.parse('list,/data/user/0/x/files/lists/gfw.txt,proxy');
      expect(r, isNotNull);
      expect(r!.isList, isTrue);
      expect(r.kind, NameRule.listKind);
      expect(r.value, '/data/user/0/x/files/lists/gfw.txt');
      expect(r.line, 'list,/data/user/0/x/files/lists/gfw.txt,proxy');
      expect(NameRule.kinds.contains('list'), isFalse); // not hand-typed
    });

    test('json round trip and rejection', () {
      final r = NameRule.fromJson({
        'kind': 'keyword',
        'value': 'gift',
        'verdict': 'block',
      });
      expect(r, isNotNull);
      expect(r!.line, 'keyword,gift,block');
      expect(
        NameRule.fromJson({'kind': 'x', 'value': 'a', 'verdict': 'proxy'}),
        isNull,
      );
      expect(
        NameRule.fromJson({'kind': 'suffix', 'value': ' ', 'verdict': 'proxy'}),
        isNull,
      );
    });
  });

  group('names report', () {
    test('decodes what the desk reports', () {
      final rep = NamesReport.tryDecode(
        jsonEncode({
          'enabled': true,
          'stats': {
            'questions': 12,
            'direct': 3,
            'proxy': 7,
            'blocked': 2,
            'rules': 3,
          },
          'recent': [
            {
              'at': '2026-12-19T12:00:00Z',
              'name': 'chatgpt.com',
              'type': 'A',
              'verdict': 'proxy',
              'by': 'probe',
              'count': 2,
            },
            {
              'name': 'example.org',
              'verdict': 'proxy',
              'by': 'suffix,example.org,work',
              'lane': 'work',
              'count': 1,
            },
          ],
        }),
      );
      expect(rep, isNotNull);
      expect(rep!.stat('questions'), 12);
      expect(rep.stat('rules'), 3);
      expect(rep.recent, hasLength(2));
      expect(rep.recent.first.name, 'chatgpt.com');
      expect(rep.recent.first.verdict, 'proxy');
      expect(rep.recent.first.by, 'probe');
      expect(rep.recent.last.lane, 'work');
    });

    test('a desk that is off is no report', () {
      expect(NamesReport.tryDecode('{"enabled": false}'), isNull);
      expect(NamesReport.tryDecode('not json'), isNull);
    });
  });

  group('lanes and flows', () {
    test('lanes decode from a status body', () {
      final ls = LaneView.listFromStatus(
        jsonEncode({
          'active': 'HK',
          'lanes': [
            {
              'name': 'work',
              'exit': 'JP',
              'on': 'JP',
              'rtt_ms': 42,
              'loss': 0.02,
              'connections': 5,
            },
            {
              'name': 'media',
              'exit': 'US',
              'closed': true,
              'problem': 'not a node of the config',
            },
          ],
        }),
      );
      expect(ls, hasLength(2));
      expect(ls.first.name, 'work');
      expect(ls.first.exit, 'JP');
      expect(ls.first.rttMs, 42);
      expect(ls.first.connections, 5);
      expect(ls[1].closed, isTrue);
      expect(ls[1].problem, 'not a node of the config');
      expect(LaneView.listFromStatus('{"active":"HK"}'), isEmpty);
    });

    test('flows decode from GET /flows', () {
      final fs = FlowRow.listFrom(
        jsonEncode([
          {
            'proto': 'tcp',
            'local': '10.9.0.2:40000',
            'remote': '91.108.56.117:443',
            'route': 'proxy',
            'app': 'Telegram',
            'host': 'telegram.org',
            'up': 100,
            'down': 900,
            'seen_ms': 30,
          },
        ]),
      );
      expect(fs, hasLength(1));
      expect(fs.first.app, 'Telegram');
      expect(fs.first.host, 'telegram.org');
      expect(fs.first.total, 1000);
    });
  });

  group('config with rules and lanes', () {
    const n = NodeConfig(
      name: 'HK',
      server: '198.51.100.10:15300',
      password: 'p',
    );

    test('name rules go into route.rules', () {
      final t = buildConfig(
        n,
        split: SplitMode.rule,
        nameRules: [
          NameRule('suffix', 'example.com', 'proxy'),
          NameRule('keyword', 'ads', 'block'),
        ],
      );
      expect(
        t,
        contains('rules = ["suffix,example.com,proxy", "keyword,ads,block"]'),
      );
      expect(t, contains('china-direct = true'));
      expect(t, isNot(contains('[lanes]')));
    });

    test('battery saver forces one path, no FEC, no hop and no lookups', () {
      const hopNode = NodeConfig(
        name: 'HK',
        server: '198.51.100.10:15300',
        password: 'p',
        paths: 4,
        fec: true,
        hop: '15000-15999',
      );
      final t = buildConfig(hopNode, split: SplitMode.rule, batterySaver: true);
      expect(t, contains('paths = 1'));
      expect(t, contains('[fec]\nenabled = false'));
      expect(t, contains('lookup = false'));
      expect(t, contains('exits = ["HK=198.51.100.10:15300"]'));
      expect(t, isNot(contains('HK~')));
    });

    test('lanes switch the config to nodes and add the table', () {
      const jp = NodeConfig(
        name: 'JP',
        server: '203.0.113.7:15300',
        password: 'q',
        transport: 'tcp',
        obfsPrefix: 'tls',
        sni: 'a.example',
      );
      final t = buildConfig(
        n,
        split: SplitMode.rule,
        nameRules: [NameRule('suffix', 'example.org', 'work')],
        lanes: {'work': 'JP'},
        nodes: [n, jp],
      );
      expect(t, contains('nodes = ['));
      expect(t, contains('active = "HK"'));
      expect(t, isNot(contains('exits =')));
      expect(t, contains('[lanes]\nwork = "JP"'));
      expect(t, contains('tsubasa://'));
      // the lane's node is in the list with its own transport and TLS name
      expect(t, contains('transport=tcp'));
      expect(t, contains('sni=a.example'));
      expect(t, contains('obfs=tls'));
    });

    test('lanes without nodes leave the exits config as it was', () {
      final t = buildConfig(n, split: SplitMode.rule, lanes: {'work': 'JP'});
      expect(t, contains('exits = ['));
      expect(t, isNot(contains('[lanes]')));
    });
  });

  group('subscription text', () {
    test('plain links, comments skipped', () {
      final nodes = AppState.parseSubscriptionText(
        'tsubasa://pw@1.2.3.4:15300?obfs=quic#Tokyo\n'
        '# comment\n'
        'tsubasa://pw@5.6.7.8:443?obfs=tls&transport=tcp&sni=a.b#Osaka\n',
      );
      expect(nodes, hasLength(2));
      expect(nodes.first.name, 'Tokyo');
      expect(nodes.first.obfs, isTrue);
      expect(nodes.first.obfsPrefix, 'none');
      expect(nodes.last.name, 'Osaka');
      expect(nodes.last.transport, 'tcp');
      expect(nodes.last.sni, 'a.b');
    });

    test('base64-wrapped list', () {
      final body = base64Encode(utf8.encode('tsubasa://pw@1.2.3.4:15300#A\n'));
      final nodes = AppState.parseSubscriptionText(body);
      expect(nodes, hasLength(1));
      expect(nodes.first.name, 'A');
    });

    test('no links at all', () {
      expect(AppState.parseSubscriptionText('nothing here'), isEmpty);
    });
  });
}
