import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import '../state/controller.dart';

/// The mockup's look, applied to the chat only. Files, Terminal, Desktop and
/// Settings never see it, because it is a [Theme] around the chat subtree.

/// Marks a subtree as "chat", so widgets shared with other screens can switch
/// to the new look without changing anywhere else.
@immutable
class ChatTokens extends ThemeExtension<ChatTokens> {
  const ChatTokens();
  @override
  ChatTokens copyWith() => this;
  @override
  ChatTokens lerp(ThemeExtension<ChatTokens>? other, double t) => this;
}

extension ChatStyleContext on BuildContext {
  bool get isChat => Theme.of(this).extension<ChatTokens>() != null;
}

/// Android's system font, for everything in the chat except replies and code.
const chatSans = 'Roboto';

/// Reply text. Add SourceSerif4 in pubspec.yaml; until then the device serif.
const chatSerif = 'SourceSerif4';
const chatSerifFallback = ['serif'];

const _dark = HarvisColors(
  background: Color(0xFF181818),
  surface: Color(0xFF222222),
  surfaceRaised: Color(0xFF2A2A2A),
  surfaceHigh: Color(0xFF333333),
  border: Color(0xFF333333),
  borderStrong: Color(0xFF444444),
  text: Color(0xFFECECEC),
  textMuted: Color(0xFFA3A3A3),
  textFaint: Color(0xFF7A7A7A),
  primary: Color(0xFFECECEC),
  primarySoft: Color(0x1FECECEC),
  onPrimary: Color(0xFF181818),
  secondary: Color(0xFF7FB0FF),
  success: Color(0xFF3FB950),
  successSoft: Color(0x262EA043),
  warning: Color(0xFFE3A008),
  warningSoft: Color(0x24E3A008),
  danger: Color(0xFFFF8F88),
  dangerSoft: Color(0x26F85149),
  codeBackground: Color(0xFF222222),
  overlay: Color(0x99000000),
  userBubble: Color(0xFF2A2A2A),
  userBubbleBorder: Color(0x00000000),
  brightness: Brightness.dark,
);

const _light = HarvisColors(
  background: Color(0xFFFAF9F7),
  surface: Color(0xFFFFFFFF),
  surfaceRaised: Color(0xFFEEECE8),
  surfaceHigh: Color(0xFFE4E2DE),
  border: Color(0xFFDDDDDD),
  borderStrong: Color(0xFFBBBBBB),
  text: Color(0xFF1C1C1C),
  textMuted: Color(0xFF666666),
  textFaint: Color(0xFF888888),
  primary: Color(0xFF1C1C1C),
  primarySoft: Color(0x161C1C1C),
  onPrimary: Color(0xFFFAF9F7),
  secondary: Color(0xFF1D5FC4),
  success: Color(0xFF116329),
  successSoft: Color(0x262EA043),
  warning: Color(0xFFB45309),
  warningSoft: Color(0x1FB45309),
  danger: Color(0xFFB3261E),
  dangerSoft: Color(0x26F85149),
  codeBackground: Color(0xFFFFFFFF),
  overlay: Color(0x66000000),
  userBubble: Color(0xFFEEECE8),
  userBubbleBorder: Color(0x00000000),
  brightness: Brightness.light,
);

class ChatStyle extends StatelessWidget {
  final Widget child;
  const ChatStyle({super.key, required this.child});

  /// Claude Dark and Light take the mockup's colours; the rest keep theirs.
  static HarvisColors colorsOf(BuildContext context) => switch (AppScope.read(context).settings.theme) {
        HarvisThemeId.claudeDark => _dark,
        HarvisThemeId.light => _light,
        _ => context.colors,
      };

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final colors = colorsOf(context);
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: colors.background,
        canvasColor: colors.surface,
        dividerColor: colors.border,
        splashColor: colors.primarySoft,
        highlightColor: colors.primarySoft,
        colorScheme: base.colorScheme.copyWith(
          primary: colors.primary,
          onPrimary: colors.onPrimary,
          secondary: colors.secondary,
          surface: colors.surface,
          onSurface: colors.text,
          error: colors.danger,
        ),
        textTheme: base.textTheme.apply(fontFamily: chatSans, bodyColor: colors.text, displayColor: colors.text),
        extensions: [colors, const ChatTokens()],
      ),
      child: child,
    );
  }
}

/// Tap animations. The mockup's draw-on icons use pop or pulse instead.
enum IconAnim { pop, pulse, blink, tick }

class ChatIconButton extends StatefulWidget {
  final IconData icon;
  final IconAnim anim;
  final VoidCallback onPressed;
  final String tooltip;
  final Color? color;
  const ChatIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.anim = IconAnim.pop,
    this.color,
  });

  @override
  State<ChatIconButton> createState() => _ChatIconButtonState();
}

class _ChatIconButtonState extends State<ChatIconButton> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  void _tap() {
    final still = AppScope.read(context).settings.reduceMotion || MediaQuery.disableAnimationsOf(context);
    // The tick is feedback, not decoration, so it still shows with motion off.
    if (!still || widget.anim == IconAnim.tick) {
      _a.duration = Duration(
        milliseconds: switch (widget.anim) {
          IconAnim.pop => 700,
          IconAnim.pulse => 800,
          IconAnim.blink => 750,
          IconAnim.tick => 1200,
        },
      );
      _a.forward(from: 0);
    }
    widget.onPressed();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = widget.color ?? colors.textMuted;
    return Tooltip(
      message: widget.tooltip,
      child: InkResponse(
        onTap: _tap,
        radius: 22,
        child: SizedBox(
          width: 36,
          height: 44,
          child: AnimatedBuilder(
            animation: _a,
            builder: (context, _) {
              final t = _a.value;
              final playing = _a.isAnimating;
              var icon = widget.icon;
              var tint = color;
              var scale = 1.0;
              var opacity = 1.0;
              if (playing) {
                switch (widget.anim) {
                  case IconAnim.pop:
                    scale = t < 0.55 ? 1.3 * (t / 0.55) : 1.3 - 0.3 * ((t - 0.55) / 0.45);
                  case IconAnim.pulse:
                    scale = 1 + 0.35 * (1 - (2 * t - 1).abs());
                  case IconAnim.blink:
                    opacity = (t * 6).floor().isEven ? 0 : 1;
                  case IconAnim.tick:
                    icon = LucideIcons.check;
                    tint = colors.success;
                    if (t < 0.4) scale = 0.6 + t;
                }
              }
              return Opacity(
                opacity: opacity,
                child: Transform.scale(scale: scale, child: Icon(icon, size: 17, color: tint)),
              );
            },
          ),
        ),
      ),
    );
  }
}

bool chatStill(BuildContext context) => (AppScope.maybeRead(context)?.settings.reduceMotion ?? false) || MediaQuery.disableAnimationsOf(context);

/// A looping controller that stops when motion is reduced.
abstract class _Looping<T extends StatefulWidget> extends State<T> with SingleTickerProviderStateMixin<T> {
  late final AnimationController a = AnimationController(vsync: this, duration: period);
  Duration get period;
  bool get alternate => false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (chatStill(context)) {
      a.stop();
      a.value = 0;
    } else if (!a.isAnimating) {
      a.repeat(reverse: alternate);
    }
  }

  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }
}

/// The small ring shown while a tool runs.
class ChatSpinner extends StatefulWidget {
  final double size;
  const ChatSpinner({super.key, this.size = 11});
  @override
  State<ChatSpinner> createState() => _ChatSpinnerState();
}

class _ChatSpinnerState extends _Looping<ChatSpinner> {
  @override
  Duration get period => const Duration(milliseconds: 800);

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: RotationTransition(turns: a, child: CustomPaint(painter: _Ring(context.colors.border, context.colors.secondary))),
      );
}

class _Ring extends CustomPainter {
  final Color track;
  final Color head;
  _Ring(this.track, this.head);
  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(1);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawOval(r, p..color = track);
    canvas.drawArc(r, -2.356, 1.571, false, p..color = head);
  }

  @override
  bool shouldRepaint(_Ring old) => old.track != track || old.head != head;
}

/// The mockup's "thinking" loop: a dash travelling round a figure of eight.
class TraceSpinner extends StatefulWidget {
  final double size;
  const TraceSpinner({super.key, this.size = 17});
  @override
  State<TraceSpinner> createState() => _TraceSpinnerState();
}

class _TraceSpinnerState extends _Looping<TraceSpinner> {
  @override
  Duration get period => const Duration(milliseconds: 1200);

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(painter: _Trace(a, context.colors.textMuted)),
      );
}

class _Trace extends CustomPainter {
  final Animation<double> t;
  final Color color;
  _Trace(this.t, this.color) : super(repaint: t);

  static final Path _path = Path()
    ..moveTo(3, 12)
    ..cubicTo(3, 5, 9, 5, 12, 12)
    ..cubicTo(15, 19, 21, 19, 21, 12)
    ..cubicTo(21, 5, 15, 5, 12, 12)
    ..cubicTo(9, 19, 3, 19, 3, 12)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..color = color;
    for (final m in _path.computeMetrics()) {
      final start = t.value * m.length;
      final end = start + 0.3 * m.length;
      canvas.drawPath(m.extractPath(start, end), p);
      if (end > m.length) canvas.drawPath(m.extractPath(0, end - m.length), p);
    }
  }

  @override
  bool shouldRepaint(_Trace old) => old.color != color;
}

/// Slow fade used on the line that describes the step in progress.
class LivePulse extends StatefulWidget {
  final Widget child;
  const LivePulse({super.key, required this.child});
  @override
  State<LivePulse> createState() => _LivePulseState();
}

class _LivePulseState extends _Looping<LivePulse> {
  @override
  Duration get period => const Duration(seconds: 1);
  @override
  bool get alternate => true;

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: Tween<double>(begin: 1, end: 0.45).animate(a), child: widget.child);
}

/// Pulses its child once each time [trigger] changes.
class PulseOnChange extends StatelessWidget {
  final int trigger;
  final Widget child;
  const PulseOnChange({super.key, required this.trigger, required this.child});

  @override
  Widget build(BuildContext context) {
    if (trigger == 0 || chatStill(context)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(trigger),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 500),
      builder: (_, t, c) => Transform.scale(scale: 1 + 0.35 * (1 - (2 * t - 1).abs()), child: c),
      child: child,
    );
  }
}