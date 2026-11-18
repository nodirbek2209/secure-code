import 'package:flutter/material.dart';

import '../app_state.dart';
import 'kit.dart';

class Sidebar extends StatelessWidget {
  final AppState state;
  const Sidebar({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    return Container(
      width: 272,
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(right: BorderSide(color: p.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Image.asset('assets/brand/miit-logo.png', width: 32, height: 32, filterQuality: FilterQuality.medium),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Secure Code',
                        style: TextStyle(fontSize: T.section, fontWeight: T.bold, color: p.heading, height: 1.2),
                      ),
                      Text(
                        'MIIT · AI security gateway',
                        style: TextStyle(fontSize: T.caption, color: p.inkSubtle, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: KitButton(label: 'New session', icon: Icons.add, variant: ButtonVariant.primary, onPressed: state.newSession),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 16, 6),
            child: Text(
              'Sessions',
              style: TextStyle(fontSize: T.caption, fontWeight: T.semibold, color: p.inkSubtle, letterSpacing: .3),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [for (final s in state.sessions) _SessionTile(state: state, session: s)],
            ),
          ),
          Divider(color: p.line),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: NavRow(
              icon: Icons.document_scanner_outlined,
              label: 'Scanner',
              selected: state.page == 'scanner',
              onTap: () {
                state.scannerText = '';
                state.go('scanner');
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: NavRow(
              icon: Icons.verified_user_outlined,
              label: 'Protection',
              selected: state.page == 'protection',
              onTap: () => state.go('protection'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: NavRow(
              icon: Icons.receipt_long_outlined,
              label: 'Audit log',
              selected: state.page == 'audit',
              onTap: () => state.go('audit'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: NavRow(icon: Icons.tune, label: 'Settings', selected: state.page == 'settings', onTap: () => state.go('settings')),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 12),
            child: Row(
              children: [
                Icon(Icons.lock, size: 14, color: p.success),
                const SizedBox(width: 6),
                Expanded(
                  child: Tooltip(
                    message: 'All protection runs inside this app.\nNo server, no open ports.',
                    child: Text(
                      'Protected · ${state.gateway.vault.size} masked',
                      style: TextStyle(fontSize: T.small, color: p.inkSubtle),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: switch (state.settings.themeMode) {
                    'light' => 'Light theme',
                    'dark' => 'Dark theme',
                    _ => 'System theme',
                  },
                  onPressed: state.cycleTheme,
                  icon: Icon(
                    switch (state.settings.themeMode) {
                      'light' => Icons.light_mode_outlined,
                      'dark' => Icons.dark_mode_outlined,
                      _ => Icons.brightness_auto_outlined,
                    },
                    size: 18,
                    color: p.inkSubtle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionTile extends StatefulWidget {
  final AppState state;
  final Session session;
  const _SessionTile({required this.state, required this.session});
  @override
  State<_SessionTile> createState() => _SessionTileState();
}

class _SessionTileState extends State<_SessionTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = Pmi.of(context);
    final s = widget.session;
    final selected = identical(widget.state.current, s) && widget.state.page == 'chat';
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: NavRow(
        label: s.title,
        sublabel: s.workDir.isEmpty ? null : s.folderName,
        selected: selected,
        onTap: () => widget.state.select(s),
        trailing: s.busy
            ? Padding(
                padding: const EdgeInsets.all(6),
                child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: p.accent)),
              )
            : s.pendingApproval != null
            ? Tooltip(
                message: 'Waiting for your approval',
                child: Icon(Icons.front_hand_outlined, size: 14, color: p.warning),
              )
            : _hover
            ? KitIconButton(icon: Icons.close, tooltip: 'Close session', size: 26, onPressed: () => widget.state.deleteSession(s))
            : null,
      ),
    );
  }
}
