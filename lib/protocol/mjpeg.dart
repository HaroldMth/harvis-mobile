import 'dart:convert';
import 'dart:typed_data';

/// Incremental parser for the companion's `multipart/x-mixed-replace` live
/// view. Each part is `--boundary`, headers (with a `Content-Length`), a blank
/// line, then that many JPEG bytes. Feed it network chunks of any size and it
/// returns every complete JPEG frame found so far.
class MjpegParser {
  static const int _maxHeaderBytes = 4096;
  static final RegExp _lengthRe = RegExp(r'content-length:\s*(\d+)', caseSensitive: false);

  Uint8List _buf = Uint8List(0);
  int _need = -1;

  /// Bytes buffered but not yet returned as a frame (for tests).
  int get buffered => _buf.length;

  List<Uint8List> add(List<int> chunk) {
    if (_buf.isEmpty) {
      _buf = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    } else {
      final merged = Uint8List(_buf.length + chunk.length);
      merged.setAll(0, _buf);
      merged.setAll(_buf.length, chunk);
      _buf = merged;
    }
    final frames = <Uint8List>[];
    while (true) {
      if (_need < 0) {
        final end = _headerEnd(_buf);
        if (end < 0) {
          if (_buf.length > _maxHeaderBytes) {
            throw const FormatException('Live view stream is malformed (no part header)');
          }
          break;
        }
        final header = latin1.decode(Uint8List.sublistView(_buf, 0, end));
        final m = _lengthRe.firstMatch(header);
        if (m == null) {
          throw const FormatException('Live view stream part has no Content-Length');
        }
        _need = int.parse(m.group(1)!);
        _buf = Uint8List.sublistView(_buf, end + 4);
      }
      if (_buf.length < _need) break;
      frames.add(Uint8List.sublistView(_buf, 0, _need));
      _buf = Uint8List.sublistView(_buf, _need);
      _need = -1;
    }
    return frames;
  }

  static int _headerEnd(Uint8List b) {
    for (var i = 0; i + 3 < b.length; i++) {
      if (b[i] == 13 && b[i + 1] == 10 && b[i + 2] == 13 && b[i + 3] == 10) return i;
    }
    return -1;
  }
}
