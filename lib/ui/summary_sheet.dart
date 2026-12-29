import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../state/controller.dart';
import '../state/turn_presenter.dart';
import 'widgets.dart';

final RegExp _ansiEscapes = RegExp(r'\x1B\[[0-9;?]*[A-Za-z]');

String _cleanOutput(String raw) => raw.replaceAll(_ansiEscapes, '').replaceAll('\r', '').trim();

/// Claude-style "Summary" modal displaying the chronological reasoning and tool
/// execution timeline for a single [AssistantTurn].
Future<void> showTurnSummarySheet(
  BuildContext context,
  AssistantTurn turn, {
  Future<void> Function(String file)? onJumpDiff,
}) {
  final colors = context.colors;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: colors.surface,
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

  const _TurnSummaryBody({
    required this.turn,
    required this.scroll,
    this.onJumpDiff,
  });

  @override
  State<_TurnSummaryBody> createState() => _TurnSummaryBodyState();
}

class _TurnSummaryBodyState extends State<_TurnSummaryBody> {
  final Set<String> _expandedTools = <String>{};

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final turn = widget.turn;
    final entries = <_SummaryNode>[
      for (var i = 0; i < turn.reasoningSteps.length; i++)
        _SummaryNode.reasoning(
          id: 'r_$i',
          text: turn.reasoningSteps[i],
          index: i + 1,
        ),
      for (final tool in turn.toolSteps) _SummaryNode.tool(tool),
    ];

    final metaParts = <String>[
      if (turn.agent != null && turn.agent!.isNotEmpty) turn.agent!,
      if (turn.model != null && turn.model!.id.isNotEmpty) turn.model!.id,
      if (turn.turnStartedAt != null && turn.completedAt != null && turn.completedAt! > turn.turnStartedAt!)
        formatDuration(Duration(milliseconds: turn.completedAt! - turn.turnStartedAt!)),
      if (turn.toolSteps.isNotEmpty)
        '${turn.toolSteps.length} step${turn.toolSteps.length == 1 ? '' : 's'}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: colors.borderStrong,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Material(
                color: colors.surfaceRaised,
                shape: CircleBorder(side: BorderSide(color: colors.border)),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.of(context).pop(),
                  child: SizedBox(
                    width: 38,
                    height: 38,
                    child: Icon(Icons.close_rounded, size: 19, color: colors.text),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Summary',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.text,
                      ),
                    ),
                    if (metaParts.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          metaParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: monoStyle(context, size: 11, color: colors.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 38),
            ],
          ),
        ),
        Divider(height: 1, color: colors.border),
        Expanded(
          child: entries.isEmpty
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
                  itemCount: entries.length,
                  itemBuilder: (ctx, i) {
                    final node = entries[i];
                    final isLast = i == entries.length - 1;
                    return _TimelineRow(
                      node: node,
                      isLast: isLast,
                      expanded: node.tool != null && _expandedTools.contains(node.tool!.id),
                      onToggle: node.tool == null
                          ? null
                          : () {
                              setState(() {
                                final id = node.tool!.id;
                                if (!_expandedTools.add(id)) {
                                  _expandedTools.remove(id);
                                }
                              });
                            },
                      onJumpDiff: widget.onJumpDiff,
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _SummaryNode {
  final String? reasoningText;
  final int? reasoningIndex;
  final ToolStepItem? tool;

  const _SummaryNode._({this.reasoningText, this.reasoningIndex, this.tool});

  factory _SummaryNode.reasoning({required String id, required String text, required int index}) =>
      _SummaryNode._(reasoningText: text, reasoningIndex: index);

  factory _SummaryNode.tool(ToolStepItem tool) => _SummaryNode._(tool: tool);
}

class _TimelineRow extends StatelessWidget {
  final _SummaryNode node;
  final bool isLast;
  final bool expanded;
  final VoidCallback? onToggle;
  final Future<void> Function(String file)? onJumpDiff;

  const _TimelineRow({
    required this.node,
    required this.isLast,
    required this.expanded,
    this.onToggle,
    this.onJumpDiff,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tool = node.tool;
    final iconData = tool == null ? Icons.access_time_rounded : _toolIcon(tool.name);
    final dotColor = tool == null
        ? colors.textMuted
        : tool.isError
            ? colors.danger
            : tool.isRunning
                ? colors.warning
                : colors.primary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                const SizedBox(height: 2),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: colors.surfaceRaised,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: tool?.isError == true ? colors.danger : colors.borderStrong,
                    ),
                  ),
                  child: tool?.isRunning == true
                      ? Padding(
                          padding: const EdgeInsets.all(5),
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: colors.warning,
                          ),
                        )
                      : Icon(iconData, size: 13, color: dotColor),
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
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 4 : 18),
              child: tool == null
                  ? _ReasoningNodeBody(
                      text: node.reasoningText ?? '',
                      index: node.reasoningIndex ?? 1,
                    )
                  : _ToolNodeBody(
                      tool: tool,
                      expanded: expanded,
                      onToggle: onToggle,
                      onJumpDiff: onJumpDiff,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  static IconData _toolIcon(String name) {
    switch (name) {
      case 'bash':
        return Icons.terminal_rounded;
      case 'edit':
      case 'write':
      case 'apply_patch':
        return Icons.edit_outlined;
      case 'read':
      case 'grep':
      case 'glob':
        return Icons.search_rounded;
      case 'webfetch':
      case 'websearch':
        return Icons.public_rounded;
      case 'task':
        return Icons.account_tree_outlined;
      default:
        return Icons.build_outlined;
    }
  }
}

class _ReasoningNodeBody extends StatelessWidget {
  final String text;
  final int index;
  const _ReasoningNodeBody({required this.text, required this.index});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Thought${index > 1 ? ' #$index' : ''}',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: 5),
        SelectableText(
          text,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: colors.text,
          ),
        ),
      ],
    );
  }
}

class _ToolNodeBody extends StatelessWidget {
  final ToolStepItem tool;
  final bool expanded;
  final VoidCallback? onToggle;
  final Future<void> Function(String file)? onJumpDiff;

  const _ToolNodeBody({
    required this.tool,
    required this.expanded,
    this.onToggle,
    this.onJumpDiff,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cleanOut = _cleanOutput(tool.outputText);
    final prettyIn = tool.input.isEmpty
        ? ''
        : const JsonEncoder.withIndent('  ').convert(tool.input);
    final filePath = '${tool.input['filePath'] ?? tool.input['path'] ?? ''}';
    final isEdit = tool.name == 'edit' || tool.name == 'write' || tool.name == 'apply_patch';
    final c = context.getInheritedWidgetOfExactType<AppScope>()?.notifier;
    final sid = c?.activeSessionId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tool.summary.isNotEmpty ? tool.summary : tool.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: tool.isError ? colors.danger : colors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${tool.name} · ${tool.status}',
                        style: monoStyle(context, size: 11, color: colors.textFaint),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                  color: colors.textMuted,
                ),
              ],
            ),
          ),
        ),
        if (tool.subCalls.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final sub in tool.subCalls)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          Icon(Icons.subdirectory_arrow_right_rounded, size: 13, color: colors.textFaint),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(context, size: 11.5, color: colors.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (tool.imageDataUrl != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PinchableImage(dataUrl: tool.imageDataUrl, label: tool.name),
          ),
        if (expanded) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.codeBackground,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (prettyIn.isNotEmpty) ...[
                  Text('INPUT', style: monoStyle(context, size: 10, color: colors.textFaint, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  SelectableText(
                    prettyIn.length > 2000 ? '${prettyIn.substring(0, 2000)}\n…' : prettyIn,
                    style: monoStyle(context, size: 11, color: colors.textMuted, height: 1.35),
                  ),
                ],
                if (cleanOut.isNotEmpty) ...[
                  if (prettyIn.isNotEmpty) Divider(height: 14, color: colors.border),
                  Text('OUTPUT', style: monoStyle(context, size: 10, color: colors.textFaint, weight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  SelectableText(
                    cleanOut.length > 3500 ? '${cleanOut.substring(0, 3500)}\n…' : cleanOut,
                    style: monoStyle(context, size: 11, color: colors.text, height: 1.38),
                  ),
                ],
                if (tool.isError && (tool.errorText ?? '').isNotEmpty) ...[
                  if (prettyIn.isNotEmpty || cleanOut.isNotEmpty) Divider(height: 14, color: colors.border),
                  Text(
                    tool.errorText!,
                    style: monoStyle(context, size: 11.5, color: colors.danger, height: 1.35),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (isEdit && filePath.isNotEmpty && onJumpDiff != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onJumpDiff!(filePath);
                        },
                        icon: const Icon(Icons.difference_outlined, size: 15),
                        label: const Text('Diff', style: TextStyle(fontSize: 12)),
                      ),
                    if (tool.name == 'bash' && sid != null && c != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () {
                          Navigator.of(context).pop();
                          c.openAgentTerminal(sid);
                        },
                        icon: const Icon(Icons.terminal_rounded, size: 15),
                        label: const Text('Terminal', style: TextStyle(fontSize: 12)),
                      ),
                    if (cleanOut.isNotEmpty)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () => copyWithToast(context, cleanOut, label: 'Output copied'),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: const Text('Copy', style: TextStyle(fontSize: 12)),
                      ),
                    if (cleanOut.length > 200)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 32),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => FullscreenCodePage(
                                code: cleanOut,
                                language: tool.name == 'bash' ? 'shell' : null,
                                title: tool.summary.isNotEmpty ? tool.summary : tool.name,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.open_in_full_rounded, size: 15),
                        label: const Text('Fullscreen', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
