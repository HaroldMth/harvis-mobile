import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import '../state/tool_labels.dart';
import '../state/turn_presenter.dart';
import 'chat_style.dart';
import 'indicators.dart';
import 'widgets.dart';

export '../state/tool_labels.dart' show EditLine, stepChanges;

/// Reasoning, collapsed to one line until tapped.
class ThoughtTile extends StatefulWidget {
  final List<String> thoughts;
  final bool running;
  const ThoughtTile({super.key, required this.thoughts, this.running = false});
  @override
  State<ThoughtTile> createState() => _ThoughtTileState();
}

class _ThoughtTileState extends State<ThoughtTile> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                widget.running ? const HarvSpinner() : ToolIcon('thought', color: c.textMuted),
                const SizedBox(width: 8),
                Text(widget.running ? 'Thinking' : 'Thought', style: TextStyle(fontSize: 13, color: c.textMuted)),
                Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: c.textFaint),
              ],
            ),
          ),
        ),
        if (_open)
          Container(
            margin: const EdgeInsets.only(left: 7, bottom: 8),
            padding: const EdgeInsets.only(left: 15),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: c.borderStrong, width: 2))),
            child: SelectableText(widget.thoughts.join('\n\n'), style: TextStyle(fontSize: 13.5, height: 1.45, color: c.textMuted)),
          ),
      ],
    );
  }
}

/// How long each step took, timed on the phone. A step that was already
/// finished when first seen has no time and just reads "done".
final Map<String, DateTime> _startedAt = {};
final Map<String, Duration> _took = {};

void _time(ToolStepItem s) {
  if (s.id.isEmpty) return;
  if (s.isRunning) {
    _startedAt.putIfAbsent(s.id, DateTime.now);
  } else {
    final start = _startedAt.remove(s.id);
    if (start != null) _took[s.id] = DateTime.now().difference(start);
  }
}

String formatShortDuration(Duration? d) {
  if (d == null) return '';
  if (d.inSeconds < 1) return '${d.inMilliseconds}ms';
  if (d.inMinutes < 1) return '${d.inSeconds}s';
  return '${d.inMinutes}m ${d.inSeconds % 60}s';
}

String _stateText(ToolStepItem s) {
  if (s.isRunning) return 'running';
  if (s.isError) return 'failed';
  final d = s.duration ?? _took[s.id];
  if (d == null || d.inSeconds < 1) return 'done';
  return formatShortDuration(d);
}

/// Thinking and tool steps for one turn: a quiet line that opens into an
/// outlined list. Kept for older callers; the timeline now renders ordered events.
class StepGroup extends StatefulWidget {
  final String headline;
  final List<String> thoughts;
  final List<ToolStepItem> steps;

  /// The model is reasoning and has not started a tool or a reply yet.
  final bool thinking;
  final VoidCallback onDetails;
  final ValueChanged<ToolStepItem>? onRetry;
  const StepGroup({
    super.key,
    required this.headline,
    required this.thoughts,
    required this.steps,
    required this.thinking,
    required this.onDetails,
    this.onRetry,
  });
  @override
  State<StepGroup> createState() => _StepGroupState();
}

class _StepGroupState extends State<StepGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    for (final s in widget.steps) {
      _time(s);
    }
    final live = widget.thinking || widget.steps.any((s) => s.isRunning);
    final failed = widget.steps.where((s) => s.isError).length;
    Widget title = Text(widget.headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.textMuted));
    if (live) title = LivePulse(child: title);
    final rows = <Widget>[
      if (widget.thoughts.isNotEmpty) _ThoughtRow(thoughts: widget.thoughts, live: widget.thinking),
      for (final s in widget.steps) ToolStepCard(key: ValueKey(s.id), step: s, onDetails: widget.onDetails, onRetry: widget.onRetry),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _open = !_open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                if (widget.thinking) ...[const TraceSpinner(), const SizedBox(width: 8)],
                Flexible(child: title),
                if (failed > 0) Text(' · $failed failed', style: TextStyle(fontSize: 15, color: c.danger)),
                const SizedBox(width: 6),
                Icon(_open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 15, color: c.textMuted),
              ],
            ),
          ),
        ),
        if (_open)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
                  rows[i],
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// The tappable 44px line shared by thought and tool rows.
class _RowHead extends StatelessWidget {
  final Widget status;
  final Widget? icon;
  final String name;
  final bool live;
  final bool open;
  final VoidCallback onTap;
  final List<Widget> trailing;
  const _RowHead({required this.status, required this.name, required this.live, required this.open, required this.onTap, this.icon, this.trailing = const []});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget label = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.textMuted));
    if (live) label = LivePulse(child: label);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                SizedBox(width: 17, child: Center(child: status)),
                const SizedBox(width: 8),
                if (icon != null) ...[icon!, const SizedBox(width: 8)],
                Expanded(child: label),
                ...trailing,
                const SizedBox(width: 6),
                Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 15, color: c.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ThoughtRow extends StatefulWidget {
  final List<String> thoughts;
  final bool live;
  const _ThoughtRow({required this.thoughts, required this.live});
  @override
  State<_ThoughtRow> createState() => _ThoughtRowState();
}

class _ThoughtRowState extends State<_ThoughtRow> {
  bool? _open;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final open = _open ?? widget.live;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RowHead(
          status: widget.live ? const TraceSpinner() : Icon(LucideIcons.check, size: 15, color: c.textMuted),
          name: widget.live ? 'Thinking' : 'Thought about it',
          live: widget.live,
          open: open,
          onTap: () => setState(() => _open = !open),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(37, 0, 12, 10),
            child: SelectableText(widget.thoughts.join('\n\n'), style: TextStyle(fontSize: 13, height: 1.45, color: c.textMuted, fontStyle: FontStyle.italic)),
          ),
      ],
    );
  }
}

String _inputText(ToolStepItem s) {
  final i = s.input;
  final main = i['command'] ?? i['filePath'] ?? i['file_path'] ?? i['pattern'] ?? i['url'] ?? i['query'] ?? i['path'] ?? i['cmd'];
  if (main != null && '$main'.isNotEmpty) return '$main';
  if (i.isEmpty) return '';
  try {
    return const JsonEncoder.withIndent('  ').convert(i);
  } catch (_) {
    return '$i';
  }
}

Uint8List? _decodeImage(String? dataUrl) {
  if (dataUrl == null) return null;
  if (dataUrl.startsWith('data:')) {
    final i = dataUrl.indexOf(',');
    if (i < 0) return null;
    try {
      return base64Decode(dataUrl.substring(i + 1));
    } catch (_) {
      return null;
    }
  }
  return null;
}

/// One tool call as a card: diff for file changes, output/exit/duration for
/// shell, results for web, image preview, media controls, and plain errors.
class ToolStepCard extends StatefulWidget {
  final ToolStepItem step;
  final VoidCallback onDetails;
  final ValueChanged<ToolStepItem>? onRetry;
  final ValueChanged<ToolStepItem>? onRerun;
  final ValueChanged<String>? onOpenFile;
  final ValueChanged<String>? onRunAction;
  final bool compact;
  const ToolStepCard({
    super.key,
    required this.step,
    required this.onDetails,
    this.onRetry,
    this.onRerun,
    this.onOpenFile,
    this.onRunAction,
    this.compact = false,
  });

  @override
  State<ToolStepCard> createState() => _ToolStepCardState();
}

class _ToolStepCardState extends State<ToolStepCard> {
  /// Null until tapped: running and failed steps open by themselves.
  bool? _open;
  bool _showRaw = false;
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.step;
    _time(s);
    final open = _open ?? (s.isRunning || s.isError);
    final diff = stepChanges(s);
    final added = diff.where((l) => l.kind == 1).length;
    final removed = diff.where((l) => l.kind == -1).length;
    final path = s.filePath ?? '';
    final file = path.split(RegExp(r'[/\\]')).last;
    final done = s.summary.isNotEmpty ? s.summary : s.label;
    final name = s.isRunning ? inProgressLabel(done) : done;
    final small = TextStyle(fontSize: 12, color: s.isError ? c.danger : c.textMuted);
    final duration = s.duration ?? _took[s.id];

    final trailing = <Widget>[
      if (file.isNotEmpty && !name.contains(file))
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 110),
          child: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text(file, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.secondary)),
          ),
        ),
      if (added > 0) Text('  +$added', style: TextStyle(fontSize: 12, color: c.success)),
      if (removed > 0) Text(' −$removed', style: TextStyle(fontSize: 12, color: c.danger)),
      if (duration != null && duration.inMilliseconds >= 100 && !s.isRunning)
        Padding(padding: const EdgeInsets.only(left: 5), child: Text(formatShortDuration(duration), style: TextStyle(fontSize: 11, color: c.textFaint))),
      const SizedBox(width: 6),
      Text(_stateText(s), style: small),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RowHead(
          status: s.isRunning
              ? const ChatSpinner()
              : PulseOnChange(trigger: _taps, child: Icon(s.isError ? LucideIcons.triangleAlert : LucideIcons.check, size: 15, color: s.isError ? c.danger : c.textMuted)),
          icon: PulseOnChange(trigger: _taps, child: ToolIcon(s.name, color: s.isError ? c.danger : c.textMuted)),
          name: name,
          live: s.isRunning,
          open: open,
          onTap: () => setState(() {
            _open = !open;
            _taps++;
          }),
          trailing: trailing,
        ),
        if (open) ..._body(context, s, diff, duration),
      ],
    );
  }

  List<Widget> _body(BuildContext context, ToolStepItem s, List<EditLine> diff, Duration? duration) {
    final c = context.colors;
    final input = diff.isEmpty || s.isError ? _inputText(s) : '';
    var out = s.isError && (s.errorText ?? '').isNotEmpty ? s.errorText! : s.outputText;
    out = out.replaceAll(RegExp(r'\x1B\[[0-9;?]*[A-Za-z]'), '').trimRight();
    final shell = s.category == ToolCategory.shell;
    final maxOut = widget.compact ? 2400 : 6000;
    if (out.length > maxOut) out = shell ? out.substring(out.length - maxOut) : out.substring(0, maxOut);

    Widget label(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Text(t, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c.textMuted)),
        );
    Widget block(Widget child, {bool newest = false, double height = 160}) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: widget.compact ? height * 0.65 : height),
          child: SingleChildScrollView(reverse: newest, child: child),
        );
    Widget mono(String text, {Color? color}) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(text, style: monoStyle(context, size: 12, height: 1.5, color: color ?? c.textMuted)),
        );
    Widget action(String tip, IconData icon, VoidCallback onTap, {Color? color}) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          iconSize: 16,
          color: color ?? c.textMuted,
          onPressed: onTap,
          icon: Icon(icon),
        );

    final rows = <Widget>[];

    // Errors: plain reason first, raw output behind it, retry.
    if (s.isError) {
      rows.add(Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: c.dangerSoft, borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(LucideIcons.circleAlert, size: 15, color: c.danger),
            const SizedBox(width: 8),
            Expanded(child: SelectableText(s.plainError, style: TextStyle(fontSize: 13, color: c.text, height: 1.35))),
          ],
        ),
      ));
      final raw = (s.errorText ?? s.outputText).trim();
      if (raw.isNotEmpty && raw != s.plainError) {
        rows.add(Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: c.textMuted, visualDensity: VisualDensity.compact),
              onPressed: () => setState(() => _showRaw = !_showRaw),
              icon: Icon(_showRaw ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 15),
              label: Text(_showRaw ? 'Hide raw output' : 'Raw output', style: const TextStyle(fontSize: 12)),
            ),
          ),
        ));
        if (_showRaw) rows.add(block(mono(raw, color: c.textMuted), height: 200));
      }
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Wrap(
          spacing: 4,
          alignment: WrapAlignment.end,
          children: [
            if (widget.onRetry != null)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: c.secondary, visualDensity: VisualDensity.compact),
                onPressed: () => widget.onRetry!(s),
                icon: const Icon(LucideIcons.rotateCw, size: 15),
                label: const Text('Retry'),
              ),
            if (raw.isNotEmpty)
              action('Copy output', LucideIcons.copy, () => _copy(context, raw)),
            TextButton(style: TextButton.styleFrom(foregroundColor: c.secondary, visualDensity: VisualDensity.compact), onPressed: widget.onDetails, child: const Text('Details')),
          ],
        ),
      ));
      return rows;
    }

    // File cards: diff view with +/- counts and a tappable path.
    if (diff.isNotEmpty) {
      final path = s.filePath ?? s.name;
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: widget.onOpenFile == null ? null : () => widget.onOpenFile!(path),
                child: Text(path, maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: widget.onOpenFile == null ? c.textMuted : c.secondary)),
              ),
            ),
            Text('+${diff.where((l) => l.kind == 1).length}', style: TextStyle(fontSize: 12, color: c.success)),
            const SizedBox(width: 6),
            Text('−${diff.where((l) => l.kind == -1).length}', style: TextStyle(fontSize: 12, color: c.danger)),
          ],
        ),
      ));
      rows.add(block(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final l in diff.take(widget.compact ? 80 : 200))
            Container(
              color: l.kind > 0 ? c.successSoft : (l.kind < 0 ? c.dangerSoft : null),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('${l.kind > 0 ? '+' : (l.kind < 0 ? '-' : ' ')} ${l.text}', style: monoStyle(context, size: 11, height: 1.5, color: l.kind > 0 ? c.success : (l.kind < 0 ? c.danger : c.textMuted))),
            ),
          if (diff.length > 200) mono('${diff.length - 200} more lines'),
        ],
      ), height: 220));
    } else if (s.filePath != null && s.category == ToolCategory.edit) {
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: InkWell(
          onTap: widget.onOpenFile == null ? null : () => widget.onOpenFile!(s.filePath!),
          child: Text(s.filePath!, style: monoStyle(context, size: 11.5, color: widget.onOpenFile == null ? c.textMuted : c.secondary)),
        ),
      ));
    }

    // Shell card: command, output, exit code, duration, copy, re-run.
    if (shell) {
      final cmd = s.command ?? _inputText(s);
      if (cmd.isNotEmpty) rows.add(Container(
        margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(color: c.codeBackground, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.border)),
        child: Text('\$ $cmd', style: monoStyle(context, size: 12, color: c.text, weight: FontWeight.w600)),
      ));
      if (out.isNotEmpty) rows.add(block(mono(out), newest: true, height: 180));
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 6, 4),
        child: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (s.exitCode != null) Pill(label: 'exit ${s.exitCode}', color: s.exitCode == 0 ? c.success : c.danger),
            if (duration != null) Text(formatShortDuration(duration), style: monoStyle(context, size: 11, color: c.textFaint)),
            if (out.isNotEmpty) action('Copy output', LucideIcons.copy, () => _copy(context, out)),
            if (cmd.isNotEmpty && widget.onRerun != null) action('Re-run command', LucideIcons.rotateCw, () => widget.onRerun!(s)),
            TextButton(style: TextButton.styleFrom(foregroundColor: c.secondary, visualDensity: VisualDensity.compact), onPressed: widget.onDetails, child: const Text('Details')),
          ],
        ),
      ));
      return rows;
    }

    // Web card: result list with titles and links.
    if (s.category == ToolCategory.web) {
      final results = s.webResults;
      if (results.isNotEmpty) {
        rows.add(label('RESULTS'));
        for (final r in results.take(8)) {
          rows.add(InkWell(
            onTap: () => _copy(context, r.url, label: 'Link copied'),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 3, 12, 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(padding: const EdgeInsets.only(top: 2), child: Icon(LucideIcons.link, size: 14, color: c.textMuted)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.text)),
                        Text(r.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: c.secondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ));
        }
      }
      if (out.isNotEmpty && results.isEmpty) rows.add(block(mono(out), height: 160));
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 4,
          children: [
            if (out.isNotEmpty) action('Copy output', LucideIcons.copy, () => _copy(context, out)),
            TextButton(style: TextButton.styleFrom(foregroundColor: c.secondary, visualDensity: VisualDensity.compact), onPressed: widget.onDetails, child: const Text('Details')),
          ],
        ),
      ));
      return rows;
    }

    // Image / screenshot thumbnail, full screen on tap.
    if (s.imageDataUrl != null) {
      final bytes = _decodeImage(s.imageDataUrl);
      if (bytes != null) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => InteractiveImageViewer(bytes: bytes, title: s.label))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: widget.compact ? 120 : 180, maxWidth: 260),
                  child: Image.memory(bytes, fit: BoxFit.cover),
                ),
              ),
            ),
          ),
        ));
      }
    }

    // Media, volume and brightness controls inside the card.
    if (s.category == ToolCategory.media && widget.onRunAction != null) {
      final n = s.name.toLowerCase();
      final List<(String, IconData)> actions;
      if (n == 'volume_control') {
        actions = [('Volume down', LucideIcons.volume1), ('Mute', LucideIcons.volumeX), ('Volume up', LucideIcons.volume2)];
      } else if (n == 'brightness_control') {
        actions = [('Brightness down', LucideIcons.sunDim), ('Brightness up', LucideIcons.sun)];
      } else {
        actions = [('Previous track', LucideIcons.skipBack), ('Play or pause', LucideIcons.play), ('Next track', LucideIcons.skipForward)];
      }
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final a in actions)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: c.text,
                  side: BorderSide(color: c.border),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                onPressed: () => widget.onRunAction!(a.$1),
                icon: Icon(a.$2, size: 15),
                label: Text(a.$1, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ));
    }

    if (input.isNotEmpty && diff.isEmpty && out.isEmpty) rows.add(block(mono(input)));
    if (out.isNotEmpty && diff.isEmpty) {
      rows.add(label('OUTPUT'));
      rows.add(block(mono(out), newest: shell, height: 160));
    }

    rows.add(Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (out.isNotEmpty) action('Copy output', LucideIcons.copy, () => _copy(context, out)),
          if (widget.onRerun != null) action('Re-run', LucideIcons.rotateCw, () => widget.onRerun!(s)),
          TextButton(style: TextButton.styleFrom(foregroundColor: c.secondary, visualDensity: VisualDensity.compact), onPressed: widget.onDetails, child: const Text('Full details')),
        ],
      ),
    ));
    return rows;
  }

  void _copy(BuildContext context, String text, {String label = 'Copied'}) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(label), duration: const Duration(milliseconds: 1100), behavior: SnackBarBehavior.floating));
  }
}

/// Repeated consecutive calls as one card: "Read 6 files".
class RepeatedToolCard extends StatefulWidget {
  final ToolCallGroup group;
  final VoidCallback onDetails;
  final ValueChanged<ToolStepItem>? onRetry;
  final ValueChanged<ToolStepItem>? onRerun;
  final ValueChanged<String>? onOpenFile;
  final ValueChanged<String>? onRunAction;
  final bool compact;
  const RepeatedToolCard({
    super.key,
    required this.group,
    required this.onDetails,
    this.onRetry,
    this.onRerun,
    this.onOpenFile,
    this.onRunAction,
    this.compact = false,
  });
  @override
  State<RepeatedToolCard> createState() => _RepeatedToolCardState();
}

class _RepeatedToolCardState extends State<RepeatedToolCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final steps = widget.group.steps;
    final running = steps.any((s) => s.isRunning);
    final failed = steps.where((s) => s.isError).length;
    final added = steps.expand((s) => stepChanges(s)).where((l) => l.kind == 1).length;
    final removed = steps.expand((s) => stepChanges(s)).where((l) => l.kind == -1).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RowHead(
          status: running ? const ChatSpinner() : Icon(failed > 0 ? LucideIcons.triangleAlert : LucideIcons.check, size: 15, color: failed > 0 ? c.danger : c.textMuted),
          icon: ToolIcon(steps.first.name, color: c.textMuted),
          name: widget.group.label,
          live: running,
          open: _open,
          onTap: () => setState(() => _open = !_open),
          trailing: [
            if (added > 0) Text(' +$added', style: TextStyle(fontSize: 12, color: c.success)),
            if (removed > 0) Text(' −$removed', style: TextStyle(fontSize: 12, color: c.danger)),
            if (failed > 0) Text(' · $failed failed', style: TextStyle(fontSize: 12, color: c.danger)),
          ],
        ),
        if (_open)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: c.border),
                  ToolStepCard(
                    key: ValueKey(steps[i].id),
                    step: steps[i],
                    compact: widget.compact,
                    onDetails: widget.onDetails,
                    onRetry: widget.onRetry,
                    onRerun: widget.onRerun,
                    onOpenFile: widget.onOpenFile,
                    onRunAction: widget.onRunAction,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Live plan checklist that ticks as work happens.
class PlanChecklistCard extends StatelessWidget {
  final List<PlanItem> items;
  final bool running;
  const PlanChecklistCard({super.key, required this.items, this.running = false});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final c = context.colors;
    final done = items.where((i) => i.done).length;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: c.border), color: c.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.listChecks, size: 15, color: c.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Plan · $done of ${items.length} done',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
                ),
              ),
              if (running) const ChatSpinner(),
            ],
          ),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(item.done ? LucideIcons.squareCheck : LucideIcons.square, size: 15, color: item.done ? c.success : c.textMuted),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.text,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.3,
                        color: item.done ? c.textMuted : c.text,
                        decoration: item.done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Live status line: current step and elapsed time.
class LiveTurnStatus extends StatefulWidget {
  final String step;
  final int? startedAtMs;
  const LiveTurnStatus({super.key, required this.step, this.startedAtMs});
  @override
  State<LiveTurnStatus> createState() => _LiveTurnStatusState();
}

class _LiveTurnStatusState extends State<LiveTurnStatus> {
  Timer? _timer;
  late DateTime _start;

  @override
  void initState() {
    super.initState();
    _start = DateTime.fromMillisecondsSinceEpoch(widget.startedAtMs ?? DateTime.now().millisecondsSinceEpoch);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final elapsed = DateTime.now().difference(_start);
    if (elapsed.isNegative) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const TraceSpinner(size: 14),
          const SizedBox(width: 8),
          Expanded(
            child: Text(widget.step, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.textMuted)),
          ),
          Text(formatShortDuration(elapsed), style: monoStyle(context, size: 11, color: c.textFaint)),
        ],
      ),
    );
  }
}

/// One thought event in the ordered timeline, collapsed to one line.
class ThoughtEventRow extends StatefulWidget {
  final String text;
  final bool live;
  final int? durationMs;
  const ThoughtEventRow({super.key, required this.text, this.live = false, this.durationMs});
  @override
  State<ThoughtEventRow> createState() => _ThoughtEventRowState();
}

class _ThoughtEventRowState extends State<ThoughtEventRow> {
  bool? _open;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final open = _open ?? widget.live;
    final ms = widget.durationMs;
    final title = widget.live
        ? 'Thinking'
        : ms == null
            ? 'Thought'
            : 'Thought for ${formatShortDuration(Duration(milliseconds: ms < 1000 ? 1000 : ms))}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _open = !open),
            child: SizedBox(
              height: 32,
              child: Row(
                children: [
                  widget.live ? const TraceSpinner(size: 14) : Icon(LucideIcons.sparkles, size: 14, color: c.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.textMuted, fontStyle: FontStyle.italic),
                    ),
                  ),
                  Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 14, color: c.textFaint),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              margin: const EdgeInsets.only(left: 6, top: 2),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: c.borderStrong, width: 2))),
              child: SelectableText(widget.text, style: TextStyle(fontSize: 13, height: 1.45, color: c.textMuted, fontStyle: FontStyle.italic)),
            ),
        ],
      ),
    );
  }
}
