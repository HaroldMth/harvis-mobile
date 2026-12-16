import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/companion.dart';
import '../protocol/http_transport.dart';
import '../protocol/models.dart';
import '../protocol/simulator_transport.dart';
import '../protocol/sse.dart';
import '../protocol/transport.dart';
import '../services/platform_services.dart';
import 'profiles.dart';
import 'settings.dart';

enum ConnectionPhase { booting, unpaired, connecting, ready, offline, protocolMismatch, revoked, tlsMismatch, failure }

class AppNotification {
  final int id;
  final String title;
  final String body;
  final DateTime time;
  final String? sessionId;
  final String kind;
  bool read;
  AppNotification({required this.id, required this.title, required this.body, required this.time, this.sessionId, this.kind = 'info', this.read = false});
}

class PairingResult {
  final bool ok;
  final String? errorTag;
  final String? errorMessage;
  final String? expectedFingerprint;
  final String? actualFingerprint;
  final ConnectionProfile? profile;
  const PairingResult.ok(this.profile)
      : ok = true,
        errorTag = null,
        errorMessage = null,
        expectedFingerprint = null,
        actualFingerprint = null;
  const PairingResult.error(this.errorTag, this.errorMessage, {this.expectedFingerprint, this.actualFingerprint})
      : ok = false,
        profile = null;
}

class _PendingPair {
  final String url;
  final String name;
  final String? token;
  final String? code;
  final String? fingerprint;
  final String? companionUrl;
  final String? companionCode;
  const _PendingPair({required this.url, required this.name, this.token, this.code, this.fingerprint, this.companionUrl, this.companionCode});
}

/// Application state: profiles, connection lifecycle, sessions, message
/// cache, live event reducer, permissions/forms, drafts and outbox.
class HarvController extends ChangeNotifier {
  final AppSettings settings;
  final ProfileStore profileStore;
  final PlatformServices services;

  HarvController({required this.settings, required this.profileStore, PlatformServices? services}) : services = services ?? DeviceServices();

  /// Test constructor: attaches a transport (e.g. SimulatorTransport) right
  /// away without touching secure storage.
  HarvController.test({required this.settings, PlatformServices? services, OpenCodeTransport? transport, ConnectionProfile? profile})
      : profileStore = MemoryProfileStore(),
        services = services ?? NoopServices(),
        _injectedTransport = transport,
        _injectedProfile = profile;

  OpenCodeTransport? _injectedTransport;
  ConnectionProfile? _injectedProfile;

  ConnectionPhase phase = ConnectionPhase.booting;
  String? phaseMessage;
  ServerInfo? serverInfo;
  String workspace = '/home/harold/HARVIS';
  List<ConnectionProfile> profiles = [];
  ConnectionProfile? profile;
  OpenCodeTransport? _transport;
  HarvCompanionClient? companion;
  bool get hasCompanion => companion != null;
  OpenCodeTransport? get transport => _transport;
  bool get isSandbox => _transport?.isSimulator ?? false;
  bool get isOffline => phase == ConnectionPhase.offline;

  // Event stream
  SseReconnector? _reconnector;
  bool eventConnected = false;
  int reconnectAttempt = 0;

  // Sessions & messages
  List<SessionInfo> sessions = [];
  List<SessionInfo> archivedSessions = [];
  bool sessionsLoading = false;
  String sessionSearch = '';
  String? activeSessionId;
  final Map<String, List<SessionMessage>> _messages = {};
  final Map<String, bool> _messagesLoading = {};
  final Set<String> runningSessions = {};
  final Set<String> _optimisticIds = {};

  // Live turn overlay (per session)
  final Map<String, String> _liveText = {};
  final Map<String, String> _liveReasoning = {};
  final Map<String, String> _liveAssistantId = {};
  final Map<String, int> turnStartedAt = {};

  // Pending human input
  List<PermissionRequest> permissions = [];
  final Map<String, String> resolvedPermissions = {};
  List<FormInfo> forms = [];
  final Map<String, bool> _replyInFlight = {};

  // Active session data
  List<InboxItem> inbox = [];
  ContextUsage? contextUsage;
  List<FileDiffInfo> sessionDiffs = [];
  List<String> redoStack = [];

  // Catalog & repo
  List<ModelInfo> models = [];
  List<AgentInfo> agents = [];
  List<ProviderInfo> providers = [];
  List<McpServerInfo> mcpServers = [];
  List<SkillInfo> skills = [];
  List<CommandInfo> commands = [];
  SessionStats? stats;
  VcsInfo vcsInfo = const VcsInfo();
  List<VcsFileStatus> vcsStatus = [];
  List<WorktreeInfo> worktrees = [];
  List<SavedPermission> savedPermissions = [];
  List<FileDiffInfo> vcsDiffs = [];
  String vcsDiffMode = 'working';

  // Composer status
  final Map<String, String> sendStatus = {};
  String? lastError;
  PairingResult? lastPairingError;

  // Notifications
  final List<AppNotification> notifications = [];
  int _notifSeq = 0;
  int get unreadNotifications => notifications.where((n) => !n.read).length;

  Timer? _refetchTimer;
  final Set<String> _dirtySessions = {};
  bool _disposed = false;
  _PendingPair? _pendingPair;

  bool get isPaired => profile != null;

  List<SessionInfo> get visibleSessions {
    final q = sessionSearch.trim().toLowerCase();
    var list = sessions.where((s) => !s.archived).toList();
    if (q.isNotEmpty) {
      list = list.where((s) => s.title.toLowerCase().contains(q) || s.directory.toLowerCase().contains(q)).toList();
    }
    list.sort((a, b) {
      final pa = settings.isPinned(a.id);
      final pb = settings.isPinned(b.id);
      if (pa != pb) return pa ? -1 : 1;
      final ta = a.time.updated > 0 ? a.time.updated : a.time.created;
      final tb = b.time.updated > 0 ? b.time.updated : b.time.created;
      return tb.compareTo(ta);
    });
    return list;
  }

  SessionInfo? get activeSession {
    final id = activeSessionId;
    if (id == null) return null;
    for (final s in sessions) {
      if (s.id == id) return s;
    }
    for (final s in archivedSessions) {
      if (s.id == id) return s;
    }
    return null;
  }

  bool isRunning(String sessionId) => runningSessions.contains(sessionId);
  bool get activeRunning => activeSessionId != null && runningSessions.contains(activeSessionId!);
  bool messagesLoading(String sessionId) => _messagesLoading[sessionId] ?? false;

  int pendingPermissionCountFor(String sessionId) => permissions.where((p) => p.sessionID == sessionId).length;
  int pendingFormCountFor(String sessionId) => forms.where((f) => f.sessionID == sessionId).length;
  int get mcpConnectedCount => mcpServers.where((m) => m.isConnected).length;

  Future<void> init() async {
    if (_injectedTransport != null) {
      final p = _injectedProfile ??
          const ConnectionProfile(id: 'sandbox', name: 'Sandbox', baseUrl: 'sandbox://harvis', token: 'sandbox', isSandbox: true);
      profiles = [p];
      await _attach(_injectedTransport!, p);
      _injectedTransport = null;
      return;
    }
    await services.init();
    profiles = await profileStore.load();
    if (profiles.isEmpty) {
      phase = ConnectionPhase.unpaired;
      _notify();
      return;
    }
    final lastId = settings.lastProfileId;
    final chosen = profiles.firstWhere((p) => p.id == lastId, orElse: () => profiles.first);
    await connectProfile(chosen);
  }

  Future<void> connectProfile(ConnectionProfile p) async {
    phase = ConnectionPhase.connecting;
    phaseMessage = null;
    notifyListeners();
    final OpenCodeTransport t = p.isSandbox
        ? SimulatorTransport(workspace: p.workspace)
        : HttpOpenCodeTransport(baseUrl: p.baseUrl, token: p.token, pinnedFingerprint: p.fingerprint);
    await _attach(t, p);
  }

  Future<void> _disposeTransport() async {
    _reconnector?.stop();
    _reconnector = null;
    _refetchTimer?.cancel();
    _refetchTimer = null;
    await _transport?.dispose();
    _transport = null;
    await companion?.dispose();
    companion = null;
  }

  Future<void> _attach(OpenCodeTransport t, ConnectionProfile p) async {
    await _disposeTransport();
    _transport = t;
    profile = p;
    if (p.workspace.isNotEmpty) {
      workspace = p.workspace;
      if (settings.workspace != p.workspace) settings.setWorkspace(p.workspace);
    } else {
      workspace = settings.workspace;
    }
    runningSessions.clear();
    _liveText.clear();
    _liveReasoning.clear();
    _liveAssistantId.clear();
    permissions = [];
    forms = [];
    resolvedPermissions.clear();
    if (p.companionUrl != null && p.companionUrl!.isNotEmpty && p.companionToken != null && p.companionToken!.isNotEmpty) {
      companion = HarvCompanionClient(baseUrl: p.companionUrl!, token: p.companionToken!);
    }
    try {
      serverInfo = await t.info();
      phase = ConnectionPhase.ready;
      settings.setLastProfile(p.id);
      await _startEvents();
      await refreshAll();
    } on TransportException catch (e) {
      _applyTransportError(e, initial: true);
    } catch (e) {
      phase = ConnectionPhase.failure;
      phaseMessage = 'Unexpected error: $e';
    }
    _notify();
  }

  Future<void> _startEvents() async {
    final t = _transport;
    if (t == null) return;
    eventConnected = false;
    reconnectAttempt = 0;
    _reconnector = SseReconnector(
      connect: t.events,
      backoff: Backoff(base: const Duration(milliseconds: 300), cap: const Duration(seconds: 12)),
      shouldReconnect: () => phase != ConnectionPhase.revoked && phase != ConnectionPhase.protocolMismatch && phase != ConnectionPhase.unpaired,
      onConnected: () async {
        eventConnected = true;
        reconnectAttempt = 0;
        await catchUpSync();
      },
      onEvent: _handleEvent,
      onReconnecting: (n) {
        reconnectAttempt = n;
        eventConnected = false;
        _notify();
      },
      onError: (e, attempt) {
        if (e is TransportException) {
          if (e.isUnauthorized || e.isProtocol) {
            _applyTransportError(e, initial: false);
          } else if (e.isNetwork && phase == ConnectionPhase.ready) {
            phase = ConnectionPhase.offline;
            phaseMessage = 'Connection lost. Showing cached sessions (read-only).';
            _notify();
          }
        }
      },
    )..start();
  }

  /// Runs after every (re)connect: refreshes state so events missed while
  /// disconnected are recovered.
  Future<void> catchUpSync() async {
    if (phase == ConnectionPhase.offline) {
      phase = ConnectionPhase.ready;
      phaseMessage = null;
    }
    _notify();
    await refreshSessions();
    await refreshCatalog();
    if (activeSessionId != null) {
      await refreshActiveSession();
    }
    await _flushOfflineOutbox();
    _notify();
  }

  void _applyTransportError(TransportException e, {required bool initial}) {
    lastError = e.message;
    if (e.isUnauthorized) {
      phase = ConnectionPhase.revoked;
      phaseMessage = 'This device was revoked or the password changed. Pair again.';
      _reconnector?.stop();
    } else if (e.isProtocol) {
      phase = ConnectionPhase.protocolMismatch;
      phaseMessage = 'Protocol mismatch: ${e.message}';
      _reconnector?.stop();
    } else if (e.isNetwork) {
      phase = ConnectionPhase.offline;
      phaseMessage = sessions.isNotEmpty || !initial ? 'Desktop unreachable. Read-only mode with queued prompts.' : 'Desktop unreachable: ${e.message}';
      _loadCachedSessions();
      _loadCachedActive();
    } else {
      phase = ConnectionPhase.failure;
      phaseMessage = e.message;
      _reconnector?.stop();
    }
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnector?.stop();
    _refetchTimer?.cancel();
    _transport?.dispose();
    companion?.dispose();
    super.dispose();
  }

  // ── Pairing ────────────────────────────────────────────────────────────
  Future<PairingResult> pair({
    required String url,
    String? code,
    String? token,
    String? fingerprint,
    bool trustNewFingerprint = false,
    String name = 'Desktop',
    String? companionUrl,
    String? companionCode,
  }) async {
    lastPairingError = null;
    phase = ConnectionPhase.connecting;
    phaseMessage = 'Checking desktop…';
    _notify();
    final base = normalizeBaseUrl(url);
    final uri = Uri.tryParse(base);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty || uri.host.contains(' ') || base.contains(' ')) {
      phase = ConnectionPhase.unpaired;
      lastPairingError = const PairingResult.error('InvalidUrl', 'Enter an http(s) URL such as http://192.168.1.20:18791 or https://desktop.ts.net');
      _notify();
      return lastPairingError!;
    }

    String? pin;
    if (uri.scheme == 'https') {
      String? actual;
      try {
        actual = await HttpOpenCodeTransport.probeTlsFingerprint(base);
      } catch (e) {
        phase = ConnectionPhase.unpaired;
        lastPairingError = PairingResult.error('TlsError', 'TLS handshake failed: $e');
        _notify();
        return lastPairingError!;
      }
      final existing = _profileForUrl(base);
      final expected = fingerprint?.isNotEmpty == true ? fingerprint : existing?.fingerprint;
      if (actual == null) {
        phase = ConnectionPhase.unpaired;
        lastPairingError = const PairingResult.error('TlsError', 'No TLS certificate presented');
        _notify();
        return lastPairingError!;
      }
      if (expected != null && expected.isNotEmpty && expected != actual && !trustNewFingerprint) {
        _pendingPair = _PendingPair(url: base, name: name, token: token, code: code, fingerprint: expected, companionUrl: companionUrl, companionCode: companionCode);
        phase = ConnectionPhase.tlsMismatch;
        phaseMessage = 'The desktop certificate fingerprint does not match the pinned value.';
        lastPairingError = PairingResult.error('TlsFingerprintMismatch', 'Certificate fingerprint mismatch', expectedFingerprint: expected, actualFingerprint: actual);
        _notify();
        return lastPairingError!;
      }
      pin = actual;
    }

    String? resolvedToken = token;
    if (resolvedToken == null || resolvedToken.isEmpty) {
      if (code == null || code.trim().isEmpty) {
        phase = ConnectionPhase.unpaired;
        lastPairingError = const PairingResult.error('PairingCodeRequired', 'Enter the 6-digit pairing code');
        _notify();
        return lastPairingError!;
      }
      final probe = HttpOpenCodeTransport(baseUrl: base, token: '', pinnedFingerprint: pin);
      try {
        resolvedToken = await probe.redeemPairCode(code);
      } on TransportException catch (e) {
        await probe.dispose();
        phase = ConnectionPhase.unpaired;
        final tag = e.isNetwork ? 'Unreachable' : (e.kind == TransportErrorKind.rateLimited ? 'RateLimited' : (e.tag ?? 'PairingInvalid'));
        lastPairingError = PairingResult.error(tag, e.isNetwork ? 'Cannot reach desktop at $base' : e.message);
        _notify();
        return lastPairingError!;
      } catch (e) {
        await probe.dispose();
        phase = ConnectionPhase.unpaired;
        lastPairingError = PairingResult.error('Unreachable', 'Cannot reach desktop: $e');
        _notify();
        return lastPairingError!;
      }
      await probe.dispose();
    }

    final existing = _profileForUrl(base);
    final id = existing?.id ?? 'p_${base.hashCode.abs()}_${DateTime.now().millisecondsSinceEpoch}';
    var p = ConnectionProfile(
      id: id,
      name: name.trim().isEmpty ? (existing?.name ?? 'Desktop') : name.trim(),
      baseUrl: base,
      token: resolvedToken,
      fingerprint: pin ?? existing?.fingerprint,
      companionUrl: companionUrl ?? existing?.companionUrl,
      companionToken: existing?.companionToken,
      workspace: existing?.workspace ?? settings.workspace,
    );

    final client = HttpOpenCodeTransport(baseUrl: base, token: resolvedToken, pinnedFingerprint: p.fingerprint);
    try {
      await client.info();
    } on TransportException catch (e) {
      await client.dispose();
      lastError = e.message;
      if (e.isProtocol) {
        phase = ConnectionPhase.protocolMismatch;
        phaseMessage = 'Protocol mismatch: ${e.message}';
        lastPairingError = PairingResult.error('ProtocolMismatch', e.message);
        _notify();
        return lastPairingError!;
      }
      phase = ConnectionPhase.unpaired;
      final tag = e.isUnauthorized ? 'RevokedAuth' : (e.isNetwork ? 'Unreachable' : 'Error');
      lastPairingError = PairingResult.error(tag, e.isNetwork ? 'Cannot reach desktop at $base' : e.message);
      _notify();
      return lastPairingError!;
    }

    if (companionUrl != null && companionUrl.trim().isNotEmpty && companionCode != null && companionCode.trim().isNotEmpty) {
      try {
        final cc = HarvCompanionClient(baseUrl: companionUrl.trim(), token: '');
        final ct = await cc.pair(companionCode.trim(), name);
        await cc.dispose();
        if (ct.isNotEmpty) p = p.copyWith(companionUrl: normalizeBaseUrl(companionUrl), companionToken: ct);
      } catch (_) {
        // Companion is optional; pairing with OpenCode still succeeds.
      }
    }

    profiles = [...profiles.where((x) => x.id != p.id), p];
    await profileStore.save(profiles);
    _pendingPair = null;
    await client.dispose();
    await _attach(HttpOpenCodeTransport(baseUrl: base, token: p.token, pinnedFingerprint: p.fingerprint), p);
    return PairingResult.ok(p);
  }

  ConnectionProfile? _profileForUrl(String base) {
    for (final p in profiles) {
      if (p.baseUrl == base) return p;
    }
    return null;
  }

  Future<PairingResult> confirmFingerprint() async {
    final pending = _pendingPair;
    if (pending == null) return const PairingResult.error('NoPendingPairing', 'Nothing to confirm');
    return pair(
      url: pending.url,
      code: pending.code,
      token: pending.token,
      trustNewFingerprint: true,
      name: pending.name,
      companionUrl: pending.companionUrl,
      companionCode: pending.companionCode,
    );
  }

  Future<PairingResult> pairSandbox({String name = 'Sandbox'}) async {
    final existing = profiles.where((p) => p.isSandbox).toList();
    final p = existing.isNotEmpty
        ? existing.first
        : ConnectionProfile(id: 'sandbox', name: name, baseUrl: 'sandbox://harvis', token: 'sandbox', workspace: settings.workspace, isSandbox: true);
    profiles = [...profiles.where((x) => x.id != p.id), p];
    await profileStore.save(profiles);
    await connectProfile(p);
    return PairingResult.ok(p);
  }

  Future<void> switchProfile(String id) async {
    final p = profiles.firstWhere((x) => x.id == id, orElse: () => profile!);
    if (profile?.id == p.id && phase == ConnectionPhase.ready) return;
    await connectProfile(p);
  }

  Future<void> removeProfile(String id) async {
    profiles = profiles.where((p) => p.id != id).toList();
    await profileStore.save(profiles);
    if (profile?.id == id) {
      await _disposeTransport();
      profile = null;
      serverInfo = null;
      sessions = [];
      archivedSessions = [];
      activeSessionId = null;
      _messages.clear();
      permissions = [];
      forms = [];
      inbox = [];
      eventConnected = false;
      phase = ConnectionPhase.unpaired;
      _notify();
    } else {
      _notify();
    }
  }

  Future<void> renameProfile(String id, String name) async {
    profiles = profiles.map((p) => p.id == id ? p.copyWith(name: name) : p).toList();
    if (profile?.id == id) profile = profile!.copyWith(name: name);
    await profileStore.save(profiles);
    _notify();
  }

  Future<void> updateProfileWorkspace(String dir) async {
    final p = profile;
    if (p == null) return;
    profiles = profiles.map((x) => x.id == p.id ? x.copyWith(workspace: dir) : x).toList();
    profile = p.copyWith(workspace: dir);
    await profileStore.save(profiles);
  }

  /// Leaves a full-screen error state and tries the active profile again.
  Future<void> retryConnection() async {
    final p = profile;
    if (p != null) {
      await connectProfile(p);
    } else {
      phase = ConnectionPhase.unpaired;
      _notify();
    }
  }

  /// Returns to the pairing flow from revoked/protocol error screens.
  Future<void> signOutToPairing() async {
    await _disposeTransport();
    profile = null;
    serverInfo = null;
    sessions = [];
    activeSessionId = null;
    _messages.clear();
    permissions = [];
    forms = [];
    inbox = [];
    eventConnected = false;
    phase = ConnectionPhase.unpaired;
    phaseMessage = null;
    lastError = null;
    _notify();
  }

  // ── Caching (offline read-only mode) ───────────────────────────────────
  String _sessionsCacheKey(String profileId) => 'harvis.cache.sessions.$profileId';
  String _messagesCacheKey(String sessionId) => 'harvis.cache.msgs.$sessionId';
  String _activeCacheKey(String profileId) => 'harvis.cache.active.$profileId';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<void> _cacheSessions() async {
    final p = profile;
    if (p == null) return;
    try {
      final prefs = await _prefs;
      await prefs.setString(_sessionsCacheKey(p.id), jsonEncode(sessions.map((s) => s.toJson()).toList()));
      if (activeSessionId != null) await prefs.setString(_activeCacheKey(p.id), activeSessionId!);
    } catch (_) {}
  }

  Future<void> _cacheMessages(String sessionId) async {
    try {
      final prefs = await _prefs;
      final list = _messages[sessionId] ?? const [];
      await prefs.setString(_messagesCacheKey(sessionId), jsonEncode(list.map((m) => m.toJson()).toList()));
    } catch (_) {}
  }

  void _loadCachedSessions() {
    final p = profile;
    if (p == null) return;
    _prefs.then((prefs) {
      try {
        final raw = prefs.getString(_sessionsCacheKey(p.id));
        if (raw != null && sessions.isEmpty) {
          sessions = (jsonDecode(raw) as List).map((e) => SessionInfo.fromJson(asMap(e))).toList();
          _notify();
        }
        final active = prefs.getString(_activeCacheKey(p.id));
        if (active != null && activeSessionId == null) {
          activeSessionId = active;
          _loadCachedActive();
        }
      } catch (_) {}
    });
  }

  void _loadCachedActive() {
    final id = activeSessionId;
    if (id == null) return;
    _prefs.then((prefs) {
      try {
        final raw = prefs.getString(_messagesCacheKey(id));
        if (raw != null && (_messages[id] == null || _messages[id]!.isEmpty)) {
          _messages[id] = (jsonDecode(raw) as List).map((e) => SessionMessage.fromJson(asMap(e))).toList();
          _notify();
        }
      } catch (_) {}
    });
  }

  // ── Refresh ────────────────────────────────────────────────────────────
  Future<void> refreshAll() async {
    await refreshSessions();
    await refreshCatalog();
    if (activeSessionId != null) await refreshActiveSession();
  }

  Future<void> refreshSessions({String? search}) async {
    final t = _transport;
    if (t == null) return;
    sessionsLoading = true;
    if (search != null) sessionSearch = search;
    _notify();
    try {
      final all = await t.listSessions(directory: workspace);
      sessions = all.where((s) => !s.archived).toList();
      archivedSessions = all.where((s) => s.archived).toList();
      if (phase == ConnectionPhase.offline) phase = ConnectionPhase.ready;
      sessionsLoading = false;
      await _cacheSessions();
      _notify();
    } on TransportException catch (e) {
      sessionsLoading = false;
      if (e.isNetwork) {
        _loadCachedSessions();
        _notify();
      } else if (e.isUnauthorized || e.isProtocol) {
        _applyTransportError(e, initial: false);
      } else {
        lastError = e.message;
        _notify();
      }
    }
  }

  Future<void> refreshCatalog() async {
    final t = _transport;
    if (t == null) return;
    final dir = workspace;
    Future<List<T>> safe<T>(Future<List<T>> Function() fn, List<T> fallback) async {
      try {
        return await fn();
      } on TransportException catch (e) {
        if (e.isUnauthorized || e.isProtocol) rethrow;
        return fallback;
      }
    }

    try {
      final results = await Future.wait([
        safe<ModelInfo>(() async {
          final m = await t.listModels(directory: dir);
          if (m.isNotEmpty) return m;
          final provs = await t.listProviders(directory: dir);
          return provs.expand((p) => p.models).toList();
        }, models),
        safe<AgentInfo>(() => t.listAgents(directory: dir), agents),
        safe<McpServerInfo>(() => t.listMcp(directory: dir), mcpServers),
        safe<SkillInfo>(() => t.listSkills(directory: dir), skills),
        safe<CommandInfo>(() => t.listCommands(directory: dir), commands),
      ]);
      models = results[0] as List<ModelInfo>;
      agents = results[1] as List<AgentInfo>;
      mcpServers = results[2] as List<McpServerInfo>;
      skills = results[3] as List<SkillInfo>;
      commands = results[4] as List<CommandInfo>;
      if (models.isEmpty) {
        final provs = await safe<ProviderInfo>(() => t.listProviders(directory: dir), providers);
        providers = provs;
        models = provs.expand((p) => p.models).toList();
      }
      if (models.isEmpty) {
        models = const [
          ModelInfo(id: 'deepseek-v4.1-flash-1017', providerID: 'harvis', name: 'DeepSeek V4.1 Flash (HARVIS DL Pool)', contextLimit: 1000000, outputLimit: 65536),
          ModelInfo(id: 'harvis-auto', providerID: 'harvis', name: 'HARVIS Auto Router (DL -> Groq -> Gemini)', contextLimit: 128000, outputLimit: 8192),
          ModelInfo(id: 'gpt-oss-120b', providerID: 'harvis', name: 'GPT-OSS 120B (Groq)', contextLimit: 128000, outputLimit: 8192),
        ];
      }
      try {
        stats = await t.stats();
      } catch (_) {}
      try {
        vcsInfo = await t.vcs(directory: dir);
        vcsStatus = await t.vcsStatus(directory: dir);
      } catch (_) {}
      _notify();
    } on TransportException catch (e) {
      if (e.isUnauthorized || e.isProtocol) _applyTransportError(e, initial: false);
    } catch (_) {}
  }

  Future<void> refreshActiveSession() async {
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) return;
    _messagesLoading[id] = true;
    _notify();
    try {
      final msgs = await t.messages(id, limit: 200, order: 'asc');
      _messages[id] = msgs;
      _messagesLoading[id] = false;
      try {
        final perms = await t.listSessionPermissions(id);
        permissions = [...permissions.where((p) => p.sessionID != id), ...perms];
      } catch (_) {}
      try {
        forms = await t.listForms(id);
      } catch (_) {}
      try {
        inbox = await t.inbox(id);
      } catch (_) {}
      try {
        contextUsage = await t.contextUsage(id);
      } catch (_) {
        final s = activeSession;
        if (s != null) {
          final limit = models.where((m) => m.id == s.model?.id).map((m) => m.contextLimit).fold<int>(0, (a, b) => b > 0 ? b : a);
          contextUsage = ContextUsage.fromSession(s, limit: limit);
        }
      }
      _cacheMessages(id);
      _notify();
    } on TransportException catch (e) {
      _messagesLoading[id] = false;
      if (e.isUnauthorized || e.isProtocol) {
        _applyTransportError(e, initial: false);
      } else if (e.isNetwork) {
        _loadCachedActive();
        _notify();
      } else {
        lastError = e.message;
        _notify();
      }
    }
  }

  Future<void> refreshContextUsage() async {
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) return;
    try {
      contextUsage = await t.contextUsage(id);
      _notify();
    } catch (_) {}
  }

  Future<void> refreshInbox() async {
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) return;
    try {
      inbox = await t.inbox(id);
      _notify();
    } catch (_) {}
  }

  Future<void> changeWorkspace(String dir) async {
    final trimmed = dir.trim();
    if (trimmed.isEmpty) return;
    workspace = trimmed;
    settings.setWorkspace(trimmed);
    await updateProfileWorkspace(trimmed);
    activeSessionId = null;
    _messages.clear();
    await refreshSessions();
    await refreshCatalog();
    _notify();
  }

  // ── Event handling ─────────────────────────────────────────────────────
  void _handleEvent(SessionEvent e) {
    final sid = e.sessionID;
    final active = activeSessionId;
    switch (e.type) {
      case 'server.connected':
        eventConnected = true;
        _notify();
        break;
      case 'permission.asked':
        final req = PermissionRequest.fromJson(e.data);
        if (!permissions.any((p) => p.id == req.id)) {
          permissions = [...permissions, req];
          _addNotification('Approval needed', '${req.action}: ${req.resources.join(', ')}', sessionId: req.sessionID, kind: 'permission', notify: true);
          _notify();
        }
        break;
      case 'permission.replied':
        final rid = '${e.data['requestID'] ?? e.data['id'] ?? ''}';
        permissions = permissions.where((p) => p.id != rid).toList();
        resolvedPermissions[rid] = 'Resolved on desktop';
        _notify();
        break;
      case 'form.created':
        final f = FormInfo.fromJson(asMap(e.data['form'] ?? e.data));
        if (f.id.isNotEmpty && !forms.any((x) => x.id == f.id)) {
          forms = [...forms, f];
          _addNotification('Question from agent', f.title, sessionId: f.sessionID, kind: 'question', notify: true);
          _notify();
        }
        break;
      case 'form.replied':
      case 'form.cancelled':
        final fid = '${e.data['id'] ?? ''}';
        forms = forms.where((f) => f.id != fid).toList();
        _notify();
        break;
      case 'session.execution.started':
        if (sid != null) {
          runningSessions.add(sid);
          turnStartedAt[sid] = DateTime.now().millisecondsSinceEpoch;
        }
        _notify();
        break;
      case 'session.step.started':
        if (sid != null) {
          final aid = '${e.data['assistantMessageID'] ?? ''}';
          if (aid.isNotEmpty && _liveAssistantId[sid] != aid) _liveAssistantId[sid] = aid;
          runningSessions.add(sid);
        }
        _notify();
        break;
      case 'session.reasoning.delta':
        if (sid != null) {
          final aid = '${e.data['assistantMessageID'] ?? ''}';
          if (aid.isNotEmpty && _liveAssistantId[sid] != aid) {
            _liveAssistantId[sid] = aid;
            _liveReasoning.remove(sid);
            _liveText.remove(sid);
          }
          _liveReasoning[sid] = '${_liveReasoning[sid] ?? ''}${e.data['delta'] ?? ''}';
          _notify();
        }
        break;
      case 'session.reasoning.ended':
        if (sid != null) {
          final text = '${e.data['text'] ?? ''}';
          if (text.isNotEmpty) _liveReasoning[sid] = text;
          _notify();
        }
        break;
      case 'session.text.delta':
        if (sid != null) {
          final aid = '${e.data['assistantMessageID'] ?? ''}';
          if (aid.isNotEmpty && _liveAssistantId[sid] != aid) {
            _liveAssistantId[sid] = aid;
            _liveText.remove(sid);
          }
          _liveText[sid] = '${_liveText[sid] ?? ''}${e.data['delta'] ?? ''}';
          _notify();
        }
        break;
      case 'session.text.ended':
        if (sid != null) {
          final text = '${e.data['text'] ?? ''}';
          if (text.isNotEmpty) _liveText[sid] = text;
          _scheduleRefetch(sid);
          _notify();
        }
        break;
      case 'session.tool.input.started':
      case 'session.tool.input.delta':
      case 'session.tool.input.ended':
      case 'session.tool.called':
      case 'session.tool.progress':
      case 'session.tool.success':
      case 'session.tool.failed':
      case 'session.shell.started':
      case 'session.shell.ended':
      case 'session.compaction.ended':
      case 'session.compaction.failed':
        if (sid != null) _scheduleRefetch(sid);
        break;
      case 'session.execution.succeeded':
      case 'session.execution.failed':
      case 'session.execution.interrupted':
      case 'session.idle':
        if (sid != null) _finishTurn(sid);
        break;
      case 'session.inbox.enqueued':
      case 'session.inbox.cancelled':
      case 'session.inbox.delivered':
      case 'session.inbox.delivery.changed':
        if (sid == active) refreshInbox();
        break;
      case 'session.created':
      case 'session.deleted':
      case 'session.renamed':
      case 'session.archived':
      case 'session.unarchived':
      case 'session.moved':
      case 'session.forked':
      case 'session.model.selected':
      case 'session.agent.selected':
        refreshSessions();
        break;
      case 'session.revert.staged':
      case 'session.revert.cleared':
      case 'session.revert.committed':
        if (sid != null && sid == active) _scheduleRefetch(sid);
        break;
      case 'mcp.status.changed':
        refreshCatalog();
        break;
      case 'vcs.branch.updated':
        _refreshVcs();
        break;
      default:
        if (sid != null && sid == active && e.type.startsWith('session.')) _scheduleRefetch(sid);
    }
  }

  Future<void> _refreshVcs() async {
    final t = _transport;
    if (t == null) return;
    try {
      vcsInfo = await t.vcs(directory: workspace);
      vcsStatus = await t.vcsStatus(directory: workspace);
      _notify();
    } catch (_) {}
  }

  void _scheduleRefetch(String sessionId) {
    _dirtySessions.add(sessionId);
    _refetchTimer?.cancel();
    _refetchTimer = Timer(const Duration(milliseconds: 180), () {
      final dirty = _dirtySessions.toList();
      _dirtySessions.clear();
      for (final id in dirty) {
        if (id == activeSessionId) refreshActiveSession();
      }
    });
  }

  void _finishTurn(String sid) {
    runningSessions.remove(sid);
    final hadLiveText = _liveText[sid];
    _liveText.remove(sid);
    _liveReasoning.remove(sid);
    _liveAssistantId.remove(sid);
    turnStartedAt.remove(sid);
    if (sid == activeSessionId) {
      refreshActiveSession();
    } else {
      refreshSessions();
    }
    final title = activeSession?.displayTitle ?? 'Session';
    _addNotification('Turn complete', '$title finished', sessionId: sid, kind: 'complete', notify: sid != activeSessionId);
    if (settings.autoPlayTts && hadLiveText != null && hadLiveText.trim().isNotEmpty && sid == activeSessionId) {
      services.speak(hadLiveText.trim());
    }
    _notify();
  }

  List<SessionMessage> messagesFor(String sessionId) {
    final base = _messages[sessionId] ?? const <SessionMessage>[];
    if (!runningSessions.contains(sessionId) && !_liveText.containsKey(sessionId) && !_liveReasoning.containsKey(sessionId)) {
      return base;
    }
    final liveText = _liveText[sessionId] ?? '';
    final liveReasoning = _liveReasoning[sessionId] ?? '';
    if (liveText.isEmpty && liveReasoning.isEmpty) return base;
    final list = List<SessionMessage>.from(base);
    final idx = list.lastIndexWhere((m) => m.type == 'assistant');
    final aid = _liveAssistantId[sessionId];
    ContentPart reasoningPart() => ContentPart(type: 'reasoning', text: liveReasoning);
    ContentPart textPart() => ContentPart(type: 'text', text: liveText);
    if (idx < 0 || (aid != null && aid.isNotEmpty && list[idx].id != aid && list[idx].completed != null)) {
      list.add(SessionMessage(
        id: (aid != null && aid.isNotEmpty) ? aid : 'stream_$sessionId',
        type: 'assistant',
        created: turnStartedAt[sessionId] ?? DateTime.now().millisecondsSinceEpoch,
        agent: activeSession?.agent,
        model: activeSession?.model,
        content: [
          if (liveReasoning.isNotEmpty) reasoningPart(),
          if (liveText.isNotEmpty) textPart(),
        ],
      ));
      return list;
    }
    final m = list[idx];
    final parts = List<ContentPart>.from(m.content);
    final storedReasoning = parts.where((p) => p.type == 'reasoning').map((p) => p.text).join('\n');
    final storedText = parts.where((p) => p.type == 'text').map((p) => p.text).join('\n');
    if (liveReasoning.length > storedReasoning.length) {
      final i = parts.indexWhere((p) => p.type == 'reasoning');
      if (i >= 0) {
        parts[i] = parts[i].copyWith(text: liveReasoning);
      } else {
        parts.insert(0, reasoningPart());
      }
    }
    if (liveText.length > storedText.length) {
      final i = parts.lastIndexWhere((p) => p.type == 'text');
      if (i >= 0) {
        parts[i] = parts[i].copyWith(text: liveText);
      } else {
        parts.add(textPart());
      }
    }
    list[idx] = m.copyWith(content: parts);
    return list;
  }

  bool isOptimistic(String messageId) => _optimisticIds.contains(messageId);

  // ── Session lifecycle ──────────────────────────────────────────────────
  Future<SessionInfo?> newSession({String? title, String? agent}) async {
    final t = _transport;
    if (t == null || phase != ConnectionPhase.ready) return null;
    try {
      final s = await t.createSession(
        directory: workspace,
        title: title,
        agent: agent ?? activeSession?.agent ?? 'build',
        model: activeSession?.model ?? (models.isNotEmpty ? models.first.ref(variant: 'default') : null),
      );
      sessions = [s, ...sessions.where((x) => x.id != s.id)];
      await openSession(s.id);
      await refreshSessions();
      return s;
    } on TransportException catch (e) {
      _reportError(e);
      return null;
    }
  }

  Future<void> openSession(String id) async {
    activeSessionId = id;
    redoStack.clear();
    inbox = [];
    forms = [];
    contextUsage = null;
    _notify();
    await refreshActiveSession();
    await refreshContextUsage();
    _cacheSessions();
  }

  void closeSession() {
    activeSessionId = null;
    _notify();
  }

  Future<void> setActiveAgent(String agent) async {
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) return;
    try {
      await t.setAgent(id, agent);
      sessions = sessions.map((x) => x.id == id ? x.copyWith(agent: agent) : x).toList();
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> setActiveModel(ModelRef model) async {
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) return;
    try {
      await t.setModel(id, model);
      sessions = sessions.map((x) => x.id == id ? x.copyWith(model: model) : x).toList();
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> renameSession(String id, String title) async {
    final t = _transport;
    if (t == null) return;
    final trimmed = title.trim();
    if (trimmed.isEmpty) return;
    try {
      await t.updateSession(id, title: trimmed);
      sessions = sessions.map((x) => x.id == id ? x.copyWith(title: trimmed) : x).toList();
      archivedSessions = archivedSessions.map((x) => x.id == id ? x.copyWith(title: trimmed) : x).toList();
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> archiveSession(String id, {bool archived = true}) async {
    final t = _transport;
    if (t == null) return;
    try {
      await t.updateSession(id, archived: archived);
      final target = [...sessions, ...archivedSessions].where((s) => s.id == id).toList();
      for (final s in target) {
        final next = s.copyWith(archived: archived);
        sessions.removeWhere((x) => x.id == id);
        archivedSessions.removeWhere((x) => x.id == id);
        if (archived) {
          archivedSessions.add(next);
        } else {
          sessions.add(next);
        }
      }
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> deleteSession(String id) async {
    final t = _transport;
    if (t == null) return;
    try {
      await t.deleteSession(id);
      sessions.removeWhere((s) => s.id == id);
      archivedSessions.removeWhere((s) => s.id == id);
      _messages.remove(id);
      if (activeSessionId == id) activeSessionId = null;
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  void togglePin(String id) {
    settings.togglePin(id);
    _notify();
  }

  Future<void> sendPrompt(
    String text, {
    List<PromptFile> files = const [],
    String? deliveryOverride,
    String? sessionId,
    String? agent,
    ModelRef? model,
  }) async {
    final t = _transport;
    final sid = sessionId ?? activeSessionId;
    if (sid == null || t == null) return;
    final body = text.trim();
    if (body.isEmpty && files.isEmpty) return;
    final delivery = deliveryOverride ?? settings.defaultDelivery;

    if (phase != ConnectionPhase.ready) {
      settings.queueOffline(sid, body);
      sendStatus[sid] = 'queued';
      _notify();
      return;
    }

    final localId = 'msg_local_${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = SessionMessage(id: localId, type: 'user', created: DateTime.now().millisecondsSinceEpoch, text: body, files: files);
    _optimisticIds.add(localId);
    _messages.putIfAbsent(sid, () => []).add(optimistic);
    sendStatus[sid] = 'sending';
    _notify();
    try {
      final item = await t.prompt(sid, text: body, files: files, delivery: delivery, agent: agent, model: model ?? activeSession?.model);
      _optimisticIds.remove(localId);
      final list = _messages[sid];
      if (list != null) {
        final i = list.indexWhere((m) => m.id == localId);
        if (i >= 0) {
          list[i] = SessionMessage(id: item.id, type: 'user', created: item.created > 0 ? item.created : optimistic.created, text: body, files: files);
        }
      }
      sendStatus[sid] = 'delivered';
      if (delivery == 'queue') await refreshInbox();
      if (sid == activeSessionId) _scheduleRefetch(sid);
      _notify();
    } on TransportException catch (e) {
      _optimisticIds.remove(localId);
      sendStatus[sid] = 'failed';
      if (e.isNetwork) {
        settings.queueOffline(sid, body);
        sendStatus[sid] = 'queued';
        _addNotification('Queued offline', 'Prompt saved and will send when the desktop is back', sessionId: sid, kind: 'offline');
      } else {
        _reportError(e);
      }
      _notify();
    }
  }

  Future<void> _flushOfflineOutbox() async {
    final t = _transport;
    if (t == null || phase != ConnectionPhase.ready) return;
    for (final sid in settings.offlineOutbox.keys.toList()) {
      final items = settings.takeOffline(sid);
      if (items.isEmpty) continue;
      for (final text in items) {
        try {
          await t.prompt(sid, text: text, delivery: 'steer');
        } catch (_) {
          settings.queueOffline(sid, text);
        }
      }
    }
    _notify();
  }

  Future<void> sendCommand(String name, String args) async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    try {
      await t.command(sid, name: name, text: args, delivery: settings.defaultDelivery);
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> runShell(String command) async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    try {
      await t.shell(sid, command);
      _scheduleRefetch(sid);
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> interruptActive() async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    try {
      await t.interrupt(sid);
      runningSessions.remove(sid);
      _liveText.remove(sid);
      _liveReasoning.remove(sid);
      _notify();
      _scheduleRefetch(sid);
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> compactActive() async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    try {
      await t.compact(sid);
      _addNotification('Compaction queued', 'The session history will be summarized before the next model call');
      _scheduleRefetch(sid);
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<SessionInfo?> forkActive({String? before}) async {
    final t = _transport;
    final sid = activeSessionId ?? '';
    if (t == null || sid.isEmpty) return null;
    try {
      final child = await t.forkSession(sid, before: before);
      sessions = [child, ...sessions.where((s) => s.id != child.id)];
      await openSession(child.id);
      await refreshSessions();
      _addNotification('Forked session', 'New session: ${child.displayTitle}');
      return child;
    } on TransportException catch (e) {
      _reportError(e);
      return null;
    }
  }

  Future<void> undoTo(String messageID) async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    try {
      final revert = await t.revertStage(sid, messageID, files: true);
      await t.revertCommit(sid);
      redoStack = [messageID];
      sessionDiffs = revert.files;
      _addNotification('Turn undone', 'Reverted messages and file changes up to this turn');
      await refreshActiveSession();
      await refreshSessions();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> redo() async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null || redoStack.isEmpty) return;
    try {
      await t.revertClear(sid);
      redoStack.clear();
      _addNotification('Redo applied', 'Restored the reverted turn');
      await refreshActiveSession();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  bool get canRedo => redoStack.isNotEmpty;

  Future<String> exportMarkdown(String sessionId) async {
    final t = _transport;
    if (t == null) return '';
    try {
      final ex = await t.exportSession(sessionId);
      final buf = StringBuffer('# ${ex.info.displayTitle}\n\n');
      buf.writeln('- Session: `${ex.info.id}`');
      buf.writeln('- Workspace: `${ex.info.directory}`');
      buf.writeln('- Model: `${ex.info.model?.ref ?? 'default'}`');
      buf.writeln('- Updated: ${DateTime.fromMillisecondsSinceEpoch(ex.info.time.updated).toIso8601String()}\n');
      for (final m in ex.messages) {
        if (m.type == 'idle') continue;
        if (m.type == 'user') {
          buf.writeln('## User\n\n${m.text}\n');
        } else if (m.type == 'assistant') {
          final reasoning = m.content.where((p) => p.type == 'reasoning').map((p) => p.text).join('\n');
          final text = m.content.where((p) => p.type == 'text').map((p) => p.text).join('\n');
          buf.writeln('## Assistant (${m.agent ?? 'agent'})');
          if (reasoning.trim().isNotEmpty) buf.writeln('\n<details><summary>Thought</summary>\n\n${reasoning.trim()}\n\n</details>');
          for (final p in m.content.where((p) => p.type == 'tool')) {
            buf.writeln('\n- Tool `${p.name}` (${p.toolState?.status ?? ''})');
            final out = p.toolState?.outputText ?? '';
            if (out.trim().isNotEmpty) buf.writeln('  \n  ```\n  ${out.trim().split('\n').join('\n  ')}\n  ```');
          }
          if (text.trim().isNotEmpty) buf.writeln('\n${text.trim()}');
          buf.writeln();
        } else if (m.type == 'shell') {
          buf.writeln('## Shell\n\n```\n\$ ${m.shellCommand ?? ''}\n${m.shellOutput ?? ''}\n```\n');
        } else if (m.type == 'compaction') {
          buf.writeln('## Compaction\n\n${m.summary ?? ''}\n');
        }
      }
      return buf.toString();
    } on TransportException catch (e) {
      _reportError(e);
      return '';
    }
  }

  Future<String> exportJson(String sessionId) async {
    final t = _transport;
    if (t == null) return '';
    try {
      final ex = await t.exportSession(sessionId);
      return const JsonEncoder.withIndent('  ').convert(ex.toJson());
    } on TransportException catch (e) {
      _reportError(e);
      return '';
    }
  }

  // ── Diffs / inbox ──────────────────────────────────────────────────────
  Future<void> fetchSessionDiff({String? from, String? to}) async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    try {
      sessionDiffs = await t.sessionDiff(sid, from: from, to: to);
      _notify();
    } on TransportException catch (e) {
      if (!e.isNetwork) _reportError(e);
    }
  }

  Future<void> fetchVcsDiff(String mode) async {
    final t = _transport;
    if (t == null) return;
    vcsDiffMode = mode;
    try {
      vcsDiffs = await t.vcsDiff(mode: mode, directory: workspace);
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> cancelInbox(String inboxID) async {
    final t = _transport;
    final sid = activeSessionId;
    if (t == null || sid == null) return;
    inbox = inbox.where((i) => i.id != inboxID).toList();
    _notify();
    try {
      await t.cancelInbox(sid, inboxID);
    } on TransportException catch (e) {
      _reportError(e);
      refreshInbox();
    }
  }

  // ── Permissions & forms ────────────────────────────────────────────────
  Future<void> replyPermission(PermissionRequest req, String decision, {String? message}) async {
    final t = _transport;
    if (t == null) return;
    permissions = permissions.where((p) => p.id != req.id).toList();
    _notify();
    try {
      await t.replyPermission(req.sessionID, req.id, decision, message: message);
    } on TransportException catch (e) {
      if (e.kind == TransportErrorKind.notFound) {
        resolvedPermissions[req.id] = 'Resolved on desktop';
      } else {
        permissions = [...permissions, req];
        _reportError(e);
      }
      _notify();
    }
  }

  Future<List<SavedPermission>> fetchSavedPermissions() async {
    final t = _transport;
    if (t == null) return const [];
    try {
      savedPermissions = await t.listSavedPermissions();
      _notify();
      return savedPermissions;
    } catch (_) {
      return savedPermissions;
    }
  }

  Future<void> deleteSavedPermission(String id) async {
    final t = _transport;
    if (t == null) return;
    savedPermissions = savedPermissions.where((p) => p.id != id).toList();
    _notify();
    try {
      await t.deleteSavedPermission(id);
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> replyForm(String formId, Map<String, dynamic> answer, {String? sessionID}) async {
    final t = _transport;
    if (t == null) return;
    final form = forms.firstWhere((f) => f.id == formId, orElse: () => FormInfo(id: formId, sessionID: sessionID ?? activeSessionId ?? ''));
    forms = forms.where((f) => f.id != formId).toList();
    _notify();
    try {
      await t.replyForm(form.sessionID, formId, answer);
    } on TransportException catch (e) {
      if (e.kind == TransportErrorKind.conflict || e.kind == TransportErrorKind.notFound) {
        // Already settled elsewhere.
      } else {
        forms = [...forms, form];
        _reportError(e);
      }
      _notify();
    }
  }

  Future<void> cancelForm(String formId, {String? message}) async {
    final t = _transport;
    if (t == null) return;
    final form = forms.firstWhere((f) => f.id == formId, orElse: () => FormInfo(id: formId, sessionID: activeSessionId ?? ''));
    forms = forms.where((f) => f.id != formId).toList();
    _notify();
    try {
      await t.cancelForm(form.sessionID, formId, message: message);
    } on TransportException catch (e) {
      if (e.kind != TransportErrorKind.conflict && e.kind != TransportErrorKind.notFound) {
        forms = [...forms, form];
        _reportError(e);
      }
      _notify();
    }
  }

  bool isReplyInFlight(String key) => _replyInFlight[key] ?? false;
  void setReplyInFlight(String key, bool v) {
    if (v) {
      _replyInFlight[key] = true;
    } else {
      _replyInFlight.remove(key);
    }
    _notify();
  }

  // ── MCP ────────────────────────────────────────────────────────────────
  Future<void> toggleMcp(String server, bool connect) async {
    final t = _transport;
    if (t == null) return;
    try {
      if (connect) {
        await t.connectMcp(server, directory: workspace);
      } else {
        await t.disconnectMcp(server, directory: workspace);
      }
      await refreshCatalog();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  // ── Worktrees ──────────────────────────────────────────────────────────
  Future<void> refreshWorktrees() async {
    final t = _transport;
    final projectID = activeSession?.projectID ?? (sessions.isNotEmpty ? sessions.first.projectID : '');
    if (t == null || projectID.isEmpty) {
      worktrees = [];
      _notify();
      return;
    }
    try {
      worktrees = await t.listWorktrees(projectID);
      _notify();
    } on TransportException catch (e) {
      if (!e.isNetwork) lastError = e.message;
      _notify();
    }
  }

  Future<WorktreeInfo?> createWorktree({String? branch, String? name}) async {
    final t = _transport;
    final projectID = activeSession?.projectID ?? (sessions.isNotEmpty ? sessions.first.projectID : '');
    if (t == null || projectID.isEmpty) return null;
    try {
      final wt = await t.createWorktree(projectID, branch: branch, name: name);
      await refreshWorktrees();
      _addNotification('Worktree created', wt.directory);
      return wt;
    } on TransportException catch (e) {
      _reportError(e);
      return null;
    }
  }

  Future<void> removeWorktree(String directory, {bool force = false}) async {
    final t = _transport;
    final projectID = activeSession?.projectID ?? (sessions.isNotEmpty ? sessions.first.projectID : '');
    if (t == null || projectID.isEmpty) return;
    try {
      await t.removeWorktree(projectID, directory, force: force);
      await refreshWorktrees();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  // ── Notifications ──────────────────────────────────────────────────────
  void _addNotification(String title, String body, {String? sessionId, String kind = 'info', bool notify = false}) {
    final n = AppNotification(id: ++_notifSeq, title: title, body: body, time: DateTime.now(), sessionId: sessionId, kind: kind);
    notifications.insert(0, n);
    if (notifications.length > 80) notifications.removeRange(80, notifications.length);
    if (notify && settings.notificationsEnabled && !settings.isQuietNow) {
      services.notify(n.id, title, body);
    }
    _notify();
  }

  void notifyUser(String title, String body, {String? sessionId, String kind = 'info'}) {
    _addNotification(title, body, sessionId: sessionId, kind: kind, notify: true);
  }

  void markNotificationsRead() {
    for (final n in notifications) {
      n.read = true;
    }
    _notify();
  }

  void clearNotifications() {
    notifications.clear();
    _notify();
  }

  void _reportError(TransportException e) {
    lastError = e.message;
    if (e.isUnauthorized || e.isProtocol) {
      _applyTransportError(e, initial: false);
      return;
    }
    if (e.isNetwork && phase == ConnectionPhase.ready) {
      phase = ConnectionPhase.offline;
      phaseMessage = 'Desktop unreachable. Showing cached sessions (read-only).';
    }
    _notify();
  }

  void consumeError() {
    lastError = null;
  }

  void dismissOffline() {
    if (phase == ConnectionPhase.offline) {
      phase = ConnectionPhase.ready;
      phaseMessage = null;
      _notify();
    }
  }
}

class AppScope extends InheritedNotifier<HarvController> {
  const AppScope({super.key, required HarvController controller, required super.child}) : super(notifier: controller);

  static HarvController of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static HarvController read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
