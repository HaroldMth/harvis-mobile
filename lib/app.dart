import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'state/controller.dart';
import 'ui/chat.dart';
import 'ui/pairing.dart';

class HarvisApp extends StatefulWidget {
  final HarvController controller;
  const HarvisApp({super.key, required this.controller});
  @override
  State<HarvisApp> createState() => _HarvisAppState();
}

class _HarvisAppState extends State<HarvisApp> {
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, widget.controller.settings]),
      builder: (context, _) {
        final settings = widget.controller.settings;
        final theme = HarvisTheme.build(settings.theme);
        return AppScope(
          controller: widget.controller,
          child: MaterialApp(
            title: 'HARVIS',
            debugShowCheckedModeBanner: false,
            theme: theme,
            darkTheme: theme,
            themeMode: settings.theme == HarvisThemeId.light ? ThemeMode.light : ThemeMode.dark,
            builder: (context, child) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(textScaler: TextScaler.linear(settings.textScale.clamp(0.85, 1.4))),
                child: child ?? const SizedBox.shrink(),
              );
            },
            home: const HomeGate(),
          ),
        );
      },
    );
  }
}

/// Catches build errors in any subtree and shows a recovery card instead of
/// the red error screen.
class RecoverableBuildError extends StatelessWidget {
  final FlutterErrorDetails details;
  const RecoverableBuildError({super.key, required this.details});
  @override
  Widget build(BuildContext context) {
    // Never look up Theme, MediaQuery, AppScope or any other inherited widget
    // here. ErrorWidget.builder runs while the tree is already broken, and an
    // inherited dependency registered from this widget trips the framework
    // assertion "_dependents.isEmpty" when the failed subtree is replaced.
    String message;
    try {
      message = details.exceptionAsString().split('\n').first;
    } catch (_) {
      message = 'Unknown error';
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFF1A0D0F),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF2A1215), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0x66FF6B6B))),
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFFFF6B6B), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This section could not be drawn. $message',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFFFD7D9), fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Routes between splash, pairing, error states and the main shell.
class HomeGate extends StatelessWidget {
  const HomeGate({super.key});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    switch (c.phase) {
      case ConnectionPhase.booting:
      case ConnectionPhase.connecting:
        return SplashScreen(message: c.phase == ConnectionPhase.connecting ? (c.phaseMessage ?? 'Connecting to desktop…') : null);
      case ConnectionPhase.unpaired:
        return const PairingScreen();
      case ConnectionPhase.ready:
      case ConnectionPhase.offline:
        return const ChatShell();
      case ConnectionPhase.protocolMismatch:
      case ConnectionPhase.revoked:
      case ConnectionPhase.tlsMismatch:
      case ConnectionPhase.failure:
        return ErrorStateScreen(key: ValueKey(c.phase));
    }
  }
}

/// Placeholder so the app can be imported before the settings screen is used.
class PlaceholderPage extends StatelessWidget {
  final String title;
  const PlaceholderPage({super.key, required this.title});
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(title)), body: const Center(child: Text('Coming soon')));
}

/// Small helper to read text scale safely.
double textScaleOf(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) / 1.0;
