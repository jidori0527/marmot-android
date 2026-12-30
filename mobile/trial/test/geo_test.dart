import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/geo.dart';

void main() {
  test('nodeFlag reads the country from the node name', () {
    expect(nodeFlag('NL-Amsterdam'), '🇳🇱');
    expect(nodeFlag('HK-01'), '🇭🇰');
    expect(nodeFlag('香港 01'), '🇭🇰');
    expect(nodeFlag('日本-大阪'), '🇯🇵');
    expect(nodeFlag('ExampleNode'), '🌐');
    expect(nodeFlag('node'), '🌐');
  });
}
