// Clicks through the real UI with a fake engine (no network, no subscription use).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_code/agent/agent.dart';
import 'package:secure_code/app_state.dart';
import 'package:secure_code/gateway/masker.dart';
import 'package:secure_code/main.dart';
import 'package:secure_code/ui/detection_highlight.dart';

class FakeEngine implements Engine {
  final AppState app;
  final void Function(AgentEvent) emit;
  final sent = <String>[];
  Completer<void>? gate;
  bool cancelled = false;
  @override
  String model = 'claude-opus-5-5';
  @override
  String effort = 'high';

  FakeEngine(this.app, this.emit);

  @override
  Future<void> run(String userText) async {
    // Same protection path as the real engines.
    final masked = app.gateway.protectText(userText, MaskReport());
    sent.add(masked);
    emit(TextUpdate('a${sent.length}', 'Echo: ${app.gateway.restoreText(masked)}'));
    if (gate != null) await gate!.future;
  }

  @override
  void cancel() {
    cancelled = true;
    if (gate != null && !gate!.isCompleted) gate!.complete();
  }

  @override
  void reset() {}
}

void main() {
  late Directory dir;
  late AppState s;
  late FakeEngine engine;

  Future<void> boot(WidgetTester tester, {bool configured = true}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    dir = Directory.systemTemp.createTempSync('flows');
    s = AppState();
    await tester.runAsync(() => s.init(dir: dir));
    s.settings
      ..engine = 'api'
      ..apiKey = configured ? 'sk-ant-test' : ''
      ..workDir = '';
    s.engineFactory = (session, emit) => engine = FakeEngine(s, emit);
    s.go('chat');
    await tester.pumpWidget(SecureCodeApp(state: s));
    await tester.pumpAndSettle();
  }

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> typeAndSend(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Send (Enter) · Shift+Enter for a new line'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('send works without choosing a folder (no file chooser)', (tester) async {
    await boot(tester);
    await typeAndSend(tester, 'khiii');
    expect(engine.sent, ['khiii']);
    expect(find.text('Echo: khiii'), findsOneWidget);
    expect(s.workDirFor(s.current), s.scratchDir);
    expect(Directory(s.scratchDir).existsSync(), isTrue);
    expect(find.text('No project'), findsOneWidget);
  });

  testWidgets('typed credentials are highlighted live and masked before sending', (tester) async {
    await boot(tester);
    await tester.enterText(find.byType(TextField).first, 'Customer Ali Karimov, card 4111 1111 1111 1111');
    await tester.pump();
    final controller = tester.widget<TextField>(find.byType(TextField).first).controller! as DetectionController;
    expect(controller.findings.map((f) => f.type), ['PERSON', 'CARD']);
    expect(find.text('Will be masked before sending'), findsOneWidget);
    expect(find.text('CARD'), findsOneWidget);
    expect(find.text('PERSON'), findsOneWidget);

    await typeAndSend(tester, 'Customer Ali Karimov, card 4111 1111 1111 1111');
    expect(engine.sent.single, 'Customer [PERSON_1], card [CARD_1]');
    expect(find.text('Echo: Customer Ali Karimov, card 4111 1111 1111 1111'), findsOneWidget);
    expect(find.text('2 values masked before sending'), findsOneWidget);
  });

  testWidgets('"See how" opens the Scanner with the rule behind each finding', (tester) async {
    await boot(tester);
    await tester.enterText(find.byType(TextField).first, 'pay with 4111 1111 1111 1111');
    await tester.pump();
    await tester.tap(find.text('See how'));
    await tester.pumpAndSettle();
    expect(find.text('Scanner'), findsWidgets);
    expect(find.text('13–19 digits that pass the Luhn checksum'), findsOneWidget);
    expect(find.text('The AI provider receives'), findsOneWidget);
    expect(find.textContaining('[CARD_1]'), findsOneWidget);
  });

  testWidgets('Scanner example shows every rule and ignores code references', (tester) async {
    await boot(tester);
    await tester.tap(find.text('Scanner'));
    await tester.pumpAndSettle();
    for (final rule in [
      'known provider key prefix (sk-ant-, sk-, AKIA, ghp_, xox…, AIza, sk_live_, glpat-)',
      'password inside a connection URL (scheme://user:password@host)',
      'IBAN format that passes the mod-97 checksum',
      'international number: + and 10–15 digits',
    ]) {
      expect(find.text(rule), findsOneWidget, reason: rule);
    }
    expect(find.textContaining('os.environ["DB_PASSWORD"]'), findsWidgets); // shown, not flagged
    expect(tester.takeException(), isNull);
  });

  testWidgets('Send explains missing setup instead of doing nothing', (tester) async {
    await boot(tester, configured: false);
    await tester.enterText(find.byType(TextField).first, 'hello');
    await tester.pump();
    await tester.tap(find.byTooltip('Send (Enter) · Shift+Enter for a new line'));
    await tester.pumpAndSettle();
    expect(find.text('Add your Anthropic API key first.'), findsOneWidget);
    await tester.tap(find.text('Open settings').last);
    await tester.pumpAndSettle();
    expect(s.page, 'settings');
  });

  testWidgets('Stop cancels a running turn', (tester) async {
    await boot(tester);
    s.engineFactory = (session, emit) => engine = FakeEngine(s, emit)..gate = Completer();
    await tester.enterText(find.byType(TextField).first, 'long task');
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Send (Enter) · Shift+Enter for a new line'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    expect(s.busy, isTrue);
    await tester.tap(find.byTooltip('Stop'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(engine.cancelled, isTrue);
    expect(s.busy, isFalse);
  });

  testWidgets('sessions: new, switch and close', (tester) async {
    await boot(tester);
    await typeAndSend(tester, 'first chat');
    final first = s.current;
    await tester.tap(find.text('New session'));
    await tester.pumpAndSettle();
    expect(identical(s.current, first), isFalse);
    expect(s.items, isEmpty);
    await tester.tap(find.text('first chat').first);
    await tester.pumpAndSettle();
    expect(identical(s.current, first), isTrue);
    expect(find.text('Echo: first chat'), findsOneWidget);
  });

  testWidgets('approval panel buttons answer the request', (tester) async {
    await boot(tester);
    final req = PendingApproval('bash', {'command': 'git push'});
    s.current.pendingApproval = req;
    s.current.items.add(ChatItem('user', 'push it'));
    s.go('chat');
    await tester.pumpAndSettle();
    expect(find.text('Allow this command?'), findsOneWidget);
    await tester.tap(find.text('Allow once'));
    await tester.pumpAndSettle();
    expect(await req.completer.future, isTrue);
    expect(find.text('Allow this command?'), findsNothing);
  });

  testWidgets('model and approval menus change settings', (tester) async {
    await boot(tester);
    await tester.tap(find.text('Opus 5.5'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Claude Sonnet 5.5').last);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(s.settings.model, 'claude-sonnet-5-5');
    expect(find.text('Sonnet 5.5'), findsOneWidget);

    await tester.tap(find.text('Auto-accept edits'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Ask before edits and commands').last);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(s.settings.permissionMode, 'ask');
  });

  testWidgets('theme toggle cycles system → light → dark', (tester) async {
    await boot(tester);
    s.settings.themeMode = 'system';
    for (final expected in ['light', 'dark', 'system']) {
      await tester.runAsync(() async {
        await tester.tap(
          find.byTooltip(switch (s.settings.themeMode) {
            'light' => 'Light theme',
            'dark' => 'Dark theme',
            _ => 'System theme',
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(s.settings.themeMode, expected);
    }
  });

  testWidgets('settings: API key saves; engine switch shows Claude Code panel', (tester) async {
    await boot(tester, configured: false);
    s.go('settings');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'sk-ant-…'), 'sk-ant-new-key');
    await tester.runAsync(() async {
      await tester.tap(find.text('Save'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(s.settings.apiKey, 'sk-ant-new-key');
    expect(find.text('Settings saved'), findsOneWidget);

    await tester.tap(find.text('Claude Code subscription'));
    await tester.pumpAndSettle();
    expect(find.text('Claude Code configuration'), findsOneWidget);
    expect(find.text('Command the service will run'), findsOneWidget);
  });

  testWidgets('every page renders without errors', (tester) async {
    await boot(tester);
    for (final page in ['Scanner', 'Protection', 'Audit log', 'Settings']) {
      await tester.tap(find.text(page).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: page);
    }
  });
}
