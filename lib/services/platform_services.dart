import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../protocol/companion.dart';
import 'media_notification.dart';

/// Platform capabilities used by the controller and UI. Kept behind an
/// interface so widget tests run without plugins.
abstract class PlatformServices {
  ValueListenable<bool> get isSpeaking;
  String get elevenLabsApiKey;
  String? get lastTtsError;

  Future<void> init();
  Future<void> setElevenLabsApiKey(String key);
  void configureTts({
    HarvCompanionClient? companion,
    required bool useElevenLabs,
    required String voiceId,
    required String modelId,
  });

  Future<void> notify(int id, String title, String body);
  void configureMediaNotification({required Future<void> Function(String action, {Duration? seekTo}) onAction});
  Future<void> showMediaNotification({required CompanionMedia media, required String profileId});
  Future<void> cancelMediaNotification();
  Future<bool> speak(String text, {bool allowFallback = true});
  Future<void> stopSpeaking();
  Future<void> haptic();
  Future<void> shareText(String text, {String? subject});
  Future<void> shareFile(String path, {String? subject, String? text});
  Future<bool> requestMic();
  Future<bool> requestCamera();
  Future<bool> requestNotifications();
  Future<bool> startListening({
    required void Function(String text, bool isFinal) onResult,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  });
  Future<void> stopListening();
  Future<void> cancelListening();
}

class DeviceServices implements PlatformServices {
  static const _kElevenKey = 'harvis.elevenlabs.apiKey';
  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _elevenPlayer = AudioPlayer();
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  final stt.SpeechToText _speech = stt.SpeechToText();
  final ValueNotifier<bool> _speaking = ValueNotifier<bool>(false);

  bool _notificationsReady = false;
  bool _speechInitialized = false;
  void Function(String)? _statusCb;
  void Function(String)? _errorCb;

  HarvCompanionClient? _companion;
  bool _useElevenLabs = true;
  String _voiceId = 'rrIua2BxiuHg5SA4dAwK';
  String _modelId = 'eleven_v3';
  String _elevenLabsApiKey = '';
  String? _lastTtsError;
  int _speakSeq = 0;

  @override
  String get elevenLabsApiKey => _elevenLabsApiKey;

  @override
  String? get lastTtsError => _lastTtsError;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'harvis_events',
    'HARVIS events',
    description: 'Turn completions, approvals and questions',
    importance: Importance.high,
  );

  @override
  ValueListenable<bool> get isSpeaking => _speaking;

  @override
  Future<void> init() async {
    try {
      _elevenLabsApiKey = (await _secure.read(key: _kElevenKey))?.trim() ?? '';
    } catch (_) {}
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _notifications.initialize(
        const InitializationSettings(android: android),
        onDidReceiveBackgroundNotificationResponse: harvisMediaNotificationAction,
      );
      final androidImpl = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await androidImpl?.createNotificationChannel(_channel);
      _notificationsReady = true;
    } catch (_) {
      _notificationsReady = false;
    }
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
      _tts.setStartHandler(() => _speaking.value = true);
      _tts.setCompletionHandler(() => _speaking.value = false);
      _tts.setCancelHandler(() => _speaking.value = false);
      _tts.setErrorHandler((_) => _speaking.value = false);
    } catch (_) {}
    try {
      _elevenPlayer.onPlayerComplete.listen((_) {
        _speaking.value = false;
      });
      _elevenPlayer.onPlayerStateChanged.listen((state) {
        if (state == PlayerState.completed || state == PlayerState.stopped) {
          _speaking.value = false;
        }
      });
    } catch (_) {}
  }

  @override
  Future<void> setElevenLabsApiKey(String key) async {
    final trimmed = key.trim();
    _elevenLabsApiKey = trimmed;
    try {
      if (trimmed.isEmpty) {
        await _secure.delete(key: _kElevenKey);
      } else {
        await _secure.write(key: _kElevenKey, value: trimmed);
      }
    } catch (_) {}
  }

  @override
  void configureTts({
    HarvCompanionClient? companion,
    required bool useElevenLabs,
    required String voiceId,
    required String modelId,
  }) {
    _companion = companion;
    _useElevenLabs = useElevenLabs;
    _voiceId = voiceId.trim().isEmpty ? 'rrIua2BxiuHg5SA4dAwK' : voiceId.trim();
    _modelId = modelId.trim().isEmpty ? 'eleven_v3' : modelId.trim();
  }

  @override
  Future<void> notify(int id, String title, String body) async {
    if (!_notificationsReady) return;
    try {
      final androidImpl = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidImpl?.areNotificationsEnabled() ?? true;
      if (!granted) {
        final status = await Permission.notification.status;
        if (!status.isGranted) return;
      }
      const details = AndroidNotificationDetails(
        'harvis_events',
        'HARVIS events',
        channelDescription: 'Turn completions, approvals and questions',
        importance: Importance.high,
        priority: Priority.high,
      );
      await _notifications.show(id, title, body, const NotificationDetails(android: details));
    } catch (_) {}
  }

  @override
  void configureMediaNotification({required Future<void> Function(String action, {Duration? seekTo}) onAction}) {
    final h = DesktopMediaSession.handler;
    if (h != null) {
      // The controller refreshes state itself after every action.
      h.onMediaAction = (action, {Duration? seekTo}) => onAction(action, seekTo: seekTo);
      h.onRefresh = () async => onAction('refresh');
    }
  }

  @override
  Future<void> showMediaNotification({required CompanionMedia media, required String profileId}) async {
    try {
      final granted = await _notifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.areNotificationsEnabled() ?? true;
      if (!granted && !(await Permission.notification.isGranted)) {
        // Media notifications on Android 13+ still need POST_NOTIFICATIONS;
        // if denied, nothing is shown.
      }
      await DesktopMediaSession.update(
        media,
        fetchArt: () async {
          final h = DesktopMediaSession.handler;
          if (h == null) return null;
          final comp = _companion;
          if (comp == null) return null;
          return comp.artwork();
        },
      );
    } catch (e) {
      debugPrint('showMediaNotification failed: $e');
    }
  }

  @override
  Future<void> cancelMediaNotification() async {
    try {
      await DesktopMediaSession.clear();
    } catch (e) {
      debugPrint('cancelMediaNotification failed: $e');
    }
  }

  /// Strips Markdown formatting while preserving Eleven v3 `[audio tags]`.
  static String cleanForElevenLabs(String raw) {
    var s = raw
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' code block. ')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1) ?? '')
        .replaceAll(RegExp(r'[*_`#>|]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > 2400) s = s.substring(0, 2400);
    return s;
  }

  /// Removes `[square bracket]` v3 cues before sending to Android's native TTS.
  static String stripAudioTags(String text) =>
      text.replaceAll(RegExp(r'\[[^\]]{1,64}\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Extracts `ELEVENLABS_API_KEY` from shell token files such as `~/.tokens`.
  static String parseElevenLabsKeyFromTokens(String content) {
    final decl = RegExp(r'^(?:export\s+)?ELEVENLABS_API_KEY\s*=\s*(.+)$');
    for (final rawLine in LineSplitter.split(content)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final m = decl.firstMatch(line);
      if (m == null) continue;
      final rhs = m.group(1)!.trim();
      if (rhs.isEmpty) continue;
      final first = rhs[0];
      if (first == '"' || first == "'") {
        final close = rhs.indexOf(first, 1);
        final inner = close > 0 ? rhs.substring(1, close) : rhs.substring(1);
        return inner.trim();
      }
      final hash = rhs.indexOf(' #');
      final val = (hash >= 0 ? rhs.substring(0, hash) : rhs).trim();
      if (val.isNotEmpty) return val;
    }
    return '';
  }

  Future<Uint8List?> _fetchDirectElevenLabs(String text) async {
    final key = _elevenLabsApiKey.trim();
    if (key.isEmpty) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final voice = Uri.encodeComponent(_voiceId);
      final uri = Uri.parse('https://api.elevenlabs.io/v1/text-to-speech/$voice?output_format=mp3_44100_128');
      final req = await client.postUrl(uri);
      req.headers.set('xi-api-key', key);
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.headers.set(HttpHeaders.acceptHeader, 'audio/mpeg');
      final payload = utf8.encode(jsonEncode({
        'text': text,
        'model_id': _modelId,
        'voice_settings': {'stability': 0.5, 'similarity_boost': 0.75},
      }));
      req.contentLength = payload.length;
      req.add(payload);
      final resp = await req.close().timeout(const Duration(seconds: 30));
      final builder = BytesBuilder(copy: false);
      await for (final chunk in resp) {
        builder.add(chunk);
      }
      final bytes = builder.takeBytes();
      if (resp.statusCode >= 200 && resp.statusCode < 300 && bytes.isNotEmpty) {
        return bytes;
      }
      final msg = utf8.decode(bytes, allowMalformed: true);
      _lastTtsError = 'ElevenLabs HTTP ${resp.statusCode}: ${msg.length > 140 ? msg.substring(0, 140) : msg}';
      return null;
    } catch (e) {
      _lastTtsError = 'ElevenLabs request failed: $e';
      return null;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<bool> speak(String text, {bool allowFallback = true}) async {
    final seq = ++_speakSeq;
    _lastTtsError = null;
    final clean = cleanForElevenLabs(text);
    if (clean.isEmpty) return false;

    await stopSpeaking();
    _speakSeq = seq;
    _speaking.value = true;

    if (_useElevenLabs) {
      Uint8List? audioBytes;
      if (_elevenLabsApiKey.isNotEmpty) {
        audioBytes = await _fetchDirectElevenLabs(clean);
      }
      if (audioBytes == null && _companion != null) {
        try {
          audioBytes = await _companion!.synthesizeSpeech(
            clean,
            voiceId: _voiceId,
            modelId: _modelId,
          );
        } catch (e) {
          _lastTtsError = '$e';
        }
      }
      if (audioBytes == null && _lastTtsError == null && _elevenLabsApiKey.isEmpty && _companion == null) {
        _lastTtsError = 'No ElevenLabs API key configured (add in Settings or import from ~/.tokens).';
      }
      if (seq != _speakSeq) return false;
      if (audioBytes != null && audioBytes.isNotEmpty) {
        try {
          final dir = await getTemporaryDirectory();
          final file = File('${dir.path}/harvis_eleven_tts.mp3');
          await file.writeAsBytes(audioBytes, flush: true);
          if (seq != _speakSeq) return false;
          await _elevenPlayer.play(DeviceFileSource(file.path));
          return true;
        } catch (e) {
          _lastTtsError = 'Audio playback failed: $e';
        }
      }
      if (!allowFallback) {
        _lastTtsError ??= 'ElevenLabs TTS failed.';
        _speaking.value = false;
        return false;
      }
    }

    if (seq != _speakSeq) return false;
    final fallbackText = stripAudioTags(clean);
    if (fallbackText.isEmpty) {
      _speaking.value = false;
      return false;
    }
    try {
      var trimmed = fallbackText;
      if (trimmed.length > 3800) trimmed = trimmed.substring(0, 3800);
      final res = await _tts.speak(trimmed);
      if (res != 1) {
        _speaking.value = false;
        return false;
      }
      return true;
    } catch (_) {
      _speaking.value = false;
      return false;
    }
  }

  @override
  Future<void> stopSpeaking() async {
    _speakSeq++;
    try {
      await _elevenPlayer.stop();
    } catch (_) {}
    try {
      await _tts.stop();
    } catch (_) {}
    _speaking.value = false;
  }

  @override
  Future<void> haptic() async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {}
  }

  @override
  Future<void> shareText(String text, {String? subject}) async {
    try {
      await Share.share(text, subject: subject);
    } catch (_) {}
  }

  @override
  Future<void> shareFile(String path, {String? subject, String? text}) async {
    try {
      await Share.shareXFiles([XFile(path)], subject: subject, text: text);
    } catch (_) {
      if (text != null) await shareText(text, subject: subject);
    }
  }

  @override
  Future<bool> requestMic() async {
    try {
      final s = await Permission.microphone.request();
      return s.isGranted;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestCamera() async {
    try {
      final s = await Permission.camera.request();
      return s.isGranted;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestNotifications() async {
    try {
      final androidImpl = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final ok = await androidImpl?.requestNotificationsPermission();
      if (ok == true) return true;
      final s = await Permission.notification.request();
      return s.isGranted;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startListening({
    required void Function(String text, bool isFinal) onResult,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async {
    try {
      final micOk = await requestMic();
      if (!micOk) return false;
      _statusCb = onStatus;
      _errorCb = onError;
      if (!_speechInitialized) {
        _speechInitialized = await _speech.initialize(
          onStatus: (s) => _statusCb?.call(s),
          onError: (e) => _errorCb?.call(e.errorMsg),
        );
      }
      if (!_speechInitialized) return false;
      await _speech.listen(
        onResult: (r) => onResult(r.recognizedWords, r.finalResult),
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.dictation,
        ),
      );
      return true;
    } catch (e) {
      onError?.call('$e');
      return false;
    }
  }

  @override
  Future<void> stopListening() async {
    try {
      await _speech.stop();
    } catch (_) {}
  }

  @override
  Future<void> cancelListening() async {
    try {
      await _speech.cancel();
    } catch (_) {}
  }
}

class NoopServices implements PlatformServices {
  final List<String> spoken = [];
  final List<String> shared = [];
  final List<String> notifications = [];
  String? testsMediaNotification;
  final ValueNotifier<bool> _speaking = ValueNotifier<bool>(false);
  String _elevenApiKey = '';
  bool useElevenLabs = true;
  String voiceId = 'rrIua2BxiuHg5SA4dAwK';
  String modelId = 'eleven_v3';
  String? simulatedTtsError;
  bool simulateElevenFailure = false;

  @override
  ValueListenable<bool> get isSpeaking => _speaking;

  @override
  String get elevenLabsApiKey => _elevenApiKey;

  @override
  String? get lastTtsError => simulatedTtsError;

  @override
  Future<void> init() async {}

  @override
  Future<void> setElevenLabsApiKey(String key) async {
    _elevenApiKey = key.trim();
  }

  @override
  void configureTts({
    HarvCompanionClient? companion,
    required bool useElevenLabs,
    required String voiceId,
    required String modelId,
  }) {
    this.useElevenLabs = useElevenLabs;
    this.voiceId = voiceId;
    this.modelId = modelId;
  }

  @override
  Future<void> notify(int id, String title, String body) async => notifications.add('$title|$body');

  @override
  void configureMediaNotification({required Future<void> Function(String action, {Duration? seekTo}) onAction}) {}

  @override
  Future<void> showMediaNotification({required CompanionMedia media, required String profileId}) async {
    testsMediaNotification = '$profileId|${media.title}|${media.artist}|${media.status}';
  }

  @override
  Future<void> cancelMediaNotification() async {
    testsMediaNotification = null;
  }

  @override
  Future<bool> speak(String text, {bool allowFallback = true}) async {
    if (useElevenLabs && simulateElevenFailure && _elevenApiKey.isEmpty) {
      simulatedTtsError ??= 'No ElevenLabs API key configured (add in Settings or import from ~/.tokens).';
      if (!allowFallback) {
        _speaking.value = false;
        return false;
      }
    }
    simulatedTtsError = null;
    spoken.add(text);
    _speaking.value = true;
    return true;
  }

  @override
  Future<void> stopSpeaking() async {
    _speaking.value = false;
  }

  @override
  Future<void> haptic() async {}
  @override
  Future<void> shareText(String text, {String? subject}) async => shared.add(text);
  @override
  Future<void> shareFile(String path, {String? subject, String? text}) async => shared.add(path);
  @override
  Future<bool> requestMic() async => true;
  @override
  Future<bool> requestCamera() async => true;
  @override
  Future<bool> requestNotifications() async => true;
  @override
  Future<bool> startListening({
    required void Function(String text, bool isFinal) onResult,
    void Function(String status)? onStatus,
    void Function(String error)? onError,
  }) async =>
      false;
  @override
  Future<void> stopListening() async {}
  @override
  Future<void> cancelListening() async {}
}
