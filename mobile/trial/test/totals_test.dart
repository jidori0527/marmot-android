import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/widgets.dart';

StatsSnapshot snap({
  int up = 0,
  int down = 0,
  int delivered = 0,
  int recovered = 0,
}) => StatsSnapshot(
  rttMs: 0,
  minRttMs: 0,
  btlBwMbps: 0,
  lossPct: 0,
  delivered: delivered,
  recovered: recovered,
  bytesUp: up,
  bytesDown: down,
  secured: true,
  hops: const [],
  at: DateTime(2026),
);

void main() {
  group('MetricTotals', () {
    test('counts up across an exit move that restarts the counters', () {
      final t = MetricTotals();
      t.fold(snap(up: 100, down: 5000, delivered: 10, recovered: 1));
      expect(t.bytesDown, 5000);
      t.fold(snap(up: 150, down: 9000, delivered: 20, recovered: 3));
      expect(t.bytesDown, 9000);
      expect(t.delivered, 20);
      // 端口跳跃: a new client in the core starts from zero.
      t.fold(snap(up: 0, down: 3, delivered: 0, recovered: 0));
      expect(t.bytesDown, 9003);
      expect(t.delivered, 20);
      t.fold(snap(up: 40, down: 400, delivered: 4, recovered: 0));
      expect(t.bytesUp, 190);
      expect(t.bytesDown, 9400);
      expect(t.delivered, 24);
      expect(t.recovered, 3);
    });

    test('a move\'s first reading is the new client\'s, whatever its size', () {
      final t = MetricTotals();
      t.fold(snap(up: 100, down: 1000, delivered: 5, recovered: 0));
      // Heavy traffic after the move: the new counter is already above the
      // old one; startClient adds it whole instead of subtracting.
      t.startClient(snap(up: 10, down: 5000, delivered: 9, recovered: 1));
      expect(t.bytesDown, 6000);
      expect(t.delivered, 14);
      expect(t.recovered, 1);
      t.fold(snap(up: 20, down: 5200, delivered: 10, recovered: 1));
      expect(t.bytesDown, 6200);
    });

    test('reset clears the totals and the base', () {
      final t = MetricTotals();
      t.fold(snap(up: 10, down: 10, delivered: 1));
      t.reset();
      expect(t.bytesDown, 0);
      expect(t.delivered, 0);
      t.fold(snap(up: 1, down: 2, delivered: 1, recovered: 1));
      expect(t.bytesDown, 2);
      expect(t.recovered, 1);
    });
  });

  group('formatCount', () {
    test('keeps small counts plain and suffixes big ones', () {
      expect(formatCount(0), '0');
      expect(formatCount(999), '999');
      expect(formatCount(1000), '1K');
      expect(formatCount(444839), '444.8K');
      expect(formatCount(1234567), '1.2M');
      expect(formatCount(2500000000), '2.5G');
    });

    test('rounds up into the next unit instead of 1000K', () {
      expect(formatCount(999949), '999.9K');
      expect(formatCount(999950), '1M');
      expect(formatCount(999999), '1M');
      expect(formatCount(999999999), '1G');
      expect(formatCount(999950000), '1G');
    });
  });
}
