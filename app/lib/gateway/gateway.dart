import 'dart:async';

import 'audit.dart';
import 'detectors.dart';
import 'masker.dart';
import 'policy.dart';

/// "What the AI provider received" sample for the side-by-side view.
class Preview {
  final DateTime time;
  final String original;
  final String masked;
  final Map<String, int> counts;
  Preview(this.time, this.original, this.masked, this.counts);
}

/// In-process security layer. Nothing runs as a server: the built-in agent
/// calls [protect] on everything before it leaves the app and [restore] on
/// what comes back. The vault lives only in memory.
class SecurityGateway {
  Policy _policy;
  final Vault vault = Vault();
  late Masker _masker;
  final AuditLog audit;
  String userName;
  final previews = <Preview>[];
  final _changes = StreamController<void>.broadcast();

  SecurityGateway({required Policy policy, required this.audit, this.userName = 'local'}) : _policy = policy {
    _masker = Masker(policy, vault);
  }

  Stream<void> get changes => _changes.stream;
  Policy get policy => _policy;

  set policy(Policy p) {
    _policy = p;
    _masker = Masker(p, vault);
    _changes.add(null);
  }

  /// Mask a JSON-like value (string, content blocks, ...).
  T protect<T>(T node, MaskReport report) => _masker.maskJson(node, report) as T;

  String protectText(String text, MaskReport report) => _masker.maskText(text, report);

  /// Restore placeholders to real values (for display and local tool execution).
  T restore<T>(T node) => _masker.restoreJson(node) as T;

  String restoreText(String text) => vault.restore(text);

  /// Raw findings for highlighting (does not touch the session vault).
  List<Finding> findings(String text) => _masker.detector.detect(text);

  /// Scan without touching the session vault (pre-send check in the composer).
  MaskReport scan(String text) {
    final r = MaskReport();
    Masker(_policy, Vault()).maskText(text, r);
    return r;
  }

  void addPreview(String original, String masked, Map<String, int> counts) {
    String clip(String s) => s.length > 4000 ? '${s.substring(0, 4000)}…' : s;
    previews.insert(0, Preview(DateTime.now(), clip(original), clip(masked), Map.of(counts)));
    if (previews.length > 30) previews.removeLast();
    _changes.add(null);
  }

  Future<void> record({required String model, required MaskReport report, required int status}) async {
    await audit.append(
      user: userName,
      endpoint: '/v1/messages',
      model: model,
      counts: Map.of(report.counts),
      actions: report.actions.map((k, v) => MapEntry(k, v.name)),
      blocked: report.blocked,
      status: status,
    );
    _changes.add(null);
  }

  void resetSession() {
    vault.clear();
    _masker = Masker(_policy, vault);
    _changes.add(null);
  }
}
