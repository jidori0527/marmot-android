import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yamabiko_trial/design.dart';
import 'package:yamabiko_trial/glass.dart';
import 'package:yamabiko_trial/pages/design_page.dart';
import 'package:yamabiko_trial/theme.dart';
import 'package:yamabiko_trial/widgets.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Design.instance.reset();
  });

  test('design tokens round-trip through JSON and clamp outliers', () {
    const t = DesignTokens(
      radius: 1.2,
      density: 0.9,
      typeSize: 1.1,
      blur: 12,
      shadow: 0.5,
      glass: false,
    );
    final back = DesignTokens.fromJson(t.toJson());
    expect(back.radius, 1.2);
    expect(back.density, 0.9);
    expect(back.typeSize, 1.1);
    expect(back.blur, 12);
    expect(back.shadow, 0.5);
    expect(back.glass, false);

    final wild = DesignTokens.fromJson({
      'radius': 9.0,
      'density': 0.1,
      'typeSize': 4.0,
      'blur': -5,
      'shadow': 99,
    });
    expect(wild.radius, 1.6);
    expect(wild.density, 0.8);
    expect(wild.typeSize, 1.15);
    expect(wild.blur, 0);
    expect(wild.shadow, 1.5);
    expect(wild.glass, true);
  });

  test('design set() notifies and persists', () async {
    SharedPreferences.setMockInitialValues({});
    var notified = 0;
    void listener() => notified++;
    Design.instance.addListener(listener);
    await Design.instance.set(const DesignTokens(radius: 1.3));
    Design.instance.removeListener(listener);
    expect(notified, 1);
    expect(Design.instance.tokens.radius, 1.3);
    // A fresh load reads the value back.
    Design.instance.tokens = DesignTokens.defaults;
    await Design.instance.load();
    expect(Design.instance.tokens.radius, 1.3);
  });

  test(
    'glass is on by default and an old saved design turns it on once',
    () async {
      expect(DesignTokens.defaults.glass, isTrue);

      // A design saved before 2.9.11: glass off, no marker.
      SharedPreferences.setMockInitialValues({
        'design': '{"radius":1.2,"density":1.0,"typeSize":1.0,"blur":18.0,"shadow":1.0,"glass":false}',
      });
      Design.instance.tokens = DesignTokens.defaults;
      await Design.instance.load();
      expect(Design.instance.tokens.glass, isTrue);
      expect(Design.instance.tokens.radius, 1.2);

      // From then on the switch is the user's own: off sticks across a reload.
      await Design.instance.set(Design.instance.tokens.copyWith(glass: false));
      await Design.instance.load();
      expect(Design.instance.tokens.glass, isFalse);
    },
  );

  testWidgets('density scales card padding', (tester) async {
    final key = GlobalKey();
    Widget app() => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: AppCard(child: SizedBox(key: key, width: 10, height: 10)),
        ),
      ),
    );
    await tester.pumpWidget(app());
    final a = tester.getTopLeft(find.byKey(key));
    Design.instance.tokens = const DesignTokens(density: 1.2);
    await tester.pumpWidget(app());
    final b = tester.getTopLeft(find.byKey(key));
    expect(b.dy - a.dy, closeTo(20 * 0.2, 0.01));
    expect(b.dx - a.dx, closeTo(20 * 0.2, 0.01));
  });

  testWidgets('glass off swaps the frosted surface for a flat card', (
    tester,
  ) async {
    await Design.instance.set(const DesignTokens(glass: true));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: GlassSurface(child: Text('x'))),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);

    await Design.instance.set(const DesignTokens(glass: false));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('radius token rounds the segmented control', (tester) async {
    Widget app() => MaterialApp(
      home: Scaffold(
        body: SegmentedControl<String>(
          values: const ['a', 'b'],
          labels: const ['a', 'b'],
          value: 'a',
          onChanged: (_) {},
        ),
      ),
    );
    await tester.pumpWidget(app());
    BoxDecoration deco() =>
        tester
                .widget<AnimatedContainer>(
                  find
                      .descendant(
                        of: find.byType(SegmentedControl<String>),
                        matching: find.byType(AnimatedContainer),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;
    expect((deco().borderRadius! as BorderRadius).topLeft.x, 22);
    Design.instance.tokens = const DesignTokens(radius: 1.5);
    await tester.pumpWidget(app());
    expect((deco().borderRadius! as BorderRadius).topLeft.x, 33);
  });

  test('YamabikoColors palette still resolves', () {
    expect(YamabikoColors.green, isNot(equals(Colors.transparent)));
  });

  testWidgets('design page shows its knobs and resets', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: DesignPage()));
    expect(find.text('设计参数'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(5));
    expect(find.text('恢复默认'), findsOneWidget);
    expect(find.text('玻璃材质'), findsOneWidget);

    await Design.instance.set(const DesignTokens(radius: 1.4));
    await tester.pump();
    await tester.tap(find.text('恢复默认'));
    await tester.pump();
    expect(Design.instance.tokens.radius, 1.0);
  });
}
