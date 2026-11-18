import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../gateway/gateway.dart';
import '../gateway/masker.dart';
import '../services/claude_code_service.dart';
import 'agent.dart';

/// Runs the user's own, official Claude Code CLI (signed in with their Claude
/// subscription by Claude Code itself; this app never sees the token) in
/// stream-json mode. Hardening follows claude-kit's proxy: inherited
/// credentials are dropped, MCP servers and settings files are ignored,
/// sensitive files are denied.
///
/// Protection in this mode: what the user types is scanned, blocked or masked
/// before it reaches the CLI, and placeholders are restored for display. Files
/// Claude Code reads go to Anthropic as-is (the CLI talks to Anthropic directly).
/// For personal testing; deployments for other users need API keys.
class ClaudeCodeEngine implements Engine {
  final SecurityGateway gateway;
  final String workDir;
  final void Function(AgentEvent) emit;
  final ClaudeCodeService service;
  String permissionMode; // ask | acceptEdits | auto
  @override
  String model;
  @override
  String effort;

  Process? _proc;
  String? _sessionId;
  Completer<void>? _turn;
  final _stderr = StringBuffer();
  int _msg = 0;
  double _lastCost = 0;

  ClaudeCodeEngine({
    required this.gateway,
    required this.workDir,
    required this.emit,
    required this.service,
    this.permissionMode = 'acceptEdits',
    this.model = 'claude-opus-5-5',
    this.effort = 'high',
  });

  static const denyRules = [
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

  static const _placeholderNote =
      'Some values in the user\'s messages are replaced with placeholders such as [PERSON_1], [CARD_1] or [PASSWORD_1] '
      'by a data-protection layer; the user cannot share the originals. Treat placeholders as opaque values. Never write a '
      'placeholder into a file as if it were real data; when code needs such a value, read it from an environment variable or '
      'configuration instead. Some files (.env, keys, credentials) are blocked by policy; if access is denied, say so instead of '
      'working around it.';

  String get _cliPermissionMode => switch (permissionMode) {
    'auto' => 'bypassPermissions',
    'ask' => 'default',
    _ => 'acceptEdits',
  };

  Future<void> _start() async {
    if (_proc != null) return;
    _stderr.clear();
    final proc = await service.startSession(
      workDir: workDir,
      args: [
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
        _cliPermissionMode,
        '--strict-mcp-config',
        '--setting-sources',
        '',
        '--settings',
        jsonEncode({
          'permissions': {'deny': denyRules},
        }),
        '--append-system-prompt',
        _placeholderNote,
        if (_sessionId != null) ...['--resume', _sessionId!],
      ],
    );
    _proc = proc;
    proc.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_onLine);
    proc.stderr.transform(utf8.decoder).listen(_stderr.write);
    unawaited(
      proc.exitCode.then((code) {
        if (identical(_proc, proc)) _proc = null;
        final t = _turn;
        if (t != null && !t.isCompleted) {
          final err = _stderr.toString().trim();
          emit(NoticeEvent(_explain(code, err), error: true));
          t.complete();
        }
      }),
    );
  }

  String _explain(int code, String err) {
    final lower = err.toLowerCase();
    if (lower.contains('login') || lower.contains('auth') || lower.contains('credential') || lower.contains('401')) {
      return 'Claude Code is not signed in. Open Terminal, run `claude`, sign in with your Claude subscription (/login), then try again.\n\n$err';
    }
    return 'Claude Code stopped (exit code $code).${err.isEmpty ? '' : '\n\n$err'}';
  }

  @override
  Future<void> run(String userText) async {
    final report = MaskReport();
    final masked = gateway.protectText(userText, report);
    if (report.blocked) {
      await gateway.record(model: model, report: report, status: 403);
      emit(NoticeEvent('Blocked by policy: the message contains ${report.blockedTypes.join(', ')}. Nothing was sent.', error: true));
      return;
    }
    if (report.total > 0) gateway.addPreview(userText, masked, report.counts);
    try {
      await _start();
    } catch (e) {
      emit(NoticeEvent('Could not start Claude Code: $e', error: true));
      return;
    }
    final turn = _turn = Completer<void>();
    _proc!.stdin.writeln(
      jsonEncode({
        'type': 'user',
        'message': {'role': 'user', 'content': masked},
      }),
    );
    await turn.future;
    await gateway.record(model: model, report: report, status: 200);
  }

  void _onLine(String line) {
    if (line.trim().isEmpty) return;
    Map<String, dynamic> ev;
    try {
      ev = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (ev['type']) {
      case 'system':
        if (ev['subtype'] == 'init') {
          _sessionId = ev['session_id'] as String? ?? _sessionId;
          emit(NoticeEvent('Claude Code ${ev['claude_code_version'] ?? ''} · ${ev['model'] ?? model} · your subscription login'));
        }
      case 'assistant':
        final content = (ev['message']?['content'] as List?) ?? const [];
        final key = 'cc-${++_msg}';
        var i = 0;
        for (final b in content.whereType<Map>()) {
          i++;
          switch (b['type']) {
            case 'text':
              final t = b['text'] as String? ?? '';
              if (t.trim().isNotEmpty) emit(TextUpdate('$key-$i', gateway.restoreText(t)));
            case 'thinking':
              final t = b['thinking'] as String? ?? '';
              if (t.trim().isNotEmpty) emit(TextUpdate('$key-$i', gateway.restoreText(t), thinking: true));
            case 'tool_use':
              emit(
                ToolCallEvent(b['id'] as String, b['name'] as String, gateway.restore(Map<String, dynamic>.from(b['input'] as Map? ?? {}))),
              );
          }
        }
      case 'user':
        final content = ev['message']?['content'];
        if (content is List) {
          for (final b in content.whereType<Map>()) {
            if (b['type'] != 'tool_result') continue;
            final c = b['content'];
            final text = c is String ? c : (c is List ? c.whereType<Map>().map((x) => x['text'] ?? '').join('\n') : '');
            emit(ToolResultEvent(b['tool_use_id'] as String, gateway.restoreText(text), b['is_error'] == true));
          }
        }
      case 'result':
        final cost = (ev['total_cost_usd'] as num?)?.toDouble() ?? 0;
        // total_cost_usd is cumulative per CLI process; report the delta.
        if (cost > _lastCost) emit(UsageEvent(cost - _lastCost));
        _lastCost = cost;
        if (ev['is_error'] == true) emit(NoticeEvent(gateway.restoreText('${ev['result'] ?? ev['subtype']}'), error: true));
        final t = _turn;
        if (t != null && !t.isCompleted) t.complete();
    }
  }

  @override
  void cancel() {
    _proc?.kill();
    _proc = null;
    _lastCost = 0;
    final t = _turn;
    if (t != null && !t.isCompleted) {
      emit(NoticeEvent('Stopped. Your next message continues this session.'));
      t.complete();
    }
  }

  @override
  void reset() {
    cancel();
    _sessionId = null;
  }
}
