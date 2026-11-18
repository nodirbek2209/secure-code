import 'dart:convert';
import 'dart:io';

import '../gateway/gateway.dart';
import '../gateway/masker.dart';
import '../gateway/stream_restorer.dart';
import 'anthropic_api.dart';
import 'tools.dart';

sealed class AgentEvent {}

/// A conversation engine: the built-in API agent, or the official Claude Code CLI.
abstract class Engine {
  String get model;
  set model(String v);
  String get effort;
  set effort(String v);
  Future<void> run(String userText);
  void cancel();
  void reset();
}

class TextUpdate extends AgentEvent {
  final String key;
  final String text;
  final bool thinking;
  TextUpdate(this.key, this.text, {this.thinking = false});
}

class ToolCallEvent extends AgentEvent {
  final String id, name;
  final Map<String, dynamic> input;
  ToolCallEvent(this.id, this.name, this.input);
}

class ToolResultEvent extends AgentEvent {
  final String id, output;
  final bool isError;
  ToolResultEvent(this.id, this.output, this.isError);
}

class NoticeEvent extends AgentEvent {
  final String text;
  final bool error;
  NoticeEvent(this.text, {this.error = false});
}

class UsageEvent extends AgentEvent {
  final double costUsd;
  UsageEvent(this.costUsd);
}

typedef Approver = Future<bool> Function(String tool, Map<String, dynamic> input);

/// The built-in coding agent. The conversation [history] is stored exactly as
/// the provider saw it (masked); real values are only restored for display and
/// for running tools locally. History is append-only, so prompt caching and
/// thinking blocks stay valid.
class Agent implements Engine {
  final AnthropicApi api;
  final SecurityGateway gateway;
  final ToolSet tools;
  final void Function(AgentEvent) emit;
  final Approver approve;
  @override
  String model;
  @override
  String effort;
  final history = <Map<String, dynamic>>[];
  bool _cancelled = false;
  int _call = 0;
  late final String _system;

  static const models = {
    'claude-opus-5-5': 'Claude Opus 5.5',
    'claude-sonnet-5-5': 'Claude Sonnet 5.5',
    'claude-haiku-5-5': 'Claude Haiku 5.5',
    'claude-fable-5-2': 'Claude Fable 5.2',
  };
  // $ per million tokens: input, output, cache read.
  static const _price = {
    'claude-opus-5-5': [4.0, 20.0, 0.20],
    'claude-sonnet-5-5': [2.0, 10.0, 0.10],
    'claude-haiku-5-5': [0.10, 0.50, 0.01],
    'claude-fable-5-2': [8.0, 40.0, 0.20],
  };

  Agent({
    required this.api,
    required this.gateway,
    required this.tools,
    required this.emit,
    required this.approve,
    this.model = 'claude-opus-5-5',
    this.effort = 'high',
  }) {
    final os = Platform.isWindows
        ? 'Windows (bash tool runs PowerShell)'
        : Platform.isMacOS
        ? 'macOS (zsh)'
        : Platform.operatingSystem;
    _system =
        '''
You are Secure Code, a coding agent working inside the user's project on their computer.
Project folder: ${tools.workDir}
Operating system: $os

Work like a careful senior engineer: explore with glob/grep/read_file before changing code, make focused edits with edit_file, and verify with the bash tool (tests, builds) when it makes sense. Paths are relative to the project folder. Keep answers concise and use Markdown.

Data protection: this session runs behind a data-protection layer. Confidential values (names, card numbers, IBANs, e-mails, phones, passwords, API keys, internal hosts, ...) are replaced with placeholders such as [PERSON_1], [CARD_1] or [PASSWORD_1] before you see them, and restored on the user's computer afterwards. Treat placeholders as opaque values: copy them exactly when you need the value (including in tool inputs and code) and never try to guess the original. [REDACTED_*] values were removed permanently and cannot be recovered. When code needs a secret, prefer reading it from an environment variable or config over hard-coding it. Some files (.env, keys, credentials) are blocked by policy; if access is denied, explain that instead of working around it.''';
  }

  List<String> get _betas => _supportsFallback ? ['server-side-fallback-2026-07-01'] : const [];
  bool get _supportsFallback => model == 'claude-opus-5-5' || model == 'claude-sonnet-5-5' || model == 'claude-fable-5-2';

  @override
  void cancel() {
    _cancelled = true;
    api.cancel();
  }

  @override
  void reset() => history.clear();

  @override
  Future<void> run(String userText) async {
    _cancelled = false;
    var report = MaskReport();
    final masked = gateway.protectText(userText, report);
    if (report.blocked) {
      await gateway.record(model: model, report: report, status: 403);
      emit(NoticeEvent('Blocked by policy: the message contains ${report.blockedTypes.join(', ')}. Nothing was sent.', error: true));
      return;
    }
    if (report.total > 0) gateway.addPreview(userText, masked, report.counts);
    _appendUser([
      {'type': 'text', 'text': masked},
    ]);

    for (var step = 0; step < 200 && !_cancelled; step++) {
      final assistant = await _callModel(report);
      report = MaskReport();
      if (assistant == null) return;
      final content = assistant.content;
      history.add({'role': 'assistant', 'content': content});

      switch (assistant.stopReason) {
        case 'tool_use':
          break;
        case 'refusal':
          emit(NoticeEvent('The model declined this request (refusal).', error: true));
          return;
        case 'max_tokens':
          emit(NoticeEvent('The answer hit the output limit. Ask to continue.', error: true));
          _closeOpenToolUses('Not run: the response was cut off at max_tokens.');
          return;
        default:
          return; // end_turn, stop_sequence, ...
      }

      final results = <Map<String, dynamic>>[];
      for (final block in content.where((b) => b['type'] == 'tool_use')) {
        final id = block['id'] as String;
        final name = block['name'] as String;
        if (_cancelled) {
          results.add(_toolResult(id, 'Cancelled by the user.', true, report));
          continue;
        }
        final invalid = assistant.invalidInputs.contains(id);
        final realInput = gateway.restore(Map<String, dynamic>.from(block['input'] as Map));
        emit(ToolCallEvent(id, name, realInput));
        ToolOutcome out;
        if (invalid) {
          out = const ToolOutcome('INVALID_JSON: the tool input was not valid JSON. Re-issue the call.', isError: true);
        } else if (ToolSet.mutating.contains(name) && !await approve(name, realInput)) {
          out = const ToolOutcome('The user denied this action.', isError: true);
        } else {
          out = await tools.run(name, realInput);
        }
        emit(ToolResultEvent(id, out.text, out.isError));
        results.add(_toolResult(id, out.text, out.isError, report));
      }
      _appendUser(results);
    }
  }

  Map<String, dynamic> _toolResult(String id, String text, bool isError, MaskReport report) {
    final masked = gateway.protectText(text, report);
    if (masked != text) gateway.addPreview(text, masked, report.counts);
    return {'type': 'tool_result', 'tool_use_id': id, 'content': masked, if (isError) 'is_error': true};
  }

  void _appendUser(List<Map<String, dynamic>> blocks) {
    if (history.isNotEmpty && history.last['role'] == 'user') {
      (history.last['content'] as List).addAll(blocks);
    } else {
      history.add({
        'role': 'user',
        'content': [...blocks],
      });
    }
  }

  /// If the last assistant turn has tool_use blocks without results, answer them.
  void _closeOpenToolUses(String reason) {
    if (history.isEmpty || history.last['role'] != 'assistant') return;
    final ids = (history.last['content'] as List).whereType<Map>().where((b) => b['type'] == 'tool_use').map((b) => b['id'] as String);
    if (ids.isEmpty) return;
    _appendUser([
      for (final id in ids) {'type': 'tool_result', 'tool_use_id': id, 'content': reason, 'is_error': true},
    ]);
  }

  Future<_Assistant?> _callModel(MaskReport report) async {
    final systemReport = MaskReport();
    final body = <String, dynamic>{
      'model': model,
      'max_tokens': 64000,
      'system': [
        {'type': 'text', 'text': gateway.protectText(_system, systemReport)},
      ],
      'tools': ToolSet.definitions(),
      'messages': history,
      'thinking': {'type': 'adaptive', 'display': 'summarized'},
      'output_config': {'effort': effort},
      'cache_control': {'type': 'ephemeral'},
      if (_supportsFallback) 'fallbacks': 'default',
    };
    final call = ++_call;
    final blocks = <int, Map<String, dynamic>>{};
    final partialJson = <int, StringBuffer>{};
    final display = <int, StreamRestorer>{};
    final shown = <int, String>{};
    final invalid = <String>{};
    String? stopReason;
    var usageIn = 0, usageOut = 0, cacheRead = 0, cacheWrite = 0;

    try {
      await for (final ev in api.stream(body, betas: _betas)) {
        switch (ev['type']) {
          case 'message_start':
            final u = (ev['message'] as Map)['usage'] as Map? ?? {};
            usageIn = (u['input_tokens'] as num?)?.toInt() ?? 0;
            cacheRead = (u['cache_read_input_tokens'] as num?)?.toInt() ?? 0;
            cacheWrite = (u['cache_creation_input_tokens'] as num?)?.toInt() ?? 0;
          case 'content_block_start':
            final i = ev['index'] as int;
            blocks[i] = Map<String, dynamic>.from(ev['content_block'] as Map);
            if (blocks[i]!['type'] == 'tool_use') partialJson[i] = StringBuffer();
          case 'content_block_delta':
            final i = ev['index'] as int;
            final d = ev['delta'] as Map;
            final b = blocks[i];
            if (b == null) break;
            switch (d['type']) {
              case 'text_delta':
                b['text'] = '${b['text'] ?? ''}${d['text']}';
                final r = display.putIfAbsent(i, () => StreamRestorer(gateway.vault));
                shown[i] = '${shown[i] ?? ''}${r.push(d['text'] as String)}';
                emit(TextUpdate('$call-$i', shown[i]!));
              case 'thinking_delta':
                b['thinking'] = '${b['thinking'] ?? ''}${d['thinking']}';
                emit(TextUpdate('$call-$i', gateway.restoreText(b['thinking'] as String), thinking: true));
              case 'signature_delta':
                b['signature'] = d['signature'];
              case 'input_json_delta':
                partialJson[i]?.write(d['partial_json']);
            }
          case 'content_block_stop':
            final i = ev['index'] as int;
            final b = blocks[i];
            if (b == null) break;
            if (b['type'] == 'text' && display[i] != null) {
              emit(TextUpdate('$call-$i', '${shown[i] ?? ''}${display[i]!.flush()}'));
            }
            if (b['type'] == 'tool_use') {
              final raw = partialJson[i].toString();
              try {
                final parsed = raw.trim().isEmpty ? <String, dynamic>{} : jsonDecode(raw);
                if (parsed is! Map) throw const FormatException('not an object');
                b['input'] = parsed;
              } catch (_) {
                b['input'] = <String, dynamic>{};
                invalid.add(b['id'] as String);
              }
            }
          case 'message_delta':
            stopReason = (ev['delta'] as Map?)?['stop_reason'] as String? ?? stopReason;
            usageOut = ((ev['usage'] as Map?)?['output_tokens'] as num?)?.toInt() ?? usageOut;
        }
      }
    } on ApiException catch (e) {
      await gateway.record(model: model, report: report, status: e.status);
      if (_cancelled || e.type == 'cancelled') {
        emit(NoticeEvent('Stopped.'));
      } else {
        emit(NoticeEvent(e.toString(), error: true));
      }
      return null;
    }

    final p = _price[model] ?? _price['claude-opus-5-5']!;
    emit(UsageEvent((usageIn * p[0] + cacheWrite * p[0] * 1.25 + cacheRead * p[2] + usageOut * p[1]) / 1e6));
    await gateway.record(model: model, report: report, status: 200);

    final ordered = (blocks.keys.toList()..sort()).map((k) => blocks[k]!).toList();
    if (stopReason == null) {
      emit(NoticeEvent('The response ended unexpectedly.', error: true));
      return null;
    }
    return _Assistant(ordered, stopReason, invalid);
  }
}

class _Assistant {
  final List<Map<String, dynamic>> content;
  final String stopReason;
  final Set<String> invalidInputs;
  _Assistant(this.content, this.stopReason, this.invalidInputs);
}
