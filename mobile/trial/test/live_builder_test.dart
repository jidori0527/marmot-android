import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/widgets.dart';

class _Beacon extends ChangeNotifier {
  void ping() => notifyListeners();
}

void main() {
  testWidgets('LiveBuilder stays quiet while its tab is off stage', (
    tester,
  ) async {
    final beacon = _Beacon();
    var builds = 0;
    Widget app({required bool on}) => MaterialApp(
      home: TickerMode(
        enabled: on,
        child: LiveBuilder(
          listenable: beacon,
          builder: (context, _) {
            builds++;
            return const SizedBox();
          },
        ),
      ),
    );

    await tester.pumpWidget(app(on: false));
    expect(builds, 1);
    beacon.ping();
    await tester.pump();
    expect(builds, 1); // hidden tab: the tick does not rebuild the page

    await tester.pumpWidget(app(on: true));
    expect(builds, 2); // shown again: catches up

    beacon.ping();
    await tester.pump();
    expect(builds, 3);
  });
}
