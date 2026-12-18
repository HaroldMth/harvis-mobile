import 'dart:async';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';

import '../protocol/companion.dart';
import 'harvis_audio_handler.dart';
import 'hyper_island.dart';

/// Owns the audio_service media session that mirrors the desktop player.
///
/// This replaces the old flutter_local_notifications media notification: it
/// drives the standard Android MediaStyle notification (previous, play/pause,
/// next, seek) and, on HyperOS 3, the Xiaomi Hyper Island. Buttons are handled
/// by audio_service's MediaSession and routed to the companion by
/// [HarvisAudioHandler.onMediaAction].
class DesktopMediaSession {
  DesktopMediaSession._();

  static HarvisAudioHandler? _handler;
  static String _lastSig = '';

  static HarvisAudioHandler? get handler => _handler;

  /// Initializes audio_service. Returns null on unsupported platforms (tests,
  /// non-Android), matching the old Noop behavior.
  static Future<HarvisAudioHandler?> init() async {
    if (_handler != null) return _handler;
    try {
      final h = await initAudio();
      _handler = h;
      await HyperIsland.attach(h);
      return h;
    } catch (_) {
      return null;
    }
  }

  static Future<void> dispose() async {
    await _handler?.stop();
    await HyperIsland.detach();
    _handler = null;
    _lastSig = '';
  }

  /// Publishes the desktop track + playback state to the media session.
  /// Downloads artwork only when the track (and its cover) actually changes.
  static Future<void> update(CompanionMedia media, {Future<Uint8List?> Function()? fetchArt}) async {
    final h = _handler;
    if (h == null) return;
    final sig = '${media.title}|${media.artist}|${media.status}|${media.durationMs}|${media.positionMs}|${media.art}';
    final changed = sig != _lastSig;
    _lastSig = sig;

    final playing = media.isPlaying;
    final active = media.title.isNotEmpty || media.artist.isNotEmpty;
    if (!active) {
      await h.setTrack(id: '', title: '', artist: '');
      h.updatePlayback(playing: false, state: AudioProcessingState.idle);
      return;
    }

    final duration = media.durationMs > 0 ? Duration(milliseconds: media.durationMs) : null;
    await h.setTrack(
      id: '${media.player}:${media.title}',
      title: media.title,
      artist: media.artist,
      duration: duration,
    );
    h.updatePlayback(
      playing: playing,
      state: playing ? AudioProcessingState.ready : AudioProcessingState.ready,
      position: Duration(milliseconds: media.positionMs),
      bufferedPosition: Duration(milliseconds: media.positionMs),
    );

    // Artwork: refresh only when the track or its art URL changed.
    if (changed && fetchArt != null && media.art.isNotEmpty) {
      try {
        final bytes = await fetchArt();
        h.art = bytes;
      } catch (_) {
        h.art = null;
      }
    }
  }

  /// Clears the media session (player idle / setting turned off).
  static Future<void> clear() async {
    final h = _handler;
    if (h == null) return;
    h.art = null;
    await h.setTrack(id: '', title: '', artist: '');
    h.updatePlayback(playing: false, state: AudioProcessingState.idle);
    _lastSig = '';
  }
}

/// Background entry point kept for parity with the old API; with audio_service
/// the buttons are delivered to the handler, so this is a no-op.
@pragma('vm:entry-point')
void harvisMediaNotificationAction(dynamic _) {
  unawaited(Future.value());
}
