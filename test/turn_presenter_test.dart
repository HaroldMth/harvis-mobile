import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/protocol/models.dart';
import 'package:harvis_mobile/state/turn_presenter.dart';

void main() {
  test('TurnPresenter folds consecutive assistant/tool steps into a single AssistantTurn', () {
    final att1 = jsonEncode({
      'id': 'att_111111111111',
      'file_path': '/home/harold/HARVIS/README.md',
      'title': 'README',
      'summary': 'Overview',
      'kind': 'markdown',
      'buttons': [
        {'label': 'Summarize', 'prompt': 'Summarize README', 'style': 'primary'},
      ],
    });
    final att2 = jsonEncode({
      'id': 'att_222222222222',
      'file_path': '/home/harold/HARVIS/a.diff',
      'title': 'Patch',
      'summary': 'Changes',
      'kind': 'diff',
      'buttons': [],
    });
    final att3 = jsonEncode({
      'id': 'att_333333333333',
      'file_path': '/home/harold/HARVIS/shot.png',
      'title': 'Screenshot',
      'summary': 'Capture',
      'kind': 'image',
    });

    final msgs = [
      const SessionMessage(id: 'msg_u1', type: 'user', created: 1000, text: 'check everything'),
      const SessionMessage(
        id: 'msg_a1',
        type: 'assistant',
        created: 1100,
        content: [
          ContentPart(type: 'reasoning', text: 'Planning how to inspect files'),
          ContentPart(
            type: 'tool',
            name: 'read',
            toolId: 't1',
            toolState: ToolState(status: 'completed', input: {'path': 'README.md'}),
          ),
        ],
      ),
      SessionMessage(
        id: 'msg_a2',
        type: 'assistant',
        created: 1200,
        content: [
          ContentPart(
            type: 'tool',
            name: 'execute',
            toolId: 't2',
            toolState: ToolState(
              status: 'completed',
              input: {'code': 'send_attachments()'},
              content: [
                {'type': 'text', 'text': '╭─ 📎 README — [markdown]\n│ Overview\n╰─ /home/harold/HARVIS/README.md\nHARVIS_ATTACHMENT:$att1'},
                {'type': 'text', 'text': 'HARVIS_ATTACHMENT:$att2'},
              ],
            ),
          ),
        ],
      ),
      SessionMessage(
        id: 'msg_a3',
        type: 'assistant',
        created: 1300,
        completed: 1400,
        model: const ModelRef(providerID: 'opencode', id: 'deepseek-v4.1-flash-free'),
        content: [
          ContentPart(
            type: 'text',
            text: 'All set Harold!\nHARVIS_ATTACHMENT:$att3',
          ),
        ],
      ),
    ];

    final turns = TurnPresenter.group(msgs, sessionRunning: false);
    expect(turns.length, 2);
    expect(turns[0], isA<UserTurn>());
    expect(turns[1], isA<AssistantTurn>());

    final assistant = turns[1] as AssistantTurn;
    expect(assistant.messageIds, ['msg_a1', 'msg_a2', 'msg_a3']);
    expect(assistant.reasoningSteps.length, 1);
    expect(assistant.toolSteps.length, 2);
    expect(assistant.attachments.length, 3);
    expect(assistant.attachments.map((a) => a.id), ['att_111111111111', 'att_222222222222', 'att_333333333333']);
    expect(assistant.fullText, 'All set Harold!');
    expect(assistant.completedAt, 1400);
  });

  test('TurnPresenter supports zero attachments when none are emitted', () {
    final msgs = [
      const SessionMessage(id: 'msg_u1', type: 'user', text: 'hi'),
      const SessionMessage(
        id: 'msg_a1',
        type: 'assistant',
        content: [ContentPart(type: 'text', text: 'Hey Harold!')],
      ),
    ];
    final turns = TurnPresenter.group(msgs);
    expect(turns.length, 2);
    final a = turns[1] as AssistantTurn;
    expect(a.attachments, isEmpty);
    expect(a.toolSteps, isEmpty);
  });
}
