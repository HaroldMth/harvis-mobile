import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'models.dart';

/// A single Server-Sent Event frame.
class SseFrame {
  final String? id;
  final String? event;
  final String data;
  const SseFrame({this.id, this.event, required this.data});
}

/// Incremental SSE parser. Feed decoded text chunks; complete frames are
/// returned. Handles `\n\n` and `\r\n\r\n` separators, multi-line `data:`
/// fields, comments (`: heartbeat`) and fields without a space after `:`.
class SseParser {
  final StringBuffer _buf = StringBuffer();
  String? _pendingId;
  String? _pendingEvent;

  List<SseFrame> add(String chunk) {
    _buf.write(chunk);
    final text = _buf.toString();
    final frames = <SseFrame>[];
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      int sepLen = 0;
      if (text.startsWith('\r\n\r\n', i)) {
        sepLen = 4;
      } else if (text.startsWith('\n\n', i)) {
        sepLen = 2;
      } else if (text.startsWith('\r\r', i)) {
        sepLen = 2;
      }
      if (sepLen == 0) continue;
      final raw = text.substring(start, i);
      start = i + sepLen;
      i += sepLen - 1;
      final frame = _parseFrame(raw);
      if (frame != null) frames.add(frame);
    }
    final rest = text.substring(start);
    _buf
      ..clear()
      ..write(rest);
    return frames;
  }

  SseFrame? _parseFrame(String raw) {
    final data = <String>[];
    var sawField = false;
    for (final line in raw.split(RegExp(r'\r\n|\r|\n'))) {
      if (line.isEmpty || line.startsWith(':')) continue;
      final colon = line.indexOf(':');
      final field = colon < 0 ? line : line.substring(0, colon);
      var value = colon < 0 ? '' : line.substring(colon + 1);
      if (value.startsWith(' ')) value = value.substring(1);
      switch (field) {
        case 'data':
          data.add(value);
          sawField = true;
          break;
        case 'id':
          _pendingId = value;
          break;
        case 'event':
          _pendingEvent = value;
          break;
        default:
          break;
      }
    }
    if (!sawField) return null;
    final frame = SseFrame(id: _pendingId, event: _pendingEvent, data: data.join('\n'));
    _pendingId = null;
    _pendingEvent = null;
    return frame;
  }

  void reset() {
    _buf.clear();
    _pendingId = null;
    _pendingEvent = null;
  }
}

/// Parses one SSE frame into a [SessionEvent]. Returns null for heartbeats,
/// `[DONE]`, or frames that are not JSON event objects.
SessionEvent? decodeEventFrame(SseFrame frame) {
  final raw = frame.data.trim();
  if (raw.isEmpty || raw == '[DONE]') return null;
  try {
    final map = asMap(jsonDecode(raw));
    if (map['type'] == null) return null;
    return SessionEvent.fromJson(map);
  } catch (_) {
    return null;
  }
}

/// Decodes a raw event JSON string into a [SessionEvent].
SessionEvent? decodeEventJson(String raw) {
  try {
    final map = asMap(jsonDecode(raw));
    if (map['type'] == null) return null;
    return SessionEvent.fromJson(map);
  } catch (_) {
    return null;
  }
}

/// Exponential backoff with jitter for SSE/WebSocket reconnects.
class Backoff {
  final Duration base;
  final Duration cap;
  final double jitter;
  final Random _rng;

  Backoff({
    this.base = const Duration(milliseconds: 500),
    this.cap = const Duration(seconds: 15),
    this.jitter = 0.25,
    Random? random,
  }) : _rng = random ?? Random();

  /// Delay for reconnect attempt [attempt] (0-based): base * 2^attempt,
  /// capped, then multiplied by (1 ± jitter) using a random factor.
  Duration delay(int attempt) {
    final exp = base.inMilliseconds * pow(2, attempt.clamp(0, 12)).toDouble();
    final capped = min(exp, cap.inMilliseconds.toDouble());
    final factor = 1 + (_rng.nextDouble() * 2 - 1) * jitter;
    final ms = (capped * factor).round();
    final floor = (capped * (1 - jitter)).floor();
    final ceiling = (capped * (1 + jitter)).ceil();
    final lo = floor < 1 ? 1 : floor;
    final hi = ceiling < lo ? lo : ceiling;
    return Duration(milliseconds: ms.clamp(lo, hi));
  }
}

/// A resilient event stream. [connect] opens one SSE connection attempt;
/// [onConnected] runs after each successful connection (catch-up sync);
/// [onEvent] receives decoded events. On disconnect or error, it reconnects
/// with exponential backoff + jitter. [shouldReconnect] allows the owner to
/// stop it (e.g. on revoked auth).
class SseReconnector {
  final Stream<SessionEvent> Function() connect;
  final Future<void> Function()? onConnected;
  final void Function(SessionEvent event)? onEvent;
  final void Function(Object error, int attempt)? onError;
  final void Function(int attempt)? onReconnecting;
  final Backoff backoff;
  final bool Function()? shouldReconnect;

  StreamSubscription<SessionEvent>? _sub;
  Timer? _timer;
  int _attempt = 0;
  bool _running = false;
  bool _connectedOnce = false;

  SseReconnector({
    required this.connect,
    this.onConnected,
    this.onEvent,
    this.onError,
    this.onReconnecting,
    Backoff? backoff,
    this.shouldReconnect,
  }) : backoff = backoff ?? Backoff();

  int get attempt => _attempt;
  bool get isRunning => _running;
  int get reconnectCount => _connectedOnce ? _attempt : 0;

  void start() {
    if (_running) return;
    _running = true;
    _open();
  }

  void _open() {
    if (!_running) return;
    _sub?.cancel();
    var gotConnection = false;
    try {
      final stream = connect();
      _sub = stream.listen(
        (event) {
          if (!gotConnection) {
            gotConnection = true;
            _attempt = 0;
            _connectedOnce = true;
            if (onConnected != null) {
              Future<void>.sync(onConnected!).catchError((Object e) {
                onError?.call(e, 0);
              });
            }
          }
          onEvent?.call(event);
        },
        onError: (Object error, StackTrace st) {
          _handleDrop(error);
        },
        onDone: () {
          _handleDrop(StateError('event stream closed'));
        },
        cancelOnError: true,
      );
    } catch (error) {
      _handleDrop(error);
    }
  }

  void _handleDrop(Object error) {
    if (!_running) return;
    _sub?.cancel();
    _sub = null;
    onError?.call(error, _attempt);
    if (shouldReconnect != null && !shouldReconnect!()) {
      stop();
      return;
    }
    final delay = backoff.delay(_attempt);
    _attempt++;
    onReconnecting?.call(_attempt);
    _timer?.cancel();
    _timer = Timer(delay, _open);
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    _sub?.cancel();
    _sub = null;
  }
}
