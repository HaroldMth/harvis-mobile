import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../core/theme.dart';
import '../protocol/diff_parser.dart';

/// HARVIS mark logo drawn from text glyphs (no bitmap needed).
class HarvMark extends StatelessWidget {
  final double size;
  const HarvMark({super.key, this.size = 36});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.26),
        gradient: LinearGradient(colors: [c.primary, c.secondary], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      alignment: Alignment.center,
      child: Text(
        'H',
        style: TextStyle(fontFamily: HarvisTheme.codeFont, fontSize: size * 0.56, fontWeight: FontWeight.w800, color: c.onPrimary, height: 1),
      ),
    );
  }
}

class AsciiHarvisHero extends StatelessWidget {
  final bool compact;
  const AsciiHarvisHero({super.key, this.compact = false});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const art = '  ██╗  ██╗ █████╗ ██████╗ ██╗   ██╗██╗███████╗\n'
        '  ██║  ██║██╔══██╗██╔══██╗██║   ██║██║██╔════╝\n'
        '  ███████║███████║██████╔╝██║   ██║██║███████╗\n'
        '  ██╔══██║██╔══██║██╔══██╗╚██╗ ██╔╝██║╚════██║\n'
        '  ██║  ██║██║  ██║██║  ██║ ╚████╔╝ ██║███████║\n'
        '  ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝  ╚═╝  ╚═══╝  ╚═╝╚══════╝';
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: ShaderMask(
        shaderCallback: (bounds) => LinearGradient(colors: [c.primary, c.secondary]).createShader(bounds),
        child: Text(
          art,
          textAlign: TextAlign.center,
          style: monoStyle(context, size: compact ? 5.5 : 8, weight: FontWeight.w700, height: 1.05, color: Colors.white),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String label;
  final Color? color;
  final IconData? icon;
  final VoidCallback? onTap;
  const Pill({super.key, required this.label, this.color, this.icon, this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final col = color ?? c.textMuted;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: col.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999), border: Border.all(color: col.withValues(alpha: 0.35))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: col), const SizedBox(width: 4)],
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: col, fontFamily: HarvisTheme.uiFont)),
          ),
        ],
      ),
    );
    if (onTap == null) return child;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(999), child: child);
  }
}

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final Border? border;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.color, this.onTap, this.border});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final radius = BorderRadius.circular(12);
    // Paint the background through Material, not a DecoratedBox: ListTile
    // asserts (in debug builds) when it sits under a coloured DecoratedBox,
    // and ink splashes must land on Material to be visible.
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: border ?? Border.all(color: c.border),
      ),
      child: child,
    );
    return Material(
      color: color ?? c.surface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? box : InkWell(onTap: onTap, child: box),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? trailing;
  final Widget? action;
  const SectionTitle(this.title, {super.key, this.trailing, this.action});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
      child: Row(
        children: [
          Expanded(child: Text(title.toUpperCase(), style: TextStyle(fontSize: 11.5, letterSpacing: 1.1, fontWeight: FontWeight.w700, color: c.textMuted))),
          if (trailing != null) Text(trailing!, style: TextStyle(fontSize: 12, color: c.textFaint)),
          if (action != null) action!,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: c.textFaint),
            const SizedBox(height: 10),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.textMuted, height: 1.35)),
            ],
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

Future<T?> showAppSheet<T>(BuildContext context, {required WidgetBuilder builder, bool isScrollControlled = true}) {
  final c = context.colors;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: c.surface,
    showDragHandle: true,
    shape: RoundedRectangleBorder(borderRadius: const BorderRadius.vertical(top: Radius.circular(18)), side: BorderSide(color: c.border)),
    builder: (ctx) {
      // Reserve the keyboard inset once, here, and cap the sheet to the space
      // that is actually left. Sheets must not add viewInsets again.
      final mq = MediaQuery.of(ctx);
      final keyboard = mq.viewInsets.bottom;
      final available = mq.size.height - keyboard - mq.padding.top - 48;
      final maxHeight = available < 180 ? 180.0 : (available > mq.size.height * 0.9 ? mq.size.height * 0.9 : available);
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 720),
            child: builder(ctx),
          ),
        ),
      );
    },
  );
}

class SheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const SheetHeader(this.title, {super.key, this.subtitle, this.trailing});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text)),
                if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12.5, color: c.textMuted)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

void copyWithToast(BuildContext context, String text, {String label = 'Copied'}) {
  Clipboard.setData(ClipboardData(text: text));
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(label), duration: const Duration(milliseconds: 1200), behavior: SnackBarBehavior.floating));
}

class CodeBlockView extends StatelessWidget {
  final String code;
  final String? language;
  final bool dense;
  const CodeBlockView(this.code, {super.key, this.language, this.dense = false});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lang = (language ?? '').trim();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: c.codeBackground, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
            child: Row(
              children: [
                Expanded(child: Text(lang.isEmpty ? 'code' : lang.toLowerCase(), style: monoStyle(context, size: 11, color: c.textMuted))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  tooltip: 'Copy',
                  onPressed: () => copyWithToast(context, code, label: 'Code copied'),
                  icon: Icon(Icons.copy_rounded, color: c.textMuted),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 17,
                  tooltip: 'Fullscreen',
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullscreenCodePage(code: code, language: lang))),
                  icon: Icon(Icons.open_in_full_rounded, color: c.textMuted),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.all(dense ? 8 : 10),
            child: SelectableText(code.trimRight(), style: monoStyle(context, size: 12.5, height: 1.45)),
          ),
        ],
      ),
    );
  }
}

class FullscreenCodePage extends StatelessWidget {
  final String code;
  final String? language;
  final String title;
  const FullscreenCodePage({super.key, required this.code, this.language, this.title = 'Code'});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        title: Text(language == null || language!.isEmpty ? title : '$title · ${language!.toLowerCase()}'),
        actions: [
          IconButton(onPressed: () => copyWithToast(context, code, label: 'Code copied'), icon: const Icon(Icons.copy_rounded)),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(code, style: monoStyle(context, size: 13, height: 1.5, color: c.text)),
          ),
        ),
      ),
    );
  }
}

/// Converts markdown to Flutter widgets. Fenced code blocks are split out
/// and rendered with [CodeBlockView] (copy + fullscreen); the rest uses
/// flutter_markdown with GFM tables and custom styling.
class MarkdownBlock extends StatelessWidget {
  final String data;
  final bool selectable;
  const MarkdownBlock(this.data, {super.key, this.selectable = true});

  static List<({bool code, String lang, String text})> splitFences(String input) {
    final out = <({bool code, String lang, String text})>[];
    final lines = input.split('\n');
    String? fence;
    String lang = '';
    final buf = <String>[];
    void flushText() {
      final t = buf.join('\n');
      if (t.trim().isNotEmpty) out.add((code: false, lang: '', text: t));
      buf.clear();
    }

    for (final line in lines) {
      final trimmed = line.trimRight();
      if (fence == null) {
        final m = RegExp(r'^\s*(```+|~~~+)\s*([\w+#.\-]*)\s*$').firstMatch(trimmed);
        if (m != null) {
          flushText();
          fence = m.group(1)!.substring(0, 3);
          lang = m.group(2) ?? '';
        } else {
          buf.add(line);
        }
      } else {
        if (trimmed.trimLeft().startsWith(fence)) {
          out.add((code: true, lang: lang, text: buf.join('\n')));
          buf.clear();
          fence = null;
          lang = '';
        } else {
          buf.add(line);
        }
      }
    }
    if (fence != null) {
      out.add((code: true, lang: lang, text: buf.join('\n')));
    } else {
      flushText();
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final body = TextStyle(fontFamily: HarvisTheme.uiFont, fontSize: 14.5, height: 1.45, color: c.text);
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: body,
      pPadding: const EdgeInsets.only(bottom: 6),
      h1: body.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
      h2: body.copyWith(fontSize: 17.5, fontWeight: FontWeight.w700),
      h3: body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
      em: body.copyWith(fontStyle: FontStyle.italic),
      strong: body.copyWith(fontWeight: FontWeight.w700),
      a: body.copyWith(color: c.primary, decoration: TextDecoration.underline),
      blockquote: body.copyWith(color: c.textMuted, fontStyle: FontStyle.italic),
      blockquoteDecoration: BoxDecoration(color: c.surfaceRaised, borderRadius: BorderRadius.circular(8), border: Border(left: BorderSide(color: c.primary, width: 3))),
      blockquotePadding: const EdgeInsets.fromLTRB(10, 8, 8, 4),
      code: monoStyle(context, size: 12.5, color: c.primary),
      codeblockDecoration: BoxDecoration(color: c.codeBackground, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
      codeblockPadding: const EdgeInsets.all(10),
      listBullet: body,
      listIndent: 18,
      tableHead: body.copyWith(fontWeight: FontWeight.w700, color: c.text),
      tableBody: monoStyle(context, size: 12, height: 1.35),
      tableBorder: TableBorder.all(color: c.border),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      horizontalRuleDecoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
    );
    final parts = splitFences(data);
    if (parts.every((p) => !p.code)) {
      return MarkdownBody(
        data: data,
        selectable: selectable,
        styleSheet: sheet,
        onTapLink: (text, href, title) {
          if (href != null && href.isNotEmpty) copyWithToast(context, href, label: 'Link copied');
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in parts)
          if (p.code)
            CodeBlockView(p.text, language: p.lang)
          else
            MarkdownBody(
              data: p.text,
              selectable: selectable,
              styleSheet: sheet,
              onTapLink: (text, href, title) {
                if (href != null && href.isNotEmpty) copyWithToast(context, href, label: 'Link copied');
              },
            ),
      ],
    );
  }
}

/// Unified or side-by-side diff viewer with colored add/remove lines.
class DiffView extends StatelessWidget {
  final String patch;
  final bool sideBySide;
  const DiffView({super.key, required this.patch, this.sideBySide = false});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final hunks = parseUnifiedDiff(patch);
    if (hunks.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.codeBackground, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.border)),
        child: Text(patch.trim().isEmpty ? 'No textual diff' : patch, style: monoStyle(context, size: 11.5, color: c.textMuted)),
      );
    }
    return Container(
      decoration: BoxDecoration(color: c.codeBackground, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final h in hunks) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              color: c.surfaceRaised,
              child: Text(h.header, style: monoStyle(context, size: 11, color: c.textMuted)),
            ),
            if (sideBySide)
              ...h.toSideRows().map((r) => _SideRowView(row: r))
            else
              ...h.lines.map((l) => _UnifiedLine(line: l)),
          ],
        ],
      ),
    );
  }
}

Color _lineColor(BuildContext context, DiffLineKind k) {
  final c = context.colors;
  switch (k) {
    case DiffLineKind.add:
      return c.success;
    case DiffLineKind.del:
      return c.danger;
    case DiffLineKind.meta:
      return c.textMuted;
    default:
      return c.text;
  }
}

Color? _lineBg(BuildContext context, DiffLineKind k) {
  final c = context.colors;
  switch (k) {
    case DiffLineKind.add:
      return c.success.withValues(alpha: 0.12);
    case DiffLineKind.del:
      return c.danger.withValues(alpha: 0.12);
    default:
      return null;
  }
}

class _UnifiedLine extends StatelessWidget {
  final DiffLine line;
  const _UnifiedLine({required this.line});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bg = _lineBg(context, line.kind);
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 34, child: Text(line.oldNo?.toString() ?? '', textAlign: TextAlign.right, style: monoStyle(context, size: 10.5, color: c.textFaint))),
          SizedBox(width: 34, child: Text(line.newNo?.toString() ?? '', textAlign: TextAlign.right, style: monoStyle(context, size: 10.5, color: c.textFaint))),
          const SizedBox(width: 6),
          SizedBox(width: 10, child: Text(line.prefix, style: monoStyle(context, size: 11.5, color: _lineColor(context, line.kind), weight: FontWeight.w700))),
          Expanded(child: Text(line.text, style: monoStyle(context, size: 11.5, color: _lineColor(context, line.kind), height: 1.35))),
        ],
      ),
    );
  }
}

class _SideRowView extends StatelessWidget {
  final SideRow row;
  const _SideRowView({required this.row});
  Widget _cell(BuildContext context, DiffLine? l) {
    final c = context.colors;
    if (l == null) {
      return Expanded(child: Container(height: 18, color: c.surfaceRaised.withValues(alpha: 0.5)));
    }
    return Expanded(
      child: Container(
        height: 18,
        color: _lineBg(context, l.kind),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            SizedBox(width: 26, child: Text((l.kind == DiffLineKind.del ? l.oldNo : l.newNo)?.toString() ?? '', style: monoStyle(context, size: 10, color: c.textFaint))),
            Expanded(child: Text(l.text, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: monoStyle(context, size: 11, color: _lineColor(context, l.kind), height: 1.4))),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    if (row.meta != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        color: c.surfaceRaised.withValues(alpha: 0.6),
        child: Text(row.meta!.text, style: monoStyle(context, size: 10.5, color: c.textMuted)),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _cell(context, row.left),
        Container(width: 1, height: 18, color: c.border),
        _cell(context, row.right),
      ],
    );
  }
}

/// Pinch-to-zoom image for screenshots, vision thumbnails and attachments.
class PinchableImage extends StatelessWidget {
  final Uint8List? bytes;
  final String? dataUrl;
  final String? label;
  const PinchableImage({super.key, this.bytes, this.dataUrl, this.label});
  Uint8List? get _bytes {
    if (bytes != null) return bytes;
    final d = dataUrl;
    if (d == null || !d.contains(',')) return null;
    try {
      return base64Decode(d.substring(d.indexOf(',') + 1));
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final data = _bytes;
    if (data == null) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        color: c.codeBackground,
        child: Image.memory(data, fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
      ),
    );
  }
}

class InteractiveImageViewer extends StatelessWidget {
  final Uint8List bytes;
  final String title;
  const InteractiveImageViewer({super.key, required this.bytes, this.title = 'Image'});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: InteractiveViewer(minScale: 0.5, maxScale: 6, boundaryMargin: const EdgeInsets.all(80), child: Center(child: Image.memory(bytes, fit: BoxFit.contain))),
      ),
    );
  }
}

/// Thin context-window usage meter.
class ContextMeterBar extends StatelessWidget {
  final double fraction;
  final int used;
  final int limit;
  final String? label;
  const ContextMeterBar({super.key, required this.fraction, required this.used, required this.limit, this.label});
  String _fmt(int n) => n >= 1000000 ? '${(n / 1000000).toStringAsFixed(1)}M' : (n >= 1000 ? '${(n / 1000).toStringAsFixed(0)}k' : '$n');
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final f = fraction.clamp(0.0, 1.0);
    final color = f > 0.85 ? c.danger : (f > 0.65 ? c.warning : c.primary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label ?? 'Context', style: TextStyle(fontSize: 11.5, color: c.textMuted, fontWeight: FontWeight.w600))),
            Text('${_fmt(used)} / ${_fmt(limit)} · ${(f * 100).round()}%', style: monoStyle(context, size: 11, color: color)),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(value: f, minHeight: 5, backgroundColor: c.surfaceHigh, color: color),
        ),
      ],
    );
  }
}

Future<bool?> confirmDialog(BuildContext context, {required String title, required String message, String confirm = 'Confirm', String? cancel, bool destructive = false}) {
  final c = context.colors;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border)),
      title: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text)),
      content: Text(message, style: TextStyle(fontSize: 13.5, color: c.textMuted, height: 1.4)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel ?? 'Cancel', style: TextStyle(color: c.textMuted))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: destructive ? c.danger : c.primary, foregroundColor: destructive ? Colors.white : c.onPrimary),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
}

String formatRelative(int ms) {
  if (ms <= 0) return 'never';
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inSeconds < 60) return '${d.inSeconds}s ago';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  return '${d.inDays}d ago';
}

String formatDuration(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (d.inHours > 0) return '${d.inHours}:$m:$s';
  return '$m:$s';
}
