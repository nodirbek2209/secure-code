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
  late String _engine = _s.engine;
  String _cliLog = '';
  bool _cliBusy = false;

  Future<void> _runCli(Stream<String> output) async {
    setState(() {
      _cliBusy = true;
      _cliLog = '';
    });
    await for (final chunk in output) {
      if (mounted) setState(() => _cliLog += chunk);
    }
    if (mounted) setState(() => _cliBusy = false);
  }

  Widget _claudeCodeSection(BuildContext context) {
    final svc = widget.state.claudeCode;
    final st = svc.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusChip(
              icon: st.ready ? Icons.check_circle_outline : Icons.error_outline,
              label: st.summary,
              tone: st.ready ? Tone.success : Tone.warning,
            ),
            if (!st.installed)
              KitButton(label: 'Install Claude Code', icon: Icons.download, busy: _cliBusy, onPressed: () => _runCli(svc.install()))
            else if (!st.loggedIn)
              KitButton(
                label: 'Sign in with Claude',
                icon: Icons.login,
                variant: ButtonVariant.primary,
                busy: _cliBusy,
                onPressed: () => _runCli(svc.login()),
              ),
            KitButton(label: 'Refresh', icon: Icons.refresh, variant: ButtonVariant.ghost, onPressed: () => svc.refresh()),
          ],
        ),
        if (_cliLog.isNotEmpty) ...[const SizedBox(height: 12), CodeBox(_cliLog, maxHeight: 160)],
        const SizedBox(height: 12),
        const Callout(
          icon: Icons.info_outline,
          tone: Tone.warning,
          text:
              'Protection in this mode: your messages are scanned, blocked or masked before Claude Code gets them, and .env files, keys and '
              'credentials are denied. Files Claude Code reads are sent to Anthropic unmasked, because the CLI talks to Anthropic directly. '
              'Subscription sign-ins are for your own use; for colleagues or production use the API key option.',
        ),
        const SizedBox(height: 8),
        Text(
          'Approvals: "Ask first" runs read-only (tools that need approval are refused), "Auto-accept edits" lets it edit files, '
          '"Never ask" also runs commands.',
          style: TextStyle(fontSize: T.small, color: Pmi.of(context).inkSubtle),
        ),
      ],
    );
  }

  List<String> _lines(TextEditingController c) => c.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Future<void> _save() async {
    _s
      ..engine = _engine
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
          subtitle: 'Choose how Secure Code talks to Claude.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              KitSegmented<String>(
                value: _engine,
                options: const {'api': 'Anthropic API key', 'claudeCode': 'Claude Code subscription'},
                tooltips: const {
                  'api': 'Built-in agent. Everything sent is masked, including files it reads. Recommended for real use.',
                  'claudeCode': 'Runs your own Claude Code CLI with its own sign-in. For personal testing.',
                },
                onChanged: (v) => setState(() => _engine = v),
              ),
              const SizedBox(height: 16),
              if (_engine == 'api')
                EqualRow(
                  gap: 16,
                  children: [
                    FormRow(
                      label: 'Anthropic API key',
                      help: 'Stored only on this computer and sent only to the API URL.',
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
                )
              else
                _claudeCodeSection(context),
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
