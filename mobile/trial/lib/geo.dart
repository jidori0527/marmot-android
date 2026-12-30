// Yamabiko Android client — the flag of a node, from what its name says.
//
// Nodes are named by hand ("NL-Amsterdam", "香港-01", "东京 BGP"); there is no
// country field to read, so the name itself is the source: a two-letter
// country code in capitals at the start, or a place name anywhere in it.

/// Country codes that read as a country at the start of a node name.
const Set<String> _alpha2 = {
  'ae', 'ar', 'at', 'au', 'be', 'bg', 'br', 'ca', 'ch', 'cl', 'cn', 'cz', //
  'de', 'dk', 'ee', 'eg', 'es', 'fi', 'fr', 'gb', 'gr', 'hk', 'hu', 'id', //
  'ie', 'il', 'in', 'it', 'jp', 'kr', 'kz', 'lt', 'lv', 'mo', 'mx', 'my', //
  'nl', 'no', 'nz', 'ph', 'pl', 'pt', 'ro', 'rs', 'ru', 'sa', 'se', 'sg', //
  'si', 'sk', 'th', 'tr', 'tw', 'ua', 'us', 'vn', 'za',
};

/// Place words people put in a node name → the country's code.
const Map<String, String> _places = {
  '香港': 'hk', '台湾': 'tw', '台北': 'tw', '日本': 'jp', '东京': 'jp', //
  '大阪': 'jp', '新加坡': 'sg', '狮城': 'sg', '美国': 'us', '洛杉矶': 'us', //
  '圣何塞': 'us', '硅谷': 'us', '纽约': 'us', '西雅图': 'us', '芝加哥': 'us', //
  '达拉斯': 'us', '韩国': 'kr', '首尔': 'kr', '德国': 'de', '法兰克福': 'de', //
  '英国': 'gb', '伦敦': 'gb', '荷兰': 'nl', '阿姆斯特丹': 'nl', '法国': 'fr', //
  '巴黎': 'fr', '加拿大': 'ca', '多伦多': 'ca', '温哥华': 'ca', //
  '澳大利亚': 'au', '澳洲': 'au', '悉尼': 'au', '俄罗斯': 'ru', '莫斯科': 'ru', //
  '印度': 'in', '孟买': 'in', '土耳其': 'tr', '巴西': 'br', '马来西亚': 'my', //
  '泰国': 'th', '越南': 'vn', '印尼': 'id', '菲律宾': 'ph', '阿根廷': 'ar', //
  '南非': 'za', '迪拜': 'ae', '阿联酋': 'ae', '瑞士': 'ch', '瑞典': 'se', //
  '挪威': 'no', '芬兰': 'fi', '波兰': 'pl', '西班牙': 'es', '意大利': 'it', //
  '爱尔兰': 'ie', '葡萄牙': 'pt', '奥地利': 'at', '捷克': 'cz', //
  '乌克兰': 'ua', '以色列': 'il', '墨西哥': 'mx', '新西兰': 'nz', //
};

/// The flag for a node: "NL-Amsterdam" → 🇳🇱, "香港 01" → 🇭🇰, otherwise 🌐.
String nodeFlag(String name) {
  final code = _countryCode(name);
  if (code == null) return '🌐';
  return String.fromCharCodes([
    0x1F1E6 + code.codeUnitAt(0) - 0x61,
    0x1F1E6 + code.codeUnitAt(1) - 0x61,
  ]);
}

String? _countryCode(String name) {
  final s = name.trim();
  final m = RegExp(r'^([A-Z]{2})(?![A-Za-z])').firstMatch(s);
  if (m != null) {
    final c = m.group(1)!.toLowerCase();
    if (_alpha2.contains(c)) return c;
  }
  for (final e in _places.entries) {
    if (s.contains(e.key)) return e.value;
  }
  return null;
}
