import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';

/// Bridge that exposes the desktop player through the system media session.
///
/// The real audio runs on the HARVIS desktop (playerctl / MPRIS). This handler
/// drives the standard Android MediaStyle notification and the Xiaomi Hyper
/// Island by publishing the desktop's current track, playback state and
/// position, and turns notification/island buttons back into companion calls.
/// It never plays audio on the phone itself.
class HarvisAudioHandler extends BaseAudioHandler {
  /// Callback for media controls. [action] is 'previous', 'play_pause',
  /// 'next' or 'seek'; [seekTo] carries the target position for seek.
  Future<void> Function(String action, {Duration? seekTo})? onMediaAction;

  /// Fetches fresh state from the desktop (media + artwork) after a control
  /// tap, so the notification and island update immediately.
  Future<void> Function()? onRefresh;

  /// Album art for the current track, passed to the Hyper Island channel.
  Uint8List? art;

  /// Whether a track is currently exposed (a player is active on the desktop).
  bool active = false;

  /// Publishes a single media item that mirrors the desktop track.
  Future<void> setTrack({
    required String id,
    required String title,
    required String artist,
    Duration? duration,
    Uri? artUri,
  }) async {
    active = title.isNotEmpty || artist.isNotEmpty;
    if (!active) {
      queue.value = const [];
      mediaItem.add(null);
      playbackState.add(PlaybackState(processingState: AudioProcessingState.idle));
      return;
    }
    final item = MediaItem(
      id: id,
      title: title.isEmpty ? 'Desktop media' : title,
      artist: artist,
      duration: duration,
      artUri: artUri,
    );
    queue.value = [item];
    mediaItem.add(item);
  }

  void updatePlayback({
    required bool playing,
    required AudioProcessingState state,
    Duration position = Duration.zero,
    Duration bufferedPosition = Duration.zero,
  }) {
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: state,
      playing: playing,
      updatePosition: position,
      bufferedPosition: bufferedPosition,
      speed: 1.0,
      queueIndex: 0,
    ));
  }

  @override
  Future<void> play() async {
    await onMediaAction?.call('play_pause');
  }

  @override
  Future<void> pause() async {
    await onMediaAction?.call('play_pause');
  }

  @override
  Future<void> skipToNext() async {
    await onMediaAction?.call('next');
  }

  @override
  Future<void> skipToPrevious() async {
    await onMediaAction?.call('previous');
  }

  @override
  Future<void> seek(Duration position) async {
    await onMediaAction?.call('seek', seekTo: position);
    await onRefresh?.call();
  }

  @override
  Future<void> stop() async {
    queue.value = const [];
    mediaItem.add(null);
    playbackState.add(PlaybackState(processingState: AudioProcessingState.idle));
  }
}

/// Initializes the audio_service foreground service. Call once from main()
/// before runApp so the MediaSession and notification channel exist.
Future<HarvisAudioHandler> initAudio() {
  return AudioService.init(
    builder: () => HarvisAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.example.harvis_mobile.audio',
      androidNotificationChannelName: 'HARVIS desktop playback',
      // Keep the foreground service (and so the app process) alive while the
      // desktop is paused, so the notification can still resume playback.
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: false,
      androidNotificationClickStartsActivity: true,
    ),
  );
}
