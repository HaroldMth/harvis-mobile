import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/app.dart';
import 'package:harvis_mobile/core/theme.dart';
import 'package:harvis_mobile/protocol/models.dart';
import 'package:harvis_mobile/protocol/simulator_transport.dart';
import 'package:harvis_mobile/protocol/transport.dart';
import 'package:harvis_mobile/services/platform_services.dart';
import 'package:harvis_mobile/state/controller.dart';
import 'package:harvis_mobile/state/profiles.dart';
import 'package:harvis_mobile/state/settings.dart';
import 'package:harvis_mobile/ui/builtin_keyboard.dart';
import 'package:harvis_mobile/ui/terminal.dart';
import 'package:harvis_mobile/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<HarvController> testController(SimulatorTransport sim) async {
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final c = HarvController.test(settings: settings, services: NoopServices(), transport: sim);
  await c.init();
  return c;
}

void main() {
  regressionTests();

  testWidgets('pairing screen shows hero, fields and sandbox option', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    final c = HarvController(settings: settings, profileStore: MemoryProfileStore(), services: NoopServices());
    await c.init();
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Pair this device'), findsOneWidget);
    expect(find.text('Connect'), findsWidgets);
    expect(find.text('Try the offline Sandbox'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('protocol mismatch shows error state with retry', (tester) async {
    final sim = SimulatorTransport(fault: SimFault.protocolMismatch);
    final c = await testController(sim);
    expect(c.phase, ConnectionPhase.protocolMismatch);
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Protocol mismatch'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Pair another desktop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('revoked auth shows access revoked state', (tester) async {
    final sim = SimulatorTransport(fault: SimFault.revoked);
    final c = await testController(sim);
    expect(c.phase, ConnectionPhase.revoked);
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Access revoked'), findsOneWidget);
    expect(find.text('Pair again'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('sandbox chat shell opens sessions, sends prompt and streams reply', (tester) async {
    final sim = SimulatorTransport();
    final c = await testController(sim);
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('HARVIS on your desktop, in your pocket.'), findsOneWidget);
    // Open the drawer and pick the first session.
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    expect(find.text('New'), findsWidgets);
    await tester.tap(find.descendant(of: find.byType(Drawer), matching: find.text('Wire OpenCode transport + mobile shell')));
    await tester.pumpAndSettle();
    expect(c.activeSessionId, 'ses_sim_home');
    // Send a prompt from the composer.
    final field = find.byType(TextField).last;
    await tester.enterText(field, 'hello from widget test');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.sendStatus[c.activeSessionId], 'delivered');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
    final msgs = c.messagesFor(c.activeSessionId!);
    expect(msgs.any((m) => m.type == 'user' && m.text.contains('hello from widget test')), isTrue);
    expect(msgs.any((m) => m.type == 'assistant' && m.plainText.contains('Here is what I found')), isTrue);
    // Scroll the transcript to the newest message and verify it rendered.
    await tester.drag(find.byType(ListView).first, const Offset(0, -1600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Here is what I found', skipOffstage: false), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('permission prompt shows approval card and resolves', (tester) async {
    final sim = SimulatorTransport();
    final c = await testController(sim);
    await c.openSession('ses_sim_home');
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));
    await c.sendPrompt('please check permission', sessionId: 'ses_sim_home');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('bash permission'), findsOneWidget);
    expect(find.text('Allow once'), findsOneWidget);
    await tester.tap(find.text('Allow once'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.permissions, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });
}


class _Boom extends StatelessWidget {
  final bool throwError;
  const _Boom({required this.throwError});
  @override
  Widget build(BuildContext context) {
    if (throwError) throw StateError('boom');
    return const Text('recovered');
  }
}

class FlakyFilesSimulator extends SimulatorTransport {
  int calls = 0;
  @override
  Future<List<FsEntry>> listFs(String path, {String? directory}) async {
    calls++;
    if (calls == 1) throw TransportException.network('temporary failure');
    return super.listFs(path, directory: directory);
  }
}

void regressionTests() {
  testWidgets('recoverable build error renders without inherited deps and unmounts cleanly', (tester) async {
    final prev = ErrorWidget.builder;
    ErrorWidget.builder = (details) => RecoverableBuildError(details: details);
    await tester.pumpWidget(const MaterialApp(home: _Boom(throwError: true)));
    await tester.pump();
    expect(find.textContaining('This section could not be drawn'), findsOneWidget);
    expect(tester.takeException(), isNotNull);
    await tester.pumpWidget(const MaterialApp(home: _Boom(throwError: false)));
    await tester.pump();
    expect(find.text('recovered'), findsOneWidget);
    expect(tester.takeException(), isNull);
    ErrorWidget.builder = prev;
  });

  testWidgets('new terminal sheet fits while the keyboard is open', (tester) async {
    tester.view.physicalSize = const Size(720, 1640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final sim = SimulatorTransport();
    final c = await testController(sim);
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Terminal'));
    await tester.pump(const Duration(milliseconds: 600));
    tester.view.viewInsets = const FakeViewPadding(bottom: 650);
    await tester.pump();
    await tester.tap(find.byTooltip('New terminal'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Start terminal'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('files tab retries a failed listing once', (tester) async {
    final sim = FlakyFilesSimulator();
    final c = await testController(sim);
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Files'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(sim.calls, 1);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 300));
    expect(sim.calls, greaterThanOrEqualTo(2));
    expect(find.text('README.md'), findsWidgets);
    expect(find.text('Cannot list files'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('sheets and rename dialog keep controllers alive during exit animation', (tester) async {
    tester.view.physicalSize = const Size(720, 1640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    final sim = SimulatorTransport();
    final c = await testController(sim);
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 200));

    // Quick prompt sheet: focus TextField, simulate IME closing on pop.
    await tester.tap(find.textContaining('Quick prompt'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'hello sheet');
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pump(const Duration(milliseconds: 50));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Rename session dialog via session options -> Rename, pin, archive, delete -> Rename.
    await tester.tap(find.byTooltip('Session actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename, pin, archive, delete…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'Renamed title');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 50));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('drawer shows Home button, TTS toggle works, model/agent switchers apply, and assistant output shows icon bar', (tester) async {
    final sim = SimulatorTransport();
    final c = await testController(sim);
    await c.openSession('ses_sim_home');
    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 300));

    // Drawer button opens sessions drawer with Home action.
    await tester.tap(find.byIcon(Icons.menu_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('HARVIS on your desktop, in your pocket.'), findsOneWidget);

    // Return to session from Continue where you left off.
    await tester.tap(find.text('Wire OpenCode transport + mobile shell').last);
    await tester.pumpAndSettle();

    // Chat header TTS toggle works without leaving Chat.
    expect(c.settings.autoPlayTts, isFalse);
    await tester.tap(find.byIcon(Icons.volume_off_rounded));
    await tester.pump(const Duration(milliseconds: 150));
    expect(c.settings.autoPlayTts, isTrue);

    // Icon action bar exists under model reply.
    expect(find.byTooltip('Regenerate'), findsWidgets);
    expect(find.byTooltip('Copy'), findsWidgets);
    expect(find.byTooltip('Share'), findsWidgets);

    // Agent terminal button jumps to Terminal read-only tab.
    await tester.tap(find.byTooltip('Agent Terminal'));
    await tester.pumpAndSettle();
    expect(find.text('AGENT · READ-ONLY'), findsOneWidget);

    // Desktop tab shows inline companion pairing card.
    await tester.tap(find.text('Desktop'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Connect Desktop Companion'), findsOneWidget);

    // Settings tab switches to built-in keyboard mode cleanly.
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.scrollUntilVisible(find.text('Default terminal shell'), 250, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Built-in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Built-in'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(c.settings.useBuiltinKeyboard, isTrue);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('MarkdownBlock detects ASCII box-drawing diagrams into scrollable blocks', (tester) async {
    const ascii = 'Header\n┌──────────┬──────────┐\n│ Col A    │ Col B    │\n└──────────┴──────────┘\nFooter';
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MarkdownBlock(ascii)))));
    expect(find.text('ascii'), findsOneWidget);
    expect(find.byTooltip('Wrap lines'), findsOneWidget);
  });

  testWidgets('BuiltinKeyboard types, shifts, switches pages, undoes and hides', (tester) async {
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);
    var hidden = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: HarvisTheme.build(HarvisThemeId.harvisDark),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: BuiltinKeyboard(controller: ctrl, onHide: () => hidden = true),
          ),
        ),
      ),
    );
    await tester.tap(find.text('h'));
    await tester.pump();
    await tester.tap(find.text('i'));
    await tester.pump();
    expect(ctrl.text, 'hi');

    await tester.tap(find.byIcon(Icons.undo));
    await tester.pump();
    expect(ctrl.text, 'h');

    await tester.tap(find.text('?123'));
    await tester.pump();
    await tester.tap(find.text('@'));
    await tester.pump();
    expect(ctrl.text, 'h@');

    await tester.tap(find.byIcon(Icons.emoji_emotions_outlined));
    await tester.pump();
    await tester.tap(find.text('🚀'));
    await tester.pump();
    expect(ctrl.text, 'h@🚀');

    await tester.tap(find.byIcon(Icons.keyboard_hide_outlined));
    await tester.pump();
    expect(hidden, isTrue);
  });

  testWidgets('ElevenLabs v3 TTS preserves [audio tags], defaults to rrIua2BxiuHg5SA4dAwK, and opens Audio Tags sheet', (tester) async {
    expect(
      DeviceServices.cleanForElevenLabs('**Bold** [whispers] check [this link](https://x.test) ```dart\ncode\n``` [sighs]'),
      'Bold [whispers] check this link code block. [sighs]',
    );
    expect(
      DeviceServices.stripAudioTags('[calm] Hello Harold... [whispering, fearful] look out.'),
      'Hello Harold... look out.',
    );

    final sim = SimulatorTransport();
    final c = await testController(sim);
    expect(c.settings.ttsEngine, 'elevenlabs');
    expect(c.settings.elevenLabsVoiceId, 'rrIua2BxiuHg5SA4dAwK');
    expect(c.settings.elevenLabsModelId, 'eleven_v3');

    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 250));

    await tester.scrollUntilVisible(find.text('v3 Audio Tags'), 250, scrollable: find.byType(Scrollable).last);
    expect(find.text('ElevenLabs API (eleven_v3)'), findsOneWidget);
    expect(find.text('rrIua2BxiuHg5SA4dAwK'), findsWidgets);

    await c.setElevenLabsApiKey('el_test_key_123');
    await tester.pump();
    expect(find.text('Direct API key active'), findsOneWidget);

    await tester.ensureVisible(find.text('v3 Audio Tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('v3 Audio Tags'));
    await tester.pumpAndSettle();
    expect(find.text('ElevenLabs eleven_v3 Audio Tags'), findsOneWidget);
    expect(find.text('[excited]'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('[whispering, fearful]'), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('[whispering, fearful]'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('MarkdownBlock hides ElevenLabs [audio tags] in UI while preserving code, links, checkboxes, and indices', (tester) async {
    const raw = '[calm] Hey Harold, [soft chuckle] check `arr[0]` and [OpenAI](https://example.com).\n'
        '- [x] Keep task boxes and arr[12] intact\n'
        '```dart\nfinal msg = "[whispers] inside code";\n```';
    final stripped = MarkdownBlock.stripAudioTagsForDisplay(raw);
    expect(stripped, contains('Hey Harold, check `arr[0]` and [OpenAI](https://example.com).'));
    expect(stripped, contains('- [x] Keep task boxes and arr[12] intact'));
    expect(stripped, contains('final msg = "[whispers] inside code";'));
    expect(stripped, isNot(contains('[calm]')));
    expect(stripped, isNot(contains('[soft chuckle]')));

    await tester.pumpWidget(
      MaterialApp(
        theme: HarvisTheme.build(HarvisThemeId.harvisDark),
        home: const Scaffold(body: SingleChildScrollView(child: MarkdownBlock(raw))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Hey Harold, check'), findsOneWidget);
    expect(find.textContaining('[whispers] inside code'), findsOneWidget);
    expect(find.textContaining('[calm]'), findsNothing);
    expect(find.textContaining('[soft chuckle]'), findsNothing);
  });

  testWidgets('TerminalPage closes read-only agent terminal tab cleanly', (tester) async {
    final sim = SimulatorTransport();
    final c = await testController(sim);
    final sid = c.sessions.first.id;
    c.openAgentTerminal(sid);

    await tester.pumpWidget(
      AppScope(
        controller: c,
        child: MaterialApp(
          theme: HarvisTheme.build(HarvisThemeId.harvisDark),
          home: const TerminalPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('AGENT · READ-ONLY'), findsOneWidget);
    expect(find.byTooltip('Close agent log'), findsOneWidget);

    await tester.tap(find.byTooltip('Close agent log'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(c.agentTerminalFor(sid), isNull);
    expect(find.text('AGENT · READ-ONLY'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });
}
