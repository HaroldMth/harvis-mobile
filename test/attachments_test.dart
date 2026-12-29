import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/protocol/attachments.dart';
import 'package:harvis_mobile/protocol/diff_parser.dart';
import 'package:harvis_mobile/protocol/models.dart';
import 'package:harvis_mobile/ui/attachment_viewer.dart';

void main() {
  test('attachment record parses buttons and caps at two', () {
    final rec = AttachmentRecord.fromJson({
      'id': 'att_aaaaaaaaaaaa',
      'file_path': '/tmp/plan.md',
      'title': 'Plan',
      'summary': '5 steps',
      'kind': 'markdown',
      'size': 42,
      'buttons': [
        {'label': 'BUILD', 'prompt': 'go', 'style': 'primary'},
        {'label': 'Revise', 'prompt': 'change', 'confirm': true},
        {'label': 'Third', 'prompt': 'never'},
      ],
    });
    expect(rec.kind, 'markdown');
    expect(rec.buttons.length, 2);
    expect(rec.buttons.first.isPrimary, isTrue);
    expect(rec.buttons.last.confirm, isTrue);
  });

  test('virtual desktop defaults to read_only', () {
    expect(const VDeskStatus().readOnly, isTrue);
    final interactive = VDeskStatus.fromJson({'mode': 'interactive', 'running': true});
    expect(interactive.readOnly, isFalse);
    expect(interactive.running, isTrue);
  });

  test('attachment view parses viewer payload', () {
    final v = AttachmentView.fromJson({
      'id': 'att_aaaaaaaaaaaa',
      'kind': 'table',
      'viewer': {'headers': ['a', 'b'], 'rows': [['1', '2']], 'row_count': 1},
    });
    expect(v.viewer['headers'], ['a', 'b']);
  });

  test('diff parser still splits hunks for the diff viewer', () {
    final hunks = parseUnifiedDiff('@@ -1,2 +1,2 @@\n-old\n+new\n keep\n');
    expect(hunks.length, 1);
    expect(hunks.first.lines.any((l) => l.kind == DiffLineKind.add), isTrue);
    expect(hunks.first.lines.any((l) => l.kind == DiffLineKind.del), isTrue);
  });

  testWidgets('attachment card shows title, summary and buttons', (tester) async {
    const rec = AttachmentRecord(
      id: 'att_aaaaaaaaaaaa',
      filePath: '/tmp/plan.md',
      title: '1.16.5 Setup Plan',
      summary: '5 steps · isolated',
      kind: 'markdown',
      buttons: [
        AttachmentButton(label: 'BUILD Steps 1-3', prompt: 'go', style: 'primary'),
        AttachmentButton(label: 'Revise Step 2', prompt: 'change'),
      ],
    );
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AttachmentCard(record: rec))));
    expect(find.text('1.16.5 Setup Plan'), findsOneWidget);
    expect(find.textContaining('5 steps'), findsOneWidget);
    expect(find.text('BUILD Steps 1-3'), findsOneWidget);
    expect(find.text('Revise Step 2'), findsOneWidget);
  });

  test('parses Code Mode escaped attachments and metadata.toolCalls fallback', () {
    const marker = 'HARVIS_ATTACHMENT:${'{"id":"att_patch1","title":"harvis-merged.patch","kind":"diff","file_path":"/tmp/harvis-merged.patch"}'}';
    final codeModeText = jsonEncode({'value': 'Attached harvis-merged.patch\n$marker'});
    final parsed = parseInlineAttachments(codeModeText);
    expect(parsed, hasLength(1));
    expect(parsed.first.id, 'att_patch1');
    expect(parsed.first.kind, 'diff');
    expect(parsed.first.filePath, '/tmp/harvis-merged.patch');

    final state = ToolState(
      status: 'completed',
      input: {'code': 'send em all'},
      content: [
        {'type': 'text', 'text': '"[${'{"id":"att_1"}'}`.slice(0, 120)"'}
      ],
      metadata: {
        'toolCalls': [
          {
            'tool': 'harvis-tools.harvis_send_attachment',
            'status': 'completed',
            'input': {
              'file_path': '/home/harold/.local/share/harvis/files/memory/README.md',
              'title': 'Memory README',
              'buttons': [
                {'label': 'Open', 'prompt': 'Open README'}
              ],
            },
          },
          {
            'tool': 'harvis-tools.harvis_send_attachment',
            'status': 'completed',
            'input': {
              'file_path': '/home/harold/.local/share/harvis/files/memory/profile.md',
            },
          },
        ],
      },
    );
    final extracted = extractPartAttachments(
      ContentPart(type: 'tool', toolId: 'part_1', name: 'execute', toolState: state),
    );
    expect(extracted, hasLength(2));
    expect(extracted[0].id, isEmpty);
    expect(extracted[0].title, 'Memory README');
    expect(extracted[0].kind, 'markdown');
    expect(extracted[0].buttons.single.label, 'Open');
    expect(extracted[1].title, 'profile.md');
    expect(extracted[1].kind, 'markdown');
  });
}
