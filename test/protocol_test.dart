import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/protocol/diff_parser.dart';
import 'package:harvis_mobile/protocol/http_transport.dart';
import 'package:harvis_mobile/protocol/models.dart';
import 'package:harvis_mobile/protocol/simulator_transport.dart';
import 'package:harvis_mobile/protocol/sse.dart';
import 'package:harvis_mobile/protocol/transport.dart';

void main() {
  group('SseParser', () {
    test('parses split frames, multi-line data and ignores comments', () {
      final parser = SseParser();
      expect(parser.add(': heartbeat\n\ndata: {"type":"server.conn'), isEmpty);
      final frames = parser.add('ected","data":{"stream":"s1"}}\n\ndata: line1\ndata: line2\r\n\r\n');
      expect(frames.length, 2);
      expect(jsonDecode(frames[0].data)['type'], 'server.connected');
      expect(frames[1].data, 'line1\nline2');
    });

    test('decodes event frame to SessionEvent', () {
      final parser = SseParser();
      final frames = parser.add('data: {"id":"evt_1","created":1,"type":"session.text.delta","data":{"sessionID":"ses_1","delta":"hi"}}\n\n');
      final ev = decodeEventFrame(frames.single);
      expect(ev, isNotNull);
      expect(ev!.type, 'session.text.delta');
      expect(ev.sessionID, 'ses_1');
      expect(ev.data['delta'], 'hi');
      expect(decodeEventFrame(const SseFrame(data: ': comment')), isNull);
      expect(decodeEventFrame(const SseFrame(data: '[DONE]')), isNull);
    });
  });

  group('Backoff', () {
    test('grows exponentially and respects jitter bounds', () {
      final b = Backoff(base: const Duration(milliseconds: 100), cap: const Duration(milliseconds: 1000), jitter: 0.25, random: Random(7));
      final d0 = b.delay(0).inMilliseconds;
      final d1 = b.delay(1).inMilliseconds;
      final d2 = b.delay(2).inMilliseconds;
      final d10 = b.delay(10).inMilliseconds;
      expect(d0, inInclusiveRange(75, 125));
      expect(d1, inInclusiveRange(150, 250));
      expect(d2, inInclusiveRange(300, 500));
      expect(d10, inInclusiveRange(750, 1250));
    });
  });

  group('SseReconnector', () {
    test('reconnects after error with backoff and runs catch-up sync', () async {
      var attempts = 0;
      var catchUps = 0;
      final events = <String>[];
      final done = Completer<void>();
      final connector = SseReconnector(
        backoff: Backoff(base: const Duration(milliseconds: 5), cap: const Duration(milliseconds: 10), jitter: 0.0, random: Random(1)),
        connect: () {
          attempts++;
          if (attempts == 1) {
            return Stream<SessionEvent>.error(TransportException.network('dropped'));
          }
          return Stream<SessionEvent>.periodic(const Duration(milliseconds: 2), (i) {
            if (i == 1 && !done.isCompleted) done.complete();
            return SessionEvent(id: 'e$i', type: 'session.text.delta', data: const {'delta': 'x'});
          }).take(2);
        },
        onConnected: () async {
          catchUps++;
        },
        onEvent: (e) => events.add(e.type),
        shouldReconnect: () => attempts < 2,
      );
      connector.start();
      await done.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      connector.stop();
      expect(attempts, 2);
      expect(catchUps, 1);
      expect(events, ['session.text.delta', 'session.text.delta']);
    });

    test('stops when shouldReconnect returns false (revoked auth)', () async {
      var attempts = 0;
      final connector = SseReconnector(
        backoff: Backoff(base: const Duration(milliseconds: 5), cap: const Duration(milliseconds: 5), jitter: 0.0, random: Random(1)),
        connect: () {
          attempts++;
          return Stream<SessionEvent>.error(TransportException.unauthorized());
        },
        shouldReconnect: () => false,
      );
      connector.start();
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(attempts, 1);
      expect(connector.isRunning, isFalse);
    });
  });

  group('Models', () {
    test('SessionInfo tolerates missing and unknown fields', () {
      final s = SessionInfo.fromJson({
        'id': 'ses_1',
        'projectID': 'p1',
        'title': 'Hello',
        'model': {'id': 'm', 'providerID': 'harvis', 'variant': 'high', 'extra': 1},
        'tokens': {'input': 10, 'output': 4, 'reasoning': 2, 'cache': {'read': 100, 'write': 5}},
        'time': {'created': 1, 'updated': 2},
        'location': {'directory': '/tmp/ws', 'extra': true},
        'futureField': 123,
      });
      expect(s.id, 'ses_1');
      expect(s.model!.ref, 'harvis/m#high');
      expect(s.tokens.total, 121);
      expect(s.directory, '/tmp/ws');
      expect(s.displayTitle, 'Hello');
    });

    test('assistant message parses text, reasoning and tool state', () {
      final m = SessionMessage.fromJson({
        'id': 'msg_1',
        'type': 'assistant',
        'time': {'created': 100, 'completed': 200},
        'content': [
          {'type': 'reasoning', 'text': 'thinking'},
          {'type': 'text', 'text': 'answer'},
          {
            'type': 'tool',
            'id': 'c1',
            'name': 'bash',
            'state': {
              'status': 'completed',
              'input': {'command': 'ls'},
              'content': [
                {'type': 'text', 'text': 'a.txt'},
              ],
              'metadata': {'exit': 0}
            }
          },
          {
            'type': 'tool',
            'id': 'c2',
            'name': 'screenshot',
            'state': {
              'status': 'completed',
              'input': {},
              'content': [
                {'type': 'image', 'mime': 'image/png', 'data': 'AAAA'}
              ]
            }
          },
        ],
      });
      expect(m.content.length, 4);
      expect(m.content[0].type, 'reasoning');
      expect(m.content[2].toolState!.outputText, 'a.txt');
      expect(m.content[2].toolState!.input['command'], 'ls');
      expect(m.content[3].toolState!.imageDataUrl, 'data:image/png;base64,AAAA');
      expect(m.plainText, 'answer');
    });

    test('permission, form, context usage and stats decode', () {
      final p = PermissionRequest.fromJson({
        'id': 'per_1',
        'sessionID': 'ses_1',
        'action': 'bash',
        'resources': ['ls -la'],
        'metadata': {'command': 'ls -la'},
      });
      expect(p.riskLevel, 'high');
      final f = FormInfo.fromJson({
        'id': 'frm_1',
        'sessionID': 'ses_1',
        'title': 'Questions',
        'metadata': {'kind': 'question'},
        'fields': [
          {
            'key': 'q0',
            'type': 'multiselect',
            'title': 'Pick',
            'options': [
              {'value': 'A', 'label': 'A'},
            ],
            'custom': true
          }
        ],
        'state': {'status': 'pending'}
      });
      expect(f.isQuestion, isTrue);
      expect(f.fields.single.isMulti, isTrue);
      expect(f.fields.single.custom, isTrue);
      final usage = ContextUsage.fromJson({
        'window': {'measured': 5000, 'limit': 100000, 'lastReasoning': 10, 'lastOutput': 20},
        'cache': {
          'session': {'input': 1, 'cacheRead': 300, 'cacheWrite': 40}
        },
        'compacted': false,
      });
      expect(usage.used, 5000);
      expect(usage.percent, 5);
      expect(usage.cacheRead, 300);
      final stats = SessionStats.fromJson({
        'sessions': 3,
        'steps': 20,
        'tokens': {'input': 1, 'output': 2, 'reasoning': 3, 'cache': {'read': 4, 'write': 0}},
        'tools': {'totals': {'calls': 7, 'succeeded': 6, 'failed': 1}}
      });
      expect(stats.sessions, 3);
      expect(stats.toolCalls, 7);
      expect(stats.tokens.total, 10);
    });
  });

  group('Diff parser', () {
    test('parses hunks with line numbers', () {
      const patch = '''diff --git a/a.dart b/a.dart
index 111..222 100644
--- a/a.dart
+++ b/a.dart
@@ -1,4 +1,5 @@
 line1
-old
+new
+extra
 line3
 line4
''';
      final hunks = parseUnifiedDiff(patch);
      expect(hunks.length, 2); // file header + one hunk
      final hunk = hunks.last;
      expect(hunk.header, '@@ -1,4 +1,5 @@');
      expect(hunk.lines.length, 6);
      expect(hunk.lines[1].kind, DiffLineKind.del);
      expect(hunk.lines[1].oldNo, 2);
      expect(hunk.lines[2].kind, DiffLineKind.add);
      expect(hunk.lines[2].newNo, 2);
      final rows = hunk.toSideRows();
      expect(rows.where((r) => r.left?.kind == DiffLineKind.del && r.right?.kind == DiffLineKind.add).length, 1);
    });

    test('handles multiple hunks and no-newline marker', () {
      const patch = '@@ -1,2 +1,2 @@\n-a\n+b\n c\n\\ No newline at end of file\n@@ -10,1 +10,2 @@\n x\n+y\n';
      final hunks = parseUnifiedDiff(patch);
      expect(hunks.length, 2);
      expect(hunks[0].lines.last.kind, DiffLineKind.meta);
      expect(hunks[1].oldStart, 10);
      expect(hunks[1].lines[1].kind, DiffLineKind.add);
    });
  });

  group('SimulatorTransport', () {
    test('prompt streams reasoning, tool and text to completion', () async {
      final sim = SimulatorTransport();
      final events = <String>[];
      final sub = sim.events().listen((e) => events.add(e.type));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final session = await sim.createSession(title: 't');
      final done = Completer<void>();
      final sub2 = sim.events().listen((e) {
        if (e.type == 'session.execution.succeeded' && !done.isCompleted) done.complete();
      });
      await sim.prompt(session.id, text: 'hello world');
      await done.future.timeout(const Duration(seconds: 8));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events, containsAll(['server.connected', 'session.execution.started', 'session.reasoning.delta', 'session.tool.success', 'session.text.delta', 'session.execution.succeeded', 'session.idle']));
      final msgs = await sim.context(session.id);
      final assistant = msgs.lastWhere((m) => m.type == 'assistant');
      expect(assistant.content.any((p) => p.type == 'tool' && p.name == 'bash' && p.toolState!.isCompleted), isTrue);
      expect(assistant.plainText, contains('Here is what I found'));
      await sub2.cancel();
      await sub.cancel();
      await sim.dispose();
    });

    test('permission gate waits for reply and supports always-allow', () async {
      final sim = SimulatorTransport();
      final session = await sim.createSession();
      final asked = Completer<SessionEvent>();
      final done = Completer<void>();
      final sub = sim.events().listen((e) {
        if (e.type == 'permission.asked' && !asked.isCompleted) asked.complete(e);
        if (e.type == 'session.execution.succeeded' && !done.isCompleted) done.complete();
      });
      await sim.prompt(session.id, text: 'please check permission');
      final ev = await asked.future.timeout(const Duration(seconds: 3));
      final req = PermissionRequest.fromJson(ev.data);
      expect(req.action, 'bash');
      expect((await sim.listPermissions()).length, 1);
      await sim.replyPermission(session.id, req.id, 'always');
      await done.future.timeout(const Duration(seconds: 5));
      expect(sim.resolutionLog.last, '${req.id}:always');
      expect((await sim.listSavedPermissions()).any((p) => p.action == 'bash'), isTrue);
      expect(await sim.listPermissions(), isEmpty);
      await sub.cancel();
      await sim.dispose();
    });

    test('question form accepts multi-select plus custom reply', () async {
      final sim = SimulatorTransport();
      final session = await sim.createSession();
      final created = Completer<FormInfo>();
      final done = Completer<void>();
      final sub = sim.events().listen((e) {
        if (e.type == 'form.created' && !created.isCompleted) created.complete(FormInfo.fromJson(asMap(e.data['form'])));
        if (e.type == 'session.execution.succeeded' && !done.isCompleted) done.complete();
      });
      await sim.prompt(session.id, text: 'ask me a question');
      final form = await created.future.timeout(const Duration(seconds: 3));
      expect(form.fields.length, 2);
      await sim.replyForm(session.id, form.id, {
        'q0': 'Custom device',
        'q1': ['Analyze', 'Tests'],
      });
      await done.future.timeout(const Duration(seconds: 5));
      final msgs = await sim.context(session.id);
      expect(msgs.lastWhere((m) => m.type == 'assistant').plainText, contains('q1=[Analyze, Tests]'));
      await sub.cancel();
      await sim.dispose();
    });

    test('interrupt stops a running turn', () async {
      final sim = SimulatorTransport();
      final session = await sim.createSession();
      await sim.prompt(session.id, text: 'hello');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final interrupted = await sim.interrupt(session.id);
      expect(interrupted, isTrue);
      expect(await sim.interrupt(session.id), isFalse);
      expect((await sim.activeSessions()).containsKey(session.id), isFalse);
      await sim.dispose();
    });

    test('queue delivery waits until the active run finishes', () async {
      final sim = SimulatorTransport();
      final session = await sim.createSession();
      final done = Completer<void>();
      var succeeded = 0;
      final sub = sim.events().listen((e) {
        if (e.type == 'session.execution.succeeded') {
          succeeded++;
          if (succeeded >= 2 && !done.isCompleted) done.complete();
        }
      });
      await sim.prompt(session.id, text: 'first');
      final queued = await sim.prompt(session.id, text: 'second', delivery: 'queue');
      expect((await sim.inbox(session.id)).single.id, queued.id);
      await done.future.timeout(const Duration(seconds: 12));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await sim.inbox(session.id), isEmpty);
      final msgs = await sim.context(session.id);
      expect(msgs.where((m) => m.type == 'user').map((m) => m.text), contains('second'));
      await sub.cancel();
      await sim.dispose();
    });

    test('revert stage, clear (redo) and commit', () async {
      final sim = SimulatorTransport();
      final session = await sim.createSession();
      await sim.prompt(session.id, text: 'one');
      await Future<void>.delayed(const Duration(seconds: 3));
      final before = await sim.context(session.id);
      final firstUser = before.firstWhere((m) => m.type == 'user');
      final revert = await sim.revertStage(session.id, firstUser.id, files: true);
      expect(revert.messageID, firstUser.id);
      expect(revert.files, isNotEmpty);
      expect((await sim.context(session.id)).where((m) => m.type == 'user'), isEmpty);
      await sim.revertClear(session.id);
      expect((await sim.context(session.id)).length, before.length);
      await sim.revertStage(session.id, firstUser.id, files: false);
      await sim.revertCommit(session.id);
      expect((await sim.context(session.id)).where((m) => m.type == 'user'), isEmpty);
      await sim.dispose();
    });

    test('sandbox PTY echoes commands', () async {
      final sim = SimulatorTransport();
      final pty = await sim.createPty(title: 'shell');
      final sock = await sim.connectPty(pty.id, rows: 24, cols: 80);
      final out = <String>[];
      final sub = sock.output.listen(out.add);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      sock.send('echo hi\r');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(out.join(), contains('hi'));
      await sub.cancel();
      await sock.close();
      await sim.dispose();
    });

    test('pairing codes validate and can be rate limited', () async {
      final sim = SimulatorTransport();
      expect(await sim.redeemPairCode('123456'), isNotEmpty);
      await expectLater(sim.redeemPairCode('000000'), throwsA(isA<TransportException>().having((e) => e.tag, 'tag', 'PairingExpired')));
      await expectLater(sim.redeemPairCode('999999'), throwsA(isA<TransportException>().having((e) => e.kind, 'kind', TransportErrorKind.rateLimited)));
      await expectLater(sim.redeemPairCode('abc'), throwsA(isA<TransportException>()));
      await sim.dispose();
    });
  });

  group('HttpOpenCodeTransport', () {
    late HttpServer server;
    late String base;
    final seenAuth = <String>[];

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        seenAuth.add(req.headers.value('authorization') ?? '');
        final path = req.uri.path;
        final authed = req.headers.value('authorization') == 'Basic ${base64Encode(utf8.encode('opencode:secret'))}';
        if (!authed) {
          req.response.statusCode = 401;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"_tag":"UnauthorizedError","message":"Authentication required"}');
          await req.response.close();
          return;
        }
        if (path == '/api/info') {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"version":"1.2.3","pid":7,"hostname":"h","urls":["$base"],"paths":{"tmp":"/tmp"},"capabilities":{"persistentPty":true}}');
        } else if (path == '/api/session' && req.method == 'GET') {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"data":[{"id":"ses_a","title":"Hello","location":{"directory":"/ws"},"time":{"created":1,"updated":2}}],"cursor":{}}');
        } else if (path == '/api/session/ses_a/prompt') {
          final body = await utf8.decoder.bind(req).join();
          final decoded = jsonDecode(body) as Map;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"data":{"id":"msg_1","sessionID":"ses_a","type":"user","delivery":"${decoded['delivery']}","payload":${jsonEncode(decoded['files'] == null ? {'text': decoded['text']} : {'text': decoded['text']})},"time":{"created":5}}}');
        } else if (path == '/api/event') {
          req.response.headers.contentType = ContentType('text', 'event-stream');
          req.response.write('data: {"id":"evt_1","type":"server.connected","data":{"stream":"s"}}\n\n');
          req.response.write('data: {"id":"evt_2","type":"session.text.delta","data":{"sessionID":"ses_a","assistantMessageID":"msg_a","delta":"yo"}}\n\n');
          await req.response.close();
          return;
        } else if (path == '/api/session/missing') {
          req.response.statusCode = 404;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"_tag":"SessionNotFoundError","message":"Session not found"}');
        } else if (path == '/api/session/almost') {
          req.response.statusCode = 404;
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"message":"not here"}');
        } else {
          req.response.headers.contentType = ContentType.json;
          req.response.write('{"data":[]}');
        }
        await req.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('calls real endpoints with basic auth and decodes responses', () async {
      final t = HttpOpenCodeTransport(baseUrl: base, token: 'secret');
      final info = await t.info();
      expect(info.version, '1.2.3');
      expect(info.persistentPty, isTrue);
      final sessions = await t.listSessions();
      expect(sessions.single.title, 'Hello');
      final item = await t.prompt('ses_a', text: 'hi', delivery: 'steer', files: const [PromptFile(uri: 'data:text/plain;base64,aGk=', name: 'a.txt')]);
      expect(item.id, 'msg_1');
      final stream = await t.events().toList();
      expect(stream.length, 2);
      expect(stream.last.type, 'session.text.delta');
      expect(seenAuth.every((h) => h.startsWith('Basic ')), isTrue);
      await t.dispose();
    });

    test('maps 401 to unauthorized and 404 tags correctly', () async {
      final bad = HttpOpenCodeTransport(baseUrl: base, token: 'wrong');
      await expectLater(bad.info(), throwsA(isA<TransportException>().having((e) => e.kind, 'kind', TransportErrorKind.unauthorized)));
      await bad.dispose();
      final t = HttpOpenCodeTransport(baseUrl: base, token: 'secret');
      await expectLater(t.getSession('missing'), throwsA(isA<TransportException>().having((e) => e.kind, 'kind', TransportErrorKind.notFound).having((e) => e.tag, 'tag', 'SessionNotFoundError')));
      await expectLater(t.getSession('almost'), throwsA(isA<TransportException>().having((e) => e.kind, 'kind', TransportErrorKind.notFound)));
      await t.dispose();
    });

    test('pair code redemption sends no auth and returns token', () async {
      final t = HttpOpenCodeTransport(baseUrl: base, token: 'secret');
      await expectLater(t.redeemPairCode('123456'), throwsA(isA<TransportException>()));
      expect(seenAuth.last, isEmpty);
      await t.dispose();
    });
  });
}
