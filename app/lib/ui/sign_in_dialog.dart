import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/claude_code_service.dart';
import 'kit.dart';

/// Sign in to Claude Code with a Claude subscription: opens Anthropic's sign-in
/// page in Chrome, then hands the code the user pastes to the official CLI.
class SignInDialog extends StatefulWidget {
  final ClaudeCodeService service;
  const SignInDialog({super.key, required this.service});

  static Future<bool?> show(BuildContext context, ClaudeCodeService service) => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => SignInDialog(service: service),
  );

  @override
  State<SignInDialog> createState() => _SignInDialogState();
}

enum _Step { starting, waitingForCode, verifying, done, failed }

class _SignInDialogState extends State<SignInDialog> {
  ClaudeLogin? _login;
  String? _url;
  String? _error;
  _Step _step = _Step.starting;
  final _code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final login = _login = await widget.service.startLogin();
      final url = await login.url.timeout(const Duration(seconds: 30));
      setState(() {
        _url = url;
        _step = _Step.waitingForCode;
      });
      await ClaudeCodeService.openInChrome(url);
      final exit = await login.exitCode;
      final status = await widget.service.refresh();
      if (!mounted) return;
      setState(() {
        if (exit == 0 && status.loggedIn) {
          _step = _Step.done;
        } else {
          _step = _Step.failed;
          _error = _lastLine(login.log.toString()) ?? 'Sign-in did not complete.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _step = _Step.failed;
        _error = '$e'.replaceFirst('Bad state: ', '');
      });
    }
  }

  String? _lastLine(String log) {
    final lines = log.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('Paste code')).toList();
    return lines.isEmpty ? null : lines.last;
  }

  void _submit() {
    final code = _code.text.trim();
    if (code.isEmpty || _login == null) return;
    _login!.submitCode(code);
    setState(() => _step = _Step.verifying);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null) {
      _code.text = data!.text!.trim();
      _submit();
    }
  }

  @override
  void dispose() {
    if (_step != _Step.done) _login?.cancel();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    Widget stepRow(int n, String text, {bool active = false, bool done = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: done ? p.successSoft : (active ? p.accentSoft : p.canvas), shape: BoxShape.circle),
            child: done
                ? Icon(Icons.check, size: 14, color: p.onSuccessSoft)
                : Text(
                    '$n',
                    style: TextStyle(fontSize: T.small, fontWeight: T.bold, color: active ? p.accent : p.inkSubtle),
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: T.body, color: active || done ? p.ink : p.inkSubtle),
            ),
          ),
        ],
      ),
    );

    final waiting = _step == _Step.waitingForCode;
    return AlertDialog(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.rCard)),
      title: Row(
        children: [
          Icon(Icons.login, color: p.accent),
          const SizedBox(width: 10),
          Text(
            'Sign in with Claude',
            style: TextStyle(fontSize: T.heading, fontWeight: T.bold, color: p.heading),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stepRow(1, 'Chrome opens Anthropic\'s sign-in page.', active: _step == _Step.starting, done: _step.index > 0),
            stepRow(
              2,
              'Sign in with your Claude account and approve access. The page then shows a code: copy it.',
              active: waiting,
              done: _step.index > 1,
            ),
            stepRow(
              3,
              'Paste the code below. Claude Code stores the login; this app never keeps it.',
              active: waiting || _step == _Step.verifying,
              done: _step == _Step.done,
            ),
            const SizedBox(height: 16),
            if (_step == _Step.starting) const LinearProgressIndicator(),
            if (waiting || _step == _Step.verifying) ...[
              KitTextField(controller: _code, hint: 'Paste the code from the browser', mono: true),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  KitButton(label: 'Paste & continue', icon: Icons.content_paste, onPressed: waiting ? _paste : null),
                  KitButton(
                    label: 'Open Chrome again',
                    icon: Icons.open_in_new,
                    variant: ButtonVariant.ghost,
                    onPressed: _url == null ? null : () => ClaudeCodeService.openInChrome(_url!),
                  ),
                ],
              ),
            ],
            if (_step == _Step.verifying) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
            if (_step == _Step.done)
              const Callout(icon: Icons.check_circle_outline, tone: Tone.success, text: 'Signed in. Claude Code is ready to use.'),
            if (_step == _Step.failed) Callout(icon: Icons.error_outline, tone: Tone.danger, text: _error ?? 'Sign-in failed.'),
          ],
        ),
      ),
      actions: [
        if (_step != _Step.done) KitButton(label: 'Cancel', variant: ButtonVariant.ghost, onPressed: () => Navigator.pop(context, false)),
        if (waiting) KitButton(label: 'Continue', variant: ButtonVariant.primary, onPressed: _submit),
        if (_step == _Step.failed)
          KitButton(
            label: 'Try again',
            variant: ButtonVariant.primary,
            onPressed: () {
              setState(() {
                _step = _Step.starting;
                _error = null;
                _code.clear();
              });
              _start();
            },
          ),
        if (_step == _Step.done) KitButton(label: 'Done', variant: ButtonVariant.primary, onPressed: () => Navigator.pop(context, true)),
      ],
    );
  }
}
