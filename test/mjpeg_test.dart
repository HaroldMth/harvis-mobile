import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/protocol/mjpeg.dart';

Uint8List _part(List<int> jpeg) {
  final head = 'Content-Type: image/jpeg\r\nContent-Length: ${jpeg.length}\r\n\r\n';
  return Uint8List.fromList([...'--harvisframe\r\n'.codeUnits, ...head.codeUnits, ...jpeg, 13, 10]);
}

void main() {
  final frames = <List<int>>[
    [0xff, 0xd8, 1, 2, 3, 0xff, 0xd9],
    // a frame whose body contains the header terminator must not confuse the parser
    [0xff, 0xd8, 13, 10, 13, 10, 0xff, 0xd9],
    List<int>.generate(70000, (i) => i % 251),
  ];
  final stream = Uint8List.fromList([for (final f in frames) ..._part(f)]);

  for (final chunk in [1, 7, 100, 4096, 65536, stream.length]) {
    test('parses all frames with chunk size $chunk', () {
      final parser = MjpegParser();
      final got = <Uint8List>[];
      for (var i = 0; i < stream.length; i += chunk) {
        final end = i + chunk > stream.length ? stream.length : i + chunk;
        got.addAll(parser.add(stream.sublist(i, end)));
      }
      expect(got.length, frames.length);
      for (var i = 0; i < frames.length; i++) {
        expect(got[i], frames[i]);
      }
    });
  }

  test('rejects a part without Content-Length', () {
    final parser = MjpegParser();
    expect(
      () => parser.add('--x\r\nContent-Type: image/jpeg\r\n\r\nabc'.codeUnits),
      throwsFormatException,
    );
  });
}
