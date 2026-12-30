import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Popover used by every menu: scales in over 160ms from [origin].
Future<void> showHarvMenu(BuildContext context, {double? left, double? right, double? top, double? bottom, required double width, required Alignment origin, required WidgetBuilder builder}) {
  final colors = context.colors;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    transitionBuilder: (_, a, __, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(alignment: origin, scale: Tween(begin: 0.95, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
    ),
    pageBuilder: (ctx, _, __) {
      final size = MediaQuery.sizeOf(ctx);
      return Stack(children: [
        Positioned(
          left: left,
          right: right,
          top: top,
          bottom: bottom,
          width: width,
          child: Material(
            color: colors.surface,
            elevation: 12,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: colors.border)),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.height - (top ?? bottom ?? 0) - 48),
              child: SingleChildScrollView(padding: const EdgeInsets.all(6), child: builder(ctx)),
            ),
          ),
        ),
      ]);
    },
  );
}

/// One 44px menu or sidebar row. A null [onTap] shows it disabled.
class HarvMenuItem extends StatelessWidget {
  final IconData? icon;
  final String label;
  final String? note;
  final Widget? below;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  const HarvMenuItem({super.key, this.icon, required this.label, this.note, this.below, this.onTap, this.onLongPress, this.color, this.leading, this.trailing, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fg = onTap == null ? colors.textFaint : (color ?? colors.text);
    return Material(
      color: selected ? colors.surfaceHigh : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(children: [
              if (leading != null || icon != null) ...[leading ?? Icon(icon, size: 18, color: fg), const SizedBox(width: 12)],
              Expanded(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: fg)),
                  if (note != null) Text(note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.textMuted)),
                  if (below != null) below!,
                ]),
              ),
              if (trailing != null) trailing!,
            ]),
          ),
        ),
      ),
    );
  }
}

/// Popover at a screen point: opens downward in the top half, upward otherwise.
Future<void> showHarvMenuAt(BuildContext context, Offset at, {double width = 240, required WidgetBuilder builder}) {
  final size = MediaQuery.sizeOf(context);
  final up = at.dy > size.height / 2;
  return showHarvMenu(context,
      left: (at.dx - width / 2).clamp(8.0, size.width - width - 8).toDouble(),
      top: up ? null : at.dy + 4,
      bottom: up ? size.height - at.dy + 4 : null,
      width: width,
      origin: up ? Alignment.bottomCenter : Alignment.topCenter,
      builder: builder);
}