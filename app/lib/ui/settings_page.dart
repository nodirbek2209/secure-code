import 'package:flutter/material.dart';

import '../app_state.dart';
import '../agent/agent.dart';
import '../gateway/detectors.dart';
import '../gateway/policy.dart';

class SettingsPage extends StatefulWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final _apiKey = TextEditingController(text: widget.state.settings.apiKey);
  late final _upstream = TextEditingController(text: widget.state.settings.baseUrl);
  late final _domains = TextEditingController(text: widget.state.settings.policy.internalDomains.join('\n'));
  late final _keywords = TextEditingController(text: widget.state.settings.policy.keywords.join('\n'));
  late final _allow = TextEditingController(text: widget.state.settings.policy.allowlist.join('\n'));
  late Map<String, PolicyAction> _actions = Map.of(widget.state.settings.policy.actions);
  bool _showKey = false;

  List<String> _lines(TextEditingController c) =>
      c.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Future<void> _save() async {
    final s = widget.state.settings
      ..apiKey = _apiKey.text.trim()
      ..baseUrl = _upstream.text.trim().isEmpty ? 'https://api.anthropic.com' : _upstream.text.trim();
    s.policy = Policy(
      actions: _actions,
      internalDomains: _lines(_domains),
      keywords: _lines(_keywords),
      allowlist: _lines(_allow),
    );
    await widget.state.saveSettings();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Settings saved')));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    Widget section(String title, List<Widget> children, {String? subtitle}) => Card(
          margin: const EdgeInsets.only(bottom: 16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: tt.titleMedium),
              if (subtitle != null) Text(subtitle, style: tt.bodySmall?.copyWith(color: cs.outline)),
              const SizedBox(height: 12),
              ...children,
            ]),
          ),
        );

    InputDecoration dec(String label, {String? hint}) =>
        InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder(), isDense: true);

    return ListView(padding: const EdgeInsets.all(24), children: [
      Row(children: [
        Text('Settings', style: tt.headlineSmall),
        const Spacer(),
        FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save')),
      ]),
      const SizedBox(height: 16),
      section('Agent', [
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: s.settings.model,
              decoration: dec('Model'),
              items: [for (final m in Agent.models.entries) DropdownMenuItem(value: m.key, child: Text(m.value))],
              onChanged: (v) => s.settings.model = v ?? 'claude-opus-5-5',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: s.settings.effort,
              decoration: dec('Effort'),
              items: const [
                DropdownMenuItem(value: 'low', child: Text('Low (fast, cheap)')),
                DropdownMenuItem(value: 'medium', child: Text('Medium')),
                DropdownMenuItem(value: 'high', child: Text('High (recommended for coding)')),
                DropdownMenuItem(value: 'xhigh', child: Text('Extra high')),
                DropdownMenuItem(value: 'max', child: Text('Max')),
              ],
              onChanged: (v) => s.settings.effort = v ?? 'high',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: s.settings.permissionMode,
              decoration: dec('Approvals'),
              items: const [
                DropdownMenuItem(value: 'ask', child: Text('Ask before edits and commands')),
                DropdownMenuItem(value: 'acceptEdits', child: Text('Auto-accept edits, ask for commands')),
                DropdownMenuItem(value: 'auto', child: Text('Never ask')),
              ],
              onChanged: (v) => s.settings.permissionMode = v ?? 'acceptEdits',
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text('Built-in tools: read_file, write_file, edit_file, glob, grep, bash. File tools stay inside the project folder; '
            '.env files, keys, certificates, credentials, .ssh and .aws are always denied.',
            style: tt.bodySmall?.copyWith(color: cs.outline)),
      ]),
      section('AI provider', subtitle: 'The key is stored only in this app (file permissions 600) and sent only to the API URL below.', [
        TextField(
          controller: _apiKey,
          obscureText: !_showKey,
          decoration: dec('Anthropic API key', hint: 'sk-ant-…').copyWith(
            suffixIcon: IconButton(
              icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showKey = !_showKey),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(controller: _upstream, decoration: dec('API URL', hint: 'https://api.anthropic.com')),
      ]),
      section('Policy', subtitle: 'What happens to each type of sensitive data before a request leaves this computer.', [
        for (final t in entityTypes.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(width: 140, child: Text(t.key, style: const TextStyle(fontWeight: FontWeight.w600))),
              Expanded(child: Text(t.value, style: tt.bodySmall)),
              SegmentedButton<PolicyAction>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: [
                  for (final a in PolicyAction.values) ButtonSegment(value: a, label: Text(a.label), tooltip: a.description),
                ],
                selected: {_actions[t.key] ?? PolicyAction.mask},
                onSelectionChanged: (v) => setState(() => _actions = {..._actions, t.key: v.first}),
              ),
            ]),
          ),
      ]),
      section('Organisation data', [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: TextField(controller: _domains, maxLines: 6, decoration: dec('Internal domains (one per line)', hint: 'corp.local'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _keywords, maxLines: 6, decoration: dec('Confidential keywords', hint: 'Project Falcon\nAcme Holding'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _allow, maxLines: 6, decoration: dec('Allowlist (never mask)'))),
        ]),
      ]),
      Text('Data folder: ${s.dataDir.path}', style: tt.bodySmall?.copyWith(color: cs.outline)),
    ]);
  }
}
