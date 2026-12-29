import 'package:flutter/material.dart';

enum HarvisThemeId { claudeDark, harvisDark, opencodeClassic, oledBlack, highContrast, light }

extension HarvisThemeIdLabel on HarvisThemeId {
  String get label => switch (this) {
        HarvisThemeId.claudeDark => 'Claude Dark',
        HarvisThemeId.harvisDark => 'HARVIS Gold',
        HarvisThemeId.opencodeClassic => 'OpenCode Classic',
        HarvisThemeId.oledBlack => 'OLED Black',
        HarvisThemeId.highContrast => 'High-Contrast Dark',
        HarvisThemeId.light => 'Light',
      };
  String get id => name;
  static HarvisThemeId fromId(String? id) =>
      HarvisThemeId.values.firstWhere((t) => t.name == id, orElse: () => HarvisThemeId.claudeDark);
}

@immutable
class HarvisColors extends ThemeExtension<HarvisColors> {
  const HarvisColors({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceHigh,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.primary,
    required this.primarySoft,
    required this.onPrimary,
    required this.secondary,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.codeBackground,
    required this.overlay,
    required this.userBubble,
    required this.userBubbleBorder,
    required this.brightness,
  });

  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceHigh;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textMuted;
  final Color textFaint;
  final Color primary;
  final Color primarySoft;
  final Color onPrimary;
  final Color secondary;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color codeBackground;
  final Color overlay;
  final Color userBubble;
  final Color userBubbleBorder;
  final Brightness brightness;

  // Inspired directly by the Claude Android dark interface: #121212 canvas,
  // #1C1C1E hairline cards, #222224 capsules, and muted slate-navy user bubble.
  static const claudeDark = HarvisColors(
    background: Color(0xFF121212),
    surface: Color(0xFF1C1C1E),
    surfaceRaised: Color(0xFF222224),
    surfaceHigh: Color(0xFF2C2C2E),
    border: Color(0xFF2C2C2E),
    borderStrong: Color(0xFF3E3E42),
    text: Color(0xFFF0F0F2),
    textMuted: Color(0xFF9C9CA4),
    textFaint: Color(0xFF6E6E77),
    primary: Color(0xFFFFFFFF),
    primarySoft: Color(0x1FFFFFFF),
    onPrimary: Color(0xFF121212),
    secondary: Color(0xFF7B9CFF),
    success: Color(0xFF34C759),
    successSoft: Color(0x2434C759),
    warning: Color(0xFFF5A623),
    warningSoft: Color(0x24F5A623),
    danger: Color(0xFFFF5A5F),
    dangerSoft: Color(0x24FF5A5F),
    codeBackground: Color(0xFF161618),
    overlay: Color(0xCC000000),
    userBubble: Color(0xFF1B3147),
    userBubbleBorder: Color(0xFF2A4969),
    brightness: Brightness.dark,
  );

  static const harvisDark = HarvisColors(
    background: Color(0xFF000000),
    surface: Color(0xFF0F0F10),
    surfaceRaised: Color(0xFF18181A),
    surfaceHigh: Color(0xFF222225),
    border: Color(0xFF2C2C30),
    borderStrong: Color(0xFF424248),
    text: Color(0xFFF2F2F2),
    textMuted: Color(0xFF9A9AA0),
    textFaint: Color(0xFF66666E),
    primary: Color(0xFFFFCC00),
    primarySoft: Color(0x2EFFCC00),
    onPrimary: Color(0xFF000000),
    secondary: Color(0xFF00E5FF),
    success: Color(0xFF22C55E),
    successSoft: Color(0x2622C55E),
    warning: Color(0xFFF59E0B),
    warningSoft: Color(0x26F59E0B),
    danger: Color(0xFFEF4444),
    dangerSoft: Color(0x26EF4444),
    codeBackground: Color(0xFF09090A),
    overlay: Color(0xCC000000),
    userBubble: Color(0xFF221D06),
    userBubbleBorder: Color(0xFF5C5010),
    brightness: Brightness.dark,
  );

  static const opencodeClassic = HarvisColors(
    background: Color(0xFF0E0E0F),
    surface: Color(0xFF161618),
    surfaceRaised: Color(0xFF1E1E21),
    surfaceHigh: Color(0xFF28282C),
    border: Color(0xFF29292D),
    borderStrong: Color(0xFF3E3E44),
    text: Color(0xFFEEEEEE),
    textMuted: Color(0xFFA3A3AA),
    textFaint: Color(0xFF6B6B72),
    primary: Color(0xFFFAB283),
    primarySoft: Color(0x26FAB283),
    onPrimary: Color(0xFF1F0F04),
    secondary: Color(0xFF7DD3FC),
    success: Color(0xFF4ADE80),
    successSoft: Color(0x264ADE80),
    warning: Color(0xFFFBBF24),
    warningSoft: Color(0x26FBBF24),
    danger: Color(0xFFF87171),
    dangerSoft: Color(0x26F87171),
    codeBackground: Color(0xFF111113),
    overlay: Color(0xB3000000),
    userBubble: Color(0xFF251B14),
    userBubbleBorder: Color(0xFF5C3B28),
    brightness: Brightness.dark,
  );

  static const oledBlack = HarvisColors(
    background: Color(0xFF000000),
    surface: Color(0xFF090B10),
    surfaceRaised: Color(0xFF10131A),
    surfaceHigh: Color(0xFF181C26),
    border: Color(0xFF1D222D),
    borderStrong: Color(0xFF2D3442),
    text: Color(0xFFF4F7FB),
    textMuted: Color(0xFF99A3B5),
    textFaint: Color(0xFF5B6577),
    primary: Color(0xFF58A6FF),
    primarySoft: Color(0x2658A6FF),
    onPrimary: Color(0xFF021014),
    secondary: Color(0xFF9284FF),
    success: Color(0xFF55E38A),
    successSoft: Color(0x2655E38A),
    warning: Color(0xFFFFBF5C),
    warningSoft: Color(0x26FFBF5C),
    danger: Color(0xFFFF6775),
    dangerSoft: Color(0x26FF6775),
    codeBackground: Color(0xFF050608),
    overlay: Color(0xCC000000),
    userBubble: Color(0xFF0D1D34),
    userBubbleBorder: Color(0xFF224D82),
    brightness: Brightness.dark,
  );

  static const highContrast = HarvisColors(
    background: Color(0xFF000000),
    surface: Color(0xFF0A0A0A),
    surfaceRaised: Color(0xFF141414),
    surfaceHigh: Color(0xFF202020),
    border: Color(0xFFFFFFFF),
    borderStrong: Color(0xFFFFFFFF),
    text: Color(0xFFFFFFFF),
    textMuted: Color(0xFFE5E5E5),
    textFaint: Color(0xFFC2C2C2),
    primary: Color(0xFFFFD400),
    primarySoft: Color(0x40FFD400),
    onPrimary: Color(0xFF000000),
    secondary: Color(0xFF00E5FF),
    success: Color(0xFF00FF66),
    successSoft: Color(0x4000FF66),
    warning: Color(0xFFFFB000),
    warningSoft: Color(0x40FFB000),
    danger: Color(0xFFFF3B3B),
    dangerSoft: Color(0x40FF3B3B),
    codeBackground: Color(0xFF000000),
    overlay: Color(0xE6000000),
    userBubble: Color(0xFF1D1900),
    userBubbleBorder: Color(0xFFFFD400),
    brightness: Brightness.dark,
  );

  static const light = HarvisColors(
    background: Color(0xFFF6F6F7),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFF0F0F3),
    surfaceHigh: Color(0xFFE6E6EA),
    border: Color(0xFFE0E0E5),
    borderStrong: Color(0xFFB8B8C2),
    text: Color(0xFF141416),
    textMuted: Color(0xFF606068),
    textFaint: Color(0xFF8A8A94),
    primary: Color(0xFF1F2328),
    primarySoft: Color(0x161F2328),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF1D62D8),
    success: Color(0xFF16A34A),
    successSoft: Color(0x1F16A34A),
    warning: Color(0xFFB45309),
    warningSoft: Color(0x1FB45309),
    danger: Color(0xFFDC2626),
    dangerSoft: Color(0x1FDC2626),
    codeBackground: Color(0xFFF0F1F4),
    overlay: Color(0x66000000),
    userBubble: Color(0xFFE3ECFA),
    userBubbleBorder: Color(0xFFC2D6F5),
    brightness: Brightness.light,
  );

  static HarvisColors of(HarvisThemeId id) => switch (id) {
        HarvisThemeId.claudeDark => claudeDark,
        HarvisThemeId.harvisDark => harvisDark,
        HarvisThemeId.opencodeClassic => opencodeClassic,
        HarvisThemeId.oledBlack => oledBlack,
        HarvisThemeId.highContrast => highContrast,
        HarvisThemeId.light => light,
      };

  @override
  HarvisColors copyWith({Color? background, Color? primary, Color? text}) => HarvisColors(
        background: background ?? this.background,
        surface: surface,
        surfaceRaised: surfaceRaised,
        surfaceHigh: surfaceHigh,
        border: border,
        borderStrong: borderStrong,
        text: text ?? this.text,
        textMuted: textMuted,
        textFaint: textFaint,
        primary: primary ?? this.primary,
        primarySoft: primarySoft,
        onPrimary: onPrimary,
        secondary: secondary,
        success: success,
        successSoft: successSoft,
        warning: warning,
        warningSoft: warningSoft,
        danger: danger,
        dangerSoft: dangerSoft,
        codeBackground: codeBackground,
        overlay: overlay,
        userBubble: userBubble,
        userBubbleBorder: userBubbleBorder,
        brightness: brightness,
      );

  @override
  HarvisColors lerp(ThemeExtension<HarvisColors>? other, double t) {
    if (other is! HarvisColors) return this;
    return t < 0.5 ? this : other;
  }
}

class HarvisTheme {
  static const codeFont = 'JetBrainsMono';
  static const uiFont = 'SpaceGrotesk';

  static ThemeData build(HarvisThemeId id) {
    final c = HarvisColors.of(id);
    final isLight = c.brightness == Brightness.light;
    final scheme = ColorScheme(
      brightness: c.brightness,
      primary: c.primary,
      onPrimary: c.onPrimary,
      secondary: c.secondary,
      onSecondary: isLight ? Colors.white : const Color(0xFF0B0618),
      error: c.danger,
      onError: Colors.white,
      surface: c.surface,
      onSurface: c.text,
      outline: c.borderStrong,
      outlineVariant: c.border,
      surfaceContainerHighest: c.surfaceHigh,
    );
    final base = ThemeData(brightness: c.brightness, useMaterial3: true, fontFamily: uiFont);
    final baseText = base.textTheme.apply(fontFamily: uiFont, bodyColor: c.text, displayColor: c.text);
    final textTheme = baseText.copyWith(
      displaySmall: baseText.displaySmall?.copyWith(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5, height: 1.12),
      headlineMedium: baseText.headlineMedium?.copyWith(fontSize: 22, fontWeight: FontWeight.w700, height: 1.18),
      headlineSmall: baseText.headlineSmall?.copyWith(fontSize: 19, fontWeight: FontWeight.w700, height: 1.2),
      titleLarge: baseText.titleLarge?.copyWith(fontSize: 17.5, fontWeight: FontWeight.w600, height: 1.25),
      titleMedium: baseText.titleMedium?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w600, height: 1.3),
      titleSmall: baseText.titleSmall?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.3),
      bodyLarge: baseText.bodyLarge?.copyWith(fontSize: 15.5, height: 1.48),
      bodyMedium: baseText.bodyMedium?.copyWith(fontSize: 14.5, height: 1.45),
      bodySmall: baseText.bodySmall?.copyWith(fontSize: 12.5, height: 1.35),
      labelLarge: baseText.labelLarge?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600),
      labelMedium: baseText.labelMedium?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
      labelSmall: baseText.labelSmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w600),
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.surface,
      cardColor: c.surface,
      dividerColor: c.border,
      splashColor: c.primarySoft,
      highlightColor: c.primarySoft,
      textTheme: textTheme,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(color: c.textMuted),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: c.border)),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        hintStyle: TextStyle(color: c.textFaint),
        labelStyle: TextStyle(color: c.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.primary, width: 1.4)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c.danger)),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.primary, selectionColor: c.primarySoft, selectionHandleColor: c.primary),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceHigh,
        contentTextStyle: TextStyle(color: c.text, fontFamily: uiFont, fontSize: 13.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        modalBackgroundColor: c.surface,
        showDragHandle: true,
        dragHandleColor: c.borderStrong,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: c.border)),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.primary,
        unselectedLabelColor: c.textMuted,
        indicatorColor: c.primary,
        dividerColor: c.border,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.textMuted),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.surfaceHigh),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.borderStrong),
      ),
      sliderTheme: SliderThemeData(activeTrackColor: c.primary, inactiveTrackColor: c.surfaceHigh, thumbColor: c.primary),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary, linearTrackColor: c.surfaceHigh, circularTrackColor: c.surfaceHigh),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceRaised,
        selectedColor: c.primarySoft,
        side: BorderSide(color: c.border),
        labelStyle: TextStyle(color: c.text, fontFamily: uiFont, fontSize: 12.5),
        secondaryLabelStyle: TextStyle(color: c.primary, fontFamily: uiFont),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      popupMenuTheme: PopupMenuThemeData(color: c.surfaceHigh, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border))),
      tooltipTheme: TooltipThemeData(decoration: BoxDecoration(color: c.surfaceHigh, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)), textStyle: TextStyle(color: c.text, fontFamily: uiFont, fontSize: 12)),
    );
  }
}

extension HarvisContext on BuildContext {
  HarvisColors get colors => Theme.of(this).extension<HarvisColors>() ?? HarvisColors.claudeDark;
  TextTheme get texts => Theme.of(this).textTheme;
  ColorScheme get scheme => Theme.of(this).colorScheme;
}

/// Reusable monospace text style (JetBrainsMono) for code, diffs, paths,
/// terminal output and meters.
TextStyle monoStyle(BuildContext context, {double size = 12.5, FontWeight weight = FontWeight.w400, Color? color, double? height}) =>
    TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: size, fontWeight: weight, color: color ?? context.colors.text, height: height);
