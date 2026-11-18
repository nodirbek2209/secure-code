import 'dart:convert';

import 'detectors.dart';
import 'policy.dart';

/// Session-consistent, memory-only mapping between real values and placeholders.
/// The same value always gets the same placeholder, so conversation history
/// re-masks identically on every request (keeps prompt caching working too).
class Vault {
  final _byValue = <String, String>{};
  final _byPlaceholder = <String, String>{};
  final _counters = <String, int>{};

  String placeholderFor(String type, String value) {
    final key = '$type\u0000$value';
    final existing = _byValue[key];
    if (existing != null) return existing;
    final n = (_counters[type] ?? 0) + 1;
    _counters[type] = n;
    final ph = '[${type}_$n]';
    _byValue[key] = ph;
    _byPlaceholder[ph] = value;
    return ph;
  }

  String? valueFor(String placeholder) => _byPlaceholder[placeholder];
  int get size => _byPlaceholder.length;

  void clear() {
    _byValue.clear();
    _byPlaceholder.clear();
    _counters.clear();
  }

  /// Replace known placeholders in [text]. In [jsonEscaped] mode the
  /// replacement is escaped so it can live inside a JSON string literal.
  String restore(String text, {bool jsonEscaped = false}) {
    if (!text.contains('[')) return text;
    return text.replaceAllMapped(placeholderPattern, (m) {
      final v = _byPlaceholder[m.group(0)!];
      if (v == null) return m.group(0)!;
      if (!jsonEscaped) return v;
      final enc = jsonEncode(v);
      return enc.substring(1, enc.length - 1);
    });
  }
}

/// Result of scanning/masking one request.
class MaskReport {
  final Map<String, int> counts = {};
  final Map<String, PolicyAction> actions = {};
  final Set<String> blockedTypes = {};

  bool get blocked => blockedTypes.isNotEmpty;
  int get total => counts.values.fold(0, (a, b) => a + b);

  void add(String type, PolicyAction action) {
    counts[type] = (counts[type] ?? 0) + 1;
    actions[type] = action;
    if (action == PolicyAction.block) blockedTypes.add(type);
  }
}

class Masker {
  final Detector detector;
  final Policy policy;
  final Vault vault;

  Masker(this.policy, this.vault) : detector = Detector(policy.detectorConfig);

  // Coding agents resend the whole conversation every turn. Strings already
  // scanned are served from this cache (and not re-counted in statistics).
  final _cache = <String, (String, Set<String>)>{};
  static const _cacheLimit = 20000;

  /// Mask a single string according to policy.
  String maskText(String text, MaskReport report) {
    final cached = _cache[text];
    if (cached != null) {
      report.blockedTypes.addAll(cached.$2);
      return cached.$1;
    }
    final fresh = MaskReport();
    final masked = _maskUncached(text, fresh);
    fresh.counts.forEach((k, v) => report.counts[k] = (report.counts[k] ?? 0) + v);
    report.actions.addAll(fresh.actions);
    report.blockedTypes.addAll(fresh.blockedTypes);
    if (_cache.length > _cacheLimit) _cache.clear();
    _cache[text] = (masked, fresh.blockedTypes);
    return masked;
  }

  String _maskUncached(String text, MaskReport report) {
    final findings = detector.detect(text);
    if (findings.isEmpty) return text;
    final out = StringBuffer();
    var last = 0;
    for (final f in findings) {
      final action = policy.actionFor(f.type);
      if (action == PolicyAction.allow) continue;
      report.add(f.type, action);
      out.write(text.substring(last, f.start));
      switch (action) {
        case PolicyAction.mask:
          out.write(vault.placeholderFor(f.type, f.value));
        case PolicyAction.redact:
        case PolicyAction.block:
          out.write('[REDACTED_${f.type}]');
        case PolicyAction.allow:
          out.write(f.value);
      }
      last = f.end;
    }
    out.write(text.substring(last));
    return out.toString();
  }

  // Keys whose string values are protocol data, never user content.
  static const _skipKeys = {
    'type',
    'id',
    'tool_use_id',
    'name',
    'model',
    'signature',
    'data',
    'media_type',
    'role',
    'cache_control',
    'metadata',
    'tools',
    'tool_choice',
    'stop_sequences',
    'url',
    'thinking',
    'output_config',
    'context_management',
    'mcp_servers',
    'container',
  };

  /// Recursively mask every user-content string in an Anthropic Messages body.
  dynamic maskJson(dynamic node, MaskReport report) {
    if (node is String) return maskText(node, report);
    if (node is List) return node.map((e) => maskJson(e, report)).toList();
    if (node is Map) {
      // Thinking blocks are signed by the provider: leave them byte-exact.
      final t = node['type'];
      if (t == 'thinking' || t == 'redacted_thinking' || t == 'image') return node;
      return node.map<String, dynamic>((k, v) => MapEntry(k as String, _skipKeys.contains(k) ? v : maskJson(v, report)));
    }
    return node;
  }

  /// Restore placeholders in a non-streamed Messages response.
  dynamic restoreJson(dynamic node) {
    if (node is String) return vault.restore(node);
    if (node is List) return node.map(restoreJson).toList();
    if (node is Map) {
      final t = node['type'];
      if (t == 'thinking' || t == 'redacted_thinking') return node;
      return node.map<String, dynamic>((k, v) => MapEntry(k as String, _skipKeys.contains(k) ? v : restoreJson(v)));
    }
    return node;
  }
}
