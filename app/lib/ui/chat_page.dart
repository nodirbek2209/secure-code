import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../agent/agent.dart';
import '../app_state.dart';
import 'detection_highlight.dart';
import 'kit.dart';

const _columnWidth = 800.0;

class ChatPage extends StatefulWidget {
  final AppState state;
  const ChatPage({super.key, required this.state});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _scroll = ScrollController();
  final _composerKey = GlobalKey<ComposerState>();
  int _lastCount = 0;

  void _autoScroll() {
    final count = widget.state.items.length;
    final grew = count != _lastCount;
    _lastCount = count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      if (grew || _scroll.position.extentAfter < 160) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final p = Pmi.of(context);
    _autoScroll();
    final empty = s.items.isEmpty;

    return Column(
      children: [
        _TopBar(state: s),
        if (!s.configured)
          Callout(
            icon: Icons.key_outlined,
            tone: Tone.warning,
            radius: BorderRadius.zero,
            text: s.usesClaudeCode
                ? (s.claudeCode.status.installed
                      ? 'Sign in to Claude Code in Settings to use your subscription.'
                      : 'Install Claude Code in Settings to use your subscription.')
                : 'Add your Anthropic API key in Settings to start.',
            actionLabel: 'Open settings',
            onAction: () => s.go('settings'),
          ),
        Expanded(
          child: empty
              ? _Welcome(state: s, composerKey: _composerKey)
              : SelectionArea(
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    itemCount: s.items.length + 1,
                    itemBuilder: (_, i) => _Column(
                      child: i == s.items.length
                          ? (s.busy && s.pendingApproval == null ? const _Working() : const SizedBox(height: 8))
                          : _ItemView(item: s.items[i]),
                    ),
                  ),
                ),
        ),
        if (!empty)
          Container(
            color: p.canvas,
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
            child: _Column(
              child: Column(
                children: [
                  if (s.pendingApproval != null) _ApprovalPanel(state: s),
                  Composer(key: _composerKey, state: s),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Column extends StatelessWidget {
  final Widget child;
  const _Column({required this.child});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _columnWidth),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  );
}

class _TopBar extends StatelessWidget {
  final AppState state;
  const _TopBar({required this.state});
  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final s = state.current;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(bottom: BorderSide(color: p.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    s.items.isEmpty ? 'New session' : s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: T.title, fontWeight: T.bold, color: p.heading),
                  ),
                ),
                if (s.workDir.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  Tooltip(
                    message: s.workDir,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.folder_outlined, size: 16, color: p.inkSubtle),
                        const SizedBox(width: 4),
                        Text(
                          s.folderName,
                          style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (s.cost > 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Tooltip(
                message: 'Estimated API cost of this session',
                child: Text(
                  '\$${s.cost.toStringAsFixed(s.cost < 1 ? 3 : 2)}',
                  style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                ),
              ),
            ),
          StatusChip(
            icon: Icons.verified_user_outlined,
            label: 'Protected · ${state.gateway.vault.size}',
            tone: Tone.success,
            tooltip: '${state.gateway.vault.size} values masked in this app run.\nAll protection runs inside this app.',
          ),
        ],
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  final AppState state;
  final GlobalKey<ComposerState> composerKey;
  const _Welcome({required this.state, required this.composerKey});
  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final folder = state.current.workDir.isEmpty ? null : state.current.folderName;
    const examples = [
      (
        Icons.account_tree_outlined,
        'Explain this codebase',
        'Give me a tour of this project: structure, main modules and how they connect.',
      ),
      (
        Icons.bug_report_outlined,
        'Find and fix a bug',
        'Customer Ali Karimov (ali.karimov@bank.uz, +998 90 123 45 67) reports a login error. Find the cause and fix it.',
      ),
      (
        Icons.key_off_outlined,
        'Remove hard-coded secrets',
        'Find hard-coded passwords, keys or connection strings and move them to environment variables.',
      ),
      (Icons.fact_check_outlined, 'Write tests', 'Add unit tests for the most important untested logic and run them.'),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: _Column(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: MediaQuery.of(context).size.height * .1),
            Center(child: Image.asset('assets/brand/miit-logo.png', height: 56, filterQuality: FilterQuality.medium)),
            const SizedBox(height: 16),
            Text(
              folder == null ? 'What should we work on?' : 'What should we build in $folder?',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Confidential data is masked before anything leaves this computer.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: T.body, color: p.inkSubtle),
            ),
            const SizedBox(height: 24),
            Composer(key: composerKey, state: state, autofocus: true),
            const SizedBox(height: 16),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 5.2,
              children: [
                for (final (icon, label, prompt) in examples)
                  ActionTile(icon: icon, label: label, onTap: () => composerKey.currentState?.setText(prompt)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class Composer extends StatefulWidget {
  final AppState state;
  final bool autofocus;
  const Composer({super.key, required this.state, this.autofocus = false});
  @override
  State<Composer> createState() => ComposerState();
}

class ComposerState extends State<Composer> {
  late final _input = DetectionController(
    scan: (t) => widget.state.gateway.findings(t),
    actionFor: (t) => widget.state.gateway.policy.actionFor(t),
  );
  final _focus = FocusNode();
  Map<String, int> _found = const {};
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(_rescan);
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void setText(String t) {
    _input.text = t;
    _input.selection = TextSelection.collapsed(offset: t.length);
    _focus.requestFocus();
  }

  void _rescan() {
    final r = widget.state.scan(_input.text);
    setState(() {
      _found = r.counts;
      _blocked = r.blocked;
    });
  }

  Future<void> _send() async {
    final s = widget.state;
    final text = _input.text.trim();
    if (text.isEmpty || s.busy || _blocked) return;
    if (!s.configured) {
      _explain(
        s.usesClaudeCode
            ? (s.claudeCode.status.installed ? 'Sign in to Claude Code first.' : 'Install Claude Code first.')
            : 'Add your Anthropic API key first.',
        action: 'Open settings',
        onAction: () => s.go('settings'),
      );
      return;
    }
    _input.clear();
    await s.send(text);
  }

  void _explain(String message, {String? action, VoidCallback? onAction}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: action == null ? null : SnackBarAction(label: action, onPressed: onAction ?? () {}),
      ),
    );
  }

  Future<bool> _pickFolder() async {
    final cur = widget.state.settings.workDir;
    final dir = await getDirectoryPath(initialDirectory: cur.isEmpty ? null : cur, confirmButtonText: 'Use this folder');
    if (dir == null) return false;
    await widget.state.setWorkDir(dir);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final p = Pmi.of(context);
    final noFolder = s.current.workDir.isEmpty || !Directory(s.current.workDir).existsSync();
    final canSend = _input.text.trim().isNotEmpty && !_blocked && !s.busy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_found.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusChip(
                  icon: _blocked ? Icons.block : Icons.lock_outline,
                  label: _blocked ? 'Blocked by policy' : 'Will be masked before sending',
                  tone: _blocked ? Tone.danger : Tone.accent,
                ),
                for (final e in _found.entries) StatusChip(label: e.value > 1 ? '${e.key} ×${e.value}' : e.key),
                KitButton(
                  label: 'See how',
                  icon: Icons.document_scanner_outlined,
                  variant: ButtonVariant.ghost,
                  onPressed: () {
                    widget.state.scannerText = _input.text;
                    widget.state.go('scanner');
                  },
                ),
              ],
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(T.rPanel),
            border: Border.all(
              color: _blocked ? p.danger : (_focus.hasFocus ? p.accent : p.lineStrong),
              width: _focus.hasFocus || _blocked ? 1.5 : 1,
            ),
            boxShadow: p.shadow2,
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: Column(
            children: [
              Focus(
                onFocusChange: (_) => setState(() {}),
                child: CallbackShortcuts(
                  bindings: {const SingleActivator(LogicalKeyboardKey.enter): () => _send()},
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    autofocus: widget.autofocus,
                    minLines: widget.autofocus ? 3 : 1,
                    maxLines: 12,
                    style: TextStyle(fontSize: T.title, height: 1.5, color: p.ink),
                    decoration: InputDecoration(
                      hintText: noFolder
                          ? 'Ask anything, or pick a project folder below to work on code…'
                          : 'Ask Secure Code to work on your project…',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 6),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  ChipButton(
                    icon: Icons.folder_outlined,
                    label: noFolder ? 'No project' : s.current.folderName,
                    tooltip: noFolder
                        ? 'Chatting in a private scratch folder. Click to choose a project folder to work on.'
                        : '${s.current.workDir}\nClick to change the project folder',
                    highlight: false,
                    onTap: () => _pickFolder(),
                  ),
                  const SizedBox(width: 4),
                  ChipMenu<String>(
                    icon: Icons.auto_awesome_outlined,
                    label: Agent.models[s.settings.model]?.replaceFirst('Claude ', '') ?? s.settings.model,
                    value: s.settings.model,
                    options: Agent.models,
                    onSelected: (v) {
                      s.settings.model = v;
                      s.saveSettings();
                    },
                  ),
                  const SizedBox(width: 4),
                  ChipMenu<String>(
                    icon: switch (s.settings.permissionMode) {
                      'auto' => Icons.bolt_outlined,
                      'ask' => Icons.front_hand_outlined,
                      _ => Icons.edit_note,
                    },
                    label:
                        const {'ask': 'Ask first', 'acceptEdits': 'Auto-accept edits', 'auto': 'Never ask'}[s.settings.permissionMode] ??
                        '',
                    value: s.settings.permissionMode,
                    options: const {
                      'ask': 'Ask before edits and commands',
                      'acceptEdits': 'Auto-accept edits, ask for commands',
                      'auto': 'Never ask',
                    },
                    onSelected: (v) {
                      s.settings.permissionMode = v;
                      s.saveSettings();
                    },
                  ),
                  const Spacer(),
                  if (s.busy)
                    KitIconButton(icon: Icons.stop_rounded, tooltip: 'Stop', onPressed: s.stop, filled: true)
                  else
                    KitIconButton(
                      icon: Icons.arrow_upward_rounded,
                      tooltip: 'Send (Enter) · Shift+Enter for a new line',
                      onPressed: canSend ? () => _send() : null,
                      filled: true,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Working extends StatefulWidget {
  const _Working();
  @override
  State<_Working> createState() => _WorkingState();
}

class _WorkingState extends State<_Working> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final reduce = MediaQuery.of(context).disableAnimations;
    final row = Row(
      children: [
        Icon(Icons.auto_awesome, size: 16, color: p.accent),
        const SizedBox(width: 8),
        Text(
          'Working…',
          style: TextStyle(fontSize: T.body, color: p.inkSubtle),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: reduce ? row : FadeTransition(opacity: Tween(begin: .35, end: 1.0).animate(_c), child: row),
    );
  }
}

class _ItemView extends StatelessWidget {
  final ChatItem item;
  const _ItemView({required this.item});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    switch (item.kind) {
      case 'user':
        final n = item.detected.values.fold(0, (a, b) => a + b);
        return Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 12),
          child: Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(T.rPanel),
                      border: Border.all(color: p.line),
                      boxShadow: p.shadow1,
                    ),
                    child: Text(
                      item.text,
                      style: TextStyle(fontSize: T.title, height: 1.55, color: p.ink),
                    ),
                  ),
                  if (n > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: StatusChip(
                        icon: Icons.lock_outline,
                        label: '$n value${n > 1 ? 's' : ''} masked before sending',
                        tone: Tone.accent,
                        tooltip: item.detected.entries.map((e) => '${e.key} ×${e.value}').join('\n'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      case 'assistant':
        final base = TextStyle(fontSize: T.title, height: 1.65, color: p.ink);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: MarkdownBody(
            data: item.text,
            styleSheet: MarkdownStyleSheet(
              p: base,
              listBullet: base,
              strong: base.copyWith(fontWeight: T.bold),
              em: base.copyWith(fontStyle: FontStyle.italic),
              a: base.copyWith(color: p.accent, decoration: TextDecoration.underline),
              h1: TextStyle(fontSize: T.heading, fontWeight: T.bold, color: p.heading, height: 1.4),
              h2: TextStyle(fontSize: T.section, fontWeight: T.bold, color: p.heading, height: 1.45),
              h3: TextStyle(fontSize: T.title, fontWeight: T.bold, color: p.heading, height: 1.5),
              code: AppTheme.monoStyle(context, size: T.body).copyWith(backgroundColor: p.accentSoft, color: p.ink),
              codeblockDecoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(T.rPanel),
                border: Border.all(color: p.line),
              ),
              codeblockPadding: const EdgeInsets.all(16),
              blockquote: base.copyWith(color: p.inkMuted),
              blockquoteDecoration: BoxDecoration(color: p.surfaceMuted, borderRadius: BorderRadius.circular(T.rInput)),
              blockquotePadding: const EdgeInsets.all(12),
              tableHead: base.copyWith(fontWeight: T.bold, fontSize: T.body),
              tableBody: base.copyWith(fontSize: T.body),
              tableBorder: TableBorder.all(color: p.line),
              tableCellsPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              horizontalRuleDecoration: BoxDecoration(
                border: Border(top: BorderSide(color: p.line)),
              ),
              blockSpacing: 10,
            ),
          ),
        );
      case 'thinking':
        return Expandable(
          header: Row(
            children: [
              Icon(Icons.psychology_outlined, size: 16, color: p.inkSubtle),
              const SizedBox(width: 8),
              Text(
                'Thought process',
                style: TextStyle(fontSize: T.body, color: p.inkSubtle),
              ),
            ],
          ),
          body: Text(
            item.text,
            style: TextStyle(fontSize: T.body, height: 1.6, color: p.inkMuted),
          ),
        );
      case 'tool':
        return _ToolRow(item: item);
      case 'error':
        return Callout(text: item.text, icon: Icons.error_outline, tone: Tone.danger, margin: const EdgeInsets.symmetric(vertical: 8));
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Center(
            child: Text(
              item.text,
              style: TextStyle(fontSize: T.small, color: p.inkSubtle),
            ),
          ),
        );
    }
  }
}

class _ToolRow extends StatelessWidget {
  final ChatItem item;
  const _ToolRow({required this.item});

  static const _verbs = {
    'read_file': ('Read', Icons.description_outlined),
    'write_file': ('Write', Icons.note_add_outlined),
    'edit_file': ('Edit', Icons.edit_outlined),
    'glob': ('Find files', Icons.search),
    'grep': ('Search', Icons.manage_search),
    'bash': ('Run', Icons.terminal),
    // Claude Code CLI tools
    'Read': ('Read', Icons.description_outlined),
    'Write': ('Write', Icons.note_add_outlined),
    'Edit': ('Edit', Icons.edit_outlined),
    'MultiEdit': ('Edit', Icons.edit_outlined),
    'Glob': ('Find files', Icons.search),
    'Grep': ('Search', Icons.manage_search),
    'Bash': ('Run', Icons.terminal),
    'WebFetch': ('Fetch', Icons.public),
    'WebSearch': ('Web search', Icons.travel_explore),
    'TodoWrite': ('Plan', Icons.checklist),
    'Task': ('Subagent', Icons.account_tree_outlined),
  };

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final input = item.input ?? const {};
    final (verb, icon) = _verbs[item.toolName] ?? (item.toolName ?? 'Tool', Icons.build_outlined);
    final target =
        '${input['command'] ?? input['file_path'] ?? input['path'] ?? input['pattern'] ?? input['url'] ?? input['query'] ?? input['description'] ?? ''}';

    String? stat;
    if (item.toolName == 'edit_file' || item.toolName == 'Edit') {
      stat = '+${'${input['new_string'] ?? ''}'.split('\n').length} −${'${input['old_string'] ?? ''}'.split('\n').length}';
    } else if (item.toolName == 'write_file' || item.toolName == 'Write') {
      stat = '${'${input['content'] ?? ''}'.split('\n').length} lines';
    }

    final status = item.output == null
        ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 1.6, color: p.accent))
        : Tooltip(
            message: item.isError ? 'Failed' : 'Done',
            child: Icon(
              item.isError ? Icons.error_outline : Icons.check_circle_outline,
              size: 16,
              color: item.isError ? p.danger : p.success,
            ),
          );

    return Expandable(
      header: Row(
        children: [
          Icon(icon, size: 16, color: p.inkSubtle),
          const SizedBox(width: 8),
          Text(
            verb,
            style: TextStyle(fontSize: T.body, fontWeight: T.bold, color: p.ink),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              target.split('\n').first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.monoStyle(context, size: T.small, color: p.inkMuted),
            ),
          ),
          if (stat != null) ...[
            const SizedBox(width: 8),
            Text(
              stat,
              style: TextStyle(fontSize: T.caption, color: p.inkSubtle),
            ),
          ],
          const SizedBox(width: 8),
          status,
        ],
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    final p = Pmi.of(context);
    final input = item.input ?? const {};
    final out = item.output ?? '';
    String clip(String s, [int max = 8000]) => s.length > max ? '${s.substring(0, max)}\n…' : s;
    if ((item.toolName == 'edit_file' || item.toolName == 'Edit') && !item.isError) {
      return DiffBox(before: clip('${input['old_string'] ?? ''}'), after: clip('${input['new_string'] ?? ''}'));
    }
    if ((item.toolName == 'write_file' || item.toolName == 'Write') && !item.isError) {
      return CodeBox(clip('${input['content'] ?? ''}'), background: p.surface);
    }
    if (item.toolName == 'bash' || item.toolName == 'Bash') {
      return CodeBox('\$ ${input['command'] ?? ''}\n${clip(out)}', background: p.surface);
    }
    return CodeBox(out.isEmpty ? '…' : clip(out), background: p.surface, color: item.isError ? p.onDangerSoft : null);
  }
}

class _ApprovalPanel extends StatelessWidget {
  final AppState state;
  const _ApprovalPanel({required this.state});
  @override
  Widget build(BuildContext context) {
    final req = state.pendingApproval!;
    final isBash = req.tool == 'bash';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        raised: true,
        borderColor: Pmi.of(context).accent,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PanelTitle(
              icon: isBash ? Icons.terminal : Icons.edit_outlined,
              title: isBash ? 'Allow this command?' : 'Allow this file change?',
              trailing: const StatusChip(icon: Icons.schedule, label: 'Waiting for you', tone: Tone.warning),
            ),
            const SizedBox(height: 12),
            CodeBox('${req.input['command'] ?? req.input['path'] ?? ''}', maxLines: 8, maxHeight: 200),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  KitButton(label: 'Deny', variant: ButtonVariant.ghost, onPressed: () => state.answerApproval(false)),
                  KitButton(label: 'Always allow in this session', onPressed: () => state.answerApproval(true, always: true)),
                  KitButton(label: 'Allow once', variant: ButtonVariant.primary, onPressed: () => state.answerApproval(true)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
