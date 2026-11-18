import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ToolOutcome {
  final String text;
  final bool isError;
  const ToolOutcome(this.text, {this.isError = false});
}

/// Built-in coding tools, executed locally on the user's machine.
/// File tools are confined to the project folder and a deny list.
class ToolSet {
  final String workDir;
  ToolSet(this.workDir);

  static const denyPatterns = [
    r'(^|/)\.env(\..*)?$',
    r'\.pem$',
    r'\.key$',
    r'\.p12$',
    r'\.pfx$',
    r'\.jks$',
    r'\.keystore$',
    r'(^|/)id_(rsa|dsa|ecdsa|ed25519)',
    r'(^|/)secrets?/',
    r'(^|/)credentials',
    r'(^|/)\.ssh/',
    r'(^|/)\.aws/',
    r'(^|/)\.git/',
  ];
  static final _deny = denyPatterns.map(RegExp.new).toList();
  static const _skipDirs = {
    '.git',
    'node_modules',
    'build',
    '.dart_tool',
    '.idea',
    'Pods',
    '.gradle',
    'dist',
    '__pycache__',
    '.venv',
    'venv',
  };

  static const mutating = {'write_file', 'edit_file', 'bash'};

  static List<Map<String, dynamic>> definitions() {
    Map<String, dynamic> tool(String name, String description, Map<String, dynamic> props, List<String> required) => {
      'name': name,
      'description': description,
      'eager_input_streaming': true,
      'input_schema': {'type': 'object', 'properties': props, 'required': required},
    };
    const str = {'type': 'string'};
    return [
      tool(
        'read_file',
        'Read a text file from the project. Returns numbered lines. Use offset/limit for large files.',
        {
          'path': {...str, 'description': 'Path relative to the project root'},
          'offset': {'type': 'integer', 'description': '1-based first line'},
          'limit': {'type': 'integer'},
        },
        ['path'],
      ),
      tool(
        'write_file',
        'Create or overwrite a file with the full content.',
        {
          'path': str,
          'content': {...str, 'description': 'Full file contents'},
        },
        ['path', 'content'],
      ),
      tool(
        'edit_file',
        'Replace an exact string in a file. old_string must match exactly once unless replace_all is true. Read the file first.',
        {
          'path': str,
          'old_string': str,
          'new_string': str,
          'replace_all': {'type': 'boolean'},
        },
        ['path', 'old_string', 'new_string'],
      ),
      tool(
        'glob',
        'Find files by glob pattern, e.g. "**/*.dart" or "src/**/*.{ts,tsx}".',
        {
          'pattern': str,
          'path': {...str, 'description': 'Directory to search, default project root'},
        },
        ['pattern'],
      ),
      tool(
        'grep',
        'Search file contents with a regular expression. Returns path:line: text.',
        {
          'pattern': str,
          'path': str,
          'glob': {...str, 'description': 'Only files matching this glob'},
          'ignore_case': {'type': 'boolean'},
        },
        ['pattern'],
      ),
      tool(
        'bash',
        Platform.isWindows
            ? 'Run a PowerShell command in the project folder (tests, builds, git). Output is truncated to 30000 chars.'
            : 'Run a shell command (zsh) in the project folder (tests, builds, git). Output is truncated to 30000 chars.',
        {
          'command': str,
          'timeout_seconds': {'type': 'integer', 'description': 'Default 120, max 600'},
        },
        ['command'],
      ),
    ];
  }

  String _rel(String abs) {
    final r = abs.substring(workDir.length).replaceAll('\\', '/');
    return r.startsWith('/') ? r.substring(1) : r;
  }

  /// Resolve a model-supplied path inside the project, or throw.
  String _resolve(String? p) {
    if (p == null || p.trim().isEmpty) throw const FormatException('path is required');
    final sep = Platform.pathSeparator;
    final raw = p.trim();
    final isAbs = raw.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(raw);
    final joined = isAbs ? raw : '$workDir$sep$raw';
    final abs = File(joined).absolute.uri.normalizePath().toFilePath();
    final root = Directory(workDir).absolute.uri.normalizePath().toFilePath();
    final rootNoSep = root.endsWith(sep) ? root.substring(0, root.length - 1) : root;
    if (abs != rootNoSep && !abs.startsWith(root)) {
      throw FileSystemException('Outside the project folder — blocked by Secure Code', p);
    }
    final rel = abs.substring(rootNoSep.length).replaceAll('\\', '/');
    if (_deny.any((re) => re.hasMatch(rel))) {
      throw FileSystemException('Sensitive file — access denied by Secure Code policy', p);
    }
    return abs;
  }

  Future<ToolOutcome> run(String name, Map<String, dynamic> input) async {
    try {
      switch (name) {
        case 'read_file':
          return await _read(input);
        case 'write_file':
          final f = File(_resolve(input['path'] as String?));
          await f.parent.create(recursive: true);
          await f.writeAsString(input['content'] as String? ?? '');
          return ToolOutcome('Wrote ${f.path}');
        case 'edit_file':
          return await _edit(input);
        case 'glob':
          return await _glob(input);
        case 'grep':
          return await _grep(input);
        case 'bash':
          return await _bash(input);
      }
      return ToolOutcome('Unknown tool $name', isError: true);
    } on FileSystemException catch (e) {
      return ToolOutcome('${e.message}: ${e.path ?? ''}', isError: true);
    } catch (e) {
      return ToolOutcome('Error: $e', isError: true);
    }
  }

  Future<ToolOutcome> _read(Map<String, dynamic> input) async {
    final f = File(_resolve(input['path'] as String?));
    if (!await f.exists()) return ToolOutcome('File not found: ${input['path']}', isError: true);
    if (await f.length() > 5 * 1024 * 1024) return const ToolOutcome('File too large (>5MB)', isError: true);
    final bytes = await f.readAsBytes();
    if (bytes.take(8000).contains(0)) return const ToolOutcome('Binary file, not shown', isError: true);
    final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
    final offset = ((input['offset'] as num?)?.toInt() ?? 1).clamp(1, lines.length + 1);
    final limit = (input['limit'] as num?)?.toInt() ?? 2000;
    final end = (offset - 1 + limit).clamp(0, lines.length);
    final out = StringBuffer();
    for (var i = offset - 1; i < end; i++) {
      final l = lines[i];
      out.writeln('${'${i + 1}'.padLeft(6)}\t${l.length > 2000 ? '${l.substring(0, 2000)}…' : l}');
    }
    if (end < lines.length) out.writeln('… (${lines.length - end} more lines; use offset)');
    return ToolOutcome(out.isEmpty ? '(empty file)' : out.toString());
  }

  Future<ToolOutcome> _edit(Map<String, dynamic> input) async {
    final f = File(_resolve(input['path'] as String?));
    if (!await f.exists()) return ToolOutcome('File not found: ${input['path']}', isError: true);
    final text = await f.readAsString();
    final oldS = input['old_string'] as String? ?? '';
    final newS = input['new_string'] as String? ?? '';
    if (oldS.isEmpty) return const ToolOutcome('old_string is empty', isError: true);
    final count = oldS.allMatches(text).length;
    if (count == 0) return const ToolOutcome('old_string not found in file', isError: true);
    final all = input['replace_all'] == true;
    if (count > 1 && !all) return ToolOutcome('old_string occurs $count times; add context or set replace_all', isError: true);
    await f.writeAsString(all ? text.replaceAll(oldS, newS) : text.replaceFirst(oldS, newS));
    return ToolOutcome('Edited ${f.path} ($count replacement${count > 1 ? 's' : ''})');
  }

  static RegExp globToRegExp(String glob) {
    final b = StringBuffer('^');
    var inGroup = false;
    for (var i = 0; i < glob.length; i++) {
      final c = glob[i];
      if (c == '*') {
        if (i + 1 < glob.length && glob[i + 1] == '*') {
          i++;
          if (i + 1 < glob.length && glob[i + 1] == '/') {
            i++;
            b.write('(?:.*/)?');
          } else {
            b.write('.*');
          }
        } else {
          b.write('[^/]*');
        }
      } else if (c == '?') {
        b.write('[^/]');
      } else if (c == '{') {
        inGroup = true;
        b.write('(?:');
      } else if (c == '}' && inGroup) {
        inGroup = false;
        b.write(')');
      } else if (c == ',' && inGroup) {
        b.write('|');
      } else {
        b.write(RegExp.escape(c));
      }
    }
    b.write(r'$');
    return RegExp(b.toString());
  }

  Stream<File> _walk(Directory dir) async* {
    await for (final e in dir.list(followLinks: false)) {
      final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (e is Directory) {
        if (_skipDirs.contains(name)) continue;
        yield* _walk(e);
      } else if (e is File) {
        yield e;
      }
    }
  }

  Future<ToolOutcome> _glob(Map<String, dynamic> input) async {
    final base = input['path'] is String && (input['path'] as String).isNotEmpty ? _resolve(input['path'] as String) : workDir;
    var pattern = input['pattern'] as String? ?? '**/*';
    if (!pattern.contains('/')) pattern = '**/$pattern';
    final re = globToRegExp(pattern);
    final hits = <String>[];
    await for (final f in _walk(Directory(base))) {
      final rel = _rel(f.path);
      final relToBase = base == workDir ? rel : f.path.substring(base.length + 1).replaceAll('\\', '/');
      if (re.hasMatch(relToBase) && !_deny.any((d) => d.hasMatch(rel))) hits.add(rel);
      if (hits.length >= 500) break;
    }
    hits.sort();
    return ToolOutcome(hits.isEmpty ? 'No files found' : hits.join('\n') + (hits.length >= 500 ? '\n… (truncated)' : ''));
  }

  Future<ToolOutcome> _grep(Map<String, dynamic> input) async {
    final re = RegExp(input['pattern'] as String, caseSensitive: input['ignore_case'] != true);
    final base = input['path'] is String && (input['path'] as String).isNotEmpty ? _resolve(input['path'] as String) : workDir;
    final g = input['glob'] is String
        ? globToRegExp((input['glob'] as String).contains('/') ? input['glob'] as String : '**/${input['glob']}')
        : null;
    final out = <String>[];
    final entries = await FileSystemEntity.isFile(base) ? Stream.value(File(base)) : _walk(Directory(base));
    await for (final f in entries) {
      final rel = _rel(f.path);
      if (_deny.any((d) => d.hasMatch(rel))) continue;
      if (g != null && !g.hasMatch(rel)) continue;
      if (await f.length() > 2 * 1024 * 1024) continue;
      final bytes = await f.readAsBytes();
      if (bytes.take(8000).contains(0)) continue;
      final lines = const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true));
      for (var i = 0; i < lines.length; i++) {
        if (re.hasMatch(lines[i])) {
          final l = lines[i].length > 300 ? '${lines[i].substring(0, 300)}…' : lines[i];
          out.add('$rel:${i + 1}: $l');
          if (out.length >= 300) break;
        }
      }
      if (out.length >= 300) break;
    }
    return ToolOutcome(out.isEmpty ? 'No matches' : out.join('\n') + (out.length >= 300 ? '\n… (truncated)' : ''));
  }

  static String? _loginPath;

  Future<ToolOutcome> _bash(Map<String, dynamic> input) async {
    final cmd = input['command'] as String? ?? '';
    final timeout = Duration(seconds: ((input['timeout_seconds'] as num?)?.toInt() ?? 120).clamp(1, 600));
    final env = Map<String, String>.of(Platform.environment)..removeWhere((k, _) => k.startsWith('ANTHROPIC_'));
    if (!Platform.isWindows) {
      _loginPath ??= await Process.run('/bin/zsh', ['-lc', r'echo $PATH']).then((r) => (r.stdout as String).trim()).catchError((_) => '');
      env['PATH'] = '${_loginPath!}:${env['PATH'] ?? ''}:/opt/homebrew/bin:/usr/local/bin';
    }
    final proc = Platform.isWindows
        ? await Process.start('powershell', ['-NoProfile', '-NonInteractive', '-Command', cmd], workingDirectory: workDir, environment: env)
        : await Process.start('/bin/zsh', ['-c', cmd], workingDirectory: workDir, environment: env);
    final out = StringBuffer();
    final a = proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write);
    final b = proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write);
    int code;
    try {
      code = await proc.exitCode.timeout(timeout);
    } on TimeoutException {
      proc.kill(ProcessSignal.sigkill);
      await Future.wait([a, b]).timeout(const Duration(seconds: 2), onTimeout: () => []);
      return ToolOutcome('${_clip(out.toString())}\n[timed out after ${timeout.inSeconds}s]', isError: true);
    }
    await Future.wait([a, b]);
    final text = _clip(out.toString());
    return ToolOutcome('${text.isEmpty ? '(no output)' : text}${code != 0 ? '\n[exit code $code]' : ''}', isError: code != 0);
  }

  static String _clip(String s) => s.length > 30000 ? '${s.substring(0, 15000)}\n… [truncated] …\n${s.substring(s.length - 15000)}' : s;
}
