import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'agent/agent.dart';
import 'agent/anthropic_api.dart';
import 'agent/claude_code_engine.dart';
import 'agent/tools.dart';
import 'gateway/audit.dart';
import 'gateway/gateway.dart';
import 'gateway/masker.dart';
import 'gateway/policy.dart';
import 'services/claude_code_config.dart';
import 'services/claude_code_service.dart';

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

  ChatItem(this.kind, this.text, {this.toolName, this.toolUseId, this.input, this.output, this.isError = false, this.detected = const {}});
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
  String themeMode; // system | light | dark
  String engine; // api | claudeCode
  ClaudeCodeConfig claudeCode;
  Policy policy;

  Settings({
    this.apiKey = '',
    this.baseUrl = 'https://api.anthropic.com',
    this.workDir = '',
    this.permissionMode = 'acceptEdits',
    this.model = 'claude-opus-5-5',
    this.effort = 'high',
    this.themeMode = 'system',
    this.engine = 'api',
    ClaudeCodeConfig? claudeCode,
    Policy? policy,
  }) : policy = policy ?? Policy.defaults(),
       claudeCode = claudeCode ?? ClaudeCodeConfig();

  Map<String, dynamic> toJson() => {
    'apiKey': apiKey,
    'baseUrl': baseUrl,
    'workDir': workDir,
    'permissionMode': permissionMode,
    'model': model,
    'effort': effort,
    'themeMode': themeMode,
    'engine': engine,
    'claudeCode': claudeCode.toJson(),
    'policy': policy.toJson(),
  };

  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    apiKey: j['apiKey'] as String? ?? '',
    baseUrl: j['baseUrl'] as String? ?? 'https://api.anthropic.com',
    workDir: j['workDir'] as String? ?? '',
    permissionMode: j['permissionMode'] as String? ?? 'acceptEdits',
    model: Agent.models.containsKey(j['model']) ? j['model'] as String : 'claude-opus-5-5',
    effort: j['effort'] as String? ?? 'high',
    themeMode: j['themeMode'] as String? ?? 'system',
    engine: j['engine'] as String? ?? 'api',
    claudeCode: ClaudeCodeConfig.fromJson((j['claudeCode'] as Map?)?.cast<String, dynamic>()),
    policy: j['policy'] is Map ? Policy.fromJson((j['policy'] as Map).cast<String, dynamic>()) : null,
  );
}

/// One conversation (shown in the sidebar). Sessions live in memory only.
class Session {
  final int id;
  String title = 'New session';
  final String workDir;
  final items = <ChatItem>[];
  final byKey = <String, ChatItem>{};
  Engine? agent;
  String engine = 'api';
  bool busy = false;
  double cost = 0;
  PendingApproval? pendingApproval;
  bool approveAll = false;
  final DateTime created = DateTime.now();
  Session(this.id, this.workDir);

  String get folderName {
    final parts = workDir.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty);
    return parts.isEmpty ? workDir : parts.last;
  }
}

class AppState extends ChangeNotifier {
  late final Directory dataDir;
  late Settings settings;
  late SecurityGateway gateway;
  final claudeCode = ClaudeCodeService();
  final sessions = <Session>[];
  late Session current;
  int _nextId = 1;
  String page = 'chat'; // chat | scanner | protection | audit | settings

  /// Text handed from the composer to the Scanner ("See how").
  String scannerText = '';

  File get _settingsFile => File('${dataDir.path}${Platform.pathSeparator}settings.json');

  // Convenience accessors for the current session.
  List<ChatItem> get items => current.items;
  bool get busy => current.busy;
  double get sessionCost => current.cost;
  PendingApproval? get pendingApproval => current.pendingApproval;

  Future<void> init({Directory? dir}) async {
    dataDir = dir ?? await getApplicationSupportDirectory();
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
    claudeCode.changes.listen((_) => notifyListeners());
    claudeCode.customPath = settings.claudeCode.customPath;
    unawaited(claudeCode.refresh());
    current = Session(_nextId++, settings.workDir);
    sessions.add(current);
    if (!configured) page = 'settings';
    notifyListeners();
  }

  void cycleTheme() {
    settings.themeMode = const {'system': 'light', 'light': 'dark', 'dark': 'system'}[settings.themeMode] ?? 'system';
    saveSettings();
  }

  void go(String p) {
    page = p;
    notifyListeners();
  }

  Future<void> saveSettings() async {
    await _settingsFile.writeAsString(const JsonEncoder.withIndent('  ').convert(settings.toJson()));
    if (!Platform.isWindows) await Process.run('chmod', ['600', _settingsFile.path]);
    gateway.policy = settings.policy;
    if (claudeCode.customPath != settings.claudeCode.customPath) {
      claudeCode.customPath = settings.claudeCode.customPath;
      unawaited(claudeCode.refresh());
    }
    for (final s in sessions) {
      final a = s.agent;
      if (a == null) continue;
      if (a is Agent) {
        a.api
          ..apiKey = settings.apiKey
          ..baseUrl = settings.baseUrl;
      }
      if (a is ClaudeCodeEngine) {
        a.permissionMode = settings.permissionMode;
        a.config = settings.claudeCode;
      }
      a.model = settings.model;
      a.effort = settings.effort;
    }
    notifyListeners();
  }

  /// Change the project folder: starts a fresh session in that folder.
  Future<void> setWorkDir(String dir) async {
    settings.workDir = dir;
    await saveSettings();
    if (current.items.isEmpty && current.agent == null) {
      sessions.remove(current);
    }
    newSession();
  }

  MaskReport scan(String text) => gateway.scan(text);

  bool get usesClaudeCode => settings.engine == 'claudeCode';
  bool get configured => usesClaudeCode ? claudeCode.status.ready : settings.apiKey.isNotEmpty;

  /// Private scratch folder used when no project folder is chosen, so chatting
  /// never requires picking a folder first.
  String get scratchDir => '${dataDir.path}${Platform.pathSeparator}workspace';

  bool hasProject(Session s) => s.workDir.isNotEmpty && Directory(s.workDir).existsSync();

  /// Folder the engine works in: the chosen project, or the scratch folder.
  String workDirFor(Session s) => hasProject(s) ? s.workDir : scratchDir;

  bool get ready => configured;

  /// Tests can inject a fake engine.
  Engine Function(Session s, void Function(AgentEvent) emit)? engineFactory;

  Engine _ensureAgent(Session s) {
    final existing = s.agent;
    if (existing != null && s.engine == settings.engine) return existing;
    existing?.reset();
    s.engine = settings.engine;
    Directory(workDirFor(s)).createSync(recursive: true);
    final factory = engineFactory;
    if (factory != null) return s.agent = factory(s, (ev) => _onEvent(s, ev));
    return s.agent = usesClaudeCode
        ? ClaudeCodeEngine(
            gateway: gateway,
            workDir: workDirFor(s),
            emit: (ev) => _onEvent(s, ev),
            service: claudeCode,
            config: settings.claudeCode,
            permissionMode: settings.permissionMode,
            model: settings.model,
            effort: settings.effort,
          )
        : Agent(
            api: AnthropicApi(apiKey: settings.apiKey, baseUrl: settings.baseUrl),
            gateway: gateway,
            tools: ToolSet(workDirFor(s)),
            emit: (ev) => _onEvent(s, ev),
            approve: (tool, input) => _approve(s, tool, input),
            model: settings.model,
            effort: settings.effort,
          );
  }

  Future<void> send(String text) async {
    final s = current;
    if (!ready || s.busy) return;
    if (s.items.isEmpty) s.title = text.split('\n').first.trim();
    s.items.add(ChatItem('user', text, detected: scan(text).counts));
    s.busy = true;
    notifyListeners();
    try {
      await _ensureAgent(s).run(text);
    } catch (e) {
      s.items.add(ChatItem('error', 'Unexpected error: $e'));
    } finally {
      s.busy = false;
      notifyListeners();
    }
  }

  void stop([Session? session]) {
    final s = session ?? current;
    s.agent?.cancel();
    final p = s.pendingApproval;
    s.pendingApproval = null;
    if (p != null && !p.completer.isCompleted) p.completer.complete(false);
    notifyListeners();
  }

  void newSession() {
    if (current.items.isEmpty && current.agent == null && current.workDir == settings.workDir && sessions.contains(current)) {
      page = 'chat';
      notifyListeners();
      return;
    }
    current = Session(_nextId++, settings.workDir);
    sessions.insert(0, current);
    page = 'chat';
    notifyListeners();
  }

  void select(Session s) {
    current = s;
    page = 'chat';
    notifyListeners();
  }

  void deleteSession(Session s) {
    stop(s);
    sessions.remove(s);
    if (sessions.isEmpty) sessions.add(Session(_nextId++, settings.workDir));
    if (identical(current, s)) current = sessions.first;
    notifyListeners();
  }

  Future<bool> _approve(Session s, String tool, Map<String, dynamic> input) async {
    final mode = settings.permissionMode;
    if (mode == 'auto' || s.approveAll) return true;
    if (mode == 'acceptEdits' && tool != 'bash') return true;
    final p = PendingApproval(tool, input);
    s.pendingApproval = p;
    notifyListeners();
    final ok = await p.completer.future;
    if (identical(s.pendingApproval, p)) s.pendingApproval = null;
    notifyListeners();
    return ok;
  }

  void answerApproval(bool ok, {bool always = false}) {
    final s = current;
    if (always) s.approveAll = true;
    final p = s.pendingApproval;
    s.pendingApproval = null;
    if (p != null && !p.completer.isCompleted) p.completer.complete(ok);
    notifyListeners();
  }

  void _onEvent(Session s, AgentEvent ev) {
    switch (ev) {
      case TextUpdate(:final key, :final text, :final thinking):
        final item = s.byKey[key];
        if (item == null) {
          final it = ChatItem(thinking ? 'thinking' : 'assistant', text);
          s.byKey[key] = it;
          s.items.add(it);
        } else {
          item.text = text;
        }
      case ToolCallEvent(:final id, :final name, :final input):
        s.items.add(ChatItem('tool', '', toolName: name, toolUseId: id, input: input));
      case ToolResultEvent(:final id, :final output, :final isError):
        for (final it in s.items.reversed) {
          if (it.kind == 'tool' && it.toolUseId == id) {
            it.output = output;
            it.isError = isError;
            break;
          }
        }
      case NoticeEvent(:final text, :final error):
        s.items.add(ChatItem(error ? 'error' : 'system', text));
      case UsageEvent(:final costUsd):
        s.cost += costUsd;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in sessions) {
      stop(s);
    }
    super.dispose();
  }
}
