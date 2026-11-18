import 'package:flutter/material.dart';

import 'app_state.dart';
import 'ui/audit_page.dart';
import 'ui/chat_page.dart';
import 'ui/protection_page.dart';
import 'ui/scanner_page.dart';
import 'ui/settings_page.dart';
import 'ui/sidebar.dart';
import 'ui/theme.dart';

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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => MaterialApp(
      title: 'Secure Code',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(Brightness.light),
      darkTheme: AppTheme.build(Brightness.dark),
      themeMode: switch (state.settings.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      home: Shell(state: state),
    ),
  );
}

class Shell extends StatelessWidget {
  final AppState state;
  const Shell({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        Widget page;
        switch (state.page) {
          case 'scanner':
            page = _Framed(child: ScannerPage(state: state));
          case 'protection':
            page = _Framed(child: ProtectionPage(state: state));
          case 'audit':
            page = _Framed(child: AuditPage(state: state));
          case 'settings':
            page = _Framed(child: SettingsPage(state: state));
          default:
            page = ChatPage(key: ValueKey(state.current.id), state: state);
        }
        return Scaffold(
          body: Row(
            children: [
              Sidebar(state: state),
              Expanded(child: page),
            ],
          ),
        );
      },
    );
  }
}

class _Framed extends StatelessWidget {
  final Widget child;
  const _Framed({required this.child});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1120), child: child),
  );
}
