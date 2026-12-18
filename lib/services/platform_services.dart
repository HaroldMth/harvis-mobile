import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Platform capabilities used by the controller and UI. Kept behind an
/// interface so widget tests run without plugins.
abstract class PlatformServices {
  ValueListenable<bool> get isSpeaking;
  Future<void> init();
  Future<void> notify(int id, String title, String body);
  Future<void> speak(String text);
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
  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _speech = stt.SpeechToText();
  final ValueNotifier<bool> _speaking = ValueNotifier<bool>(false);
  bool _notificationsReady = false;
  bool _speechInitialized = false;
  void Function(String)? _statusCb;
  void Function(String)? _errorCb;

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
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _notifications.initialize(const InitializationSettings(android: android));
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
  Future<void> speak(String text) async {
    try {
      await _tts.stop();
      _speaking.value = true;
      var clean = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' code block. ').replaceAll(RegExp(r'[*_`#>|]+'), '');
      if (clean.length > 3800) clean = clean.substring(0, 3800);
      final res = await _tts.speak(clean);
      if (res != 1) _speaking.value = false;
    } catch (_) {
      _speaking.value = false;
    }
  }

  @override
  Future<void> stopSpeaking() async {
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
  final ValueNotifier<bool> _speaking = ValueNotifier<bool>(false);

  @override
  ValueListenable<bool> get isSpeaking => _speaking;

  @override
  Future<void> init() async {}
  @override
  Future<void> notify(int id, String title, String body) async => notifications.add('$title|$body');
  @override
  Future<void> speak(String text) async {
    spoken.add(text);
    _speaking.value = true;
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
