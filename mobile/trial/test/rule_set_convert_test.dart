import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/rule_set_convert.dart';

void main() {
  const yaml = '''
payload:
  - '+.example.com'
  - "www.example.org"
  - ads.tracker
  - IP-CIDR,203.0.113.0/24,no-resolve
  - IP-CIDR6,2001:db8::/32
  - PROCESS-NAME,game.exe
# comment
''';

  test('YAML payload -> wire lines (domain)', () {
    final out = convertRuleSet(
      yaml,
      behavior: 'domain',
      verdict: 'direct',
      format: RuleFormat.wire,
    );
    expect(out, [
      'suffix|example.com|direct',
      'exact|www.example.org|direct',
      'exact|ads.tracker|direct',
    ]);
  });

  test('YAML payload -> clash lines (domain)', () {
    final out = convertRuleSet(
      yaml,
      behavior: 'domain',
      verdict: 'proxy',
      format: RuleFormat.clash,
    );
    expect(out, [
      'DOMAIN-SUFFIX,example.com',
      'DOMAIN,www.example.org',
      'DOMAIN,ads.tracker',
    ]);
  });

  test('ipcidr behavior keeps only IPv4 networks', () {
    final out = convertRuleSet(
      yaml,
      behavior: 'ipcidr',
      verdict: 'block',
      format: RuleFormat.wire,
    );
    expect(out, ['cidr|203.0.113.0/24|block']);
  });

  test('Clash / dnsmasq / +. forms are read', () {
    const clash = '''
DOMAIN-SUFFIX,google.com
DOMAIN,exact.example,proxy
DOMAIN-KEYWORD,tracker
IP-CIDR,198.51.100.0/24
server=/local.test/114.114.114.114
+.another.test
''';
    final out = convertRuleSet(
      clash,
      behavior: 'domain',
      verdict: 'proxy',
      format: RuleFormat.wire,
    );
    expect(
      out,
      containsAll([
        'suffix|google.com|proxy',
        'exact|exact.example|proxy',
        'keyword|tracker|proxy',
        'suffix|local.test|proxy',
        'suffix|another.test|proxy',
      ]),
    );
    expect(out.length, 5);
  });

  test('duplicates collapse and malformed CIDRs are dropped', () {
    final dup = convertRuleSet(
      '+.example.com\n.example.com\n*.example.com\n1.2.3.0/24\n',
      behavior: 'domain',
      verdict: 'direct',
      format: RuleFormat.wire,
    );
    expect(dup, ['suffix|example.com|direct']);

    final bad = convertRuleSet(
      'IP-CIDR,300.1.2.0/24\nIP-CIDR,1.2.3.4/99\nIP-CIDR,10.0.0.0/8\n',
      behavior: 'ipcidr',
      verdict: 'direct',
      format: RuleFormat.clash,
    );
    expect(bad, ['IP-CIDR,10.0.0.0/8']);
  });

  test('disabled entries are dropped', () {
    final out = convertRuleSet(
      yaml,
      behavior: 'domain',
      verdict: 'direct',
      format: RuleFormat.wire,
      disabled: const {'suffix|example.com'},
    );
    expect(
      out,
      containsAll(['exact|www.example.org|direct', 'exact|ads.tracker|direct']),
    );
    expect(out.any((l) => l.contains('example.com')), isFalse);
  });
}
