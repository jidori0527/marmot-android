import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/pages/run_page.dart';

PathStat _p(int id, {bool active = false}) => PathStat(
  id: id,
  active: active,
  dead: false,
  rttMs: 100 + id,
  sent: 0,
  received: 0,
);

void main() {
  test('shows only the configured number of tracks', () {
    // The link opened 6 flows while it hunts for ports; the node is set to 4.
    final all = [_p(0, active: true), _p(1), _p(2), _p(3), _p(4), _p(5)];
    final out = visibleTracks(all, 4);
    expect(out.length, 4);
    expect(out.map((p) => p.id), [0, 1, 2, 3]);
    expect(out.where((p) => p.active).length, 1);
  });

  test('an active trial path is kept over a standby one', () {
    final all = [
      _p(0),
      _p(1),
      _p(2),
      _p(3),
      _p(4, active: true),
      _p(5, active: true),
    ];
    final out = visibleTracks(all, 2);
    expect(out.map((p) => p.id), [4, 5]);
  });

  test('leaves a short list alone', () {
    final all = [_p(0, active: true), _p(1)];
    expect(identical(visibleTracks(all, 4), all), isTrue);
  });

  test('a single path stays a single track', () {
    final all = [_p(0), _p(1, active: true)];
    expect(visibleTracks(all, 1).map((p) => p.id), [1]);
  });
}
