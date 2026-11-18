import 'dart:convert';

/// User-configurable options for the Claude Code service. [buildArgs] is the
/// single source of truth for the CLI command line (also shown in Settings).
class ClaudeCodeConfig {
  String customPath;
  String fallbackModel;
  String settingSources; // '' (none) | 'project' | 'user,project'
  double maxBudgetUsd; // 0 = no cap
  List<String> allowedTools;
  List<String> disallowedTools;
  List<String> extraDeny;
  List<String> addDirs;
  String extraInstructions;

  ClaudeCodeConfig({
    this.customPath = '',
    this.fallbackModel = '',
    this.settingSources = '',
    this.maxBudgetUsd = 0,
    List<String>? allowedTools,
    List<String>? disallowedTools,
    List<String>? extraDeny,
    List<String>? addDirs,
    this.extraInstructions = '',
  }) : allowedTools = allowedTools ?? [],
       // Web tools can carry data out in URLs and fetch untrusted content: off by default.
       disallowedTools = disallowedTools ?? ['WebFetch', 'WebSearch'],
       extraDeny = extraDeny ?? [],
       addDirs = addDirs ?? [];

  static const baseDeny = [
    'Read(./.env)',
    'Read(./.env.*)',
    'Read(**/.env)',
    'Read(**/.env.*)',
    'Read(**/*.pem)',
    'Read(**/*.key)',
    'Read(**/*.p12)',
    'Read(**/*.pfx)',
    'Read(**/id_rsa*)',
    'Read(**/id_ed25519*)',
    'Read(**/secrets/**)',
    'Read(**/credentials*)',
    'Read(~/.ssh/**)',
    'Read(~/.aws/**)',
  ];

  static const placeholderNote =
      'Some values in the user\'s messages are replaced with placeholders such as [PERSON_1], [CARD_1] or [PASSWORD_1] '
      'by a data-protection layer; the user cannot share the originals. Treat placeholders as opaque values. Never write a '
      'placeholder into a file as if it were real data; when code needs such a value, read it from an environment variable or '
      'configuration instead. Some files (.env, keys, credentials) are blocked by policy; if access is denied, say so instead of '
      'working around it.';

  static String cliPermissionMode(String appMode) => switch (appMode) {
    'auto' => 'bypassPermissions',
    'ask' => 'default',
    _ => 'acceptEdits',
  };

  /// Denied paths: the fixed protection list plus the user's own (bare paths become Read(...) rules).
  List<String> get denyRules => [...baseDeny, for (final d in extraDeny) d.contains('(') ? d : 'Read($d)'];

  List<String> buildArgs({required String model, required String effort, required String permissionMode, String? resumeId}) {
    final instructions = extraInstructions.trim().isEmpty ? placeholderNote : '$placeholderNote\n\n${extraInstructions.trim()}';
    return [
      '-p',
      '--input-format',
      'stream-json',
      '--output-format',
      'stream-json',
      '--verbose',
      '--model',
      model,
      '--effort',
      effort,
      '--permission-mode',
      cliPermissionMode(permissionMode),
      '--strict-mcp-config',
      '--setting-sources',
      settingSources,
      '--settings',
      jsonEncode({
        'permissions': {'deny': denyRules},
      }),
      '--append-system-prompt',
      instructions,
      if (fallbackModel.trim().isNotEmpty) ...['--fallback-model', fallbackModel.trim()],
      if (maxBudgetUsd > 0) ...['--max-budget-usd', maxBudgetUsd.toStringAsFixed(2)],
      if (allowedTools.isNotEmpty) ...['--allowedTools', ...allowedTools],
      if (disallowedTools.isNotEmpty) ...['--disallowedTools', ...disallowedTools],
      if (addDirs.isNotEmpty) ...['--add-dir', ...addDirs],
      if (resumeId != null) ...['--resume', resumeId],
    ];
  }

  /// Human-readable command for the Settings preview (long JSON/prompt values shortened).
  String preview({required String model, required String effort, required String permissionMode}) {
    final args = buildArgs(model: model, effort: effort, permissionMode: permissionMode);
    String q(String a) {
      if (a.length > 60) a = '${a.substring(0, 57)}…';
      return a.isEmpty || a.contains(RegExp(r'[\s"*(){}]')) ? "'${a.replaceAll("'", r"'\''")}'" : a;
    }

    return 'claude ${args.map(q).join(' ')}';
  }

  Map<String, dynamic> toJson() => {
    'customPath': customPath,
    'fallbackModel': fallbackModel,
    'settingSources': settingSources,
    'maxBudgetUsd': maxBudgetUsd,
    'allowedTools': allowedTools,
    'disallowedTools': disallowedTools,
    'extraDeny': extraDeny,
    'addDirs': addDirs,
    'extraInstructions': extraInstructions,
  };

  factory ClaudeCodeConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return ClaudeCodeConfig();
    List<String>? list(String k) => (j[k] as List?)?.map((e) => '$e').toList();
    return ClaudeCodeConfig(
      customPath: j['customPath'] as String? ?? '',
      fallbackModel: j['fallbackModel'] as String? ?? '',
      settingSources: j['settingSources'] as String? ?? '',
      maxBudgetUsd: (j['maxBudgetUsd'] as num?)?.toDouble() ?? 0,
      allowedTools: list('allowedTools'),
      disallowedTools: list('disallowedTools'),
      extraDeny: list('extraDeny'),
      addDirs: list('addDirs'),
      extraInstructions: j['extraInstructions'] as String? ?? '',
    );
  }
}
