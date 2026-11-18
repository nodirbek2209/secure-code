import 'dart:math' as math;

/// A piece of sensitive data found in text.
class Finding {
  final String type;
  final int start;
  final int end;
  final String value;

  /// Human-readable reason this was detected (shown in the Scanner).
  final String rule;
  const Finding(this.type, this.start, this.end, this.value, {this.rule = ''});

  @override
  String toString() => '$type($value)';
}

/// Matches placeholders produced by the gateway, e.g. `[PERSON_1]`.
final placeholderPattern = RegExp(r'\[([A-Z][A-Z_]*)_(\d+)\]');

/// Entity types the detector knows about, with a human description.
const entityTypes = <String, String>{
  'PRIVATE_KEY': 'PEM private keys',
  'API_KEY': 'Provider API keys and tokens (Anthropic, OpenAI, AWS, GitHub, Slack...)',
  'JWT': 'JSON Web Tokens',
  'PASSWORD': 'Passwords and secrets in assignments, configs and connection strings',
  'HIGH_ENTROPY': 'Random-looking quoted strings (possible secrets)',
  'CARD': 'Bank card numbers (Luhn checked)',
  'IBAN': 'IBAN account numbers (mod-97 checked)',
  'EMAIL': 'E-mail addresses',
  'PHONE': 'International phone numbers (incl. +998)',
  'PASSPORT': 'Passport numbers (AA1234567 format)',
  'PERSON': 'Names after customer/client/mijoz/клиент... context words',
  'INTERNAL_IP': 'Private network IPv4 addresses',
  'INTERNAL_HOST': 'Hostnames under your internal domains',
  'KEYWORD': 'Your confidential keywords (project code names, customer list)',
};

class DetectorConfig {
  final List<String> internalDomains;
  final List<String> keywords;
  final List<String> allowlist;
  const DetectorConfig({this.internalDomains = const [], this.keywords = const [], this.allowlist = const []});
}

class _Rule {
  final String type;
  final RegExp re;
  final int group;
  final bool Function(String value)? validate;
  final int priority;
  final String rule;
  const _Rule(this.type, this.re, {this.group = 0, this.validate, this.priority = 5, this.rule = ''});
}

final _staticRules = <_Rule>[
  _Rule(
    'PRIVATE_KEY',
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----'),
    priority: 10,
    rule: 'PEM private-key block (BEGIN … PRIVATE KEY)',
  ),
  _Rule(
    'API_KEY',
    RegExp(
      r'(?:sk-ant-[A-Za-z0-9_\-]{20,}|sk-(?:proj-)?[A-Za-z0-9_\-]{20,}|AKIA[0-9A-Z]{16}'
      r'|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{22,}|xox[abprs]-[A-Za-z0-9\-]{10,}'
      r'|AIza[0-9A-Za-z_\-]{35}|[sr]k_live_[0-9A-Za-z]{20,}|glpat-[A-Za-z0-9_\-]{20,})',
    ),
    priority: 9,
    rule: 'known provider key prefix (sk-ant-, sk-, AKIA, ghp_, xox…, AIza, sk_live_, glpat-)',
  ),
  _Rule(
    'JWT',
    RegExp(r'eyJ[A-Za-z0-9_\-]{8,}\.eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}'),
    priority: 9,
    rule: 'JSON Web Token structure (eyJ….eyJ….signature)',
  ),
  // scheme://user:password@host -> only the password part is sensitive.
  _Rule(
    'PASSWORD',
    RegExp(r'''\b[a-z][a-z0-9+.\-]{1,20}://[^\s:/@'"]+:([^\s@'"/]+)@[^\s'"]+'''),
    group: 1,
    validate: (v) => !_looksLikeReference(v),
    priority: 8,
    rule: 'password inside a connection URL (scheme://user:password@host)',
  ),
  // password = "x", "secret": "x", DB password is x, parol: x, пароль: x
  _Rule(
    'PASSWORD',
    RegExp(
      r'''(?:password|passwd|pwd|pass|secret|token|api[_\-]?key|access[_\-]?key|client[_\-]?secret|auth|parol|пароль)'''
      r'''[A-Za-z_\-]*["']?\s*(?:[:=]|=>|\bis\b|\b(?:edi|был)\b)\s*(["']?)([^\s"',;`)]{3,}[^\s"',;`).])\1''',
      caseSensitive: false,
    ),
    group: 2,
    validate: (v) => !_looksLikeReference(v),
    priority: 7,
    rule: 'value after a password / secret / token / parol / пароль keyword (code references like os.environ are ignored)',
  ),
  _Rule('CARD', RegExp(r'\b(?:\d[ \-]?){12,18}\d\b'), validate: _validCard, priority: 6, rule: '13–19 digits that pass the Luhn checksum'),
  _Rule(
    'IBAN',
    RegExp(r'\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]){11,30}\b'),
    validate: _validIban,
    priority: 6,
    rule: 'IBAN format that passes the mod-97 checksum',
  ),
  _Rule('EMAIL', RegExp(r'\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b'), priority: 5, rule: 'e-mail address pattern'),
  _Rule(
    'PHONE',
    RegExp(r'\+\d[\d \-()]{8,17}\d'),
    validate: (v) {
      final n = v.replaceAll(RegExp(r'\D'), '').length;
      return n >= 10 && n <= 15;
    },
    priority: 5,
    rule: 'international number: + and 10–15 digits',
  ),
  _Rule('PASSPORT', RegExp(r'\b[A-Z]{2}\d{7}\b'), priority: 4, rule: 'passport format: 2 letters + 7 digits'),
  _Rule(
    'PERSON',
    RegExp(
      r"(?:\b[Cc]ustomer|\b[Cc]lient|\b[Pp]atient|\b[Ee]mployee|\bMr\.?|\bMrs\.?|\bMs\.?|\b[Mm]ijoz|\b[Xx]odim"
      r"|[Кк]лиент[а-я]*|[Сс]отрудник[а-я]*)\s+((?:[A-ZА-ЯЁ][a-zа-яё'ʻ’]+)(?:\s+[A-ZА-ЯЁ][a-zа-яё'ʻ’]+){1,2})",
    ),
    group: 1,
    priority: 4,
    rule: 'capitalised name after a context word (Customer, Client, Mijoz, Клиент…)',
  ),
  _Rule(
    'INTERNAL_IP',
    RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b'),
    validate: _privateIp,
    priority: 4,
    rule: 'private IPv4 range (10.x, 172.16–31.x, 192.168.x)',
  ),
  _Rule(
    'HIGH_ENTROPY',
    RegExp(r'''["'`]([A-Za-z0-9+/=_\-]{32,})["'`]'''),
    group: 1,
    validate: _isHighEntropySecret,
    priority: 2,
    rule: 'quoted random-looking string (entropy ≥ 4.3 bits, mixed case and digits)',
  ),
];

bool _looksLikeReference(String v) {
  final s = v.trim();
  if (s.isEmpty || s.startsWith('[') || s.startsWith(r'$') || s.startsWith('{')) return true;
  if (placeholderPattern.hasMatch(s)) return true;
  const literals = {'null', 'none', 'true', 'false', 'undefined', 'nil', 'required', 'optional', 'string'};
  if (literals.contains(s.toLowerCase())) return true;
  if (RegExp(r'^\*+$').hasMatch(s)) return true;
  final lower = s.toLowerCase();
  if (lower.contains('password') || lower.contains('secret') || lower.contains('token')) return true;
  if (s.contains('(') || s.contains('<')) return true;
  // Code expressions such as os.environ / process.env.X / config.db.password
  if (RegExp(r'^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$').hasMatch(s)) return true;
  if (lower.startsWith('os.') || lower.startsWith('process.') || lower.startsWith('env')) return true;
  return false;
}

bool _validCard(String v) {
  final digits = v.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 13 || digits.length > 19) return false;
  if (RegExp(r'^(\d)\1+$').hasMatch(digits)) return false;
  var sum = 0;
  var alt = false;
  for (var i = digits.length - 1; i >= 0; i--) {
    var d = digits.codeUnitAt(i) - 48;
    if (alt) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
    alt = !alt;
  }
  return sum % 10 == 0;
}

bool _validIban(String v) {
  final s = v.replaceAll(' ', '');
  if (s.length < 15 || s.length > 34) return false;
  final rearranged = s.substring(4) + s.substring(0, 4);
  var rem = 0;
  for (final c in rearranged.codeUnits) {
    final part = (c >= 65 && c <= 90) ? '${c - 55}' : String.fromCharCode(c);
    for (final ch in part.codeUnits) {
      rem = (rem * 10 + (ch - 48)) % 97;
    }
  }
  return rem == 1;
}

bool _privateIp(String v) {
  final p = v.split('.').map(int.tryParse).toList();
  if (p.any((x) => x == null || x > 255)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

double shannonEntropy(String s) {
  final counts = <int, int>{};
  for (final c in s.codeUnits) {
    counts[c] = (counts[c] ?? 0) + 1;
  }
  var h = 0.0;
  for (final n in counts.values) {
    final p = n / s.length;
    h -= p * math.log(p) / math.ln2;
  }
  return h;
}

bool _isHighEntropySecret(String v) {
  if (!RegExp(r'[A-Z]').hasMatch(v) || !RegExp(r'[a-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) {
    return false;
  }
  return shannonEntropy(v) >= 4.3;
}

/// Regex-first detection engine (checksums + entropy + context rules).
class Detector {
  final DetectorConfig config;
  late final List<_Rule> _rules;

  Detector(this.config) {
    _rules = [..._staticRules];
    final domains = config.internalDomains
        .map((d) => d.trim().replaceFirst(RegExp(r'^\*?\.'), ''))
        .where((d) => d.isNotEmpty)
        .map(RegExp.escape)
        .toList();
    if (domains.isNotEmpty) {
      _rules.add(
        _Rule(
          'INTERNAL_HOST',
          RegExp('\\b(?:[A-Za-z0-9\\-]+\\.)*(?:${domains.join('|')})\\b', caseSensitive: false),
          priority: 5,
          rule: 'host under an internal domain from your policy',
        ),
      );
    }
    final kws = config.keywords.map((k) => k.trim()).where((k) => k.isNotEmpty).toList()..sort((a, b) => b.length.compareTo(a.length));
    if (kws.isNotEmpty) {
      _rules.add(
        _Rule(
          'KEYWORD',
          RegExp('(?<![\\w])(?:${kws.map(RegExp.escape).join('|')})(?![\\w])', caseSensitive: false),
          priority: 6,
          rule: 'confidential keyword from your policy',
        ),
      );
    }
  }

  List<Finding> detect(String text) {
    if (text.length < 4) return const [];
    final allow = config.allowlist.map((a) => a.toLowerCase()).toSet();
    // Never re-detect inside our own placeholders.
    final protected = placeholderPattern.allMatches(text).map((m) => [m.start, m.end]).toList();

    final candidates = <(Finding, int)>[];
    for (final rule in _rules) {
      for (final m in rule.re.allMatches(text)) {
        final value = m.group(rule.group);
        if (value == null || value.isEmpty) continue;
        if (rule.validate != null && !rule.validate!(value)) continue;
        if (allow.contains(value.toLowerCase())) continue;
        final start = rule.group == 0 ? m.start : m.start + m.group(0)!.indexOf(value);
        final end = start + value.length;
        if (protected.any((p) => start < p[1] && end > p[0])) continue;
        candidates.add((Finding(rule.type, start, end, value, rule: rule.rule), rule.priority));
      }
    }
    // Resolve overlaps: higher priority first, then longer span.
    candidates.sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      if (c != 0) return c;
      return (b.$1.end - b.$1.start).compareTo(a.$1.end - a.$1.start);
    });
    final chosen = <Finding>[];
    for (final (f, _) in candidates) {
      if (chosen.every((c) => f.end <= c.start || f.start >= c.end)) chosen.add(f);
    }
    chosen.sort((a, b) => a.start.compareTo(b.start));
    return chosen;
  }
}
