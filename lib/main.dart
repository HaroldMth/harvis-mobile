import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:permission_handler/permission_handler.dart';

import 'app.dart';
import 'services/deeplink.dart';
import 'services/media_notification.dart';
import 'state/controller.dart';
import 'state/profiles.dart';
import 'state/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DeepLinkService.init();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent));
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Unhandled async error: $error');
    return true;
  };
  ErrorWidget.builder = (details) => RecoverableBuildError(details: details);
  await Permission.notification.request(); // Android 13+

  // Start the media session and (on HyperOS 3) attach the Hyper Island.
  // It publishes only once a desktop track is reported.
  await DesktopMediaSession.init();

  final settings = await AppSettings.load();
  final controller = HarvController(settings: settings, profileStore: SecureProfileStore());
  unawaited(controller.init());
  runApp(HarvisApp(controller: controller));
}
