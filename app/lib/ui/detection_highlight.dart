import 'package:flutter/material.dart';

import '../gateway/detectors.dart';
import '../gateway/policy.dart';
import 'kit.dart';

/// Colours for a policy action: mask = accent, redact = warning, block = danger.
(Color, Color) actionColors(Pmi p, PolicyAction a) => switch (a) {
  PolicyAction.block => (p.dangerSoft, p.danger),
  PolicyAction.redact => (p.warningSoft, p.warning),
  PolicyAction.mask => (p.accentSoft, p.accent),
  PolicyAction.allow => (Colors.transparent, p.ink),
};

Tone actionTone(PolicyAction a) => switch (a) {
  PolicyAction.block => Tone.danger,
  PolicyAction.redact => Tone.warning,
  PolicyAction.mask => Tone.accent,
  PolicyAction.allow => Tone.neutral,
};

/// Splits [text] into spans with every finding highlighted by its policy action.
List<InlineSpan> detectionSpans(Pmi p, String text, List<Finding> findings, PolicyAction Function(String type) actionFor, TextStyle base) {
  final out = <InlineSpan>[];
  var last = 0;
  for (final f in findings) {
    if (f.start < last || f.end > text.length) continue;
    final action = actionFor(f.type);
    if (action == PolicyAction.allow) continue;
    if (f.start > last) out.add(TextSpan(text: text.substring(last, f.start), style: base));
    final (bg, fg) = actionColors(p, action);
    out.add(
      TextSpan(
        text: text.substring(f.start, f.end),
        style: base.copyWith(
          backgroundColor: bg,
          decoration: TextDecoration.underline,
          decorationColor: fg,
          decorationThickness: 2,
          decorationStyle: action == PolicyAction.block ? TextDecorationStyle.wavy : TextDecorationStyle.solid,
        ),
      ),
    );
    last = f.end;
  }
  if (last < text.length) out.add(TextSpan(text: text.substring(last), style: base));
  return out;
}

/// Text controller that highlights detected credentials and personal data
/// live while the user types (used by the composer and the Scanner).
class DetectionController extends TextEditingController {
  final List<Finding> Function(String text) scan;
  final PolicyAction Function(String type) actionFor;
  String _cachedFor = '';
  List<Finding> _cached = const [];

  DetectionController({required this.scan, required this.actionFor, super.text});

  List<Finding> get findings {
    if (text != _cachedFor) {
      _cachedFor = text;
      _cached = scan(text);
    }
    return _cached;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    // While an input method is composing (e.g. accents), keep the default rendering.
    if (withComposing && value.isComposingRangeValid) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final p = Theme.of(context).extension<Pmi>();
    if (p == null) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    return TextSpan(style: style, children: detectionSpans(p, text, findings, actionFor, style ?? const TextStyle()));
  }
}

/// Read-only highlighted text (Scanner, previews).
class HighlightedText extends StatelessWidget {
  final String text;
  final List<Finding> findings;
  final PolicyAction Function(String type) actionFor;
  final TextStyle? style;
  const HighlightedText({super.key, required this.text, required this.findings, required this.actionFor, this.style});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final base = style ?? TextStyle(fontSize: T.title, height: 1.6, color: p.ink);
    return SelectableText.rich(TextSpan(children: detectionSpans(p, text, findings, actionFor, base)));
  }
}
