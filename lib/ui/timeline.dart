import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide FormField;
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../protocol/models.dart';
import '../state/controller.dart';
import 'widgets.dart';

final _ansi = RegExp(r'\x1B\[[0-?]*[ -/]*[@-~]');
String stripAnsi(String s) => s.replaceAll(_ansi, '').replaceAll('\r', '');

typedef JumpToDiff = void Function(String file);

class MessageTile extends StatelessWidget {
  final SessionMessage message;
  final bool isLast;
  final bool running;
  final int? turnStartedAt;
  final JumpToDiff? onJumpDiff;
  final String? sessionId;
  final ValueChanged<String>? onEditResend;
  const MessageTile({
    super.key,
    required this.message,
    this.isLast = false,
    this.running = false,
    this.turnStartedAt,
    this.onJumpDiff,
    this.sessionId,
    this.onEditResend,
  });

  String _rawSpeakText() {
    if (message.type == 'assistant') {
      final text = message.content.where((p) => p.type == 'text').map((p) => p.text).join('\n');
      return text.trim().isEmpty ? message.plainText : text;
    }
    if (message.type == 'shell') return '\$ ${message.shellCommand ?? ''}\n${message.shellOutput ?? ''}';
    return message.text;
  }

  String _copyText() {
    final raw = _rawSpeakText();
    if (message.type == 'assistant') {
      return MarkdownBlock.stripAudioTagsForDisplay(raw);
    }
    return raw;
  }

  Future<void> _longPress(BuildContext context) async {
    final c = AppScope.read(context);
    final text = _copyText();
    final speakText = _rawSpeakText();
    final hasText = text.trim().isNotEmpty;
    final canSpeak = speakText.trim().isNotEmpty;
    await showAppSheet<void>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetHeader(message.type == 'user' ? 'Your message' : (message.type == 'assistant' ? 'Assistant reply' : message.type)),
          if (hasText)
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy text'),
              onTap: () {
                Navigator.pop(ctx);
                copyWithToast(context, text, label: 'Copied');
              },
            ),
          if (message.type == 'user' && onEditResend != null && hasText)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit and resend'),
              onTap: () {
                Navigator.pop(ctx);
                onEditResend!(text);
              },
            ),
          if (canSpeak)
            ListTile(
              leading: const Icon(Icons.volume_up_rounded),
              title: const Text('Read aloud (TTS)'),
              onTap: () {
                Navigator.pop(ctx);
                c.speakText(speakText);
              },
            ),
          if (hasText)
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('Share'),
              onTap: () {
                Navigator.pop(ctx);
                c.services.shareText(text, subject: 'HARVIS export');
              },
            ),
          if (message.type == 'assistant' && sessionId != null)
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('Regenerate response'),
              onTap: () async {
                Navigator.pop(ctx);
                await c.regenerateAssistantMessage(sessionId!, message.id);
              },
            ),
          if (message.id.isNotEmpty && !message.id.startsWith('msg_local_') && !message.id.startsWith('stream_'))
            ListTile(
              leading: const Icon(Icons.fork_right_rounded),
              title: const Text('Fork session from here'),
              onTap: () async {
                Navigator.pop(ctx);
                await c.forkActive(before: message.id);
              },
            ),
          if (message.type == 'user')
            ListTile(
              leading: Icon(Icons.undo_rounded, color: context.colors.warning),
              title: const Text('Undo to here'),
              subtitle: const Text('Reverts this turn and its file changes'),
              onTap: () async {
                Navigator.pop(ctx);
                await c.undoTo(message.id);
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctrl = AppScope.read(context);
    final sid = sessionId ?? ctrl.activeSessionId;
    final isStreaming = isLast && running;
    final copyText = _copyText();
    final speakText = _rawSpeakText();
    Widget body;
    switch (message.type) {
      case 'user':
        body = _UserBubble(message: message);
        break;
      case 'assistant':
        body = _AssistantBody(
          message: message,
          running: isStreaming,
          turnStartedAt: turnStartedAt,
          onJumpDiff: onJumpDiff,
          sessionId: sid,
          onRegenerate: (!isStreaming && sid != null) ? () => ctrl.regenerateAssistantMessage(sid, message.id) : null,
          onOpenMore: () => _longPress(context),
          copyText: copyText,
          speakText: speakText,
        );
        break;
      case 'shell':
        body = _ShellMessage(message: message, sessionId: sid);
        break;
      case 'compaction':
        body = Panel(
          color: c.secondary.withValues(alpha: 0.08),
          border: Border.all(color: c.secondary.withValues(alpha: 0.3)),
          child: Row(
            children: [
              Icon(Icons.compress_rounded, size: 18, color: c.secondary),
              const SizedBox(width: 8),
              Expanded(child: Text('Context compacted · ${message.summary ?? message.compactionStatus ?? ''}', style: TextStyle(fontSize: 12.5, color: c.textMuted))),
            ],
          ),
        );
        break;
      case 'idle':
        if (message.outcome == null || message.outcome == 'succeeded') {
          body = Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(child: Divider(color: c.border)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(message.outcome == 'succeeded' ? 'turn complete' : message.type, style: monoStyle(context, size: 10.5, color: c.textFaint)),
                ),
                Expanded(child: Divider(color: c.border)),
              ],
            ),
          );
        } else {
          body = _OutcomeBanner(message: message);
        }
        break;
      case 'synthetic':
      case 'system':
        body = Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Text(message.text, style: TextStyle(fontSize: 12, color: c.textFaint, fontStyle: FontStyle.italic, height: 1.35)),
        );
        break;
      case 'agent-switched':
        body = _MetaChip(icon: Icons.switch_account_rounded, label: 'Agent → ${message.agent ?? message.text}');
        break;
      case 'model-switched':
        body = _MetaChip(icon: Icons.memory_rounded, label: 'Model → ${message.model?.ref ?? message.text}');
        break;
      case 'location-switched':
        body = _MetaChip(icon: Icons.folder_outlined, label: 'Workspace → ${message.text}');
        break;
      default:
        body = Text(message.text.isNotEmpty ? message.text : '[${message.type}]', style: TextStyle(fontSize: 13, color: c.textMuted));
    }
    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.only(bottom: message.type == 'user' ? 16 : 18),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _longPress(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              body,
              if (isLast && running && message.type != 'assistant') const _StreamingTail(),
            ],
          ),
        ),
      ),
    );
  }
}

class _StreamingTail extends StatelessWidget {
  const _StreamingTail();
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Align(alignment: Alignment.centerLeft, child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.primary.withValues(alpha: 0.7))));
  }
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
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: col.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: col.withValues(alpha: 0.35))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(failed ? Icons.error_outline_rounded : Icons.info_outline_rounded, size: 18, color: col),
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
  const _MetaChip({required this.icon, required this.label});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 14, color: c.textFaint),
          const SizedBox(width: 6),
          Text(label, style: monoStyle(context, size: 11.5, color: c.textFaint)),
        ],
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  final SessionMessage message;
  const _UserBubble({required this.message});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final images = message.files.where((f) => f.isImage && f.uri.startsWith('data:')).toList();
    final others = message.files.where((f) => !(f.isImage && f.uri.startsWith('data:'))).toList();
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(
            color: c.userBubble,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: c.userBubbleBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (images.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final img in images)
                        GestureDetector(
                          onTap: () {
                            final bytes = _decodeDataUrl(img.uri);
                            if (bytes != null) {
                              Navigator.of(context).push(MaterialPageRoute(builder: (_) => InteractiveImageViewer(bytes: bytes, title: img.name ?? 'Attachment')));
                            }
                          },
                          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: PinchableImage(dataUrl: img.uri, label: img.name)),
                        ),
                    ],
                  ),
                ),
              if (message.text.trim().isNotEmpty) SelectableText(message.text, style: TextStyle(fontSize: 14.5, color: c.text, height: 1.42)),
              if (others.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final f in others)
                        Pill(label: f.name ?? _shortUri(f.uri), icon: f.isAudio ? Icons.graphic_eq_rounded : (f.isImage ? Icons.image_outlined : Icons.attach_file_rounded), color: c.primary),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _shortUri(String uri) => uri.split('/').last;
}

Uint8List? _decodeDataUrl(String uri) {
  final i = uri.indexOf(',');
  if (i < 0) return null;
  return decodeDataUrlCached(uri);
}

class _AssistantBody extends StatelessWidget {
  final SessionMessage message;
  final bool running;
  final int? turnStartedAt;
  final JumpToDiff? onJumpDiff;
  final String? sessionId;
  final VoidCallback? onRegenerate;
  final VoidCallback? onOpenMore;
  final String copyText;
  final String speakText;
  const _AssistantBody({
    required this.message,
    this.running = false,
    this.turnStartedAt,
    this.onJumpDiff,
    this.sessionId,
    this.onRegenerate,
    this.onOpenMore,
    this.copyText = '',
    this.speakText = '',
  });
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctrl = AppScope.read(context);
    final parts = message.content.where((p) => p.type != 'text' || p.text.trim().isNotEmpty).toList();
    if (parts.isEmpty && !running) return const SizedBox.shrink();
    final modelLabel = message.model?.short ?? message.agent ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in parts)
          if (p.type == 'reasoning')
            ReasoningBlock(text: p.text, live: running && p == parts.last, startedAt: turnStartedAt)
          else if (p.type == 'tool')
            ToolCard(part: p, live: running, onJumpDiff: onJumpDiff, sessionId: sessionId)
          else
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: MarkdownBlock(p.text),
            ),
        if (running)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: _StreamingTail(),
          ),
        if (message.errorText != null && message.errorText!.trim().isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: c.dangerSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.danger.withValues(alpha: 0.4))),
            child: Text(message.errorText!, style: monoStyle(context, size: 12, color: c.danger, height: 1.4)),
          ),
        if (!running && (copyText.trim().isNotEmpty || parts.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Regenerate',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  iconSize: 18,
                  color: c.textMuted,
                  onPressed: onRegenerate,
                  icon: const Icon(Icons.refresh_rounded),
                ),
                IconButton(
                  tooltip: 'Copy',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  iconSize: 17,
                  color: c.textMuted,
                  onPressed: copyText.trim().isEmpty ? null : () => copyWithToast(context, copyText, label: 'Copied'),
                  icon: const Icon(Icons.copy_rounded),
                ),
                IconButton(
                  tooltip: 'Share',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  iconSize: 17,
                  color: c.textMuted,
                  onPressed: copyText.trim().isEmpty ? null : () => ctrl.services.shareText(copyText, subject: 'HARVIS reply'),
                  icon: const Icon(Icons.ios_share_rounded),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: ctrl.services.isSpeaking,
                  builder: (_, speaking, __) => IconButton(
                    tooltip: speaking ? 'Stop speaking' : 'Read aloud',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    iconSize: 18,
                    color: speaking ? c.primary : c.textMuted,
                    onPressed: () {
                      final toSpeak = speakText.trim().isNotEmpty ? speakText : copyText;
                      if (speaking) {
                        ctrl.services.stopSpeaking();
                      } else if (toSpeak.trim().isNotEmpty) {
                        ctrl.speakText(toSpeak);
                      }
                    },
                    icon: Icon(speaking ? Icons.stop_circle_outlined : Icons.volume_up_rounded),
                  ),
                ),
                IconButton(
                  tooltip: 'More',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                  iconSize: 18,
                  color: c.textMuted,
                  onPressed: onOpenMore,
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
                if (modelLabel.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      modelLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 11, color: c.textFaint),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Collapsible thinking block with a live elapsed timer.
class ReasoningBlock extends StatefulWidget {
  final String text;
  final bool live;
  final int? startedAt;
  const ReasoningBlock({super.key, required this.text, this.live = false, this.startedAt});
  @override
  State<ReasoningBlock> createState() => _ReasoningBlockState();
}

class _ReasoningBlockState extends State<ReasoningBlock> {
  bool _open = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.live) _startTick();
  }

  @override
  void didUpdateWidget(covariant ReasoningBlock old) {
    super.didUpdateWidget(old);
    if (widget.live && _tick == null) _startTick();
    if (!widget.live) {
      _tick?.cancel();
      _tick = null;
    }
  }

  void _startTick() {
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final started = widget.startedAt;
    final elapsed = started == null ? null : (DateTime.now().millisecondsSinceEpoch - started) / 1000.0;
    final head = widget.text.trimLeft();
    final preview = (head.length > 300 ? head.substring(0, 300) : head).replaceAll(RegExp(r'\s+'), ' ').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 8, top: 2),
      decoration: BoxDecoration(color: c.surfaceRaised.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
              child: Row(
                children: [
                  Icon(widget.live ? Icons.psychology_rounded : Icons.psychology_outlined, size: 16, color: widget.live ? c.secondary : c.textMuted),
                  const SizedBox(width: 7),
                  Text(widget.live ? 'Thinking' : 'Thought', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: widget.live ? c.secondary : c.textMuted)),
                  if (widget.live && elapsed != null) ...[
                    const SizedBox(width: 6),
                    Text('${elapsed.toStringAsFixed(1)}s', style: monoStyle(context, size: 11.5, color: c.secondary)),
                  ],
                  const Spacer(),
                  if (!_open && preview.isNotEmpty)
                    Flexible(child: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.textFaint))),
                  Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: c.textMuted),
                ],
              ),
            ),
          ),
          if (_open)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: c.border))),
              child: SelectableText(widget.text.trim(), style: TextStyle(fontSize: 12.5, color: c.textMuted, height: 1.45, fontFamily: HarvisTheme.uiFont)),
            ),
        ],
      ),
    );
  }
}

class ToolCard extends StatefulWidget {
  final ContentPart part;
  final bool live;
  final JumpToDiff? onJumpDiff;
  final String? sessionId;
  const ToolCard({super.key, required this.part, this.live = false, this.onJumpDiff, this.sessionId});
  @override
  State<ToolCard> createState() => _ToolCardState();
}

class _ToolCardState extends State<ToolCard> {
  bool _wrap = false;
  bool _expanded = false;
  ToolState? _memoFor;
  String _memoOut = '';
  String? _memoImg;

  void _memo(ToolState? st) {
    if (identical(st, _memoFor)) return;
    _memoFor = st;
    _memoOut = stripAnsi(st?.outputText ?? '').trim();
    _memoImg = st?.imageDataUrl;
  }

  ContentPart get part => widget.part;
  bool get live => widget.live;
  JumpToDiff? get onJumpDiff => widget.onJumpDiff;

  (IconData, String) _describe() {
    final n = (part.name ?? 'tool').toLowerCase();
    final input = part.toolState?.input ?? const {};
    String pick(List<String> keys) {
      for (final k in keys) {
        final v = input[k];
        if (v is String && v.trim().isNotEmpty) return v;
        if (v is List && v.isNotEmpty) return v.join(' ');
      }
      return '';
    }

    if (n == 'bash' || n == 'shell' || n == 'exec' || n == 'terminal') return (Icons.terminal_rounded, pick(['command', 'cmd', 'script']));
    if (n == 'read' || n == 'read_file' || n == 'view') return (Icons.description_outlined, pick(['filePath', 'path', 'file', 'filename']));
    if (n == 'edit' || n == 'write' || n == 'apply_patch' || n == 'patch' || n == 'multiedit') return (Icons.edit_note_rounded, pick(['filePath', 'path', 'file', 'filename']));
    if (n == 'grep' || n == 'search' || n == 'glob' || n == 'find') return (Icons.search_rounded, pick(['pattern', 'query', 'path']));
    if (n.contains('web') || n.contains('fetch') || n.contains('browse')) return (Icons.language_rounded, pick(['url', 'query']));
    if (n == 'task' || n == 'subagent' || n == 'agent' || n == 'dispatch') return (Icons.account_tree_outlined, pick(['description', 'prompt', 'agent']));
    if (n == 'question' || n == 'ask') return (Icons.help_outline_rounded, pick(['question', 'title']));
    if (n.contains('image') || n.contains('vision') || n.contains('screenshot')) return (Icons.image_outlined, pick(['path', 'prompt', 'description']));
    if (n == 'skill') return (Icons.auto_awesome_outlined, pick(['name', 'skill']));
    return (Icons.build_outlined, pick(['description', 'path', 'command', 'query', 'prompt']));
  }

  String? _diffPatch() {
    final st = part.toolState;
    if (st == null) return null;
    for (final k in ['diff', 'patch']) {
      final v = st.metadata[k];
      if (v is String && v.trim().isNotEmpty) return v;
    }
    for (final k in ['diff', 'patch']) {
      final v = st.input[k];
      if (v is String && v.trim().isNotEmpty) return v;
    }
    final meta = st.metadata['fileDiff'];
    if (meta is String && meta.trim().isNotEmpty) return meta;
    return null;
  }

  String _fileOf() {
    final input = part.toolState?.input ?? const {};
    for (final k in ['filePath', 'path', 'file', 'filename']) {
      final v = input[k];
      if (v is String && v.isNotEmpty) return v;
    }
    final meta = part.toolState?.metadata ?? const {};
    for (final k in ['file', 'path', 'filePath']) {
      final v = meta[k];
      if (v is String && v.isNotEmpty) return v;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppScope.read(context);
    final colors = context.colors;
    final st = part.toolState;
    _memo(st);
    final (icon, subtitle) = _describe();
    final running = st?.isRunning ?? false;
    final error = st?.isError ?? false;
    final completed = st?.isCompleted ?? false;
    final out = _memoOut;
    final patch = _diffPatch();
    final file = _fileOf();
    final imageUrl = _memoImg;
    final isShell = (part.name ?? '').toLowerCase() == 'bash' || (part.name ?? '').toLowerCase() == 'shell';
    final isSub = (part.name ?? '').toLowerCase() == 'task' || (part.name ?? '').toLowerCase() == 'subagent' || (part.name ?? '').toLowerCase() == 'agent';
    final additions = (st?.metadata['additions'] as num?)?.toInt() ?? (patch == null ? 0 : RegExp(r'^\+', multiLine: true).allMatches(patch).length);
    final deletions = (st?.metadata['deletions'] as num?)?.toInt() ?? (patch == null ? 0 : RegExp(r'^-', multiLine: true).allMatches(patch).length);

    final sid = widget.sessionId ?? c.activeSessionId;
    final header = InkWell(
      onTap: out.isEmpty && patch == null ? null : () => setState(() => _expanded = !_expanded),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
        child: Row(
          children: [
            Icon(icon, size: 16, color: error ? colors.danger : (running ? colors.warning : colors.textMuted)),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          subtitle.isNotEmpty && isShell ? subtitle.replaceAll('\n', ' ') : (part.name ?? 'tool'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: colors.text),
                        ),
                      ),
                      if (patch != null) ...[
                        const SizedBox(width: 8),
                        Text('+$additions', style: monoStyle(context, size: 11, color: colors.success, weight: FontWeight.w700)),
                        const SizedBox(width: 4),
                        Text('-$deletions', style: monoStyle(context, size: 11, color: colors.danger, weight: FontWeight.w700)),
                      ],
                    ],
                  ),
                  if (subtitle.isNotEmpty && !isShell)
                    Text(
                      subtitle.replaceAll('\n', ' '),
                      maxLines: isSub ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 11.5, color: colors.textMuted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (running) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            if (running && isShell && live)
              IconButton(
                tooltip: 'Stop command',
                visualDensity: VisualDensity.compact,
                iconSize: 19,
                onPressed: () => c.interruptActive(),
                icon: Icon(Icons.stop_circle_outlined, color: colors.danger),
              ),
            if (completed && !running) Text(isShell ? 'done' : 'ok', style: monoStyle(context, size: 11, color: colors.textMuted)),
            if (error) Text('failed', style: monoStyle(context, size: 11, color: colors.danger)),
            if (out.isNotEmpty || patch != null) ...[
              const SizedBox(width: 4),
              Icon((_expanded || live || error || patch != null) ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: colors.textMuted),
            ],
          ],
        ),
      ),
    );

    final showDetails = _expanded || live || error;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: colors.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (imageUrl != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: GestureDetector(
                onTap: () {
                  final bytes = _decodeDataUrl(imageUrl);
                  if (bytes != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => InteractiveImageViewer(bytes: bytes, title: '${part.name} preview')));
                },
                child: SizedBox(height: 150, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: PinchableImage(dataUrl: imageUrl))),
              ),
            ),
          if (showDetails && patch != null && patch.trim().isNotEmpty && !running)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(8), child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 220), child: SingleChildScrollView(child: DiffView(patch: patch, sideBySide: false)))),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (file.isNotEmpty)
                        Expanded(
                          child: TextButton.icon(
                            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6), alignment: Alignment.centerLeft),
                            onPressed: () {
                              if (onJumpDiff != null) {
                                onJumpDiff!(file);
                              } else if (c.activeSessionId != null) {
                                c.fetchSessionDiff();
                                c.notifyUser('Changes', 'Open Files → Diffs to review ${file.split('/').last}.');
                              }
                            },
                            icon: const Icon(Icons.my_location_rounded, size: 15),
                            label: Text('Jump to diff · ${file.split('/').last}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                          ),
                        )
                      else
                        const Spacer(),
                      TextButton.icon(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                        onPressed: () => showAppSheet<void>(
                          context,
                          builder: (ctx) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SheetHeader('Diff · ${file.isEmpty ? part.name ?? 'tool' : file.split('/').last}', subtitle: file, trailing: StatefulBuilder(builder: (ctx2, setS) {
                                var side = false;
                                return IconButton(
                                  tooltip: 'Side-by-side',
                                  icon: const Icon(Icons.compare_arrows_rounded),
                                  onPressed: () => setS(() => side = !side),
                                );
                              })),
                              Flexible(child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: DiffView(patch: patch, sideBySide: true))),
                            ],
                          ),
                        ),
                        icon: const Icon(Icons.open_in_full_rounded, size: 15),
                        label: const Text('Diff', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (showDetails && out.isNotEmpty && !isSub && patch == null)
            Container(
              decoration: BoxDecoration(color: colors.codeBackground, border: Border(top: BorderSide(color: colors.border))),
              padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 160),
                      child: SingleChildScrollView(
                        child: _wrap
                            ? SelectableText(out.length > 6000 ? '${out.substring(0, 6000)}\n…' : out, style: monoStyle(context, size: 11.5, color: error ? colors.danger : colors.textMuted, height: 1.45))
                            : SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: SelectableText(out.length > 6000 ? '${out.substring(0, 6000)}\n…' : out, style: monoStyle(context, size: 11.5, color: error ? colors.danger : colors.textMuted, height: 1.45)),
                              ),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: _wrap ? 'Horizontal scroll' : 'Wrap lines',
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        onPressed: () => setState(() => _wrap = !_wrap),
                        icon: Icon(_wrap ? Icons.wrap_text_rounded : Icons.view_column_outlined, color: _wrap ? colors.primary : colors.textMuted),
                      ),
                      if (isShell && sid != null)
                        IconButton(
                          tooltip: 'Watch in Terminal',
                          visualDensity: VisualDensity.compact,
                          iconSize: 16,
                          onPressed: () => c.openAgentTerminal(sid),
                          icon: Icon(Icons.open_in_new_rounded, color: colors.textMuted),
                        ),
                      IconButton(
                        tooltip: 'Fullscreen output',
                        visualDensity: VisualDensity.compact,
                        iconSize: 16,
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullscreenCodePage(code: out, language: isShell ? 'ansi shell' : null, title: part.name ?? 'Output'))),
                        icon: Icon(Icons.open_in_full_rounded, color: colors.textMuted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (error && (st?.errorText ?? '').isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              color: colors.dangerSoft,
              child: Text(st!.errorText!, style: monoStyle(context, size: 11.5, color: colors.danger, height: 1.4)),
            ),
        ],
      ),
    );
  }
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
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: colors.codeBackground, borderRadius: BorderRadius.circular(12), border: Border.all(color: colors.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
            color: colors.surfaceRaised,
            child: Row(
              children: [
                Icon(Icons.terminal_rounded, size: 15, color: colors.primary),
                const SizedBox(width: 6),
                Expanded(child: Text('\$ ${widget.message.shellCommand ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12, color: colors.text, weight: FontWeight.w600))),
                if (running)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Stop',
                    iconSize: 19,
                    onPressed: c.interruptActive,
                    icon: Icon(Icons.stop_circle_outlined, color: colors.danger),
                  ),
              ],
            ),
          ),
          if (out.trim().isNotEmpty) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: _wrap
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
                    icon: Icon(_wrap ? Icons.wrap_text_rounded : Icons.view_column_outlined, color: _wrap ? colors.primary : colors.textMuted),
                  ),
                  if (sid != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Watch in Terminal',
                      iconSize: 16,
                      onPressed: () => c.openAgentTerminal(sid),
                      icon: Icon(Icons.open_in_new_rounded, color: colors.textMuted),
                    ),
                  const Spacer(),
                  if (!running)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Fullscreen',
                      iconSize: 17,
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FullscreenCodePage(code: '\$ ${widget.message.shellCommand ?? ''}\n$out', language: 'shell', title: 'Shell'))),
                      icon: Icon(Icons.open_in_full_rounded, color: colors.textMuted),
                    ),
                ],
              ),
            ),
          ],
          if (widget.message.shellExit != null && widget.message.shellExit != 0)
            Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 8), child: Text('exit ${widget.message.shellExit}', style: monoStyle(context, size: 11, color: colors.danger))),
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
    _deadline = exp == null ? DateTime.now().add(const Duration(seconds: 120)).millisecondsSinceEpoch : (exp < 100000000000 ? exp * 1000 : exp);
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
    await AppScope.read(context).replyPermission(widget.request, decision, message: message);
    if (mounted) setState(() => _busy = false);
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
            Panel(child: SelectableText(const JsonEncoder.withIndent('  ').convert({'id': req.id, 'sessionID': req.sessionID, 'action': req.action, 'resources': req.resources, 'save': req.save, 'message': req.message, 'metadata': req.metadata}), style: monoStyle(context, size: 11.5, height: 1.45))),
            const SizedBox(height: 12),
            Text('Allowed on desktop: SOCKS/PROXY for local LAN access is not required. Use Allow Always to remember this rule on the desktop.', style: TextStyle(fontSize: 12, color: colors.textMuted, height: 1.4)),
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
    final col = riskHigh ? colors.danger : (req.riskLevel == 'medium' ? colors.warning : colors.primary);
    final rem = _remaining;
    final expired = rem <= 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: col.withValues(alpha: 0.55))),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            color: col.withValues(alpha: 0.12),
            child: Row(
              children: [
                Icon(riskHigh ? Icons.warning_amber_rounded : Icons.shield_outlined, size: 18, color: col),
                const SizedBox(width: 8),
                Expanded(child: Text('${req.action} permission', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: colors.text))),
                Pill(label: req.riskLevel.toUpperCase(), color: col),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: (expired ? colors.danger : colors.surfaceHigh), borderRadius: BorderRadius.circular(6)),
                  child: Text(expired ? 'expired' : '${rem ~/ 60}:${(rem % 60).toString().padLeft(2, '0')}', style: monoStyle(context, size: 11.5, color: expired ? Colors.white : colors.text, weight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (req.resources.isNotEmpty)
                  for (final r in req.resources.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(r, maxLines: 2, overflow: TextOverflow.ellipsis, style: monoStyle(context, size: 12, color: colors.text)),
                    ),
                if (req.resources.length > 4) Text('+${req.resources.length - 4} more resources', style: TextStyle(fontSize: 12, color: colors.textMuted)),
                if (req.message != null && req.message!.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(req.message!, style: TextStyle(fontSize: 12.5, color: colors.textMuted, height: 1.35))),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
                      onPressed: _details,
                      icon: const Icon(Icons.info_outline_rounded, size: 16),
                      label: const Text('Details', style: TextStyle(fontSize: 12.5)),
                    ),
                    const Spacer(),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: [
                        OutlinedButton(
                          onPressed: _busy || expired ? null : () => _reply('reject'),
                          style: OutlinedButton.styleFrom(foregroundColor: colors.danger, side: BorderSide(color: colors.danger.withValues(alpha: 0.5)), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), minimumSize: const Size(0, 34)),
                          child: const Text('Reject', style: TextStyle(fontSize: 12.5)),
                        ),
                        FilledButton.tonal(
                          onPressed: _busy || expired ? null : () => _reply('once'),
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), minimumSize: const Size(0, 34)),
                          child: const Text('Allow once', style: TextStyle(fontSize: 12.5)),
                        ),
                        FilledButton(
                          onPressed: _busy || expired ? null : () => _reply('always'),
                          style: FilledButton.styleFrom(backgroundColor: col, foregroundColor: colors.onPrimary, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), minimumSize: const Size(0, 34)),
                          child: const Text('Always', style: TextStyle(fontSize: 12.5)),
                        ),
                      ],
                    ),
                  ],
                ),
                if (expired)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Expanded(child: Text('This request timed out. It may already be gone on the desktop.', style: TextStyle(fontSize: 11.5, color: colors.textMuted))),
                        TextButton(onPressed: () { setState(() => _deadline = DateTime.now().add(const Duration(seconds: 60)).millisecondsSinceEpoch); }, child: const Text('Extend')),
                      ],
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

/// Interactive question card built from a form. Supports single select,
/// multi select and custom text answers.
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
    await AppScope.read(context).replyForm(widget.form.id, answer);
  }

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() => _busy = true);
    await AppScope.read(context).cancelForm(widget.form.id, message: 'Cancelled from mobile');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final form = widget.form;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: colors.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: colors.secondary.withValues(alpha: 0.5))),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            color: colors.secondary.withValues(alpha: 0.12),
            child: Row(
              children: [
                Icon(Icons.help_outline_rounded, size: 18, color: colors.secondary),
                const SizedBox(width: 8),
                Expanded(child: Text(form.title.isEmpty ? 'Question from agent' : form.title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: colors.text))),
                Pill(label: '${form.fields.where((f) => !f.hidden).length} question${form.fields.where((f) => !f.hidden).length == 1 ? '' : 's'}', color: colors.secondary),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final f in form.fields.where((f) => !f.hidden)) _field(context, f),
                const SizedBox(height: 8),
                Row(
                  children: [
                    TextButton(onPressed: _busy ? null : _cancel, child: Text('Cancel', style: TextStyle(color: colors.textMuted))),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _busy || !_valid ? null : _submit,
                      icon: _busy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send_rounded, size: 16),
                      label: const Text('Send answer'),
                    ),
                  ],
                ),
              ],
            ),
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
              Expanded(child: Text(f.title.isEmpty ? f.key : f.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: colors.text, height: 1.3))),
              if (f.required) Text('required', style: TextStyle(fontSize: 10.5, color: colors.warning, fontWeight: FontWeight.w600)),
              if (f.isMulti) Padding(padding: const EdgeInsets.only(left: 6), child: Text('multi', style: TextStyle(fontSize: 10.5, color: colors.textFaint))),
            ],
          ),
          if (f.description != null && f.description!.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(f.description!, style: TextStyle(fontSize: 12.5, color: colors.textMuted, height: 1.35))),
          if (f.options.isNotEmpty) ...[
            const SizedBox(height: 7),
            for (final o in f.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _optionTile(context, f, o, sel),
              ),
          ],
          if (f.custom || f.options.isEmpty) ...[
            const SizedBox(height: 6),
            TextField(
              controller: customCtrl,
              onChanged: (_) => setState(() => _answers[f.key] = null),
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(hintText: f.placeholder ?? (f.options.isEmpty ? 'Type your answer…' : 'Or type a custom answer…'), isDense: true),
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
          _custom[f.key]?.clear();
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
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: selected ? colors.primary.withValues(alpha: 0.14) : colors.surfaceRaised, borderRadius: BorderRadius.circular(10), border: Border.all(color: selected ? colors.primary : colors.border)),
        child: Row(
          children: [
            Icon(f.isMulti ? (selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded) : (selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded), size: 18, color: selected ? colors.primary : colors.textMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.text)),
                  if (o.description != null && o.description!.isNotEmpty) Text(o.description!, style: TextStyle(fontSize: 11.5, color: colors.textMuted, height: 1.3)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
