import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../agent/agent.dart';
import '../app_state.dart';

class ChatPage extends StatefulWidget {
  final AppState state;
  final VoidCallback openSettings;
  const ChatPage({super.key, required this.state, required this.openSettings});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode();
  Map<String, int> _live = const {};
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(() {
      final r = widget.state.scan(_input.text);
      setState(() {
        _live = r.counts;
        _blocked = r.blocked;
      });
    });
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty || widget.state.busy || _blocked) return;
    widget.state.send(text);
    _input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _pickFolder() async {
    final dir = await getDirectoryPath();
    if (dir == null) return;
    widget.state.settings.workDir = dir;
    widget.state.newSession();
    await widget.state.saveSettings();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final cs = Theme.of(context).colorScheme;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.position.extentAfter < 200) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });

    return Column(children: [
      // Header
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: cs.outlineVariant))),
        child: Row(children: [
          ActionChip(
            avatar: const Icon(Icons.folder_open, size: 18),
            label: Text(s.settings.workDir.isEmpty ? 'Choose project folder' : s.settings.workDir,
                overflow: TextOverflow.ellipsis),
            onPressed: _pickFolder,
          ),
          const SizedBox(width: 8),
          Chip(
            avatar: Icon(Icons.lock, size: 16, color: cs.primary),
            label: Text('Protected · ${s.gateway.vault.size} masked'),
          ),
          const SizedBox(width: 8),
          Chip(label: Text(Agent.models[s.settings.model] ?? s.settings.model)),
          const Spacer(),
          if (s.sessionCost > 0) Text('\$${s.sessionCost.toStringAsFixed(4)}  ', style: TextStyle(color: cs.outline)),
          IconButton(tooltip: 'New session', onPressed: s.newSession, icon: const Icon(Icons.add_comment_outlined)),
        ]),
      ),
      if (!s.ready)
        MaterialBanner(
          content: Text([
            if (s.settings.apiKey.isEmpty) 'No Anthropic API key.',
            if (s.settings.workDir.isEmpty || !Directory(s.settings.workDir).existsSync()) 'No project folder selected.',
          ].join(' ')),
          actions: [TextButton(onPressed: widget.openSettings, child: const Text('Open settings'))],
        ),
      // Transcript
      Expanded(
        child: s.items.isEmpty
            ? _Empty(onExample: (t) => _input.text = t)
            : ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                itemCount: s.items.length + (s.busy ? 1 : 0),
                itemBuilder: (_, i) => i == s.items.length
                    ? const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator())
                    : _ItemView(item: s.items[i]),
              ),
      ),
      // Composer
      Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (s.pendingApproval != null) _ApprovalCard(state: s),
          if (_live.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                Icon(_blocked ? Icons.block : Icons.visibility_off, size: 16, color: _blocked ? cs.error : cs.primary),
                Text(_blocked ? 'Blocked by policy — remove: ' : 'Will be masked before leaving this computer: ',
                    style: TextStyle(fontSize: 12, color: _blocked ? cs.error : cs.primary)),
                for (final e in _live.entries) _TypeChip(type: e.key, count: e.value),
              ]),
            ),
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter): _send,
            },
            child: TextField(
              controller: _input,
              focusNode: _focus,
              minLines: 1,
              maxLines: 8,
              enabled: s.ready,
              decoration: InputDecoration(
                hintText: 'Ask Secure Code to work on your project…  (Enter to send, Shift+Enter for new line)',
                border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
                suffixIcon: s.busy
                    ? IconButton(tooltip: 'Stop', onPressed: s.stop, icon: const Icon(Icons.stop_circle_outlined))
                    : IconButton(tooltip: 'Send', onPressed: _blocked ? null : _send, icon: const Icon(Icons.send)),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _Empty extends StatelessWidget {
  final void Function(String) onExample;
  const _Empty({required this.onExample});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const examples = [
      'Explain the structure of this project',
      'Customer Ali Karimov (ali.karimov@bank.uz, +998 90 123 45 67) reports a login error. Find the bug.',
      'Our DB password is P@ssw0rd! — write a config loader that reads it from an environment variable instead',
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.shield_outlined, size: 56, color: cs.primary),
          const SizedBox(height: 12),
          Text('Claude Code, with your confidential data kept inside',
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Names, cards, IBANs, secrets and internal hosts are replaced with placeholders before any request '
              'leaves this computer, and restored in the answers.',
              textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 20),
          for (final e in examples)
            Card(
              child: ListTile(dense: true, title: Text(e), trailing: const Icon(Icons.north_west, size: 16), onTap: () => onExample(e)),
            ),
        ]),
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  final String type;
  final int count;
  const _TypeChip({required this.type, required this.count});
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(6)),
      child: Text(count > 1 ? '$type ×$count' : type, style: TextStyle(fontSize: 11, color: cs.onPrimaryContainer)),
    );
  }
}

class _ItemView extends StatelessWidget {
  final ChatItem item;
  const _ItemView({required this.item});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    switch (item.kind) {
      case 'user':
        return Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 680),
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              SelectableText(item.text),
              if (item.detected.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(spacing: 4, children: [
                  Icon(Icons.lock, size: 14, color: cs.primary),
                  for (final e in item.detected.entries) _TypeChip(type: e.key, count: e.value),
                ]),
              ],
            ]),
          ),
        );
      case 'assistant':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: MarkdownBody(data: item.text, selectable: true),
        );
      case 'tool':
        return _ToolCard(item: item);
      case 'thinking':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: ExpansionTile(
            dense: true,
            tilePadding: EdgeInsets.zero,
            leading: Icon(Icons.psychology_outlined, size: 18, color: cs.outline),
            title: Text('Thinking', style: TextStyle(fontSize: 12, color: cs.outline)),
            children: [Text(item.text, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant))],
          ),
        );
      case 'error':
        return Card(
          color: cs.errorContainer,
          child: Padding(padding: const EdgeInsets.all(12), child: SelectableText(item.text, style: TextStyle(color: cs.onErrorContainer))),
        );
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(item.text, style: TextStyle(fontSize: 12, color: cs.outline)),
        );
    }
  }
}

class _ToolCard extends StatelessWidget {
  final ChatItem item;
  const _ToolCard({required this.item});

  String get _summary {
    final i = item.input;
    if (i != null) {
      for (final k in ['command', 'file_path', 'path', 'pattern', 'url', 'description']) {
        if (i[k] is String) return i[k] as String;
      }
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final mono = TextStyle(fontFamily: 'monospace', fontSize: 12, color: cs.onSurfaceVariant);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 0,
      shape: RoundedRectangleBorder(side: BorderSide(color: cs.outlineVariant), borderRadius: BorderRadius.circular(8)),
      child: ExpansionTile(
        dense: true,
        leading: Icon(
          item.output == null ? Icons.hourglass_empty : (item.isError ? Icons.error_outline : Icons.check_circle_outline),
          size: 18,
          color: item.isError ? cs.error : cs.primary,
        ),
        title: Text.rich(TextSpan(children: [
          TextSpan(text: '${item.toolName}  ', style: const TextStyle(fontWeight: FontWeight.w600)),
          TextSpan(text: _summary, style: mono),
        ]), maxLines: 1, overflow: TextOverflow.ellipsis),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(const JsonEncoder.withIndent('  ').convert(item.input), style: mono),
          if (item.output != null) ...[
            const Divider(),
            SelectableText(item.output!.length > 6000 ? '${item.output!.substring(0, 6000)}\n…' : item.output!, style: mono),
          ],
        ],
      ),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  final AppState state;
  const _ApprovalCard({required this.state});
  @override
  Widget build(BuildContext context) {
    final p = state.pendingApproval!;
    final cs = Theme.of(context).colorScheme;
    final detail = p.input['command'] ?? p.input['path'] ?? '';
    return Card(
      color: cs.tertiaryContainer,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Icon(Icons.gpp_maybe_outlined, color: cs.onTertiaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Allow ${p.tool}?', style: const TextStyle(fontWeight: FontWeight.w600)),
              SelectableText('$detail', style: const TextStyle(fontFamily: 'monospace', fontSize: 12), maxLines: 6),
            ]),
          ),
          TextButton(onPressed: () => state.answerApproval(false), child: const Text('Deny')),
          TextButton(onPressed: () => state.answerApproval(true, always: true), child: const Text('Allow all')),
          FilledButton(onPressed: () => state.answerApproval(true), child: const Text('Allow')),
        ]),
      ),
    );
  }
}
