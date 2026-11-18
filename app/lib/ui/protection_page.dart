import 'package:flutter/material.dart';

import '../app_state.dart';
import '../gateway/detectors.dart';
import 'kit.dart';

class ProtectionPage extends StatelessWidget {
  final AppState state;
  const ProtectionPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final events = state.gateway.audit.events;
    final totals = <String, int>{};
    for (final e in events) {
      e.counts.forEach((k, v) => totals[k] = (totals[k] ?? 0) + v);
    }
    final blocked = events.where((e) => e.blocked).length;
    final protectedCount = totals.values.fold(0, (a, b) => a + b);
    final sorted = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final previews = state.gateway.previews.take(10).toList();

    return KitPage(
      heading: const PageHeading(title: 'Protection', subtitle: 'What was detected, and what the AI provider actually received.'),
      children: [
        EqualRow(
          children: [
            Stat(label: 'Model requests', value: '${events.length}', icon: Icons.swap_horiz),
            Stat(label: 'Values protected', value: '$protectedCount', icon: Icons.lock_outline, tone: Tone.success),
            Stat(label: 'Requests blocked', value: '$blocked', icon: Icons.block, tone: blocked > 0 ? Tone.danger : Tone.neutral),
            Stat(label: 'Masked this run (memory only)', value: '${state.gateway.vault.size}', icon: Icons.memory, tone: Tone.neutral),
          ],
        ),
        Panel(
          title: 'Detected by type',
          subtitle: 'All time, from the audit log',
          child: sorted.isEmpty
              ? const EmptyState(icon: Icons.shield_outlined, text: 'Nothing detected yet.')
              : Column(
                  children: [
                    for (final e in sorted) MeterRow(label: e.key, value: e.value, max: sorted.first.value, tooltip: entityTypes[e.key]),
                  ],
                ),
        ),
        Panel(
          title: 'What the AI provider received',
          subtitle: 'Latest messages and tool outputs with findings. Kept in memory only and cleared when the app quits.',
          child: previews.isEmpty
              ? const EmptyState(icon: Icons.compare_arrows, text: 'No masked requests yet.')
              : Column(
                  children: [
                    for (final p in previews)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                StatusChip(icon: Icons.schedule, label: TimeOfDay.fromDateTime(p.time).format(context)),
                                for (final c in p.counts.entries) StatusChip(label: '${c.key} ×${c.value}', tone: Tone.accent),
                              ],
                            ),
                            const SizedBox(height: 8),
                            EqualRow(
                              children: [
                                CodeBox(p.original, title: 'On this computer', maxHeight: 220),
                                CodeBox(p.masked, title: 'Sent to provider', maxHeight: 220),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
