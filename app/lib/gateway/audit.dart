import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// One audit record. Never contains the sensitive values themselves:
/// only counts per type, the action taken and request metadata.
class AuditEvent {
  final DateTime time;
  final String user;
  final String endpoint;
  final String model;
  final Map<String, int> counts;
  final Map<String, String> actions;
  final bool blocked;
  final int status;
  final String prevHash;
  final String hash;

  AuditEvent({
    required this.time,
    required this.user,
    required this.endpoint,
    required this.model,
    required this.counts,
    required this.actions,
    required this.blocked,
    required this.status,
    required this.prevHash,
    required this.hash,
  });

  Map<String, dynamic> body() => {
    'time': time.toUtc().toIso8601String(),
    'user': user,
    'endpoint': endpoint,
    'model': model,
    'counts': counts,
    'actions': actions,
    'blocked': blocked,
    'status': status,
    'prevHash': prevHash,
  };

  Map<String, dynamic> toJson() => {...body(), 'hash': hash};

  factory AuditEvent.fromJson(Map<String, dynamic> j) => AuditEvent(
    time: DateTime.parse(j['time'] as String),
    user: j['user'] as String? ?? '',
    endpoint: j['endpoint'] as String? ?? '',
    model: j['model'] as String? ?? '',
    counts: (j['counts'] as Map? ?? {}).map((k, v) => MapEntry(k as String, v as int)),
    actions: (j['actions'] as Map? ?? {}).map((k, v) => MapEntry(k as String, v as String)),
    blocked: j['blocked'] as bool? ?? false,
    status: j['status'] as int? ?? 0,
    prevHash: j['prevHash'] as String? ?? '',
    hash: j['hash'] as String? ?? '',
  );

  static String computeHash(Map<String, dynamic> body) => sha256.convert(utf8.encode(jsonEncode(body))).toString();
}

/// Append-only JSONL audit log with a SHA-256 hash chain: editing or deleting
/// any line breaks every hash after it, which [verify] detects.
class AuditLog {
  final File file;
  final List<AuditEvent> events = [];
  static const genesis = '0000000000000000000000000000000000000000000000000000000000000000';

  AuditLog(this.file);

  Future<void> load() async {
    events.clear();
    if (!await file.exists()) return;
    for (final line in await file.readAsLines()) {
      if (line.trim().isEmpty) continue;
      try {
        events.add(AuditEvent.fromJson(jsonDecode(line) as Map<String, dynamic>));
      } catch (_) {
        /* corrupt line will fail verify() */
      }
    }
  }

  Future<AuditEvent> append({
    required String user,
    required String endpoint,
    required String model,
    required Map<String, int> counts,
    required Map<String, String> actions,
    required bool blocked,
    required int status,
  }) async {
    final prev = events.isEmpty ? genesis : events.last.hash;
    final draft = AuditEvent(
      time: DateTime.now(),
      user: user,
      endpoint: endpoint,
      model: model,
      counts: counts,
      actions: actions,
      blocked: blocked,
      status: status,
      prevHash: prev,
      hash: '',
    );
    final hash = AuditEvent.computeHash(draft.body());
    final ev = AuditEvent(
      time: draft.time,
      user: user,
      endpoint: endpoint,
      model: model,
      counts: counts,
      actions: actions,
      blocked: blocked,
      status: status,
      prevHash: prev,
      hash: hash,
    );
    events.add(ev);
    await file.parent.create(recursive: true);
    await file.writeAsString('${jsonEncode(ev.toJson())}\n', mode: FileMode.append, flush: true);
    return ev;
  }

  /// Returns the index of the first broken record, or -1 if the chain is intact.
  Future<int> verify() async {
    if (!await file.exists()) return -1;
    var prev = genesis;
    var i = 0;
    for (final line in await file.readAsLines()) {
      if (line.trim().isEmpty) continue;
      try {
        final ev = AuditEvent.fromJson(jsonDecode(line) as Map<String, dynamic>);
        if (ev.prevHash != prev || AuditEvent.computeHash(ev.body()) != ev.hash) return i;
        prev = ev.hash;
      } catch (_) {
        return i;
      }
      i++;
    }
    return -1;
  }
}
