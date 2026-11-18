import 'package:flutter/material.dart';

import '../agent/agent.dart';
import '../app_state.dart';
import '../gateway/detectors.dart';
import '../gateway/policy.dart';
import '../services/claude_code_config.dart';
import 'kit.dart';
import 'sign_in_dialog.dart';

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
  late final _ccPath = TextEditingController(text: _s.claudeCode.customPath);
  late final _ccFallback = TextEditingController(text: _s.claudeCode.fallbackModel);
  late final _ccBudget = TextEditingController(text: _s.claudeCode.maxBudgetUsd > 0 ? _s.claudeCode.maxBudgetUsd.toStringAsFixed(2) : '');
  late final _ccAllowed = TextEditingController(text: _s.claudeCode.allowedTools.join('\n'));
  late final _ccDisallowed = TextEditingController(text: _s.claudeCode.disallowedTools.join('\n'));
  late final _ccDeny = TextEditingController(text: _s.claudeCode.extraDeny.join('\n'));
  late final _ccDirs = TextEditingController(text: _s.claudeCode.addDirs.join('\n'));
  late final _ccInstr = TextEditingController(text: _s.claudeCode.extraInstructions);
  late String _ccSources = _s.claudeCode.settingSources;

  ClaudeCodeConfig _draftClaudeCode() => ClaudeCodeConfig(
    customPath: _ccPath.text.trim(),
    fallbackModel: _ccFallback.text.trim(),
    settingSources: _ccSources,
    maxBudgetUsd: double.tryParse(_ccBudget.text.trim()) ?? 0,
    allowedTools: _lines(_ccAllowed),
    disallowedTools: _lines(_ccDisallowed),
    extraDeny: _lines(_ccDeny),
    addDirs: _lines(_ccDirs),
    extraInstructions: _ccInstr.text,
  );

  @override
  void initState() {
    super.initState();
    for (final c in [_ccPath, _ccFallback, _ccBudget, _ccAllowed, _ccDisallowed, _ccDeny, _ccDirs, _ccInstr]) {
      c.addListener(() => setState(() {}));
    }
  }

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
                onPressed: () => SignInDialog.show(context, svc),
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
        const SizedBox(height: 20),
        PanelTitle(
          icon: Icons.tune,
          title: 'Claude Code configuration',
          subtitle: 'Everything the service passes to Claude Code. Saved with Settings; applies to new sessions.',
        ),
        const SizedBox(height: 12),
        EqualRow(
          gap: 16,
          children: [
            FormRow(
              label: 'CLI path',
              help: 'Empty = find it automatically.',
              child: KitTextField(controller: _ccPath, hint: '~/.local/bin/claude', mono: true),
            ),
            FormRow(
              label: 'Fallback model',
              help: 'Used when the main model is overloaded.',
              child: KitTextField(controller: _ccFallback, hint: 'claude-sonnet-5-5'),
            ),
            FormRow(
              label: 'Budget per session (USD)',
              help: 'Empty = no cap.',
              child: KitTextField(controller: _ccBudget, hint: '5.00'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FormRow(
          label: 'Load Claude Code settings from',
          help: 'Your CLAUDE.md, hooks and permission rules. "None" keeps every session clean and predictable.',
          child: KitSegmented<String>(
            value: _ccSources,
            options: const {'': 'None', 'project': 'This project', 'user,project': 'My user + project'},
            onChanged: (v) => setState(() => _ccSources = v),
          ),
        ),
        const SizedBox(height: 12),
        EqualRow(
          gap: 16,
          children: [
            FormRow(
              label: 'Pre-approved tools',
              help: 'Run without asking, one per line.',
              child: KitTextField(controller: _ccAllowed, maxLines: 4, hint: 'Bash(npm test:*)\nBash(git status)', mono: true),
            ),
            FormRow(
              label: 'Disallowed tools',
              help: 'Web tools are off by default: they can send data out in URLs.',
              child: KitTextField(controller: _ccDisallowed, maxLines: 4, hint: 'WebFetch\nWebSearch', mono: true),
            ),
          ],
        ),
        const SizedBox(height: 12),
        EqualRow(
          gap: 16,
          children: [
            FormRow(
              label: 'Extra blocked paths',
              help: 'Added to the built-in list (.env, keys, credentials, .ssh, .aws).',
              child: KitTextField(controller: _ccDeny, maxLines: 4, hint: './config/prod/**\n**/*.sql', mono: true),
            ),
            FormRow(
              label: 'Extra directories',
              help: 'Folders outside the project Claude Code may use.',
              child: KitTextField(controller: _ccDirs, maxLines: 4, hint: '/Users/me/shared-lib', mono: true),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FormRow(
          label: 'Extra instructions',
          help: 'Appended after the built-in data-protection instructions.',
          child: KitTextField(controller: _ccInstr, maxLines: 3, hint: 'Answer in Uzbek. Follow our coding standards in docs/STYLE.md.'),
        ),
        const SizedBox(height: 12),
        CodeBox(
          _draftClaudeCode().preview(model: _model, effort: _effort, permissionMode: _mode),
          title: 'Command the service will run',
          maxHeight: 160,
        ),
      ],
    );
  }

  List<String> _lines(TextEditingController c) => c.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  Future<void> _save() async {
    _s
      ..engine = _engine
      ..claudeCode = _draftClaudeCode()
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
