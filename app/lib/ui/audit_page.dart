import 'package:flutter/material.dart';

import '../app_state.dart';
import 'kit.dart';

class AuditPage extends StatefulWidget {
  final AppState state;
  const AuditPage({super.key, required this.state});
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  int? _broken; // null = not checked, -1 = intact
  bool _checking = false;

  Future<void> _verify() async {
    setState(() => _checking = true);
    final b = await widget.state.gateway.audit.verify();
    setState(() {
      _broken = b;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final audit = widget.state.gateway.audit;
    final events = audit.events.reversed.take(500).toList();

    return KitPage(
      heading: PageHeading(
        title: 'Audit log',
        subtitle: 'Append-only and SHA-256 hash-chained. Records who, when, what types were found and the action taken, never the values.',
        actions: [KitButton(label: 'Verify hash chain', icon: Icons.verified_user_outlined, busy: _checking, onPressed: _verify)],
      ),
      children: [
        if (_broken != null)
          _broken! < 0
              ? const Callout(
                  icon: Icons.verified_outlined,
                  tone: Tone.success,
                  text: 'Chain intact: no record has been modified or deleted.',
                )
              : Callout(icon: Icons.gpp_bad_outlined, tone: Tone.danger, text: 'Tampering detected at record #${_broken! + 1}.'),
        Panel(
          title: 'Requests',
          subtitle: audit.file.path,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: events.isEmpty
              ? const EmptyState(icon: Icons.receipt_long_outlined, text: 'No requests yet.')
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columnSpacing: 24,
                    headingRowHeight: T.control,
                    dataRowMinHeight: T.control,
                    columns: const [
                      DataColumn(label: Text('Time')),
                      DataColumn(label: Text('User')),
                      DataColumn(label: Text('Model')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Findings → action')),
                      DataColumn(label: Text('Hash')),
                    ],
                    rows: [
                      for (final e in events)
                        DataRow(
                          cells: [
                            DataCell(Text(e.time.toLocal().toString().substring(0, 19))),
                            DataCell(Text(e.user)),
                            DataCell(Text(e.model)),
                            DataCell(
                              e.blocked
                                  ? const StatusChip(icon: Icons.block, label: 'Blocked', tone: Tone.danger)
                                  : e.status == 200
                                  ? const StatusChip(icon: Icons.check, label: 'Sent', tone: Tone.success)
                                  : StatusChip(icon: Icons.error_outline, label: 'Error ${e.status}', tone: Tone.warning),
                            ),
                            DataCell(
                              e.counts.isEmpty
                                  ? Text('—', style: TextStyle(color: p.inkSubtle))
                                  : Wrap(
                                      spacing: 4,
                                      runSpacing: 4,
                                      children: [
                                        for (final c in e.counts.entries)
                                          StatusChip(label: '${c.key}×${c.value} → ${e.actions[c.key]}', tone: Tone.accent),
                                      ],
                                    ),
                            ),
                            DataCell(
                              Text(
                                e.hash.substring(0, 12),
                                style: AppTheme.monoStyle(context, size: T.small, color: p.inkMuted),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
