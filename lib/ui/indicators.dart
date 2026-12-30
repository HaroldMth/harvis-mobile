import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../core/theme.dart';

/// The one spinner: a comet arc that fades into its tail.
class HarvSpinner extends StatefulWidget {
  final double size;
  final Color? color;
  const HarvSpinner({super.key, this.size = 16, this.color});
  @override
  State<HarvSpinner> createState() => _HarvSpinnerState();
}

class _HarvSpinnerState extends State<HarvSpinner> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: RotationTransition(turns: _a, child: CustomPaint(painter: _Comet(widget.color ?? context.colors.secondary))),
      );
}

class _Comet extends CustomPainter {
  final Color color;
  _Comet(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.13;
    final r = (Offset.zero & size).deflate(w / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(endAngle: math.pi * 1.5, colors: [color.withValues(alpha: 0), color]).createShader(r);
    canvas.drawArc(r, 0.15, math.pi * 1.5 - 0.15, false, p);
  }

  @override
  bool shouldRepaint(_Comet old) => old.color != color;
}

/// Icons for tool steps.
class ToolIcon extends StatelessWidget {
  final String name; // tool name, or 'thought'
  final double size;
  final Color color;
  const ToolIcon(this.name, {super.key, this.size = 16, required this.color});

  @override
  Widget build(BuildContext context) {
    final icon = switch (name) {
      'bash' => LucideIcons.terminal,
      'edit' || 'write' || 'apply_patch' => LucideIcons.penLine,
      'read' => LucideIcons.fileText,
      'grep' || 'glob' => LucideIcons.search,
      'webfetch' => LucideIcons.link,
      'websearch' => LucideIcons.globe,
      'task' => LucideIcons.bot,
      'thought' => LucideIcons.sparkles,
      _ => LucideIcons.box,
    };
    return Icon(icon, size: size, color: color);
  }
}