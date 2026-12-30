import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/turn_presenter.dart';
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

/// Tool steps for one turn. Shows the latest three; older ones fold away.
class ToolCardList extends StatefulWidget {
  final List<ToolStepItem> steps;
  final VoidCallback onDetails;
  final ValueChanged<ToolStepItem>? onRetry;
  const ToolCardList({super.key, required this.steps, required this.onDetails, this.onRetry});
  @override
  State<ToolCardList> createState() => _ToolCardListState();
}

class _ToolCardListState extends State<ToolCardList> {
  bool _all = false;
  @override
  Widget build(BuildContext context) {
    final hidden = widget.steps.length - 3;
    final shown = _all || hidden <= 0 ? widget.steps : widget.steps.sublist(hidden);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hidden > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Hide earlier steps' : 'Show $hidden earlier step${hidden == 1 ? '' : 's'}'),
            ),
          ),
        for (final s in shown) ToolCard(key: ValueKey(s.id), step: s, onDetails: widget.onDetails, onRetry: widget.onRetry),
      ],
    );
  }
}

typedef _Line = ({String text, int kind}); // 1 added, -1 removed, 0 plain

List<_Line> _split(Object? v, int kind) =>
    v is String && v.isNotEmpty ? [for (final l in v.trimRight().split('\n')) (text: l, kind: kind)] : const [];

/// Changed lines taken from the tool input (edit, write, apply_patch).
List<_Line> _changes(ToolStepItem s) {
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

class ToolCard extends StatefulWidget {
  final ToolStepItem step;
  final VoidCallback onDetails;
  final ValueChanged<ToolStepItem>? onRetry;
  const ToolCard({super.key, required this.step, required this.onDetails, this.onRetry});
  @override
  State<ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends State<ToolCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.step;
    final diff = _changes(s);
    final added = diff.where((l) => l.kind == 1).length;
    final removed = diff.where((l) => l.kind == -1).length;
    final out = s.isError && (s.errorText ?? '').isNotEmpty ? s.errorText! : s.outputText;
    final lines = diff.isNotEmpty && !s.isError
        ? diff
        : _split(out.replaceAll(RegExp(r'\x1B\[[0-9;?]*[A-Za-z]'), ''), 0);
    // Running and failed steps preview themselves; finished ones stay shut.
    final preview = _open || s.isRunning || s.isError;
    final max = _open ? 14 : 3;
    // Commands show their newest output, edits and errors their first lines.
    final tail = s.name == 'bash' && !s.isError;
    final visible = lines.length <= max ? lines : (tail ? lines.sublist(lines.length - max) : lines.sublist(0, max));

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.isError ? c.danger.withValues(alpha: 0.5) : c.border),
      ),
      child: Material(
        color: c.surface,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(11),
                child: Row(
                  children: [
                    s.isRunning ? const HarvSpinner() : ToolIcon(s.name, color: s.isError ? c.danger : c.textMuted),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(s.summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
                    ),
                    if (added > 0) Text(' +$added', style: monoStyle(context, size: 11.5, color: c.success)),
                    if (removed > 0) Text(' -$removed', style: monoStyle(context, size: 11.5, color: c.danger)),
                  ],
                ),
              ),
              if (preview && visible.isNotEmpty)
                Container(
                  color: c.codeBackground,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final l in visible)
                        Container(
                          color: l.kind == 0 ? null : (l.kind > 0 ? c.successSoft : c.dangerSoft),
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 1),
                          child: Text(l.text, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11, color: c.textMuted)),
                        ),
                    ],
                  ),
                ),
              if (s.isError && widget.onRetry != null)
                Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => widget.onRetry!(s), icon: const Icon(Icons.refresh_rounded, size: 16), label: const Text('Retry'))),
              if (_open) Align(alignment: Alignment.centerRight, child: TextButton(onPressed: widget.onDetails, child: const Text('Full details'))),
            ],
          ),
        ),
      ),
    );
  }
}