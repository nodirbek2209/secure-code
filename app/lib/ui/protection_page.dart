import 'package:flutter/material.dart';

import '../app_state.dart';
import '../gateway/detectors.dart';

class ProtectionPage extends StatelessWidget {
  final AppState state;
  const ProtectionPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final events = state.gateway.audit.events;
    final totals = <String, int>{};
    for (final e in events) {
      e.counts.forEach((k, v) => totals[k] = (totals[k] ?? 0) + v);
    }
    final blocked = events.where((e) => e.blocked).length;
    final protectedItems = totals.values.fold(0, (a, b) => a + b);
    final sorted = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final maxV = sorted.isEmpty ? 1 : sorted.first.value;

    Widget stat(String label, String value, IconData icon) => Expanded(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Icon(icon, color: cs.primary),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(value, style: tt.headlineSmall),
                  Text(label, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ]),
            ),
          ),
        );

    return ListView(padding: const EdgeInsets.all(24), children: [
      Text('Protection', style: tt.headlineSmall),
      const SizedBox(height: 12),
      Row(children: [
        stat('Model requests', '${events.length}', Icons.swap_horiz),
        stat('Sensitive values protected', '$protectedItems', Icons.lock_outline),
        stat('Requests blocked', '$blocked', Icons.block),
        stat('Masked this run (memory only)', '${state.gateway.vault.size}', Icons.memory),
      ]),
      const SizedBox(height: 24),
      Text('Detected by type', style: tt.titleMedium),
      const SizedBox(height: 8),
      if (sorted.isEmpty) Text('Nothing detected yet.', style: TextStyle(color: cs.outline)),
      for (final e in sorted)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 130, child: Tooltip(message: entityTypes[e.key] ?? '', child: Text(e.key))),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: e.value / maxV, minHeight: 14),
              ),
            ),
            SizedBox(width: 60, child: Text('  ${e.value}')),
          ]),
        ),
      const SizedBox(height: 24),
      Text('What the AI provider actually received', style: tt.titleMedium),
      Text('Latest messages with findings (kept in memory only, cleared when the app quits).',
          style: tt.bodySmall?.copyWith(color: cs.outline)),
      const SizedBox(height: 8),
      if (state.gateway.previews.isEmpty) Text('No masked requests yet.', style: TextStyle(color: cs.outline)),
      for (final p in state.gateway.previews.take(10))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${TimeOfDay.fromDateTime(p.time).format(context)} · ${p.counts.entries.map((e) => '${e.key}×${e.value}').join(', ')}',
                  style: tt.labelSmall),
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _Pane(title: 'On this computer', text: p.original, color: cs.secondaryContainer)),
                const SizedBox(width: 8),
                Expanded(child: _Pane(title: 'Sent to provider', text: p.masked, color: cs.primaryContainer)),
              ]),
            ]),
          ),
        ),
    ]);
  }
}

class _Pane extends StatelessWidget {
  final String title, text;
  final Color color;
  const _Pane({required this.title, required this.text, required this.color});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
                child: SelectableText(text, style: const TextStyle(fontFamily: 'monospace', fontSize: 12))),
          ),
        ]),
      );
}
