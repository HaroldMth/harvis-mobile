import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xterm/xterm.dart' as xterm;

import '../protocol/companion.dart';
import '../protocol/http_transport.dart';
import '../protocol/models.dart';
import '../protocol/simulator_transport.dart';
import '../protocol/sse.dart';
import '../protocol/transport.dart';
import '../services/deeplink.dart';
import '../services/platform_services.dart';
import 'profiles.dart';
import 'settings.dart';
import 'turn_presenter.dart';

enum ConnectionPhase { booting, unpaired, connecting, ready, offline, protocolMismatch, revoked, tlsMismatch, failure }

class AgentTerminalEntry {
  final String sessionId;
  String title;
  final xterm.Terminal terminal;
  bool active;
  int updatedAt;
  AgentTerminalEntry({
    required this.sessionId,
    required this.title,
    required this.terminal,
    this.active = true,
    required this.updatedAt,
  });
}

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
List<ModelInfo> _preferredModels(List<ModelInfo> input) {
  final seen = <String>{};
  final list = <ModelInfo>[];
  for (final m in input) {
    if (seen.add('${m.providerID}/${m.id}')) list.add(m);
  }
  int rank(ModelInfo m) {
    final p = m.providerID.toLowerCase();
    if (p == 'harvis') return 9;
    if (p.contains('tokenharbor')) return 0;
    if (p == 'opencode') return 1;
    if (p.contains('omniroute')) return 2;
    if (p.contains('openrouter')) return 3;
    if (p.contains('freepi')) return 4;
    return 5;
  }
  final hasWorking = list.any((m) => rank(m) < 9);
  final out = hasWorking ? list.where((m) => rank(m) < 9).toList() : list;
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final p = a.providerID.compareTo(b.providerID);
    if (p != 0) return p;
    return a.name.compareTo(b.name);
  });
  return out;
}

class HarvController extends ChangeNotifier {
  final AppSettings settings;
  final ProfileStore profileStore;
  final PlatformServices services;

  HarvController({required this.settings, required this.profileStore, PlatformServices? services})
      : services = services ?? DeviceServices() {
    settings.addListener(_syncTts);
    settings.addListener(_syncMediaNotification);
    this.services.configureMediaNotification(onAction: _handleMediaNotificationAction);
  }

  /// Test constructor: attaches a transport (e.g. SimulatorTransport) right
  /// away without touching secure storage.
  HarvController.test({required this.settings, PlatformServices? services, OpenCodeTransport? transport, ConnectionProfile? profile})
      : profileStore = MemoryProfileStore(),
        services = services ?? NoopServices(),
        _injectedTransport = transport,
        _injectedProfile = profile {
    settings.addListener(_syncTts);
    settings.addListener(_syncMediaNotification);
    this.services.configureMediaNotification(onAction: _handleMediaNotificationAction);
  }

  static const String _mobileVoiceInstructionKey = 'harvis.mobile.tts';
  static const String mobileElevenLabsPrompt = r'''[HARVIS Mobile Voice Mode — ElevenLabs v3]
The user is talking to you on the HARVIS Android app with ElevenLabs v3 expressive voice active (replies may be spoken aloud, and the mobile UI automatically hides bracketed audio direction tags from visible text).

Naturally weave ElevenLabs v3 [audio tags] in square brackets into conversational prose, greetings, reactions, and explanations so spoken delivery sounds human, witty, and alive (typically 1-3 well-placed cues per conversational reply; skip tags entirely on purely raw code/data answers).

Complete ElevenLabs v3 tag repertoire you may use:
- Emotions & Mood:
  - Positive / High Energy: [excited], [happy], [playful], [amazed], [proud], [awe]
  - Calm / Thoughtful: [calm], [peaceful], [thoughtful], [reflective], [curious], [wistful], [resigned]
  - Tense / Negative: [nervous], [anxious], [worried], [scared], [stressed], [frustrated], [upset], [mad], [sorrowful], [tired]
  - Attitude: [sarcastic], [sarcastic tone], [sarcastically], [deadpan], [matter-of-fact], [dramatic tone]
- Non-Verbal Sounds & Reactions: [laughs], [giggle], [soft chuckle], [sigh], [sighs], [gasps], [gasp], [breathes], [gulps], [stammers], [hesitates], [sniff], [sobbing], [cries], [groans]
- Volume & Vocal Delivery: [whispers], [whispering], [softly], [quietly], [understated], [loudly], [shouts], [shouting], [booming]
- Pacing, Rhythm & Emphasis: [pause], [pauses], [continues after a beat], [rushed], [rapid-fire], [slows down], [slowly], [deliberate], [drawn out], [emphasized], [stress on next word]
- Custom & Combined Natural-Language Tags: Layer or invent descriptive English directions inside brackets such as [whispering, fearful], [soft, breathless tone], or [low, gravelly voice]; shift cues mid-sentence when tone changes; pair with "..." for hesitation, "—" for sharp breaks, and ALL CAPS on single words for vocal stress.

Strict placement & safety rules:
1. Place [audio tags] ONLY inside conversational prose — NEVER inside code blocks, inline backticks, file paths, shell commands, URLs, JSON/YAML, diffs, logs, or Markdown [link](url) labels.
2. Never use SSML/XML tags like <break> (Eleven v3 does not use them).
3. Never explain or mention the audio tags to the user unless directly asked about TTS.''';

  bool companionElevenLabsConfigured = false;
  Future<void>? _servicesInitFuture;
  bool _importTriedThisSession = false;
  String? lastTtsImportStatus;
  final Map<String, bool> _syncedMobileVoiceMode = {};
  Timer? _mediaNotificationTimer;
  Timer? _mediaBackgroundDebounce;
  bool _mediaPollBusy = false;
  String? _mediaNotifSignature;

  void _syncTts() {
    services.configureTts(
      companion: companion,
      useElevenLabs: settings.ttsEngine == 'elevenlabs',
      voiceId: settings.elevenLabsVoiceId,
      modelId: settings.elevenLabsModelId,
    );
    final sid = activeSessionId;
    if (sid != null && phase == ConnectionPhase.ready && _transport != null) {
      unawaited(_syncSessionVoiceInstructions(sid));
    }
  }

  Future<bool> speakText(String text, {bool allowFallback = true}) async {
    _syncTts();
    final ok = await services.speak(text, allowFallback: allowFallback);
    _notify();
    return ok;
  }

  Future<void> setElevenLabsApiKey(String key) async {
    await services.setElevenLabsApiKey(key);
    if (key.trim().isNotEmpty) lastTtsImportStatus = null;
    _syncTts();
    _notify();
  }

  List<String> _desktopHomeCandidates() {
    final dirs = <String>[];
    final m = RegExp(r'^(/home/[^/]+|/Users/[^/]+)').firstMatch(workspace);
    if (m != null) dirs.add(m.group(1)!);
    final envHome = Platform.environment['HOME'];
    if (envHome != null && envHome.isNotEmpty && !dirs.contains(envHome)) dirs.add(envHome);
    if (workspace.isNotEmpty && !dirs.contains(workspace)) dirs.add(workspace);
    return dirs;
  }

  /// Imports `ELEVENLABS_API_KEY` directly from desktop `~/.tokens` via OpenCode
  /// without requiring Desktop Companion to be paired.
  Future<({bool ok, String message})> importElevenLabsKeyFromDesktop({bool silent = false}) async {
    final t = _transport;
    if (t == null || phase != ConnectionPhase.ready) {
      const msg = 'Desktop OpenCode server not connected.';
      if (!silent) {
        lastTtsImportStatus = msg;
        _notify();
      }
      return (ok: false, message: msg);
    }
    if (t.isSimulator) {
      const msg = 'Sandbox mode has no ~/.tokens file.';
      if (!silent) {
        lastTtsImportStatus = msg;
        _notify();
      }
      return (ok: false, message: msg);
    }
    String? lastErr;
    for (final dir in _desktopHomeCandidates()) {
      try {
        final content = await t.readFs('.tokens', directory: dir);
        final key = DeviceServices.parseElevenLabsKeyFromTokens(content);
        if (key.isNotEmpty) {
          await services.setElevenLabsApiKey(key);
          lastTtsImportStatus = 'Imported key from $dir/.tokens';
          _syncTts();
          _notify();
          return (ok: true, message: lastTtsImportStatus!);
        }
        lastErr = 'ELEVENLABS_API_KEY not found in $dir/.tokens';
      } on TransportException catch (e) {
        lastErr = '$dir/.tokens: ${e.message}';
      } catch (e) {
        lastErr = '$dir/.tokens: $e';
      }
    }
    final msg = lastErr ?? 'Could not read ~/.tokens from desktop.';
    if (!silent || services.elevenLabsApiKey.isEmpty) {
      lastTtsImportStatus = msg;
      _notify();
    }
    return (ok: false, message: msg);
  }

  Future<void> _ensureElevenLabsKeyLoaded() async {
    if (_importTriedThisSession) return;
    _importTriedThisSession = true;
    try {
      await _servicesInitFuture;
    } catch (_) {}
    _syncTts();
    if (settings.ttsEngine != 'elevenlabs' || services.elevenLabsApiKey.isNotEmpty) {
      _notify();
      return;
    }
    await importElevenLabsKeyFromDesktop(silent: true);
  }

  Future<void> _syncSessionVoiceInstructions(String sessionID) async {
    final t = _transport;
    if (t == null || phase != ConnectionPhase.ready) return;
    final wantEleven = settings.ttsEngine == 'elevenlabs';
    if (_syncedMobileVoiceMode[sessionID] == wantEleven) return;
    try {
      if (wantEleven) {
        await t.setSessionInstruction(
          sessionID,
          key: _mobileVoiceInstructionKey,
          value: mobileElevenLabsPrompt,
        );
      } else if (_syncedMobileVoiceMode.containsKey(sessionID)) {
        await t.removeSessionInstruction(sessionID, key: _mobileVoiceInstructionKey);
      }
      _syncedMobileVoiceMode[sessionID] = wantEleven;
    } catch (_) {
      // Non-fatal: older servers or busy sessions should not block chatting.
    }
  }

  Future<void> refreshTtsStatus() async {
    final comp = companion;
    if (comp == null) {
      if (companionElevenLabsConfigured) {
        companionElevenLabsConfigured = false;
        _notify();
      }
      return;
    }
    try {
      final res = await comp.ttsStatus();
      companionElevenLabsConfigured = res['configured'] == true;
      _notify();
    } catch (_) {}
  }

  OpenCodeTransport? _injectedTransport;
  ConnectionProfile? _injectedProfile;

  ConnectionPhase phase = ConnectionPhase.booting;
  String? phaseMessage;
  double bootProgress = 0.06;
  String bootStep = 'Starting HARVIS…';
  String? bootTarget;
  bool appInForeground = true;
  ServerInfo? serverInfo;
  String workspace = '';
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

  // Read-only agent terminals (per session) & cross-tab navigation state
  final Map<String, AgentTerminalEntry> _agentTerminals = {};
  final Map<String, Set<String>> _agentLoggedEvents = {};
  final Map<String, String> _agentToolNames = {};
  final Set<String> _agentClosedSessions = {};
  List<AgentTerminalEntry> get agentTerminals {
    final list = _agentTerminals.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  AgentTerminalEntry? agentTerminalFor(String sessionId) => _agentTerminals[sessionId];
  int? requestedTab;
  String? pendingPtyCwd;
  String? pendingPtyCommand;
  String? focusAgentTerminalSessionId;

  bool get hasOfflineCache => sessions.isNotEmpty;
  String get currentAgent => activeSession?.agent ?? settings.defaultAgent;
  ModelRef? get currentModel =>
      activeSession?.model ??
      ModelRef.tryParse(settings.defaultModelRef ?? '') ??
      (models.isNotEmpty ? models.first.ref() : null);

  String get suggestedCompanionUrl {
    final existing = profile?.companionUrl;
    if (existing != null && existing.trim().isNotEmpty) return existing;
    final base = profile?.baseUrl ?? '';
    if (base.isEmpty || base.startsWith('sandbox://')) return 'http://127.0.0.1:18792';
    final uri = Uri.tryParse(base);
    if (uri == null || uri.host.isEmpty) return 'http://127.0.0.1:18792';
    return uri.replace(port: 18792, path: '').toString();
  }

  Timer? _refetchTimer;
  Timer? _streamTimer;
  Timer? _cacheTimer;
  final Set<String> _cacheDirty = {};
  final Map<String, int> _progressAt = {};
  void _scheduleCache(String id) {
    _cacheDirty.add(id);
    _cacheTimer?.cancel();
    _cacheTimer = Timer(const Duration(seconds: 3), () {
      final ids = _cacheDirty.toList();
      _cacheDirty.clear();
      for (final i in ids) {
        _cacheMessages(i);
      }
    });
  }
  // Attachments of prompts queued offline (kept in memory only).
  final Map<String, List<PromptFile>> _offlineFiles = {};

  /// Coalesces token deltas into at most one rebuild per 60 ms.
  final Map<String, int> _messagesVersion = {};
  final Map<String, ({int version, String liveText, String liveReasoning, bool running, int? startedAt, List<TimelineTurn> turns})> _turnsCache = {};
  void _bumpMessages(String sessionId) {
    _messagesVersion[sessionId] = (_messagesVersion[sessionId] ?? 0) + 1;
  }

  void _notifySoon() {
    if (_streamTimer?.isActive ?? false) return;
    _streamTimer = Timer(const Duration(milliseconds: 110), _notify);
  }
  final Set<String> _dirtySessions = {};
  bool _disposed = false;
  _PendingPair? _pendingPair;

  bool get isPaired => profile != null;

  bool chatRequested = false;
  void showChat(String id) {
    chatRequested = true;
    openSession(id);
    _notify();
  }

  List<SessionInfo> get recentSessions {
    int at(SessionInfo s) => s.time.updated > 0 ? s.time.updated : s.time.created;
    return sessions.where((s) => !s.archived).toList()..sort((a, b) => at(b).compareTo(at(a)));
  }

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

  void _setBoot(double progress, String step, {String? target}) {
    bootProgress = progress.clamp(0.0, 1.0);
    bootStep = step;
    if (target != null) bootTarget = target;
    _notify();
  }

  void setAppForeground(bool fg) {
    final was = appInForeground;
    appInForeground = fg;
    // The desktop media notification/island exists only while the app is in the
    // background. Going to the background is debounced so a pulled-down shade or
    // a permission dialog (which only make the app "inactive") do not flash it.
    _mediaBackgroundDebounce?.cancel();
    if (fg) {
      _syncMediaNotification();
    } else {
      _mediaBackgroundDebounce = Timer(const Duration(milliseconds: 500), _syncMediaNotification);
    }
    if (fg && !was && phase == ConnectionPhase.ready && _transport != null) unawaited(catchUpSync());
  }

  void useOfflineCache() {
    _loadCachedSessions();
    phase = ConnectionPhase.offline;
    phaseMessage = 'Offline cache (read-only). Pull to reconnect when desktop is reachable.';
    _notify();
  }

  Future<void> init() async {
    if (_injectedTransport != null) {
      final p = _injectedProfile ??
          const ConnectionProfile(id: 'sandbox', name: 'Sandbox', baseUrl: 'sandbox://harvis', token: 'sandbox', isSandbox: true);
      profiles = [p];
      await _attach(_injectedTransport!, p);
      _injectedTransport = null;
      return;
    }
    _setBoot(0.14, 'Loading saved desktop profiles…');
    // Device services (TTS, notifications) can take seconds to bind on Android;
    // never hold the boot splash on them.
    _servicesInitFuture = services.init().then((_) {
      _syncTts();
      _notify();
    }).catchError((_) {});
    unawaited(_servicesInitFuture!);
    profiles = await profileStore.load();
    if (DeepLinkService.pending.value != null) {
      phase = ConnectionPhase.unpaired;
      _notify();
      return;
    }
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
    profile = p;
    _setBoot(0.38, 'Connecting to ${p.name}…', target: p.baseUrl);
    _loadCachedSessions();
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
    companionElevenLabsConfigured = false;
    _importTriedThisSession = false;
    _syncedMobileVoiceMode.clear();
    _syncTts();
    _syncMediaNotification();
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
      unawaited(refreshTtsStatus());
    }
    _syncTts();
    _syncMediaNotification();
    try {
      _setBoot(0.55, 'Verifying OpenCode server…', target: p.baseUrl);
      serverInfo = await t.info();
      if (phase == ConnectionPhase.offline) {
        // User chose offline cache while booting; don't overwrite offline view unless reconnecting.
      }
      phase = ConnectionPhase.ready;
      settings.setLastProfile(p.id);
      _setBoot(0.72, 'Connecting live event stream…', target: p.baseUrl);
      await _startEvents();
      _setBoot(0.86, 'Loading sessions & workspace…', target: p.baseUrl);
      await refreshAll();
      _setBoot(1.0, 'Connected', target: p.baseUrl);
      unawaited(_ensureElevenLabsKeyLoaded());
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

  /// Starts or stops the ongoing desktop media notification.
  void _syncMediaNotification() {
    final on = settings.mediaNotification && companion != null && !appInForeground;
    if (!on) {
      _mediaNotificationTimer?.cancel();
      _mediaNotificationTimer = null;
      _mediaNotifSignature = null;
      unawaited(services.cancelMediaNotification());
      return;
    }
    if (_mediaNotificationTimer != null) return;
    _mediaNotificationTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_pollMediaNotification()));
    unawaited(_pollMediaNotification());
  }

  Future<void> _pollMediaNotification({bool force = false}) async {
    final comp = companion;
    if (_mediaPollBusy || comp == null) return;
    if (!settings.mediaNotification || appInForeground) return;
    _mediaPollBusy = true;
    try {
      final media = await comp.media();
      final sig = '${profile?.id ?? ''}|${media.title}|${media.artist}|${media.status}|${media.positionMs}|${media.durationMs}|${media.volume}|${media.muted}|${media.art}';
      if (!force && sig == _mediaNotifSignature) return;
      _mediaNotifSignature = sig;
      await services.showMediaNotification(media: media, profileId: profile?.id ?? '');
    } catch (e) {
      // Transient network errors keep the last notification; log so a real
      // failure is visible in logcat instead of silent.
      debugPrint('media poll failed: $e');
    } finally {
      _mediaPollBusy = false;
    }
  }

  Future<void> _handleMediaNotificationAction(String action, {Duration? seekTo}) async {
    final comp = companion;
    if (comp == null) return;
    try {
      if (action == 'refresh') {
        // Refresh only; never forwarded to the desktop as a player action.
      } else if (action == 'seek') {
        final pos = seekTo?.inMilliseconds;
        if (pos != null) await comp.seekMedia(pos);
      } else {
        await comp.mediaAction(action);
      }
    } catch (e) {
      debugPrint('media action $action failed: $e');
    }
    _mediaNotifSignature = null;
    await _pollMediaNotification(force: true);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnector?.stop();
    _refetchTimer?.cancel();
    _mediaNotificationTimer?.cancel();
    _mediaBackgroundDebounce?.cancel();
    _streamTimer?.cancel();
    _cacheTimer?.cancel();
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
    final newCompanionUrl = (companionUrl ?? '').trim();
    final hasNewCompanion = newCompanionUrl.isNotEmpty;
    // The same URL can lead to a different desktop account, which cannot open the
    // previous account's folder. Keep the folder only for the same credentials.
    final keptFolder = existing != null && existing.token == resolvedToken ? existing.workspace : '';
    var p = ConnectionProfile(
      id: id,
      name: name.trim().isEmpty ? (existing?.name ?? 'Desktop') : name.trim(),
      baseUrl: base,
      token: resolvedToken,
      fingerprint: pin ?? existing?.fingerprint,
      companionUrl: hasNewCompanion ? normalizeBaseUrl(newCompanionUrl) : existing?.companionUrl,
      // A new pair link must never keep the stale token from the old pairing.
      companionToken: hasNewCompanion ? null : existing?.companionToken,
      workspace: keptFolder,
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

    if (hasNewCompanion) {
      final ccCode = (companionCode ?? '').trim();
      if (ccCode.isEmpty) {
        lastError = 'Companion token cleared. Re-pair the Desktop companion to restore it.';
      } else {
        HarvCompanionClient? cc;
        try {
          cc = HarvCompanionClient(baseUrl: newCompanionUrl, token: '');
          final ct = await cc.pair(ccCode, name);
          if (ct.isNotEmpty) {
            p = p.copyWith(companionUrl: normalizeBaseUrl(newCompanionUrl), companionToken: ct);
          } else {
            lastError = 'Companion pairing returned an empty token. Re-pair from the Desktop tab.';
          }
        } catch (e) {
          lastError = 'Companion pairing failed: $e';
        } finally {
          await cc?.dispose();
        }
      }
    }

    profiles = [...profiles.where((x) => x.id != p.id), p];
    await profileStore.save(profiles);
    _pendingPair = null;
    await client.dispose();
    // _attach falls back to the global folder, which may be another desktop's.
    if (keptFolder.isEmpty) settings.setWorkspace('');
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

  Future<String?> pairCompanion(String rawUrl, String code) async {
    final p = profile;
    if (p == null) return 'No active desktop profile';
    final url = normalizeBaseUrl(rawUrl);
    if (url.isEmpty || code.trim().isEmpty) return 'Enter the companion URL and 6-digit code';
    try {
      final client = HarvCompanionClient(baseUrl: url, token: '');
      final token = await client.pair(code.trim(), p.name);
      await client.dispose();
      if (token.isEmpty) return 'Companion returned an empty token';
      final updated = p.copyWith(companionUrl: url, companionToken: token);
      profile = updated;
      profiles = profiles.map((x) => x.id == p.id ? updated : x).toList();
      await profileStore.save(profiles);
      await companion?.dispose();
      companion = HarvCompanionClient(baseUrl: url, token: token);
      _syncTts();
      _syncMediaNotification();
      unawaited(refreshTtsStatus());
      _notify();
      return null;
    } catch (e) {
      return '$e';
    }
  }

  void openTerminalInDirectory(String dir, {String? command}) {
    pendingPtyCwd = dir;
    pendingPtyCommand = command ?? settings.preferredShell;
    focusAgentTerminalSessionId = null;
    requestedTab = 2;
    _notify();
  }

  void openAgentTerminal(String sessionId) {
    _agentClosedSessions.remove(sessionId);
    _ensureAgentTerminal(sessionId, backfill: true);
    focusAgentTerminalSessionId = sessionId;
    requestedTab = 2;
    _notify();
  }

  void closeAgentTerminal(String sessionId) {
    _agentTerminals.remove(sessionId);
    _agentLoggedEvents.remove(sessionId);
    _agentClosedSessions.add(sessionId);
    if (focusAgentTerminalSessionId == sessionId) {
      focusAgentTerminalSessionId = null;
    }
    _notify();
  }

  void consumeTabRequest() {
    requestedTab = null;
  }

  void consumePtyRequest() {
    pendingPtyCwd = null;
    pendingPtyCommand = null;
    focusAgentTerminalSessionId = null;
  }

  AgentTerminalEntry _ensureAgentTerminal(String sid, {bool backfill = false}) {
    final existing = _agentTerminals[sid];
    final match = sessions.where((s) => s.id == sid);
    final title = match.isEmpty ? 'Agent' : match.first.displayTitle;
    if (existing != null) {
      existing.title = title;
      existing.active = runningSessions.contains(sid);
      existing.updatedAt = DateTime.now().millisecondsSinceEpoch;
      if (backfill) _syncAgentTerminalFromMessages(sid);
      return existing;
    }
    final term = xterm.Terminal(maxLines: 2500);
    term.write('\x1b[1;33m● HARVIS Agent Output (Read-Only): $title\x1b[0m\r\n');
    final entry = AgentTerminalEntry(
      sessionId: sid,
      title: title,
      terminal: term,
      active: runningSessions.contains(sid),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _agentTerminals[sid] = entry;
    _agentLoggedEvents.putIfAbsent(sid, () => <String>{});
    if (backfill) _syncAgentTerminalFromMessages(sid);
    return entry;
  }

  void _syncAgentTerminalFromMessages(String sid) {
    final entry = _agentTerminals[sid];
    if (entry == null) return;
    final logged = _agentLoggedEvents.putIfAbsent(sid, () => <String>{});
    final msgs = _messages[sid] ?? const <SessionMessage>[];
    for (var mi = 0; mi < msgs.length; mi++) {
      final m = msgs[mi];
      if (m.type == 'shell') {
        final shellId = m.id.isNotEmpty ? m.id : 'shell_$mi';
        if (logged.add('shell_in:$shellId') && (m.shellCommand ?? '').isNotEmpty) {
          _writeAgentRaw(entry, '\x1b[1;32m\$ ${m.shellCommand}\x1b[0m\n');
        }
        if (logged.add('shell_out:$shellId') && (m.shellOutput ?? '').trim().isNotEmpty) {
          _writeAgentRaw(entry, '${_clipTerminalText(m.shellOutput!, maxLines: 60)}\n');
        }
      } else if (m.type == 'assistant') {
        final toolParts = m.content.where((p) => p.type == 'tool').toList();
        for (var ti = 0; ti < toolParts.length; ti++) {
          final part = toolParts[ti];
          final callId = (part.toolId != null && part.toolId!.isNotEmpty) ? part.toolId! : '${m.id}_t$ti';
          final name = part.name ?? _agentToolNames[callId] ?? 'tool';
          final ts = part.toolState;
          if (logged.add('in:$callId')) {
            _logAgentToolInput(entry, name, ts?.input ?? const {}, rawText: ts?.inputText ?? '');
          }
          final status = ts?.status ?? '';
          if (status == 'completed' && logged.add('out:$callId')) {
            _logAgentToolOutput(entry, name, ts?.outputText ?? '');
          } else if (status == 'error' && logged.add('err:$callId')) {
            _logAgentToolError(entry, name, ts?.errorText ?? '', output: ts?.outputText ?? '');
          }
        }
      }
    }
  }

  static String _clipTerminalText(String raw, {int maxLines = 50, int maxChars = 4000}) {
    var text = raw.replaceAll('\r\n', '\n').trimRight();
    if (text.length > maxChars) {
      text = '${text.substring(0, maxChars)}\n… (truncated)';
    }
    final lines = text.split('\n');
    if (lines.length > maxLines) {
      return '${lines.take(maxLines).join('\n')}\n… (+${lines.length - maxLines} more lines)';
    }
    return text;
  }

  static String _formatToolInput(Map<String, dynamic> input, {String rawText = ''}) {
    final cmd = '${input['command'] ?? ''}'.trim();
    if (cmd.isNotEmpty) return '\$ $cmd';
    final code = '${input['code'] ?? ''}'.trim();
    if (code.isNotEmpty) return _clipTerminalText(code, maxLines: 40, maxChars: 2400);
    if (input.isNotEmpty) {
      try {
        return _clipTerminalText(const JsonEncoder.withIndent('  ').convert(input), maxLines: 30, maxChars: 2000);
      } catch (_) {
        return _clipTerminalText('$input', maxLines: 20, maxChars: 1500);
      }
    }
    if (rawText.trim().isNotEmpty) {
      return _clipTerminalText(rawText, maxLines: 30, maxChars: 2000);
    }
    return '';
  }

  static String _extractEventToolOutput(Map<String, dynamic> data) {
    final buf = StringBuffer();
    for (final item in asList(data['content'])) {
      final m = asMap(item);
      final t = '${m['text'] ?? m['content'] ?? ''}'.trim();
      if (t.isNotEmpty) {
        if (buf.isNotEmpty) buf.writeln();
        buf.write(t);
      }
    }
    if (buf.isNotEmpty) return buf.toString();
    final direct = '${data['output'] ?? ''}'.trim();
    if (direct.isNotEmpty) return direct;
    final meta = asMap(data['metadata']);
    for (final k in const ['output', 'stdout', 'stderr', 'preview', 'message', 'status']) {
      final v = '${meta[k] ?? ''}'.trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  static String _extractEventToolError(dynamic err) {
    if (err == null) return '';
    if (err is String) return err.trim();
    final m = asMap(err);
    final msg = '${m['message'] ?? ''}'.trim();
    if (msg.isNotEmpty) return msg;
    final name = '${m['name'] ?? ''}'.trim();
    return name;
  }

  void _writeAgentRaw(AgentTerminalEntry entry, String ansiText) {
    entry.updatedAt = DateTime.now().millisecondsSinceEpoch;
    entry.terminal.write(ansiText.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'));
  }

  void _logAgentToolInput(AgentTerminalEntry entry, String name, Map<String, dynamic> input, {String rawText = ''}) {
    final formatted = _formatToolInput(input, rawText: rawText);
    _writeAgentRaw(entry, '\x1b[36m▶ $name\x1b[0m\n');
    if (formatted.isNotEmpty) {
      for (final line in formatted.split('\n')) {
        _writeAgentRaw(entry, '  \x1b[90m│\x1b[0m $line\n');
      }
    }
  }

  void _logAgentToolOutput(AgentTerminalEntry entry, String name, String output) {
    _writeAgentRaw(entry, '\x1b[32m✓ $name\x1b[0m\n');
    if (output.trim().isNotEmpty) {
      _writeAgentRaw(entry, '${_clipTerminalText(output, maxLines: 50)}\n');
    }
  }

  void _logAgentToolError(AgentTerminalEntry entry, String name, String error, {String output = ''}) {
    _writeAgentRaw(entry, '\x1b[31m✗ $name failed${error.isNotEmpty ? ': $error' : ''}\x1b[0m\n');
    if (output.trim().isNotEmpty) {
      _writeAgentRaw(entry, '${_clipTerminalText(output, maxLines: 40)}\n');
    }
  }

  void _writeAgentLog(String sid, String ansiText, {bool? active, bool createIfClosed = false}) {
    if (!createIfClosed && _agentClosedSessions.contains(sid) && !_agentTerminals.containsKey(sid)) return;
    final entry = _ensureAgentTerminal(sid);
    if (active != null) entry.active = active;
    _writeAgentRaw(entry, ansiText);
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
          _bumpMessages(id);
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
      if (workspace.isNotEmpty && e.message.toLowerCase().contains('location not found')) {
        // Recover automatically when connecting to a desktop whose home differs
        // from a previously saved workspace path.
        workspace = '';
        settings.setWorkspace('');
        await updateProfileWorkspace('');
        try {
          final all = await t.listSessions(directory: '');
          sessions = all.where((s) => !s.archived).toList();
          archivedSessions = all.where((s) => s.archived).toList();
          if (phase == ConnectionPhase.offline) phase = ConnectionPhase.ready;
          sessionsLoading = false;
          await _cacheSessions();
          _notify();
          return;
        } on TransportException catch (retryErr) {
          sessionsLoading = false;
          lastError = retryErr.message;
          _notify();
          return;
        }
      }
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
          ModelInfo(id: 'deepseek-v4.1-flash-free', providerID: 'opencode', name: 'DeepSeek V4.1 Flash (OpenCode Free)', contextLimit: 1000000, outputLimit: 65536),
        ];
      }
      models = _preferredModels(models);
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

  Future<void> refreshActiveSession({bool silent = false}) async {
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) return;
    if (!silent && (_messages[id] == null || _messages[id]!.isEmpty)) {
      _messagesLoading[id] = true;
      _notify();
    }
    try {
      final msgs = await t.messages(id, limit: 200, order: 'desc');
      _messages[id] = msgs.reversed.toList();
      _bumpMessages(id);
      _messagesLoading[id] = false;
      if (_agentTerminals.containsKey(id)) {
        _syncAgentTerminalFromMessages(id);
      }
      try {
        if (activeSessionId != id) return;
        final perms = await t.listSessionPermissions(id);
        permissions = [...permissions.where((p) => p.sessionID != id), ...perms];
      } catch (_) {}
      try {
        final v = await t.listForms(id);
        if (activeSessionId != id) return;
        forms = v;
      } catch (_) {}
      try {
        final v = await t.inbox(id);
        if (activeSessionId != id) return;
        inbox = v;
      } catch (_) {}
      try {
        final v = await t.contextUsage(id);
        if (activeSessionId != id) return;
        contextUsage = v;
      } catch (_) {
        final s = activeSession;
        if (s != null) {
          final limit = models.where((m) => m.id == s.model?.id).map((m) => m.contextLimit).fold<int>(0, (a, b) => b > 0 ? b : a);
          contextUsage = ContextUsage.fromSession(s, limit: limit);
        }
      }
      _scheduleCache(id);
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
          _agentClosedSessions.remove(sid);
          _writeAgentLog(sid, '\n\x1b[1;33m▶ Turn started\x1b[0m\n', active: true, createIfClosed: true);
        }
        _notify();
        break;
      case 'session.step.started':
        if (sid != null) {
          final aid = '${e.data['assistantMessageID'] ?? ''}';
          if (aid.isNotEmpty && _liveAssistantId[sid] != aid) _liveAssistantId[sid] = aid;
          runningSessions.add(sid);
          if (!_agentClosedSessions.contains(sid)) {
            _ensureAgentTerminal(sid).active = true;
          }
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
          _notifySoon();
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
          _notifySoon();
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
        if (sid != null) {
          final callId = '${e.data['id'] ?? ''}';
          final name = '${e.data['name'] ?? e.data['tool'] ?? 'tool'}';
          if (callId.isNotEmpty) _agentToolNames[callId] = name;
          _scheduleRefetch(sid);
        }
        break;
      case 'session.tool.input.ended':
        if (sid != null) {
          _scheduleRefetch(sid);
        }
        break;
      case 'session.tool.input.delta':
        break;
      case 'session.tool.called':
        if (sid != null) {
          final callId = '${e.data['id'] ?? ''}';
          final tool = _agentToolNames[callId] ?? '${e.data['tool'] ?? e.data['name'] ?? 'tool'}';
          final input = asMap(e.data['input']);
          if (!_agentClosedSessions.contains(sid)) {
            final entry = _ensureAgentTerminal(sid)..active = true;
            final key = callId.isNotEmpty ? 'in:$callId' : 'in_anon:${DateTime.now().microsecondsSinceEpoch}';
            if ((_agentLoggedEvents[sid] ??= <String>{}).add(key)) {
              _logAgentToolInput(entry, tool, input);
            }
          }
          _scheduleRefetch(sid);
        }
        break;
      case 'session.tool.progress':
        if (sid != null) {
          final meta = asMap(e.data['metadata']);
          final chunk = '${e.data['output'] ?? e.data['delta'] ?? e.data['message'] ?? meta['output'] ?? meta['stdout'] ?? meta['stderr'] ?? meta['preview'] ?? meta['message'] ?? ''}';
          if (chunk.isNotEmpty) _writeAgentLog(sid, '$chunk\n');
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - (_progressAt[sid] ?? 0) > 1500) {
            _progressAt[sid] = nowMs;
            _scheduleRefetch(sid);
          }
        }
        break;
      case 'session.tool.success':
        if (sid != null) {
          final callId = '${e.data['id'] ?? ''}';
          final tool = _agentToolNames[callId] ?? '${e.data['tool'] ?? e.data['name'] ?? 'tool'}';
          final out = _extractEventToolOutput(e.data);
          if (!_agentClosedSessions.contains(sid)) {
            final entry = _ensureAgentTerminal(sid);
            final key = callId.isNotEmpty ? 'out:$callId' : 'out_anon:${DateTime.now().microsecondsSinceEpoch}';
            if ((_agentLoggedEvents[sid] ??= <String>{}).add(key)) {
              _logAgentToolOutput(entry, tool, out);
            }
          }
          _scheduleRefetch(sid);
        }
        break;
      case 'session.tool.failed':
        if (sid != null) {
          final callId = '${e.data['id'] ?? ''}';
          final tool = _agentToolNames[callId] ?? '${e.data['tool'] ?? e.data['name'] ?? 'tool'}';
          final err = _extractEventToolError(e.data['error']);
          final out = _extractEventToolOutput(e.data);
          if (!_agentClosedSessions.contains(sid)) {
            final entry = _ensureAgentTerminal(sid);
            final key = callId.isNotEmpty ? 'err:$callId' : 'err_anon:${DateTime.now().microsecondsSinceEpoch}';
            if ((_agentLoggedEvents[sid] ??= <String>{}).add(key)) {
              _logAgentToolError(entry, tool, err.isNotEmpty ? err : out, output: err.isNotEmpty ? out : '');
            }
          }
          _scheduleRefetch(sid);
        }
        break;
      case 'session.shell.started':
        if (sid != null) {
          final cmd = '${e.data['command'] ?? ''}';
          final id = '${e.data['id'] ?? ''}';
          if (id.isNotEmpty) (_agentLoggedEvents[sid] ??= <String>{}).add('shell_in:$id');
          _writeAgentLog(sid, '\x1b[1;32m\$ $cmd\x1b[0m\n', active: true);
          _scheduleRefetch(sid);
        }
        break;
      case 'session.shell.ended':
        if (sid != null) {
          final id = '${e.data['id'] ?? ''}';
          if (id.isNotEmpty) (_agentLoggedEvents[sid] ??= <String>{}).add('shell_out:$id');
          final out = '${e.data['output'] ?? ''}';
          if (out.trim().isNotEmpty) _writeAgentLog(sid, '${_clipTerminalText(out, maxLines: 60)}\n');
          _writeAgentLog(sid, '\x1b[90m(exit ${e.data['exitCode'] ?? 0})\x1b[0m\n');
          _scheduleRefetch(sid);
        }
        break;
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
    if (_refetchTimer?.isActive ?? false) return;
    _refetchTimer = Timer(const Duration(milliseconds: 900), () {
      final dirty = _dirtySessions.toList();
      _dirtySessions.clear();
      for (final id in dirty) {
        if (id == activeSessionId) refreshActiveSession(silent: true);
      }
    });
  }

  Future<void> _finishTurn(String sid) async {
    final wasRunning = runningSessions.remove(sid);
    final liveText = _liveText[sid];
    final startedAt = turnStartedAt.remove(sid);
    final elapsedMs = startedAt == null ? 0 : DateTime.now().millisecondsSinceEpoch - startedAt;
    if (_agentTerminals.containsKey(sid)) {
      _writeAgentLog(sid, '\x1b[1;32m● Turn finished\x1b[0m\n', active: false);
    }
    var spokeLive = false;
    if (wasRunning) {
      final match = sessions.where((s) => s.id == sid);
      final title = match.isEmpty ? 'Session' : match.first.displayTitle;
      final took = elapsedMs >= 1000 ? ' after ${elapsedMs ~/ 1000}s' : '';
      _addNotification(
        'Turn complete',
        '$title finished$took',
        sessionId: sid,
        kind: 'complete',
        // Long tasks notify even when the app is open so the phone can buzz.
        notify: !appInForeground || sid != activeSessionId || elapsedMs >= 30000,
      );
      if (settings.autoPlayTts && liveText != null && liveText.trim().isNotEmpty && sid == activeSessionId) {
        spokeLive = true;
        unawaited(
          speakText(liveText.trim(), allowFallback: settings.ttsEngine != 'elevenlabs').then((ok) {
            if (!ok && services.lastTtsError != null) {
              debugPrint('Auto-play TTS failed: ${services.lastTtsError}');
            }
          }),
        );
      }
    }
    _notify();
    if (sid == activeSessionId) {
      await refreshActiveSession(silent: true);
      if (wasRunning && !spokeLive && settings.autoPlayTts && sid == activeSessionId) {
        final turns = turnsFor(sid);
        for (var i = turns.length - 1; i >= 0; i--) {
          final t = turns[i];
          if (t is AssistantTurn && t.speakText.trim().isNotEmpty) {
            unawaited(
              speakText(t.speakText.trim(), allowFallback: settings.ttsEngine != 'elevenlabs').then((ok) {
                if (!ok && services.lastTtsError != null) {
                  debugPrint('Auto-play TTS failed: ${services.lastTtsError}');
                }
              }),
            );
            break;
          }
        }
      }
    } else {
      await refreshSessions();
    }
    if (!runningSessions.contains(sid)) {
      _liveText.remove(sid);
      _liveReasoning.remove(sid);
      _liveAssistantId.remove(sid);
      _bumpMessages(sid);
      _notify();
    }
  }

  /// Cached turn-grouped view over [messagesFor] for smooth scrolling and
  /// zero per-token layout thrashing on older turns.
  List<TimelineTurn> turnsFor(String sessionId) {
    final version = _messagesVersion[sessionId] ?? 0;
    final liveText = _liveText[sessionId] ?? '';
    final liveReasoning = _liveReasoning[sessionId] ?? '';
    final running = runningSessions.contains(sessionId);
    final startedAt = turnStartedAt[sessionId];
    final cached = _turnsCache[sessionId];
    if (cached != null &&
        cached.version == version &&
        cached.liveText == liveText &&
        cached.liveReasoning == liveReasoning &&
        cached.running == running &&
        cached.startedAt == startedAt) {
      return cached.turns;
    }
    final msgs = messagesFor(sessionId);
    final turns = TurnPresenter.group(msgs, sessionRunning: running, turnStartedAt: startedAt);
    _turnsCache[sessionId] = (
      version: version,
      liveText: liveText,
      liveReasoning: liveReasoning,
      running: running,
      startedAt: startedAt,
      turns: turns,
    );
    return turns;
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
        agent: agent ?? currentAgent,
        model: currentModel,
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
    resolvedPermissions.clear();
    contextUsage = null;
    _notify();
    await refreshActiveSession();
    await refreshContextUsage();
    _cacheSessions();
    unawaited(_syncSessionVoiceInstructions(id));
  }

  void closeSession() {
    activeSessionId = null;
    _notify();
  }

  Future<void> setActiveAgent(String agent) async {
    settings.setDefaultAgent(agent);
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) {
      _notify();
      return;
    }
    try {
      await t.setAgent(id, agent);
      sessions = sessions.map((x) => x.id == id ? x.copyWith(agent: agent) : x).toList();
      _notify();
    } on TransportException catch (e) {
      _reportError(e);
    }
  }

  Future<void> setActiveModel(ModelRef model) async {
    settings.setDefaultModelRef(model.ref);
    final id = activeSessionId;
    final t = _transport;
    if (id == null || t == null) {
      _notify();
      return;
    }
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
      if (files.isNotEmpty) _offlineFiles['$sid\n$body'] = files;
      settings.queueOffline(sid, body);
      sendStatus[sid] = 'queued';
      _notify();
      return;
    }

    final localId = 'msg_local_${DateTime.now().microsecondsSinceEpoch}';
    final optimistic = SessionMessage(id: localId, type: 'user', created: DateTime.now().millisecondsSinceEpoch, text: body, files: files);
    _optimisticIds.add(localId);
    _messages.putIfAbsent(sid, () => []).add(optimistic);
    _bumpMessages(sid);
    sendStatus[sid] = 'sending';
    _notify();
    try {
      await _syncSessionVoiceInstructions(sid);
      final item = await t.prompt(sid, text: body, files: files, delivery: delivery, agent: agent, model: model ?? activeSession?.model);
      _optimisticIds.remove(localId);
      final list = _messages[sid];
      if (list != null) {
        final i = list.indexWhere((m) => m.id == localId);
        if (i >= 0) {
          list[i] = SessionMessage(id: item.id, type: 'user', created: item.created > 0 ? item.created : optimistic.created, text: body, files: files);
          _bumpMessages(sid);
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
        if (files.isNotEmpty) _offlineFiles['$sid\n$body'] = files;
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
          await t.prompt(sid, text: text, files: _offlineFiles['$sid\n$text'] ?? const [], delivery: 'steer');
          _offlineFiles.remove('$sid\n$text');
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

  /// Reverts the file changes of one reply using the server's revert endpoints.
  Future<bool> revertReplyChanges(String sessionId, String messageID) async {
    final t = _transport;
    if (t == null || runningSessions.contains(sessionId)) return false;
    try {
      final revert = await t.revertStage(sessionId, messageID, files: true);
      if (revert.files.isEmpty) {
        // Nothing to restore (for example, not a Git project): keep the chat.
        await t.revertClear(sessionId);
        _addNotification('Nothing reverted', 'No file changes could be restored, so the chat was kept');
        return false;
      }
      await t.revertCommit(sessionId);
      // A committed revert cannot be redone.
      redoStack.clear();
      if (sessionId == activeSessionId) sessionDiffs = revert.files;
      _addNotification('Reply reverted', 'File changes from this reply were reverted');
      await refreshActiveSession();
      await refreshSessions();
      return true;
    } on TransportException catch (e) {
      _reportError(e);
      return false;
    }
  }

  Future<void> regenerateAssistantMessage(String sessionId, String assistantMessageId) async {
    final msgs = messagesFor(sessionId);
    final aIdx = msgs.indexWhere((m) => m.id == assistantMessageId);
    if (aIdx < 0) return;
    SessionMessage? userMsg;
    for (var i = aIdx - 1; i >= 0; i--) {
      if (msgs[i].type == 'user') {
        userMsg = msgs[i];
        break;
      }
    }
    if (userMsg == null) return;
    final t = _transport;
    if (t != null) {
      try {
        await t.revertStage(sessionId, userMsg.id, files: true);
        await t.revertCommit(sessionId);
        await refreshActiveSession();
      } catch (_) {}
    }
    await sendPrompt(
      userMsg.text,
      files: userMsg.files,
      sessionId: sessionId,
      agent: currentAgent,
      model: currentModel,
    );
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
  static HarvController? maybeRead(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()?.notifier;
}