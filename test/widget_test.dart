import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/app.dart';
import 'package:harvis_mobile/protocol/simulator_transport.dart';
import 'package:harvis_mobile/services/platform_services.dart';
import 'package:harvis_mobile/state/controller.dart';
import 'package:harvis_mobile/state/profiles.dart';
import 'package:harvis_mobile/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<HarvController> testController(SimulatorTransport sim) async {
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final c = HarvController.test(settings: settings, services: NoopServices(), transport: sim);
  await c.init();
  return c;
}

void main() {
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
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('New session'), findsWidgets);
    await tester.tap(find.text('Wire OpenCode transport + mobile shell'));
    await tester.pump(const Duration(milliseconds: 500));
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
