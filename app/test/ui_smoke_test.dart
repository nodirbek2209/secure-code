// Renders every screen (light + dark) to catch layout errors.
// With SCREENSHOTS=1 and --update-goldens it also writes PNGs to test/screens/
// using the real kit fonts, for visual review:
//   SCREENSHOTS=1 flutter test test/ui_smoke_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_code/app_state.dart';
import 'package:secure_code/main.dart';

Future<void> _loadFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      loader.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
    }
    await loader.load();
  }

  await family('Poppins', [
    for (final w in [400, 500, 600, 700]) 'assets/fonts/Poppins-$w.ttf',
  ]);
  await family('Montserrat', [
    for (final w in [400, 500, 600, 700]) 'assets/fonts/Montserrat-$w.ttf',
  ]);
  final root = Platform.environment['FLUTTER_ROOT'] ?? '${Platform.environment['HOME']}/development/flutter';
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await family('MaterialIcons', [icons.path]);
}

void main() {
  final shots = Platform.environment['SCREENSHOTS'] == '1';

  setUpAll(() async {
    if (shots) await _loadFonts();
  });

  Future<AppState> makeState(Directory dir, {required String theme}) async {
    final s = AppState();
    await s.init(dir: dir);
    s.settings
      ..apiKey = 'sk-ant-test'
      ..workDir = dir.path
      ..themeMode = theme;
    s.newSession();
    return s;
  }

  testWidgets('Send explains what is missing instead of doing nothing', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ui');
    final s = AppState();
    await tester.runAsync(() => s.init(dir: dir));
    s.settings.engine = 'api';
    s.settings.apiKey = '';
    s.go('chat');
    await tester.pumpWidget(SecureCodeApp(state: s));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'khiii');
    await tester.pump();
    final send = find.byTooltip('Send (Enter) · Shift+Enter for a new line');
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Add your Anthropic API key first.'), findsOneWidget);
    dir.deleteSync(recursive: true);
  });

  for (final theme in ['light', 'dark']) {
    testWidgets('all screens render ($theme)', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final dir = Directory.systemTemp.createTempSync('ui');
      final s = await tester.runAsync(() => makeState(dir, theme: theme)) as AppState;
      await tester.pumpWidget(SecureCodeApp(state: s));
      await tester.pumpAndSettle();
      if (shots) await expectLater(find.byType(Scaffold), matchesGoldenFile('screens/welcome_$theme.png'));
      await tester.enterText(
        find.byType(TextField).first,
        'Customer Ali Karimov (ali.karimov@bank.uz) pays with 4111 1111 1111 1111, password is Qwerty927&',
      );
      await tester.pumpAndSettle();
      if (shots) await expectLater(find.byType(Scaffold), matchesGoldenFile('screens/composer_highlight_$theme.png'));
      await tester.enterText(find.byType(TextField).first, '');
      await tester.pumpAndSettle();

      // A conversation with every item kind.
      final c = s.current
        ..title = 'Fix login error for a customer'
        ..cost = 0.0412;
      c.items.addAll([
        ChatItem(
          'user',
          'Customer Ali Karimov (ali.karimov@bank.uz) reports a login error. Find the cause and fix it.',
          detected: {'PERSON': 1, 'EMAIL': 1},
        ),
        ChatItem('thinking', 'Look at the auth module first.'),
        ChatItem('assistant', "I'll look at the authentication flow first."),
        ChatItem(
          'tool',
          '',
          toolName: 'grep',
          toolUseId: 't1',
          input: {'pattern': 'def login'},
          output: 'app/auth.py:12: def login(user, password):',
        ),
        ChatItem('tool', '', toolName: 'read_file', toolUseId: 't2', input: {'path': 'app/auth.py'}, output: '1  import os'),
        ChatItem(
          'tool',
          '',
          toolName: 'edit_file',
          toolUseId: 't3',
          input: {
            'path': 'app/auth.py',
            'old_string': 'if user.password == password:',
            'new_string': 'if verify(password, user.password_hash):',
          },
          output: 'Edited app/auth.py',
        ),
        ChatItem('tool', '', toolName: 'bash', toolUseId: 't4', input: {'command': 'pytest -q'}, output: '12 passed in 0.8s'),
        ChatItem(
          'assistant',
          'Fixed. The login compared **plain-text** passwords.\n\n- Switched to `verify()` with the stored hash\n- Added a regression test\n\n```python\nif verify(password, user.password_hash):\n    return session_for(user)\n```',
        ),
      ]);
      c.pendingApproval = PendingApproval('bash', {'command': 'git commit -am "Fix login password check"'});
      s.go('chat');
      await tester.pumpAndSettle();
      expect(find.text('Allow this command?'), findsOneWidget);
      if (shots) await expectLater(find.byType(Scaffold), matchesGoldenFile('screens/chat_$theme.png'));

      for (final page in ['scanner', 'protection', 'audit', 'settings']) {
        s.go(page);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (shots) await expectLater(find.byType(Scaffold), matchesGoldenFile('screens/${page}_$theme.png'));
      }
      // Claude Code subscription engine: status, sign-in and configuration panel.
      s.go('settings');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claude Code subscription'));
      await tester.pumpAndSettle();
      expect(find.text('Claude Code configuration'), findsOneWidget);
      expect(find.text('Command the service will run'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (shots) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -500));
        await tester.pumpAndSettle();
        await expectLater(find.byType(Scaffold), matchesGoldenFile('screens/claude_code_settings_$theme.png'));
      }
      c.pendingApproval = null;
      dir.deleteSync(recursive: true);
    });
  }
}
