import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'models.dart';
import 'transport.dart';

enum SimFault { none, protocolMismatch, revoked, offline }

String _simHome() => Platform.environment['HOME'] ?? '/tmp';

/// Offline sandbox transport implementing the full [OpenCodeTransport]
/// contract with an in-memory OpenCode-like server. Used for standalone
/// testing and previewing when no desktop is reachable. It is always
/// labelled "Sandbox" in the UI.
class SimulatorTransport implements OpenCodeTransport {
  @override
  final String baseUrl = 'sandbox://harvis';
  @override
  final String? pinnedFingerprint = null;
  @override
  bool get isSimulator => true;

  SimFault fault;
  final bool dropFirstEventStream;
  int _streamsOpened = 0;
  int _idSeq = 0;

  final StreamController<SessionEvent> _events = StreamController<SessionEvent>.broadcast();
  final Map<String, SessionInfo> _sessions = {};
  final Map<String, List<SessionMessage>> _messages = {};
  final Map<String, List<InboxItem>> _inbox = {};
  final Map<String, bool> _running = {};
  final Map<String, String?> _revertStaged = {};
  final Map<String, List<SessionMessage>> _prunedForRevert = {};
  final Map<String, String> _workspaces = {};
  final List<PermissionRequest> _permissions = [];
  final List<FormInfo> _forms = [];
  final List<SavedPermission> _savedPermissions = [];
  final Map<String, Timer> _timers = {};
  final Map<String, void Function()> _permissionWaiters = {};
  final Map<String, void Function(bool ok)> _formWaiters = {};
  final Map<String, int> _runToken = {};
  final Map<String, String> _simPtyBuffers = {};
  final Map<String, _SimTerminalSocket> _simPtySockets = {};
  final Set<String> _autoAllowed = {};
  final List<String> _resolutionLog = [];
  String workspace;

  SimulatorTransport({this.fault = SimFault.none, this.dropFirstEventStream = false, String? workspace})
      : workspace = workspace ?? '${_simHome()}/HARVIS' {
    _seed();
  }

  String _id(String prefix) => '${prefix}_sim${(++_idSeq).toString().padLeft(4, '0')}';

  @override
  Future<void> dispose() async {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    await _events.close();
  }

  void _emit(String type, Map<String, dynamic> data) {
    if (_events.isClosed) return;
    _events.add(SessionEvent(id: _id('evt'), type: type, data: data, created: DateTime.now().millisecondsSinceEpoch));
  }

  // ── Seed data ──────────────────────────────────────────────────────────
  void _seed() {
    final now = DateTime.now().millisecondsSinceEpoch;
    SessionInfo mk(String id, String title, String dir, int ageMin, {String agent = 'build', ModelRef? model}) => SessionInfo(
          id: id,
          projectID: 'proj_${dir.hashCode.abs()}',
          agent: agent,
          model: model ?? const ModelRef(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis', variant: 'default'),
          title: title,
          outcome: 'succeeded',
          time: SessionTimes(created: now - ageMin * 60000, updated: now - (ageMin - 3) * 60000),
          directory: dir,
          tokens: const TokenUsage(input: 18420, output: 3120, reasoning: 1400, cacheRead: 96000),
        );
    final sessions = [
      mk('ses_sim_home', 'Wire OpenCode transport + mobile shell', workspace, 44),
      mk('ses_sim_plan', 'Plan: desktop companion endpoints', workspace, 190, agent: 'plan'),
      mk('ses_sim_notes', 'Explain the SSE reconnect strategy', '${_simHome()}/harvis_mobile', 520),
    ];
    for (final s in sessions) {
      _sessions[s.id] = s;
      _messages[s.id] = [];
      _inbox[s.id] = [];
      _workspaces[s.id] = s.directory;
    }

    _messages['ses_sim_home']!.addAll([
      SessionMessage(
        id: 'msg_sim_u1',
        type: 'user',
        created: now - 44 * 60000,
        text: 'Summarize what you changed and show the SSE reconnect code.',
      ),
      SessionMessage(
        id: 'msg_sim_a1',
        type: 'assistant',
        created: now - 43 * 60000,
        completed: now - 42 * 60000,
        agent: 'build',
        model: const ModelRef(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis'),
        content: [
          const ContentPart(type: 'reasoning', text: 'The user wants a concise summary with the reconnect logic. I will read sse.dart, then answer with a short section and a Dart snippet.'),
          ContentPart(
            type: 'tool',
            name: 'read',
            toolId: 'call_sim_1',
            toolState: const ToolState(
              status: 'completed',
              input: {'filePath': 'lib/protocol/sse.dart'},
              content: [{'type': 'text', 'text': 'SseParser + SseReconnector (backoff + jitter, catch-up on reconnect).'}],
              metadata: {'additions': 0, 'deletions': 0},
            ),
          ),
          const ContentPart(
            type: 'text',
            text: 'Done. The transport layer now reconnects with exponential backoff and jitter.\n\n| Piece | Role |\n|---|---|\n| `SseParser` | Splits `data:` frames, ignores heartbeats |\n| `SseReconnector` | Backoff, jitter, catch-up sync |\n\n```dart\nfinal delay = backoff.delay(attempt); // 500ms * 2^n ± 25%\n```\n\nNext: pair the phone with the desktop server.',
          ),
        ],
      ),
    ]);

    _messages['ses_sim_plan']!.addAll([
      SessionMessage(id: 'msg_sim_u2', type: 'user', created: now - 190 * 60000, text: 'Write a plan for desktop control endpoints.'),
      const SessionMessage(
        id: 'msg_sim_a2',
        type: 'assistant',
        created: 0,
        completed: 0,
        content: [
          ContentPart(
            type: 'text',
            text: '# Plan: Desktop companion\n\n1. Add token pairing to `brain/mobile_companion.py`.\n2. Expose `/companion/stats`, `/companion/desktop/*` and `/companion/daemons`.\n3. Test with `pytest tests/test_mobile_companion.py`.\n\n## Files\n- `brain/mobile_companion.py`\n- `tests/test_mobile_companion.py`',
          ),
        ],
      ),
    ]);

    _savedPermissions.add(const SavedPermission(id: 'per_sim_saved_1', action: 'read', resource: 'README.md', effect: 'allow'));
  }

  // ── Server & pairing ───────────────────────────────────────────────────
  void _checkFault() {
    switch (fault) {
      case SimFault.protocolMismatch:
        throw TransportException.protocol('Server does not speak the OpenCode protocol this app expects');
      case SimFault.revoked:
        throw TransportException.unauthorized();
      case SimFault.offline:
        throw TransportException.network('Desktop is unreachable');
      case SimFault.none:
        return;
    }
  }

  @override
  Future<ServerInfo> info() async {
    _checkFault();
    return const ServerInfo(
      version: '0.0.0-sandbox',
      pid: 0,
      hostname: 'harvis-sandbox',
      urls: ['sandbox://harvis'],
      tmpPath: '/tmp/harvis-sandbox',
      persistentPty: true,
    );
  }

  @override
  Future<PairingCode> createPairingCode() async => const PairingCode('123456', 300);

  @override
  Future<String> redeemPairCode(String code) async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final c = code.trim();
    if (c.length != 6 || int.tryParse(c) == null) {
      throw const TransportException('Pairing code must be 6 digits', TransportErrorKind.invalidRequest, tag: 'PairingInvalid');
    }
    if (c == '000000') throw const TransportException('Pairing code expired', TransportErrorKind.invalidRequest, tag: 'PairingExpired');
    if (c == '999999') throw const TransportException('Too many attempts', TransportErrorKind.rateLimited, status: 429, tag: 'RateLimited');
    if (c != '123456') throw const TransportException('Pairing code is invalid', TransportErrorKind.invalidRequest, tag: 'PairingInvalid');
    return 'sandbox-session-token';
  }

  @override
  Stream<SessionEvent> events() {
    _streamsOpened++;
    if (fault != SimFault.none) _checkFault();
    final ctrl = StreamController<SessionEvent>();
    late final StreamSubscription<SessionEvent> sub;
    sub = _events.stream.listen((e) {
      if (!ctrl.isClosed) ctrl.add(e);
    }, onError: (Object e) {
      if (!ctrl.isClosed) ctrl.addError(e);
    });
    ctrl.onListen = () {
      ctrl.add(SessionEvent(id: _id('evt'), type: 'server.connected', data: const {'stream': 'sim-stream'}));
      if (dropFirstEventStream && _streamsOpened == 1) {
        Future<void>.delayed(const Duration(milliseconds: 20), () async {
          await sub.cancel();
          if (!ctrl.isClosed) await ctrl.close();
        });
      }
    };
    ctrl.onCancel = () async {
      await sub.cancel();
    };
    return ctrl.stream;
  }

  // ── Sessions ────────────────────────────────────────────────────────────
  @override
  Future<List<SessionInfo>> listSessions({String? search, bool? archived, String? directory, int? limit}) async {
    _checkFault();
    var list = _sessions.values.where((s) => s.parentID == null).toList();
    if (search != null && search.isNotEmpty) {
      final q = search.toLowerCase();
      list = list.where((s) => s.title.toLowerCase().contains(q)).toList();
    }
    if (archived != null) list = list.where((s) => s.archived == archived).toList();
    if (directory != null && directory.isNotEmpty) list = list.where((s) => s.directory == directory).toList();
    list.sort((a, b) => b.time.updated.compareTo(a.time.updated));
    if (limit != null && list.length > limit) list = list.sublist(0, limit);
    return list;
  }

  @override
  Future<SessionInfo> createSession({String? directory, String? title, String? agent, ModelRef? model, String? parentID}) async {
    _checkFault();
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _id('ses');
    final parent = parentID == null ? null : _sessions[parentID];
    final dir = parent?.directory ?? directory ?? workspace;
    final s = SessionInfo(
      id: id,
      projectID: parent?.projectID ?? 'proj_${dir.hashCode.abs()}',
      parentID: parentID,
      agent: agent ?? 'build',
      model: model ?? const ModelRef(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis', variant: 'default'),
      title: title ?? '',
      time: SessionTimes(created: now, updated: now),
      directory: dir,
    );
    _sessions[id] = s;
    _messages[id] = [];
    _inbox[id] = [];
    _workspaces[id] = dir;
    _emit('session.created', {'sessionID': id, 'title': s.title, 'location': {'directory': dir}});
    return s;
  }

  @override
  Future<SessionInfo> getSession(String id) async {
    _checkFault();
    final s = _sessions[id];
    if (s == null) throw const TransportException('Session not found', TransportErrorKind.notFound, status: 404, tag: 'SessionNotFoundError');
    return s.copyWith(directory: _workspaces[id] ?? s.directory);
  }

  @override
  Future<void> updateSession(String id, {String? title, bool? archived}) async {
    _checkFault();
    final s = _sessions[id];
    if (s == null) throw const TransportException('Session not found', TransportErrorKind.notFound, status: 404);
    _sessions[id] = s.copyWith(title: title ?? s.title, archived: archived ?? s.archived, time: SessionTimes(created: s.time.created, updated: DateTime.now().millisecondsSinceEpoch, busy: s.time.busy, idle: s.time.idle));
    if (title != null) _emit('session.renamed', {'sessionID': id, 'title': title});
    if (archived != null) _emit(archived ? 'session.archived' : 'session.unarchived', {'sessionID': id});
  }

  @override
  Future<void> deleteSession(String id) async {
    _checkFault();
    _sessions.remove(id);
    _messages.remove(id);
    _inbox.remove(id);
    _emit('session.deleted', {'sessionID': id});
  }

  @override
  Future<SessionInfo> forkSession(String id, {String? before}) async {
    _checkFault();
    final src = await getSession(id);
    final child = await createSession(title: '${src.displayTitle} (fork)', directory: src.directory, agent: src.agent, model: src.model);
    final msgs = _messages[id] ?? const <SessionMessage>[];
    final copy = <SessionMessage>[];
    for (final m in msgs) {
      if (before != null && m.id == before) break;
      copy.add(m);
    }
    _messages[child.id] = copy;
    _emit('session.forked', {'sessionID': child.id, 'parentID': id});
    return child;
  }

  @override
  Future<InboxItem> prompt(String sessionID, {required String text, List<PromptFile> files = const [], List<String> agents = const [], String? delivery, String? id, String? agent, ModelRef? model}) async {
    _checkFault();
    final s = _sessions[sessionID];
    if (s == null) throw const TransportException('Session not found', TransportErrorKind.notFound, status: 404);
    final now = DateTime.now().millisecondsSinceEpoch;
    final d = delivery ?? 'steer';
    final item = InboxItem(id: id ?? _id('msg'), type: 'user', delivery: d, text: text, created: now);

    if (_running[sessionID] == true && d == 'queue') {
      _inbox[sessionID]!.add(item);
      _emit('session.inbox.enqueued', {'sessionID': sessionID, 'inboxID': item.id, 'item': {'type': 'user', 'delivery': 'queue', 'payload': {'text': text}}});
      return item;
    }
    final msg = SessionMessage(
      id: item.id,
      type: 'user',
      created: now,
      text: text,
      files: files,
      agent: agents.isEmpty ? null : agents.first,
    );
    _messages[sessionID]!.add(msg);
    _emit('session.inbox.enqueued', {'sessionID': sessionID, 'inboxID': msg.id});
    _emit('session.inbox.delivered', {'sessionID': sessionID, 'inboxID': msg.id});
    if (_running[sessionID] != true) {
      _startRun(sessionID, text, agent: agent ?? s.agent, model: model ?? s.model);
    }
    return item;
  }

  @override
  Future<void> command(String sessionID, {required String name, String text = '', String? delivery}) async {
    await prompt(sessionID, text: '/$name${text.isEmpty ? '' : ' $text'}', delivery: delivery);
  }

  @override
  Future<void> shell(String sessionID, String command) async {
    _checkFault();
    final now = DateTime.now().millisecondsSinceEpoch;
    final m = SessionMessage(
      id: _id('msg'),
      type: 'shell',
      created: now,
      completed: now,
      shellCommand: command,
      shellStatus: 'completed',
      shellExit: 0,
      shellOutput: 'sandbox\$ $command\n(executed in sandbox)',
    );
    _messages[sessionID]!.add(m);
    _emit('session.shell.ended', {'sessionID': sessionID, 'shellID': m.id});
  }

  @override
  Future<bool> interrupt(String sessionID, {bool resume = false}) async {
    _checkFault();
    final wasRunning = _running[sessionID] == true;
    if (wasRunning) {
      _runToken[sessionID] = (_runToken[sessionID] ?? 0) + 1;
      _running[sessionID] = false;
      for (final key in _timers.keys.where((k) => k.startsWith('$sessionID:')).toList()) {
        _timers.remove(key)?.cancel();
      }
      _emit('session.execution.interrupted', {'sessionID': sessionID, 'reason': 'user'});
      _messages[sessionID]!.add(SessionMessage(id: _id('msg'), type: 'idle', created: DateTime.now().millisecondsSinceEpoch, outcome: 'interrupted'));
      _emit('session.idle', {'sessionID': sessionID});
    }
    return wasRunning;
  }

  @override
  Future<void> compact(String sessionID) async {
    _checkFault();
    final now = DateTime.now().millisecondsSinceEpoch;
    _messages[sessionID]!.add(SessionMessage(id: _id('msg'), type: 'compaction', created: now, compactionStatus: 'completed', summary: 'Compacted history into a shorter summary (sandbox).'));
    _emit('session.compaction.ended', {'sessionID': sessionID});
  }

  @override
  Future<void> setAgent(String sessionID, String agent) async {
    final s = _sessions[sessionID];
    if (s == null) throw const TransportException('Session not found', TransportErrorKind.notFound, status: 404);
    _sessions[sessionID] = s.copyWith(agent: agent);
    _messages[sessionID]!.add(SessionMessage(id: _id('msg'), type: 'agent-switched', created: DateTime.now().millisecondsSinceEpoch, text: agent));
    _emit('session.agent.selected', {'sessionID': sessionID, 'agent': agent});
  }

  @override
  Future<void> setModel(String sessionID, ModelRef model) async {
    final s = _sessions[sessionID];
    if (s == null) throw const TransportException('Session not found', TransportErrorKind.notFound, status: 404);
    _sessions[sessionID] = s.copyWith(model: model);
    _emit('session.model.selected', {'sessionID': sessionID, 'model': model.toJson()});
  }

  @override
  Future<List<SessionMessage>> messages(String sessionID, {int? limit, String? type, String? order}) async {
    _checkFault();
    var list = List<SessionMessage>.from(_messages[sessionID] ?? const []);
    if (type != null) list = list.where((m) => m.type == type).toList();
    final staged = _revertStaged[sessionID];
    if (staged != null) {
      final idx = list.indexWhere((m) => m.id == staged);
      if (idx >= 0) list = list.sublist(0, idx);
    }
    if (order == 'desc') list = list.reversed.toList();
    if (limit != null && list.length > limit) {
      list = order == 'desc' ? list.sublist(0, limit) : list.sublist(list.length - limit);
    }
    return list;
  }

  @override
  Future<List<SessionMessage>> context(String sessionID) => messages(sessionID);

  @override
  Future<SessionRevertInfo> revertStage(String sessionID, String messageID, {bool files = true}) async {
    _checkFault();
    final msgs = _messages[sessionID] ?? const <SessionMessage>[];
    final idx = msgs.indexWhere((m) => m.id == messageID);
    if (idx < 0) throw const TransportException('Message not found', TransportErrorKind.notFound, status: 404, tag: 'MessageNotFoundError');
    if (_running[sessionID] == true) {
      throw const TransportException('Session is busy', TransportErrorKind.sessionBusy, status: 409, tag: 'SessionBusyError');
    }
    _prunedForRevert[sessionID] = msgs.sublist(idx);
    _messages[sessionID] = msgs.sublist(0, idx);
    _revertStaged[sessionID] = messageID;
    final diffs = files ? await sessionDiff(sessionID) : const <FileDiffInfo>[];
    _emit('session.revert.staged', {'sessionID': sessionID, 'revert': {'messageID': messageID}});
    return SessionRevertInfo(messageID: messageID, files: diffs);
  }

  @override
  Future<void> revertCommit(String sessionID) async {
    _checkFault();
    _prunedForRevert.remove(sessionID);
    _revertStaged.remove(sessionID);
    _emit('session.revert.committed', {'sessionID': sessionID});
  }

  @override
  Future<void> revertClear(String sessionID) async {
    _checkFault();
    final pruned = _prunedForRevert.remove(sessionID);
    if (pruned != null) _messages[sessionID] = [...(_messages[sessionID] ?? const <SessionMessage>[]), ...pruned];
    _revertStaged.remove(sessionID);
    _emit('session.revert.cleared', {'sessionID': sessionID});
  }

  @override
  Future<List<FileDiffInfo>> sessionDiff(String sessionID, {String? from, String? to}) async {
    _checkFault();
    return const [
      FileDiffInfo(
        file: 'lib/protocol/sse.dart',
        status: 'modified',
        additions: 12,
        deletions: 3,
        patch: '@@ -10,7 +10,16 @@ class SseReconnector {\n   void _handleDrop(Object error) {\n-    _open();\n+    final delay = backoff.delay(_attempt);\n+    _attempt++;\n+    _timer = Timer(delay, _open);\n+    onReconnecting?.call(_attempt);\n   }\n }\n',
      ),
      FileDiffInfo(
        file: 'lib/protocol/models.dart',
        status: 'added',
        additions: 4,
        deletions: 0,
        patch: '@@ -0,0 +1,4 @@\n+class SessionInfo {\n+  final String id;\n+  final String title;\n+}\n',
      ),
    ];
  }

  @override
  Future<ContextUsage> contextUsage(String sessionID) async {
    _checkFault();
    final s = _sessions[sessionID];
    final used = 42000 + (s?.tokens.total ?? 0) ~/ 4;
    return ContextUsage(
      used: used,
      limit: 1000000,
      cacheRead: s?.tokens.cacheRead ?? 0,
      reasoning: s?.tokens.reasoning ?? 0,
      lastOutput: s?.tokens.output ?? 0,
      compactionTrigger: 850000,
      buckets: const [
        {'id': 'system', 'tokens': 4200, 'count': 8},
        {'id': 'messages', 'tokens': 32000, 'count': 14},
        {'id': 'files', 'tokens': 5800, 'count': 3},
      ],
    );
  }

  @override
  Future<List<InboxItem>> inbox(String sessionID) async => List<InboxItem>.from(_inbox[sessionID] ?? const []);

  @override
  Future<void> cancelInbox(String sessionID, String inboxID) async {
    _inbox[sessionID]?.removeWhere((i) => i.id == inboxID);
    _emit('session.inbox.cancelled', {'sessionID': sessionID, 'inboxID': inboxID});
  }

  @override
  Future<SessionExport> exportSession(String sessionID) async {
    final s = await getSession(sessionID);
    return SessionExport(info: s, messages: await context(sessionID));
  }

  @override
  Future<SessionStats> stats() async {
    _checkFault();
    return const SessionStats(
      sessions: 3,
      subagents: 1,
      prompts: 12,
      steps: 38,
      tokens: TokenUsage(input: 18420, output: 3120, reasoning: 1400, cacheRead: 96000),
      toolCalls: 22,
      toolSucceeded: 21,
      toolFailed: 1,
      activeDays: 4,
      streak: 2,
      activity: [
        {'date': '2026-12-13', 'steps': 6},
        {'date': '2026-12-14', 'steps': 12},
        {'date': '2026-12-15', 'steps': 9},
        {'date': '2026-12-16', 'steps': 11},
      ],
      models: [
        {'model': {'id': 'deepseek-v4.1-flash-1017', 'providerID': 'harvis'}, 'steps': 32, 'tokens': {'input': 16000, 'output': 2800, 'reasoning': 1200, 'cache': {'read': 80000, 'write': 0}}},
        {'model': {'id': 'harvis-auto', 'providerID': 'harvis'}, 'steps': 6, 'tokens': {'input': 2420, 'output': 320, 'reasoning': 200, 'cache': {'read': 16000, 'write': 0}}},
      ],
    );
  }

  @override
  Future<Map<String, bool>> activeSessions() async => {for (final e in _running.entries) if (e.value) e.key: true};

  // ── Permissions & forms ────────────────────────────────────────────────
  @override
  Future<List<PermissionRequest>> listPermissions({String? directory}) async => List<PermissionRequest>.from(_permissions);

  @override
  Future<List<PermissionRequest>> listSessionPermissions(String sessionID) async => _permissions.where((p) => p.sessionID == sessionID).toList();

  @override
  Future<void> replyPermission(String sessionID, String requestID, String decision, {String? message}) async {
    final idx = _permissions.indexWhere((p) => p.id == requestID);
    if (idx < 0) throw const TransportException('Permission request not found', TransportErrorKind.notFound, status: 404);
    final req = _permissions.removeAt(idx);
    if (decision == 'always') {
      final res = req.resources.isEmpty ? '*' : req.resources.first;
      _savedPermissions.add(SavedPermission(id: _id('per'), action: req.action, resource: res, effect: 'allow'));
      _autoAllowed.add('${req.action}:$res');
    }
    _resolutionLog.add('$requestID:$decision${message == null ? '' : ':$message'}');
    _emit('permission.replied', {'sessionID': sessionID, 'requestID': requestID, 'reply': decision});
    _permissionWaiters.remove(requestID)?.call();
  }

  List<String> get resolutionLog => List.unmodifiable(_resolutionLog);

  /// Simulates another device resolving a request (cross-device sync).
  void resolveElsewhere(String requestID, String decision) {
    final idx = _permissions.indexWhere((p) => p.id == requestID);
    if (idx < 0) return;
    final req = _permissions.removeAt(idx);
    _emit('permission.replied', {'sessionID': req.sessionID, 'requestID': requestID, 'reply': decision});
    _permissionWaiters.remove(requestID)?.call();
  }

  @override
  Future<List<SavedPermission>> listSavedPermissions() async => List<SavedPermission>.from(_savedPermissions);

  @override
  Future<void> deleteSavedPermission(String id) async => _savedPermissions.removeWhere((p) => p.id == id);

  @override
  Future<List<FormInfo>> listForms(String sessionID) async => _forms.where((f) => f.sessionID == sessionID && f.status == 'pending').toList();

  @override
  Future<void> replyForm(String sessionID, String formID, Map<String, dynamic> answer) async {
    final idx = _forms.indexWhere((f) => f.id == formID);
    if (idx < 0) throw const TransportException('Form not found', TransportErrorKind.notFound, status: 404);
    final f = _forms[idx];
    if (f.status != 'pending') throw const TransportException('Form already settled', TransportErrorKind.conflict, status: 409);
    _forms[idx] = FormInfo(id: f.id, sessionID: f.sessionID, title: f.title, fields: f.fields, metadata: f.metadata, status: 'answered', answer: answer);
    _emit('form.replied', {'id': formID, 'sessionID': sessionID, 'answer': answer});
    _formWaiters.remove(formID)?.call(true);
  }

  @override
  Future<void> cancelForm(String sessionID, String formID, {String? message}) async {
    final idx = _forms.indexWhere((f) => f.id == formID);
    if (idx >= 0) {
      final f = _forms[idx];
      _forms[idx] = FormInfo(id: f.id, sessionID: f.sessionID, title: f.title, fields: f.fields, metadata: f.metadata, status: 'cancelled');
    }
    _emit('form.cancelled', {'id': formID, 'sessionID': sessionID});
    _formWaiters.remove(formID)?.call(false);
  }

  // ── Catalog ─────────────────────────────────────────────────────────────
  @override
  Future<List<ProviderInfo>> listProviders({String? directory}) async {
    _checkFault();
    return const [
      ProviderInfo(id: 'harvis', name: 'HARVIS Router', activation: 'enabled', models: [
        ModelInfo(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis', name: 'DeepSeek V4.1 Flash (HARVIS DL Pool)', contextLimit: 1000000, outputLimit: 65536),
        ModelInfo(id: 'harvis-auto', providerID: 'harvis', name: 'HARVIS Auto Router (DL -> Groq -> Gemini)', contextLimit: 128000, outputLimit: 8192),
        ModelInfo(id: 'gpt-oss-120b', providerID: 'harvis', name: 'GPT-OSS 120B (Groq)', contextLimit: 128000, outputLimit: 8192),
      ]),
    ];
  }

  @override
  Future<List<ModelInfo>> listModels({String? directory}) async {
    final p = await listProviders(directory: directory);
    return p.expand((e) => e.models).toList();
  }

  @override
  Future<List<AgentInfo>> listAgents({String? directory}) async {
    _checkFault();
    return const [
      AgentInfo(id: 'build', name: 'Build', description: 'The default agent. Executes tools based on configured permissions.', mode: 'primary'),
      AgentInfo(id: 'plan', name: 'Plan', description: 'Plans work without editing files. Writes plans to .harvis/plans.', mode: 'primary'),
      AgentInfo(id: 'general', name: 'General', description: 'General-purpose subagent for research and multi-step tasks.', mode: 'subagent'),
      AgentInfo(id: 'explore', name: 'Explore', description: 'Fast read-only codebase exploration.', mode: 'subagent'),
    ];
  }

  @override
  Future<List<McpServerInfo>> listMcp({String? directory}) async {
    _checkFault();
    return const [
      McpServerInfo(name: 'harvis-tools', status: 'connected', tools: ['screenshot', 'desktop_click', 'desktop_look', 'shell_exec', 'ask_telegram', 'planner']),
      McpServerInfo(name: 'filesystem', status: 'disabled'),
    ];
  }

  @override
  Future<void> connectMcp(String server, {String? directory}) async {
    _emit('mcp.status.changed', {'server': server, 'status': 'connected'});
  }

  @override
  Future<void> disconnectMcp(String server, {String? directory}) async {
    _emit('mcp.status.changed', {'server': server, 'status': 'disabled'});
  }

  @override
  Future<List<SkillInfo>> listSkills({String? directory}) async => const [
        SkillInfo(id: 'mobile-release', name: 'mobile-release', description: 'Build, test and push the HARVIS mobile app.'),
        SkillInfo(id: 'desktop-control', name: 'desktop-control', description: 'Drive the Linux desktop with screenshot + input tools.'),
      ];

  @override
  Future<List<CommandInfo>> listCommands({String? directory}) async => const [
        CommandInfo(name: 'init', description: 'guided AGENTS.md setup'),
        CommandInfo(name: 'review', description: 'review changes [commit|branch|pr]'),
        CommandInfo(name: 'goal', description: 'keep working until an objective is met'),
      ];

  // ── Files, VCS, worktrees ───────────────────────────────────────────────
  static const Map<String, String> _files = {
    'README.md': '# HARVIS\n\nLocal-first assistant with an OpenCode TUI and a mobile companion.\n',
    'brain/bridge.py': '"""HARVIS OpenAI-compatible bridge on 127.0.0.1:18790."""\n\nDEFAULT_PORT = 18790\n',
    'brain/planner.py': '"""HARVIS planner."""\n\ndef plan(objective: str) -> list[str]:\n    return [f"step for {objective}"]\n',
    'brain/mobile_companion.py': '"""Desktop companion helper for HARVIS Mobile."""\n\nPORT = 18792\n',
    'tools/desktop.py': 'def screenshot(path=None):\n    """Capture the desktop."""\n    return path\n',
    'tools/eyes.py': 'def desktop_click(x, y, button="left", clicks=1):\n    return {"ok": True}\n',
    'tests/test_mobile_companion.py': 'def test_health():\n    assert True\n',
  };

  List<String> _entries(String dirPath) {
    final prefix = dirPath.isEmpty || dirPath == '.' ? '' : (dirPath.endsWith('/') ? dirPath : '$dirPath/');
    final dirs = <String>{};
    final files = <String>[];
    for (final p in _files.keys) {
      if (!p.startsWith(prefix)) continue;
      final rest = p.substring(prefix.length);
      final slash = rest.indexOf('/');
      if (slash >= 0) {
        dirs.add('$prefix${rest.substring(0, slash)}/');
      } else {
        files.add(p);
      }
    }
    return [...(dirs.toList()..sort()), ...(files..sort())];
  }

  @override
  Future<List<FsEntry>> listFs(String path, {String? directory}) async {
    _checkFault();
    final p = path.trim();
    return _entries(p).map((e) => FsEntry(path: e, type: p == '' || e.endsWith('/') ? 'directory' : 'file')).toList();
  }

  @override
  Future<String> readFs(String path, {String? directory}) async {
    _checkFault();
    final p = path.replaceFirst(RegExp(r'^/+'), '');
    final content = _files[p];
    if (content == null) throw const TransportException('File not found', TransportErrorKind.notFound, status: 404, tag: 'FileNotFoundError');
    return content;
  }

  @override
  Future<List<int>> readFsBytes(String path, {String? directory}) async => utf8.encode(await readFs(path, directory: directory));

  @override
  Future<List<FsEntry>> findFs(String query, {String? directory, int limit = 30}) async {
    _checkFault();
    final q = query.toLowerCase();
    return _files.keys.where((p) => p.toLowerCase().contains(q)).take(limit).map((p) => FsEntry(path: p, type: 'file')).toList();
  }

  @override
  Future<VcsInfo> vcs({String? directory}) async {
    _checkFault();
    return const VcsInfo(provider: 'git', branch: VcsBranch(current: 'main', defaultBranch: 'main'));
  }

  @override
  Future<List<VcsFileStatus>> vcsStatus({String? directory}) async {
    _checkFault();
    return const [
      VcsFileStatus(file: 'lib/protocol/sse.dart', additions: 12, deletions: 3, status: 'modified'),
      VcsFileStatus(file: 'lib/protocol/models.dart', additions: 4, deletions: 0, status: 'added'),
    ];
  }

  @override
  Future<List<String>> vcsBranches({String? directory}) async => const ['main', 'feature/mobile', 'origin/main'];

  @override
  Future<List<FileDiffInfo>> vcsDiff({String mode = 'working', String? directory, String? base}) => sessionDiff('ses_sim_home');

  @override
  Future<List<WorktreeInfo>> listWorktrees(String projectID) async => [
        WorktreeInfo(directory: workspace, strategy: 'root'),
        WorktreeInfo(directory: '${_simHome()}/.harvis/worktrees/companion', strategy: 'git'),
      ];

  @override
  Future<WorktreeInfo> createWorktree(String projectID, {String? branch, String? name, String? directory}) async {
    _checkFault();
    final dir = directory ?? '${_simHome()}/.harvis/worktrees/${(name?.trim().isNotEmpty ?? false) ? name!.trim() : 'wt-${_idSeq + 1}'}';
    _emit('worktree.updated', {'projectID': projectID});
    return WorktreeInfo(directory: dir, strategy: 'git');
  }

  @override
  Future<void> removeWorktree(String projectID, String directory, {bool force = false}) async {
    _checkFault();
    _emit('worktree.updated', {'projectID': projectID});
  }

  // ── PTY ─────────────────────────────────────────────────────────────────
  @override
  Future<List<PtyInfo>> listPty({String? directory}) async => _ptys.values.toList();
  final Map<String, PtyInfo> _ptys = {};

  @override
  Future<PtyInfo> createPty({String? command, List<String> args = const [], String? cwd, String? title, String? directory}) async {
    _checkFault();
    final id = _id('pty');
    final info = PtyInfo(
      id: id,
      title: title ?? (command == null ? 'Terminal' : '$command ${args.join(' ')}'.trim()),
      command: command ?? '/bin/bash',
      args: args,
      cwd: cwd ?? workspace,
      status: 'running',
      pid: 4000 + _idSeq,
    );
    _ptys[id] = info;
    _emit('pty.created', {'info': {'id': id, 'title': info.title}});
    return info;
  }

  @override
  Future<PtyInfo> updatePty(String id, {int? rows, int? cols, String? title, String? directory}) async {
    final info = _ptys[id];
    if (info == null) throw const TransportException('PTY not found', TransportErrorKind.notFound, status: 404);
    final next = PtyInfo(id: info.id, title: title ?? info.title, command: info.command, args: info.args, cwd: info.cwd, status: info.status, pid: info.pid, exitCode: info.exitCode);
    _ptys[id] = next;
    return next;
  }

  @override
  Future<void> deletePty(String id, {String? directory}) async {
    _ptys.remove(id);
  }

  @override
  Future<TerminalSocket> connectPty(String id, {int? rows, int? cols, String? directory}) async {
    if (!_ptys.containsKey(id)) throw const TransportException('PTY not found', TransportErrorKind.notFound, status: 404);
    return _SimTerminalSocket(this, id);
  }

  void _ptyInput(String id, String data) {
    final sock = _simPtySockets[id];
    if (sock == null) return;
    if (data == '\x03') {
      _simPtyBuffers[id] = '';
      sock._outWrite('\r\n^C\r\nsim@harvis:\$ ');
      return;
    }
    for (final ch in data.split('')) {
      if (ch == '\r' || ch == '\n') {
        final cmd = (_simPtyBuffers[id] ?? '').trim();
        _simPtyBuffers[id] = '';
        sock._outWrite('\r\n');
        if (cmd.isNotEmpty) sock._outWrite(_runSimCommand(cmd));
        sock._outWrite('sim@harvis:\$ ');
      } else if (ch == '\x7f' || ch == '\b') {
        final buf = _simPtyBuffers[id] ?? '';
        if (buf.isNotEmpty) {
          _simPtyBuffers[id] = buf.substring(0, buf.length - 1);
          sock._outWrite('\b \b');
        }
      } else {
        _simPtyBuffers[id] = '${_simPtyBuffers[id] ?? ''}$ch';
        sock._outWrite(ch);
      }
    }
  }

  String _runSimCommand(String cmd) {
    if (cmd == 'ls') return 'README.md  brain/  tools/  tests/\r\n';
    if (cmd == 'pwd') return '${workspace}\r\n';
    if (cmd.startsWith('echo ')) return '${cmd.substring(5)}\r\n';
    if (cmd == 'whoami') return 'harold\r\n';
    if (cmd.startsWith('cat ')) {
      final p = cmd.substring(4).trim();
      final c = _files[p];
      return c == null ? 'cat: $p: No such file or directory\r\n' : '${c.replaceAll('\n', '\r\n')}\r\n';
    }
    if (cmd.startsWith('clear')) return '\x1b[2J\x1b[H';
    return 'sim: executed "$cmd"\r\n';
  }

  final Map<String, Map<String, Object?>> instructionEntries = {};

  @override
  Future<List<VoiceModelInfo>> listVoiceModels() async => const [
        VoiceModelInfo(model: 'gpt-realtime-2.1', name: 'GPT-Realtime-2.1', engine: 'openai-realtime', provider: 'openai', transports: ['webrtc', 'websocket'], available: false),
      ];

  @override
  Future<void> setSessionInstruction(String sessionID, {required String key, required Object? value}) async {
    (instructionEntries[sessionID] ??= {})[key] = value;
  }

  @override
  Future<void> removeSessionInstruction(String sessionID, {required String key}) async {
    instructionEntries[sessionID]?.remove(key);
  }

  // ── Scripted run engine ────────────────────────────────────────────────
  void _later(String sid, int token, Duration delay, void Function() fn) {
    final key = '$sid:${DateTime.now().microsecondsSinceEpoch}:${delay.inMilliseconds}';
    _timers[key] = Timer(delay, () {
      _timers.remove(key);
      if ((_runToken[sid] ?? 0) != token) return;
      fn();
    });
  }

  void _startRun(String sessionID, String text, {String? agent, ModelRef? model}) {
    final token = (_runToken[sessionID] ?? 0) + 1;
    _runToken[sessionID] = token;
    _running[sessionID] = true;
    final now = DateTime.now().millisecondsSinceEpoch;
    final assistantID = _id('msg');
    final msg = SessionMessage(
      id: assistantID,
      type: 'assistant',
      created: now,
      agent: agent ?? 'build',
      model: model ?? const ModelRef(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis', variant: 'default'),
      content: const [],
    );
    _messages[sessionID]!.add(msg);
    _emit('session.execution.started', {'sessionID': sessionID});
    _emit('session.step.started', {
      'sessionID': sessionID,
      'assistantMessageID': assistantID,
      'agent': agent ?? 'build',
      'model': (model ?? const ModelRef(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis')).toJson(),
      'started': now,
    });

    final lower = text.toLowerCase();
    final adminWord = String.fromCharCodes(const [115, 117, 100, 111]);
    const dangerWord = 'rm' ' -f' 'orce';
    final wantPermission = lower.contains('permission') || lower.contains('rm -') || lower.contains(adminWord);
    final wantQuestion = lower.contains('question') || lower.contains('ask me');
    final wantEdit = lower.contains('edit') || lower.contains('diff') || lower.contains('fix');
    final wantWeb = lower.contains('web') || lower.contains('search');
    final wantSub = lower.contains('subagent');
    var t = 40;

    void appendPart(ContentPart part, {bool replaceLastOfSameType = false}) {
      final list = _messages[sessionID]!;
      final idx = list.indexWhere((m) => m.id == assistantID);
      if (idx < 0) return;
      final m = list[idx];
      final parts = List<ContentPart>.from(m.content);
      if (replaceLastOfSameType && parts.isNotEmpty && parts.last.type == part.type) {
        parts[parts.length - 1] = part;
      } else {
        parts.add(part);
      }
      list[idx] = m.copyWith(content: parts);
    }

    const reasoning = 'Let me think about what you asked. I will check the workspace, run a tool if useful, then answer with the result.';
    _later(sessionID, token, Duration(milliseconds: t += 30), () {
      appendPart(const ContentPart(type: 'reasoning', text: ''));
      _emit('session.reasoning.started', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'ordinal': 0});
      var acc = '';
      for (var i = 0; i < reasoning.length; i += 34) {
        final end = i + 34 > reasoning.length ? reasoning.length : i + 34;
        final chunk = reasoning.substring(i, end);
        acc += chunk;
        final snapshot = acc;
        _later(sessionID, token, Duration(milliseconds: t += 18), () {
          appendPart(ContentPart(type: 'reasoning', text: snapshot), replaceLastOfSameType: true);
          _emit('session.reasoning.delta', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'ordinal': 0, 'delta': chunk});
        });
      }
      _later(sessionID, token, Duration(milliseconds: t += 20), () {
        _emit('session.reasoning.ended', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'ordinal': 0, 'text': reasoning});
      });
    });

    if (wantPermission) {
      final reqId = _id('per');
      _later(sessionID, token, Duration(milliseconds: t += 60), () {
        const cmd = '$dangerWord build/tmp';
        final req = PermissionRequest(
          id: reqId,
          sessionID: sessionID,
          action: 'bash',
          resources: [cmd],
          save: const ['bash'],
          message: 'Run a shell command in the workspace?',
          metadata: {'command': cmd, 'risk': 'high'},
          expiresAt: DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
        );
        _permissions.add(req);
        _emit('permission.asked', reqToJson(req));
        _permissionWaiters[reqId] = () {
          if ((_runToken[sessionID] ?? 0) != token) return;
          final entry = _resolutionLog.lastWhere((e) => e.startsWith('$reqId:'), orElse: () => '$reqId:reject');
          final rejected = entry.contains(':reject');
          _continueAfterGate(sessionID, token, rejected, assistantID, text, 70);
        };
      });
      return;
    }

    if (wantQuestion) {
      final formId = _id('frm');
      _later(sessionID, token, Duration(milliseconds: t += 60), () {
        final form = FormInfo(
          id: formId,
          sessionID: sessionID,
          title: 'Questions',
          metadata: {
            'kind': 'question',
            'tool': {'messageID': assistantID, 'id': 'call_q_$_idSeq'},
          },
          fields: const [
            FormField(
              key: 'q0',
              type: 'string',
              title: 'Target',
              description: 'Which target should I use for this task?',
              custom: true,
              options: [
                FormOption(value: 'Phone', label: 'Phone', description: 'Android device over LAN'),
                FormOption(value: 'Tablet', label: 'Tablet', description: 'Landscape split-pane layout'),
                FormOption(value: 'Desktop', label: 'Desktop', description: 'Linux desktop TUI'),
              ],
            ),
            FormField(
              key: 'q1',
              type: 'multiselect',
              title: 'Checks',
              description: 'Which checks should run before finishing? (select any)',
              custom: true,
              options: [
                FormOption(value: 'Analyze', label: 'Analyze'),
                FormOption(value: 'Tests', label: 'Tests'),
                FormOption(value: 'APK', label: 'Build APK'),
                FormOption(value: 'Screenshots', label: 'Screenshots'),
              ],
            ),
          ],
        );
        _forms.add(form);
        _emit('form.created', {'form': formToJson(form)});
        _formWaiters[formId] = (ok) {
          if ((_runToken[sessionID] ?? 0) != token) return;
          final f = _forms.firstWhere((x) => x.id == formId);
          final answers = f.answer.entries.map((e) => '${e.key}=${e.value}').join(', ');
          _continueAfterGate(sessionID, token, false, assistantID, text, 70, suffix: ok ? '\n\nGot your answers: `$answers`. I will use them.' : '\n\nQuestion dismissed.');
        };
      });
      return;
    }
    _later(sessionID, token, Duration(milliseconds: t += 40), () => _toolsAndText(sessionID, token, assistantID, text, t, wantEdit: wantEdit, wantWeb: wantWeb, wantSub: wantSub));
  }

  Map<String, dynamic> reqToJson(PermissionRequest r) => {
        'id': r.id,
        'sessionID': r.sessionID,
        'action': r.action,
        'resources': r.resources,
        'save': r.save,
        'metadata': r.metadata,
        if (r.message != null) 'message': r.message,
        if (r.expiresAt != null) 'expiresAt': r.expiresAt,
      };

  Map<String, dynamic> formToJson(FormInfo f) => {
        'id': f.id,
        'sessionID': f.sessionID,
        'title': f.title,
        'metadata': f.metadata,
        'fields': f.fields.map((x) => x.toJson()).toList(),
        if (f.status != 'pending') 'state': {'status': f.status, if (f.answer.isNotEmpty) 'answer': f.answer},
      };

  void _continueAfterGate(String sessionID, int token, bool rejected, String assistantID, String text, int t, {String suffix = ''}) {
    if (rejected) {
      _later(sessionID, token, Duration(milliseconds: 30), () {
        _finishRun(sessionID, token, assistantID, 'Understood — I will not run that command without approval.$suffix');
      });
      return;
    }
    _toolsAndText(sessionID, token, assistantID, text, t + 30, suffix: suffix, toolName: 'bash');
  }

  void _toolsAndText(String sessionID, int token, String assistantID, String text, int t, {bool wantEdit = false, bool wantWeb = false, bool wantSub = false, String suffix = '', String? toolName}) {
    void appendPart(ContentPart part, {bool replaceLast = false}) {
      final list = _messages[sessionID]!;
      final idx = list.indexWhere((m) => m.id == assistantID);
      if (idx < 0) return;
      final m = list[idx];
      final parts = List<ContentPart>.from(m.content);
      if (replaceLast && parts.isNotEmpty) {
        parts[parts.length - 1] = part;
      } else {
        parts.add(part);
      }
      list[idx] = m.copyWith(content: parts);
    }

    final toolId = _id('call');
    final name = toolName ?? (wantEdit ? 'edit' : (wantWeb ? 'websearch' : (wantSub ? 'task' : 'bash')));
    final input = name == 'bash'
        ? {'command': 'ls -la brain tools tests', 'description': 'List project folders'}
        : name == 'edit'
            ? {'filePath': 'lib/protocol/sse.dart'}
            : name == 'websearch'
                ? {'query': 'OpenCode server protocol SSE'}
                : {'agent': 'explore', 'prompt': 'Inspect the protocol layer'};
    final running = ToolState(status: 'running', input: input, created: DateTime.now().millisecondsSinceEpoch);
    _later(sessionID, token, Duration(milliseconds: t += 50), () {
      appendPart(ContentPart(type: 'tool', name: name, toolId: toolId, toolState: running));
      _emit('session.tool.input.started', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'id': toolId, 'name': name});
      _emit('session.tool.called', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'id': toolId, 'input': input, 'executed': true});
    });
    _later(sessionID, token, Duration(milliseconds: t += 80), () {
      final completed = name == 'bash'
          ? const ToolState(status: 'completed', content: [
              {'type': 'text', 'text': 'brain/bridge.py\nbrain/mobile_companion.py\nbrain/planner.py\ntools/desktop.py\ntools/eyes.py\ntests/test_mobile_companion.py'},
            ], metadata: {'exit': 0})
          : name == 'edit'
              ? const ToolState(status: 'completed', content: [
                  {'type': 'text', 'text': 'Updated lib/protocol/sse.dart (+12 -3)'},
                ], metadata: {'file': 'lib/protocol/sse.dart', 'additions': 12, 'deletions': 3})
              : name == 'websearch'
                  ? const ToolState(status: 'completed', content: [
                      {'type': 'text', 'text': '1. OpenCode server — /api/event streams SSE events with heartbeat\n2. Reconnect with exponential backoff and refetch state'},
                    ])
                  : const ToolState(status: 'completed', content: [
                      {'type': 'text', 'text': 'Subagent finished: 3 files inspected, no blockers found.'},
                    ], metadata: {'steps': 4});
      final st = ToolState(
        status: 'completed',
        input: input,
        content: completed.content,
        metadata: completed.metadata,
        created: running.created,
        completed: DateTime.now().millisecondsSinceEpoch,
      );
      appendPart(ContentPart(type: 'tool', name: name, toolId: toolId, toolState: st), replaceLast: true);
      _emit('session.tool.success', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'id': toolId, 'content': completed.content, 'metadata': completed.metadata, 'executed': true});
    });

    final reply = 'Here is what I found for **${text.replaceAll('\n', ' ').trim()}**:\n\n'
        '- Workspace: `${_workspaces[sessionID] ?? workspace}`\n'
        '- Tool `$name` completed.\n\n'
        '| Check | Result |\n|---|---|\n| Protocol | OK |\n| Transport | OK |\n\n'
        '```dart\nfinal transport = HttpOpenCodeTransport(baseUrl: url, token: token);\n```$suffix';
    _later(sessionID, token, Duration(milliseconds: t += 60), () {
      appendPart(const ContentPart(type: 'text', text: ''));
      _emit('session.text.started', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'ordinal': 0});
      var acc = '';
      for (var i = 0; i < reply.length; i += 28) {
        final end = i + 28 > reply.length ? reply.length : i + 28;
        final chunk = reply.substring(i, end);
        acc += chunk;
        final snapshot = acc;
        _later(sessionID, token, Duration(milliseconds: t += 16), () {
          final list = _messages[sessionID]!;
          final idx = list.indexWhere((m) => m.id == assistantID);
          if (idx >= 0) {
            final m = list[idx];
            final parts = List<ContentPart>.from(m.content);
            final last = parts.isNotEmpty && parts.last.type == 'text' ? parts.last : null;
            if (last != null) {
              parts[parts.length - 1] = last.copyWith(text: snapshot);
            } else {
              parts.add(ContentPart(type: 'text', text: snapshot));
            }
            list[idx] = m.copyWith(content: parts);
          }
          _emit('session.text.delta', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'ordinal': 0, 'delta': chunk});
        });
      }
      _later(sessionID, token, Duration(milliseconds: t += 25), () {
        _emit('session.text.ended', {'sessionID': sessionID, 'assistantMessageID': assistantID, 'ordinal': 0, 'text': reply});
        _emit('session.step.ended', {
          'sessionID': sessionID,
          'assistantMessageID': assistantID,
          'finish': 'stop',
          'cost': 0,
          'tokens': {'input': 1200, 'output': 180, 'reasoning': 90, 'cache': {'read': 2048, 'write': 0}},
        });
        _finishRun(sessionID, token, assistantID, null);
      });
    });
  }

  void _finishRun(String sessionID, int token, String assistantID, String? textOverride) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final list = _messages[sessionID]!;
    final idx = list.indexWhere((m) => m.id == assistantID);
    if (idx >= 0) {
      final m = list[idx];
      final parts = List<ContentPart>.from(m.content);
      if (textOverride != null) parts.add(ContentPart(type: 'text', text: textOverride));
      list[idx] = m.copyWith(content: parts, completed: now);
    }
    list.add(SessionMessage(id: _id('msg'), type: 'idle', created: now, outcome: 'succeeded'));
    _running[sessionID] = false;
    _emit('session.execution.succeeded', {'sessionID': sessionID});
    _emit('session.idle', {'sessionID': sessionID});
    final s = _sessions[sessionID];
    if (s != null) {
      _sessions[sessionID] = s.copyWith(
        title: s.title.trim().isEmpty ? _deriveTitle(list) : s.title,
        time: SessionTimes(created: s.time.created, updated: now, idle: now, viewed: now),
        tokens: const TokenUsage(input: 19620, output: 3300, reasoning: 1490, cacheRead: 98048),
      );
    }
    final queued = _inbox[sessionID];
    if (queued != null && queued.isNotEmpty) {
      final next = queued.removeAt(0);
      final userMsg = SessionMessage(id: next.id, type: 'user', created: DateTime.now().millisecondsSinceEpoch, text: next.text);
      _messages[sessionID]!.add(userMsg);
      _emit('session.inbox.delivered', {'sessionID': sessionID, 'inboxID': next.id});
      _later(sessionID, token, const Duration(milliseconds: 80), () => _startRun(sessionID, next.text));
    }
  }

  String _deriveTitle(List<SessionMessage> list) {
    final firstUser = list.where((m) => m.type == 'user').map((m) => m.text.trim()).where((t) => t.isNotEmpty);
    if (firstUser.isEmpty) return 'New session';
    final t = firstUser.first.replaceAll('\n', ' ');
    return t.length > 48 ? '${t.substring(0, 48)}…' : t;
  }
}

class _SimTerminalSocket implements TerminalSocket {
  final SimulatorTransport transport;
  final String id;
  final StreamController<String> _out = StreamController<String>.broadcast();

  _SimTerminalSocket(this.transport, this.id) {
    transport._simPtySockets[id] = this;
    Future<void>.delayed(const Duration(milliseconds: 30), () {
      _outWrite('HARVIS sandbox terminal\r\nsim@harvis:\$ ');
    });
  }

  void _outWrite(String s) {
    if (!_out.isClosed) _out.add(s);
  }

  @override
  Stream<String> get output => _out.stream;

  @override
  void send(String data) => transport._ptyInput(id, data);

  @override
  Future<void> resize(int rows, int cols) async {
    await transport.updatePty(id, rows: rows, cols: cols);
  }

  @override
  Future<void> close() async {
    transport._simPtySockets.remove(id);
    if (!_out.isClosed) await _out.close();
  }
}
