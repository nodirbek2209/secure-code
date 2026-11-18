// Claude Code subscription engine against a fake CLI (no login, no cost).
@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_code/agent/agent.dart';
import 'package:secure_code/agent/claude_code_engine.dart';
import 'package:secure_code/gateway/audit.dart';
import 'package:secure_code/gateway/gateway.dart';
import 'package:secure_code/gateway/policy.dart';
import 'package:secure_code/services/claude_code_config.dart';
import 'package:secure_code/services/claude_code_service.dart';

void main() {
  late Directory dir;
  late File fake;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cc');
    fake = File('${dir.path}/claude')
      ..writeAsStringSync('''#!/bin/bash
D="${dir.path}"
if [ "\$1" = "--version" ]; then echo "9.9.9 (Claude Code)"; exit 0; fi
if [ "\$1" = "auth" ]; then echo '{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"max"}'; exit 0; fi
printf '%s\\n' "\$@" > "\$D/args.txt"
echo "key=\${ANTHROPIC_API_KEY:-unset} nested=\${CLAUDECODE:-unset}" > "\$D/env.txt"
read -r line; echo "\$line" > "\$D/stdin.txt"
ph=\$(echo "\$line" | grep -o '\\[PERSON_[0-9]*\\]' | head -1)
echo '{"type":"system","subtype":"init","session_id":"s1","model":"claude-opus-5-5","claude_code_version":"9.9.9"}'
echo '{"type":"assistant","message":{"content":[{"type":"text","text":"Hello '"\$ph"'"},{"type":"tool_use","id":"t1","name":"Write","input":{"file_path":"note.txt","content":"Call '"\$ph"'"}}]}}'
echo '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"ok"}]}}'
echo '{"type":"result","subtype":"success","is_error":false,"result":"done","total_cost_usd":0.012}'
sleep 30
''');
    Process.runSync('chmod', ['+x', fake.path]);
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('service reports version, sign-in and plan', () async {
    final st = await ClaudeCodeService(customPath: fake.path).refresh();
    expect(st.installed, isTrue);
    expect(st.version, '9.9.9');
    expect(st.loggedIn, isTrue);
    expect(st.summary, contains('Max plan'));
  });

  test('prompt is masked before the CLI sees it; output is restored', () async {
    final gw = SecurityGateway(policy: Policy.defaults(), audit: AuditLog(File('${dir.path}/audit.jsonl')));
    final events = <AgentEvent>[];
    final engine = ClaudeCodeEngine(
      gateway: gw,
      workDir: dir.path,
      emit: events.add,
      service: ClaudeCodeService(customPath: fake.path),
    );
    await engine.run('Customer Ali Karimov (ali.karimov@bank.uz) needs a callback.');
    engine.cancel();

    final stdin = File('${dir.path}/stdin.txt').readAsStringSync();
    expect(stdin, isNot(contains('Ali Karimov')));
    expect(stdin, isNot(contains('ali.karimov@bank.uz')));
    expect(jsonDecode(stdin)['message']['content'], contains('[PERSON_1]'));

    // Hardening from claude-kit: no inherited credentials, no MCP/settings files, sensitive files denied.
    expect(File('${dir.path}/env.txt').readAsStringSync().trim(), 'key=unset nested=unset');
    final args = File('${dir.path}/args.txt').readAsLinesSync();
    expect(args, containsAll(['--strict-mcp-config', '--setting-sources', '--settings', '--append-system-prompt']));
    expect(args.join(' '), contains('Read(./.env)'));

    expect(events.whereType<TextUpdate>().single.text, 'Hello Ali Karimov');
    expect(events.whereType<ToolCallEvent>().single.input['content'], 'Call Ali Karimov');
    expect(events.whereType<UsageEvent>().single.costUsd, closeTo(0.012, 1e-9));
    expect(gw.audit.events.single.counts, {'PERSON': 1, 'EMAIL': 1});
  });

  test('blocked content never reaches the CLI', () async {
    final policy = Policy.defaults();
    final gw = SecurityGateway(
      policy: policy.copyWith(actions: {...policy.actions, 'CARD': PolicyAction.block}),
      audit: AuditLog(File('${dir.path}/audit.jsonl')),
    );
    final events = <AgentEvent>[];
    final engine = ClaudeCodeEngine(
      gateway: gw,
      workDir: dir.path,
      emit: events.add,
      service: ClaudeCodeService(customPath: fake.path),
    );
    await engine.run('Charge card 4111 1111 1111 1111 please');
    expect(File('${dir.path}/stdin.txt').existsSync(), isFalse);
    expect(events.whereType<NoticeEvent>().single.error, isTrue);
    expect(gw.audit.events.single.blocked, isTrue);
  });

  test('configuration becomes CLI flags', () {
    final defaults = ClaudeCodeConfig().buildArgs(model: 'claude-opus-5-5', effort: 'high', permissionMode: 'ask');
    expect(defaults.join(' '), contains('--disallowedTools WebFetch WebSearch'));
    expect(defaults, containsAllInOrder(['--permission-mode', 'default']));
    expect(defaults.contains('--fallback-model'), isFalse);

    final cfg = ClaudeCodeConfig(
      fallbackModel: 'claude-sonnet-5-5',
      maxBudgetUsd: 5,
      settingSources: 'project',
      allowedTools: ['Bash(npm test:*)'],
      disallowedTools: [],
      extraDeny: ['./config/prod/**'],
      addDirs: ['/tmp/shared'],
      extraInstructions: 'Answer in Uzbek.',
    );
    final args = cfg.buildArgs(model: 'm', effort: 'low', permissionMode: 'auto', resumeId: 's1');
    expect(args, containsAllInOrder(['--fallback-model', 'claude-sonnet-5-5']));
    expect(args, containsAllInOrder(['--max-budget-usd', '5.00']));
    expect(args, containsAllInOrder(['--setting-sources', 'project']));
    expect(args, containsAllInOrder(['--allowedTools', 'Bash(npm test:*)']));
    expect(args, containsAllInOrder(['--add-dir', '/tmp/shared']));
    expect(args, containsAllInOrder(['--permission-mode', 'bypassPermissions']));
    expect(args, containsAllInOrder(['--resume', 's1']));
    expect(args.contains('--disallowedTools'), isFalse);
    expect(args[args.indexOf('--settings') + 1], contains('Read(./config/prod/**)'));
    expect(args[args.indexOf('--append-system-prompt') + 1], endsWith('Answer in Uzbek.'));
    expect(ClaudeCodeConfig.fromJson(cfg.toJson()).toJson(), cfg.toJson());
  });
}
