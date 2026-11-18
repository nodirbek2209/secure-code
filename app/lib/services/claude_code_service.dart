import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// What the app knows about the local Claude Code CLI. Never holds credentials:
/// sign-in is done and stored by Claude Code itself.
class ClaudeCodeStatus {
  final String? path;
  final String? version;
  final bool loggedIn;
  final String? authMethod; // claude.ai | console | ...
  final String? plan; // pro | max | team | enterprise ...
  final String? error;

  const ClaudeCodeStatus({this.path, this.version, this.loggedIn = false, this.authMethod, this.plan, this.error});

  bool get installed => path != null;
  bool get ready => installed && loggedIn;

  String get summary {
    if (!installed) return 'Claude Code is not installed';
    if (!loggedIn) return 'Claude Code ${version ?? ''} is installed but not signed in';
    final how = authMethod == 'claude.ai'
        ? 'Claude ${plan == null ? 'subscription' : '${plan![0].toUpperCase()}${plan!.substring(1)} plan'}'
        : (authMethod ?? 'signed in');
    return 'Claude Code ${version ?? ''} · $how';
  }
}

/// Service around the user's own official Claude Code CLI: discovery, version,
/// sign-in status, sign-in/installation, and a hardened process environment.
class ClaudeCodeService {
  String? customPath;
  ClaudeCodeStatus status = const ClaudeCodeStatus();
  final _changes = StreamController<ClaudeCodeStatus>.broadcast();

  ClaudeCodeService({this.customPath});

  Stream<ClaudeCodeStatus> get changes => _changes.stream;

  /// Variables that would make the CLI use other credentials (an API key instead
  /// of the subscription login, another proxy) or think it is nested in another session.
  static const inheritedVariables = [
    'ANTHROPIC_API_KEY',
    'ANTHROPIC_AUTH_TOKEN',
    'ANTHROPIC_BASE_URL',
    'CLAUDE_CODE_OAUTH_TOKEN',
    'CLAUDECODE',
    'CLAUDE_CODE_ENTRYPOINT',
    'CLAUDE_CODE_SESSION_ID',
    'CLAUDE_CODE_CHILD_SESSION',
    'CLAUDE_CODE_SESSION_ATTENDED',
    'CLAUDE_CODE_MESSAGING_SOCKET',
    'CLAUDE_CODE_MESSAGING_TOKEN',
    'CLAUDE_CODE_EXECPATH',
    'CLAUDE_PID',
    'CLAUDE_EFFORT',
    'CLAUDE_CODE_USE_BEDROCK',
    'CLAUDE_CODE_USE_VERTEX',
    'CLAUDE_CODE_USE_FOUNDRY',
  ];

  static String get _home => Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  static String? _loginPath;

  /// Environment for every CLI process: inherited credentials removed, login-shell PATH
  /// (GUI apps on macOS start with a minimal PATH), non-essential traffic off.
  Future<Map<String, String>> environment() async {
    final env = Map<String, String>.of(Platform.environment);
    for (final v in inheritedVariables) {
      env.remove(v);
    }
    if (!Platform.isWindows) {
      _loginPath ??= await Process.run('/bin/zsh', ['-lc', r'echo $PATH']).then((r) => (r.stdout as String).trim()).catchError((_) => '');
      env['PATH'] = '${_loginPath!}:${env['PATH'] ?? ''}:$_home/.local/bin:/opt/homebrew/bin:/usr/local/bin';
    }
    env['CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'] = '1';
    env['DISABLE_AUTOUPDATER'] = '1';
    return env;
  }

  Future<String?> locate() async {
    final candidates = [
      if (customPath != null && customPath!.isNotEmpty) customPath!,
      if (Platform.isWindows) ...[
        '$_home\\.local\\bin\\claude.exe',
        '${Platform.environment['APPDATA']}\\npm\\claude.cmd',
      ] else ...[
        '$_home/.local/bin/claude',
        '$_home/.claude/local/claude',
        '/opt/homebrew/bin/claude',
        '/usr/local/bin/claude',
      ],
    ];
    for (final c in candidates) {
      if (await File(c).exists()) return c;
    }
    try {
      final r = Platform.isWindows
          ? await Process.run('where', ['claude'], runInShell: true)
          : await Process.run('/bin/zsh', ['-lc', 'command -v claude']);
      final p = (r.stdout as String).trim().split('\n').first.trim();
      if (r.exitCode == 0 && p.isNotEmpty) return p;
    } catch (_) {}
    return null;
  }

  Future<ProcessResult> _run(String exe, List<String> args) async => Process.run(
    exe,
    args,
    environment: await environment(),
    includeParentEnvironment: false,
    runInShell: exe.toLowerCase().endsWith('.cmd'),
  ).timeout(const Duration(seconds: 20));

  /// Refreshes [status]: installed? version? signed in, with which plan?
  Future<ClaudeCodeStatus> refresh() async {
    final path = await locate();
    if (path == null) return _set(const ClaudeCodeStatus());
    try {
      final v = await _run(path, ['--version']);
      final version = RegExp(r'\d+\.\d+\.\d+').firstMatch('${v.stdout}')?.group(0);
      final a = await _run(path, ['auth', 'status', '--json']);
      Map<String, dynamic> j = {};
      try {
        j = jsonDecode('${a.stdout}') as Map<String, dynamic>;
      } catch (_) {}
      return _set(
        ClaudeCodeStatus(
          path: path,
          version: version,
          loggedIn: j['loggedIn'] == true,
          authMethod: j['authMethod'] as String?,
          plan: j['subscriptionType'] as String?,
        ),
      );
    } catch (e) {
      return _set(ClaudeCodeStatus(path: path, error: '$e'));
    }
  }

  ClaudeCodeStatus _set(ClaudeCodeStatus s) {
    status = s;
    _changes.add(s);
    return s;
  }

  /// Starts the official browser sign-in (`claude auth login`) and streams its output.
  Stream<String> login() => _stream(() async {
    final exe = status.path ?? await locate();
    if (exe == null) throw StateError('Claude Code is not installed.');
    return Process.start(
      exe,
      ['auth', 'login'],
      environment: await environment(),
      includeParentEnvironment: false,
      runInShell: exe.toLowerCase().endsWith('.cmd'),
    );
  });

  /// Runs the official installer and streams its output.
  Stream<String> install() => _stream(
    () async => Platform.isWindows
        ? Process.start('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', 'irm https://claude.ai/install.ps1 | iex'])
        : Process.start('/bin/bash', ['-c', 'curl -fsSL https://claude.ai/install.sh | bash']),
  );

  Stream<String> _stream(Future<Process> Function() start) async* {
    Process proc;
    try {
      proc = await start();
    } catch (e) {
      yield 'Error: $e\n';
      return;
    }
    final out = StreamController<String>();
    var open = 2;
    void done() {
      if (--open == 0) out.close();
    }

    proc.stdout.transform(utf8.decoder).listen(out.add, onDone: done);
    proc.stderr.transform(utf8.decoder).listen(out.add, onDone: done);
    yield* out.stream;
    yield '\n[exit code ${await proc.exitCode}]\n';
    await refresh();
  }

  /// Starts a hardened stream-json CLI process for one conversation.
  Future<Process> startSession({required String workDir, required List<String> args}) async {
    final exe = status.path ?? await locate();
    if (exe == null) throw StateError('Claude Code is not installed.');
    return Process.start(
      exe,
      args,
      workingDirectory: workDir,
      environment: await environment(),
      includeParentEnvironment: false,
      runInShell: exe.toLowerCase().endsWith('.cmd'),
    );
  }
}
