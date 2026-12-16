/// Unified diff parsing for syntax-colored diff viewers and side-by-side mode.
enum DiffLineKind { add, del, context, meta }

class DiffLine {
  final DiffLineKind kind;
  final String text;
  final int? oldNo;
  final int? newNo;
  const DiffLine(this.kind, this.text, {this.oldNo, this.newNo});

  String get prefix => switch (kind) {
        DiffLineKind.add => '+',
        DiffLineKind.del => '-',
        DiffLineKind.context => ' ',
        DiffLineKind.meta => '',
      };
}

class DiffHunk {
  final String header;
  final int oldStart;
  final int oldLines;
  final int newStart;
  final int newLines;
  final List<DiffLine> lines;
  const DiffHunk({
    required this.header,
    required this.oldStart,
    required this.oldLines,
    required this.newStart,
    required this.newLines,
    required this.lines,
  });

  /// Pairs deletions with additions for side-by-side rendering.
  List<SideRow> toSideRows() {
    final rows = <SideRow>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      if (line.kind == DiffLineKind.context || line.kind == DiffLineKind.meta) {
        rows.add(SideRow(left: line.kind == DiffLineKind.context ? line : null, right: line.kind == DiffLineKind.context ? line : null, meta: line.kind == DiffLineKind.meta ? line : null));
        i++;
        continue;
      }
      final dels = <DiffLine>[];
      final adds = <DiffLine>[];
      while (i < lines.length && lines[i].kind == DiffLineKind.del) {
        dels.add(lines[i]);
        i++;
      }
      while (i < lines.length && lines[i].kind == DiffLineKind.add) {
        adds.add(lines[i]);
        i++;
      }
      // Interleaved adds then dels (should not normally happen, but handle).
      if (dels.isEmpty && adds.isEmpty) {
        i++;
        continue;
      }
      final n = dels.length > adds.length ? dels.length : adds.length;
      for (var k = 0; k < n; k++) {
        rows.add(SideRow(left: k < dels.length ? dels[k] : null, right: k < adds.length ? adds[k] : null));
      }
    }
    return rows;
  }
}

class SideRow {
  final DiffLine? left;
  final DiffLine? right;
  final DiffLine? meta;
  const SideRow({this.left, this.right, this.meta});
}

final _hunkHeader = RegExp(r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@(.*)$');

List<DiffHunk> parseUnifiedDiff(String patch) {
  final hunks = <DiffHunk>[];
  var i = 0;
  var oldNo = 0;
  var newNo = 0;
  List<String> currentHeader = [];
  final lines = patch.split('\n');

  void flushHeader() {
    if (currentHeader.isEmpty) return;
    // Files headers (--- / +++) are metadata rows inside the previous hunk if
    // no hunk is open; emit them as a synthetic meta hunk.
    hunks.add(DiffHunk(
      header: '',
      oldStart: 0,
      oldLines: 0,
      newStart: 0,
      newLines: 0,
      lines: currentHeader.map((l) => DiffLine(DiffLineKind.meta, l)).toList(),
    ));
    currentHeader = [];
  }

  while (i < lines.length) {
    final raw = lines[i];
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    final m = _hunkHeader.firstMatch(line);
    if (m == null) {
      if (line.startsWith('diff --git') || line.startsWith('index ') || line.startsWith('--- ') || line.startsWith('+++ ') || line.startsWith('new file') || line.startsWith('deleted file') || line.startsWith('similarity ')) {
        currentHeader.add(line);
      }
      i++;
      continue;
    }
    flushHeader();
    final oStart = int.parse(m.group(1)!);
    final oLen = m.group(2) == null ? 1 : int.parse(m.group(2)!);
    final nStart = int.parse(m.group(3)!);
    final nLen = m.group(4) == null ? 1 : int.parse(m.group(4)!);
    oldNo = oStart;
    newNo = nStart;
    final body = <DiffLine>[];
    i++;
    while (i < lines.length) {
      var l = lines[i];
      if (l.endsWith('\r')) l = l.substring(0, l.length - 1);
      if (l.startsWith('@@ ') || l.startsWith('diff --git')) break;
      if (l.startsWith('\\')) {
        body.add(DiffLine(DiffLineKind.meta, l));
        i++;
        continue;
      }
      if (l.startsWith('+')) {
        body.add(DiffLine(DiffLineKind.add, l.substring(1), newNo: newNo++));
      } else if (l.startsWith('-')) {
        body.add(DiffLine(DiffLineKind.del, l.substring(1), oldNo: oldNo++));
      } else if (l.startsWith(' ') || l.isEmpty) {
        final text = l.isEmpty ? '' : l.substring(1);
        // Trailing empty line at end of patch is not a context line.
        if (l.isEmpty && i == lines.length - 1) {
          i++;
          break;
        }
        body.add(DiffLine(DiffLineKind.context, text, oldNo: oldNo++, newNo: newNo++));
      } else {
        // Unexpected line: keep as context without numbers.
        body.add(DiffLine(DiffLineKind.context, l));
      }
      i++;
    }
    hunks.add(DiffHunk(header: line, oldStart: oStart, oldLines: oLen, newStart: nStart, newLines: nLen, lines: body));
  }
  flushHeader();
  return hunks;
}
