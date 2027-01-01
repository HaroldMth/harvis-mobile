import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import 'indicators.dart';
import '../state/controller.dart';
import '../state/turn_presenter.dart';
import 'widgets.dart';

final RegExp _ansiEscapes = RegExp(r'\x1B\[[0-9;?]*[A-Za-z]');

String _cleanOutput(String raw) => raw.replaceAll(_ansiEscapes, '').replaceAll('\r', '').trim();

String _clip(String text, int max) => text.length > max ? '${text.substring(0, max)}\n…' : text;

/// "Summary" modal: the reasoning and tool timeline of one [AssistantTurn].
Future<void> showTurnSummarySheet(
  BuildContext context,
  AssistantTurn turn, {
  Future<void> Function(String file)? onJumpDiff,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: context.colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.42,
      maxChildSize: 0.94,
      builder: (ctx, scroll) => _TurnSummaryBody(
        turn: turn,
        scroll: scroll,
        onJumpDiff: onJumpDiff,
      ),
    ),
  );
}

class _TurnSummaryBody extends StatefulWidget {
  final AssistantTurn turn;
  final ScrollController scroll;
  final Future<void> Function(String file)? onJumpDiff;

  const _TurnSummaryBody({required this.turn, required this.scroll, this.onJumpDiff});

  @override
  State<_TurnSummaryBody> createState() => _TurnSummaryBodyState();
}

class _TurnSummaryBodyState extends State<_TurnSummaryBody> {
  final Set<String> _open = <String>{};

  void _toggle(String id) => setState(() {
        if (!_open.remove(id)) _open.add(id);
      });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final turn = widget.turn;
    final thoughts = turn.reasoningSteps.length;
    final total = thoughts + turn.toolSteps.length;

    final meta = <String>[
      if (turn.agent != null && turn.agent!.isNotEmpty) turn.agent!,
      if (turn.model != null && turn.model!.id.isNotEmpty) turn.model!.id,
      if (turn.turnStartedAt != null && turn.completedAt != null && turn.completedAt! > turn.turnStartedAt!)
        formatDuration(Duration(milliseconds: turn.completedAt! - turn.turnStartedAt!)),
      if (turn.toolSteps.isNotEmpty) '${turn.toolSteps.length} step${turn.toolSteps.length == 1 ? '' : 's'}',
    ];
    final files = turn.changedFiles;
    final shellSteps = turn.shellSteps;
    final duration = (turn.turnStartedAt != null && turn.completedAt != null && turn.completedAt! > turn.turnStartedAt!)
        ? Duration(milliseconds: turn.completedAt! - turn.turnStartedAt!)
        : null;
    final tokens = turn.turnTokens;

    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(color: colors.borderStrong, borderRadius: BorderRadius.circular(99)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(LucideIcons.x, size: 19, color: colors.text),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text('Summary', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.text)),
                    if (meta.isNotEmpty)
                      Text(
                        meta.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: monoStyle(context, size: 11, color: colors.textMuted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        ),
        Divider(height: 1, color: colors.border),
        if (files.isNotEmpty || shellSteps.isNotEmpty || duration != null || (tokens != null && tokens.total > 0))
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      if (duration != null) _SummaryStat(icon: LucideIcons.clock, label: 'Time', value: formatDuration(duration)),
                      if (files.isNotEmpty) _SummaryStat(icon: LucideIcons.fileDiff, label: 'Files', value: '${files.length} changed'),
                      if (shellSteps.isNotEmpty) _SummaryStat(icon: LucideIcons.terminal, label: 'Commands', value: '${shellSteps.length} run'),
                      if (tokens != null && tokens.total > 0) _SummaryStat(icon: LucideIcons.hash, label: 'Tokens', value: '${tokens.total}'),
                    ],
                  ),
                  if (files.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final e in files.entries.take(6))
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Row(
                          children: [
                            Expanded(child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: colors.text))),
                            Text('+${e.value.where((l) => l.kind == 1).length}', style: TextStyle(fontSize: 11.5, color: colors.success)),
                            const SizedBox(width: 5),
                            Text('−${e.value.where((l) => l.kind == -1).length}', style: TextStyle(fontSize: 11.5, color: colors.danger)),
                          ],
                        ),
                      ),
                  ],
                  if (shellSteps.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (final s in shellSteps.take(6))
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(s.isError ? LucideIcons.triangleAlert : LucideIcons.check, size: 13, color: s.isError ? colors.danger : colors.textMuted),
                            const SizedBox(width: 6),
                            Expanded(child: Text(s.command ?? s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: colors.textMuted))),
                            if (s.exitCode != null) Text('exit ${s.exitCode}', style: monoStyle(context, size: 10.5, color: s.exitCode == 0 ? colors.success : colors.danger)),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        Expanded(
          child: total == 0
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No intermediate reasoning or tool steps recorded for this reply.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13.5, color: colors.textMuted),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: widget.scroll,
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
                  itemCount: total,
                  itemBuilder: (ctx, i) {
                    final isLast = i == total - 1;
                    if (i < thoughts) {
                      final id = 'r_$i';
                      return _Rail(
                        isLast: isLast,
                        dot: Icon(LucideIcons.sparkles, size: 13, color: colors.textMuted),
                        child: _ThoughtBody(
                          text: turn.reasoningSteps[i],
                          open: _open.contains(id),
                          onTap: () => _toggle(id),
                        ),
                      );
                    }
                    final tool = turn.toolSteps[i - thoughts];
                    final color = tool.isError ? colors.danger : colors.primary;
                    return _Rail(
                      isLast: isLast,
                      isError: tool.isError,
                      dot: tool.isRunning
                          ? Padding(padding: const EdgeInsets.all(5), child: HarvSpinner(color: colors.warning))
                          : ToolIcon(tool.name, size: 14, color: color),
                      child: _ToolBody(
                        tool: tool,
                        open: _open.contains(tool.id),
                        onTap: () => _toggle(tool.id),
                        onJumpDiff: widget.onJumpDiff,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _SummaryStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _SummaryStat({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: colors.textMuted),
        const SizedBox(width: 5),
        Text('$label: ', style: TextStyle(fontSize: 12, color: colors.textMuted)),
        Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.text)),
      ],
    );
  }
}

class _Rail extends StatelessWidget {
  final bool isLast;
  final bool isError;
  final Widget dot;
  final Widget child;

  const _Rail({required this.isLast, required this.dot, required this.child, this.isError = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.surfaceRaised,
                  shape: BoxShape.circle,
                  border: Border.all(color: isError ? colors.danger : colors.borderStrong),
                ),
                child: dot,
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 1.5,
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    color: colors.borderStrong,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(padding: EdgeInsets.only(bottom: isLast ? 4 : 12), child: child),
          ),
        ],
      ),
    );
  }
}

/// One-line, tappable header shared by thoughts and tool steps.
class _Head extends StatelessWidget {
  final String title;
  final String note;
  final bool open;
  final bool isError;
  final VoidCallback onTap;

  const _Head({required this.title, required this.open, required this.onTap, this.note = '', this.isError = false});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: SizedBox(
        height: 26,
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isError ? colors.danger : colors.text,
                ),
              ),
            ),
            if (note.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(note, style: monoStyle(context, size: 11, color: colors.textFaint)),
            ],
            const SizedBox(width: 6),
            Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 15, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

class _ThoughtBody extends StatelessWidget {
  final String text;
  final bool open;
  final VoidCallback onTap;

  const _ThoughtBody({required this.text, required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(title: 'Thought', open: open, onTap: onTap),
        if (open)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SelectableText(
              text,
              style: TextStyle(fontSize: 13.5, height: 1.4, color: context.colors.textMuted),
            ),
          ),
      ],
    );
  }
}

class _ToolBody extends StatelessWidget {
  final ToolStepItem tool;
  final bool open;
  final VoidCallback onTap;
  final Future<void> Function(String file)? onJumpDiff;

  const _ToolBody({required this.tool, required this.open, required this.onTap, this.onJumpDiff});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = tool.summary.isNotEmpty ? tool.summary : tool.name;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(
          title: title,
          note: tool.isRunning ? 'running' : (tool.isError ? 'failed' : 'done'),
          isError: tool.isError,
          open: open,
          onTap: onTap,
        ),
        if (tool.imageDataUrl != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PinchableImage(dataUrl: tool.imageDataUrl, label: tool.name),
          ),
        if (open)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.codeBackground,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: _details(context, title),
          ),
      ],
    );
  }

  Widget _details(BuildContext context, String title) {
    final colors = context.colors;
    final output = _cleanOutput(tool.outputText);
    final input = tool.input.isEmpty ? '' : const JsonEncoder.withIndent('  ').convert(tool.input);
    final filePath = '${tool.input['filePath'] ?? tool.input['path'] ?? ''}';
    final isEdit = tool.name == 'edit' || tool.name == 'write' || tool.name == 'apply_patch';
    final c = context.getInheritedWidgetOfExactType<AppScope>()?.notifier;
    final sid = c?.activeSessionId;

    Widget section(String label, String text, Color color) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: monoStyle(context, size: 10, color: colors.textFaint, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            SelectableText(text, style: monoStyle(context, size: 11, color: color, height: 1.38)),
          ],
        );

    Widget action(String tip, IconData icon, VoidCallback onPressed) => IconButton.outlined(
          tooltip: tip,
          iconSize: 15,
          visualDensity: VisualDensity.compact,
          color: colors.primary,
          onPressed: onPressed,
          icon: Icon(icon),
        );

    final sections = <Widget>[
      if (input.isNotEmpty) section('INPUT', _clip(input, 2000), colors.textMuted),
      if (tool.subCalls.isNotEmpty) section('SUB-STEPS', tool.subCalls.join('\n'), colors.textMuted),
      if (output.isNotEmpty) section('OUTPUT', _clip(output, 3500), colors.text),
      if (tool.isError && (tool.errorText ?? '').isNotEmpty) section('ERROR', tool.errorText!, colors.danger),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sections.isEmpty) Text('No output yet', style: monoStyle(context, size: 11, color: colors.textMuted)),
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) Divider(height: 14, color: colors.border),
          sections[i],
        ],
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            if (isEdit && filePath.isNotEmpty && onJumpDiff != null)
              action('Diff', LucideIcons.fileDiff, () {
                Navigator.of(context).pop();
                onJumpDiff!(filePath);
              }),
            if (tool.name == 'bash' && c != null && sid != null)
              action('Terminal', LucideIcons.squareTerminal, () {
                Navigator.of(context).pop();
                c.openAgentTerminal(sid);
              }),
            if (output.isNotEmpty) ...[
              action('Copy', LucideIcons.copy, () => copyWithToast(context, output, label: 'Output copied')),
              action('Fullscreen', LucideIcons.maximize2, () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => FullscreenCodePage(
                      code: output,
                      language: tool.name == 'bash' ? 'shell' : null,
                      title: title,
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ],
    );
  }
}