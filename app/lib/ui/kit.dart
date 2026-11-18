/// Secure Code UI kit: the shared, configurable widgets every screen uses.
/// Mirrors the MIIT kit vocabulary (PageHeading, Panel, Stat, StatusChip,
/// Button variants) and reads all colours/sizes from [Pmi] / [T] tokens.
library;

import 'package:flutter/material.dart';

import 'theme.dart';

export 'theme.dart';

// ─── Status ──────────────────────────────────────────────────────────────────

enum Tone { neutral, accent, success, warning, danger }

extension ToneColors on Tone {
  /// (background, foreground) for soft surfaces.
  (Color, Color) soft(Pmi p) => switch (this) {
    Tone.accent => (p.accentSoft, p.accent),
    Tone.success => (p.successSoft, p.onSuccessSoft),
    Tone.warning => (p.warningSoft, p.onWarningSoft),
    Tone.danger => (p.dangerSoft, p.onDangerSoft),
    Tone.neutral => (p.canvas, p.inkMuted),
  };

  Color solid(Pmi p) => switch (this) {
    Tone.accent => p.accent,
    Tone.success => p.success,
    Tone.warning => p.warning,
    Tone.danger => p.danger,
    Tone.neutral => p.inkSubtle,
  };
}

/// Pill-shaped status label. Labels are never clickable; an icon keeps the
/// meaning readable without colour.
class StatusChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Tone tone;
  final String? tooltip;
  const StatusChip({super.key, required this.label, this.icon, this.tone = Tone.neutral, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.soft(Pmi.of(context));
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              style: TextStyle(fontSize: T.small, fontWeight: T.semibold, color: fg),
            ),
          ),
        ],
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip!, child: chip);
  }
}

/// Inline soft-coloured message (info / warning / error) with optional action.
class Callout extends StatelessWidget {
  final String text;
  final IconData icon;
  final Tone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry margin;
  final BorderRadius? radius;
  const Callout({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.tone = Tone.accent,
    this.actionLabel,
    this.onAction,
    this.margin = EdgeInsets.zero,
    this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = tone.soft(Pmi.of(context));
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(color: bg, borderRadius: radius ?? BorderRadius.circular(T.rPanel)),
      child: Row(
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: T.body, fontWeight: T.semibold, color: fg),
            ),
          ),
          if (actionLabel != null) TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

// ─── Layout ──────────────────────────────────────────────────────────────────

/// Page title block: one heading per screen, optional subtitle and actions.
class PageHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const PageHeading({super.key, required this.title, this.subtitle, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.headlineMedium),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: T.body, color: p.inkSubtle),
                  ),
                ],
              ],
            ),
          ),
          for (final a in actions) Padding(padding: const EdgeInsets.only(left: 8), child: a),
        ],
      ),
    );
  }
}

/// Scrollable page scaffold: heading + sections with standard spacing.
class KitPage extends StatelessWidget {
  final PageHeading heading;
  final List<Widget> children;
  const KitPage({super.key, required this.heading, required this.children});

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(32, 32, 32, 48),
    children: [
      heading,
      for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 16), children[i]],
    ],
  );
}

/// Flat white panel with hairline border. [title] renders a PanelTitle first.
class Panel extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final bool raised;
  const Panel({
    super.key,
    this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
    this.raised = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(T.rPanel),
        border: Border.all(color: borderColor ?? p.line, width: borderColor == null ? 1 : 1.5),
        boxShadow: raised ? p.shadow2 : p.shadow1,
      ),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[PanelTitle(title: title!, subtitle: subtitle, trailing: trailing), const SizedBox(height: 12)],
          child,
        ],
      ),
    );
  }
}

class PanelTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final IconData? icon;
  const PanelTitle({super.key, required this.title, this.subtitle, this.trailing, this.icon});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Row(
      children: [
        if (icon != null) ...[Icon(icon, size: 18, color: p.accent), const SizedBox(width: 8)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(fontSize: T.title, fontWeight: T.bold, color: p.heading),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                ),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Horizontal row of equal-width children (stat bands, card rows).
class EqualRow extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const EqualRow({super.key, required this.children, this.gap = 12});
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: gap), Expanded(child: children[i])],
    ],
  );
}

/// Key figure with label and icon.
class Stat extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Tone tone;
  const Stat({super.key, required this.label, required this.value, required this.icon, this.tone = Tone.accent});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final (bg, fg) = tone.soft(p);
    return Panel(
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(T.rButton)),
            child: Icon(icon, size: 20, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(fontSize: T.page, fontWeight: T.bold, color: p.heading, height: 1.2),
                ),
                Text(
                  label,
                  style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Labelled horizontal bar (counts per type, usage).
class MeterRow extends StatelessWidget {
  final String label;
  final int value;
  final int max;
  final String? tooltip;
  const MeterRow({super.key, required this.label, required this.value, required this.max, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Tooltip(
              message: tooltip ?? '',
              child: Text(
                label,
                style: TextStyle(fontSize: T.body, fontWeight: T.semibold, color: p.ink),
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(value: max == 0 ? 0 : value / max, minHeight: 8),
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              '$value',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: T.body, color: p.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Actions ─────────────────────────────────────────────────────────────────

enum ButtonVariant { primary, secondary, ghost, danger }

/// One button API for the whole app (40px, 10px radius, focus ring from theme).
class KitButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final ButtonVariant variant;
  final bool busy;
  const KitButton({super.key, required this.label, this.icon, this.onPressed, this.variant = ButtonVariant.secondary, this.busy = false});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final iconW = busy
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : (icon == null ? null : Icon(icon, size: 18));
    final text = Text(label);
    final onTap = busy ? null : onPressed;
    switch (variant) {
      case ButtonVariant.primary:
        return iconW == null ? FilledButton(onPressed: onTap, child: text) : FilledButton.icon(onPressed: onTap, icon: iconW, label: text);
      case ButtonVariant.danger:
        final style = FilledButton.styleFrom(backgroundColor: p.danger, foregroundColor: Colors.white);
        return iconW == null
            ? FilledButton(style: style, onPressed: onTap, child: text)
            : FilledButton.icon(style: style, onPressed: onTap, icon: iconW, label: text);
      case ButtonVariant.secondary:
        return iconW == null
            ? OutlinedButton(onPressed: onTap, child: text)
            : OutlinedButton.icon(onPressed: onTap, icon: iconW, label: text);
      case ButtonVariant.ghost:
        return iconW == null ? TextButton(onPressed: onTap, child: text) : TextButton.icon(onPressed: onTap, icon: iconW, label: text);
    }
  }
}

/// Square icon action (send, stop, close...).
class KitIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool filled;
  final double size;
  const KitIconButton({super.key, required this.icon, required this.tooltip, this.onPressed, this.filled = false, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final enabled = onPressed != null;
    final bg = filled ? (enabled ? p.accent : p.line) : Colors.transparent;
    final fg = filled ? (enabled ? p.onAccent : p.inkSubtle) : (enabled ? p.inkMuted : p.lineStrong);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(T.rButton),
        child: InkWell(
          borderRadius: BorderRadius.circular(T.rButton),
          hoverColor: filled ? null : p.canvas,
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: size * .55, color: fg),
          ),
        ),
      ),
    );
  }
}

/// Compact control chip: icon + label, optionally highlighted (composer pickers).
class ChipButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? tooltip;
  final VoidCallback? onTap;
  final bool highlight;
  final bool showChevron;
  const ChipButton({
    super.key,
    required this.icon,
    required this.label,
    this.tooltip,
    this.onTap,
    this.highlight = false,
    this.showChevron = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final fg = highlight ? p.accent : p.inkMuted;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: T.body, fontWeight: T.semibold, color: fg),
            ),
          ),
          if (showChevron) Icon(Icons.expand_more, size: 16, color: p.inkSubtle),
        ],
      ),
    );
    final w = onTap == null
        ? Container(
            decoration: BoxDecoration(color: highlight ? p.accentSoft : null, borderRadius: BorderRadius.circular(T.rInput)),
            child: content,
          )
        : Material(
            color: highlight ? p.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(T.rInput),
            child: InkWell(borderRadius: BorderRadius.circular(T.rInput), hoverColor: p.canvas, onTap: onTap, child: content),
          );
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}

/// ChipButton that opens a single-choice menu.
class ChipMenu<V> extends StatelessWidget {
  final IconData icon;
  final String label;
  final V value;
  final Map<V, String> options;
  final ValueChanged<V> onSelected;
  const ChipMenu({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return PopupMenuButton<V>(
      tooltip: '',
      initialValue: value,
      onSelected: onSelected,
      position: PopupMenuPosition.over,
      // Wide enough for the longest option; text wraps instead of overflowing.
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
      itemBuilder: (_) => [
        for (final e in options.entries)
          PopupMenuItem(
            value: e.key,
            height: T.control,
            child: Row(
              children: [
                SizedBox(width: 20, child: e.key == value ? Icon(Icons.check, size: 16, color: p.accent) : null),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    e.value,
                    style: TextStyle(fontSize: T.body, color: p.ink),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: IgnorePointer(
        child: ChipButton(icon: icon, label: label, showChevron: true),
      ),
    );
  }
}

/// Large selectable tile (suggestions, quick actions).
class ActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const ActionTile({super.key, required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(T.rPanel),
        side: BorderSide(color: p.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(T.rPanel),
        hoverColor: p.accentSoft,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 18, color: p.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: T.body, fontWeight: T.semibold, color: p.ink),
                ),
              ),
              Icon(Icons.north_east, size: 14, color: p.inkSubtle),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sidebar / navigation row with selection state.
class NavRow extends StatelessWidget {
  final IconData? icon;
  final String label;
  final String? sublabel;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;
  const NavRow({super.key, this.icon, required this.label, this.sublabel, this.selected = false, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final fg = selected ? p.accent : p.inkMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? p.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(T.rButton),
        child: InkWell(
          borderRadius: BorderRadius.circular(T.rButton),
          hoverColor: p.canvas,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: T.control),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                children: [
                  if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 10)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: T.body,
                            fontWeight: selected ? T.bold : T.semibold,
                            color: selected ? p.accent : p.ink,
                          ),
                        ),
                        if (sublabel != null)
                          Text(
                            sublabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: T.caption, color: p.inkSubtle),
                          ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Content ─────────────────────────────────────────────────────────────────

/// Click-to-expand row with rotating chevron.
class Expandable extends StatefulWidget {
  final Widget header;
  final Widget body;
  final bool initiallyOpen;
  const Expandable({super.key, required this.header, required this.body, this.initiallyOpen = false});
  @override
  State<Expandable> createState() => _ExpandableState();
}

class _ExpandableState extends State<Expandable> {
  late bool _open = widget.initiallyOpen;
  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(T.rInput),
            hoverColor: p.surface,
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              child: Row(
                children: [
                  Expanded(child: widget.header),
                  AnimatedRotation(
                    turns: _open ? .5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(Icons.expand_more, size: 18, color: p.inkSubtle),
                  ),
                ],
              ),
            ),
          ),
          if (_open) Padding(padding: const EdgeInsets.fromLTRB(30, 2, 0, 10), child: widget.body),
        ],
      ),
    );
  }
}

/// Monospace block for code, commands, logs and masked previews.
class CodeBox extends StatelessWidget {
  final String text;
  final String? title;
  final double? maxHeight;
  final Color? color;
  final Color? background;
  final int? maxLines;
  const CodeBox(this.text, {super.key, this.title, this.maxHeight = 360, this.color, this.background, this.maxLines});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final body = Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: AppTheme.monoStyle(context, size: T.small, color: color),
    );
    return Container(
      width: double.infinity,
      constraints: maxHeight == null ? null : BoxConstraints(maxHeight: maxHeight!),
      decoration: BoxDecoration(
        color: background ?? p.surfaceMuted,
        borderRadius: BorderRadius.circular(T.rInput),
        border: Border.all(color: p.line),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(
                title!,
                style: TextStyle(fontSize: T.caption, fontWeight: T.semibold, color: p.inkSubtle),
              ),
              const SizedBox(height: 6),
            ],
            body,
          ],
        ),
      ),
    );
  }
}

/// Unified diff-style view of a replacement.
class DiffBox extends StatelessWidget {
  final String before;
  final String after;
  const DiffBox({super.key, required this.before, required this.after});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final mono = AppTheme.monoStyle(context, size: T.small);
    Widget lines(String text, String sign, Color bg, Color fg) => Container(
      width: double.infinity,
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Text(text.split('\n').map((l) => '$sign $l').join('\n'), style: mono.copyWith(color: fg)),
    );
    return Container(
      constraints: const BoxConstraints(maxHeight: 360),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(T.rInput),
        border: Border.all(color: p.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [lines(before, '−', p.dangerSoft, p.onDangerSoft), lines(after, '+', p.successSoft, p.onSuccessSoft)],
        ),
      ),
    );
  }
}

/// Empty / placeholder state inside a panel.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState({super.key, required this.icon, required this.text});
  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(icon, size: 28, color: p.lineStrong),
          const SizedBox(height: 8),
          Text(
            text,
            style: TextStyle(fontSize: T.body, color: p.inkSubtle),
          ),
        ],
      ),
    );
  }
}

// ─── Forms ───────────────────────────────────────────────────────────────────

/// Label above a control, with optional help text.
class FormRow extends StatelessWidget {
  final String label;
  final String? help;
  final Widget child;
  const FormRow({super.key, required this.label, this.help, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: T.small, fontWeight: T.semibold, color: p.inkMuted),
        ),
        const SizedBox(height: 6),
        child,
        if (help != null) ...[
          const SizedBox(height: 4),
          Text(
            help!,
            style: TextStyle(fontSize: T.small, color: p.inkSubtle),
          ),
        ],
      ],
    );
  }
}

class KitTextField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final bool obscure;
  final int maxLines;
  final Widget? suffix;
  final bool mono;
  const KitTextField({
    super.key,
    required this.controller,
    this.hint,
    this.obscure = false,
    this.maxLines = 1,
    this.suffix,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    obscureText: obscure,
    maxLines: obscure ? 1 : maxLines,
    style: mono ? AppTheme.monoStyle(context, size: T.body) : TextStyle(fontSize: T.body, color: Pmi.of(context).ink),
    decoration: InputDecoration(hintText: hint, suffixIcon: suffix),
  );
}

class KitSelect<V> extends StatelessWidget {
  final V value;
  final Map<V, String> options;
  final ValueChanged<V> onChanged;
  const KitSelect({super.key, required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<V>(
    initialValue: value,
    isExpanded: true,
    borderRadius: BorderRadius.circular(T.rPanel),
    style: TextStyle(fontSize: T.body, color: Pmi.of(context).ink, fontFamily: 'Poppins'),
    items: [for (final e in options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );
}

/// Single-choice segmented control.
class KitSegmented<V> extends StatelessWidget {
  final V value;
  final Map<V, String> options;
  final Map<V, String> tooltips;
  final ValueChanged<V> onChanged;
  const KitSegmented({super.key, required this.value, required this.options, this.tooltips = const {}, required this.onChanged});

  @override
  Widget build(BuildContext context) => SegmentedButton<V>(
    showSelectedIcon: false,
    segments: [for (final e in options.entries) ButtonSegment(value: e.key, label: Text(e.value), tooltip: tooltips[e.key])],
    selected: {value},
    onSelectionChanged: (s) => onChanged(s.first),
  );
}
