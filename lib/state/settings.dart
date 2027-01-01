import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';

/// Persisted app preferences and local-only chat state (drafts, pins,
/// offline outbox). Uses SharedPreferences so the same code runs in tests via
/// `SharedPreferences.setMockInitialValues({})`.
class AppSettings extends ChangeNotifier {
  final SharedPreferences _prefs;

  HarvisThemeId theme;
  double textScale;
  String defaultDelivery; // steer | queue
  bool quietHours;
  int quietStartMin;
  int quietEndMin;
  bool autoPlayTts;
  String ttsEngine; // elevenlabs | android
  String elevenLabsVoiceId;
  String elevenLabsModelId;
  bool haptics;
  bool notificationsEnabled;
  bool mediaNotification;
  bool reduceMotion;
  String chatDensity; // detailed | compact
  bool showThoughts;
  bool useBuiltinKeyboard;
  String preferredShell;
  double terminalFontSize;
  String defaultAgent;
  String? defaultModelRef;
  String workspace;
  String lastProfileId;
  final Map<String, String> drafts;
  final List<String> pinnedSessions;
  final Map<String, List<String>> offlineOutbox;

  AppSettings._(
    this._prefs, {
    required this.theme,
    required this.textScale,
    required this.defaultDelivery,
    required this.quietHours,
    required this.quietStartMin,
    required this.quietEndMin,
    required this.autoPlayTts,
    required this.ttsEngine,
    required this.elevenLabsVoiceId,
    required this.elevenLabsModelId,
    required this.haptics,
    required this.notificationsEnabled,
    required this.mediaNotification,
    required this.reduceMotion,
    required this.chatDensity,
    required this.showThoughts,
    required this.useBuiltinKeyboard,
    required this.preferredShell,
    required this.terminalFontSize,
    required this.defaultAgent,
    required this.defaultModelRef,
    required this.workspace,
    required this.lastProfileId,
    required this.drafts,
    required this.pinnedSessions,
    required this.offlineOutbox,
  });

  static const _kTheme = 'harvis.theme';
  static const _kScale = 'harvis.textScale';
  static const _kDelivery = 'harvis.delivery';
  static const _kQuiet = 'harvis.quietHours';
  static const _kQuietStart = 'harvis.quietStart';
  static const _kQuietEnd = 'harvis.quietEnd';
  static const _kTts = 'harvis.autoPlayTts';
  static const _kTtsEngine = 'harvis.ttsEngine';
  static const _kElevenVoiceId = 'harvis.elevenLabsVoiceId';
  static const _kElevenModelId = 'harvis.elevenLabsModelId';
  static const _kHaptics = 'harvis.haptics';
  static const _kNotify = 'harvis.notifications';
  static const _kMediaNotify = 'harvis.mediaNotification.v2';
  static const _kReduce = 'harvis.reduceMotion';
  static const _kDensity = 'harvis.chatDensity';
  static const _kThoughts = 'harvis.showThoughts';
  static const _kBuiltinKeyboard = 'harvis.builtinKeyboard';
  static const _kPreferredShell = 'harvis.preferredShell';
  static const _kTerminalFont = 'harvis.terminalFontSize';
  static const _kDefaultAgent = 'harvis.defaultAgent';
  static const _kDefaultModel = 'harvis.defaultModel';
  static const _kWorkspace = 'harvis.workspace';
  static const _kLastProfile = 'harvis.lastProfile';
  static const _kDrafts = 'harvis.drafts';
  static const _kPinned = 'harvis.pinned';
  static const _kOutbox = 'harvis.outbox';

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    Map<String, String> drafts = {};
    try {
      final raw = p.getString(_kDrafts);
      if (raw != null) drafts = Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {}
    Map<String, List<String>> outbox = {};
    try {
      final raw = p.getString(_kOutbox);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          outbox['$k'] = (v as List).map((e) => '$e').toList();
        });
      }
    } catch (_) {}
    return AppSettings._(
      p,
      theme: HarvisThemeIdLabel.fromId(p.getString(_kTheme)),
      textScale: (p.getDouble(_kScale) ?? 1.0).clamp(0.85, 1.40),
      defaultDelivery: p.getString(_kDelivery) ?? 'steer',
      quietHours: p.getBool(_kQuiet) ?? false,
      quietStartMin: p.getInt(_kQuietStart) ?? (22 * 60),
      quietEndMin: p.getInt(_kQuietEnd) ?? (7 * 60),
      autoPlayTts: p.getBool(_kTts) ?? false,
      ttsEngine: p.getString(_kTtsEngine) ?? 'elevenlabs',
      elevenLabsVoiceId: p.getString(_kElevenVoiceId) ?? 'rrIua2BxiuHg5SA4dAwK',
      elevenLabsModelId: p.getString(_kElevenModelId) ?? 'eleven_v3',
      haptics: p.getBool(_kHaptics) ?? true,
      notificationsEnabled: p.getBool(_kNotify) ?? true,
      mediaNotification: p.getBool(_kMediaNotify) ?? true,
      reduceMotion: p.getBool(_kReduce) ?? false,
      chatDensity: p.getString(_kDensity) == 'compact' ? 'compact' : 'detailed',
      showThoughts: p.getBool(_kThoughts) ?? true,
      useBuiltinKeyboard: p.getBool(_kBuiltinKeyboard) ?? false,
      preferredShell: p.getString(_kPreferredShell) ?? 'fish',
      terminalFontSize: (p.getDouble(_kTerminalFont) ?? 12.5).clamp(9.0, 24.0),
      defaultAgent: p.getString(_kDefaultAgent) ?? 'build',
      defaultModelRef: p.getString(_kDefaultModel),
      workspace: p.getString(_kWorkspace) ?? '',
      lastProfileId: p.getString(_kLastProfile) ?? '',
      drafts: drafts,
      pinnedSessions: p.getStringList(_kPinned) ?? const [],
      offlineOutbox: outbox,
    );
  }

  Future<void> _save() async {
    await _prefs.setString(_kTheme, theme.name);
    await _prefs.setDouble(_kScale, textScale);
    await _prefs.setString(_kDelivery, defaultDelivery);
    await _prefs.setBool(_kQuiet, quietHours);
    await _prefs.setInt(_kQuietStart, quietStartMin);
    await _prefs.setInt(_kQuietEnd, quietEndMin);
    await _prefs.setBool(_kTts, autoPlayTts);
    await _prefs.setString(_kTtsEngine, ttsEngine);
    await _prefs.setString(_kElevenVoiceId, elevenLabsVoiceId);
    await _prefs.setString(_kElevenModelId, elevenLabsModelId);
    await _prefs.setBool(_kHaptics, haptics);
    await _prefs.setBool(_kNotify, notificationsEnabled);
    await _prefs.setBool(_kMediaNotify, mediaNotification);
    await _prefs.setBool(_kReduce, reduceMotion);
    await _prefs.setString(_kDensity, chatDensity);
    await _prefs.setBool(_kThoughts, showThoughts);
    await _prefs.setBool(_kBuiltinKeyboard, useBuiltinKeyboard);
    await _prefs.setString(_kPreferredShell, preferredShell);
    await _prefs.setDouble(_kTerminalFont, terminalFontSize);
    await _prefs.setString(_kDefaultAgent, defaultAgent);
    if (defaultModelRef != null && defaultModelRef!.isNotEmpty) {
      await _prefs.setString(_kDefaultModel, defaultModelRef!);
    } else {
      await _prefs.remove(_kDefaultModel);
    }
    await _prefs.setString(_kWorkspace, workspace);
    await _prefs.setString(_kLastProfile, lastProfileId);
    await _prefs.setStringList(_kPinned, pinnedSessions);
  }

  void setTheme(HarvisThemeId v) {
    theme = v;
    notifyListeners();
    _save();
  }

  void setTextScale(double v) {
    textScale = v.clamp(0.85, 1.40);
    notifyListeners();
    _save();
  }

  void setDelivery(String v) {
    defaultDelivery = v == 'queue' ? 'queue' : 'steer';
    notifyListeners();
    _save();
  }

  void setQuietHours(bool on) {
    quietHours = on;
    notifyListeners();
    _save();
  }

  void setQuietRange(int startMin, int endMin) {
    quietStartMin = startMin.clamp(0, 1439);
    quietEndMin = endMin.clamp(0, 1439);
    notifyListeners();
    _save();
  }

  void setAutoPlayTts(bool on) {
    autoPlayTts = on;
    notifyListeners();
    _save();
  }

  void setTtsEngine(String engine) {
    ttsEngine = engine == 'android' ? 'android' : 'elevenlabs';
    notifyListeners();
    _save();
  }

  void setElevenLabsVoiceId(String voiceId) {
    final v = voiceId.trim();
    elevenLabsVoiceId = v.isEmpty ? 'rrIua2BxiuHg5SA4dAwK' : v;
    notifyListeners();
    _save();
  }

  void setElevenLabsModelId(String modelId) {
    final m = modelId.trim();
    elevenLabsModelId = m.isEmpty ? 'eleven_v3' : m;
    notifyListeners();
    _save();
  }

  void setHaptics(bool on) {
    haptics = on;
    notifyListeners();
    _save();
  }

  void setNotificationsEnabled(bool on) {
    notificationsEnabled = on;
    notifyListeners();
    _save();
  }

  void setMediaNotification(bool on) {
    mediaNotification = on;
    notifyListeners();
    _save();
  }

  void setReduceMotion(bool on) {
    reduceMotion = on;
    notifyListeners();
    _save();
  }

  void setChatDensity(String v) {
    chatDensity = v == 'compact' ? 'compact' : 'detailed';
    notifyListeners();
    _save();
  }

  void setShowThoughts(bool on) {
    showThoughts = on;
    notifyListeners();
    _save();
  }

  void setUseBuiltinKeyboard(bool on) {
    useBuiltinKeyboard = on;
    notifyListeners();
    _save();
  }

  void setPreferredShell(String shell) {
    preferredShell = shell;
    notifyListeners();
    _save();
  }

  void setTerminalFontSize(double size) {
    terminalFontSize = size.clamp(9.0, 24.0);
    notifyListeners();
    _save();
  }

  void setDefaultAgent(String agent) {
    defaultAgent = agent;
    notifyListeners();
    _save();
  }

  void setDefaultModelRef(String? ref) {
    defaultModelRef = ref;
    notifyListeners();
    _save();
  }

  void setWorkspace(String dir) {
    workspace = dir;
    notifyListeners();
    _save();
  }

  void setLastProfile(String id) {
    lastProfileId = id;
    _save();
  }

  bool get isQuietNow {
    if (!quietHours) return false;
    final now = DateTime.now();
    final m = now.hour * 60 + now.minute;
    if (quietStartMin == quietEndMin) return false;
    if (quietStartMin < quietEndMin) return m >= quietStartMin && m < quietEndMin;
    return m >= quietStartMin || m < quietEndMin;
  }

  // ── Drafts (per session, persisted across restarts) ─────────────────────
  String draftFor(String sessionId) => drafts[sessionId] ?? '';

  void setDraft(String sessionId, String text) {
    if (text.isEmpty) {
      if (drafts.remove(sessionId) == null) return;
    } else {
      if (drafts[sessionId] == text) return;
      drafts[sessionId] = text;
    }
    _prefs.setString(_kDrafts, jsonEncode(drafts));
  }

  // ── Pinned sessions (local) ─────────────────────────────────────────────
  bool isPinned(String id) => pinnedSessions.contains(id);

  void togglePin(String id) {
    if (pinnedSessions.contains(id)) {
      pinnedSessions.remove(id);
    } else {
      pinnedSessions.add(id);
    }
    notifyListeners();
    _save();
  }

  // ── Offline outbox (queued prompts while read-only/offline) ─────────────
  void queueOffline(String sessionId, String text) {
    offlineOutbox.putIfAbsent(sessionId, () => []).add(text);
    notifyListeners();
    _prefs.setString(_kOutbox, jsonEncode(offlineOutbox));
  }

  List<String> takeOffline(String sessionId) {
    final list = offlineOutbox.remove(sessionId);
    if (list == null || list.isEmpty) return const [];
    notifyListeners();
    _prefs.setString(_kOutbox, jsonEncode(offlineOutbox));
    return list;
  }

  int get offlinePendingCount => offlineOutbox.values.fold(0, (a, b) => a + b.length);

  Future<void> clearCache(List<String> cacheKeys) async {
    for (final k in cacheKeys) {
      await _prefs.remove(k);
    }
    notifyListeners();
  }
}
