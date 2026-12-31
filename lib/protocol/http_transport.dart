import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'models.dart';
import 'sse.dart';
import 'transport.dart';

String normalizeBaseUrl(String input) {
  var s = input.trim();
  if (s.isEmpty) return s;
  if (!s.contains('://')) s = 'http://$s';
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

String certFingerprint(List<int> der) => sha256.convert(der).toString();

class _Resp {
  final int status;
  final dynamic json;
  final String? text;
  final List<int>? bytes;
  const _Resp(this.status, this.json, {this.text, this.bytes});
}

/// Real HTTP + SSE + WebSocket transport for the OpenCode server.
class HttpOpenCodeTransport implements OpenCodeTransport {
  @override
  final String baseUrl;
  final String token;
  @override
  final String? pinnedFingerprint;
  @override
  bool get isSimulator => false;
  final HttpClient _client;

  HttpOpenCodeTransport({required String baseUrl, required this.token, this.pinnedFingerprint})
      : baseUrl = normalizeBaseUrl(baseUrl),
        _client = HttpClient() {
    _client.connectionTimeout = const Duration(seconds: 12);
    _client.idleTimeout = const Duration(seconds: 20);
    if (pinnedFingerprint != null && pinnedFingerprint!.isNotEmpty) {
      _client.badCertificateCallback = (cert, host, port) => certFingerprint(cert.der) == pinnedFingerprint;
    }
  }

  String get _basic => 'Basic ${base64Encode(utf8.encode('opencode:$token'))}';

  @override
  Future<void> dispose() async {
    _client.close(force: true);
  }

  /// Computes the SHA-256 hex fingerprint of the TLS certificate at [url].
  /// Returns null for plain http URLs.
  static Future<String?> probeTlsFingerprint(String url) async {
    final uri = Uri.parse(normalizeBaseUrl(url));
    if (uri.scheme != 'https') return null;
    final host = uri.host;
    final port = uri.hasPort ? uri.port : 443;
    final socket = await SecureSocket.connect(host, port, timeout: const Duration(seconds: 8));
    try {
      final cert = socket.peerCertificate;
      if (cert == null) return null;
      return certFingerprint(cert.der);
    } finally {
      socket.destroy();
    }
  }

  Uri _uri(String path, [Map<String, String?>? query]) {
    final base = Uri.parse(baseUrl);
    var basePath = base.path;
    while (basePath.endsWith('/')) {
      basePath = basePath.substring(0, basePath.length - 1);
    }
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.isNotEmpty) q[k] = v;
    });
    return base.replace(path: '$basePath$path', queryParameters: q.isEmpty ? null : q);
  }

  Map<String, String?> _loc(String? directory, [Map<String, String?>? extra]) {
    var dir = directory?.trim() ?? '';
    while (dir.length > 1 && dir.endsWith('/')) {
      dir = dir.substring(0, dir.length - 1);
    }
    return {
      if (dir.isNotEmpty) 'location[directory]': dir,
      ...?extra,
    };
  }

  /// Requests with a location, retrying once against the server's default
  /// location when the given workspace directory is not known to the desktop.
  Future<_Resp> _requestLoc(
    String method,
    String path, {
    String? directory,
    Map<String, String?>? extra,
    Object? body,
    Map<String, String>? headers,
    bool raw = false,
  }) async {
    try {
      return await _request(method, path, query: _loc(directory, extra), body: body, headers: headers, raw: raw);
    } on TransportException catch (e) {
      final dir = directory?.trim() ?? '';
      if (dir.isEmpty || e.isNetwork || e.isUnauthorized) rethrow;
      final isLocation = e.kind == TransportErrorKind.notFound || e.message.toLowerCase().contains('location');
      if (!isLocation) rethrow;
      // The saved workspace may not exist on this desktop. Retry on the
      // server's default location and drop the stale cwd from the body.
      Object? retryBody = body;
      if (body is Map) {
        final next = Map<String, dynamic>.from(body);
        if (next['cwd'] == dir) next.remove('cwd');
        retryBody = next;
      }
      return _request(method, path, query: extra, body: retryBody, headers: headers, raw: raw);
    }
  }

  String _encPath(String path) => path.split('/').where((s) => s.isNotEmpty).map(Uri.encodeComponent).join('/');

  Future<_Resp> _request(
    String method,
    String path, {
    Map<String, String?>? query,
    Object? body,
    Map<String, String>? headers,
    bool auth = true,
    bool raw = false,
  }) async {
    try {
      final req = await _client.openUrl(method, _uri(path, query));
      if (auth) req.headers.set(HttpHeaders.authorizationHeader, _basic);
      req.headers.set(HttpHeaders.acceptHeader, raw ? '*/*' : 'application/json');
      headers?.forEach(req.headers.set);
      if (body != null) {
        final List<int> bytes;
        if (body is List<int>) {
          bytes = body;
          req.headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
        } else {
          bytes = utf8.encode(jsonEncode(body));
          req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        }
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close().timeout(const Duration(seconds: 30));
      final status = resp.statusCode;
      if (raw && status >= 200 && status < 300) {
        final builder = BytesBuilder(copy: false);
        await for (final chunk in resp) {
          builder.add(chunk);
        }
        final bytes = builder.takeBytes();
        return _Resp(status, null, text: utf8.decode(bytes, allowMalformed: true), bytes: bytes);
      }
      final text = await utf8.decoder.bind(resp).join().timeout(const Duration(seconds: 60));
      dynamic decoded;
      if (text.isNotEmpty) {
        try {
          decoded = jsonDecode(text);
        } catch (_) {
          decoded = null;
        }
      }
      if (status >= 200 && status < 300) {
        return _Resp(status, decoded, text: text);
      }
      throw _mapError(status, decoded, text);
    } on TransportException {
      rethrow;
    } on HandshakeException catch (e) {
      throw TransportException.network('TLS handshake failed: ${e.message}');
    } on SocketException catch (e) {
      throw TransportException.network(e.message.isEmpty ? 'Cannot reach server' : e.message);
    } on HttpException catch (e) {
      throw TransportException.network(e.message);
    } on TimeoutException {
      throw TransportException.network('Request timed out');
    } on FormatException catch (e) {
      throw TransportException.network('Invalid server address: ${e.message}');
    }
  }

  static String _deepMessage(dynamic value, [int depth = 0]) {
    if (depth > 5 || value == null) return '';
    if (value is String) return value.trim();
    if (value is List) {
      for (final item in value) {
        final m = _deepMessage(item, depth + 1);
        if (m.isNotEmpty) return m;
      }
      return '';
    }
    if (value is Map) {
      for (final key in const ['message', 'detail', 'details', 'error', 'cause', 'upstream', 'reason', 'body']) {
        if (value.containsKey(key)) {
          final m = _deepMessage(value[key], depth + 1);
          if (m.isNotEmpty) return m;
        }
      }
    }
    return '';
  }

  TransportException _mapError(int status, dynamic json, String text) {
    final map = asMap(json);
    final tag = map['_tag'] is String ? map['_tag'] as String : null;
    var message = _deepMessage(map['message']);
    if (message.isEmpty) message = _deepMessage(map['error']);
    if (message.isEmpty) message = _deepMessage(map['detail']);
    if (message.isEmpty) message = _deepMessage(map['cause']);
    if (message.isEmpty) message = _deepMessage(json);
    if (message.isEmpty) message = text.length > 300 ? text.substring(0, 300) : text;
    // OpenCode hides upstream failures behind a generic sentence. Keep the raw
    // response detail so the user sees the real provider error.
    if (message.contains('Server failed to handle the request') || message.contains('Unexpected server error')) {
      final raw = text.trim();
      if (raw.isNotEmpty && raw.length <= 500 && !raw.contains(message)) {
        message = '$message ($raw)';
      } else if (raw.length > 500) {
        message = '$message (${raw.substring(0, 500)})';
      }
    }
    if (status == 401 || status == 403) {
      return TransportException(message.isEmpty ? 'Authentication required' : message, TransportErrorKind.unauthorized, status: status, tag: tag);
    }
    if (status == 404) {
      return TransportException(message.isEmpty ? 'Not found' : message, TransportErrorKind.notFound, status: status, tag: tag);
    }
    if (status == 409) {
      if (tag == 'SessionBusyError' || message.toLowerCase().contains('busy')) {
        return TransportException(message.isEmpty ? 'Session is busy' : message, TransportErrorKind.sessionBusy, status: status, tag: tag);
      }
      return TransportException.conflict(message.isEmpty ? 'Conflict' : message, tag);
    }
    if (status == 429) {
      return TransportException(message.isEmpty ? 'Too many attempts' : message, TransportErrorKind.rateLimited, status: status, tag: tag);
    }
    if (status == 400 || status == 422) {
      return TransportException.invalid(message.isEmpty ? 'Invalid request' : message, tag);
    }
    return TransportException.server(message.isEmpty ? 'Server error $status' : message, status, tag);
  }

  dynamic _data(_Resp r) {
    final m = asMap(r.json);
    return m.containsKey('data') ? m['data'] : m;
  }


  @override
  Future<ServerInfo> info() async {
    _Resp r;
    try {
      r = await _request('GET', '/api/info');
    } on TransportException catch (e) {
      if (e.kind == TransportErrorKind.notFound) {
        throw TransportException.protocol('Server does not expose /api/info');
      }
      rethrow;
    }
    final m = asMap(r.json);
    if (m['version'] is! String || (m['version'] as String).isEmpty) {
      throw TransportException.protocol('Server info has no version');
    }
    return ServerInfo.fromJson(m);
  }

  @override
  Future<PairingCode> createPairingCode() async {
    final r = await _request('POST', '/api/pair');
    return PairingCode.fromJson(asMap(r.json));
  }

  @override
  Future<String> redeemPairCode(String code) async {
    try {
      final r = await _request('GET', '/auth/connect/${Uri.encodeComponent(code.trim())}', auth: false, headers: {'accept': 'application/json'});
      final tok = asMap(r.json)['token'];
      if (tok is! String || tok.isEmpty) throw TransportException.invalid('Pairing response had no token', 'PairingInvalid');
      return tok;
    } on TransportException catch (e) {
      if (e.kind == TransportErrorKind.rateLimited) rethrow;
      if (e.isNetwork) rethrow;
      if (e.kind == TransportErrorKind.unauthorized) {
        // keep the server's own wording (it says which code was rejected/expired)
        throw TransportException(
          e.message.trim().isEmpty ? 'Pairing code rejected (HTTP 401)' : e.message.trim(),
          TransportErrorKind.invalidRequest,
          status: 401,
          tag: 'PairingExpired',
        );
      }
      if (e.kind == TransportErrorKind.notFound) throw TransportException(e.message.isEmpty ? 'Pairing code is invalid' : e.message, TransportErrorKind.invalidRequest, status: 404, tag: 'PairingInvalid');
      throw TransportException.invalid(e.message, 'PairingInvalid');
    }
  }

  @override
  Stream<SessionEvent> events() async* {
    HttpClientRequest req;
    HttpClientResponse resp;
    try {
      req = await _client.getUrl(_uri('/api/event'));
      req.headers.set(HttpHeaders.authorizationHeader, _basic);
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      resp = await req.close().timeout(const Duration(seconds: 20));
    } on TransportException {
      rethrow;
    } catch (e) {
      throw TransportException.network('Event stream connection failed: $e');
    }
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw TransportException.unauthorized();
    }
    if (resp.statusCode != 200) {
      throw TransportException.protocol('Event stream rejected with HTTP ${resp.statusCode}');
    }
    final parser = SseParser();
    await for (final chunk in resp.transform(utf8.decoder).timeout(const Duration(seconds: 45))) {
      for (final frame in parser.add(chunk)) {
        final ev = decodeEventFrame(frame);
        if (ev != null) yield ev;
      }
    }
    // A closed stream is handled by SseReconnector's onDone (reconnect + catch-up).
    return;
  }

  // ── Sessions ────────────────────────────────────────────────────────────
  @override
  Future<List<SessionInfo>> listSessions({String? search, bool? archived, String? directory, int? limit}) async {
    final r = await _request('GET', '/api/session', query: {
      if (search != null && search.isNotEmpty) 'search': search,
      if (archived != null) 'archived': '$archived',
      if (directory != null && directory.isNotEmpty) 'directory': directory,
      if (limit != null) 'limit': '$limit',
    });
    if (r.json is! Map || asMap(r.json)['data'] is! List) {
      throw TransportException.protocol('Unexpected session list response');
    }
    return asList(asMap(r.json)['data']).map((e) => SessionInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<SessionInfo> createSession({String? directory, String? title, String? agent, ModelRef? model, String? parentID}) async {
    final r = await _request('POST', '/api/session', body: {
      if (parentID != null) 'parentID': parentID,
      if (title != null && title.isNotEmpty) 'title': title,
      if (agent != null) 'agent': agent,
      if (model != null) 'model': model.toJson(),
      if (parentID == null && directory != null && directory.isNotEmpty) 'location': {'directory': directory},
    });
    return SessionInfo.fromJson(asMap(_data(r)));
  }

  @override
  Future<SessionInfo> getSession(String id) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(id)}');
    return SessionInfo.fromJson(asMap(_data(r)));
  }

  @override
  Future<void> updateSession(String id, {String? title, bool? archived}) async {
    await _request('PATCH', '/api/session/${Uri.encodeComponent(id)}', body: {
      if (title != null) 'title': title,
      if (archived != null) 'archived': archived,
    });
  }

  @override
  Future<void> deleteSession(String id) async {
    await _request('DELETE', '/api/session/${Uri.encodeComponent(id)}');
  }

  @override
  Future<SessionInfo> forkSession(String id, {String? before}) async {
    final r = await _request('POST', '/api/session/${Uri.encodeComponent(id)}/fork', body: {
      if (before != null) 'before': before,
    });
    return SessionInfo.fromJson(asMap(_data(r)));
  }

  @override
  Future<InboxItem> prompt(
    String sessionID, {
    required String text,
    List<PromptFile> files = const [],
    List<String> agents = const [],
    String? delivery,
    String? id,
    String? agent,
    ModelRef? model,
  }) async {
    final r = await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/prompt', body: {
      if (id != null) 'id': id,
      'text': text,
      if (files.isNotEmpty) 'files': files.map((f) => f.toJson()).toList(),
      if (agents.isNotEmpty) 'agents': agents.map((a) => {'name': a}).toList(),
      if (delivery != null) 'delivery': delivery,
      if (model != null) 'model': model.toJson(),
    });
    final data = asMap(_data(r));
    return InboxItem.fromJson({
      'id': data['id'] ?? id ?? 'msg_local_${DateTime.now().millisecondsSinceEpoch}',
      'type': data['type'] ?? 'user',
      'delivery': data['delivery'] ?? delivery ?? 'steer',
      'time': data['time'] ?? {'created': DateTime.now().millisecondsSinceEpoch},
      'payload': {'text': text},
    });
  }

  @override
  Future<void> command(String sessionID, {required String name, String text = '', String? delivery}) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/command', body: {
      'name': name,
      'text': text,
      if (delivery != null) 'delivery': delivery,
    });
  }

  @override
  Future<void> shell(String sessionID, String command) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/shell', body: {'command': command});
  }

  @override
  Future<bool> interrupt(String sessionID, {bool resume = false}) async {
    final r = await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/interrupt', query: {if (resume) 'resume': 'true'});
    return asMap(r.json)['interrupted'] == true;
  }

  @override
  Future<void> compact(String sessionID) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/compact', body: {});
  }

  @override
  Future<void> setAgent(String sessionID, String agent) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/agent', body: {'agent': agent});
  }

  @override
  Future<void> setModel(String sessionID, ModelRef model) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/model', body: {'model': model.toJson()});
  }

  @override
  Future<List<SessionMessage>> messages(String sessionID, {int? limit, String? type, String? order}) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(sessionID)}/message', query: {
      if (limit != null) 'limit': '$limit',
      if (type != null) 'type': type,
      if (order != null) 'order': order,
    });
    if (asMap(r.json)['data'] is! List) throw TransportException.protocol('Unexpected message list response');
    return asList(asMap(r.json)['data']).map((e) => SessionMessage.fromJson(asMap(e))).toList();
  }

  @override
  Future<List<SessionMessage>> context(String sessionID) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(sessionID)}/context');
    if (asMap(r.json)['data'] is! List) throw TransportException.protocol('Unexpected context response');
    return asList(asMap(r.json)['data']).map((e) => SessionMessage.fromJson(asMap(e))).toList();
  }

  @override
  Future<SessionRevertInfo> revertStage(String sessionID, String messageID, {bool files = true}) async {
    final r = await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/revert/stage', body: {'messageID': messageID, 'files': files});
    final d = asMap(_data(r));
    return SessionRevertInfo(
      messageID: d['messageID'] is String ? d['messageID'] as String : messageID,
      files: asList(d['files']).map((e) => FileDiffInfo.fromJson(asMap(e))).toList(),
    );
  }

  @override
  Future<void> revertCommit(String sessionID) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/revert/commit');
  }

  @override
  Future<void> revertClear(String sessionID) async {
    await _request('DELETE', '/api/session/${Uri.encodeComponent(sessionID)}/revert');
  }

  @override
  Future<List<FileDiffInfo>> sessionDiff(String sessionID, {String? from, String? to}) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(sessionID)}/diff', query: {
      if (from != null) 'from': from,
      if (to != null) 'to': to,
    });
    return asList(asMap(r.json)['data']).map((e) => FileDiffInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<ContextUsage> contextUsage(String sessionID) async {
    final r = await _request('GET', '/api/experimental/session/${Uri.encodeComponent(sessionID)}/context/usage', query: {'topItems': '12'});
    return ContextUsage.fromJson(asMap(_data(r)));
  }

  @override
  Future<List<InboxItem>> inbox(String sessionID) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(sessionID)}/inbox');
    return asList(asMap(r.json)['data']).map((e) => InboxItem.fromJson(asMap(e))).toList();
  }

  @override
  Future<void> cancelInbox(String sessionID, String inboxID) async {
    await _request('DELETE', '/api/session/${Uri.encodeComponent(sessionID)}/inbox/${Uri.encodeComponent(inboxID)}');
  }

  @override
  Future<SessionExport> exportSession(String sessionID) async {
    final r = await _request('GET', '/api/experimental/session/${Uri.encodeComponent(sessionID)}/export');
    return SessionExport.fromJson(asMap(_data(r)));
  }

  @override
  Future<SessionStats> stats() async {
    final r = await _request('GET', '/api/experimental/session/stats', query: {'tools': 'summary'});
    return SessionStats.fromJson(asMap(_data(r)));
  }

  @override
  Future<Map<String, bool>> activeSessions() async {
    final r = await _request('GET', '/api/session/active');
    final out = <String, bool>{};
    asMap(asMap(r.json)['data']).forEach((k, v) {
      out[k] = asMap(v)['type'] == 'running' || asMap(v).isEmpty;
    });
    return out;
  }

  // ── Permissions & forms ────────────────────────────────────────────────
  @override
  Future<List<PermissionRequest>> listPermissions({String? directory}) async {
    final r = await _request('GET', '/api/permission/request', query: _loc(directory));
    return asList(asMap(r.json)['data']).map((e) => PermissionRequest.fromJson(asMap(e))).toList();
  }

  @override
  Future<List<PermissionRequest>> listSessionPermissions(String sessionID) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(sessionID)}/permission');
    return asList(asMap(r.json)['data']).map((e) => PermissionRequest.fromJson(asMap(e))).toList();
  }

  @override
  Future<void> replyPermission(String sessionID, String requestID, String decision, {String? message}) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/permission/${Uri.encodeComponent(requestID)}/reply', body: {
      'decision': decision,
      if (message != null && message.isNotEmpty) 'message': message,
    });
  }

  @override
  Future<List<SavedPermission>> listSavedPermissions() async {
    final r = await _request('GET', '/api/permission/saved');
    return asList(asMap(r.json)['data']).map((e) => SavedPermission.fromJson(asMap(e))).toList();
  }

  @override
  Future<void> deleteSavedPermission(String id) async {
    await _request('DELETE', '/api/permission/saved/${Uri.encodeComponent(id)}');
  }

  @override
  Future<List<FormInfo>> listForms(String sessionID) async {
    final r = await _request('GET', '/api/session/${Uri.encodeComponent(sessionID)}/form');
    return asList(asMap(r.json)['data']).map((e) => FormInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<void> replyForm(String sessionID, String formID, Map<String, dynamic> answer) async {
    await _request('POST', '/api/session/${Uri.encodeComponent(sessionID)}/form/${Uri.encodeComponent(formID)}/reply', body: {'answer': answer});
  }

  @override
  Future<void> cancelForm(String sessionID, String formID, {String? message}) async {
    await _request('DELETE', '/api/session/${Uri.encodeComponent(sessionID)}/form/${Uri.encodeComponent(formID)}', query: {if (message != null) 'message': message});
  }

  // ── Catalog ─────────────────────────────────────────────────────────────
  @override
  Future<List<ProviderInfo>> listProviders({String? directory}) async {
    final r = await _request('GET', '/api/provider', query: _loc(directory));
    return asList(asMap(r.json)['data']).map((e) => ProviderInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<List<ModelInfo>> listModels({String? directory}) async {
    final r = await _request('GET', '/api/model', query: _loc(directory));
    final models = asList(asMap(r.json)['data']).map((e) => ModelInfo.fromJson(asMap(e))).toList();
    if (models.isNotEmpty) return models;
    // Some servers expose configured models only through their provider entry.
    try {
      final providers = await listProviders(directory: directory);
      return providers.expand((p) => p.models).toList();
    } catch (_) {
      return models;
    }
  }

  @override
  Future<List<AgentInfo>> listAgents({String? directory}) async {
    final r = await _request('GET', '/api/agent', query: _loc(directory));
    return asList(asMap(r.json)['data']).map((e) => AgentInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<List<McpServerInfo>> listMcp({String? directory}) async {
    final r = await _request('GET', '/api/mcp', query: _loc(directory));
    return asList(asMap(r.json)['data']).map((e) => McpServerInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<void> connectMcp(String server, {String? directory}) async {
    await _request('POST', '/api/experimental/mcp/${Uri.encodeComponent(server)}/connect', query: _loc(directory));
  }

  @override
  Future<void> disconnectMcp(String server, {String? directory}) async {
    await _request('POST', '/api/experimental/mcp/${Uri.encodeComponent(server)}/disconnect', query: _loc(directory));
  }

  @override
  Future<List<SkillInfo>> listSkills({String? directory}) async {
    try {
      final r = await _request('GET', '/api/skill', query: _loc(directory));
      return asList(asMap(r.json)['data']).map((e) => SkillInfo.fromJson(asMap(e))).toList();
    } on TransportException catch (e) {
      if (e.kind == TransportErrorKind.notFound) return const [];
      rethrow;
    }
  }

  @override
  Future<List<CommandInfo>> listCommands({String? directory}) async {
    final r = await _request('GET', '/api/command', query: _loc(directory));
    return asList(asMap(r.json)['data']).map((e) => CommandInfo.fromJson(asMap(e))).toList();
  }

  // ── Files, VCS, worktrees ───────────────────────────────────────────────
  @override
  Future<List<FsEntry>> listFs(String path, {String? directory}) async {
    final r = await _requestLoc('GET', '/api/fs/list', directory: directory, extra: {'path': path});
    return asList(asMap(r.json)['data']).map((e) => FsEntry.fromJson(asMap(e))).toList();
  }

  @override
  Future<String> readFs(String path, {String? directory}) async {
    final r = await _requestLoc('GET', '/api/fs/read/${_encPath(path)}', directory: directory, raw: true);
    return r.text ?? '';
  }

  @override
  Future<List<int>> readFsBytes(String path, {String? directory}) async {
    final r = await _requestLoc('GET', '/api/fs/read/${_encPath(path)}', directory: directory, raw: true);
    return r.bytes ?? utf8.encode(r.text ?? '');
  }

  @override
  Future<List<FsEntry>> findFs(String query, {String? directory, int limit = 30}) async {
    final r = await _requestLoc('GET', '/api/fs/find', directory: directory, extra: {'query': query, 'limit': '$limit'});
    return asList(asMap(r.json)['data']).map((e) => FsEntry.fromJson(asMap(e))).toList();
  }

  @override
  Future<VcsInfo> vcs({String? directory}) async {
    final r = await _requestLoc('GET', '/api/vcs', directory: directory);
    return VcsInfo.fromJson(_data(r));
  }

  @override
  Future<List<VcsFileStatus>> vcsStatus({String? directory}) async {
    final r = await _requestLoc('GET', '/api/vcs/status', directory: directory);
    return asList(asMap(r.json)['data']).map((e) => VcsFileStatus.fromJson(asMap(e))).toList();
  }

  @override
  Future<List<String>> vcsBranches({String? directory}) async {
    final r = await _request('GET', '/api/vcs/branch', query: _loc(directory));
    return asList(asMap(r.json)['data']).map((e) => '$e').toList();
  }

  @override
  Future<List<FileDiffInfo>> vcsDiff({String mode = 'working', String? directory, String? base}) async {
    final r = await _requestLoc('GET', '/api/vcs/diff', directory: directory, extra: {'mode': mode, if (base != null) 'base': base});
    return asList(asMap(r.json)['data']).map((e) => FileDiffInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<List<WorktreeInfo>> listWorktrees(String projectID) async {
    final r = await _request('GET', '/api/worktree', query: {'projectID': projectID});
    final raw = r.json is List ? r.json : (asMap(r.json)['data'] ?? r.json);
    return asList(raw).map((e) => WorktreeInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<WorktreeInfo> createWorktree(String projectID, {String? branch, String? name, String? directory}) async {
    final r = await _request('POST', '/api/worktree', body: {
      'projectID': projectID,
      if (branch != null && branch.isNotEmpty) 'branch': branch,
      if (name != null && name.isNotEmpty) 'name': name,
      if (directory != null && directory.isNotEmpty) 'directory': directory,
    });
    return WorktreeInfo.fromJson(asMap(_data(r)));
  }

  @override
  Future<void> removeWorktree(String projectID, String directory, {bool force = false}) async {
    await _request('DELETE', '/api/worktree', body: {'projectID': projectID, 'directory': directory, 'force': force});
  }

  // ── PTY ─────────────────────────────────────────────────────────────────
  @override
  Future<List<PtyInfo>> listPty({String? directory}) async {
    final r = await _requestLoc('GET', '/api/pty', directory: directory);
    return asList(asMap(r.json)['data']).map((e) => PtyInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<PtyInfo> createPty({String? command, List<String> args = const [], String? cwd, String? title, String? directory}) async {
    final cleanCommand = command?.trim() ?? '';
    final cleanCwd = cwd?.trim() ?? '';
    final r = await _requestLoc('POST', '/api/pty', directory: directory, body: {
      if (cleanCommand.isNotEmpty) 'command': cleanCommand,
      if (args.isNotEmpty) 'args': args,
      if (cleanCwd.isNotEmpty) 'cwd': cleanCwd,
      if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
    });
    return PtyInfo.fromJson(asMap(_data(r)));
  }

  @override
  Future<PtyInfo> updatePty(String id, {int? rows, int? cols, String? title, String? directory}) async {
    final r = await _requestLoc('PUT', '/api/pty/${Uri.encodeComponent(id)}', directory: directory, body: {
      if (title != null) 'title': title,
      if (rows != null && cols != null && rows > 0 && cols > 0) 'size': {'rows': rows, 'cols': cols},
    });
    return PtyInfo.fromJson(asMap(_data(r)));
  }

  @override
  Future<void> deletePty(String id, {String? directory}) async {
    await _requestLoc('DELETE', '/api/pty/${Uri.encodeComponent(id)}', directory: directory);
  }

  @override
  Future<TerminalSocket> connectPty(String id, {int? rows, int? cols, String? directory}) async {
    if (rows != null && cols != null) {
      try {
        await updatePty(id, rows: rows, cols: cols, directory: directory);
      } catch (_) {
        // Resize is best-effort before the socket opens.
      }
    }
    try {
      return await _openPtySocket(id, directory: directory);
    } on TransportException catch (e) {
      if (e.kind != TransportErrorKind.unauthorized && e.kind != TransportErrorKind.notFound) rethrow;
      // Fall back to a single-use ticket.
      final r = await _requestLoc('POST', '/api/pty/${Uri.encodeComponent(id)}/connect-token', directory: directory, headers: {'x-opencode-ticket': '1'});
      final d = asMap(_data(r));
      final ticket = '${d['ticket'] ?? d['token'] ?? d['connectToken'] ?? ''}';
      if (ticket.isEmpty) rethrow;
      return _openPtySocket(id, directory: directory, ticket: ticket);
    }
  }

  Future<TerminalSocket> _openPtySocket(String id, {String? directory, String? ticket}) async {
    final base = Uri.parse(baseUrl);
    final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    final q = <String, String>{'cursor': '-1', ..._loc(directory, {if (ticket != null) 'ticket': ticket}).map((k, v) => MapEntry(k, v ?? ''))};
    final wsUri = Uri(scheme: wsScheme, host: base.host, port: base.hasPort ? base.port : null, path: '${base.path.replaceAll(RegExp(r'/$'), '')}/api/pty/${Uri.encodeComponent(id)}/connect', queryParameters: q);
    final headers = <String, dynamic>{};
    if (ticket == null) {
      headers[HttpHeaders.authorizationHeader] = _basic;
      // The desktop checks that Origin matches the Host header (including the
      // port). Using only the host name gets the upgrade refused with 403.
      headers['origin'] = base.origin;
    }
    try {
      HttpClient? pinned;
      if (pinnedFingerprint != null && pinnedFingerprint!.isNotEmpty) {
        pinned = HttpClient()..badCertificateCallback = (cert, host, port) => certFingerprint(cert.der) == pinnedFingerprint;
      }
      final ws = await WebSocket.connect(wsUri.toString(), headers: headers, customClient: pinned).timeout(const Duration(seconds: 15));
      ws.pingInterval = const Duration(seconds: 20);
      return _WebSocketTerminalSocket(this, id, ws, directory: directory);
    } on WebSocketException catch (e) {
      if (e.message.contains('404')) throw const TransportException('PTY not found', TransportErrorKind.notFound, status: 404);
      // A refused upgrade (403/401) surfaces without a status code. Treat it
      // as unauthorized so connectPty retries with a single-use ticket.
      throw TransportException.unauthorized();
    } on HandshakeException catch (e) {
      throw TransportException.network('TLS handshake failed: ${e.message}');
    } on TimeoutException {
      throw TransportException.network('Terminal connection timed out');
    } on SocketException catch (e) {
      throw TransportException.network(e.message);
    }
  }

  @override
  Future<List<VoiceModelInfo>> listVoiceModels() async {
    final r = await _request('GET', '/api/experimental/voice/models');
    final data = asMap(_data(r));
    return asList(data['models']).map((e) => VoiceModelInfo.fromJson(asMap(e))).toList();
  }

  @override
  Future<void> setSessionInstruction(String sessionID, {required String key, required Object? value}) async {
    await _request(
      'PUT',
      '/api/experimental/session/${Uri.encodeComponent(sessionID)}/instructions/entries/${Uri.encodeComponent(key)}',
      body: {'value': value},
    );
  }

  @override
  Future<void> removeSessionInstruction(String sessionID, {required String key}) async {
    await _request(
      'DELETE',
      '/api/experimental/session/${Uri.encodeComponent(sessionID)}/instructions/entries/${Uri.encodeComponent(key)}',
    );
  }
}

class _WebSocketTerminalSocket implements TerminalSocket {
  final HttpOpenCodeTransport transport;
  final String id;
  final WebSocket ws;
  final String? directory;
  final StreamController<String> _out = StreamController<String>.broadcast();
  late final StreamSubscription<dynamic> _sub;
  late final ByteConversionSink _utf8 = const Utf8Decoder(allowMalformed: true).startChunkedConversion(_StrSink((s) {
    if (!_out.isClosed && s.isNotEmpty) _out.add(s);
  }));

  _WebSocketTerminalSocket(this.transport, this.id, this.ws, {this.directory}) {
    _sub = ws.listen(
      (data) {
        if (data is String) {
          _out.add(data);
        } else if (data is List<int>) {
          if (data.isNotEmpty && data.first == 0) return; // meta control frame {cursor}
          _utf8.add(data);
        }
      },
      onError: (Object e) {
        if (!_out.isClosed) _out.addError(TransportException.network('PTY connection error: $e'));
      },
      onDone: () {
        if (!_out.isClosed) _out.close();
      },
    );
  }

  @override
  Stream<String> get output => _out.stream;

  @override
  void send(String data) {
    try {
      ws.add(data);
    } catch (_) {
      // Socket already closed.
    }
  }

  @override
  Future<void> resize(int rows, int cols) async {
    try {
      await transport.updatePty(id, rows: rows, cols: cols, directory: directory);
    } catch (_) {
      // Resize failure does not close the terminal.
    }
  }

  @override
  Future<void> close() async {
    await _sub.cancel();
    await ws.close();
    if (!_out.isClosed) await _out.close();
  }
}

class _StrSink implements Sink<String> {
  final void Function(String) _f;
  _StrSink(this._f);
  @override
  void add(String data) => _f(data);
  @override
  void close() {}
}
