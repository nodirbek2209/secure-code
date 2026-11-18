// One real request through the user's own Claude Code sign-in (Haiku, low effort).
//   dart run tool/claude_code_smoke.dart
import 'dart:io';

import 'package:secure_code/agent/agent.dart';
import 'package:secure_code/agent/claude_code_engine.dart';
import 'package:secure_code/gateway/audit.dart';
import 'package:secure_code/gateway/gateway.dart';
import 'package:secure_code/gateway/policy.dart';
import 'package:secure_code/services/claude_code_service.dart';

Future<void> main() async {
  final service = ClaudeCodeService();
  final st = await service.refresh();
  stdout.writeln('Status: ${st.summary}');
  if (!st.ready) exit(1);
  final dir = Directory.systemTemp.createTempSync('cc-smoke');
  final gw = SecurityGateway(policy: Policy.defaults(), audit: AuditLog(File('${dir.path}/audit.jsonl')));
  final engine = ClaudeCodeEngine(
    gateway: gw,
    workDir: dir.path,
    service: service,
    permissionMode: 'ask',
    model: 'claude-haiku-5-5',
    effort: 'low',
    emit: (ev) {
      switch (ev) {
        case TextUpdate(:final text, :final thinking) when !thinking:
          stdout.writeln('Answer (restored): $text');
        case NoticeEvent(:final text):
          stdout.writeln('Notice: $text');
        case UsageEvent(:final costUsd):
          stdout.writeln('Cost estimate: \$${costUsd.toStringAsFixed(5)}');
        default:
      }
    },
  );
  const prompt = 'Customer Ali Karimov (ali.karimov@bank.uz) asked us to greet him. '
      'Reply with exactly one short sentence greeting the customer by name.';
  stdout.writeln('Sent to Claude Code: ${gw.scan(prompt).counts}');
  await engine.run(prompt);
  stdout.writeln('What Claude Code actually received: ${gw.previews.first.masked}');
  engine.cancel();
  dir.deleteSync(recursive: true);
  exit(0);
}
