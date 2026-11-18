import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'agent/agent.dart';
import 'agent/anthropic_api.dart';
import 'agent/tools.dart';
import 'gateway/audit.dart';
import 'gateway/gateway.dart';
import 'gateway/masker.dart';
import 'gateway/policy.dart';

/// One item in the chat transcript.
class ChatItem {
  final String kind; // user | assistant | thinking | tool | system | error
  String text;
  final String? toolName;
  final String? toolUseId;
  final Map<String, dynamic>? input;
  String? output;
  bool isError;
  final Map<String, int> detected;

  ChatItem(this.kind, this.text,
      {this.toolName, this.toolUseId, this.input, this.output, this.isError = false, this.detected = const {}});
}

class PendingApproval {
  final String tool;
  final Map<String, dynamic> input;
  final Completer<bool> completer = Completer();
  PendingApproval(this.tool, this.input);
}

class Settings {
  String apiKey;
  String baseUrl;
  String workDir;
  String permissionMode; // ask | acceptEdits | auto
  String model;
  String effort;
  Policy policy;

  Settings({
    this.apiKey = '',
    this.baseUrl = 'https://api.anthropic.com',
    this.workDir = '',
    this.permissionMode = 'acceptEdits',
    this.model = 'claude-opus-5-5',
    this.effort = 'high',
    Policy? policy,
  }) : policy = policy ?? Policy.defaults();

  Map<String, dynamic> toJson() => {
        'apiKey': apiKey, 'baseUrl': baseUrl, 'workDir': workDir, 'permissionMode': permissionMode,
        'model': model, 'effort': effort, 'policy': policy.toJson(),
      };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
        apiKey: j['apiKey'] as String? ?? '',
        baseUrl: j['baseUrl'] as String? ?? 'https://api.anthropic.com',
        workDir: j['workDir'] as String? ?? '',
        permissionMode: j['permissionMode'] as String? ?? 'acceptEdits',
        model: Agent.models.containsKey(j['model']) ? j['model'] as String : 'claude-opus-5-5',
        effort: j['effort'] as String? ?? 'high',
        policy: j['policy'] is Map ? Policy.fromJson((j['policy'] as Map).cast<String, dynamic>()) : null,
      );
}

class AppState extends ChangeNotifier {
  late final Directory dataDir;
  late Settings settings;
  late SecurityGateway gateway;
  Agent? _agent;
  final items = <ChatItem>[];
  final _byKey = <String, ChatItem>{};
  bool busy = false;
  double sessionCost = 0;
  PendingApproval? pendingApproval;
  bool _approveAllThisSession = false;

  File get _settingsFile => File('${dataDir.path}${Platform.pathSeparator}settings.json');

  Future<void> init() async {
    dataDir = await getApplicationSupportDirectory();
    await dataDir.create(recursive: true);
    settings = await _settingsFile.exists()
        ? Settings.fromJson(jsonDecode(await _settingsFile.readAsString()) as Map<String, dynamic>)
        : Settings(apiKey: Platform.environment['ANTHROPIC_API_KEY'] ?? '');
    final audit = AuditLog(File('${dataDir.path}${Platform.pathSeparator}audit.jsonl'));
    await audit.load();
    gateway = SecurityGateway(
      policy: settings.policy,
      audit: audit,
      userName: Platform.environment['USER'] ?? Platform.environment['USERNAME'] ?? 'local',
    );
    gateway.changes.listen((_) => notifyListeners());
    notifyListeners();
  }

  Future<void> saveSettings() async {
    await _settingsFile.writeAsString(const JsonEncoder.withIndent('  ').convert(settings.toJson()));
    if (!Platform.isWindows) await Process.run('chmod', ['600', _settingsFile.path]);
    gateway.policy = settings.policy;
    final a = _agent;
    if (a != null) {
      a.api
        ..apiKey = settings.apiKey
        ..baseUrl = settings.baseUrl;
      a.model = settings.model;
      a.effort = settings.effort;
      if (a.tools.workDir != settings.workDir) newSession();
    }
    notifyListeners();
  }

  MaskReport scan(String text) => gateway.scan(text);

  bool get ready => settings.apiKey.isNotEmpty && settings.workDir.isNotEmpty && Directory(settings.workDir).existsSync();

  Agent _ensureAgent() => _agent ??= Agent(
        api: AnthropicApi(apiKey: settings.apiKey, baseUrl: settings.baseUrl),
        gateway: gateway,
        tools: ToolSet(settings.workDir),
        emit: _onEvent,
        approve: _approve,
        model: settings.model,
        effort: settings.effort,
      );

  Future<void> send(String text) async {
    if (!ready || busy) return;
    items.add(ChatItem('user', text, detected: scan(text).counts));
    busy = true;
    notifyListeners();
    try {
      await _ensureAgent().run(text);
    } catch (e) {
      items.add(ChatItem('error', 'Unexpected error: $e'));
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void stop() {
    _agent?.cancel();
    pendingApproval?.completer.complete(false);
    pendingApproval = null;
  }

  void newSession() {
    stop();
    _agent?.reset();
    _agent = null;
    _approveAllThisSession = false;
    items.clear();
    _byKey.clear();
    sessionCost = 0;
    busy = false;
    notifyListeners();
  }

  Future<bool> _approve(String tool, Map<String, dynamic> input) async {
    final mode = settings.permissionMode;
    if (mode == 'auto' || _approveAllThisSession) return true;
    if (mode == 'acceptEdits' && tool != 'bash') return true;
    final p = PendingApproval(tool, input);
    pendingApproval = p;
    notifyListeners();
    final ok = await p.completer.future;
    if (identical(pendingApproval, p)) pendingApproval = null;
    notifyListeners();
    return ok;
  }

  void answerApproval(bool ok, {bool always = false}) {
    if (always) _approveAllThisSession = true;
    final p = pendingApproval;
    pendingApproval = null;
    if (p != null && !p.completer.isCompleted) p.completer.complete(ok);
    notifyListeners();
  }

  void _onEvent(AgentEvent ev) {
    switch (ev) {
      case TextUpdate(:final key, :final text, :final thinking):
        final item = _byKey[key];
        if (item == null) {
          final it = ChatItem(thinking ? 'thinking' : 'assistant', text);
          _byKey[key] = it;
          items.add(it);
        } else {
          item.text = text;
        }
      case ToolCallEvent(:final id, :final name, :final input):
        items.add(ChatItem('tool', '', toolName: name, toolUseId: id, input: input));
      case ToolResultEvent(:final id, :final output, :final isError):
        for (final it in items.reversed) {
          if (it.kind == 'tool' && it.toolUseId == id) {
            it.output = output;
            it.isError = isError;
            break;
          }
        }
      case NoticeEvent(:final text, :final error):
        items.add(ChatItem(error ? 'error' : 'system', text));
      case UsageEvent(:final costUsd):
        sessionCost += costUsd;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
