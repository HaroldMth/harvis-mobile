import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'indicators.dart';
import '../state/turn_presenter.dart';

/// Collapsed reasoning & tool steps header shown above assistant prose.
/// Tapping opens the full Claude-style Summary modal ([onOpenSummary]).
class TurnStepsHeader extends StatelessWidget {
  final AssistantTurn turn;
  final VoidCallback onOpenSummary;

  const TurnStepsHeader({
    super.key,
    required this.turn,
    required this.onOpenSummary,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final hasErrors = turn.errors.isNotEmpty;
    final toolCount = turn.toolSteps.length;
    final reasonCount = turn.reasoningSteps.length;

    final String label;
    if (turn.running) {
      label = turn.traceHeadline;
    } else if (reasonCount > 0 && toolCount > 0) {
      label = '${turn.traceHeadline} · $toolCount step${toolCount == 1 ? '' : 's'}';
    } else if (toolCount > 0) {
      label = '$toolCount step${toolCount == 1 ? '' : 's'}';
    } else {
      label = turn.traceHeadline;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpenSummary,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Row(
            children: [
              if (turn.running)
                SizedBox(
                  width: 15,
                  height: 15,
                  child: HarvSpinner(color: colors.primary),
                )
              else
                ToolIcon(turn.toolSteps.isNotEmpty ? turn.toolSteps.last.name : 'thought', color: hasErrors ? colors.danger : colors.textMuted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: hasErrors ? colors.danger : colors.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 17,
                color: hasErrors ? colors.danger : colors.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Single clean action bar rendered ONCE at the bottom of a completed [AssistantTurn].
class TurnFooterBar extends StatelessWidget {
  final AssistantTurn turn;
  final bool speaking;
  final VoidCallback? onCopy;
  final VoidCallback? onShare;
  final VoidCallback? onToggleSpeak;
  final VoidCallback? onRegenerate;
  final VoidCallback? onOpenSummary;
  final VoidCallback? onFork;
  final VoidCallback? onUndo;

  const TurnFooterBar({
    super.key,
    required this.turn,
    this.speaking = false,
    this.onCopy,
    this.onShare,
    this.onToggleSpeak,
    this.onRegenerate,
    this.onOpenSummary,
    this.onFork,
    this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 2,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (onCopy != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              iconSize: 17,
              tooltip: 'Copy',
              onPressed: onCopy,
              icon: Icon(Icons.copy_rounded, color: colors.textMuted),
            ),
          if (onShare != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              iconSize: 17,
              tooltip: 'Share',
              onPressed: onShare,
              icon: Icon(Icons.ios_share_rounded, color: colors.textMuted),
            ),
          if (onToggleSpeak != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              iconSize: 18,
              tooltip: speaking ? 'Stop speaking' : 'Read aloud',
              onPressed: onToggleSpeak,
              icon: Icon(
                speaking ? Icons.stop_rounded : Icons.volume_up_outlined,
                color: speaking ? colors.primary : colors.textMuted,
              ),
            ),
          if (onRegenerate != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              iconSize: 17,
              tooltip: 'Regenerate',
              onPressed: onRegenerate,
              icon: Icon(Icons.refresh_rounded, color: colors.textMuted),
            ),
          if (onFork != null || onUndo != null)
            PopupMenuButton<String>(
              tooltip: 'More actions',
              padding: EdgeInsets.zero, style: IconButton.styleFrom(visualDensity: VisualDensity.compact, minimumSize: const Size(34, 34)), icon: Icon(Icons.more_horiz_rounded, size: 18, color: colors.textMuted),
              onSelected: (value) {
                if (value == 'fork') onFork?.call();
                if (value == 'undo') onUndo?.call();
                if (value == 'summary') onOpenSummary?.call();
              },
              itemBuilder: (_) => [
                if (onOpenSummary != null && turn.hasTrace)
                  const PopupMenuItem(value: 'summary', child: Text('View step summary')),
                if (onFork != null)
                  const PopupMenuItem(value: 'fork', child: Text('Fork from here')),
                if (onUndo != null)
                  const PopupMenuItem(value: 'undo', child: Text('Undo from here')),
              ],
            ),
        ],
      ),
    );
  }
}
