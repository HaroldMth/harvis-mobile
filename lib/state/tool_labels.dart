import 'dart:convert';

/// What kind of work a tool step did. Used for filtering and grouping.
enum ToolCategory { read, edit, shell, web, image, media, plan, other }

class WebResult {
  final String title;
  final String url;
  const WebResult({required this.title, required this.url});
}

class PlanItem {
  final String text;
  final bool done;
  const PlanItem(this.text, this.done);
}

String _base(String path) {
  final clean = path.trim().replaceAll(RegExp(r'[\\/]+$'), '');
  final i = clean.lastIndexOf(RegExp(r'[\\/]'));
  return i < 0 ? clean : clean.substring(i + 1);
}

String _short(Object? value, {int max = 48}) {
  final one = '${value ?? ''}'.trim().replaceAll(RegExp(r'\s+'), ' ');
  return one.length > max ? '${one.substring(0, max - 1)}…' : one;
}

Object? _first(Map<String, dynamic> input, List<String> keys) {
  for (final k in keys) {
    final v = input[k];
    if (v is String && v.trim().isNotEmpty) return v;
    if (v != null && v is! String) return v;
  }
  return null;
}

String? filePathOf(Map<String, dynamic> input) {
  final v = _first(input, const ['filePath', 'file_path', 'path', 'target']);
  return v is String && v.trim().isNotEmpty ? v.trim() : null;
}

String? commandOf(Map<String, dynamic> input) {
  final v = _first(input, const ['command', 'cmd', 'script']);
  return v is String && v.trim().isNotEmpty ? v.trim() : null;
}

/// Category of a tool call, from its name and input.
ToolCategory toolCategory(String name, [Map<String, dynamic> input = const {}]) {
  final n = name.toLowerCase();
  if (n == 'file_op') {
    final op = '${input['action'] ?? input['op'] ?? 'read'}'.toLowerCase();
    if (op.contains('write') || op.contains('edit') || op.contains('move') || op.contains('delete')) return ToolCategory.edit;
    return ToolCategory.read;
  }
  if (const ['read', 'read_file', 'list_dir', 'grep', 'glob', 'glob_files', 'find'].contains(n)) return ToolCategory.read;
  if (const ['edit', 'write', 'apply_patch', 'edit_file', 'write_file', 'patch'].contains(n)) return ToolCategory.edit;
  if (const ['bash', 'shell_exec', 'shell', 'run_tests', 'execute'].contains(n)) return ToolCategory.shell;
  if (const ['webfetch', 'websearch', 'web_search', 'fetch_url', 'browser_fetch', 'open_url'].contains(n)) return ToolCategory.web;
  if (const ['screenshot', 'screenshot_and_analyze', 'analyze_image', 'vdesk_screenshot', 'desktop_look', 'desktop_screenshot'].contains(n)) return ToolCategory.image;
  if (const ['play_song', 'media_control', 'volume_control', 'brightness_control'].contains(n)) return ToolCategory.media;
  if (const ['todowrite', 'todo', 'update_task', 'harvis_create_plan', 'finish'].contains(n)) return ToolCategory.plan;
  return ToolCategory.other;
}

/// A short human label for one tool call, e.g. "Read file.py" or "Ran git status".
/// Unknown tools read "Used NAME" — we never guess what they did.
String toolLabel(String name, [Map<String, dynamic> input = const {}, List<String> subCalls = const []]) {
  final n = name.toLowerCase();
  final path = filePathOf(input);
  final cmd = commandOf(input);

  if (subCalls.isNotEmpty) {
    return 'Used ${subCalls.length} tool${subCalls.length == 1 ? '' : 's'}: ${subCalls.take(3).join(', ')}';
  }

  switch (n) {
    case 'read':
    case 'read_file':
      return path == null ? 'Read file' : 'Read ${_base(path)}';
    case 'file_op':
      final op = '${input['action'] ?? input['op'] ?? 'read'}'.toLowerCase();
      if (op.contains('write')) return path == null ? 'Wrote file' : 'Wrote ${_base(path)}';
      if (op.contains('move')) return path == null ? 'Moved file' : 'Moved ${_base(path)}';
      if (op.contains('delete')) return path == null ? 'Deleted file' : 'Deleted ${_base(path)}';
      if (op.contains('edit')) return path == null ? 'Edited file' : 'Edited ${_base(path)}';
      return path == null ? 'Read file' : 'Read ${_base(path)}';
    case 'bash':
    case 'shell':
    case 'shell_exec':
      return cmd == null ? 'Ran shell command' : 'Ran ${_short(cmd)}';
    case 'run_tests':
      return cmd == null ? 'Ran tests' : 'Ran tests: ${_short(cmd)}';
    case 'execute':
      return cmd == null ? 'Ran script' : 'Ran script ${_short(cmd)}';
    case 'edit':
    case 'edit_file':
      return path == null ? 'Edited file' : 'Edited ${_base(path)}';
    case 'write':
    case 'write_file':
      return path == null ? 'Wrote file' : 'Wrote ${_base(path)}';
    case 'apply_patch':
    case 'patch':
      return 'Applied patch';
    case 'grep':
      final q = _first(input, const ['pattern', 'query']);
      return q == null ? 'Searched files' : 'Searched ${_short(q, max: 36)}';
    case 'glob':
    case 'glob_files':
    case 'find':
      final q = _first(input, const ['pattern', 'query', 'path']);
      return q == null ? 'Searched files' : 'Searched ${_short(q, max: 36)}';
    case 'list_dir':
      final p = path ?? _first(input, const ['dir', 'directory']);
      return p == null ? 'Listed files' : 'Listed ${_base('$p')}';
    case 'webfetch':
    case 'fetch_url':
      final u = _first(input, const ['url']);
      return u == null ? 'Fetched page' : 'Fetched ${_short(u, max: 40)}';
    case 'browser_fetch':
      final u = _first(input, const ['url']);
      return u == null ? 'Browsed page' : 'Browsed ${_short(u, max: 40)}';
    case 'websearch':
    case 'web_search':
      final q = _first(input, const ['query', 'q']);
      return q == null ? 'Searched web' : 'Searched web: ${_short(q, max: 36)}';
    case 'open_url':
      final u = _first(input, const ['url']);
      return u == null ? 'Opened URL' : 'Opened ${_short(u, max: 40)}';
    case 'task':
    case 'spawn_subagent':
      final a = _first(input, const ['agent', 'name', 'description']);
      return a == null ? 'Ran subagent' : 'Subagent ${_short(a, max: 30)}';
    case 'todowrite':
    case 'todo':
    case 'update_task':
      return 'Updated plan';
    case 'harvis_create_plan':
      return 'Created plan';
    case 'finish':
      return 'Finished task';
    case 'screenshot':
    case 'vdesk_screenshot':
      return 'Took screenshot';
    case 'screenshot_and_analyze':
      return 'Looked at screen';
    case 'analyze_image':
      return 'Analyzed image';
    case 'desktop_look':
      return 'Looked at desktop';
    case 'desktop_aim':
    case 'desktop_click':
    case 'desktop_click_text':
    case 'desktop_click_icon':
    case 'desktop_click_element':
      return 'Clicked on desktop';
    case 'desktop_type':
      return 'Typed on desktop';
    case 'desktop_press_keys':
      return 'Pressed keys on desktop';
    case 'desktop_focus':
      return 'Focused window';
    case 'desktop_scroll':
      return 'Scrolled desktop';
    case 'desktop_find':
    case 'desktop_locate_text':
      return 'Found text on screen';
    case 'desktop_screen_info':
      return 'Read screen info';
    case 'open_app':
      final a = _first(input, const ['name', 'app']);
      return a == null ? 'Opened app' : 'Opened ${_short(a, max: 30)}';
    case 'close_app':
      final a = _first(input, const ['name', 'app']);
      return a == null ? 'Closed app' : 'Closed ${_short(a, max: 30)}';
    case 'play_song':
      final a = _first(input, const ['query', 'song', 'title']);
      return a == null ? 'Played music' : 'Played ${_short(a, max: 34)}';
    case 'media_control':
      final a = _first(input, const ['action', 'command']);
      return a == null ? 'Controlled media' : 'Media ${_short(a, max: 20)}';
    case 'volume_control':
      final a = _first(input, const ['action', 'command']);
      return a == null ? 'Adjusted volume' : 'Volume ${_short(a, max: 20)}';
    case 'brightness_control':
      final a = _first(input, const ['action', 'command']);
      return a == null ? 'Adjusted brightness' : 'Brightness ${_short(a, max: 20)}';
    case 'system_info':
      return 'Checked system info';
    case 'battery_status':
      return 'Checked battery';
    case 'weather':
      return 'Checked weather';
    case 'notify':
      return 'Showed notification';
    case 'timer':
      return 'Used timer';
    case 'clipboard':
      return 'Used clipboard';
    case 'send_telegram':
    case 'send_email':
      return 'Sent message';
    case 'ask_telegram':
      return 'Asked on Telegram';
    case 'check_emails':
      return 'Checked email';
    case 'harvis_send_attachment':
      final t = _first(input, const ['title', 'file_path']);
      return t == null ? 'Sent attachment' : 'Attached ${_short(t, max: 34)}';
    case 'mobile_pairing':
      return 'Made pairing code';
    case 'vdesk_start':
    case 'vdesk_stop':
    case 'vdesk_set_mode':
    case 'vdesk_open_app':
    case 'vdesk_click':
    case 'vdesk_type':
    case 'vdesk_press_keys':
    case 'vdesk_scroll':
    case 'vdesk_record_clip':
    case 'vdesk_status':
      return 'Virtual desktop ${n.substring(5).replaceAll('_', ' ')}';
    case 'self_improvement_log':
      return 'Wrote self-improvement log';
    case 'session_manager':
      return 'Managed session';
    case 'question':
      return 'Asked a question';
    case 'skill':
      return 'Used skill';
    case 'thought':
      return 'Thought';
    default:
      return 'Used $name';
  }
}

/// Key used by ToolIcon to pick a monochrome icon.
String toolIconKey(String name) {
  final n = name.toLowerCase();
  switch (n) {
    case 'read':
    case 'read_file':
    case 'file_op':
    case 'list_dir':
      return 'read';
    case 'edit':
    case 'edit_file':
    case 'write':
    case 'write_file':
    case 'apply_patch':
    case 'patch':
      return 'edit';
    case 'bash':
    case 'shell':
    case 'shell_exec':
    case 'execute':
    case 'run_tests':
      return 'shell';
    case 'grep':
    case 'glob':
    case 'glob_files':
    case 'find':
      return 'search';
    case 'webfetch':
    case 'fetch_url':
    case 'open_url':
      return 'link';
    case 'websearch':
    case 'web_search':
    case 'browser_fetch':
      return 'globe';
    case 'task':
    case 'spawn_subagent':
      return 'bot';
    case 'todowrite':
    case 'todo':
    case 'update_task':
    case 'harvis_create_plan':
      return 'plan';
    case 'screenshot':
    case 'screenshot_and_analyze':
    case 'analyze_image':
    case 'vdesk_screenshot':
      return 'image';
    case 'play_song':
    case 'media_control':
      return 'media';
    case 'volume_control':
      return 'volume';
    case 'brightness_control':
      return 'brightness';
    case 'desktop_look':
    case 'desktop_aim':
    case 'desktop_click':
    case 'desktop_click_text':
    case 'desktop_click_icon':
    case 'desktop_click_element':
    case 'desktop_type':
    case 'desktop_press_keys':
    case 'desktop_focus':
    case 'desktop_scroll':
    case 'desktop_find':
    case 'desktop_locate_text':
    case 'desktop_screen_info':
    case 'vdesk_start':
    case 'vdesk_stop':
    case 'vdesk_click':
    case 'vdesk_type':
    case 'vdesk_press_keys':
    case 'vdesk_scroll':
    case 'vdesk_record_clip':
      return 'desktop';
    case 'open_app':
    case 'close_app':
      return 'app';
    case 'weather':
      return 'weather';
    case 'system_info':
    case 'battery_status':
      return 'info';
    case 'notify':
    case 'send_telegram':
    case 'send_email':
    case 'ask_telegram':
      return 'send';
    case 'timer':
      return 'timer';
    case 'clipboard':
      return 'copy';
    case 'harvis_send_attachment':
      return 'attachment';
    case 'mobile_pairing':
      return 'qr';
    case 'thought':
      return 'thought';
    default:
      return 'box';
  }
}

/// Verb used when several identical calls are grouped, e.g. "Read 6 files".
String groupVerb(String name) {
  switch (toolCategory(name)) {
    case ToolCategory.read:
      return 'Read';
    case ToolCategory.edit:
      return 'Edited';
    case ToolCategory.shell:
      return 'Ran';
    case ToolCategory.web:
      return 'Fetched';
    case ToolCategory.image:
      return 'Took screenshots';
    case ToolCategory.media:
      return 'Controlled';
    case ToolCategory.plan:
      return 'Updated plans';
    case ToolCategory.other:
      return 'Used';
  }
}

/// Turns the tool output into a plain first reason, for the error card.
String plainErrorText(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return 'The step failed.';
  for (final line in text.split('\n')) {
    final l = line.trim();
    if (l.isEmpty) continue;
    if (l.startsWith('at ') || l.startsWith('File "') || l.startsWith('Traceback') || l == '{' || l == '}') continue;
    if (l.startsWith('Caused by') && l.length <= 8) continue;
    var clean = l.replaceFirst(RegExp(r'^(?:Error|Exception|ToolError|Failed):\s*', caseSensitive: false), '');
    clean = clean.replaceAll(RegExp(r'^\{?"?message"?\s*:\s*"?'), '').replaceAll(RegExp(r'"?\}?$'), '');
    if (clean.trim().isEmpty) continue;
    return clean.trim().length > 180 ? '${clean.trim().substring(0, 179)}…' : clean.trim();
  }
  return text.length > 180 ? '${text.substring(0, 179)}…' : text;
}

List<WebResult> extractWebResults(String name, String output, Map<String, dynamic> input) {
  if (toolCategory(name, input) != ToolCategory.web) return const [];
  final results = <WebResult>[];
  final seen = <String>{};
  void add(String url, [String title = '']) {
    final u = url.trim();
    if (u.isEmpty || !u.startsWith('http') || !seen.add(u)) return;
    results.add(WebResult(title: title.trim().isEmpty ? u : title.trim(), url: u));
  }

  // Structured JSON output: a list or an object with results/items/links.
  final trimmed = output.trim();
  for (final start in [trimmed.indexOf('['), trimmed.indexOf('{')]) {
    if (start < 0) continue;
    try {
      final end = start == trimmed.indexOf('[') ? trimmed.lastIndexOf(']') : trimmed.lastIndexOf('}');
      if (end <= start) continue;
      final decoded = jsonDecode(trimmed.substring(start, end + 1));
      final list = decoded is List ? decoded : (decoded is Map ? (decoded['results'] ?? decoded['items'] ?? decoded['links']) : null);
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            final url = item['url'] ?? item['link'] ?? item['href'];
            final title = item['title'] ?? item['name'] ?? item['text'];
            if (url is String) add(url, title is String ? title : '');
          } else if (item is String) {
            add(item);
          }
        }
      }
    } catch (_) {}
    if (results.isNotEmpty) break;
  }
  // Markdown links: [Title](https://...)
  for (final m in RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)').allMatches(output)) {
    add(m.group(2)!, m.group(1)!);
  }
  // Bare URLs in output.
  for (final m in RegExp(r'https?://[^\s<>")\]]+').allMatches(output)) {
    add(m.group(0)!);
  }
  if (results.isEmpty) {
    final url = _first(input, const ['url']);
    if (url is String) add(url, 'Opened page');
  }
  return results;
}

typedef EditLine = ({String text, int kind}); // 1 added, -1 removed, 0 plain

List<EditLine> _split(Object? v, int kind) =>
    v is String && v.isNotEmpty ? [for (final l in v.trimRight().split('\n')) (text: l, kind: kind)] : const [];

/// Changed lines taken from the tool input (edit, write, apply_patch, file_op).
List<EditLine> stepChanges(ToolStepItemLike s) {
  final i = s.input;
  switch (s.name.toLowerCase()) {
    case 'edit':
    case 'edit_file':
      return [..._split(i['oldString'] ?? i['old_string'] ?? i['old'], -1), ..._split(i['newString'] ?? i['new_string'] ?? i['new'], 1)];
    case 'write':
    case 'write_file':
      return _split(i['content'], 1);
    case 'file_op':
      final op = '${i['action'] ?? i['op'] ?? ''}'.toLowerCase();
      if (op.contains('write')) return _split(i['content'], 1);
      if (op.contains('edit')) {
        return [..._split(i['oldString'] ?? i['old_string'] ?? i['old'], -1), ..._split(i['newString'] ?? i['new_string'] ?? i['new'], 1)];
      }
      return const [];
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

/// Minimal interface [stepChanges] needs, so this file stays free of UI imports.
abstract class ToolStepItemLike {
  String get name;
  Map<String, dynamic> get input;
}

List<PlanItem> extractPlanFromStep(String name, String output, Map<String, dynamic> input) {
  final n = name.toLowerCase();
  if (toolCategory(name, input) != ToolCategory.plan) return const [];
  if (n == 'finish') return const [];
  final list = input['todos'] ?? input['items'];
  final out = <PlanItem>[];
  if (list is List) {
    for (final item in list) {
      if (item is Map) {
        final text = '${item['content'] ?? item['title'] ?? item['text'] ?? ''}'.trim();
        if (text.isEmpty) continue;
        final status = '${item['status'] ?? (item['completed'] == true ? 'completed' : 'pending')}'.toLowerCase();
        out.add(PlanItem(text, status == 'completed' || status == 'done' || status == 'cancelled'));
      } else if (item is String && item.trim().isNotEmpty) {
        out.add(PlanItem(item.trim(), false));
      }
    }
  }
  if (out.isEmpty) {
    final source = '${input['content'] ?? ''}\n$output';
    for (final line in source.split('\n')) {
      final m = RegExp(r'^\s*[-*+]\s+\[([ xX])\]\s+(.+)$').firstMatch(line);
      if (m != null) out.add(PlanItem(m.group(2)!.trim(), m.group(1)!.toLowerCase() == 'x'));
    }
  }
  return out;
}

/// "Read file.py" becomes "Reading file.py" while the call is still running.
String inProgressLabel(String label) {
  const verbs = {
    'Read': 'Reading', 'Wrote': 'Writing', 'Edited': 'Editing', 'Moved': 'Moving',
    'Deleted': 'Deleting', 'Ran': 'Running', 'Applied': 'Applying', 'Searched': 'Searching',
    'Listed': 'Listing', 'Fetched': 'Fetching', 'Browsed': 'Browsing', 'Opened': 'Opening',
    'Created': 'Creating', 'Updated': 'Updating', 'Used': 'Using', 'Played': 'Playing',
    'Set': 'Setting', 'Took': 'Taking', 'Sent': 'Sending', 'Closed': 'Closing',
  };
  final space = label.indexOf(' ');
  final first = space < 0 ? label : label.substring(0, space);
  final now = verbs[first];
  return now == null ? label : '$now${label.substring(first.length)}';
}
