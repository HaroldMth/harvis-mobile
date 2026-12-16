import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

/// Platform capabilities used by the controller and UI. Kept behind an
/// interface so widget tests run without plugins.
abstract class PlatformServices {
  Future<void> init();
  Future<void> notify(int id, String title, String body);
  Future<void> speak(String text);
  Future<void> stopSpeaking();
  Future<void> haptic();
  Future<void> shareText(String text, {String? subject});
  Future<bool> requestMic();
  Future<bool> requestCamera();
  Future<bool> requestNotifications();
}

class DeviceServices implements PlatformServices {
  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  final FlutterTts _tts = FlutterTts();
  bool _notificationsReady = false;

  @override
  Future<void> init() async {
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _notifications.initialize(const InitializationSettings(android: android));
      _notificationsReady = true;
    } catch (_) {
      _notificationsReady = false;
    }
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5);
    } catch (_) {}
  }

  @override
  Future<void> notify(int id, String title, String body) async {
    if (!_notificationsReady) return;
    try {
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
      await _tts.speak(text);
    } catch (_) {}
  }

  @override
  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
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
      final s = await Permission.notification.request();
      return s.isGranted;
    } catch (_) {
      return false;
    }
  }
}

class NoopServices implements PlatformServices {
  final List<String> spoken = [];
  final List<String> shared = [];
  final List<String> notifications = [];

  @override
  Future<void> init() async {}
  @override
  Future<void> notify(int id, String title, String body) async => notifications.add('$title|$body');
  @override
  Future<void> speak(String text) async => spoken.add(text);
  @override
  Future<void> stopSpeaking() async {}
  @override
  Future<void> haptic() async {}
  @override
  Future<void> shareText(String text, {String? subject}) async => shared.add(text);
  @override
  Future<bool> requestMic() async => true;
  @override
  Future<bool> requestCamera() async => true;
  @override
  Future<bool> requestNotifications() async => true;
}
