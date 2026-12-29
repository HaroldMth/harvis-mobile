import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'harvis_audio_handler.dart';

/// Mirrors the current desktop track and play state to a Xiaomi Hyper Island.
///
/// On non-Xiaomi phones, or when Focus Notification permission is off, every
/// call is a no-op, so it is safe to attach everywhere. The island shows on
/// HyperOS 3 only (Media Notifications auto-float), and never crashes on other
/// devices.
class HyperIsland {
  static const _ch = MethodChannel('harvis/hyper_island');
  static final List<StreamSubscription> _subs = [];

  /// "ok" | "not_xiaomi" | "no_focus_permission" | "unsupported_platform"
  static Future<String> status() async {
    if (!Platform.isAndroid) return 'unsupported_platform';
    try {
      return await _ch.invokeMethod<String>('status') ?? 'not_xiaomi';
    } on PlatformException {
      return 'not_xiaomi';
    }
  }

  static Future<void> attach(HarvisAudioHandler handler) async {
    if (!Platform.isAndroid) return;
    await detach();

    MediaItem? item;
    var playing = false;
    String? lastKey;

    Future<void> push() async {
      final m = item;
      if (m == null) return;
      final key = '${m.title}|${m.artist}|$playing';
      if (key == lastKey) return;
      lastKey = key;
      // Kotlin posts nothing unless this is a Xiaomi phone with Focus
      // Notification permission, so it is safe (and cheap) to call everywhere.
      try {
        await _ch.invokeMethod('show', {
          'title': m.title,
          'artist': m.artist ?? '',
          'playing': playing,
          'art': handler.art,
        });
      } on PlatformException catch (e) {
        debugPrint('hyper island show failed: $e');
      }
    }

    _subs.add(handler.mediaItem.listen((m) {
      item = m;
      push();
    }));
    _subs.add(handler.playbackState.map((s) => s.playing).distinct().listen((p) {
      playing = p;
      push();
    }));
    _subs.add(handler.playbackState
        .map((s) => s.processingState)
        .distinct()
        .where((s) => s == AudioProcessingState.idle)
        .listen((_) {
      lastKey = null;
      _ch.invokeMethod('hide').catchError((Object e) => debugPrint('hyper island hide failed: $e'));
    }));
  }

  static Future<void> detach() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    if (Platform.isAndroid) {
      try {
        await _ch.invokeMethod('hide');
      } on PlatformException catch (_) {}
    }
  }
}
