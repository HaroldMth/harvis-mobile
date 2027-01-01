import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harvis_mobile/app.dart';
import 'package:harvis_mobile/core/theme.dart';
import 'package:harvis_mobile/protocol/attachments.dart';
import 'package:harvis_mobile/protocol/models.dart';
import 'package:harvis_mobile/protocol/simulator_transport.dart';
import 'package:harvis_mobile/services/deeplink.dart';
import 'package:harvis_mobile/services/platform_services.dart';
import 'package:harvis_mobile/state/controller.dart';
import 'package:harvis_mobile/state/settings.dart';
import 'package:harvis_mobile/state/turn_presenter.dart';
import 'package:harvis_mobile/ui/attachment_viewer.dart';
import 'package:harvis_mobile/ui/timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<HarvController> _makeController(SimulatorTransport sim) async {
  SharedPreferences.setMockInitialValues({});
  final settings = await AppSettings.load();
  final c = HarvController.test(settings: settings, services: NoopServices(), transport: sim);
  await c.init();
  return c;
}

AssistantTurn _sampleMultiStepTurn({int attachmentCount = 0}) {
  final attachments = <AttachmentRecord>[
    for (var i = 0; i < attachmentCount; i++)
      AttachmentRecord(
        id: 'att_$i',
        filePath: '/home/harold/HARVIS/doc_$i.md',
        title: 'Sample card $i',
        summary: 'Generated summary for artifact $i.',
        kind: i.isEven ? 'markdown' : 'code',
        buttons: i == 0
            ? [
                AttachmentButton(label: 'Build', prompt: 'build $i', style: 'primary'),
                AttachmentButton(label: 'Inspect', prompt: 'inspect $i', style: 'secondary'),
              ]
            : const [],
      ),
  ];

  return AssistantTurn(
    id: 'turn_multi',
    created: 1700000000,
    primaryMessageId: 'msg_a1',
    messageIds: const ['msg_a1', 'msg_a2', 'msg_a3'],
    reasoningSteps: const [
      'Inspecting project structure and active services.',
      'Checking test coverage before replying.',
    ],
    toolSteps: const [
      ToolStepItem(
        id: 't1',
        name: 'read',
        status: 'completed',
        summary: 'Read README.md',
        input: {'filePath': 'README.md'},
        outputText: '# HARVIS',
      ),
      ToolStepItem(
        id: 't2',
        name: 'bash',
        status: 'completed',
        summary: 'Run pytest suite',
        input: {'command': 'pytest -q'},
        outputText: '45 passed in 1.2s',
      ),
      ToolStepItem(
        id: 't3',
        name: 'edit',
        status: 'completed',
        summary: 'Edit lib/ui/chat.dart',
        input: {'filePath': 'lib/ui/chat.dart'},
        outputText: 'Updated chat shell',
      ),
      ToolStepItem(
        id: 't4',
        name: 'webfetch',
        status: 'completed',
        summary: 'Searched Flutter docs',
        input: {'url': 'https://docs.flutter.dev'},
        outputText: '200 OK',
      ),
    ],
    textBlocks: const [
      'Here is the complete summary after running four tools cleanly.',
    ],
    attachments: attachments,
    errors: const [],
    agent: 'build',
    model: const ModelRef(providerID: 'opencode', id: 'deepseek-v4.1-flash-free'),
    running: false,
    isLast: true,
    turnStartedAt: 1000,
    completedAt: 5200,
  );
}

void main() {
  testWidgets('multi-step turn collapses into 1 step header, 1 footer bar, and opens Summary modal', (tester) async {
    final sim = SimulatorTransport();
    final c = await _makeController(sim);
    final turn = _sampleMultiStepTurn(attachmentCount: 0);

    await tester.pumpWidget(
      AppScope(
        controller: c,
        child: MaterialApp(
          theme: HarvisTheme.build(HarvisThemeId.claudeDark),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TurnTile(turn: turn, sessionId: 'ses_sim_home'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Only ONE bottom action row across all 4 tool invocations & 3 step messages.
    expect(find.byTooltip('Copy'), findsOneWidget);
    expect(find.byTooltip('Regenerate'), findsOneWidget);
    expect(find.byTooltip('Share'), findsOneWidget);
    expect(find.byType(AttachmentCard), findsNothing);
    // The four calls sit together in the timeline, with no header above them.
    expect(find.text('Executed 4 tools'), findsOneWidget);
    expect(find.text('4 steps'), findsNothing);

    // The summary sheet opens from the footer menu.
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Step summary'));
    await tester.pumpAndSettle();
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('Read README.md'), findsWidgets);
    expect(find.text('Run pytest suite'), findsWidgets);
    expect(find.text('Edit lib/ui/chat.dart'), findsWidgets);
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Searched Flutter docs'), findsWidgets);
    await tester.tap(find.text('Searched Flutter docs').last);
    await tester.pumpAndSettle();
    expect(find.text('200 OK'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('TurnPresenter + TurnTile render 0..N unlimited optional inline attachments cleanly', (tester) async {
    final sim = SimulatorTransport();
    final c = await _makeController(sim);

    final markers = List.generate(
      4,
      (i) => 'HARVIS_ATTACHMENT:${jsonEncode({
        'id': 'att_$i',
        'file_path': '/home/harold/HARVIS/file_$i.md',
        'title': 'Attachment #$i',
        'summary': 'Summary text $i',
        'kind': i == 1 ? 'code' : 'markdown',
        'buttons': i == 0
            ? [
                {'label': 'Apply', 'prompt': 'apply', 'style': 'primary'},
                {'label': 'Cancel', 'prompt': 'cancel', 'style': 'secondary'},
                {'label': 'Extra Ignored', 'prompt': 'extra'},
              ]
            : const [],
      })}',
    ).join('\n');

    final msgs = [
      SessionMessage(
        id: 'msg_a1',
        type: 'assistant',
        created: 100,
        content: [
          ContentPart(type: 'text', text: 'Attached four artifacts below.\n$markers'),
        ],
      ),
    ];
    final turns = TurnPresenter.group(msgs);
    expect(turns.length, 1);
    final assistantTurn = turns.first as AssistantTurn;
    expect(assistantTurn.attachments.length, 4);

    await tester.pumpWidget(
      AppScope(
        controller: c,
        child: MaterialApp(
          theme: HarvisTheme.build(HarvisThemeId.claudeDark),
          home: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TurnTile(turn: assistantTurn, sessionId: 'ses_sim_home'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(AttachmentCard), findsNWidgets(4));
    expect(find.text('Attachment #0'), findsOneWidget);
    expect(find.text('Attachment #3'), findsOneWidget);
    expect(find.text('Apply'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Extra Ignored'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await sim.dispose();
  });

  testWidgets('All 6 themes x font scales (0.85, 1.0, 1.4) x phone/tablet render with zero overflows', (tester) async {
    final originalOnError = FlutterError.onError;
    final errors = <FlutterErrorDetails>[];
    FlutterError.onError = (details) {
      errors.add(details);
    };

    try {
      final sim = SimulatorTransport();
      final c = await _makeController(sim);
      await c.openSession('ses_sim_home');

      const phone = Size(360, 640);
      const tablet = Size(800, 1280);

      for (final themeId in HarvisThemeId.values) {
        c.settings.setTheme(themeId);
        for (final scale in const [0.85, 1.0, 1.4]) {
          final sizes = scale == 1.4 ? const [phone, tablet] : const [phone];
          for (final sz in sizes) {
            tester.view.physicalSize = sz;
            tester.view.devicePixelRatio = 1.0;
            c.settings.setTextScale(scale);

            await tester.pumpWidget(HarvisApp(controller: c));
            await tester.pump(const Duration(milliseconds: 120));

            // Verify Chat view + bottom capsule dock labels exist cleanly.
            expect(find.text('Chat'), findsOneWidget);
            expect(find.text('Settings'), findsOneWidget);

            // Switch to Settings tab to verify theme cards + live preview at each scale.
            await tester.tap(find.text('Settings'));
            await tester.pump(const Duration(milliseconds: 120));
            expect(find.text('APPEARANCE'), findsOneWidget);
            expect(find.textContaining('PREVIEW ·'), findsOneWidget);

            // Switch back to Chat tab for next iteration.
            await tester.tap(find.text('Chat'));
            await tester.pump(const Duration(milliseconds: 80));
          }
        }
      }

      expect(errors, isEmpty, reason: errors.map((e) => e.exceptionAsString()).join('\n'));
      await tester.pumpWidget(const SizedBox());
      c.dispose();
      await sim.dispose();
    } finally {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      FlutterError.onError = originalOnError;
    }
  });

  testWidgets('DeepLinkService switches running app to PairingScreen and consumes credentials', (tester) async {
    DeepLinkService.pending.value = null;
    final sim = SimulatorTransport();
    final c = await _makeController(sim);
    expect(c.phase, ConnectionPhase.ready);

    await tester.pumpWidget(HarvisApp(controller: c));
    await tester.pump(const Duration(milliseconds: 700));

    DeepLinkService.pending.value = DeepLinkService.parse(
      'harvis://pair?url=http%3A%2F%2F10.254.60.36%3A18801&code=123456&companion=http%3A%2F%2F10.254.60.36%3A18792&ccode=654321',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(c.phase, ConnectionPhase.unpaired);
    expect(find.text('Pair this device'), findsOneWidget);
    expect(find.text('http://10.254.60.36:18801'), findsOneWidget);

    DeepLinkService.pending.value = null;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 700));
    c.dispose();
    await sim.dispose();
  });
}
