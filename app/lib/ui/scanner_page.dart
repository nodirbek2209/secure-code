import 'package:flutter/material.dart';

import '../app_state.dart';
import '../gateway/masker.dart';
import '../gateway/policy.dart';
import 'detection_highlight.dart';
import 'kit.dart';

/// Shows exactly how Secure Code scans text for credentials and personal data:
/// live highlighting, the rule behind every finding, the policy action, and
/// the text the AI provider would receive.
class ScannerPage extends StatefulWidget {
  final AppState state;
  const ScannerPage({super.key, required this.state});
  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  static const _sample =
      'Customer Ali Karimov (ali.karimov@bank.uz, +998 90 123 45 67) cannot pay with card 4111 1111 1111 1111.\n'
      'Refund to IBAN GB82 WEST 1234 5698 7654 32, passport AA1234567.\n'
      'DB_URL = "postgres://admin:S3cr3t!x@db.corp.local:5432/bank"\n'
      'ANTHROPIC_API_KEY=sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123\n'
      'password = os.environ["DB_PASSWORD"]   # a code reference: not a secret';

  late final DetectionController _text = DetectionController(
    scan: (t) => widget.state.gateway.findings(t),
    actionFor: (t) => widget.state.gateway.policy.actionFor(t),
    text: widget.state.scannerText.isNotEmpty ? widget.state.scannerText : _sample,
  );

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String _hint(String v) {
    if (v.length <= 6) return '•' * v.length;
    return '${v.substring(0, 3)}${'•' * (v.length - 5).clamp(3, 12)}${v.substring(v.length - 2)}';
  }

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final policy = widget.state.gateway.policy;
    final findings = _text.findings;
    final report = MaskReport();
    final masked = Masker(policy, Vault()).maskText(_text.text, report);
    final active = findings.where((f) => policy.actionFor(f.type) != PolicyAction.allow).toList();

    return KitPage(
      heading: PageHeading(
        title: 'Scanner',
        subtitle: 'How Secure Code finds credentials and personal data before anything leaves this computer.',
        actions: [
          KitButton(label: 'Example', icon: Icons.auto_fix_high, variant: ButtonVariant.ghost, onPressed: () => _text.text = _sample),
          KitButton(label: 'Clear', icon: Icons.clear, variant: ButtonVariant.ghost, onPressed: () => _text.clear()),
        ],
      ),
      children: [
        Panel(
          title: 'Type or paste text',
          subtitle: 'Detection runs on every keystroke, in this app only. The same scan runs on every message, file and command output before it is sent.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _text,
                minLines: 5,
                maxLines: 14,
                style: TextStyle(fontSize: T.title, height: 1.6, color: p.ink),
                decoration: const InputDecoration(hintText: 'Paste a prompt, a log or some code…'),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 6,
                children: [
                  for (final a in [PolicyAction.mask, PolicyAction.redact, PolicyAction.block])
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: actionColors(p, a).$1,
                            border: Border(bottom: BorderSide(color: actionColors(p, a).$2, width: 2)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${a.label}: ${a.description}',
                          style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                        ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        Panel(
          title: 'Findings',
          subtitle: active.isEmpty ? 'Nothing sensitive found.' : '${active.length} found. Every finding names the rule that caught it.',
          trailing: report.blocked
              ? const StatusChip(icon: Icons.block, label: 'Would be blocked', tone: Tone.danger)
              : active.isEmpty
              ? const StatusChip(icon: Icons.check, label: 'Clean', tone: Tone.success)
              : const StatusChip(icon: Icons.lock_outline, label: 'Protected', tone: Tone.accent),
          child: active.isEmpty
              ? const EmptyState(icon: Icons.verified_outlined, text: 'Nothing would be masked in this text.')
              : Column(
                  children: [
                    for (final f in active)
                      Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: p.line)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 130,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: StatusChip(label: f.type, tone: actionTone(policy.actionFor(f.type))),
                              ),
                            ),
                            SizedBox(
                              width: 200,
                              child: Text(
                                _hint(f.value),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.monoStyle(context, size: T.small, color: p.inkMuted),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                f.rule,
                                style: TextStyle(fontSize: T.body, color: p.ink),
                              ),
                            ),
                            const SizedBox(width: 12),
                            StatusChip(
                              icon: switch (policy.actionFor(f.type)) {
                                PolicyAction.block => Icons.block,
                                PolicyAction.redact => Icons.remove_circle_outline,
                                _ => Icons.lock_outline,
                              },
                              label: policy.actionFor(f.type).label,
                              tone: actionTone(policy.actionFor(f.type)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        Panel(
          title: 'What leaves this computer',
          subtitle: report.blocked
              ? 'Nothing: this text contains a type your policy blocks.'
              : 'Placeholders are restored to the real values in the answer; the mapping stays in memory on this computer.',
          child: EqualRow(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'You typed',
                    style: TextStyle(fontSize: T.small, fontWeight: T.semibold, color: p.inkMuted),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(T.rInput),
                      border: Border.all(color: p.line),
                    ),
                    child: HighlightedText(
                      text: _text.text,
                      findings: findings,
                      actionFor: policy.actionFor,
                      style: AppTheme.monoStyle(context, size: T.small),
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The AI provider receives',
                    style: TextStyle(fontSize: T.small, fontWeight: T.semibold, color: p.inkMuted),
                  ),
                  const SizedBox(height: 6),
                  report.blocked
                      ? const Callout(icon: Icons.block, tone: Tone.danger, text: 'Nothing is sent. The request is refused and logged.')
                      : CodeBox(masked, maxHeight: null),
                ],
              ),
            ],
          ),
        ),
        const Panel(
          title: 'How scanning works',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HowStep(
                n: 1,
                title: 'Everything is scanned before it is sent',
                text: 'Your messages, and with the API key engine also the files the agent reads and command output.',
              ),
              _HowStep(
                n: 2,
                title: 'Format rules with checksums',
                text: 'Cards must pass Luhn, IBANs mod-97; e-mails, phones (+998…), passports, private IPs have fixed formats.',
              ),
              _HowStep(
                n: 3,
                title: 'Credentials',
                text: 'Known key prefixes (sk-ant-, AKIA, ghp_…), JWTs, PEM keys, passwords in connection URLs and after password/parol/пароль, random-looking strings. Code references such as os.environ["DB_PASSWORD"] are ignored so code is not broken.',
              ),
              _HowStep(
                n: 4,
                title: 'Names and organisation data',
                text:
                    'Names after context words (Customer, Mijoz, Клиент…), your internal domains and confidential keywords from Settings.',
              ),
              _HowStep(
                n: 5,
                title: 'Policy decides',
                text: 'Mask (reversible placeholder), redact (removed), block (nothing sent) or allow, per type, in Settings → Policy.',
              ),
              _HowStep(
                n: 6,
                title: 'Audit',
                text: 'Each request is logged with the types found and the action taken, never the values, in a tamper-evident hash chain.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HowStep extends StatelessWidget {
  final int n;
  final String title;
  final String text;
  const _HowStep({required this.n, required this.title, required this.text});
  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.accentSoft, shape: BoxShape.circle),
            child: Text(
              '$n',
              style: TextStyle(fontSize: T.small, fontWeight: T.bold, color: p.accent),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: T.body, fontWeight: T.bold, color: p.ink),
                ),
                Text(
                  text,
                  style: TextStyle(fontSize: T.body, color: p.inkSubtle),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
