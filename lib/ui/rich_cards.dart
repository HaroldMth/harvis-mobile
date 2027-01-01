import 'menu.dart';
import 'package:flutter/material.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../core/theme.dart';
import 'chat_style.dart';
import 'tool_cards.dart';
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
  final VoidCallback? onRevertFiles;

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
    this.onRevertFiles,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: _Footer(
        turn: turn,
        buttons: [
          if (onCopy != null) ChatIconButton(icon: LucideIcons.copy, anim: IconAnim.tick, tooltip: 'Copy', onPressed: onCopy!),
          if (onShare != null) ChatIconButton(icon: LucideIcons.share2, tooltip: 'Share', onPressed: onShare!),
          if (onToggleSpeak != null)
            ChatIconButton(
              icon: speaking ? LucideIcons.square : LucideIcons.play,
              anim: IconAnim.pulse,
              tooltip: speaking ? 'Stop speaking' : 'Read aloud',
              color: speaking ? colors.primary : colors.textMuted,
              onPressed: onToggleSpeak!,
            ),
          if (onRegenerate != null) ChatIconButton(icon: LucideIcons.rotateCw, anim: IconAnim.pulse, tooltip: 'Regenerate', onPressed: onRegenerate!),
          if (onFork != null || onUndo != null || onOpenSummary != null || onCopy != null)
            Builder(
              builder: (button) => ChatIconButton(
                icon: LucideIcons.ellipsis,
                tooltip: 'More actions',
                onPressed: () {
                  final box = button.findRenderObject() as RenderBox;
                  final at = box.localToGlobal(Offset.zero);
                  final size = MediaQuery.sizeOf(button);
                  final up = at.dy > size.height / 2;
                  showHarvMenu(button,
                      left: at.dx.clamp(8.0, size.width - 228).toDouble(),
                      top: up ? null : at.dy + box.size.height + 4,
                      bottom: up ? size.height - at.dy + 4 : null,
                      width: 220,
                      origin: up ? Alignment.bottomLeft : Alignment.topLeft, builder: (ctx) {
                    Widget item(IconData i, String l, VoidCallback? f) => f == null ? const SizedBox.shrink() : HarvMenuItem(icon: i, label: l, onTap: () { Navigator.pop(ctx); f(); });
                    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      item(LucideIcons.share2, 'Share', onShare),
                      item(LucideIcons.clipboard, 'Copy whole reply', onCopy),
                      item(LucideIcons.list, 'Step summary', turn.hasTrace ? onOpenSummary : null),
                      item(LucideIcons.gitFork, 'Fork from here', onFork),
                      item(LucideIcons.fileDiff, 'Revert file changes', onRevertFiles),
                      item(LucideIcons.undo2, 'Undo from here', onUndo),
                    ]);
                  });
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Files touched by this reply's edit tools. Shell commands are not counted.
Map<String, List<EditLine>> _editedFiles(AssistantTurn turn) {
  final out = <String, List<EditLine>>{};
  for (final s in turn.toolSteps) {
    if (s.isError || s.isRunning) continue;
    if (s.name == 'apply_patch') {
      String? file;
      for (final l in '${s.input['patchText'] ?? s.input['patch'] ?? ''}'.split('\n')) {
        final head = RegExp(r'^(?:\*\*\* (?:Add|Update|Delete) File: |\+\+\+ (?:b/)?)(.+)$').firstMatch(l);
        if (head != null) {
          if (head[1] != '/dev/null') file = head[1]!.trim();
        } else if (file != null && l.startsWith('+')) {
          (out[file] ??= []).add((text: l.substring(1), kind: 1));
        } else if (file != null && l.startsWith('-') && !l.startsWith('---')) {
          (out[file] ??= []).add((text: l.substring(1), kind: -1));
        }
      }
      continue;
    }
    if (s.name != 'edit' && s.name != 'write') continue;
    final file = '${s.input['filePath'] ?? s.input['file_path'] ?? s.input['path'] ?? ''}';
    if (file.isEmpty) continue;
    final lines = stepChanges(s);
    final before = [for (final l in lines) if (l.kind == -1) l];
    final after = [for (final l in lines) if (l.kind == 1) l];
    // An edit repeats its surrounding lines on both sides; don't count those.
    var start = 0;
    while (start < before.length && start < after.length && before[start].text == after[start].text) {
      start++;
    }
    var end = 0;
    while (end < before.length - start && end < after.length - start && before[before.length - 1 - end].text == after[after.length - 1 - end].text) {
      end++;
    }
    (out[file] ??= []).addAll([...before.sublist(start, before.length - end), ...after.sublist(start, after.length - end)]);
  }
  return out;
}

int _count(Iterable<EditLine> lines, int kind) => lines.where((l) => l.kind == kind).length;

class _Footer extends StatefulWidget {
  final AssistantTurn turn;
  final List<Widget> buttons;
  const _Footer({required this.turn, required this.buttons});
  @override
  State<_Footer> createState() => _FooterState();
}

class _FooterState extends State<_Footer> {
  bool _open = false;
  final Set<String> _shut = {};

  @override
  Widget build(BuildContext context) {
    final files = _editedFiles(widget.turn);
    final all = files.values.expand((l) => l);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...widget.buttons,
            if (files.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: ChangesPill(
                  files: files.length,
                  added: _count(all, 1),
                  removed: _count(all, -1),
                  open: _open,
                  onTap: () => setState(() => _open = !_open),
                ),
              ),
          ],
        ),
        if (_open)
          for (final e in files.entries)
            _FileDiff(
              name: e.key,
              lines: e.value,
              open: !_shut.contains(e.key),
              onToggle: () => setState(() => _shut.contains(e.key) ? _shut.remove(e.key) : _shut.add(e.key)),
            ),
      ],
    );
  }
}

/// "2 files +12 −4" pill. With [open] null it opens something elsewhere.
class ChangesPill extends StatelessWidget {
  final int files;
  final int added;
  final int removed;
  final bool? open;
  final String label;
  final VoidCallback onTap;
  const ChangesPill({super.key, required this.files, required this.added, required this.removed, required this.onTap, this.open, this.label = ''});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = TextStyle(fontSize: 12, color: c.text);
    return Material(
      color: c.surface,
      shape: StadiumBorder(side: BorderSide(color: c.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.fileDiff, size: 15, color: c.textMuted),
              const SizedBox(width: 6),
              Text('$files file${files == 1 ? '' : 's'}${label.isEmpty ? '' : ' $label'}', style: text),
              const SizedBox(width: 6),
              Text('+$added', style: text.copyWith(color: c.success)),
              const SizedBox(width: 4),
              Text('−$removed', style: text.copyWith(color: c.danger)),
              const SizedBox(width: 4),
              Icon(open == true ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 15, color: c.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _FileDiff extends StatelessWidget {
  final String name;
  final List<EditLine> lines;
  final bool open;
  final VoidCallback onToggle;
  const _FileDiff({required this.name, required this.lines, required this.open, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shown = lines.length > 200 ? lines.sublist(0, 200) : lines;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: c.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: c.surface,
            child: InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.text))),
                    Text('+${_count(lines, 1)}', style: TextStyle(fontSize: 12, color: c.success)),
                    const SizedBox(width: 8),
                    Text('−${_count(lines, -1)}', style: TextStyle(fontSize: 12, color: c.danger)),
                    const SizedBox(width: 8),
                    Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 15, color: c.textMuted),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 150),
              child: SingleChildScrollView(
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: box.maxWidth),
                      child: IntrinsicWidth(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final l in shown)
                              Container(
                                color: l.kind == 1 ? c.successSoft : c.dangerSoft,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Text(
                                  '${l.kind == 1 ? '+' : '-'} ${l.text}',
                                  softWrap: false,
                                  style: monoStyle(context, size: 11, height: 1.5, color: l.kind == 1 ? c.success : c.danger),
                                ),
                              ),
                            if (lines.length > shown.length)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: Text('${lines.length - shown.length} more lines', style: TextStyle(fontSize: 11, color: c.textMuted)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}