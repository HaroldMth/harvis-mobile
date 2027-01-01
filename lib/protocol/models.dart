// Typed models for the OpenCode server protocol (see protocol group contracts).
// All decoders are permissive: unknown fields are ignored, missing optional
// fields become null so that a newer server does not crash the client.

int _int(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

double _dbl(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

String _str(dynamic v, [String fallback = '']) => v is String ? v : (v == null ? fallback : '$v');

Map<String, dynamic> asMap(dynamic v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, dynamic>{};

List<dynamic> asList(dynamic v) => v is List ? v : const [];

bool _bool(dynamic v, [bool fallback = false]) => v is bool ? v : fallback;

class ServerInfo {
  final String version;
  final int pid;
  final String hostname;
  final List<String> urls;
  final String tmpPath;
  final bool persistentPty;

  const ServerInfo({
    required this.version,
    this.pid = 0,
    this.hostname = '',
    this.urls = const [],
    this.tmpPath = '',
    this.persistentPty = false,
  });

  factory ServerInfo.fromJson(Map<String, dynamic> j) => ServerInfo(
        version: _str(j['version']),
        pid: _int(j['pid']),
        hostname: _str(j['hostname']),
        urls: asList(j['urls']).map((e) => _str(e)).toList(),
        tmpPath: _str(asMap(j['paths'])['tmp']),
        persistentPty: _bool(asMap(j['capabilities'])['persistentPty']),
      );
}

class PairingCode {
  final String code;
  final int expiresIn;
  const PairingCode(this.code, this.expiresIn);
  factory PairingCode.fromJson(Map<String, dynamic> j) =>
      PairingCode(_str(j['code']), _int(j['expires_in'], 60));
}

class ModelRef {
  final String id;
  final String providerID;
  final String? variant;
  const ModelRef({required this.id, required this.providerID, this.variant});

  factory ModelRef.fromJson(dynamic v) {
    final m = asMap(v);
    return ModelRef(
      id: _str(m['id']),
      providerID: _str(m['providerID']),
      variant: m['variant'] == null ? null : _str(m['variant']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'providerID': providerID,
        if (variant != null) 'variant': variant,
      };

  String get ref =>
      '$providerID/$id${variant == null || variant!.isEmpty ? '' : '#$variant'}';

  String get short => variant == null || variant == 'default' ? id : '$id · $variant';

  static ModelRef? tryParse(String input) {
    final slash = input.indexOf('/');
    if (slash <= 0) return null;
    final provider = input.substring(0, slash);
    final rest = input.substring(slash + 1);
    final hash = rest.indexOf('#');
    if (hash < 0) return ModelRef(id: rest, providerID: provider);
    return ModelRef(
      id: rest.substring(0, hash),
      providerID: provider,
      variant: rest.substring(hash + 1),
    );
  }

  ModelRef copyWith({String? id, String? providerID, String? variant}) =>
      ModelRef(
        id: id ?? this.id,
        providerID: providerID ?? this.providerID,
        variant: variant ?? this.variant,
      );

  @override
  bool operator ==(Object other) =>
      other is ModelRef &&
      other.id == id &&
      other.providerID == providerID &&
      other.variant == variant;

  @override
  int get hashCode => Object.hash(id, providerID, variant);

  @override
  String toString() => ref;
}

class TokenUsage {
  final int input;
  final int output;
  final int reasoning;
  final int cacheRead;
  final int cacheWrite;
  const TokenUsage({
    this.input = 0,
    this.output = 0,
    this.reasoning = 0,
    this.cacheRead = 0,
    this.cacheWrite = 0,
  });

  factory TokenUsage.fromJson(dynamic v) {
    final m = asMap(v);
    final cache = asMap(m['cache']);
    return TokenUsage(
      input: _int(m['input']),
      output: _int(m['output']),
      reasoning: _int(m['reasoning']),
      cacheRead: _int(cache['read']),
      cacheWrite: _int(cache['write']),
    );
  }

  Map<String, dynamic> toJson() => {
        'input': input,
        'output': output,
        'reasoning': reasoning,
        'cache': {'read': cacheRead, 'write': cacheWrite},
      };

  int get total => input + output + reasoning + cacheRead + cacheWrite;
}

class SessionTimes {
  final int created;
  final int updated;
  final int? busy;
  final int? idle;
  final int? viewed;
  const SessionTimes({
    this.created = 0,
    this.updated = 0,
    this.busy,
    this.idle,
    this.viewed,
  });

  factory SessionTimes.fromJson(dynamic v) {
    final m = asMap(v);
    return SessionTimes(
      created: _int(m['created']),
      updated: _int(m['updated']),
      busy: m['busy'] == null ? null : _int(m['busy']),
      idle: m['idle'] == null ? null : _int(m['idle']),
      viewed: m['viewed'] == null ? null : _int(m['viewed']),
    );
  }

  Map<String, dynamic> toJson() => {
        'created': created,
        'updated': updated,
        if (busy != null) 'busy': busy,
        if (idle != null) 'idle': idle,
        if (viewed != null) 'viewed': viewed,
      };
}

class SessionInfo {
  final String id;
  final String projectID;
  final String? parentID;
  final String? agent;
  final ModelRef? model;
  final double cost;
  final TokenUsage tokens;
  final String title;
  final String? outcome;
  final bool archived;
  final SessionTimes time;
  final String directory;
  final Map<String, dynamic> metadata;

  const SessionInfo({
    required this.id,
    this.projectID = '',
    this.parentID,
    this.agent,
    this.model,
    this.cost = 0,
    this.tokens = const TokenUsage(),
    this.title = '',
    this.outcome,
    this.archived = false,
    this.time = const SessionTimes(),
    this.directory = '',
    this.metadata = const {},
  });

  factory SessionInfo.fromJson(Map<String, dynamic> j) {
    final loc = asMap(j['location']);
    final meta = asMap(j['metadata']);
    return SessionInfo(
      id: _str(j['id']),
      projectID: _str(j['projectID']),
      parentID: j['parentID'] == null ? null : _str(j['parentID']),
      agent: j['agent'] == null ? null : _str(j['agent']),
      model: j['model'] == null ? null : ModelRef.fromJson(j['model']),
      cost: _dbl(j['cost']),
      tokens: TokenUsage.fromJson(j['tokens']),
      title: _str(j['title']),
      outcome: j['outcome'] == null ? null : _str(j['outcome']),
      archived: _bool(j['archived']) || _bool(meta['archived']),
      time: SessionTimes.fromJson(j['time']),
      directory: _str(loc['directory']),
      metadata: meta,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectID': projectID,
        if (parentID != null) 'parentID': parentID,
        if (agent != null) 'agent': agent,
        if (model != null) 'model': model!.toJson(),
        'cost': cost,
        'tokens': tokens.toJson(),
        'title': title,
        if (outcome != null) 'outcome': outcome,
        if (archived) 'archived': true,
        'time': time.toJson(),
        'location': {'directory': directory},
      };

  SessionInfo copyWith({
    String? title,
    bool? archived,
    String? agent,
    ModelRef? model,
    TokenUsage? tokens,
    double? cost,
    SessionTimes? time,
    String? outcome,
    String? directory,
  }) =>
      SessionInfo(
        id: id,
        projectID: projectID,
        parentID: parentID,
        agent: agent ?? this.agent,
        model: model ?? this.model,
        cost: cost ?? this.cost,
        tokens: tokens ?? this.tokens,
        title: title ?? this.title,
        outcome: outcome ?? this.outcome,
        archived: archived ?? this.archived,
        time: time ?? this.time,
        directory: directory ?? this.directory,
        metadata: metadata,
      );

  String get displayTitle => title.trim().isEmpty ? 'Untitled session' : title;
}

/// A file or image attached to a prompt (wire shape: {uri, name, mime...}).
class PromptFile {
  final String uri;
  final String? name;
  final String? mime;
  const PromptFile({required this.uri, this.name, this.mime});

  Map<String, dynamic> toJson() => {
        'uri': uri,
        if (name != null) 'name': name,
        if (mime != null) 'mime': mime,
      };

  bool get isImage {
    final m = (mime ?? '').toLowerCase();
    if (m.startsWith('image/')) return true;
    final u = uri.toLowerCase();
    return u.endsWith('.png') || u.endsWith('.jpg') || u.endsWith('.jpeg') || u.endsWith('.webp') || u.endsWith('.gif');
  }

  bool get isAudio {
    final m = (mime ?? '').toLowerCase();
    if (m.startsWith('audio/')) return true;
    return uri.startsWith('data:audio/');
  }
}

/// One piece of assistant content: text, reasoning (thinking), or tool call.
class ToolState {
  final String status; // streaming | running | completed | error
  final String inputText;
  final Map<String, dynamic> input;
  final Map<String, dynamic> metadata;
  final List<Map<String, dynamic>> content;
  final String? errorText;
  final int? created;
  final int? completed;

  const ToolState({
    this.status = 'running',
    this.inputText = '',
    this.input = const {},
    this.metadata = const {},
    this.content = const [],
    this.errorText,
    this.created,
    this.completed,
  });

  factory ToolState.fromJson(dynamic v) {
    final m = asMap(v);
    final err = m['error'];
    String? errText;
    if (err != null) {
      errText = err is String ? err : _str(asMap(err)['message'], _str(asMap(err)['name'], 'Tool failed'));
    }
    final time = asMap(m['time']);
    final meta = m['metadata'] is Map ? asMap(m['metadata']) : const <String, dynamic>{};
    final created = m['created'] ?? meta['created'] ?? time['created'] ?? time['start'];
    final completed = m['completed'] ?? meta['completed'] ?? time['completed'] ?? time['end'];
    return ToolState(
      status: _str(m['status'], 'running'),
      inputText: _str(m['input']),
      input: m['input'] is Map ? asMap(m['input']) : const {},
      metadata: meta,
      content: asList(m['content']).map(asMap).toList(),
      errorText: errText,
      created: created is num ? created.toInt() : null,
      completed: completed is num ? completed.toInt() : null,
    );
  }

  /// All textual output of the tool call, joined.
  String get outputText {
    final buf = StringBuffer();
    for (final c in content) {
      final t = _str(c['text'], _str(c['content']));
      if (t.isNotEmpty) {
        if (buf.isNotEmpty) buf.writeln();
        buf.write(t);
      }
    }
    return buf.toString();
  }

  /// First image data URL found in the tool content, if any.
  String? get imageDataUrl {
    for (final c in content) {
      final mime = _str(c['mime'], _str(c['mediaType']));
      if (c['type'] == 'image' || mime.startsWith('image/')) {
        final data = _str(c['data']);
        final url = _str(c['url']);
        if (data.isNotEmpty) {
          if (data.startsWith('data:')) return data;
          return 'data:${mime.isEmpty ? 'image/png' : mime};base64,$data';
        }
        if (url.isNotEmpty) return url;
      }
      final url = _str(c['url']);
      if (mime.startsWith('image/') && url.isNotEmpty) return url;
    }
    final meta = metadata;
    for (final key in ['image', 'screenshot', 'dataUrl', 'path']) {
      final v = meta[key];
      if (v is String && v.startsWith('data:image/')) return v;
    }
    return null;
  }

  bool get isRunning => status == 'running' || status == 'streaming';
  bool get isError => status == 'error';
  bool get isCompleted => status == 'completed';
}

class ContentPart {
  final String type; // text | reasoning | tool
  final String text;
  final String? name; // tool name
  final String? toolId;
  final ToolState? toolState;
  final int? durationMs; // how long a thought took, when the server says

  const ContentPart({
    required this.type,
    this.text = '',
    this.name,
    this.toolId,
    this.toolState,
    this.durationMs,
  });

  factory ContentPart.fromJson(dynamic v) {
    final m = asMap(v);
    final type = _str(m['type'], 'text');
    if (type == 'tool') {
      return ContentPart(
        type: 'tool',
        name: _str(m['name'], 'tool'),
        toolId: _str(m['id']),
        toolState: ToolState.fromJson(m['state']),
      );
    }
    final time = asMap(m['time']);
    final from = time['created'], to = time['completed'];
    return ContentPart(
      type: type == 'reasoning' ? 'reasoning' : 'text',
      text: _str(m['text']),
      durationMs: from is num && to is num && to >= from ? (to - from).toInt() : null,
    );
  }

  ContentPart copyWith({String? text, ToolState? toolState}) => ContentPart(
        type: type,
        text: text ?? this.text,
        name: name,
        toolId: toolId,
        toolState: toolState ?? this.toolState,
        durationMs: durationMs,
      );
}

/// Session message. `type` is one of: user, assistant, synthetic, system,
/// shell, skill, compaction, idle, agent-switched, model-switched,
/// location-switched.
class SessionMessage {
  final String id;
  final String type;
  final int created;
  final int? completed;
  final String text;
  final String? description;
  final List<PromptFile> files;
  final String? agent;
  final ModelRef? model;
  final List<ContentPart> content;
  final String? shellCommand;
  final String? shellOutput;
  final String? shellStatus;
  final int? shellExit;
  final String? outcome;
  final String? errorText;
  final String? summary;
  final String? compactionStatus;
  final Map<String, dynamic> metadata;

  const SessionMessage({
    required this.id,
    required this.type,
    this.created = 0,
    this.completed,
    this.text = '',
    this.description,
    this.files = const [],
    this.agent,
    this.model,
    this.content = const [],
    this.shellCommand,
    this.shellOutput,
    this.shellStatus,
    this.shellExit,
    this.outcome,
    this.errorText,
    this.summary,
    this.compactionStatus,
    this.metadata = const {},
  });

  factory SessionMessage.fromJson(Map<String, dynamic> j) {
    final t = asMap(j['time']);
    final files = asList(j['files']).map((f) {
      if (f is String) return PromptFile(uri: f);
      final m = asMap(f);
      String uri = _str(m['uri'], _str(m['url'], _str(m['path'])));
      final mime = _str(m['mime'], _str(m['mediaType']));
      final data = _str(m['data']);
      if (uri.isEmpty && data.isNotEmpty) {
        uri = 'data:$mime;base64,$data';
      }
      return PromptFile(uri: uri, name: m['name'] == null ? null : _str(m['name']), mime: mime.isEmpty ? null : mime);
    }).toList();
    String? err;
    if (j['error'] != null) {
      final e = j['error'];
      err = e is String ? e : _str(asMap(e)['message'], _str(asMap(e)['name'], 'Error'));
    }
    final output = j['output'];
    String shellOut = '';
    if (output is Map) {
      shellOut = _str(output['output'], _str(output['text'], _str(output['merged'])));
    } else if (output != null) {
      shellOut = output.toString();
    }
    final type = _str(j['type'], 'system');
    return SessionMessage(
      id: _str(j['id']),
      type: type,
      created: _int(t['created']),
      completed: t['completed'] == null ? null : _int(t['completed']),
      text: _str(j['text']),
      description: j['description'] == null ? null : _str(j['description']),
      files: files,
      agent: j['agent'] == null ? null : _str(j['agent']),
      model: j['model'] == null ? null : ModelRef.fromJson(j['model']),
      content: asList(j['content']).map(ContentPart.fromJson).toList(),
      shellCommand: j['command'] == null ? null : _str(j['command']),
      shellOutput: shellOutputEmpty(j['command'], j['output']) ? null : shellOut,
      shellStatus: j['status'] == null ? null : _str(j['status']),
      shellExit: j['exit'] == null ? null : _int(j['exit']),
      outcome: j['outcome'] == null ? null : _str(j['outcome']),
      errorText: err,
      summary: j['summary'] == null ? null : _str(j['summary']),
      compactionStatus: type == 'compaction' ? _str(j['status']) : null,
      metadata: asMap(j['metadata']),
    );
  }

  static bool shellOutputEmpty(dynamic command, dynamic output) => command == null || output == null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'time': {'created': created, if (completed != null) 'completed': completed},
        if (text.isNotEmpty) 'text': text,
        if (description != null) 'description': description,
        if (files.isNotEmpty) 'files': files.map((f) => f.toJson()).toList(),
        if (agent != null) 'agent': agent,
        if (model != null) 'model': model!.toJson(),
        if (content.isNotEmpty)
          'content': content
              .map((p) => p.type == 'tool'
                  ? {
                      'type': 'tool',
                      'id': p.toolId,
                      'name': p.name,
                      'state': {
                        'status': p.toolState?.status ?? 'running',
                        'input': p.toolState?.input ?? {},
                        'metadata': p.toolState?.metadata ?? {},
                        'content': p.toolState?.content ?? [],
                        if (p.toolState?.errorText != null)
                          'error': {'message': p.toolState!.errorText},
                      },
                    }
                  : {'type': p.type, 'text': p.text})
              .toList(),
        if (shellCommand != null) 'command': shellCommand,
        if (shellOutput != null) 'output': {'output': shellOutput},
        if (shellStatus != null) 'status': shellStatus,
        if (shellExit != null) 'exit': shellExit,
        if (outcome != null) 'outcome': outcome,
        if (errorText != null) 'error': {'message': errorText},
        if (summary != null) 'summary': summary,
        if (metadata.isNotEmpty) 'metadata': metadata,
      };

  SessionMessage copyWith({List<ContentPart>? content, int? completed, String? summary}) => SessionMessage(
        id: id,
        type: type,
        created: created,
        completed: completed ?? this.completed,
        text: text,
        description: description,
        files: files,
        agent: agent,
        model: model,
        content: content ?? this.content,
        shellCommand: shellCommand,
        shellOutput: shellOutput,
        shellStatus: shellStatus,
        shellExit: shellExit,
        outcome: outcome,
        errorText: errorText,
        summary: summary ?? this.summary,
        compactionStatus: compactionStatus,
        metadata: metadata,
      );

  String get plainText {
    if (type == 'assistant') {
      return content.where((p) => p.type == 'text').map((p) => p.text).join('\n');
    }
    return text;
  }
}

class SessionEvent {
  final String id;
  final String type;
  final Map<String, dynamic> data;
  final int created;
  const SessionEvent({required this.id, required this.type, this.data = const {}, this.created = 0});

  factory SessionEvent.fromJson(Map<String, dynamic> j) => SessionEvent(
        id: _str(j['id']),
        type: _str(j['type']),
        data: asMap(j['data']),
        created: _int(j['created']),
      );

  String? get sessionID {
    final id = data['sessionID'];
    return id is String ? id : null;
  }
}

class PermissionRequest {
  final String id;
  final String sessionID;
  final String action;
  final List<String> resources;
  final List<String> save;
  final Map<String, dynamic> metadata;
  final String? message;
  final int? expiresAt;

  const PermissionRequest({
    required this.id,
    required this.sessionID,
    required this.action,
    this.resources = const [],
    this.save = const [],
    this.metadata = const {},
    this.message,
    this.expiresAt,
  });

  factory PermissionRequest.fromJson(Map<String, dynamic> j) {
    final meta = asMap(j['metadata']);
    final expiry = meta['expiresAt'] ?? meta['expires'] ?? j['expiresAt'];
    return PermissionRequest(
      id: _str(j['id']),
      sessionID: _str(j['sessionID']),
      action: _str(j['action']),
      resources: asList(j['resources']).map((e) => _str(e)).toList(),
      save: asList(j['save']).map((e) => _str(e)).toList(),
      metadata: meta,
      message: j['message'] == null ? null : _str(j['message']),
      expiresAt: expiry is num ? expiry.toInt() : null,
    );
  }

  String get riskLevel {
    final a = action.toLowerCase();
    final text = '${resources.join(' ')} ${metadata['command'] ?? ''} ${message ?? ''}'.toLowerCase();
    if (a.contains('bash') || a.contains('shell') || a.contains('execute') || text.contains('rm -') || text.contains('sudo')) {
      return 'high';
    }
    if (a.contains('edit') || a.contains('write') || a.contains('delete') || a.contains('external')) return 'medium';
    return 'low';
  }
}

class SavedPermission {
  final String id;
  final String action;
  final String resource;
  final String? effect;
  const SavedPermission({required this.id, required this.action, required this.resource, this.effect});
  factory SavedPermission.fromJson(Map<String, dynamic> j) => SavedPermission(
        id: _str(j['id']),
        action: _str(j['action']),
        resource: _str(j['resource']),
        effect: j['effect'] == null ? null : _str(j['effect']),
      );
}

class FormOption {
  final String value;
  final String label;
  final String? description;
  const FormOption({required this.value, required this.label, this.description});
  factory FormOption.fromJson(Map<String, dynamic> j) => FormOption(
        value: _str(j['value'], _str(j['label'])),
        label: _str(j['label'], _str(j['value'])),
        description: j['description'] == null ? null : _str(j['description']),
      );
}

class FormField {
  final String key;
  final String type;
  final String title;
  final String? description;
  final bool required;
  final bool custom;
  final bool hidden;
  final List<FormOption> options;
  final String? placeholder;
  final String? defaultValue;
  final List<String> defaultValues;

  const FormField({
    required this.key,
    required this.type,
    this.title = '',
    this.description,
    this.required = false,
    this.custom = false,
    this.hidden = false,
    this.options = const [],
    this.placeholder,
    this.defaultValue,
    this.defaultValues = const [],
  });

  factory FormField.fromJson(Map<String, dynamic> j) => FormField(
        key: _str(j['key']),
        type: _str(j['type'], 'string'),
        title: _str(j['title']),
        description: j['description'] == null ? null : _str(j['description']),
        required: _bool(j['required']),
        custom: _bool(j['custom']),
        hidden: _bool(j['hidden']),
        options: asList(j['options']).map((o) => FormOption.fromJson(asMap(o))).toList(),
        placeholder: j['placeholder'] == null ? null : _str(j['placeholder']),
        defaultValue: j['default'] is String ? _str(j['default']) : null,
        defaultValues: j['default'] is List ? asList(j['default']).map((e) => _str(e)).toList() : const [],
      );

  bool get isMulti => type == 'multiselect';
  bool get isBoolean => type == 'boolean';
  bool get isNumber => type == 'number' || type == 'integer';

  Map<String, dynamic> toJson() => {
        'key': key,
        'type': type,
        'title': title,
        if (description != null) 'description': description,
        'required': required,
        'custom': custom,
        'hidden': hidden,
        'options': options.map((o) => {'value': o.value, 'label': o.label, if (o.description != null) 'description': o.description}).toList(),
        if (placeholder != null) 'placeholder': placeholder,
        if (defaultValue != null) 'default': defaultValue,
        if (defaultValues.isNotEmpty) 'default': defaultValues,
      };
}

class FormInfo {
  final String id;
  final String sessionID;
  final String title;
  final List<FormField> fields;
  final Map<String, dynamic> metadata;
  final String status; // pending | answered | cancelled
  final Map<String, dynamic> answer;

  const FormInfo({
    required this.id,
    required this.sessionID,
    this.title = 'Questions',
    this.fields = const [],
    this.metadata = const {},
    this.status = 'pending',
    this.answer = const {},
  });

  factory FormInfo.fromJson(Map<String, dynamic> j) {
    final state = asMap(j['state']);
    return FormInfo(
      id: _str(j['id']),
      sessionID: _str(j['sessionID']),
      title: _str(j['title'], 'Questions'),
      fields: asList(j['fields']).map((f) => FormField.fromJson(asMap(f))).toList(),
      metadata: asMap(j['metadata']),
      status: state.isEmpty ? 'pending' : _str(state['status'], 'pending'),
      answer: asMap(state['answer']),
    );
  }

  bool get isQuestion => metadata['kind'] == 'question' || fields.any((f) => f.options.isNotEmpty);
}

class InboxItem {
  final String id;
  final String type; // user | synthetic | compaction | move
  final String delivery; // steer | queue
  final String text;
  final int created;
  const InboxItem({
    required this.id,
    required this.type,
    this.delivery = 'queue',
    this.text = '',
    this.created = 0,
  });

  factory InboxItem.fromJson(Map<String, dynamic> j) {
    final payload = asMap(j['payload']);
    return InboxItem(
      id: _str(j['id']),
      type: _str(j['type']),
      delivery: _str(j['delivery'], 'queue'),
      text: _str(payload['text'], _str(payload['description'], '')),
      created: _int(asMap(j['time'])['created']),
    );
  }
}

class PtyInfo {
  final String id;
  final String title;
  final String command;
  final List<String> args;
  final String cwd;
  final String status;
  final int pid;
  final int? exitCode;

  const PtyInfo({
    required this.id,
    this.title = '',
    this.command = '',
    this.args = const [],
    this.cwd = '',
    this.status = 'running',
    this.pid = 0,
    this.exitCode,
  });

  factory PtyInfo.fromJson(Map<String, dynamic> j) => PtyInfo(
        id: _str(j['id']),
        title: _str(j['title']),
        command: _str(j['command']),
        args: asList(j['args']).map((e) => _str(e)).toList(),
        cwd: _str(j['cwd']),
        status: _str(j['status'], 'running'),
        pid: _int(j['pid']),
        exitCode: j['exitCode'] == null ? null : _int(j['exitCode']),
      );

  String get label => title.isNotEmpty ? title : (command.isEmpty ? id : '$command ${args.join(' ')}'.trim());
}

class FileDiffInfo {
  final String file;
  final String patch;
  final int additions;
  final int deletions;
  final String status; // added | deleted | modified

  const FileDiffInfo({
    required this.file,
    this.patch = '',
    this.additions = 0,
    this.deletions = 0,
    this.status = 'modified',
  });

  factory FileDiffInfo.fromJson(Map<String, dynamic> j) => FileDiffInfo(
        file: _str(j['file'], _str(j['path'])),
        patch: _str(j['patch'], _str(j['diff'])),
        additions: _int(j['additions']),
        deletions: _int(j['deletions']),
        status: _str(j['status'], 'modified'),
      );
}

class VcsBranch {
  final String? current;
  final String? defaultBranch;
  const VcsBranch({this.current, this.defaultBranch});
  factory VcsBranch.fromJson(dynamic v) {
    final m = asMap(v);
    final cur = _str(m['current'], _str(m['name']));
    final def = _str(m['default']);
    return VcsBranch(current: cur.isEmpty ? null : cur, defaultBranch: def.isEmpty ? null : def);
  }
}

class VcsInfo {
  final String? provider;
  final VcsBranch branch;
  const VcsInfo({this.provider, this.branch = const VcsBranch()});
  factory VcsInfo.fromJson(dynamic v) {
    final m = asMap(v);
    return VcsInfo(
      provider: m['provider'] == null ? null : _str(m['provider']),
      branch: VcsBranch.fromJson(m['branch']),
    );
  }
}

class VcsFileStatus {
  final String file;
  final int additions;
  final int deletions;
  final String status;
  const VcsFileStatus({required this.file, this.additions = 0, this.deletions = 0, this.status = 'modified'});
  factory VcsFileStatus.fromJson(Map<String, dynamic> j) => VcsFileStatus(
        file: _str(j['file']),
        additions: _int(j['additions']),
        deletions: _int(j['deletions']),
        status: _str(j['status'], 'modified'),
      );
}

class WorktreeInfo {
  final String directory;
  final String? strategy;
  const WorktreeInfo({required this.directory, this.strategy});
  factory WorktreeInfo.fromJson(Map<String, dynamic> j) => WorktreeInfo(
        directory: _str(j['directory']),
        strategy: j['strategy'] == null ? null : _str(j['strategy']),
      );
}

class McpServerInfo {
  final String name;
  final String status; // connected | disabled | failed | pending | needs_auth...
  final String? error;
  final List<String> tools;
  const McpServerInfo({required this.name, this.status = 'pending', this.error, this.tools = const []});
  factory McpServerInfo.fromJson(Map<String, dynamic> j) {
    final st = j['status'];
    String status = 'pending';
    String? error;
    if (st is String) {
      status = st;
    } else if (st is Map) {
      final m = asMap(st);
      status = _str(m['status'], 'pending');
      error = m['error'] == null ? null : _str(m['error']);
    }
    final tools = <String>[];
    if (j['tools'] is List) {
      for (final t in asList(j['tools'])) {
        if (t is String) {
          tools.add(t);
        } else if (t is Map) {
          final n = _str(asMap(t)['name']);
          if (n.isNotEmpty) tools.add(n);
        }
      }
    }
    return McpServerInfo(name: _str(j['name']), status: status, error: error, tools: tools);
  }
  bool get isConnected => status == 'connected';
}

class ModelInfo {
  final String id;
  final String providerID;
  final String name;
  final int contextLimit;
  final int outputLimit;
  final List<String> variants;
  final bool toolCall;

  const ModelInfo({
    required this.id,
    required this.providerID,
    this.name = '',
    this.contextLimit = 0,
    this.outputLimit = 0,
    this.variants = const ['default', 'low', 'medium', 'high', 'max'],
    this.toolCall = true,
  });

  factory ModelInfo.fromJson(Map<String, dynamic> j) {
    final limit = asMap(j['limit']);
    final provider = j['providerID'] == null
        ? (j['provider'] is Map ? _str(asMap(j['provider'])['id']) : '')
        : _str(j['providerID']);
    final variants = <String>['default'];
    final rawVariants = j['variants'];
    if (rawVariants is List) {
      for (final v in rawVariants) {
        final id = v is String ? v : _str(asMap(v)['id']);
        if (id.isNotEmpty && !variants.contains(id)) variants.add(id);
      }
    } else if (rawVariants is Map) {
      for (final k in rawVariants.keys) {
        final id = '$k';
        if (!variants.contains(id)) variants.add(id);
      }
    }
    for (final v in ['low', 'medium', 'high', 'max']) {
      if (!variants.contains(v)) variants.add(v);
    }
    return ModelInfo(
      id: _str(j['id']),
      providerID: provider,
      name: _str(j['name'], _str(j['id'])),
      contextLimit: _int(limit['context'], _int(j['context'])),
      outputLimit: _int(limit['output'], _int(j['output'])),
      variants: variants,
      toolCall: _bool(j['tool_call'], _bool(j['toolCall'], true)),
    );
  }

  ModelRef ref({String? variant}) => ModelRef(
        id: id,
        providerID: providerID,
        variant: (variant == null || variant == 'default') ? null : variant,
      );

  factory ModelInfo.fromJsonWithProvider(String providerID, Map<String, dynamic> j) {
    final m = ModelInfo.fromJson({...j, 'providerID': providerID});
    return m;
  }
}

class ProviderInfo {
  final String id;
  final String name;
  final String activation;
  final List<ModelInfo> models;
  const ProviderInfo({required this.id, this.name = '', this.activation = 'enabled', this.models = const []});
  factory ProviderInfo.fromJson(Map<String, dynamic> j) {
    final id = _str(j['id']);
    final models = <ModelInfo>[];
    final rawModels = j['models'];
    if (rawModels is List) {
      for (final m in rawModels) {
        models.add(ModelInfo.fromJsonWithProvider(id, asMap(m)));
      }
    } else if (rawModels is Map) {
      for (final entry in rawModels.entries) {
        final mm = asMap(entry.value);
        models.add(ModelInfo.fromJsonWithProvider(id, {...mm, 'id': _str(mm['id'], '${entry.key}')}));
      }
    }
    return ProviderInfo(id: id, name: _str(j['name'], id), activation: _str(j['activation'], 'enabled'), models: models);
  }
}

class AgentInfo {
  final String id;
  final String name;
  final String description;
  final String mode; // primary | subagent | all
  final bool hidden;
  final ModelRef? model;
  const AgentInfo({
    required this.id,
    this.name = '',
    this.description = '',
    this.mode = 'primary',
    this.hidden = false,
    this.model,
  });
  factory AgentInfo.fromJson(Map<String, dynamic> j) => AgentInfo(
        id: _str(j['id']),
        name: _str(j['name'], _str(j['id'])),
        description: _str(j['description']),
        mode: _str(j['mode'], 'primary'),
        hidden: _bool(j['hidden']),
        model: j['model'] == null ? null : ModelRef.fromJson(j['model']),
      );
}

class SkillInfo {
  final String id;
  final String name;
  final String description;
  const SkillInfo({required this.id, this.name = '', this.description = ''});
  factory SkillInfo.fromJson(Map<String, dynamic> j) => SkillInfo(
        id: _str(j['id'], _str(j['name'])),
        name: _str(j['name'], _str(j['id'])),
        description: _str(j['description']),
      );
}

class CommandInfo {
  final String name;
  final String description;
  const CommandInfo({required this.name, this.description = ''});
  factory CommandInfo.fromJson(Map<String, dynamic> j) =>
      CommandInfo(name: _str(j['name']), description: _str(j['description']));
}

class FsEntry {
  final String path;
  final String type; // file | directory
  const FsEntry({required this.path, this.type = 'file'});
  factory FsEntry.fromJson(Map<String, dynamic> j) =>
      FsEntry(path: _str(j['path']), type: _str(j['type'], 'file'));
  bool get isDir => type == 'directory';
  String get name {
    final p = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final i = p.lastIndexOf('/');
    return i < 0 ? p : p.substring(i + 1);
  }
}

class ContextUsage {
  final int used;
  final int limit;
  final int cacheRead;
  final int cacheWrite;
  final int reasoning;
  final int lastOutput;
  final int compactionTrigger;
  final bool compacted;
  final int compactionCount;
  final List<Map<String, dynamic>> buckets;

  const ContextUsage({
    this.used = 0,
    this.limit = 0,
    this.cacheRead = 0,
    this.cacheWrite = 0,
    this.reasoning = 0,
    this.lastOutput = 0,
    this.compactionTrigger = 0,
    this.compacted = false,
    this.compactionCount = 0,
    this.buckets = const [],
  });

  factory ContextUsage.fromJson(Map<String, dynamic> j) {
    final window = asMap(j['window']);
    final cache = asMap(j['cache']);
    final session = asMap(cache['session']);
    final measured = _int(window['measured'], _int(j['estimatedTotal']));
    return ContextUsage(
      used: measured,
      limit: _int(window['limit']),
      cacheRead: _int(session['cacheRead'], _int(session['read'])),
      cacheWrite: _int(session['cacheWrite'], _int(session['write'])),
      reasoning: _int(window['lastReasoning']),
      lastOutput: _int(window['lastOutput']),
      compactionTrigger: _int(window['compactionTrigger']),
      compacted: _bool(j['compacted']),
      compactionCount: _int(j['compactionCount']),
      buckets: asList(j['buckets']).map(asMap).toList(),
    );
  }

  factory ContextUsage.fromSession(SessionInfo s, {int limit = 0}) {
    final used = s.tokens.input + s.tokens.output + s.tokens.reasoning;
    return ContextUsage(
      used: used,
      limit: limit > 0 ? limit : 128000,
      cacheRead: s.tokens.cacheRead,
      cacheWrite: s.tokens.cacheWrite,
      reasoning: s.tokens.reasoning,
    );
  }

  double get fraction => limit <= 0 ? 0 : (used / limit).clamp(0.0, 1.0);
  int get percent => (fraction * 100).round();
  bool get hasData => limit > 0 && used > 0;
}

class SessionStats {
  final int sessions;
  final int subagents;
  final int prompts;
  final int steps;
  final TokenUsage tokens;
  final int toolCalls;
  final int toolSucceeded;
  final int toolFailed;
  final int activeDays;
  final int streak;
  final List<Map<String, dynamic>> activity;
  final List<Map<String, dynamic>> models;

  const SessionStats({
    this.sessions = 0,
    this.subagents = 0,
    this.prompts = 0,
    this.steps = 0,
    this.tokens = const TokenUsage(),
    this.toolCalls = 0,
    this.toolSucceeded = 0,
    this.toolFailed = 0,
    this.activeDays = 0,
    this.streak = 0,
    this.activity = const [],
    this.models = const [],
  });

  factory SessionStats.fromJson(Map<String, dynamic> j) {
    final tools = asMap(j['tools']);
    final totals = asMap(tools['totals']);
    return SessionStats(
      sessions: _int(j['sessions']),
      subagents: _int(j['subagents']),
      prompts: _int(j['prompts']),
      steps: _int(j['steps']),
      tokens: TokenUsage.fromJson(j['tokens']),
      toolCalls: _int(totals['calls']),
      toolSucceeded: _int(totals['succeeded']),
      toolFailed: _int(totals['failed']),
      activeDays: _int(j['activeDays']),
      streak: _int(j['streak']),
      activity: asList(j['activity']).map(asMap).toList(),
      models: asList(j['models']).map(asMap).toList(),
    );
  }
}

class VoiceModelInfo {
  final String model;
  final String name;
  final String engine;
  final String provider;
  final List<String> transports;
  final bool available;
  const VoiceModelInfo({
    required this.model,
    this.name = '',
    this.engine = '',
    this.provider = '',
    this.transports = const [],
    this.available = false,
  });
  factory VoiceModelInfo.fromJson(Map<String, dynamic> j) => VoiceModelInfo(
        model: _str(j['model']),
        name: _str(j['name'], _str(j['model'])),
        engine: _str(j['engine']),
        provider: _str(j['provider']),
        transports: asList(j['transports']).map((e) => _str(e)).toList(),
        available: _bool(j['available']),
      );
}

class WorkspaceInfo {
  final String directory;
  final String? projectID;
  const WorkspaceInfo({required this.directory, this.projectID});
}

/// Full export payload from GET /api/experimental/session/:id/export.
class SessionExport {
  final SessionInfo info;
  final List<SessionMessage> messages;
  const SessionExport({required this.info, required this.messages});
  factory SessionExport.fromJson(Map<String, dynamic> j) => SessionExport(
        info: SessionInfo.fromJson(asMap(j['info'])),
        messages: asList(j['messages']).map((m) => SessionMessage.fromJson(asMap(m))).toList(),
      );
  Map<String, dynamic> toJson() => {
        'info': info.toJson(),
        'messages': messages.map((m) => m.toJson()).toList(),
      };
}
