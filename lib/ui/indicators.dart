import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../core/theme.dart';
import '../state/tool_labels.dart';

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

/// Icons for tool steps. Monochrome Lucide icons only.
class ToolIcon extends StatelessWidget {
  final String name; // tool name, icon key, or 'thought'
  final double size;
  final Color color;
  const ToolIcon(this.name, {super.key, this.size = 16, required this.color});

  static IconData iconFor(String key) {
    switch (key) {
      case 'read':
        return LucideIcons.fileText;
      case 'edit':
        return LucideIcons.penLine;
      case 'shell':
        return LucideIcons.terminal;
      case 'search':
        return LucideIcons.search;
      case 'link':
        return LucideIcons.link;
      case 'globe':
        return LucideIcons.globe;
      case 'bot':
        return LucideIcons.bot;
      case 'thought':
        return LucideIcons.sparkles;
      case 'plan':
        return LucideIcons.listChecks;
      case 'image':
        return LucideIcons.image;
      case 'media':
        return LucideIcons.music;
      case 'volume':
        return LucideIcons.volume2;
      case 'brightness':
        return LucideIcons.sun;
      case 'desktop':
        return LucideIcons.monitor;
      case 'app':
        return LucideIcons.appWindow;
      case 'weather':
        return LucideIcons.cloudSun;
      case 'info':
        return LucideIcons.info;
      case 'send':
        return LucideIcons.send;
      case 'timer':
        return LucideIcons.timer;
      case 'copy':
        return LucideIcons.clipboard;
      case 'attachment':
        return LucideIcons.paperclip;
      case 'qr':
        return LucideIcons.qrCode;
      default:
        return LucideIcons.box;
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = const {'bash', 'edit', 'write', 'apply_patch', 'read', 'grep', 'glob', 'webfetch', 'websearch', 'task', 'thought'}.contains(name)
        ? (const {'bash': 'shell', 'edit': 'edit', 'write': 'edit', 'apply_patch': 'edit', 'read': 'read', 'grep': 'search', 'glob': 'search', 'webfetch': 'link', 'websearch': 'globe', 'task': 'bot', 'thought': 'thought'}[name]!)
        : toolIconKey(name);
    return Icon(iconFor(key), size: size, color: color);
  }
}
