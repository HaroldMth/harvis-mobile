import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/core/theme.dart';
import 'package:harvis_mobile/protocol/models.dart';
import 'package:harvis_mobile/state/chat_search.dart';
import 'package:harvis_mobile/state/settings.dart';
import 'package:harvis_mobile/state/tool_labels.dart';
import 'package:harvis_mobile/state/turn_presenter.dart';
import 'package:harvis_mobile/ui/tool_cards.dart';
import 'package:shared_preferences/shared_preferences.dart';

ToolStepItem step(String id, String name, {Map<String, dynamic> input = const {}, String out = '', String? err, String status = 'completed', Map<String, dynamic> meta = const {}}) =>
    ToolStepItem(id: id, name: name, status: status, summary: toolLabel(name, input), input: input, outputText: out, errorText: err, metadata: meta);

void main() {
  test('revert starts at the prompt of the latest reply only', () {
    const msgs = [
      SessionMessage(id: 'u1', type: 'user', created: 1),
      SessionMessage(id: 'a1', type: 'assistant', created: 2),
      SessionMessage(id: 'u2', type: 'user', created: 3),
      SessionMessage(id: 'a2', type: 'assistant', created: 4),
      SessionMessage(id: 'a3', type: 'assistant', created: 5),
    ];
    expect(revertBoundaryFor(msgs, ['a2', 'a3']), 'u2');
    expect(revertBoundaryFor(msgs, ['a1']), isNull);
    expect(revertBoundaryFor(msgs, ['missing']), isNull);
    expect(revertBoundaryFor(msgs, const []), isNull);
  });

  test('tool labels use plain words and fall back to Used name', () {
    expect(toolLabel('read', {'filePath': '/tmp/app/file.py'}), 'Read file.py');
    expect(toolLabel('bash', {'command': 'git status'}), 'Ran git status');
    expect(toolLabel('shell_exec', {'cmd': 'pytest -q'}), 'Ran pytest -q');
    expect(toolLabel('volume_control', {'action': 'up'}), 'Volume up');
    expect(toolLabel('harvis_create_plan', {'task': 'x'}), 'Created plan');
    expect(toolLabel('weird_new_tool', {}), 'Used weird_new_tool');
    expect(toolLabel('execute', {'code': 'x'}, ['Read a.py', 'Ran ls']), 'Used 2 tools: Read a.py, Ran ls');
  });

  test('ordered timeline preserves thought, tool, message order across messages', () {
    final msgs = [
      const SessionMessage(id: 'u', type: 'user', created: 1, text: 'do it'),
      const SessionMessage(
        id: 'a1',
        type: 'assistant',
        created: 2,
        content: [
          ContentPart(type: 'reasoning', text: 'plan first'),
          ContentPart(type: 'tool', name: 'read', toolId: 't1', toolState: ToolState(status: 'completed', input: {'filePath': 'a.py'})),
          ContentPart(type: 'text', text: 'checking more'),
        ],
      ),
      const SessionMessage(
        id: 'a2',
        type: 'assistant',
        created: 3,
        content: [
          ContentPart(type: 'tool', name: 'webfetch', toolId: 't2', toolState: ToolState(status: 'completed', input: {'url': 'https://example.com'})),
          ContentPart(type: 'text', text: 'done'),
        ],
      ),
    ];
    final turns = TurnPresenter.group(msgs, sessionRunning: true);
    final a = turns[1] as AssistantTurn;
    expect(a.events.map((e) => e.runtimeType).toList(), [ThoughtEvent, ToolTurnEvent, MessageEvent, ToolTurnEvent, MessageEvent]);
    expect(a.running, isTrue);
    expect((a.events[1] as ToolTurnEvent).step.label, 'Read a.py');
  });

  test('repeated consecutive tool calls group together', () {
    final events = <TurnEvent>[
      ThoughtEvent('look'),
      ToolTurnEvent(step('1', 'read', input: {'filePath': 'a'})),
      ToolTurnEvent(step('2', 'read', input: {'filePath': 'b'})),
      ToolTurnEvent(step('3', 'read', input: {'filePath': 'c'})),
      MessageEvent('done'),
    ];
    final grouped = groupRepeatedToolEvents(events);
    expect(grouped.length, 3);
    expect((grouped[1] as ToolCallGroup).label, 'Read 3 files');
    expect((grouped[1] as ToolCallGroup).steps.length, 3);
  });

  test('mixed calls group between messages and the running one stays visible', () {
    final grouped = groupRepeatedToolEvents([
      const ThoughtEvent('look', durationMs: 11000),
      const MessageEvent('Hey'),
      ToolTurnEvent(step('1', 'read', input: {'filePath': 'a.py'})),
      ToolTurnEvent(step('2', 'bash', input: {'command': 'ls'})),
      const MessageEvent('Heads up'),
      ToolTurnEvent(step('3', 'read', input: {'filePath': 'b.py'})),
      ToolTurnEvent(step('4', 'read', input: {'filePath': 'file.py'}, status: 'running')),
    ]);
    expect(grouped.length, 6);
    expect((grouped[2] as ToolCallGroup).label, 'Executed 2 tools');
    expect((grouped.last as ToolTurnEvent).step.id, '4');
    expect(inProgressLabel('Read file.py'), 'Reading file.py');
  });

  test('a thought keeps the time the server reports', () {
    final part = ContentPart.fromJson({'type': 'reasoning', 'text': 'x', 'time': {'created': 1000, 'completed': 12000}});
    expect(part.durationMs, 11000);
  });

  test('web results and plan checklists come from real tool output', () {
    final web = extractWebResults(
      'web_search',
      '[{"title":"Flutter","url":"https://flutter.dev"},{"title":"Dart","url":"https://dart.dev"}]',
      {'query': 'flutter'},
    );
    expect(web.map((r) => r.title), ['Flutter', 'Dart']);
    expect(web.first.url, 'https://flutter.dev');

    final plan = extractPlanFromStep('update_task', '', {'content': '# Goal\n- [x] one step\n- [ ] two step'});
    expect(plan.length, 2);
    expect(plan[0].done, isTrue);
    expect(plan[1].text, 'two step');
  });

  test('error reason is taken before raw traceback', () {
    expect(plainErrorText('Traceback\n  File "a.py"\nError: command not found'), 'command not found');
    expect(plainErrorText('{"message": "permission denied"}'), 'permission denied');
    expect(plainErrorText(''), 'The step failed.');
  });

  test('shell and edit metadata feed exit code, duration and changes', () {
    final shell = step('s', 'bash', input: {'command': 'ls'}, meta: {'exitCode': 2});
    expect(shell.exitCode, 2);
    expect(shell.duration, isNull);
    final edit = step('e', 'edit', input: {'filePath': 'x.dart', 'oldString': 'a', 'newString': 'b'});
    expect(stepChanges(edit).length, 2);
    final turn = AssistantTurn(
      id: 't', created: 1, primaryMessageId: 'm', messageIds: const ['m'],
      reasoningSteps: const [], toolSteps: [edit, shell], textBlocks: const ['ok'], attachments: const [], errors: const [],
    );
    expect(turn.changedFiles.keys, ['x.dart']);
    expect(turn.shellSteps.length, 1);
  });

  test('chat search filters by text, files, commands and errors', () {
    final turns = <TimelineTurn>[
      const UserTurn(id: 'u', created: 1, message: SessionMessage(id: 'u', type: 'user', text: 'fix login bug')),
      AssistantTurn(
        id: 't', created: 2, primaryMessageId: 'a', messageIds: const ['a'],
        reasoningSteps: const ['thinking'],
        toolSteps: [
          step('1', 'read', input: {'filePath': 'lib/login.dart'}),
          step('2', 'bash', input: {'command': 'git status'}),
          step('3', 'bash', input: {'command': 'pytest'}, err: 'test failed', status: 'error'),
        ],
        textBlocks: const ['all done'], attachments: const [], errors: const [],
      ),
    ];
    expect(filterTurns(turns, 'login', ChatSearchFilter.all).length, 2);
    expect(filterTurns(turns, '', ChatSearchFilter.files).length, 1);
    expect(filterTurns(turns, 'git', ChatSearchFilter.commands).length, 1);
    expect(filterTurns(turns, 'failed', ChatSearchFilter.errors).length, 1);
    expect(filterTurns(turns, 'nomatch', ChatSearchFilter.all), isEmpty);
  });

  test('chat density and thoughts settings persist', () async {
    SharedPreferences.setMockInitialValues({});
    final s = await AppSettings.load();
    expect(s.chatDensity, 'detailed');
    expect(s.showThoughts, isTrue);
    s.setChatDensity('compact');
    s.setShowThoughts(false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final s2 = await AppSettings.load();
    expect(s2.chatDensity, 'compact');
    expect(s2.showThoughts, isFalse);
  });

  testWidgets('rich tool cards show error reason, shell details, web links and repeated groups', (tester) async {
    var retried = false;
    var reran = false;
    final errorStep = step('e', 'bash', input: {'command': 'make'}, err: 'Traceback\nError: make failed', status: 'error');
    final shellStep = step('s', 'bash', input: {'command': 'git status'}, out: 'clean', meta: {'exitCode': 0});
    final webStep = step('w', 'web_search', input: {'query': 'dart'}, out: '[{"title":"Dart","url":"https://dart.dev"}]');
    final group = ToolCallGroup(
      label: 'Read 2 files',
      category: ToolCategory.read,
      steps: [step('r1', 'read', input: {'filePath': 'a.py'}), step('r2', 'read', input: {'filePath': 'b.py'})],
    );
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: HarvisTheme.build(HarvisThemeId.claudeDark),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              ToolStepCard(step: errorStep, onDetails: () {}, onRetry: (_) => retried = true),
              ToolStepCard(step: shellStep, onDetails: () {}, onRerun: (_) => reran = true),
              ToolStepCard(step: webStep, onDetails: () {}),
              RepeatedToolCard(group: group, onDetails: () {}),
            ],
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('make failed'), findsOneWidget);
    expect(find.text('Raw output'), findsOneWidget);
    expect(find.textContaining('Ran git status'), findsOneWidget);
    await tester.tap(find.textContaining('Ran git status'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('clean'), findsOneWidget);
    expect(find.textContaining('Searched web: dart'), findsOneWidget);
    await tester.tap(find.textContaining('Searched web: dart'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Dart'), findsOneWidget);
    expect(find.text('Read 2 files'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
    await tester.tap(find.byTooltip('Re-run command'));
    expect(reran, isTrue);
  });
}
