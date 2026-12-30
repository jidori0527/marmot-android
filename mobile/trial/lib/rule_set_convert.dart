// Pure Dart converter: a downloaded rule-set body -> the line format the
// yamabiko cores read.  Kept free of Flutter / shared_preferences so it can be
// unit-tested with the plain Dart SDK (see rule_set_convert_test.dart).

import 'dart:convert';

enum RuleFormat { clash, wire }

bool _validIPv4Cidr(String v) {
  final parts = v.split('/');
  if (parts.length != 2) return false;
  final bits = int.tryParse(parts[1]);
  if (bits == null || bits < 0 || bits > 32) return false;
  final octets = parts[0].split('.');
  if (octets.length != 4) return false;
  for (final o in octets) {
    final n = int.tryParse(o);
    if (n == null || n < 0 || n > 255) return false;
  }
  return true;
}

/// [behavior] is 'domain' or 'ipcidr'; [verdict] is 'direct' / 'proxy' /
/// 'block'.  Supported input: YAML `payload:` lists (`+.example.com`, quoted
/// domains), Clash text lists (`DOMAIN-SUFFIX,`, `DOMAIN,`, `DOMAIN-KEYWORD,`,
/// `IP-CIDR,`), dnsmasq `server=/.../`, plain domains and bare IPv4 CIDRs.
/// Lines of other kinds (IP-CIDR6, PROCESS-NAME, IP-ASN, ...) are skipped.
List<String> convertRuleSet(
  String body, {
  required String behavior,
  required String verdict,
  required RuleFormat format,
  Set<String> disabled = const {},
}) {
  final out = <String>[];
  final seen = <String>{};
  for (final raw in const LineSplitter().convert(body)) {
    var line = raw.trim();
    if (line.isEmpty || line == 'payload:') continue;
    if (line.startsWith('#') || line.startsWith('//') || line.startsWith(';'))
      continue;
    final comment = line.indexOf(' #');
    if (comment >= 0) line = line.substring(0, comment).trim();
    if (line.startsWith('- ')) line = line.substring(2).trim();
    line = line
        .replaceFirst(RegExp(r"^[\x27\x22]"), '')
        .replaceFirst(RegExp(r"[\x27\x22]$"), '');
    if (line.isEmpty) continue;

    String? kind;
    String value = '';
    final comma = line.split(',');
    if (comma.length >= 2) {
      final head = comma[0].trim().toUpperCase();
      value = comma[1].trim();
      if (head == 'PROCESS-NAME' ||
          head == 'PROCESS-PATH' ||
          head == 'IP-ASN' ||
          head == 'RULE-SET' ||
          head == 'DOMAIN-REGEX' ||
          head == 'URL-REGEX' ||
          head == 'GEOSITE' ||
          head == 'GEOIP' ||
          head == 'MATCH') {
        continue; // rule kinds the two cores do not take
      }
      if (head == 'DOMAIN-SUFFIX') kind = 'suffix';
      if (head == 'DOMAIN' || head == 'FULL') kind = 'exact';
      if (head == 'DOMAIN-KEYWORD') kind = 'keyword';
      if (head == 'IP-CIDR') kind = 'cidr';
    }
    if (kind == null) {
      if (line.startsWith('+.')) {
        kind = 'suffix';
        value = line.substring(2);
      } else if (line.startsWith('*.')) {
        kind = 'suffix';
        value = line.substring(2);
      } else if (line.startsWith('.')) {
        kind = 'suffix';
        value = line.substring(1);
      } else if (line.startsWith('server=/')) {
        kind = 'suffix';
        value = line.substring(8).split('/').first;
      } else if (line.contains('/') && _validIPv4Cidr(line)) {
        kind = 'cidr';
        value = line;
      } else if (line.contains('.') &&
          !line.contains(' ') &&
          !line.contains('/')) {
        kind = 'exact';
        value = line;
      }
    }
    if (kind == null || value.isEmpty) continue;
    value = value.toLowerCase().trim();
    if (kind == 'cidr') {
      if (behavior != 'ipcidr') continue; // domain sets drop CIDR lines
      if (!_validIPv4Cidr(value)) continue; // IPv6 / malformed networks skipped
    } else if (behavior == 'ipcidr') {
      continue; // ipcidr sets drop domain lines
    }
    final wire = format == RuleFormat.clash
        ? switch (kind) {
            'suffix' => 'DOMAIN-SUFFIX,$value',
            'exact' => 'DOMAIN,$value',
            'keyword' => 'DOMAIN-KEYWORD,$value',
            'cidr' => 'IP-CIDR,$value',
            _ => '',
          }
        : '$kind|$value|$verdict';
    if (wire.isEmpty || !seen.add(wire)) continue;
    if (disabled.contains('$kind|$value')) continue;
    out.add(wire);
    if (out.length >= 200000) break;
  }
  return out;
}
