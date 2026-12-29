// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// The tunnel mode on an Android device, as it is installed: the application
// raises the system VPN, the core brings the tunnel up against a test exit,
// and the run page says it is connected. A page fetched from another process
// goes through the tunnel and the run page's counters show it.
//
// Run against an exit built from tool/trialexit (UDP on 127.0.0.1:15300 on the
// machine running the device; an emulator reaches that loopback as 10.0.2.2,
// a phone at the machine's own address); the system's VPN permission is
// granted first so no dialog comes up:
//
//	adb shell appops set dev.yamabiko.yamabiko_trial ACTIVATE_VPN allow
//	flutter test integration_test/tunnel_test.dart -d <device> \
//	    --dart-define=EXIT=10.0.2.2:15300 --dart-define=PASSWORD=... \
//	    --dart-define=PAGE=http://<the page trialexit printed>/ --dart-define=PAGE_BYTES=262144
//
// TUNNEL_UP is printed once connected, for the caller that fetches PAGE from
// another process then; the test waits for the tunnel's byte counters to move.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_core/yamabiko_core.dart';
import 'package:yamabiko_trial/app_state.dart';
import 'package:yamabiko_trial/main.dart';
import 'package:yamabiko_trial/models.dart';
import 'package:yamabiko_trial/widgets.dart';

const exitAt = String.fromEnvironment('EXIT');
const password = String.fromEnvironment('PASSWORD');
const pageBytes = int.fromEnvironment('PAGE_BYTES');

/// Pumps frames until [done] says so, for [limit] at most.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  required String why,
  Duration limit = const Duration(seconds: 90),
}) async {
  final until = DateTime.now().add(limit);
  while (DateTime.now().isBefore(until)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (done()) return;
  }
  fail(
    '$why (conn=${AppState.instance.conn}, error=${AppState.instance.lastError})\n'
    '${AppState.instance.errorLogs}',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'the system VPN comes up, a page goes through the tunnel, and it stops',
    (tester) async {
      expect(
        exitAt,
        isNotEmpty,
        reason: 'EXIT was not given: see the top of this file',
      );
      expect(pageBytes, greaterThan(0), reason: 'PAGE_BYTES was not given');

      // One node already: the exit on the machine the device is attached to.
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
        'nodes',
        jsonEncode([
          const NodeConfig(
            name: 'test',
            server: exitAt,
            password: password,
            obfs: false,
            fec: false,
            paths: 1,
            transport: 'udp',
          ).toJson(),
        ]),
      );
      await sp.setInt('active', 0);
      await sp.setString('split', 'global');
      // No external ip-api lookup in the emulator test: startup must not
      // depend on the runner's internet, the tunnel is the thing under test.
      await sp.setBool('ipLookup', false);

      AppState.instance.themeMode = 'light';
      AppState.instance.palette = 'yamabiko';
      await tester.pumpWidget(const YamabikoApp());
      await AppState.instance.load();

      expect(await YamabikoCore.version(), isNotEmpty);
      await pumpUntil(
        tester,
        () => find.byIcon(Icons.play_arrow_rounded).evaluate().isNotEmpty,
        why: 'the run page did not offer to connect',
        limit: const Duration(seconds: 30),
      );
      expect(AppState.instance.conn, ConnState.stopped);

      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await pumpUntil(
        tester,
        () => AppState.instance.conn == ConnState.connected,
        why: 'the tunnel did not come up',
        limit: const Duration(seconds: 90),
      );
      expect(await YamabikoCore.tunnelRunning(), isTrue);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      // The run page's byte counter before the page is fetched from outside.
      final before = AppState.instance.stats?.bytesDown ?? 0;
      // Tell the caller it may now fetch the page from another process.
      // ignore: avoid_print
      print('TUNNEL_UP');

      // The page fetched from outside the application (the shell's uid goes
      // through the VPN, the application's own does not) comes to the read
      // loop and into the core: bytesDown grows by the page's size.
      await pumpUntil(
        tester,
        () => (AppState.instance.stats?.bytesDown ?? 0) >= before + pageBytes,
        why:
            'the page did not come through the tunnel (bytesDown '
            '${AppState.instance.stats?.bytesDown} from $before)',
        limit: const Duration(seconds: 120),
      );

      // Switching the split while connected rebuilds the tunnel with the new
      // configuration: the control shows the new mode and the tunnel, torn
      // down and raised again, comes back as connected.
      final was = AppState.instance.connectedAt;
      // 出站模式 card sits below the fold: bring it in before tapping.
      final ruleLabel = find.text('规则模式');
      await tester.scrollUntilVisible(
        ruleLabel,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(ruleLabel);
      await tester.pump();
      expect(
        tester
            .widget<SegmentedControl<SplitMode>>(
              find.byType(SegmentedControl<SplitMode>),
            )
            .value,
        SplitMode.rule,
        reason: 'the split control did not show the mode it was switched to',
      );
      await pumpUntil(
        tester,
        () =>
            AppState.instance.conn == ConnState.connected &&
            AppState.instance.connectedAt != was,
        why: 'the tunnel did not come back after switching to rule mode',
        limit: const Duration(seconds: 90),
      );

      // Back to the top for the round switch.
      final stopButton = find.byIcon(Icons.stop_rounded);
      await tester.scrollUntilVisible(
        stopButton,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      await tester.tap(stopButton);
      await tester.pump();
      await pumpUntil(
        tester,
        () => AppState.instance.conn == ConnState.stopped,
        why: 'the tunnel did not stop',
        limit: const Duration(seconds: 30),
      );
      final downBy = DateTime.now().add(const Duration(seconds: 30));
      while (await YamabikoCore.tunnelRunning()) {
        if (DateTime.now().isAfter(downBy)) {
          fail('the native tunnel was still up after stop');
        }
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(await YamabikoCore.tunnelRunning(), isFalse);
      // ignore: avoid_print
      print('TUNNEL_DOWN');
    },
  );
}
