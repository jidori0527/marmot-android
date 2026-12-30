import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/config.dart';
import 'package:yamabiko_trial/models.dart';

void main() {
  group('NodeConfig links', () {
    test('parses a tsubasa:// share link', () {
      final n = NodeConfig.fromLink(
        'tsubasa://p%40ss@198.51.100.10:15300?obfs=quic&hop=15000-15999'
        '&paths=4&sni=example.com#%E9%A6%99%E6%B8%AF%E8%8A%82%E7%82%B9',
      );
      expect(n, isNotNull);
      expect(n!.name, '香港节点');
      expect(n.server, '198.51.100.10:15300');
      expect(n.password, 'p@ss');
      expect(n.obfs, isTrue);
      expect(n.obfsPrefix, 'none');
      expect(n.hop, '15000-15999');
      expect(n.paths, 4);
      expect(n.sni, 'example.com');
      expect(n.transport, 'auto');
    });

    test('toLink round-trips through fromLink', () {
      const src = NodeConfig(
        name: 'NL 节点',
        server: '198.51.100.10:15300',
        password: 'a@b:c/d?e=1&f#g',
        hop: '15000-15999',
        sni: 'example.org',
        paths: 6,
        transport: 'tcp',
        obfsPrefix: 'tls',
      );
      final back = NodeConfig.fromLink(src.toLink());
      expect(back, isNotNull);
      expect(back!.name, src.name);
      expect(back.server, src.server);
      expect(back.password, src.password);
      expect(back.hop, src.hop);
      expect(back.sni, src.sni);
      expect(back.paths, src.paths);
      expect(back.transport, src.transport);
      expect(back.obfsPrefix, src.obfsPrefix);
    });

    test('rejects malformed input', () {
      expect(NodeConfig.fromLink(''), isNull);
      expect(NodeConfig.fromLink('http://198.51.100.10:15300'), isNull);
      expect(NodeConfig.fromLink('tsubasa://pw@198.51.100.10'), isNull);
      expect(NodeConfig.fromLink('not a link'), isNull);
    });

    test('feature tags follow the options', () {
      const n = NodeConfig(
        name: 'n',
        server: 'h:1',
        password: 'p',
        hop: '15000-15999',
        paths: 4,
      );
      expect(n.featureTags, ['QUIC 伪装', '4 路并发', '端口跳跃']);

      const quiet = NodeConfig(
        name: 'n',
        server: 'h:1',
        password: 'p',
        obfs: false,
        fec: false,
        paths: 1,
      );
      expect(quiet.featureTags, isEmpty);
    });

    test('look=quic is the Chrome handshake and takes the obfuscation', () {
      final n = NodeConfig.fromLink(
        'tsubasa://pw@198.51.100.10:15300?look=quic&sni=www.example.org#Look',
      );
      expect(n, isNotNull);
      expect(n!.look, 'quic');
      expect(n.obfs, isFalse);
      expect(n.sni, 'www.example.org');
      expect(n.toLink(), contains('look=quic'));
      expect(n.toLink(), contains('sni=www.example.org'));
      expect(n.featureTags, contains('Chrome 握手'));
      final cfg = buildConfig(n, split: SplitMode.rule);
      expect(cfg, contains('look = "quic"'));
      expect(cfg, contains('look-name = "www.example.org"'));
      expect(RegExp(r'\[obfs\]\nenabled = false').hasMatch(cfg), isTrue);
    });

    test('json round-trips', () {
      const n = NodeConfig(
        name: 'n',
        server: 'h:1',
        password: 'p',
        tunAddr: '10.9.0.2/24',
        mtu: 1400,
        obfs: false,
        obfsPrefix: 'tls',
        paths: 2,
        transport: 'udp',
        hop: '1-2',
        fec: false,
        sni: 'sni.example',
      );
      final b = NodeConfig.fromJson(n.toJson());
      expect(b.toJson(), n.toJson());
    });
  });

  group('端口跳跃', () {
    test('hopRange parses 低-高 and rejects junk', () {
      const n = NodeConfig(
        name: 'n',
        server: '198.51.100.10:15300',
        password: 'p',
        hop: '15000-15999',
      );
      expect(n.hopRange, (15000, 15999));
      expect(n.serverAt(15555), '198.51.100.10:15555');

      const none = NodeConfig(name: 'n', server: 'h:1', password: 'p', hop: '');
      expect(none.hopRange, isNull);

      const bad = NodeConfig(
        name: 'n',
        server: 'h:1',
        password: 'p',
        hop: '15999-15000',
      );
      expect(bad.hopRange, isNull);
      expect(bad.serverAt(1234), 'h:1234');
    });

    test('exitList spreads the range; hopExitNames matches it', () {
      const n = NodeConfig(
        name: 'n',
        server: '198.51.100.10:15300',
        password: 'p',
        hop: '15000-15999',
      );
      final list = exitList(n, rng: Random(7));
      expect(list, hasLength(kHopSpread));
      final ports = list.map((e) => int.parse(e.$2.split(':').last)).toSet();
      expect(ports, hasLength(kHopSpread));
      for (final p in ports) {
        expect(p, inInclusiveRange(15000, 15999));
      }
      expect(list.first.$1, 'n~1');
      expect(hopExitNames(n), hasLength(kHopSpread));
      expect(hopExitNames(n).first, 'n~1');

      const plain = NodeConfig(name: 'n', server: 'h:15300', password: 'p');
      expect(exitList(plain), [('n', 'h:15300')]);
      expect(hopExitNames(plain), isEmpty);

      final one = buildConfig(n, split: SplitMode.rule, exitPort: 15123);
      expect(one, contains('exits = ["n=198.51.100.10:15123"]'));
      final spread = buildConfig(n, split: SplitMode.rule);
      expect(
        RegExp(r'exits = \["n~1=198\.51\.100\.10:\d+", ').hasMatch(spread),
        isTrue,
      );
      // 自动: UDP first, TCP/TLS when UDP does not answer — the core's auto.
      expect(one, contains('transport = "auto"'));
      expect(
        buildConfig(
          const NodeConfig(
            name: 'n',
            server: 'h:15300',
            password: 'p',
            transport: 'udp',
          ),
          split: SplitMode.rule,
        ),
        contains('transport = "udp"'),
      );
    });
  });

  group('metrics', () {
    test('decodes the metrics snapshot', () {
      final s = StatsSnapshot.tryDecode('''{
        "rtt_ms": 42.5, "min_rtt_ms": 30, "btlbw_mbps": 80,
        "loss_pct": 0.5, "delivered": 1000, "recovered": 20,
        "bytes_up": 100, "bytes_down": 900,
        "secured": true, "max_wire": 1380,
        "hops": [{"hop": 1, "min_rtt_ms": 30, "loss_pct": 0.1, "btlbw_mbps": 60}]
      }''');
      expect(s, isNotNull);
      expect(s!.rttMs, 42.5);
      expect(s.recovered, 20);
      expect(s.maxWire, 1380);
      expect(s.hops, hasLength(1));
      expect(s.hops.first.minRttMs, 30);
      expect(s.transportChannel, 'UDP+BBR');
      expect(s.score, inInclusiveRange(0, 100));
    });

    test('empty or broken metrics decode to null', () {
      expect(StatsSnapshot.tryDecode(''), isNull);
      expect(StatsSnapshot.tryDecode('not json'), isNull);
    });
  });

  group('paths', () {
    test('decodes a multi-path control status', () {
      final ps = PathStat.listFromStatus('''{
        "active": "HK-Example", "version": "x",
        "paths": [
          {"id": 0, "active": true, "dead": false, "rtt_ms": 377, "sent": 9, "received": 50},
          {"id": 1, "active": false, "dead": false, "rtt_ms": 408, "loss": 0.021, "sent": 2, "received": 3}
        ]
      }''');
      expect(ps, hasLength(2));
      expect(ps.first.id, 0);
      expect(ps.first.active, isTrue);
      expect(ps.first.rttMs, 377);
      expect(ps.first.loss, isNull);
      expect(ps[1].active, isFalse);
      expect(ps[1].loss, closeTo(0.021, 1e-9));
    });

    test('single-path status has no paths array', () {
      expect(PathStat.listFromStatus('{"active":"a","stats":{}}'), isEmpty);
      expect(PathStat.listFromStatus('not json'), isEmpty);
    });
  });
}
