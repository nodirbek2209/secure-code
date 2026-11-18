import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/audit_page.dart';
import 'ui/chat_page.dart';
import 'ui/protection_page.dart';
import 'ui/settings_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.init();
  runApp(SecureCodeApp(state: state));
}

class SecureCodeApp extends StatelessWidget {
  final AppState state;
  const SecureCodeApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E), brightness: b),
          useMaterial3: true,
          visualDensity: VisualDensity.compact,
        );
    return MaterialApp(
      title: 'Secure Code',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: Shell(state: state),
    );
  }
}

class Shell extends StatefulWidget {
  final AppState state;
  const Shell({super.key, required this.state});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _page = 0;

  @override
  void initState() {
    super.initState();
    if (!widget.state.ready) _page = 3;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final pages = [
          ChatPage(state: s, openSettings: () => setState(() => _page = 3)),
          ProtectionPage(state: s),
          AuditPage(state: s),
          SettingsPage(state: s),
        ];
        return Scaffold(
          body: Row(children: [
            NavigationRail(
              selectedIndex: _page,
              onDestinationSelected: (i) => setState(() => _page = i),
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 16),
                child: Column(children: [
                  Icon(Icons.shield_outlined, color: cs.primary, size: 30),
                  const SizedBox(height: 4),
                  Text('Secure Code', style: Theme.of(context).textTheme.labelSmall),
                ]),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Tooltip(
                      message: 'Protection active (in-app, no server)\n${s.gateway.vault.size} values masked this session',
                      child: const Icon(Icons.circle, size: 12, color: Colors.green),
                    ),
                  ),
                ),
              ),
              destinations: const [
                NavigationRailDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: Text('Chat')),
                NavigationRailDestination(icon: Icon(Icons.security_outlined), selectedIcon: Icon(Icons.security), label: Text('Protection')),
                NavigationRailDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: Text('Audit')),
                NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: Text('Settings')),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: pages[_page]),
          ]),
        );
      },
    );
  }
}
