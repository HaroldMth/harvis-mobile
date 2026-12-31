import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../core/theme.dart';
import '../protocol/diff_parser.dart';
import 'chat_style.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
  final double radius;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.color, this.onTap, this.border, this.radius = 12});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final borderRadius = BorderRadius.circular(radius);
    // Paint the background through Material, not a DecoratedBox: ListTile
    // asserts (in debug builds) when it sits under a coloured DecoratedBox,
    // and ink splashes must land on Material to be visible.
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: border ?? Border.all(color: c.border),
      ),
      child: child,
    );
    return Material(
      color: color ?? c.surface,
      borderRadius: borderRadius,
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

class CodeBlockView extends StatefulWidget {
  final String code;
  final String? language;
  final bool dense;
  const CodeBlockView(this.code, {super.key, this.language, this.dense = false});
  @override
  State<CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<CodeBlockView> {
  bool _wrap = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lang = (widget.language ?? '').trim();
    final trimmed = widget.code.trimRight();
    final lineCount = '\n'.allMatches(trimmed).length + 1;
    final chat = context.isChat;
    final content = SelectableText(
      trimmed,
      style: monoStyle(context, size: 12, height: chat ? 1.5 : 1.4),
    );
    Widget viewer = _wrap
        ? content
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: content,
          );
    if (lineCount > 24) {
      viewer = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: SingleChildScrollView(child: viewer),
      );
    }
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(color: c.codeBackground, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
            child: Row(
              children: [
                Expanded(child: Text(lang.isEmpty ? 'code' : lang.toLowerCase(), style: monoStyle(context, size: 11, color: c.textMuted))),
                if (chat)
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: c.secondary, minimumSize: const Size(48, 32), textStyle: const TextStyle(fontSize: 12)),
                    onPressed: () => copyWithToast(context, widget.code, label: 'Code copied'),
                    child: const Text('Copy'),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  tooltip: _wrap ? 'Horizontal scroll' : 'Wrap lines',
                  onPressed: () => setState(() => _wrap = !_wrap),
                  icon: Icon(chat ? (_wrap ? LucideIcons.wrapText : LucideIcons.moveHorizontal) : (_wrap ? Icons.wrap_text_rounded : Icons.view_column_outlined), color: _wrap ? c.primary : c.textMuted),
                ),
                if (!chat) IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 16,
                  tooltip: 'Copy',
                  onPressed: () => copyWithToast(context, widget.code, label: 'Code copied'),
                  icon: Icon(Icons.copy_rounded, color: c.textMuted),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 17,
                  tooltip: 'Fullscreen',
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullscreenCodePage(code: widget.code, language: lang))),
                  icon: Icon(chat ? LucideIcons.maximize2 : Icons.open_in_full_rounded, color: c.textMuted),
                ),
              ],
            ),
          ),
          Padding(
            padding: chat && !widget.dense ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10) : EdgeInsets.all(widget.dense ? 8 : 10),
            child: viewer,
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

/// Converts markdown to Flutter widgets. Fenced code blocks and un-fenced
/// ASCII/box-drawing diagrams are split out and rendered with [CodeBlockView]
/// (horizontal scroll + wrap toggle + copy + fullscreen); the rest uses
/// flutter_markdown with GFM tables and custom styling.
class MarkdownBlock extends StatelessWidget {
  final String data;
  final bool selectable;
  const MarkdownBlock(this.data, {super.key, this.selectable = false});

  static final _boxChars = RegExp(r'[┌┐└┘├┤┬┴┼─│╔╗╚╝╠╣╦╩╬═║█▓▒░▄▀■▲▼◄►]');
  static final _asciiArtLine = RegExp(r'^\s*(?:[+|/\\][-=+*|/\\\s]{3,}|.*-->.*|.*<--.*|\s{2,}[-=]{4,})\s*$');
  static final _audioTagPattern = RegExp(
    r"(?<![A-Za-z0-9_])\[(?=[A-Za-z][^\]\n]*[a-z])[A-Za-z][A-Za-z0-9\s,\-'’/]{1,62}\](?!\s*\(|\[|:)",
  );
  static final Map<String, List<({bool code, String lang, String text})>> _splitCache = {};

  /// Strips ElevenLabs v3 `[audio tag]` directions from prose outside code spans,
  /// preserving Markdown links, checkboxes, numeric indices, and code blocks.
  static String stripAudioTagsForDisplay(String input) {
    if (!input.contains('[')) return input;
    final parts = splitFences(input);
    final out = StringBuffer();
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i];
      if (i > 0) out.write('\n');
      if (p.code) {
        if (p.lang == 'ascii') {
          out.write(p.text);
        } else {
          out.write('```${p.lang}\n${p.text}\n```');
        }
      } else {
        out.write(_stripTagsInMarkdownProse(p.text));
      }
    }
    return out.toString().trim();
  }

  static String _stripTagsInMarkdownProse(String segment) {
    if (!segment.contains('[')) return segment;
    // Mask inline backtick code spans so spacing before/after `code` stays intact.
    final preserved = <String>[];
    final buf = StringBuffer();
    var idx = 0;
    while (idx < segment.length) {
      final tick = segment.indexOf('`', idx);
      if (tick < 0) {
        buf.write(segment.substring(idx));
        break;
      }
      if (tick > idx) {
        buf.write(segment.substring(idx, tick));
      }
      var len = 1;
      while (tick + len < segment.length && segment[tick + len] == '`') {
        len++;
      }
      final closer = segment.indexOf('`' * len, tick + len);
      if (closer < 0) {
        buf.write(segment.substring(tick));
        break;
      }
      final token = '\uE000CODE${preserved.length}\uE001';
      preserved.add(segment.substring(tick, closer + len));
      buf.write(token);
      idx = closer + len;
    }
    var out = _stripTagsPlain(buf.toString());
    for (var i = 0; i < preserved.length; i++) {
      out = out.replaceFirst('\uE000CODE$i\uE001', preserved[i]);
    }
    return out;
  }

  static String _stripTagsPlain(String text) {
    if (!text.contains('[')) return text;
    final lines = text.split('\n');
    var changed = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.contains('[')) continue;
      final lead = line.length - line.trimLeft().length;
      final prefix = line.substring(0, lead);
      var lineRemoved = false;
      final stripped = line.substring(lead).replaceAllMapped(_audioTagPattern, (_) {
        lineRemoved = true;
        return '';
      });
      if (!lineRemoved) continue;
      changed = true;
      final rest = stripped
          .trimLeft()
          .replaceAll(RegExp(r' {2,}'), ' ')
          .replaceAllMapped(RegExp(r' ([.,!?;:])'), (m) => m.group(1)!)
          .trimRight();
      lines[i] = rest.isEmpty ? '' : '$prefix$rest';
    }
    if (!changed) return text;
    return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }

  static List<({bool code, String lang, String text})> splitFences(String input) {
    final cached = _splitCache[input];
    if (cached != null) return cached;
    final out = <({bool code, String lang, String text})>[];
    final lines = input.split('\n');
    String? fence;
    String lang = '';
    final buf = <String>[];

    void flushPlainLines(List<String> plain) {
      var i = 0;
      final textBuf = <String>[];
      void emitText() {
        final t = textBuf.join('\n');
        if (t.trim().isNotEmpty) out.add((code: false, lang: '', text: t));
        textBuf.clear();
      }

      while (i < plain.length) {
        final l = plain[i];
        final isBox = _boxChars.hasMatch(l);
        if (isBox || _asciiArtLine.hasMatch(l)) {
          var j = i + 1;
          while (j < plain.length && (_boxChars.hasMatch(plain[j]) || _asciiArtLine.hasMatch(plain[j]) || (plain[j].trim().isEmpty && j + 1 < plain.length && _boxChars.hasMatch(plain[j + 1])))) {
            j++;
          }
          final run = j - i;
          if (run >= 2 || (isBox && l.runes.length >= 6)) {
            emitText();
            out.add((code: true, lang: 'ascii', text: plain.sublist(i, j).join('\n')));
            i = j;
            continue;
          }
        }
        textBuf.add(l);
        i++;
      }
      emitText();
    }

    void flushText() {
      if (buf.isEmpty) return;
      flushPlainLines(List<String>.from(buf));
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
    if (_splitCache.length > 80) _splitCache.clear();
    if (input.length > 60) _splitCache[input] = out;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final body = TextStyle(fontFamily: HarvisTheme.uiFont, fontSize: 15, height: 1.45, color: c.text);
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: body,
      pPadding: const EdgeInsets.only(bottom: 6),
      h1: body.copyWith(fontSize: 20, fontWeight: FontWeight.w700),
      h2: body.copyWith(fontSize: 17.5, fontWeight: FontWeight.w700),
      h3: body.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700),
      em: body.copyWith(fontStyle: FontStyle.italic),
      strong: body.copyWith(fontWeight: FontWeight.w700),
      a: body.copyWith(color: c.secondary, decoration: TextDecoration.underline),
      blockquote: body.copyWith(color: c.textMuted, fontStyle: FontStyle.italic),
      blockquoteDecoration: BoxDecoration(color: c.surfaceRaised, borderRadius: BorderRadius.circular(8), border: Border(left: BorderSide(color: c.primary, width: 3))),
      blockquotePadding: const EdgeInsets.fromLTRB(10, 8, 8, 4),
      code: monoStyle(context, size: 12.5, color: c.secondary),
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
    final style = context.isChat ? _chatSheet(context, sheet) : sheet;
    final parts = splitFences(data);
    if (parts.every((p) => !p.code)) {
      return MarkdownBody(
        data: _stripTagsInMarkdownProse(data),
        selectable: selectable,
        styleSheet: style,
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
              data: _stripTagsInMarkdownProse(p.text),
              selectable: selectable,
              styleSheet: style,
              onTapLink: (text, href, title) {
                if (href != null && href.isNotEmpty) copyWithToast(context, href, label: 'Link copied');
              },
            ),
      ],
    );
  }

  /// Serif prose with system-font headings and tables, as in the mockup.
  MarkdownStyleSheet _chatSheet(BuildContext context, MarkdownStyleSheet base) {
    final c = context.colors;
    final prose = TextStyle(fontFamily: chatSerif, fontFamilyFallback: chatSerifFallback, fontSize: 17, height: 1.55, color: c.text);
    final sans = TextStyle(fontFamily: chatSans, color: c.text, height: 1.3);
    final line = BorderSide(color: c.border);
    return base.copyWith(
      p: prose,
      pPadding: EdgeInsets.zero,
      blockSpacing: 10,
      h1: sans.copyWith(fontSize: 21, fontWeight: FontWeight.w600),
      h2: sans.copyWith(fontSize: 19, fontWeight: FontWeight.w600),
      h2Padding: const EdgeInsets.only(top: 10),
      h3: sans.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
      h3Padding: const EdgeInsets.only(top: 8),
      em: prose.copyWith(fontStyle: FontStyle.italic),
      strong: prose.copyWith(fontWeight: FontWeight.w600),
      a: prose.copyWith(color: c.secondary),
      code: monoStyle(context, size: 13).copyWith(backgroundColor: c.surfaceRaised),
      listBullet: prose,
      listIndent: 22,
      blockquote: prose.copyWith(color: c.textMuted),
      blockquoteDecoration: BoxDecoration(border: Border(left: BorderSide(color: c.secondary, width: 3))),
      blockquotePadding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
      tableHead: sans.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      tableBody: sans.copyWith(fontSize: 13, height: 1.4),
      tableBorder: TableBorder(horizontalInside: line, bottom: line),
      tableCellsPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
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

final Map<String, Uint8List> _imageCache = {};

/// Decodes a data: URL once, so rebuilds reuse the same bytes.
Uint8List? decodeDataUrlCached(String uri) {
  final hit = _imageCache[uri];
  if (hit != null) return hit;
  try {
    final bytes = base64Decode(uri.substring(uri.indexOf(',') + 1));
    if (_imageCache.length >= 24) _imageCache.remove(_imageCache.keys.first);
    return _imageCache[uri] = bytes;
  } catch (_) {
    return null;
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
    return decodeDataUrlCached(d);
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
        child: Image.memory(data, cacheWidth: 900, fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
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

/// Shows a single-field text prompt dialog that owns and disposes its own
/// [TextEditingController] after the dialog's exit animation unmounts it.
Future<String?> promptTextDialog(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String? hintText,
  String confirm = 'Save',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(
      title: title,
      initialValue: initialValue,
      hintText: hintText,
      confirm: confirm,
    ),
  );
}

class _TextPromptDialog extends StatefulWidget {
  final String title;
  final String initialValue;
  final String? hintText;
  final String confirm;
  const _TextPromptDialog({
    required this.title,
    required this.initialValue,
    this.hintText,
    required this.confirm,
  });
  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _ctrl = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AlertDialog(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border)),
      title: Text(widget.title),
      content: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: widget.hintText == null ? null : InputDecoration(hintText: widget.hintText),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: Text(widget.confirm)),
      ],
    );
  }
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

/// Compact copyable notice prompting the user to ask HARVIS for fresh pairing credentials.
class PairingPromptNotice extends StatelessWidget {
  final String message;
  final String prompt;
  final String buttonLabel;

  const PairingPromptNotice({
    super.key,
    this.message = 'Need pairing creds? Ask HARVIS on your desktop or Telegram.',
    this.prompt = 'Give me a fresh HARVIS Mobile pairing QR code and companion code.',
    this.buttonLabel = 'Copy prompt',
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.surfaceRaised,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => copyWithToast(context, prompt, label: 'Pairing prompt copied'),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: [
              Icon(Icons.content_copy_rounded, size: 16, color: c.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message,
                      style: TextStyle(fontSize: 12.5, color: c.text, height: 1.3),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Tap to copy: "$prompt"',
                      style: TextStyle(fontSize: 11.5, color: c.textMuted, height: 1.3),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                buttonLabel,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}