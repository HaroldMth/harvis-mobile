import 'dart:convert';

import 'models.dart';

/// Shared attachment-card and virtual-desktop models for HARVIS Mobile.
///
/// Mirrors the desktop contract in `brain/attachments.py` and
/// `brain/virtual_desktop.py`.
class AttachmentButton {
  final String label;
  final String prompt;
  final String style; // primary | secondary | danger
  final bool confirm;
  const AttachmentButton({
    required this.label,
    required this.prompt,
    this.style = 'secondary',
    this.confirm = false,
  });

  factory AttachmentButton.fromJson(Map<String, dynamic> j) => AttachmentButton(
        label: '${j['label'] ?? ''}',
        prompt: '${j['prompt'] ?? ''}',
        style: '${j['style'] ?? 'secondary'}',
        confirm: j['confirm'] == true,
      );

  bool get isPrimary => style == 'primary';
}

class AttachmentRecord {
  final String id;
  final String filePath;
  final String title;
  final String summary;
  final String kind;
  final String mime;
  final int size;
  final List<AttachmentButton> buttons;
  final double created;
  final String originSession;
  const AttachmentRecord({
    required this.id,
    required this.filePath,
    this.title = '',
    this.summary = '',
    this.kind = 'fallback',
    this.mime = 'application/octet-stream',
    this.size = 0,
    this.buttons = const [],
    this.created = 0,
    this.originSession = '',
  });

  factory AttachmentRecord.fromJson(Map<String, dynamic> j) {
    final origin = j['origin'] is Map ? Map<String, dynamic>.from(j['origin'] as Map) : const <String, dynamic>{};
    return AttachmentRecord(
      id: '${j['id'] ?? ''}',
      filePath: '${j['file_path'] ?? j['path'] ?? ''}',
      title: '${j['title'] ?? ''}',
      summary: '${j['summary'] ?? ''}',
      kind: '${j['kind'] ?? 'fallback'}',
      mime: '${j['mime'] ?? 'application/octet-stream'}',
      size: (j['size'] as num?)?.toInt() ?? 0,
      created: (j['created'] as num?)?.toDouble() ?? 0,
      originSession: '${origin['session'] ?? ''}',
      buttons: ((j['buttons'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => AttachmentButton.fromJson(Map<String, dynamic>.from(e)))
          .where((b) => b.label.trim().isNotEmpty && b.prompt.trim().isNotEmpty)
          .take(2)
          .toList(),
    );
  }
}

const String attachmentMarker = 'HARVIS_ATTACHMENT:';

/// Extracts every valid `HARVIS_ATTACHMENT:{...}` card embedded in [rawText]
/// (0..N cards, deduplicated by `id`), including JSON-escaped payloads wrapped
/// inside OpenCode Code Mode `execute` outputs.
List<AttachmentRecord> parseInlineAttachments(String rawText) {
  if (!rawText.contains(attachmentMarker)) return const [];
  final out = <AttachmentRecord>[];
  final seen = <String>{};
  var searchFrom = 0;
  while (searchFrom < rawText.length) {
    final idx = rawText.indexOf(attachmentMarker, searchFrom);
    if (idx < 0) break;
    var jsonStart = idx + attachmentMarker.length;
    while (jsonStart < rawText.length && (rawText[jsonStart] == ' ' || rawText[jsonStart] == '\t')) {
      jsonStart++;
    }
    if (jsonStart < rawText.length && rawText[jsonStart] == '{') {
      final escaped = rawText.startsWith(r'{\"', jsonStart);
      final slice = _extractBalancedJson(rawText, jsonStart, escaped);
      if (slice != null) {
        try {
          final jsonSrc = escaped ? _unescapeEmbeddedJson(slice) : slice;
          final decoded = jsonDecode(jsonSrc);
          if (decoded is Map) {
            final rec = AttachmentRecord.fromJson(Map<String, dynamic>.from(decoded));
            final key = rec.id.isNotEmpty ? rec.id : '${rec.filePath}|${rec.title}';
            if (key.isNotEmpty && seen.add(key)) {
              out.add(rec);
            }
          }
        } catch (_) {
          // Ignore partial / malformed JSON fragments while streaming
        }
      }
    }
    searchFrom = jsonStart + 1;
  }
  return out;
}

String _unescapeEmbeddedJson(String raw) {
  try {
    final decoded = jsonDecode('"$raw"');
    if (decoded is String) return decoded;
  } catch (_) {}
  return raw
      .replaceAll(r'\"', '"')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\t', '\t')
      .replaceAll(r'\\', r'\');
}

String? _extractBalancedJson(String text, int braceStart, bool escaped) {
  var depth = 0;
  var inString = false;
  var i = braceStart;
  while (i < text.length) {
    final ch = text[i];
    if (escaped) {
      if (ch == r'\' && i + 1 < text.length && text[i + 1] == '"') {
        inString = !inString;
        i += 2;
        continue;
      }
      if (ch == r'\' && i + 1 < text.length) {
        i += 2;
        continue;
      }
    } else {
      if (ch == r'\' && inString && i + 1 < text.length) {
        i += 2;
        continue;
      }
      if (ch == '"') {
        inString = !inString;
        i++;
        continue;
      }
    }
    if (!inString) {
      if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          return text.substring(braceStart, i + 1);
        }
      }
    }
    i++;
  }
  return null;
}

/// Removes ASCII box card previews and `HARVIS_ATTACHMENT:{...}` lines from
/// visible tool output / markdown text.
String stripAttachmentMarkers(String rawText) {
  if (!rawText.contains(attachmentMarker)) return rawText;
  final kept = <String>[];
  final lines = rawText.split('\n');
  for (final line in lines) {
    if (line.contains(attachmentMarker)) {
      while (kept.isNotEmpty &&
          (kept.last.startsWith('│') || kept.last.startsWith('╭─') || kept.last.startsWith('╰─'))) {
        kept.removeLast();
      }
      continue;
    }
    kept.add(line);
  }
  return kept.join('\n').trim();
}

String _inferKindFromPath(String filePath) {
  final lower = filePath.toLowerCase();
  if (lower.endsWith('.md') || lower.endsWith('.markdown')) return 'markdown';
  if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.webp') || lower.endsWith('.gif')) {
    return 'image';
  }
  if (lower.endsWith('.patch') || lower.endsWith('.diff')) return 'diff';
  if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'html';
  if (lower.endsWith('.pdf')) return 'pdf';
  if (lower.endsWith('.json') || lower.endsWith('.jsonl')) return 'json';
  if (lower.endsWith('.csv')) return 'csv';
  if (lower.endsWith('.txt') || lower.endsWith('.log')) return 'text';
  if (lower.endsWith('.py') || lower.endsWith('.dart') || lower.endsWith('.ts') || lower.endsWith('.tsx') || lower.endsWith('.js') || lower.endsWith('.sh') || lower.endsWith('.yaml') || lower.endsWith('.yml')) {
    return 'code';
  }
  return 'fallback';
}

/// Extracts all attachments referenced inside a single [ContentPart], checking
/// both inline `HARVIS_ATTACHMENT:` markers and Code Mode `metadata.toolCalls`.
List<AttachmentRecord> extractPartAttachments(ContentPart part) {
  if (part.type == 'tool') {
    final ts = part.toolState;
    final out = <AttachmentRecord>[];
    final seenIds = <String>{};
    final seenPaths = <String>{};

    void addRec(AttachmentRecord rec) {
      final pathKey = '${rec.filePath}|${rec.title}';
      if (rec.id.isNotEmpty && !seenIds.add(rec.id)) return;
      if (rec.filePath.isNotEmpty && !seenPaths.add(pathKey)) return;
      out.add(rec);
    }

    for (final rec in parseInlineAttachments(ts?.outputText ?? '')) {
      addRec(rec);
    }
    final calls = ts?.metadata['toolCalls'];
    if (calls is List) {
      for (final item in calls) {
        if (item is! Map) continue;
        final toolName = '${item['tool'] ?? ''}';
        if (!toolName.endsWith('harvis_send_attachment') || item['status'] != 'completed') continue;
        final inp = item['input'];
        if (inp is! Map) continue;
        final filePath = '${inp['file_path'] ?? ''}'.trim();
        if (filePath.isEmpty) continue;
        final fallbackTitle = filePath.split('/').last;
        final titleRaw = '${inp['title'] ?? ''}'.trim();
        final kindRaw = '${inp['kind'] ?? ''}'.trim();
        addRec(
          AttachmentRecord.fromJson({
            'id': '',
            'file_path': filePath,
            'title': titleRaw.isEmpty ? fallbackTitle : titleRaw,
            'summary': '${inp['summary'] ?? ''}',
            'kind': kindRaw.isEmpty || kindRaw == 'auto' ? _inferKindFromPath(filePath) : kindRaw,
            'buttons': inp['buttons'] is List ? inp['buttons'] : const [],
          }),
        );
      }
    }
    return out;
  }
  if (part.type == 'text' && part.text.contains(attachmentMarker)) {
    return parseInlineAttachments(part.text);
  }
  return const [];
}

class AttachmentView {
  final String id;
  final String kind;
  final String title;
  final String summary;
  final String mime;
  final int size;
  final String path;
  final Map<String, dynamic> viewer;
  const AttachmentView({
    required this.id,
    required this.kind,
    this.title = '',
    this.summary = '',
    this.mime = 'application/octet-stream',
    this.size = 0,
    this.path = '',
    this.viewer = const {},
  });

  factory AttachmentView.fromJson(Map<String, dynamic> j) => AttachmentView(
        id: '${j['id'] ?? ''}',
        kind: '${j['kind'] ?? 'fallback'}',
        title: '${j['title'] ?? ''}',
        summary: '${j['summary'] ?? ''}',
        mime: '${j['mime'] ?? 'application/octet-stream'}',
        size: (j['size'] as num?)?.toInt() ?? 0,
        path: '${j['path'] ?? ''}',
        viewer: Map<String, dynamic>.from((j['viewer'] as Map?) ?? const {}),
      );
}

/// Isolated virtual desktop state (`/companion/vdesk/status`).
class VDeskStatus {
  final bool running;
  final String mode; // read_only | interactive
  final String backend;
  final int width;
  final int height;
  final int viewers;
  final bool streaming;
  final String error;
  const VDeskStatus({
    this.running = false,
    this.mode = 'read_only',
    this.backend = 'playwright',
    this.width = 1280,
    this.height = 800,
    this.viewers = 0,
    this.streaming = false,
    this.error = '',
  });

  factory VDeskStatus.fromJson(Map<String, dynamic> j) => VDeskStatus(
        running: j['running'] == true,
        mode: '${j['mode'] ?? 'read_only'}',
        backend: '${j['backend'] ?? 'playwright'}',
        width: (j['width'] as num?)?.toInt() ?? 1280,
        height: (j['height'] as num?)?.toInt() ?? 800,
        viewers: (j['viewers'] as num?)?.toInt() ?? 0,
        streaming: j['streaming'] == true,
        error: '${j['error'] ?? ''}',
      );

  bool get readOnly => mode != 'interactive';
}
