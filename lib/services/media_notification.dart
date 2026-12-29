import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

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
  static String _lastTrackSig = '';

  static HarvisAudioHandler? get handler => _handler;

  /// Initializes audio_service. Returns null on unsupported platforms (tests,
  /// non-Android), matching the old Noop behavior.
  static Future<HarvisAudioHandler?> init() async {
    if (_handler != null) return _handler;
    try {
      final h = await initAudio();
      _handler = h;
      // The extra island notification duplicated the media notification (two
      // entries on Xiaomi). HyperOS floats the standard media notification to
      // the island itself, so only clear any leftover island notification.
      await HyperIsland.detach();
      return h;
    } catch (e, st) {
      debugPrint('audio_service init failed: $e\n$st');
      return null;
    }
  }

  static Future<void> dispose() async {
    await _handler?.stop();
    await HyperIsland.detach();
    _handler = null;
    _lastTrackSig = '';
  }

  /// Publishes the desktop track + playback state to the media session.
  /// The track (and its artwork) is republished only when it changes; later
  /// calls just update the playback state and position.
  static Future<void> update(CompanionMedia media, {Future<Uint8List?> Function()? fetchArt}) async {
    final h = _handler;
    if (h == null) return;

    final active = media.title.isNotEmpty || media.artist.isNotEmpty;
    if (!active) {
      await clear();
      return;
    }

    final trackSig = '${media.player}|${media.title}|${media.artist}|${media.durationMs}|${media.art}';
    if (trackSig != _lastTrackSig) {
      _lastTrackSig = trackSig;
      Uri? artUri;
      h.art = null;
      if (fetchArt != null && media.art.isNotEmpty) {
        try {
          final bytes = await fetchArt();
          if (bytes != null) {
            h.art = bytes;
            artUri = await _writeArt(bytes);
          }
        } catch (e) {
          debugPrint('artwork fetch failed: $e');
        }
      }
      await h.setTrack(
        id: '${media.player}:${media.title}',
        title: media.title,
        artist: media.artist,
        duration: media.durationMs > 0 ? Duration(milliseconds: media.durationMs) : null,
        artUri: artUri,
      );
    }

    h.updatePlayback(
      playing: media.isPlaying,
      state: AudioProcessingState.ready,
      position: Duration(milliseconds: media.positionMs),
      bufferedPosition: Duration(milliseconds: media.positionMs),
    );
  }

  /// audio_service takes artwork as a URI, so the cover is written to a file.
  static Future<Uri?> _writeArt(Uint8List bytes) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/harvis_art_${bytes.length}_${bytes.hashCode}.img');
      await file.writeAsBytes(bytes, flush: true);
      return file.uri;
    } catch (e) {
      debugPrint('artwork write failed: $e');
      return null;
    }
  }

  /// Clears the media session (player idle / setting turned off).
  static Future<void> clear() async {
    final h = _handler;
    if (h == null) return;
    h.art = null;
    await h.setTrack(id: '', title: '', artist: '');
    h.updatePlayback(playing: false, state: AudioProcessingState.idle);
    _lastTrackSig = '';
  }
}

/// Background entry point kept for parity with the old API; with audio_service
/// the buttons are delivered to the handler, so this is a no-op.
@pragma('vm:entry-point')
void harvisMediaNotificationAction(dynamic _) {
  unawaited(Future.value());
}
