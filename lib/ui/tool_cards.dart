import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import '../state/turn_presenter.dart';
import 'chat_style.dart';
import 'indicators.dart';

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

String _stateText(ToolStepItem s) {
  if (s.isRunning) return 'running';
  if (s.isError) return 'failed';
  final d = _took[s.id];
  if (d == null || d.inSeconds < 1) return 'done';
  return d.inMinutes < 1 ? '${d.inSeconds}s' : '${d.inMinutes}m ${d.inSeconds % 60}s';
}

/// Thinking and tool steps for one turn: a quiet line that opens into an
/// outlined list.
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
      for (final s in widget.steps) _StepRow(key: ValueKey(s.id), step: s, onDetails: widget.onDetails, onRetry: widget.onRetry),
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
  final main = i['command'] ?? i['filePath'] ?? i['file_path'] ?? i['pattern'] ?? i['url'] ?? i['query'] ?? i['path'];
  if (main != null && '$main'.isNotEmpty) return '$main';
  if (i.isEmpty) return '';
  try {
    return const JsonEncoder.withIndent('  ').convert(i);
  } catch (_) {
    return '$i';
  }
}

class _StepRow extends StatefulWidget {
  final ToolStepItem step;
  final VoidCallback onDetails;
  final ValueChanged<ToolStepItem>? onRetry;
  const _StepRow({super.key, required this.step, required this.onDetails, this.onRetry});
  @override
  State<_StepRow> createState() => _StepRowState();
}

class _StepRowState extends State<_StepRow> {
  /// Null until tapped: running and failed steps open by themselves.
  bool? _open;
  int _taps = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.step;
    final open = _open ?? (s.isRunning || s.isError);
    final diff = stepChanges(s);
    final added = diff.where((l) => l.kind == 1).length;
    final removed = diff.where((l) => l.kind == -1).length;
    final path = '${s.input['filePath'] ?? s.input['file_path'] ?? ''}';
    final file = path.split(RegExp(r'[/\\]')).last;
    final name = s.summary.isNotEmpty ? s.summary : s.name;
    final small = TextStyle(fontSize: 12, color: s.isError ? c.danger : c.textMuted);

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
          trailing: [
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
            const SizedBox(width: 6),
            Text(_stateText(s), style: small),
          ],
        ),
        if (open) ..._body(context, s, diff),
      ],
    );
  }

  List<Widget> _body(BuildContext context, ToolStepItem s, List<EditLine> diff) {
    final c = context.colors;
    final input = diff.isEmpty || s.isError ? _inputText(s) : '';
    var out = s.isError && (s.errorText ?? '').isNotEmpty ? s.errorText! : s.outputText;
    out = out.replaceAll(RegExp(r'\x1B\[[0-9;?]*[A-Za-z]'), '').trimRight();
    final shell = s.name == 'bash';
    // Commands keep their newest output; everything else its start.
    if (out.length > 6000) out = shell ? out.substring(out.length - 6000) : out.substring(0, 6000);

    Widget label(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Text(t, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c.textMuted)),
        );
    Widget block(Widget child, {bool newest = false}) => ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 140),
          child: SingleChildScrollView(reverse: newest, child: child),
        );
    Widget mono(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(text, style: monoStyle(context, size: 12, height: 1.5, color: c.textMuted)),
        );

    return [
      if (input.isNotEmpty) ...[label('INPUT'), block(mono(input))],
      if (diff.isNotEmpty && !s.isError) ...[
        label('CHANGES'),
        block(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final l in diff.take(200))
              Container(
                color: l.kind > 0 ? c.successSoft : c.dangerSoft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('${l.kind > 0 ? '+' : '-'} ${l.text}', style: monoStyle(context, size: 11, height: 1.5, color: l.kind > 0 ? c.success : c.danger)),
              ),
          ],
        )),
      ] else if (out.isNotEmpty) ...[
        label(s.isError ? 'ERROR' : 'OUTPUT'),
        block(mono(out), newest: shell),
      ],
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (s.isError && widget.onRetry != null)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: c.secondary),
              onPressed: () => widget.onRetry!(s),
              icon: const Icon(LucideIcons.rotateCw, size: 15),
              label: const Text('Retry'),
            ),
          TextButton(style: TextButton.styleFrom(foregroundColor: c.secondary), onPressed: widget.onDetails, child: const Text('Full details')),
        ],
      ),
    ];
  }
}

typedef EditLine = ({String text, int kind}); // 1 added, -1 removed, 0 plain

List<EditLine> _split(Object? v, int kind) =>
    v is String && v.isNotEmpty ? [for (final l in v.trimRight().split('\n')) (text: l, kind: kind)] : const [];

/// Changed lines taken from the tool input (edit, write, apply_patch).
List<EditLine> stepChanges(ToolStepItem s) {
  final i = s.input;
  switch (s.name) {
    case 'edit':
      return [..._split(i['oldString'] ?? i['old_string'], -1), ..._split(i['newString'] ?? i['new_string'], 1)];
    case 'write':
      return _split(i['content'], 1);
    case 'apply_patch':
      final patch = '${i['patchText'] ?? i['patch'] ?? ''}';
      return [
        for (final l in patch.split('\n'))
          if (l.startsWith('+') && !l.startsWith('+++'))
            (text: l.substring(1), kind: 1)
          else if (l.startsWith('-') && !l.startsWith('---'))
            (text: l.substring(1), kind: -1),
      ];
    default:
      return const [];
  }
}