import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/protocol/simulator_transport.dart';
import 'package:harvis_mobile/services/platform_services.dart';
import 'package:harvis_mobile/state/controller.dart';
import 'package:harvis_mobile/state/profiles.dart';
import 'package:harvis_mobile/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<HarvController> boot(SimulatorTransport sim, {NoopServices? svc}) async {
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final c = HarvController.test(settings: settings, services: svc ?? NoopServices(), transport: sim);
  await c.init();
  return c;
}

Future<void> until(bool Function() cond, {Duration timeout = const Duration(seconds: 6)}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) fail('Condition not met in $timeout');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

void main() {
  group('HarvController', () {
    test('boots on simulator, loads sessions and active messages', () async {
      final sim = SimulatorTransport();
      final c = await boot(sim);
      expect(c.phase, ConnectionPhase.ready);
      expect(c.isSandbox, isTrue);
      expect(c.sessions, isNotEmpty);
      expect(c.models, isNotEmpty);
      expect(c.agents, isNotEmpty);
      await c.openSession(c.sessions.first.id);
      expect(c.activeSessionId, isNotNull);
      expect(c.messagesFor(c.activeSessionId!).isNotEmpty, isTrue);
      expect(c.contextUsage, isNotNull);
      c.dispose();
      await sim.dispose();
    });

    test('recovers from a dropped event stream and runs catch-up', () async {
      final sim = SimulatorTransport(dropFirstEventStream: true);
      final c = await boot(sim);
      await until(() => c.eventConnected, timeout: const Duration(seconds: 5));
      expect(c.eventConnected, isTrue);
      expect(c.reconnectAttempt, 0);
      c.dispose();
      await sim.dispose();
    });

    test('new session + streaming prompt reaches delivered and completion', () async {
      final sim = SimulatorTransport();
      final c = await boot(sim);
      final s = await c.newSession(title: 'Controller test');
      expect(s, isNotNull);
      expect(c.activeSessionId, s!.id);
      await c.sendPrompt('hello world');
      expect(c.sendStatus[s.id], 'delivered');
      await until(() => c.runningSessions.contains(s.id));
      await until(() => !c.runningSessions.contains(s.id) && c.messagesFor(s.id).any((m) => m.type == 'assistant' && m.plainText.contains('Here is what I found')), timeout: const Duration(seconds: 8));
      final assistant = c.messagesFor(s.id).lastWhere((m) => m.type == 'assistant');
      expect(assistant.content.any((p) => p.type == 'tool' && p.name == 'bash'), isTrue);
      expect(c.notifications.any((n) => n.kind == 'complete'), isTrue);
      c.dispose();
      await sim.dispose();
    });

    test('permission event shows card, reply removes it', () async {
      final sim = SimulatorTransport();
      final c = await boot(sim);
      final s = await c.newSession(title: 'Perm');
      await c.sendPrompt('please check permission');
      await until(() => c.permissions.isNotEmpty);
      final req = c.permissions.single;
      expect(req.sessionID, s!.id);
      expect(c.pendingPermissionCountFor(s.id), 1);
      await c.replyPermission(req, 'once');
      expect(c.permissions, isEmpty);
      await until(() => !c.runningSessions.contains(s.id), timeout: const Duration(seconds: 6));
      expect(sim.resolutionLog.last, '${req.id}:once');
      c.dispose();
      await sim.dispose();
    });

    test('form event shows question, reply submits answers', () async {
      final sim = SimulatorTransport();
      final c = await boot(sim);
      final s = (await c.newSession(title: 'Form'))!;
      await c.sendPrompt('ask me a question');
      await until(() => c.forms.isNotEmpty);
      final form = c.forms.single;
      expect(form.fields.length, 2);
      await c.replyForm(form.id, {'q0': 'Custom device', 'q1': ['Analyze', 'Tests']});
      expect(c.forms, isEmpty);
      await until(() => !c.runningSessions.contains(s.id) && c.messagesFor(s.id).any((m) => m.plainText.contains('q1=[Analyze, Tests]')), timeout: const Duration(seconds: 6));
      c.dispose();
      await sim.dispose();
    });

    test('offline prompt queues and flushes on catch-up', () async {
      final sim = SimulatorTransport();
      final c = await boot(sim);
      final s = await c.newSession(title: 'Offline');
      sim.fault = SimFault.offline;
      await c.sendPrompt('queued while offline');
      expect(c.sendStatus[s!.id], 'queued');
      expect(c.settings.offlineOutbox[s.id], contains('queued while offline'));
      sim.fault = SimFault.none;
      await c.catchUpSync();
      await until(() => c.messagesFor(s.id).any((m) => m.type == 'user' && m.text.contains('queued while offline')), timeout: const Duration(seconds: 6));
      expect(c.settings.offlineOutbox[s.id] ?? const [], isEmpty);
      c.dispose();
      await sim.dispose();
    });

    test('drafts persist through settings', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await AppSettings.load();
      settings.setDraft('s1', 'half typed prompt');
      settings.setDraft('s2', 'second');
      expect(settings.draftFor('s1'), 'half typed prompt');
      settings.setDraft('s1', '');
      expect(settings.draftFor('s1'), '');
      expect(settings.draftFor('s2'), 'second');
    });

    test('pairing rejects invalid URLs without touching network', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = await AppSettings.load();
      final c = HarvController(settings: settings, profileStore: MemoryProfileStore(), services: NoopServices());
      await c.init();
      expect(c.phase, ConnectionPhase.unpaired);
      final r = await c.pair(url: 'not a url', code: '123456');
      expect(r.ok, isFalse);
      expect(r.errorTag, 'InvalidUrl');
      expect(c.phase, ConnectionPhase.unpaired);
      final r2 = await c.pair(url: 'http://127.0.0.1:18791', code: '');
      expect(r2.ok, isFalse);
      expect(r2.errorTag, 'PairingCodeRequired');
      final r3 = await c.pair(url: 'http://127.0.0.1:1', code: '123456');
      expect(r3.ok, isFalse);
      expect(r3.errorTag, 'Unreachable');
      c.dispose();
    });

    test('parses ELEVENLABS_API_KEY from ~/.tokens formats', () {
      const tokens = '''
# comment
export OTHER_KEY=123
ELEVENLABS_API_KEY="sk_test_quoted" # trailing comment
''';
      expect(DeviceServices.parseElevenLabsKeyFromTokens(tokens), 'sk_test_quoted');
      expect(
        DeviceServices.parseElevenLabsKeyFromTokens("export ELEVENLABS_API_KEY='sk_single'\n"),
        'sk_single',
      );
      expect(
        DeviceServices.parseElevenLabsKeyFromTokens('ELEVENLABS_API_KEY=sk_bare_123\n'),
        'sk_bare_123',
      );
    });

    test('syncs mobile ElevenLabs v3 audio-tag instruction on ElevenLabs mode and honors allowFallback: false', () async {
      final sim = SimulatorTransport();
      final svc = NoopServices()..simulateElevenFailure = true;
      SharedPreferences.setMockInitialValues({});
      final settings = await AppSettings.load();
      final c = HarvController.test(settings: settings, services: svc, transport: sim);
      await c.init();

      final s = await c.newSession(title: 'Voice check');
      await c.openSession(s!.id);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final entry = sim.instructionEntries[s.id]?['harvis.mobile.tts'];
      expect(entry, isA<String>());
      expect(entry as String, contains('[whispering, fearful]'));
      expect(entry, contains('[soft chuckle]'));

      // Missing key with allowFallback: false fails cleanly instead of speaking fallback TTS.
      final strictOk = await c.speakText('[calm] Hello', allowFallback: false);
      expect(strictOk, isFalse);
      expect(svc.spoken, isEmpty);
      expect(svc.lastTtsError, isNotNull);

      // Switching to Android removes the mobile ElevenLabs instruction entry.
      c.settings.setTtsEngine('android');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sim.instructionEntries[s.id]?.containsKey('harvis.mobile.tts'), isFalse);

      c.dispose();
      await sim.dispose();
    });

    test('chunkTextForElevenLabs splits long replies cleanly without cutting inside [audio tags]', () {
      const text = '[calm] First sentence is complete and clear. '
          '[thoughtful] Second sentence explains the root cause with enough words to stretch past the chunk boundary when repeated. '
          '[happy] Third sentence wraps everything up nicely.';
      final chunks = DeviceServices.chunkTextForElevenLabs(text, maxChars: 110);
      expect(chunks.length, greaterThan(1));
      for (final ch in chunks) {
        expect(ch.length, lessThanOrEqualTo(110));
        expect('['.allMatches(ch).length, ']'.allMatches(ch).length);
      }
      expect(chunks.join(' '), contains('[happy] Third sentence'));
    });

    test('agent terminal captures tool input and content output and closes cleanly', () async {
      final sim = SimulatorTransport();
      final c = await boot(sim);
      final s = await c.newSession(title: 'Term log test');
      c.openAgentTerminal(s!.id);
      expect(c.agentTerminalFor(s.id), isNotNull);

      await c.sendPrompt('edit a file please');
      await until(
        () => c.messagesFor(s.id).any((m) => m.type == 'assistant' && m.completed != null),
        timeout: const Duration(seconds: 6),
      );

      final entry = c.agentTerminalFor(s.id)!;
      final buf = StringBuffer();
      for (var i = 0; i < entry.terminal.lines.length; i++) {
        buf.writeln(entry.terminal.lines[i].getText());
      }
      final rendered = buf.toString();
      expect(rendered, contains('HARVIS Agent Output'));
      expect(rendered, contains('▶'));
      expect(rendered, contains('✓'));

      c.closeAgentTerminal(s.id);
      expect(c.agentTerminalFor(s.id), isNull);
      expect(c.agentTerminals, isEmpty);

      c.dispose();
      await sim.dispose();
    });
  });
}
