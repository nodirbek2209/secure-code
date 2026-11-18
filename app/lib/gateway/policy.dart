import 'detectors.dart';

enum PolicyAction {
  allow('Allow', 'Send unchanged'),
  mask('Mask', 'Reversible placeholder, restored in the answer'),
  redact('Redact', 'Irreversibly removed'),
  block('Block', 'Refuse the whole request');

  final String label;
  final String description;
  const PolicyAction(this.label, this.description);

  static PolicyAction parse(String? s) =>
      PolicyAction.values.firstWhere((a) => a.name == s, orElse: () => PolicyAction.mask);
}

class Policy {
  final Map<String, PolicyAction> actions;
  final List<String> internalDomains;
  final List<String> keywords;
  final List<String> allowlist;

  Policy({
    required this.actions,
    this.internalDomains = const [],
    this.keywords = const [],
    this.allowlist = const [],
  });

  factory Policy.defaults() => Policy(
        actions: {
          for (final t in entityTypes.keys) t: PolicyAction.mask,
          'PRIVATE_KEY': PolicyAction.redact,
        },
        internalDomains: const ['corp.local', 'internal', 'intra'],
        keywords: const [],
        allowlist: const ['noreply@anthropic.com', 'noreply@github.com'],
      );

  PolicyAction actionFor(String type) => actions[type] ?? PolicyAction.mask;

  DetectorConfig get detectorConfig =>
      DetectorConfig(internalDomains: internalDomains, keywords: keywords, allowlist: allowlist);

  Policy copyWith({
    Map<String, PolicyAction>? actions,
    List<String>? internalDomains,
    List<String>? keywords,
    List<String>? allowlist,
  }) =>
      Policy(
        actions: actions ?? this.actions,
        internalDomains: internalDomains ?? this.internalDomains,
        keywords: keywords ?? this.keywords,
        allowlist: allowlist ?? this.allowlist,
      );

  Map<String, dynamic> toJson() => {
        'actions': actions.map((k, v) => MapEntry(k, v.name)),
        'internalDomains': internalDomains,
        'keywords': keywords,
        'allowlist': allowlist,
      };

  factory Policy.fromJson(Map<String, dynamic> j) {
    final d = Policy.defaults();
    final raw = (j['actions'] as Map?)?.cast<String, dynamic>() ?? {};
    return Policy(
      actions: {...d.actions, ...raw.map((k, v) => MapEntry(k, PolicyAction.parse(v as String?)))},
      internalDomains: (j['internalDomains'] as List?)?.cast<String>() ?? d.internalDomains,
      keywords: (j['keywords'] as List?)?.cast<String>() ?? d.keywords,
      allowlist: (j['allowlist'] as List?)?.cast<String>() ?? d.allowlist,
    );
  }
}
