import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/pages/task_flow_builder_page.dart';
import 'package:stroom/task_flow/providers/task_flow_provider.dart';
import 'package:stroom/task_flow/services/task_flow_validator.dart';
import 'package:stroom/task_flow/widgets/flow_block_card.dart';

class _Flows extends TaskFlowNotifier {
  int writes = 0;
  Future<bool>? nextPersist;
  @override
  Future<bool> persist() async {
    writes++;
    final next = nextPersist;
    nextPersist = null;
    return next ?? true;
  }
}

class _Entries extends ProviderEntriesNotifier {
  _Entries() {
    state = const ProviderEntriesState();
  }
}

class _Assistants extends AssistantsNotifier {
  _Assistants() {
    state = const [];
  }
}

Future<void> _open(WidgetTester tester, _Flows flows, String flowId) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [taskFlowListProvider.overrideWith((_) => flows)],
    child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: TaskFlowBuilderPage(flowId: flowId)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  // The repository keeps Flutter tests under tests/ rather than test/.
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('CatCatch run input accepts only HTTP and HTTPS URLs',
      (tester) async {
    final flows = _Flows();
    final flow = TaskFlowDefinition(name: 'URL input', blocks: [
      TaskFlowBlock(typeKey: BlockType.catcatch),
    ]);
    await flows.saveFlow(flow);
    await tester.pumpWidget(ProviderScope(
      overrides: [taskFlowListProvider.overrideWith((_) => flows)],
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: TaskFlowBuilderPage(
          flowId: flow.id,
          startInRunMode: true,
          initialInput: const FlowRunInput(text: 'ftp://example.com'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    FilledButton startButton() => tester
        .widget<FilledButton>(find.byKey(const Key('taskflow_start_run')));

    expect(startButton().onPressed, isNull);
    final urlField = find.byType(TextField).first;
    await tester.enterText(urlField, 'http://example.com');
    await tester.pump();
    expect(startButton().onPressed, isNotNull);
    await tester.enterText(urlField, 'HTTPS://example.com');
    await tester.pump();
    expect(startButton().onPressed, isNotNull);
    await validateTaskFlow(
      flow,
      [const FlowRunInput(text: 'HTTPS://example.com')],
      providers: const ProviderEntriesState(),
      assistants: const [],
    );

    await tester.enterText(urlField, 'http:///path');
    await tester.pump();
    expect(startButton().onPressed, isNull);

    await tester.enterText(urlField, 'http://example.com');
    await tester.pump();
    await tester
        .ensureVisible(find.byKey(const Key('taskflow_add_catcatch_input')));
    await tester.tap(find.byKey(const Key('taskflow_add_catcatch_input')));
    await tester.pump();
    final urlFields = find.byType(TextField);
    await tester.enterText(urlFields.at(4), 'ftp://invalid.example');
    await tester.pump();
    expect(startButton().onPressed, isNull);
    await expectLater(
      validateTaskFlow(
        flow,
        const [
          FlowRunInput(text: 'http://example.com'),
          FlowRunInput(text: 'ftp://invalid.example'),
        ],
        providers: const ProviderEntriesState(),
        assistants: const [],
      ),
      throwsA(isA<TaskFlowValidationException>()),
    );
  });

  testWidgets('task flow save retry updates its feedback in place',
      (tester) async {
    final flows = _Flows();
    final flow = TaskFlowDefinition(name: 'Original');
    await flows.saveFlow(flow);
    flows.nextPersist = Future.value(false);
    await _open(tester, flows, flow.id);

    await tester.enterText(find.byType(TextField).first, 'Updated');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('保存失败，更改仍保留，请重试'), findsOneWidget);

    final retrySave = Completer<bool>();
    flows.nextPersist = retrySave.future;
    await tester.tap(find.text('重试'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('保存中…'), findsOneWidget);
    expect(find.byType(FilledButton).first, findsWidgets);

    Navigator.of(tester.element(find.byType(TaskFlowBuilderPage))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Other page')),
      ),
    );
    await tester.pumpAndSettle();
    retrySave.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Other page'), findsOneWidget);
    expect(find.text('任务流已更新'), findsNothing);
    expect(flows.getFlow(flow.id)?.name, 'Updated');
    expect(flows.writes, 3);
  });

  testWidgets(
      'delete preserves configured suffix, blocks save, and undo repairs',
      (tester) async {
    final flows = _Flows();
    final flow = TaskFlowDefinition(name: 'Chain', blocks: [
      TaskFlowBlock(
          id: 'download',
          typeKey: BlockType.catcatch,
          params: {'durationSec': 19}),
      TaskFlowBlock(
          id: 'audio',
          typeKey: BlockType.audioSeparation,
          params: {'saveFolder': 'kept-folder'}),
      TaskFlowBlock(id: 'recognition', typeKey: BlockType.asr, params: {
        'modelRef': {'configId': 'provider', 'modelId': 'kept-model'}
      }),
    ]);
    await flows.saveFlow(flow);
    final initialWrites = flows.writes;
    await _open(tester, flows, flow.id);
    await tester.scrollUntilVisible(
      find.byTooltip('步骤 2 操作'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('步骤 2 操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除功能块'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('步骤 2 操作'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    final cards = tester.widgetList<FlowBlockCard>(find.byType(FlowBlockCard));
    expect(cards.map((card) => card.block.id), ['download', 'recognition']);
    expect(cards.last.block.params['modelRef'],
        {'configId': 'provider', 'modelId': 'kept-model'});
    expect(find.textContaining('需要音频'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(flows.writes, initialWrites);
    expect(flows.getFlow(flow.id)!.blocks, hasLength(3));
    expect(
      find.byKey(const ValueKey('island-feedback-close')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('island-feedback-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('步骤 3 操作'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    final restored =
        tester.widgetList<FlowBlockCard>(find.byType(FlowBlockCard));
    expect(restored.map((card) => card.block.id),
        ['download', 'audio', 'recognition']);
    expect(restored.elementAt(1).block.params['saveFolder'], 'kept-folder');
    expect(find.textContaining('需要音频'), findsNothing);
  });

  testWidgets('parameter edits and initial input changes can both be undone',
      (tester) async {
    final flows = _Flows();
    final flow = TaskFlowDefinition(name: 'Editable', blocks: [
      TaskFlowBlock(
          id: 'download',
          typeKey: BlockType.catcatch,
          params: {'durationSec': 19}),
    ]);
    await flows.saveFlow(flow);
    await _open(tester, flows, flow.id);
    await tester.tap(find.byTooltip('设置参数'));
    await tester.pumpAndSettle();
    final duration = find.widgetWithText(TextField, '19');
    await tester.scrollUntilVisible(duration, 150,
        scrollable: find.byType(Scrollable).last);
    await tester.enterText(duration, '41');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FlowBlockCard>(find.byType(FlowBlockCard))
            .block
            .params['durationSec'],
        41);
    await tester.tap(find.byType(DropdownButton<IOType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('图片').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('初始输入为图片'), findsOneWidget);
    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<DropdownButton<IOType>>(find.byType(DropdownButton<IOType>))
            .value,
        IOType.text);
    await tester.tap(find.byTooltip('撤销'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<FlowBlockCard>(find.byType(FlowBlockCard))
            .block
            .params['durationSec'],
        19);
    expect(flows.getFlow(flow.id)!.blocks.single.params['durationSec'], 19);
  });

  testWidgets('generic file input is selectable and saved for assistant flows',
      (tester) async {
    final flows = _Flows();
    final flow = TaskFlowDefinition(
      name: 'Document summary',
      blocks: [
        TaskFlowBlock(
          typeKey: BlockType.chat,
          params: {'assistantId': 'selected-assistant'},
        ),
      ],
    );
    await flows.saveFlow(flow);
    await _open(tester, flows, flow.id);
    await tester.tap(find.byType(DropdownButton<IOType>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('文件').last);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<DropdownButton<IOType>>(find.byType(DropdownButton<IOType>))
            .value,
        IOType.file);
    expect(find.textContaining('需要明确'), findsNothing);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(flows.getFlow(flow.id)!.inputType, IOType.file);
  });

  testWidgets('run-mode parameter labels follow the selected locale',
      (tester) async {
    final flows = _Flows();
    final flow = TaskFlowDefinition(
      name: 'Localized parameters',
      blocks: [
        TaskFlowBlock(
          typeKey: BlockType.chat,
          params: {'assistantId': ''},
        ),
        TaskFlowBlock(
          typeKey: BlockType.tts,
          params: {
            'modelRef': 'deleted-model',
            'voice': 'deleted-voice',
            'saveFolder': '',
          },
        ),
      ],
    );
    await flows.saveFlow(flow);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        taskFlowListProvider.overrideWith((_) => flows),
        providerEntriesProvider.overrideWith((_) => _Entries()),
        assistantProvider.overrideWith((_) => _Assistants()),
      ],
      child: MaterialApp(
        locale: const Locale('en', 'US'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: TaskFlowBuilderPage(flowId: flow.id, startInRunMode: true),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Assistant Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Assistant: '), findsOneWidget);
    expect(find.text('(Not set)'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    final ttsCard = find.text('Speech Synthesis');
    await tester.ensureVisible(ttsCard);
    await tester.pumpAndSettle();
    await tester.tap(ttsCard);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    final modelLabel = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('Synthesis model'),
    );
    await tester.ensureVisible(modelLabel);
    expect(modelLabel, findsOneWidget);
    final modelValue = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('Select another model.'),
    );
    await tester.ensureVisible(modelValue);
    expect(modelValue, findsOneWidget);
    final voiceLabel = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('Voice:'),
    );
    await tester.ensureVisible(voiceLabel);
    expect(voiceLabel, findsOneWidget);
    final voiceValue = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('Voice is unavailable.'),
    );
    await tester.ensureVisible(voiceValue);
    expect(voiceValue, findsOneWidget);
    final folderLabel = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('Save folder:'),
    );
    await tester.ensureVisible(folderLabel);
    expect(folderLabel, findsOneWidget);
    final folderValue = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('Root folder'),
    );
    await tester.ensureVisible(folderValue);
    expect(folderValue, findsOneWidget);
  });

  testWidgets('long run-mode parameter keys wrap without hiding their values',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const parameterKey =
        'experimental_provider_configuration_override_for_desktop';
    const parameterValue = 'Readable local value';
    final flows = _Flows();
    final flow = TaskFlowDefinition(
      name: 'Parameter details',
      blocks: [
        TaskFlowBlock(
          typeKey: BlockType.chat,
          params: {parameterKey: parameterValue},
        ),
      ],
    );
    await flows.saveFlow(flow);

    await tester.pumpWidget(ProviderScope(
      overrides: [taskFlowListProvider.overrideWith((_) => flows)],
      child: MaterialApp(
        locale: const Locale('en', 'US'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: TaskFlowBuilderPage(flowId: flow.id, startInRunMode: true),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Assistant Chat'));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    final parameterLabel = find.text('$parameterKey: ');
    final displayedValue = find.text(parameterValue);
    expect(dialog, findsOneWidget);
    expect(parameterLabel, findsOneWidget);
    expect(displayedValue, findsOneWidget);
    expect(tester.getRect(parameterLabel).right,
        lessThanOrEqualTo(tester.getRect(dialog).right));
    expect(tester.getRect(displayedValue).right,
        lessThanOrEqualTo(tester.getRect(dialog).right));
    expect(tester.getSize(parameterLabel).height,
        greaterThan(tester.getSize(displayedValue).height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an initial template stays an independent unsaved draft',
      (tester) async {
    final flows = _Flows();
    final draft = TaskFlowDefinition(
        name: 'Template draft',
        description: 'Editable template',
        inputType: IOType.video,
        blocks: [
          TaskFlowBlock(
              id: 'template-step',
              typeKey: BlockType.audioSeparation,
              params: {'saveFolder': 'template-folder'}),
        ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [taskFlowListProvider.overrideWith((_) => flows)],
      child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: TaskFlowBuilderPage(initialDraft: draft)),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Template draft'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Editable template'), findsOneWidget);
    expect(
        tester
            .widget<DropdownButton<IOType>>(find.byType(DropdownButton<IOType>))
            .value,
        IOType.video);
    expect(
        tester
            .widget<FlowBlockCard>(find.byType(FlowBlockCard))
            .block
            .params['saveFolder'],
        'template-folder');
    expect(flows.writes, 0);
    await tester.tap(find.byTooltip('步骤 1 操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制功能块'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('步骤 2 操作'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    final edited = tester.widgetList<FlowBlockCard>(find.byType(FlowBlockCard));
    expect(edited, hasLength(2));
    expect(edited.last.block.id, isNot(draft.blocks.single.id));
    expect(draft.blocks, hasLength(1));
    expect(flows.writes, 0);
  });

  testWidgets('narrow large-text edit layout keeps add action above keyboard',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final flows = _Flows();
    final flow = TaskFlowDefinition(
      name: 'Keyboard flow',
      blocks: [
        TaskFlowBlock(typeKey: BlockType.audioSeparation),
        TaskFlowBlock(typeKey: BlockType.asr),
      ],
    );
    await flows.saveFlow(flow);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [taskFlowListProvider.overrideWith((_) => flows)],
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.6),
              viewInsets: const EdgeInsets.only(bottom: 260),
            ),
            child: child!,
          ),
          home: TaskFlowBuilderPage(flowId: flow.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, 'Focused flow');
    await tester.pumpAndSettle();

    final addAction = find.widgetWithText(FilledButton, 'Add block');
    expect(addAction, findsOneWidget);
    expect(tester.getRect(addAction).bottom, lessThanOrEqualTo(380));
    await tester.scrollUntilVisible(
      find.text('Speech Recognition'),
      80,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });
}
