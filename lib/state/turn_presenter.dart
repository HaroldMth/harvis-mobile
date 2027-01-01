import '../protocol/attachments.dart';
import '../protocol/models.dart';
import 'tool_labels.dart';

/// Represents a single tool invocation captured inside an assistant turn.
class ToolStepItem implements ToolStepItemLike {
  final String id;
  @override
  final String name;
  final String status; // running | completed | error | streaming
  final String summary;
  @override
  final Map<String, dynamic> input;
  final String outputText;
  final String? errorText;
  final String? imageDataUrl;
  final List<String> subCalls;
  final Map<String, dynamic> metadata;
  final int? created;
  final int? completed;

  const ToolStepItem({
    required this.id,
    required this.name,
    required this.status,
    required this.summary,
    this.input = const {},
    this.outputText = '',
    this.errorText,
    this.imageDataUrl,
    this.subCalls = const [],
    this.metadata = const {},
    this.created,
    this.completed,
  });

  bool get isRunning => status == 'running' || status == 'streaming';
  bool get isError => status == 'error' || (errorText != null && errorText!.trim().isNotEmpty);

  ToolCategory get category => toolCategory(name, input);
  String get label => toolLabel(name, input, subCalls);
  String? get filePath => filePathOf(input);
  String? get command => commandOf(input);
  int? get exitCode {
    for (final key in const ['exitCode', 'exit_code', 'exit', 'returncode']) {
      final v = metadata[key] ?? input[key];
      if (v is num) return v.toInt();
      if (v is String) {
        final parsed = int.tryParse(v.trim());
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  Duration? get duration {
    final start = created;
    final end = completed;
    if (start != null && end != null && end >= start) {
      return Duration(milliseconds: end - start);
    }
    for (final key in const ['durationMs', 'duration_ms', 'elapsedMs']) {
      final v = metadata[key];
      if (v is num && v >= 0) return Duration(milliseconds: v.toInt());
    }
    final dur = metadata['duration'];
    if (dur is num && dur >= 0) return Duration(milliseconds: (dur * 1000).round());
    return null;
  }

  String get plainError => plainErrorText(errorText ?? outputText);
  List<WebResult> get webResults => extractWebResults(name, outputText, input);
  List<PlanItem> get planItems => extractPlanFromStep(name, outputText, input);
}

/// One ordered event in an assistant turn.
sealed class TurnEvent {
  const TurnEvent();
}

class ThoughtEvent extends TurnEvent {
  final String text;
  final int? durationMs;
  const ThoughtEvent(this.text, {this.durationMs});
}

class MessageEvent extends TurnEvent {
  final String text;
  const MessageEvent(this.text);
}

class ToolTurnEvent extends TurnEvent {
  final ToolStepItem step;
  const ToolTurnEvent(this.step);
}

/// Base class for turn-grouped items rendered in the mobile chat timeline.
sealed class TimelineTurn {
  final String id;
  final int created;
  const TimelineTurn({required this.id, required this.created});
}

class UserTurn extends TimelineTurn {
  final SessionMessage message;
  const UserTurn({required super.id, required super.created, required this.message});
}

class SystemTurn extends TimelineTurn {
  final SessionMessage message;
  const SystemTurn({required super.id, required super.created, required this.message});
}

/// Folds 1..N consecutive assistant step messages (reasoning + tools + text) into
/// one clean Claude-style turn with 1 collapsed step summary, 0..N attachments,
/// and 1 single bottom action row.
class AssistantTurn extends TimelineTurn {
  final String primaryMessageId;
  final List<String> messageIds;
  final List<String> reasoningSteps;
  final List<ToolStepItem> toolSteps;
  final List<String> textBlocks;
  final List<TurnEvent> events;
  final List<AttachmentRecord> attachments;
  final List<String> errors;
  final ModelRef? model;
  final String? agent;
  final bool running;
  final bool isLast;
  final int? turnStartedAt;
  final int? completedAt;
  final String? outcome;
  final TokenUsage? turnTokens;

  const AssistantTurn({
    required super.id,
    required super.created,
    required this.primaryMessageId,
    required this.messageIds,
    required this.reasoningSteps,
    required this.toolSteps,
    required this.textBlocks,
    this.events = const [],
    required this.attachments,
    required this.errors,
    this.model,
    this.agent,
    this.running = false,
    this.isLast = false,
    this.turnStartedAt,
    this.completedAt,
    this.outcome,
    this.turnTokens,
  });

  String get fullText => textBlocks.join('\n\n').trim();

  String get speakText => fullText;

  bool get hasTrace => reasoningSteps.isNotEmpty || toolSteps.isNotEmpty || events.isNotEmpty;

  /// Events in the order they happened. Older turns built without [events]
  /// fall back to thoughts, then tools, then text.
  List<TurnEvent> get orderedEvents {
    if (events.isNotEmpty) return events;
    return [
      for (final r in reasoningSteps) ThoughtEvent(r),
      for (final s in toolSteps) ToolTurnEvent(s),
      for (final t in textBlocks) MessageEvent(t),
    ];
  }

  /// Latest plan checklist from plan tools in this turn.
  List<PlanItem> get planItems {
    for (var i = toolSteps.length - 1; i >= 0; i--) {
      final items = toolSteps[i].planItems;
      if (items.isNotEmpty) return items;
    }
    return const [];
  }

  /// Files changed in this turn, grouped by path, in event order.
  Map<String, List<EditLine>> get changedFiles {
    final out = <String, List<EditLine>>{};
    for (final s in toolSteps) {
      if (s.isError || s.isRunning) continue;
      final changes = stepChanges(s);
      if (changes.isEmpty) continue;
      final path = s.filePath ?? s.name;
      (out[path] ??= []).addAll(changes);
    }
    return out;
  }

  List<ToolStepItem> get shellSteps => toolSteps
      .where((s) => s.category == ToolCategory.shell || s.command != null)
      .toList();

  String get traceHeadline {
    if (running) {
      if (toolSteps.isNotEmpty && toolSteps.last.isRunning) {
        return toolSteps.last.summary.isNotEmpty ? toolSteps.last.summary : 'Running ${toolSteps.last.name}…';
      }
      if (reasoningSteps.isNotEmpty) {
        return _firstLine(reasoningSteps.last, fallback: 'Thinking…');
      }
      return 'Thinking…';
    }
    if (toolSteps.isNotEmpty) {
      final n = toolSteps.length;
      if (n == 1) return toolSteps.last.summary;
      return '$n steps · ${toolSteps.last.summary}';
    }
    if (reasoningSteps.isNotEmpty) {
      final line = _firstLine(reasoningSteps.last, fallback: '');
      if (line.isNotEmpty) return line;
    }
    return 'Thought process';
  }

  static String _firstLine(String raw, {required String fallback}) {
    for (final line in raw.split('\n')) {
      final clean = line.replaceFirst(RegExp(r'^[#*>\-\s]+'), '').trim();
      if (clean.isNotEmpty) {
        return clean.length > 72 ? '${clean.substring(0, 71)}…' : clean;
      }
    }
    return fallback;
  }
}

/// The message to revert to so that a whole reply is undone: the user message
/// that started it. The server restores files changed after that message and
/// deletes it and everything later, so only the latest reply qualifies.
String? revertBoundaryFor(List<SessionMessage> messages, List<String> replyIds) {
  if (replyIds.isEmpty) return null;
  final first = messages.indexWhere((m) => m.id == replyIds.first);
  if (first < 0 || messages.skip(first).any((m) => m.type == 'user')) return null;
  for (var i = first - 1; i >= 0; i--) {
    if (messages[i].type == 'user') {
      return messages[i].id.startsWith('msg_local_') ? null : messages[i].id;
    }
  }
  return null;
}

/// Converts raw [SessionMessage] records into grouped [TimelineTurn] items so
/// intermediate assistant steps (e.g. tool calls every 2 steps) never spawn
/// duplicate footer action rows.
class TurnPresenter {
  static List<TimelineTurn> group(
    List<SessionMessage> messages, {
    bool sessionRunning = false,
    int? turnStartedAt,
  }) {
    if (messages.isEmpty) return const [];

    final turns = <TimelineTurn>[];
    final buf = <SessionMessage>[];

    void flushAssistantBuffer({required bool isTail}) {
      if (buf.isEmpty) return;
      final first = buf.first;
      final last = buf.last;
      final messageIds = <String>[];
      final reasoningSteps = <String>[];
      final toolSteps = <ToolStepItem>[];
      final textBlocks = <String>[];
      final events = <TurnEvent>[];
      final attachments = <AttachmentRecord>[];
      final seenAttIds = <String>{};
      final errors = <String>[];
      ModelRef? model;
      String? agent;
      int? completedAt;
      String? outcome;
      TokenUsage? tokens;

      for (final m in buf) {
        if (m.id.isNotEmpty) messageIds.add(m.id);
        if (m.model != null) model = m.model;
        if (m.agent != null && m.agent!.isNotEmpty) agent = m.agent;
        if (m.completed != null) completedAt = m.completed;
        final rawTokens = m.metadata['tokens'] ?? m.metadata['usage'];
        if (rawTokens is Map) {
          final parsed = TokenUsage.fromJson(rawTokens);
          tokens = tokens == null
              ? parsed
              : TokenUsage(
                  input: tokens.input + parsed.input,
                  output: tokens.output + parsed.output,
                  reasoning: tokens.reasoning + parsed.reasoning,
                  cacheRead: tokens.cacheRead + parsed.cacheRead,
                  cacheWrite: tokens.cacheWrite + parsed.cacheWrite,
                );
        }

        if (m.type == 'idle') {
          if (m.outcome != null && m.outcome != 'succeeded') {
            outcome = m.outcome;
            final detail = (m.summary ?? m.text).trim();
            if (detail.isNotEmpty) errors.add(detail);
          }
          continue;
        }
        if (m.type == 'synthetic' || m.type == 'system') {
          final t = m.text.trim();
          if (t.isNotEmpty) {
            reasoningSteps.add(t);
            events.add(ThoughtEvent(t));
          }
          continue;
        }
        if (m.errorText != null && m.errorText!.trim().isNotEmpty) {
          errors.add(m.errorText!.trim());
        }

        for (final part in m.content) {
          if (part.type == 'reasoning') {
            final t = part.text.trim();
            if (t.isNotEmpty) {
              reasoningSteps.add(t);
              events.add(ThoughtEvent(t, durationMs: part.durationMs));
            }
          } else if (part.type == 'tool') {
            final ts = part.toolState;
            final rawOut = ts?.outputText ?? '';
            final seenPaths = <String>{};
            for (final existing in attachments) {
              if (existing.filePath.isNotEmpty) {
                seenPaths.add('${existing.filePath}|${existing.title}');
              }
            }
            for (final att in extractPartAttachments(part)) {
              final pathKey = '${att.filePath}|${att.title}';
              final idOk = att.id.isEmpty || seenAttIds.add(att.id);
              final pathOk = att.filePath.isEmpty || seenPaths.add(pathKey);
              if (idOk && pathOk) attachments.add(att);
            }
            final subCalls = <String>[];
            final metaCalls = ts?.metadata['toolCalls'];
            if (metaCalls is List) {
              for (final c in metaCalls) {
                if (c is Map && c['tool'] != null) {
                  final toolName = '${c['tool']}';
                  final subInput = c['input'] is Map ? asMap(c['input']) : const <String, dynamic>{};
                  subCalls.add(toolLabel(toolName, subInput));
                }
              }
            }
            final name = part.name ?? 'tool';
            final input = ts?.input ?? const <String, dynamic>{};
            final step = ToolStepItem(
              id: part.toolId ?? '${m.id}_tool_${toolSteps.length}',
              name: name,
              status: ts?.status ?? 'completed',
              summary: _toolSummary(name, input, subCalls),
              input: input,
              outputText: stripAttachmentMarkers(rawOut),
              errorText: ts?.errorText,
              imageDataUrl: ts?.imageDataUrl,
              subCalls: subCalls,
              metadata: ts?.metadata ?? const {},
              created: ts?.created,
              completed: ts?.completed,
            );
            toolSteps.add(step);
            events.add(ToolTurnEvent(step));
          } else {
            // Text part
            for (final att in parseInlineAttachments(part.text)) {
              if (seenAttIds.add(att.id)) attachments.add(att);
            }
            final cleaned = stripAttachmentMarkers(part.text).trim();
            if (cleaned.isNotEmpty) {
              textBlocks.add(cleaned);
              events.add(MessageEvent(cleaned));
            }
          }
        }
      }

      final hasContent = reasoningSteps.isNotEmpty ||
          toolSteps.isNotEmpty ||
          textBlocks.isNotEmpty ||
          events.isNotEmpty ||
          attachments.isNotEmpty ||
          errors.isNotEmpty ||
          (isTail && sessionRunning);

      if (hasContent) {
        turns.add(
          AssistantTurn(
            id: 'turn_${first.id}',
            created: first.created,
            primaryMessageId: last.id,
            messageIds: messageIds,
            reasoningSteps: reasoningSteps,
            toolSteps: toolSteps,
            textBlocks: textBlocks,
            events: events,
            attachments: attachments,
            errors: errors,
            model: model,
            agent: agent,
            running: isTail && sessionRunning,
            isLast: isTail,
            turnStartedAt: isTail ? turnStartedAt : null,
            completedAt: completedAt,
            outcome: outcome,
            turnTokens: tokens,
          ),
        );
      }
      buf.clear();
    }

    for (var i = 0; i < messages.length; i++) {
      final m = messages[i];
      if (m.type == 'user') {
        flushAssistantBuffer(isTail: false);
        turns.add(UserTurn(id: m.id, created: m.created, message: m));
      } else if (m.type == 'shell' ||
          m.type == 'compaction' ||
          m.type == 'agent-switched' ||
          m.type == 'model-switched' ||
          m.type == 'location-switched') {
        flushAssistantBuffer(isTail: false);
        turns.add(SystemTurn(id: m.id, created: m.created, message: m));
      } else if (m.type == 'idle' && buf.isEmpty) {
        if (m.outcome != null && m.outcome != 'succeeded') {
          turns.add(SystemTurn(id: m.id, created: m.created, message: m));
        }
      } else {
        buf.add(m);
      }
    }
    flushAssistantBuffer(isTail: true);
    return turns;
  }

  static String _toolSummary(String name, Map<String, dynamic> input, List<String> subCalls) {
    return toolLabel(name, input, subCalls);
  }
}

/// One or more repeated tool calls shown as a single card ("Read 6 files").
class ToolCallGroup {
  final String label;
  final List<ToolStepItem> steps;
  final ToolCategory category;
  const ToolCallGroup({required this.label, required this.steps, required this.category});
}

/// Running calls stay visible by themselves, as do cards worth seeing unopened.
bool _standsAlone(ToolStepItem s) =>
    s.isRunning ||
    s.category == ToolCategory.plan ||
    s.category == ToolCategory.image ||
    s.category == ToolCategory.media;

/// Collapses consecutive repeated tool calls of the same category into one group.
/// Single calls stay as-is. Reads/edits use the noun "files"; shell calls "commands".
List<Object> groupRepeatedToolEvents(List<TurnEvent> events) {
  final out = <Object>[];
  var i = 0;
  while (i < events.length) {
    final e = events[i];
    if (e is! ToolTurnEvent) {
      out.add(e);
      i++;
      continue;
    }
    final step = e.step;
    if (_standsAlone(step)) {
      out.add(e);
      i++;
      continue;
    }
    final run = <ToolStepItem>[step];
    var j = i + 1;
    while (j < events.length) {
      final next = events[j];
      if (next is! ToolTurnEvent || _standsAlone(next.step)) break;
      run.add(next.step);
      j++;
    }
    final sameKind = run.every((s) => s.category == step.category);
    final cat = sameKind ? step.category : ToolCategory.other;
    if (run.length >= 2) {
      final noun = switch (cat) {
        ToolCategory.shell => 'command',
        ToolCategory.web => 'page',
        ToolCategory.read || ToolCategory.edit => 'file',
        _ => 'step',
      };
      final verb = switch (cat) {
        ToolCategory.read => 'Read',
        ToolCategory.edit => 'Edited',
        ToolCategory.shell => 'Ran',
        ToolCategory.web => 'Fetched',
        _ => 'Used',
      };
      out.add(ToolCallGroup(
        label: cat == ToolCategory.other ? 'Executed ${run.length} tools' : '$verb ${run.length} ${noun}s',
        steps: run,
        category: cat,
      ));
      i = j;
    } else {
      out.add(e);
      i++;
    }
  }
  return out;
}
