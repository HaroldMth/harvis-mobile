import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../protocol/companion.dart';
import '../state/profiles.dart';

/// Ongoing notification that mirrors the desktop media player and sends
/// previous / play-pause / next actions to the desktop companion.

const int kMediaNotificationId = 9001;
const String kMediaChannelId = 'harvis_desktop_media';
const String kMediaActionPrevious = 'media_previous';
const String kMediaActionPlayPause = 'media_play_pause';
const String kMediaActionNext = 'media_next';

const AndroidNotificationChannel kMediaChannel = AndroidNotificationChannel(
  kMediaChannelId,
  'Desktop media controls',
  description: 'Shows the song playing on the desktop with playback buttons',
  importance: Importance.low,
);

String? mediaActionOf(String? actionId) {
  switch (actionId) {
    case kMediaActionPrevious:
      return 'previous';
    case kMediaActionPlayPause:
      return 'play_pause';
    case kMediaActionNext:
      return 'next';
  }
  return null;
}

String mediaNotificationTitle(CompanionMedia media) {
  if (media.title.isNotEmpty) return media.title;
  if (media.player.isNotEmpty) return media.player;
  return 'Desktop media';
}

String mediaNotificationBody(CompanionMedia media) {
  final parts = <String>[
    if (media.player.isNotEmpty && media.player != media.title) media.player else 'Desktop',
    media.status.isEmpty ? 'Stopped' : media.status,
    'volume ${media.volume}%',
  ];
  return parts.join(' · ');
}

AndroidNotificationDetails mediaNotificationDetails(CompanionMedia media) {
  final playing = media.status == 'Playing';
  return AndroidNotificationDetails(
    kMediaChannelId,
    'Desktop media controls',
    channelDescription: 'Shows the song playing on the desktop with playback buttons',
    importance: Importance.low,
    priority: Priority.low,
    playSound: false,
    enableVibration: false,
    showWhen: false,
    ongoing: true,
    autoCancel: false,
    silent: true,
    onlyAlertOnce: true,
    actions: [
      AndroidNotificationAction(
        kMediaActionPrevious,
        'Previous',
        showsUserInterface: false,
        cancelNotification: false,
      ),
      AndroidNotificationAction(
        kMediaActionPlayPause,
        playing ? 'Pause' : 'Play',
        showsUserInterface: false,
        cancelNotification: false,
      ),
      AndroidNotificationAction(
        kMediaActionNext,
        'Next',
        showsUserInterface: false,
        cancelNotification: false,
      ),
    ],
  );
}

/// Runs one media action against the companion saved for [profileId] (or any
/// paired companion), then updates the notification with fresh state.
Future<void> performMediaNotificationAction(String? actionId, String? profileId) async {
  final action = mediaActionOf(actionId);
  if (action == null) return;
  final profiles = await SecureProfileStore().load();
  bool hasCompanion(ConnectionProfile p) =>
      p.companionUrl != null && p.companionUrl!.isNotEmpty && p.companionToken != null && p.companionToken!.isNotEmpty;
  final matching = profiles.where((p) => p.id == profileId && hasCompanion(p)).toList();
  final candidates = matching.isNotEmpty ? matching : profiles.where(hasCompanion).toList();
  for (final p in candidates) {
    final client = HarvCompanionClient(baseUrl: p.companionUrl!, token: p.companionToken!);
    try {
      await client.mediaAction(action);
      final media = await client.media();
      await showMediaNotificationWith(media, p.id);
      return;
    } catch (_) {
      // Try the next companion or give up quietly.
    } finally {
      await client.dispose();
    }
  }
}

/// Entry point used by the notification plugin when the app is in the
/// background. Must stay top-level and annotated.
@pragma('vm:entry-point')
void harvisMediaNotificationAction(NotificationResponse response) {
  unawaited(_runMediaNotificationAction(response));
}

Future<void> _runMediaNotificationAction(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await performMediaNotificationAction(response.actionId, response.payload);
  } catch (_) {}
}

/// Shows the media notification from a background isolate (own plugin
/// instance, no UI callbacks).
Future<void> showMediaNotificationWith(CompanionMedia media, String profileId) async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    await plugin.initialize(const InitializationSettings(android: android));
    await plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(kMediaChannel);
    await plugin.show(
      kMediaNotificationId,
      mediaNotificationTitle(media),
      mediaNotificationBody(media),
      NotificationDetails(android: mediaNotificationDetails(media)),
      payload: profileId,
    );
  } catch (_) {}
}
