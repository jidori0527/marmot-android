import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/theme.dart';
import 'package:yamabiko_trial/widgets.dart';

class _Picker extends StatefulWidget {
  const _Picker();
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  int _v = 0;

  @override
  Widget build(BuildContext context) {
    return SegmentedControl<int>(
      values: const [0, 1],
      labels: const ['A', 'B'],
      value: _v,
      onChanged: (v) => setState(() => _v = v),
    );
  }
}

void main() {
  testWidgets('the chosen segment fills with the accent', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 304, child: _Picker())),
        ),
      ),
    );
    Color colorOf(String label) {
      final box = tester.widget<AnimatedContainer>(
        find
            .ancestor(
              of: find.text(label),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    expect(colorOf('A'), YamabikoColors.green);
    expect(colorOf('B'), isNot(YamabikoColors.green));

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();

    expect(colorOf('B'), YamabikoColors.green);
    expect(colorOf('A'), isNot(YamabikoColors.green));
  });
}
