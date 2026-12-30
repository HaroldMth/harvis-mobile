import '../protocol/attachments.dart';
import '../protocol/models.dart';

/// Represents a single tool invocation captured inside an assistant turn.
class ToolStepItem {
  final String id;
  final String name;
  final String status; // running | completed | error | streaming
  final String summary;
  final Map<String, dynamic> input;
  final String outputText;
  final String? errorText;
  final String? imageDataUrl;
  final List<String> subCalls;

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
  });

  bool get isRunning => status == 'running' || status == 'streaming';
  bool get isError => status == 'error' || (errorText != null && errorText!.trim().isNotEmpty);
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
  final List<AttachmentRecord> attachments;
  final List<String> errors;
  final ModelRef? model;
  final String? agent;
  final bool running;
  final bool isLast;
  final int? turnStartedAt;
  final int? completedAt;
  final String? outcome;

  const AssistantTurn({
    required super.id,
    required super.created,
    required this.primaryMessageId,
    required this.messageIds,
    required this.reasoningSteps,
    required this.toolSteps,
    required this.textBlocks,
    required this.attachments,
    required this.errors,
    this.model,
    this.agent,
    this.running = false,
    this.isLast = false,
    this.turnStartedAt,
    this.completedAt,
    this.outcome,
  });

  String get fullText => textBlocks.join('\n\n').trim();

  String get speakText => fullText;

  bool get hasTrace => reasoningSteps.isNotEmpty || toolSteps.isNotEmpty;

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
    if (reasoningSteps.isNotEmpty) {
      final line = _firstLine(reasoningSteps.last, fallback: '');
      if (line.isNotEmpty) return line;
    }
    if (toolSteps.isNotEmpty) {
      final n = toolSteps.length;
      return '$n step${n == 1 ? '' : 's'} · ${toolSteps.last.summary}';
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
      final attachments = <AttachmentRecord>[];
      final seenAttIds = <String>{};
      final errors = <String>[];
      ModelRef? model;
      String? agent;
      int? completedAt;
      String? outcome;

      for (final m in buf) {
        if (m.id.isNotEmpty) messageIds.add(m.id);
        if (m.model != null) model = m.model;
        if (m.agent != null && m.agent!.isNotEmpty) agent = m.agent;
        if (m.completed != null) completedAt = m.completed;

        if (m.type == 'idle') {
          if (m.outcome != null && m.outcome != 'succeeded') {
            outcome = m.outcome;
            final detail = (m.summary ?? m.text).trim();
            if (detail.isNotEmpty) errors.add(detail);
          }
          continue;
        }
        if (m.type == 'synthetic' || m.type == 'system') {
          if (m.text.trim().isNotEmpty) reasoningSteps.add(m.text.trim());
          continue;
        }
        if (m.errorText != null && m.errorText!.trim().isNotEmpty) {
          errors.add(m.errorText!.trim());
        }

        for (final part in m.content) {
          if (part.type == 'reasoning') {
            final t = part.text.trim();
            if (t.isNotEmpty) reasoningSteps.add(t);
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
                  subCalls.add(toolName);
                  // Also check attachment summaries if tool is harvis_send_attachment
                }
              }
            }
            final name = part.name ?? 'tool';
            toolSteps.add(
              ToolStepItem(
                id: part.toolId ?? '${m.id}_tool_${toolSteps.length}',
                name: name,
                status: ts?.status ?? 'completed',
                summary: _toolSummary(name, ts?.input ?? const {}, subCalls),
                input: ts?.input ?? const {},
                outputText: stripAttachmentMarkers(rawOut),
                errorText: ts?.errorText,
                imageDataUrl: ts?.imageDataUrl,
                subCalls: subCalls,
              ),
            );
          } else {
            // Text part
            for (final att in parseInlineAttachments(part.text)) {
              if (seenAttIds.add(att.id)) attachments.add(att);
            }
            final cleaned = stripAttachmentMarkers(part.text).trim();
            if (cleaned.isNotEmpty) textBlocks.add(cleaned);
          }
        }
      }

      final hasContent = reasoningSteps.isNotEmpty ||
          toolSteps.isNotEmpty ||
          textBlocks.isNotEmpty ||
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
            attachments: attachments,
            errors: errors,
            model: model,
            agent: agent,
            running: isTail && sessionRunning,
            isLast: isTail,
            turnStartedAt: isTail ? turnStartedAt : null,
            completedAt: completedAt,
            outcome: outcome,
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
    if (subCalls.isNotEmpty) {
      return subCalls.map((s) => s.split('.').last).join(', ');
    }
    final cleanName = switch (name) {
      'bash' => 'Shell',
      'read' => 'Read file',
      'edit' => 'Edit file',
      'write' => 'Write file',
      'grep' || 'glob' => 'Search files',
      'websearch' => 'Web search',
      'webfetch' => 'Fetch URL',
      _ => name,
    };
    for (final k in const ['command', 'cmd', 'query', 'path', 'filePath', 'file_path', 'url', 'title', 'pattern', 'description']) {
      final v = input[k];
      if (v is String && v.trim().isNotEmpty) {
        final single = v.trim().replaceAll(RegExp(r'\s+'), ' ');
        final short = single.length > 48 ? '${single.substring(0, 47)}…' : single;
        return '$cleanName · $short';
      }
    }
    return cleanName;
  }
}
