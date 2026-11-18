import 'package:flutter/material.dart';

import '../agent/agent.dart';
import '../app_state.dart';
import '../gateway/detectors.dart';
import '../gateway/policy.dart';
import 'kit.dart';

class SettingsPage extends StatefulWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Settings get _s => widget.state.settings;
  late final _apiKey = TextEditingController(text: _s.apiKey);
  late final _baseUrl = TextEditingController(text: _s.baseUrl);
  late final _domains = TextEditingController(text: _s.policy.internalDomains.join('\n'));
  late final _keywords = TextEditingController(text: _s.policy.keywords.join('\n'));
  late final _allow = TextEditingController(text: _s.policy.allowlist.join('\n'));
  late Map<String, PolicyAction> _actions = Map.of(_s.policy.actions);
  late String _model = _s.model, _effort = _s.effort, _mode = _s.permissionMode;
  bool _showKey = false;

  List<String> _lines(TextEditingController c) => c.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Future<void> _save() async {
    _s
      ..apiKey = _apiKey.text.trim()
      ..baseUrl = _baseUrl.text.trim().isEmpty ? 'https://api.anthropic.com' : _baseUrl.text.trim()
      ..model = _model
      ..effort = _effort
      ..permissionMode = _mode
      ..policy = Policy(actions: _actions, internalDomains: _lines(_domains), keywords: _lines(_keywords), allowlist: _lines(_allow));
    await widget.state.saveSettings();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Settings saved')));
  }

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return KitPage(
      heading: PageHeading(
        title: 'Settings',
        subtitle: 'Provider, agent behaviour and data-protection policy.',
        actions: [KitButton(label: 'Save', icon: Icons.check, variant: ButtonVariant.primary, onPressed: _save)],
      ),
      children: [
        Panel(
          title: 'AI provider',
          subtitle: 'The key is stored only on this computer and sent only to the API URL below.',
          child: EqualRow(
            gap: 16,
            children: [
              FormRow(
                label: 'Anthropic API key',
                child: KitTextField(
                  controller: _apiKey,
                  hint: 'sk-ant-…',
                  obscure: !_showKey,
                  mono: true,
                  suffix: KitIconButton(
                    icon: _showKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    tooltip: _showKey ? 'Hide' : 'Show',
                    onPressed: () => setState(() => _showKey = !_showKey),
                  ),
                ),
              ),
              FormRow(
                label: 'API URL',
                help: 'Change only for a corporate proxy.',
                child: KitTextField(controller: _baseUrl, hint: 'https://api.anthropic.com'),
              ),
            ],
          ),
        ),
        Panel(
          title: 'Agent',
          subtitle: 'Built-in tools: read, write, edit, find, search and run commands, confined to the project folder.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EqualRow(
                gap: 16,
                children: [
                  FormRow(
                    label: 'Model',
                    child: KitSelect(value: _model, options: Agent.models, onChanged: (v) => setState(() => _model = v)),
                  ),
                  FormRow(
                    label: 'Effort',
                    child: KitSelect(
                      value: _effort,
                      options: const {
                        'low': 'Low (fast, cheap)',
                        'medium': 'Medium',
                        'high': 'High (recommended)',
                        'xhigh': 'Extra high',
                        'max': 'Max',
                      },
                      onChanged: (v) => setState(() => _effort = v),
                    ),
                  ),
                  FormRow(
                    label: 'Approvals',
                    child: KitSelect(
                      value: _mode,
                      options: const {
                        'ask': 'Ask before edits and commands',
                        'acceptEdits': 'Auto-accept edits, ask for commands',
                        'auto': 'Never ask',
                      },
                      onChanged: (v) => setState(() => _mode = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Always denied:',
                    style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                  ),
                  for (final d in const ['.env', '*.pem / *.key', 'certificates', 'credentials', 'secrets/', '.ssh', '.aws', '.git'])
                    StatusChip(icon: Icons.block, label: d, tone: Tone.danger),
                ],
              ),
            ],
          ),
        ),
        Panel(
          title: 'Policy',
          subtitle: 'What happens to each type of sensitive data before a request leaves this computer.',
          child: Column(
            children: [
              for (final t in entityTypes.entries)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.line)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 140,
                        child: Text(
                          t.key,
                          style: TextStyle(fontSize: T.body, fontWeight: T.bold, color: p.ink),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          t.value,
                          style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                        ),
                      ),
                      const SizedBox(width: 12),
                      KitSegmented<PolicyAction>(
                        value: _actions[t.key] ?? PolicyAction.mask,
                        options: {for (final a in PolicyAction.values) a: a.label},
                        tooltips: {for (final a in PolicyAction.values) a: a.description},
                        onChanged: (v) => setState(() => _actions = {..._actions, t.key: v}),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Panel(
          title: 'Organisation data',
          subtitle: 'One entry per line.',
          child: EqualRow(
            gap: 16,
            children: [
              FormRow(
                label: 'Internal domains',
                help: 'Hostnames under these are masked.',
                child: KitTextField(controller: _domains, maxLines: 6, hint: 'corp.local'),
              ),
              FormRow(
                label: 'Confidential keywords',
                help: 'Project code names, customer lists.',
                child: KitTextField(controller: _keywords, maxLines: 6, hint: 'Project Falcon'),
              ),
              FormRow(
                label: 'Allowlist',
                help: 'Values that are never masked.',
                child: KitTextField(controller: _allow, maxLines: 6),
              ),
            ],
          ),
        ),
        Text(
          'Data folder: ${widget.state.dataDir.path}',
          style: TextStyle(fontSize: T.small, color: p.inkSubtle),
        ),
      ],
    );
  }
}
