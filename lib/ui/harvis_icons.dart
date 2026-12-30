import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// App icons by name, all from the Lucide set.
const Map<String, IconData> _icons = {
  'markdown': LucideIcons.fileText,
  'image': LucideIcons.image,
  'html': LucideIcons.codeXml,
  'code': LucideIcons.code,
  'diff': LucideIcons.fileDiff,
  'log': LucideIcons.scrollText,
  'config': LucideIcons.settings2,
  'table': LucideIcons.table,
  'audio': LucideIcons.audioLines,
  'video': LucideIcons.video,
  'diagram': LucideIcons.workflow,
  'pdf': LucideIcons.fileType,
  'archive': LucideIcons.archive,
  'sqlite': LucideIcons.database,
  'fallback': LucideIcons.file,
  'open': LucideIcons.chevronRight,
  'chat': LucideIcons.messageSquare,
  'folder': LucideIcons.folder,
  'terminal': LucideIcons.squareTerminal,
  'desktop': LucideIcons.monitor,
  'sliders': LucideIcons.slidersHorizontal,
  'more': LucideIcons.ellipsisVertical,
  'plus': LucideIcons.plus,
  'mic': LucideIcons.mic,
  'send': LucideIcons.arrowUp,
  'stop': LucideIcons.square,
  'wait': LucideIcons.hourglass,
  'shift': LucideIcons.arrowBigUp,
  'caps': LucideIcons.arrowBigUpDash,
  'enter': LucideIcons.cornerDownLeft,
  'emoji': LucideIcons.smile,
  'copy': LucideIcons.copy,
  'paste': LucideIcons.clipboardPaste,
  'all': LucideIcons.textSelect,
  'undo': LucideIcons.undo2,
  'hide': LucideIcons.keyboardOff,
  'left': LucideIcons.chevronLeft,
  'right': LucideIcons.chevronRight,
  'up': LucideIcons.chevronUp,
  'down': LucideIcons.chevronDown,
  'del': LucideIcons.delete,
};

class HarvIcon extends StatelessWidget {
  final String name;
  final double size;
  final Color color;
  const HarvIcon(this.name, {super.key, this.size = 24, required this.color});

  @override
  Widget build(BuildContext context) => Icon(_icons[name] ?? LucideIcons.file, size: size, color: color);
}