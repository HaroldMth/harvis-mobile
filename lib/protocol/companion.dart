import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'mjpeg.dart';
import 'attachments.dart';
import 'models.dart';
import 'http_transport.dart';
import 'transport.dart';

class CompanionStats {
  final double cpuPercent;
  final double ramUsedMb;
  final double ramTotalMb;
  final double diskUsedGb;
  final double diskTotalGb;
  final int batteryPercent;
  final bool batteryCharging;
  final String hostname;
  final double uptimeHours;
  final double load1;
  const CompanionStats({
    this.cpuPercent = 0,
    this.ramUsedMb = 0,
    this.ramTotalMb = 0,
    this.diskUsedGb = 0,
    this.diskTotalGb = 0,
    this.batteryPercent = 0,
    this.batteryCharging = false,
    this.hostname = '',
    this.uptimeHours = 0,
    this.load1 = 0,
  });
  factory CompanionStats.fromJson(Map<String, dynamic> j) => CompanionStats(
        cpuPercent: (j['cpu_percent'] as num?)?.toDouble() ?? 0,
        ramUsedMb: (j['ram_used_mb'] as num?)?.toDouble() ?? 0,
        ramTotalMb: (j['ram_total_mb'] as num?)?.toDouble() ?? 0,
        diskUsedGb: (j['disk_used_gb'] as num?)?.toDouble() ?? 0,
        diskTotalGb: (j['disk_total_gb'] as num?)?.toDouble() ?? 0,
        batteryPercent: (j['battery_percent'] as num?)?.toInt() ?? 0,
        batteryCharging: j['battery_charging'] == true,
        hostname: '${j['hostname'] ?? ''}',
        uptimeHours: (j['uptime_hours'] as num?)?.toDouble() ?? 0,
        load1: (j['load1'] as num?)?.toDouble() ?? 0,
      );
}

/// Whether the desktop can stream its screen and take live input.
class RemoteDesktopStatus {
  final bool available;
  final bool connected;
  final bool streaming;
  final int width;
  final int height;
  final String error;
  const RemoteDesktopStatus({
    this.available = false,
    this.connected = false,
    this.streaming = false,
    this.width = 0,
    this.height = 0,
    this.error = '',
  });
  factory RemoteDesktopStatus.fromJson(Map<String, dynamic> j) => RemoteDesktopStatus(
        available: j['available'] == true,
        connected: j['connected'] == true,
        streaming: j['streaming'] == true,
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        error: '${j['error'] ?? ''}',
      );
}

class CompanionDaemon {
  final String unit;
  final String description;
  final String active;
  final String sub;
  final int pid;
  const CompanionDaemon({required this.unit, this.description = '', this.active = '', this.sub = '', this.pid = 0});
  factory CompanionDaemon.fromJson(Map<String, dynamic> j) => CompanionDaemon(
        unit: '${j['unit'] ?? j['name'] ?? ''}',
        description: '${j['description'] ?? ''}',
        active: '${j['active'] ?? ''}',
        sub: '${j['sub'] ?? ''}',
        pid: (j['pid'] as num?)?.toInt() ?? 0,
      );
  bool get isActive => active == 'active' || sub == 'running';
}

class CompanionMedia {
  final int volume;
  final bool muted;
  final int brightness;
  final String player;
  final String title;
  final String artist;
  final String status;
  final int durationMs; // 0 when the player exposes no length
  final int positionMs;
  final String art; // MPRIS mpris:artUrl, '' when unavailable
  const CompanionMedia({
    this.volume = 0,
    this.muted = false,
    this.brightness = 0,
    this.player = '',
    this.title = '',
    this.artist = '',
    this.status = 'Stopped',
    this.durationMs = 0,
    this.positionMs = 0,
    this.art = '',
  });
  factory CompanionMedia.fromJson(Map<String, dynamic> j) => CompanionMedia(
        volume: (j['volume'] as num?)?.toInt() ?? 0,
        muted: j['muted'] == true,
        brightness: (j['brightness'] as num?)?.toInt() ?? 0,
        player: '${j['player'] ?? ''}',
        title: '${j['title'] ?? ''}',
        artist: '${j['artist'] ?? ''}',
        status: '${j['status'] ?? 'Stopped'}',
        durationMs: (j['duration'] as num?)?.toInt() ?? 0,
        positionMs: (j['position'] as num?)?.toInt() ?? 0,
        art: '${j['art'] ?? ''}',
      );
  bool get isPlaying => status == 'Playing';
}

/// Authenticated client for the HARVIS desktop companion helper
/// (`python -m brain.mobile_companion` in ~/HARVIS).
class HarvCompanionClient {
  final String baseUrl;
  final String token;
  final HttpClient _client;

  HarvCompanionClient({required String baseUrl, required this.token})
      : baseUrl = normalizeBaseUrl(baseUrl),
        _client = HttpClient()..connectionTimeout = const Duration(seconds: 6);

  Future<void> dispose() async => _client.close(force: true);

  Map<String, String> _headers() => {
        if (token.isNotEmpty) HttpHeaders.authorizationHeader: 'Bearer $token',
      };

  Future<Map<String, dynamic>> _json(String method, String path, {Object? body, Map<String, String>? query}) async {
    try {
      var uri = Uri.parse('$baseUrl$path');
      if (query != null && query.isNotEmpty) uri = uri.replace(queryParameters: query);
      final req = await _client.openUrl(method, uri);
      _headers().forEach(req.headers.set);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        req.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final text = await utf8.decoder.bind(resp).join().timeout(const Duration(seconds: 30));
      if (resp.statusCode == 401 || resp.statusCode == 403) throw TransportException.unauthorized('Companion token rejected');
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw TransportException.server('Companion error ${resp.statusCode}: $text', resp.statusCode);
      }
      if (text.isEmpty) return <String, dynamic>{};
      return asMap(jsonDecode(text));
    } on TransportException {
      rethrow;
    } on SocketException catch (e) {
      throw TransportException.network('Companion unreachable: ${e.message}');
    } catch (e) {
      throw TransportException.network('Companion request failed: $e');
    }
  }

  /// Redeems a short-lived pairing code for a device token.
  Future<String> pair(String code, String deviceName) async {
    final r = await _json('POST', '/companion/pair', body: {'code': code, 'device': deviceName});
    return '${r['token'] ?? ''}';
  }

  Future<CompanionStats> stats() async => CompanionStats.fromJson(await _json('GET', '/companion/stats'));

  Future<List<CompanionDaemon>> daemons() async {
    final r = await _json('GET', '/companion/daemons');
    return asList(r['data']).map((e) => CompanionDaemon.fromJson(asMap(e))).toList();
  }

  Future<String> daemonLogs(String unit, {int lines = 120}) async {
    final r = await _json('GET', '/companion/daemons/${Uri.encodeComponent(unit)}/logs', query: {'lines': '$lines'});
    return '${r['logs'] ?? ''}';
  }

  Future<void> killDaemon(String unit) async {
    await _json('POST', '/companion/daemons/${Uri.encodeComponent(unit)}/kill');
  }

  Future<List<int>> screenshot() async {
    final req = await _client.getUrl(Uri.parse('$baseUrl/companion/screenshot'));
    _headers().forEach(req.headers.set);
    final resp = await req.close();
    if (resp.statusCode == 401 || resp.statusCode == 403) throw TransportException.unauthorized('Companion token rejected');
    if (resp.statusCode != 200) throw TransportException.server('Screenshot failed: ${resp.statusCode}', resp.statusCode);
    final b = BytesBuilder(copy: false);
    await for (final c in resp) {
      b.add(c);
    }
    return b.takeBytes();
  }

  Future<void> input(Map<String, dynamic> action) async {
    await _json('POST', '/companion/desktop/input', body: action);
  }

  /// Sends live input events (see brain/remote_desktop.py for the event
  /// shapes: mv, abs, btn, scr, key, txt, combo). Applied in order.
  Future<void> inputBatch(List<Map<String, Object>> events) =>
      _json('POST', '/companion/desktop/input', body: {'type': 'batch', 'events': events});

  Future<RemoteDesktopStatus> remoteStatus() async =>
      RemoteDesktopStatus.fromJson(await _json('GET', '/companion/desktop/remote/status'));

  /// Live JPEG frames of the desktop. Cancelling the subscription closes the
  /// connection, which stops the capture on the desktop once nobody watches.
  Stream<Uint8List> screenStream({int width = 960, int quality = 50, int fps = 15}) async* {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse('$baseUrl/companion/desktop/stream')
          .replace(queryParameters: {'w': '$width', 'q': '$quality', 'fps': '$fps'});
      final req = await client.getUrl(uri);
      _headers().forEach(req.headers.set);
      // The first start may wait for the KDE screen-share prompt on the desktop.
      final resp = await req.close().timeout(const Duration(seconds: 150));
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw TransportException.unauthorized('Companion token rejected');
      }
      if (resp.statusCode != 200) {
        final text = await utf8.decoder.bind(resp).join();
        throw TransportException.server('Remote view error ${resp.statusCode}: $text', resp.statusCode);
      }
      final parser = MjpegParser();
      await for (final chunk in resp) {
        for (final frame in parser.add(chunk)) {
          yield frame;
        }
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<CompanionMedia> media() async => CompanionMedia.fromJson(await _json('GET', '/companion/desktop/media'));

  Future<void> seekMedia(int positionMs) async =>
      _json('POST', '/companion/desktop/media', body: {'action': 'seek', 'position': positionMs});

  /// Downloads the current desktop player artwork (album cover) as PNG/JPEG.
  Future<Uint8List?> artwork() async {
    final req = await _client.getUrl(Uri.parse('$baseUrl/companion/desktop/art'));
    _headers().forEach(req.headers.set);
    final resp = await req.close();
    if (resp.statusCode == 401 || resp.statusCode == 403) throw TransportException.unauthorized('Companion token rejected');
    if (resp.statusCode != 200) return null;
    final b = BytesBuilder(copy: false);
    await for (final c in resp) {
      b.add(c);
    }
    final bytes = b.takeBytes();
    return bytes.isEmpty ? null : bytes;
  }

  Future<void> setVolume(int level) async => _json('POST', '/companion/desktop/volume', body: {'level': level});
  Future<void> setBrightness(int level) async => _json('POST', '/companion/desktop/brightness', body: {'level': level});
  Future<void> mediaAction(String action) async => _json('POST', '/companion/desktop/media', body: {'action': action});

  Future<bool> health() async {
    try {
      final r = await _json('GET', '/health');
      return r['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<String> writeFile(
    String path, {
    String? directory,
    required String content,
    String encoding = 'utf-8',
  }) async {
    final r = await _json(
      'POST',
      '/companion/fs/write',
      body: {
        'path': path,
        if (directory != null && directory.isNotEmpty) 'directory': directory,
        'content': content,
        'encoding': encoding,
      },
    );
    return '${r['path'] ?? path}';
  }

  Future<void> mkdir(String path, {String? directory}) async {
    await _json(
      'POST',
      '/companion/fs/mkdir',
      body: {
        'path': path,
        if (directory != null && directory.isNotEmpty) 'directory': directory,
      },
    );
  }

  Future<void> deletePath(String path, {String? directory}) async {
    await _json(
      'POST',
      '/companion/fs/delete',
      body: {
        'path': path,
        if (directory != null && directory.isNotEmpty) 'directory': directory,
      },
    );
  }

  Future<String> transcribeAudio(List<int> bytes, {String ext = 'm4a'}) async {
    final r = await _json(
      'POST',
      '/companion/stt',
      body: {
        'audio': base64Encode(bytes),
        'ext': ext,
      },
    );
    return '${r['text'] ?? ''}';
  }

  Future<Map<String, dynamic>> ttsStatus() async => _json('GET', '/companion/tts/status');

  Future<Uint8List> synthesizeSpeech(
    String text, {
    String voiceId = 'rrIua2BxiuHg5SA4dAwK',
    String modelId = 'eleven_v3',
  }) async {
    final r = await _json(
      'POST',
      '/companion/tts',
      body: {
        'text': text,
        'voice_id': voiceId,
        'model_id': modelId,
      },
    );
    final raw = '${r['audio'] ?? ''}';
    if (raw.isEmpty) return Uint8List(0);
    return Uint8List.fromList(base64Decode(raw));
  }

  // ── attachments & virtual desktop (Workspace parity) ───────────────────
  Map<String, String> get authHeaders => _headers();

  Future<List<AttachmentRecord>> attachments({int limit = 50}) async {
    final r = await _json('GET', '/companion/attachments', query: {'limit': '$limit'});
    return asList(r['data']).map((e) => AttachmentRecord.fromJson(asMap(e))).toList();
  }

  Future<AttachmentRecord?> resolveAttachment({required String filePath, String title = ''}) async {
    final r = await _json(
      'GET',
      '/companion/attachments/resolve',
      query: {'file_path': filePath, if (title.isNotEmpty) 'title': title},
    );
    final att = r['attachment'];
    return att is Map ? AttachmentRecord.fromJson(asMap(att)) : null;
  }

  Future<AttachmentView> attachmentView(String id, {String? entry}) async {
    final r = await _json(
      'GET',
      '/companion/attachments/$id/view',
      query: (entry == null || entry.isEmpty) ? null : {'entry': entry},
    );
    return AttachmentView.fromJson(r);
  }

  Future<Map<String, dynamic>> attachmentAction(String id, int index, {bool confirm = false}) =>
      _json('POST', '/companion/attachments/$id/action', body: {'index': index, 'confirm': confirm});

  String attachmentRawUrl(String id) => '$baseUrl/companion/attachments/$id/raw';

  Future<VDeskStatus> vdeskStatus() async => VDeskStatus.fromJson(await _json('GET', '/companion/vdesk/status'));

  Future<VDeskStatus> vdeskSetMode(String mode) async {
    final r = await _json('POST', '/companion/vdesk/mode', body: {'mode': mode});
    return VDeskStatus(mode: '${r['mode'] ?? mode}');
  }

  Future<void> vdeskOpen(String url, {String app = 'chrome'}) =>
      _json('POST', '/companion/vdesk/open', body: {'app': app, 'url': url});

  Future<void> vdeskInput(List<Map<String, Object>> events) =>
      _json('POST', '/companion/vdesk/input', body: {'events': events});

  /// Live MJPEG of the isolated virtual desktop.
  Stream<Uint8List> vdeskStream({int quality = 55, int fps = 8}) async* {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final uri = Uri.parse('$baseUrl/companion/vdesk/stream')
          .replace(queryParameters: {'q': '$quality', 'fps': '$fps'});
      final req = await client.getUrl(uri);
      _headers().forEach(req.headers.set);
      final resp = await req.close().timeout(const Duration(seconds: 60));
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw TransportException.unauthorized('Companion token rejected');
      }
      if (resp.statusCode != 200) {
        final text = await utf8.decoder.bind(resp).join();
        throw TransportException.server('Virtual desktop error ${resp.statusCode}: $text', resp.statusCode);
      }
      final parser = MjpegParser();
      await for (final chunk in resp) {
        for (final frame in parser.add(chunk)) {
          yield frame;
        }
      }
    } finally {
      client.close(force: true);
    }
  }

}
