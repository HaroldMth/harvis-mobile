import 'menu.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide FormField;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/theme.dart';
import 'chat_style.dart';
import 'indicators.dart';
import 'tool_cards.dart';
import '../protocol/models.dart';
import '../state/controller.dart';
import '../state/tool_labels.dart';
import '../state/turn_presenter.dart';
import 'attachment_viewer.dart';
import 'rich_cards.dart';
import 'summary_sheet.dart';
import 'widgets.dart';

final _ansi = RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]');
String stripAnsi(String s) => s.replaceAll(_ansi, '').replaceAll('\r', '');

typedef JumpToDiff = Future<void> Function(String file);

/// Renders a single grouped [TimelineTurn] (`UserTurn`, `AssistantTurn`, or `SystemTurn`).
class TurnTile extends StatelessWidget {
  final TimelineTurn turn;
  final String? sessionId;
  final JumpToDiff? onJumpDiff;
  final ValueChanged<String>? onEditResend;

  const TurnTile({
    super.key,
    required this.turn,
    this.sessionId,
    this.onJumpDiff,
    this.onEditResend,
  });

  @override
  Widget build(BuildContext context) {
    final t = turn;
    if (t is UserTurn) {
      return RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: _UserBubble(
            message: t.message,
            onEditResend: onEditResend,
          ),
        ),
      );
    }
    if (t is AssistantTurn) {
      return RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _AssistantTurnView(
            turn: t,
            sessionId: sessionId,
            onJumpDiff: onJumpDiff,
          ),
        ),
      );
    }
    if (t is SystemTurn) {
      return RepaintBoundary(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _SystemTurnView(message: t.message, sessionId: sessionId),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _UserBubble extends StatelessWidget {
  final SessionMessage message;
  final ValueChanged<String>? onEditResend;

  const _UserBubble({required this.message, this.onEditResend});

  Future<void> _longPress(BuildContext context, Offset at) async {
    final c = AppScope.read(context);
    final text = message.text.trim();
    await showHarvMenuAt(context, at, builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (text.isNotEmpty)
            HarvMenuItem(
              icon: LucideIcons.copy, label: 'Copy text',
              onTap: () {
                Navigator.pop(ctx);
                copyWithToast(context, text, label: 'Copied');
              },
            ),
          if (onEditResend != null && text.isNotEmpty)
            HarvMenuItem(
              icon: LucideIcons.pencil, label: 'Edit and resend',
              onTap: () {
                Navigator.pop(ctx);
                onEditResend!(text);
              },
            ),
          if (message.id.isNotEmpty &&
              !message.id.startsWith('msg_local_') &&
              !message.id.startsWith('stream_'))
            HarvMenuItem(
              icon: LucideIcons.gitFork, label: 'Fork session from here',
              onTap: () async {
                Navigator.pop(ctx);
                await c.forkActive(before: message.id);
              },
            ),
          HarvMenuItem(
              icon: LucideIcons.undo2, label: 'Undo to here', color: context.colors.warning, note: 'Reverts this turn and its file changes',
            onTap: () async {
              Navigator.pop(ctx); if (await confirmDialog(context, title: 'Undo to here?', message: 'This reverts the turn and its file changes.', confirm: 'Undo', destructive: true) == true) await c.undoTo(message.id);
            },
          ),
        ],
      ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final images = message.files.where((f) => f.isImage && f.uri.startsWith('data:')).toList();
    final others = message.files.where((f) => !(f.isImage && f.uri.startsWith('data:'))).toList();
    final text = message.text.trim();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (d) => _longPress(context, d.globalPosition),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (others.isNotEmpty || images.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final img in images)
                    GestureDetector(
                      onTap: () {
                        final bytes = _decodeDataUrl(img.uri);
                        if (bytes != null) {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => InteractiveImageViewer(
                                bytes: bytes,
                                title: img.name ?? 'Attachment',
                              ),
                            ),
                          );
                        }
                      },
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160, maxHeight: 160),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: PinchableImage(dataUrl: img.uri, label: img.name),
                        ),
                      ),
                    ),
                  for (final f in others) _UserFileBadge(file: f),
                ],
              ),
            ),
          if (text.isNotEmpty || (images.isEmpty && others.isEmpty))
            Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox( widthFactor: 0.88, child: Align( alignment: Alignment.centerRight, child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: c.userBubble,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.userBubbleBorder),
                  ),
                  child: Text( message.text,
                    style: TextStyle(fontSize: 15, color: c.text, height: 1.45),
                  ),
                ),
              ),),
            ),
        ],
      ),
    );
  }
}

class _UserFileBadge extends StatelessWidget {
  final PromptFile file;
  const _UserFileBadge({required this.file});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = (file.name ?? file.uri.split('/').last).trim();
    final ext = name.contains('.') ? name.split('.').last.toUpperCase() : (file.isAudio ? 'AUDIO' : 'TXT');
    return Container(
      width: 112,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: c.border),
            ),
            child: Text(
              ext.length > 5 ? ext.substring(0, 5) : ext,
              style: monoStyle(context, size: 10, color: c.textMuted, weight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            name.isEmpty ? 'Attachment' : name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: c.textMuted, height: 1.25),
          ),
        ],
      ),
    );
  }
}

class _AssistantTurnView extends StatelessWidget {
  final AssistantTurn turn;
  final String? sessionId;
  final JumpToDiff? onJumpDiff;

  const _AssistantTurnView({
    required this.turn,
    this.sessionId,
    this.onJumpDiff,
  });

  String _copyText() {
    final raw = turn.fullText;
    if (raw.isEmpty) return '';
    return MarkdownBlock.stripAudioTagsForDisplay(raw);
  }

  Future<void> _longPress(BuildContext context, Offset at) async {
    final c = AppScope.read(context);
    final sid = sessionId ?? c.activeSessionId;
    final copyText = _copyText();
    final speakText = turn.speakText;

    await showHarvMenuAt(context, at, builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (turn.hasTrace)
            HarvMenuItem(
              icon: LucideIcons.list, label: 'View step summary',
              onTap: () {
                Navigator.pop(ctx);
                showTurnSummarySheet(context, turn, onJumpDiff: onJumpDiff);
              },
            ),
          if (copyText.isNotEmpty)
            HarvMenuItem(
              icon: LucideIcons.copy, label: 'Copy text',
              onTap: () {
                Navigator.pop(ctx);
                copyWithToast(context, copyText, label: 'Copied');
              },
            ),
          if (speakText.isNotEmpty)
            HarvMenuItem(
              icon: LucideIcons.play, label: 'Read aloud (TTS)',
              onTap: () async {
                Navigator.pop(ctx);
                final strictEleven = c.settings.ttsEngine == 'elevenlabs';
                final ok = await c.speakText(speakText, allowFallback: !strictEleven);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(c.services.lastTtsError ?? 'Speech playback failed.'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
            ),
          if (copyText.isNotEmpty)
            HarvMenuItem(
              icon: LucideIcons.share2, label: 'Share',
              onTap: () {
                Navigator.pop(ctx);
                c.services.shareText(copyText, subject: 'HARVIS export');
              },
            ),
          if (sid != null)
            HarvMenuItem(
              icon: LucideIcons.rotateCw, label: 'Regenerate response',
              onTap: () async {
                Navigator.pop(ctx);
                await c.regenerateAssistantMessage(sid, turn.primaryMessageId);
              },
            ),
          if (turn.primaryMessageId.isNotEmpty &&
              !turn.primaryMessageId.startsWith('msg_local_') &&
              !turn.primaryMessageId.startsWith('stream_'))
            HarvMenuItem(
              icon: LucideIcons.gitFork, label: 'Fork session from here',
              onTap: () async {
                Navigator.pop(ctx);
                await c.forkActive(before: turn.primaryMessageId);
              },
            ),
        ],
      ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctrl = AppScope.read(context);
    final sid = sessionId ?? ctrl.activeSessionId;
    final copyText = _copyText();
    final speakText = turn.speakText;
    final compact = ctrl.settings.chatDensity == 'compact';
    final showThoughts = ctrl.settings.showThoughts;
    final events = groupRepeatedToolEvents(turn.orderedEvents);

    Future<void> runWithConfirm(String title, String message, String prompt, String confirm) async {
      if (sid == null || turn.running) return;
      final ok = await confirmDialog(context, title: title, message: message, confirm: confirm);
      if (ok == true) await ctrl.sendPrompt(prompt, sessionId: sid);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPressStart: (d) => _longPress(context, d.globalPosition),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (turn.running)
            LiveTurnStatus(
              step: turn.traceHeadline,
              startedAtMs: turn.turnStartedAt,
            ),
          if (turn.toolSteps.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => showTurnSummarySheet(context, turn, onJumpDiff: onJumpDiff),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(LucideIcons.list, size: 14, color: c.textMuted),
                      const SizedBox(width: 7),
                      Text('${turn.toolSteps.length} steps', style: TextStyle(fontSize: 12.5, color: c.textMuted)),
                      const SizedBox(width: 6),
                      Icon(LucideIcons.chevronRight, size: 14, color: c.textFaint),
                    ],
                  ),
                ),
              ),
            ),
          if (turn.planItems.isNotEmpty)
            PlanChecklistCard(items: turn.planItems, running: turn.running),
          for (var i = 0; i < events.length; i++)
            ..._eventWidgets(
              context,
              events[i],
              live: turn.running && i == events.length - 1,
              showThoughts: showThoughts,
              compact: compact,
              onDetails: () => showTurnSummarySheet(context, turn, onJumpDiff: onJumpDiff),
              onOpenFile: onJumpDiff == null ? null : (p) => onJumpDiff!(p),
              onRetry: sid == null || turn.running
                  ? null
                  : (s) => runWithConfirm(
                        'Retry this step?',
                        'HARVIS will run "${s.label}" again.',
                        'Retry the step that failed: ${s.summary}',
                        'Retry',
                      ),
              onRerun: (s) => runWithConfirm(
                'Run this command again?',
                'HARVIS will run: ${s.command ?? s.label}',
                'Run this command again: ${s.command ?? s.summary}',
                'Run again',
              ),
              onRunAction: (a) => runWithConfirm(
                'Run "$a"?',
                'HARVIS will send this command to your desktop.',
                a,
                'Run',
              ),
            ),
          if (turn.textBlocks.isEmpty && turn.running && events.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: _StreamingTail(),
            ),
          for (final att in turn.attachments)
            AttachmentCard(record: att, client: ctrl.companion),
          for (final err in turn.errors)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: c.dangerSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.border),
              ),
              child: Text(err, style: monoStyle(context, size: 12, color: c.danger, height: 1.4)),
            ),
          if (turn.running && !turn.toolSteps.any((t) => t.isRunning) && (turn.textBlocks.isNotEmpty || turn.toolSteps.isNotEmpty))
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: _StreamingTail(),
            ),
          if (!turn.running &&
              (copyText.isNotEmpty ||
                  turn.hasTrace ||
                  turn.attachments.isNotEmpty ||
                  turn.errors.isNotEmpty))
            ValueListenableBuilder<bool>(
              valueListenable: ctrl.services.isSpeaking,
              builder: (_, speaking, __) => TurnFooterBar(
                turn: turn,
                speaking: speaking,
                onCopy: copyText.isEmpty ? null : () => copyWithToast(context, copyText, label: 'Copied'),
                onShare: copyText.isEmpty
                    ? null
                    : () => ctrl.services.shareText(copyText, subject: 'HARVIS reply'),
                onToggleSpeak: () async {
                  final toSpeak = speakText.isNotEmpty ? speakText : copyText;
                  if (speaking) {
                    ctrl.services.stopSpeaking();
                  } else if (toSpeak.isNotEmpty) {
                    final strictEleven = ctrl.settings.ttsEngine == 'elevenlabs';
                    final ok = await ctrl.speakText(toSpeak, allowFallback: !strictEleven);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ctrl.services.lastTtsError ?? 'Speech playback failed.'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                onRegenerate: sid == null
                    ? null
                    : () => ctrl.regenerateAssistantMessage(sid, turn.primaryMessageId),
                onOpenSummary: turn.hasTrace
                    ? () => showTurnSummarySheet(context, turn, onJumpDiff: onJumpDiff)
                    : null,
                onFork: (!turn.primaryMessageId.startsWith('msg_local_') &&
                        !turn.primaryMessageId.startsWith('stream_'))
                    ? () => ctrl.forkActive(before: turn.primaryMessageId)
                    : null,
                onRevertFiles: sid == null || turn.messageIds.isEmpty
                    ? null
                    : () async {
                        final ok = await confirmDialog(
                          context,
                          title: 'Revert file changes?',
                          message: 'This asks the desktop to revert the messages and file changes from this reply.',
                          confirm: 'Revert',
                          destructive: true,
                        );
                        if (ok == true) await ctrl.revertReplyChanges(sid, turn.messageIds.first);
                      },
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _eventWidgets(
    BuildContext context,
    Object event, {
    required bool live,
    required bool showThoughts,
    required bool compact,
    required VoidCallback onDetails,
    required ValueChanged<String>? onOpenFile,
    required ValueChanged<ToolStepItem>? onRetry,
    required ValueChanged<ToolStepItem>? onRerun,
    required ValueChanged<String>? onRunAction,
  }) {
    if (event is ThoughtEvent) {
      if (!showThoughts) return const [];
      return [Padding(padding: const EdgeInsets.only(bottom: 4), child: ThoughtEventRow(text: event.text, live: live))];
    }
    if (event is MessageEvent) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: MarkdownBlock(event.text),
        ),
      ];
    }
    if (event is ToolTurnEvent) {
      return [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: ToolStepCard(
            key: ValueKey(event.step.id),
            step: event.step,
            compact: compact,
            onDetails: onDetails,
            onRetry: onRetry,
            onRerun: event.step.category == ToolCategory.shell ? onRerun : null,
            onOpenFile: onOpenFile,
            onRunAction: onRunAction,
          ),
        ),
      ];
    }
    if (event is ToolCallGroup) {
      return [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: RepeatedToolCard(
            group: event,
            compact: compact,
            onDetails: onDetails,
            onRetry: onRetry,
            onRerun: onRerun,
            onOpenFile: onOpenFile,
            onRunAction: onRunAction,
          ),
        ),
      ];
    }
    return const [];
  }
}

class _SystemTurnView extends StatelessWidget {
  final SessionMessage message;
  final String? sessionId;
  const _SystemTurnView({required this.message, this.sessionId});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    switch (message.type) {
      case 'shell':
        return _ShellMessage(message: message, sessionId: sessionId);
      case 'compaction':
        return _MetaChip(icon: LucideIcons.minimize2, label: 'Context compacted · ${message.summary ?? message.compactionStatus ?? ''}', lines: 4);
      case 'idle':
        if (message.outcome == null || message.outcome == 'succeeded') {
          return const SizedBox.shrink();
        }
        return _OutcomeBanner(message: message);
      case 'agent-switched':
        return _MetaChip(icon: LucideIcons.bot, label: 'Agent → ${message.agent ?? message.text}');
      case 'model-switched':
        return _MetaChip(icon: LucideIcons.brain, label: 'Model → ${message.model?.ref ?? message.text}');
      case 'location-switched':
        return _MetaChip(icon: LucideIcons.folderCog, label: 'Workspace → ${message.text}');
      default:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Text(
            message.text.isNotEmpty ? message.text : '[${message.type}]',
            style: TextStyle(fontSize: 12.5, color: c.textMuted, height: 1.35),
          ),
        );
    }
  }
}

class _StreamingTail extends StatelessWidget {
  const _StreamingTail();
  @override
  Widget build(BuildContext context) => const Align(alignment: Alignment.centerLeft, child: TraceSpinner());
}

class _OutcomeBanner extends StatelessWidget {
  final SessionMessage message;
  const _OutcomeBanner({required this.message});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final failed = message.outcome == 'failed' || message.outcome == 'error';
    final col = failed ? c.danger : c.warning;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(failed ? LucideIcons.circleAlert : LucideIcons.info, size: 17, color: col),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message.errorText ?? message.summary ?? 'Turn ended: ${message.outcome}',
              style: TextStyle(fontSize: 12.5, color: c.text, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final int lines;
  const _MetaChip({required this.icon, required this.label, this.lines = 1});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 17, color: c.textMuted),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: lines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

Uint8List? _decodeDataUrl(String uri) {
  final i = uri.indexOf(',');
  if (i < 0) return null;
  return decodeDataUrlCached(uri);
}

class _ShellMessage extends StatefulWidget {
  final SessionMessage message;
  final String? sessionId;
  const _ShellMessage({required this.message, this.sessionId});
  @override
  State<_ShellMessage> createState() => _ShellMessageState();
}

class _ShellMessageState extends State<_ShellMessage> {
  bool _wrap = false;
  String? _rawFor;
  String _outMemo = '';

  @override
  Widget build(BuildContext context) {
    final c = AppScope.read(context);
    final colors = context.colors;
    final raw = widget.message.shellOutput ?? '';
    if (!identical(raw, _rawFor)) {
      _rawFor = raw;
      _outMemo = stripAnsi(raw);
    }
    final out = _outMemo;
    final shown = out.length > 20000 ? out.substring(out.length - 20000) : out;
    final running = widget.message.shellStatus == 'running';
    final sid = widget.sessionId ?? c.activeSessionId;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: colors.codeBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
            child: Row(
              children: [
                Icon(LucideIcons.terminal, size: 17, color: colors.textMuted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '\$ ${widget.message.shellCommand ?? ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(context, size: 12, color: colors.text, weight: FontWeight.w600),
                  ),
                ),
                if (running)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Stop',
                    iconSize: 19,
                    onPressed: c.interruptActive,
                    icon: Icon(LucideIcons.square, color: colors.danger),
                  ),
              ],
            ),
          ),
          if (out.trim().isNotEmpty) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView( reverse: true, padding: const EdgeInsets.all(10), child: _wrap
                    ? SelectableText(shown, style: monoStyle(context, size: 11.5, color: colors.textMuted, height: 1.4))
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SelectableText(shown, style: monoStyle(context, size: 11.5, color: colors.textMuted, height: 1.4)),
                      ),
              ),
            ),
            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: colors.border))),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _wrap ? 'Horizontal scroll' : 'Wrap lines',
                    iconSize: 16,
                    onPressed: () => setState(() => _wrap = !_wrap),
                    icon: Icon(_wrap ? LucideIcons.wrapText : LucideIcons.moveHorizontal, color: _wrap ? colors.primary : colors.textMuted),
                  ),
                  if (sid != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Watch in Terminal',
                      iconSize: 16,
                      onPressed: () => c.openAgentTerminal(sid),
                      icon: Icon(LucideIcons.squareTerminal, color: colors.textMuted),
                    ),
                  const Spacer(),
                  if (!running)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Fullscreen',
                      iconSize: 17,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => FullscreenCodePage(
                            code: '\$ ${widget.message.shellCommand ?? ''}\n$out',
                            language: 'shell',
                            title: 'Shell',
                          ),
                        ),
                      ),
                      icon: Icon(LucideIcons.maximize2, color: colors.textMuted),
                    ),
                ],
              ),
            ),
          ],
          if (widget.message.shellExit != null && widget.message.shellExit != 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text('exit ${widget.message.shellExit}', style: monoStyle(context, size: 11, color: colors.danger)),
            ),
        ],
      ),
    );
  }
}

/// Approval card with a ticking countdown and a detail sheet.
class PermissionCard extends StatefulWidget {
  final PermissionRequest request;
  final String? resolvedLabel;
  const PermissionCard({super.key, required this.request, this.resolvedLabel});
  @override
  State<PermissionCard> createState() => _PermissionCardState();
}

class _PermissionCardState extends State<PermissionCard> {
  Timer? _timer;
  late int _deadline;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final exp = widget.request.expiresAt;
    _deadline = exp == null
        ? DateTime.now().add(const Duration(seconds: 120)).millisecondsSinceEpoch
        : (exp < 100000000000 ? exp * 1000 : exp);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  int get _remaining => ((_deadline - DateTime.now().millisecondsSinceEpoch) / 1000).ceil().clamp(0, 3600);

  Future<void> _reply(String decision, {String? message}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).replyPermission(widget.request, decision, message: message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _details() async {
    final req = widget.request;
    final colors = context.colors;
    await showAppSheet<void>(
      context,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader('Permission details', subtitle: '${req.action} · risk ${req.riskLevel}'),
            Panel(
              child: SelectableText(
                const JsonEncoder.withIndent('  ').convert({
                  'id': req.id,
                  'sessionID': req.sessionID,
                  'action': req.action,
                  'resources': req.resources,
                  'save': req.save,
                  'message': req.message,
                  'metadata': req.metadata,
                }),
                style: monoStyle(context, size: 11.5, height: 1.45),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Use Always to save this permission rule on the desktop.',
              style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final req = widget.request;
    final riskHigh = req.riskLevel == 'high';
    final col = riskHigh ? colors.danger : (req.riskLevel == 'medium' ? colors.warning : colors.textMuted);
    final rem = _remaining;
    final expired = rem <= 0;
    final off = _busy || expired;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.textFaint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.shieldAlert, size: 17, color: col),
              const SizedBox(width: 8),
              Expanded(child: Text('${req.action} permission', style: TextStyle(fontSize: 15, color: colors.text))),
              Pill(label: req.riskLevel.toUpperCase(), color: col),
              const SizedBox(width: 8),
              Text(
                expired ? 'expired' : '${rem ~/ 60}:${(rem % 60).toString().padLeft(2, '0')}',
                style: monoStyle(context, size: 12, color: expired ? colors.danger : colors.textMuted),
              ),
            ],
          ),
          // Show exactly what will run or change, from the request metadata.
          Builder(builder: (context) {
            final meta = req.metadata;
            final cmd = '${meta['command'] ?? meta['cmd'] ?? ''}'.trim();
            final patch = '${meta['patch'] ?? meta['diff'] ?? ''}'.trim();
            final path = '${meta['filePath'] ?? meta['file_path'] ?? meta['path'] ?? ''}'.trim();
            final changes = patch.split('\n');
            final added = changes.where((l) => l.startsWith('+') && !l.startsWith('+++')).length;
            final removed = changes.where((l) => l.startsWith('-') && !l.startsWith('---')).length;
            if (cmd.isEmpty && patch.isEmpty && path.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 3, bottom: 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (cmd.isNotEmpty)
                    Text('Will run: $cmd', maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: colors.text)),
                  if (path.isNotEmpty)
                    Text('Will change: $path${patch.isNotEmpty ? ' (+$added −$removed)' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 11.5, color: colors.text)),
                ],
              ),
            );
          }),
          Row(
            children: [
              _AskButton(label: 'Reject', icon: LucideIcons.x, onPressed: off ? null : () => _reply('reject')),
              const SizedBox(width: 8),
              _AskButton(label: 'Always', icon: LucideIcons.shieldCheck, onPressed: off ? null : () => _reply('always')),
              const SizedBox(width: 8),
              _AskButton(label: 'Allow once', icon: LucideIcons.check, primary: true, onPressed: off ? null : () => _reply('once')),
            ],
          ),
          const SizedBox(height: 4),
          for (final r in req.resources.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(r, maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12, color: colors.text)),
            ),
          if (req.resources.length > 4)
            Text('+${req.resources.length - 4} more resources', style: TextStyle(fontSize: 12, color: colors.textMuted)),
          if (req.message != null && req.message!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(req.message!, style: TextStyle(fontSize: 13, color: colors.textMuted, height: 1.35)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: colors.textMuted, padding: EdgeInsets.zero),
              onPressed: _details,
              icon: const Icon(LucideIcons.info, size: 15),
              label: const Text('Details', style: TextStyle(fontSize: 13)),
            ),
          ),
          if (expired)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('This request timed out.', style: TextStyle(fontSize: 12, color: colors.textMuted)),
            ),
        ],
      ),
    );
  }
}

/// Equal-width button for the approval card.
class _AskButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  const _AskButton({required this.label, required this.icon, required this.onPressed, this.primary = false});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          backgroundColor: primary ? c.primary : c.surfaceRaised,
          foregroundColor: primary ? c.onPrimary : c.text,
          disabledBackgroundColor: c.surfaceRaised,
          disabledForegroundColor: c.textFaint,
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 15), const SizedBox(width: 6), Text(label, style: const TextStyle(fontSize: 13))]),
        ),
      ),
    );
  }
}

/// Interactive Claude-style question card built from a [FormInfo].
class FormCard extends StatefulWidget {
  final FormInfo form;
  const FormCard({super.key, required this.form});
  @override
  State<FormCard> createState() => _FormCardState();
}

class _FormCardState extends State<FormCard> {
  final Map<String, dynamic> _answers = {};
  final Map<String, TextEditingController> _custom = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final f in widget.form.fields) {
      if (f.isMulti) {
        _answers[f.key] = List<String>.from(f.defaultValues);
      } else if (f.defaultValue != null) {
        _answers[f.key] = f.defaultValue!;
      }
      if (f.custom || f.options.isEmpty) _custom[f.key] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final c in _custom.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _valid {
    for (final f in widget.form.fields) {
      if (f.hidden || !f.required) continue;
      final v = _answers[f.key];
      final txt = _custom[f.key]?.text.trim() ?? '';
      if (f.isMulti) {
        if ((v is List && v.isEmpty) && txt.isEmpty) return false;
      } else {
        if ((v == null || '$v'.trim().isEmpty) && txt.isEmpty) return false;
      }
    }
    return true;
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    final answer = <String, dynamic>{};
    for (final f in widget.form.fields) {
      if (f.hidden) continue;
      final txt = _custom[f.key]?.text.trim() ?? '';
      final v = _answers[f.key];
      if (f.isMulti) {
        final list = <String>[...(v is List ? v.map((e) => '$e') : const <String>[])];
        if (txt.isNotEmpty) list.add(txt);
        if (list.isNotEmpty || f.required) answer[f.key] = list;
      } else {
        final val = txt.isNotEmpty ? txt : (v == null ? '' : '$v');
        if (val.isNotEmpty || f.required) answer[f.key] = val;
      }
    }
    try {
      await AppScope.read(context).replyForm(widget.form.id, answer);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).cancelForm(widget.form.id, message: 'Cancelled from mobile');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final form = widget.form;
    final visibleFields = form.fields.where((f) => !f.hidden).toList();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.textFaint),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.messageCircleQuestion, size: 17, color: colors.textMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  form.title.isEmpty ? 'Question${visibleFields.length > 1 ? 's' : ''} from agent' : form.title,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: colors.textMuted),
                ),
              ),
              if (visibleFields.isNotEmpty)
                Pill(label: '${visibleFields.length}q', color: colors.primary),
            ],
          ),
          const SizedBox(height: 8),
          for (final f in visibleFields) _field(context, f),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton(
                onPressed: _busy ? null : _cancel,
                child: Text('Cancel', style: TextStyle(color: colors.textMuted)),
              ),
              FilledButton(
                onPressed: _busy || !_valid ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                ),
                child: _busy
                    ? SizedBox(width: 14, height: 14, child: HarvSpinner(color: colors.onPrimary))
                    : const Text('Send answer'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(BuildContext context, FormField f) {
    final colors = context.colors;
    final customCtrl = _custom[f.key];
    final sel = _answers[f.key];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  f.title.isEmpty ? f.key : f.title,
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: colors.text, height: 1.3),
                ),
              ),
              if (f.required)
                Text('required', style: TextStyle(fontSize: 11, color: colors.warning, fontWeight: FontWeight.w600)),
            ],
          ),
          if (f.description != null && f.description!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(f.description!, style: TextStyle(fontSize: 12.5, color: colors.textMuted, height: 1.35)),
            ),
          if (f.options.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (var i = 0; i < f.options.length; i++) ...[
              _optionTile(context, f, f.options[i], sel),
              if (i < f.options.length - 1) Divider(height: 1, color: colors.border),
            ],
          ],
          if (f.custom || f.options.isEmpty) ...[
            const SizedBox(height: 8),
            TextField(
              controller: customCtrl,
              onChanged: (_) => setState(() { if (!f.isMulti) _answers[f.key] = null; }),
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: f.placeholder ?? (f.options.isEmpty ? 'Type your answer…' : 'Or type a custom answer…'),
                isDense: true,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _optionTile(BuildContext context, FormField f, FormOption o, dynamic sel) {
    final colors = context.colors;
    final selected = f.isMulti ? (sel is List && sel.contains(o.value)) : sel == o.value;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        setState(() {
          if (!f.isMulti) _custom[f.key]?.clear();
          if (f.isMulti) {
            final list = List<String>.from(_answers[f.key] as List? ?? const []);
            if (selected) {
              list.remove(o.value);
            } else {
              list.add(o.value);
            }
            _answers[f.key] = list;
          } else {
            _answers[f.key] = o.value;
          }
        });
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 11),
        child: Row(
          children: [
            Icon(
              f.isMulti
                  ? (selected ? LucideIcons.squareCheck : LucideIcons.square)
                  : (selected ? LucideIcons.circleDot : LucideIcons.circle),
              size: 19,
              color: selected ? colors.primary : colors.textMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: colors.text)),
                  if (o.description != null && o.description!.isNotEmpty)
                    Text(o.description!, style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}