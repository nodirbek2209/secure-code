import 'package:flutter/material.dart';

import '../app_state.dart';

class AuditPage extends StatefulWidget {
  final AppState state;
  const AuditPage({super.key, required this.state});
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  String? _verify;

  Future<void> _check() async {
    final broken = await widget.state.gateway.audit.verify();
    setState(() => _verify = broken < 0
        ? 'Chain intact: no record has been modified or deleted.'
        : 'TAMPERING DETECTED at record #${broken + 1}.');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final events = widget.state.gateway.audit.events.reversed.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        child: Row(children: [
          Text('Audit log', style: tt.headlineSmall),
          const Spacer(),
          FilledButton.tonalIcon(onPressed: _check, icon: const Icon(Icons.verified_user_outlined), label: const Text('Verify hash chain')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(
          'Hash-chained (SHA-256) and append-only. Stores who, when, which types were found and what was done, never the values. '
          'File: ${widget.state.gateway.audit.file.path}',
          style: tt.bodySmall?.copyWith(color: cs.outline),
        ),
      ),
      if (_verify != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(_verify!, style: TextStyle(color: _verify!.startsWith('TAMPER') ? cs.error : Colors.green, fontWeight: FontWeight.w600)),
        ),
      const SizedBox(height: 8),
      Expanded(
        child: events.isEmpty
            ? Center(child: Text('No requests yet.', style: TextStyle(color: cs.outline)))
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: DataTable(
                  headingTextStyle: tt.labelMedium,
                  columns: const [
                    DataColumn(label: Text('Time')),
                    DataColumn(label: Text('User')),
                    DataColumn(label: Text('Model')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Findings → action')),
                    DataColumn(label: Text('Hash')),
                  ],
                  rows: [
                    for (final e in events.take(500))
                      DataRow(color: e.blocked ? WidgetStatePropertyAll(cs.errorContainer) : null, cells: [
                        DataCell(Text(e.time.toLocal().toString().substring(0, 19))),
                        DataCell(Text(e.user)),
                        DataCell(Text(e.model)),
                        DataCell(Text(e.blocked ? 'BLOCKED' : '${e.status}')),
                        DataCell(Text(e.counts.isEmpty
                            ? '—'
                            : e.counts.entries.map((c) => '${c.key}×${c.value} → ${e.actions[c.key]}').join(', '))),
                        DataCell(Text(e.hash.substring(0, 12), style: const TextStyle(fontFamily: 'monospace'))),
                      ]),
                  ],
                ),
              ),
      ),
    ]);
  }
}
