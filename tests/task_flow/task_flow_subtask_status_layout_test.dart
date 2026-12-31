import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/catcatch/models/catcatch_task.dart' as catcatch;
import 'package:stroom/catcatch/models/media_resource.dart';
import 'package:stroom/catcatch/providers/catcatch_provider.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/pages/unified_task_list/background_task_card.dart';
import 'package:stroom/pages/unified_task_list/synthesis_task_card.dart';
import 'package:stroom/pages/unified_task_list/task_flow_card.dart';
import 'package:stroom/utils/web_file_store.dart';
import 'package:stroom/task_flow/models/flow_payload.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/services/task_flow_execution_service.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:visibility_detector/visibility_detector.dart';

void main() {
  test('technical ID localization uses a line break in German', () {
    final text = lookupAppLocalizations(const Locale('de', 'DE'))
        .taskFlowTechnicalIds('run', 'flow');
    expect(text, 'Ausführungs-ID: run\nAblauf-ID: flow');
    expect(text, isNot(contains(r'\n')));
  });

  testWidgets('expanded flow exposes a dedicated details view', (tester) async {
    final execution = TaskFlowExecution(
      id: 'flow-details-test',
      flowId: 'flow',
      flowName: 'Download and process',
      status: FlowExecutionStatus.cancelled,
      inputFileName: 'clip.mp4',
      error: 'The last service request did not finish.',
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'transcribe',
          blockLabel: 'Transcribe audio',
          subTaskId: 'step-0',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.succeeded,
          result: const FlowPayload.text('Transcript from first step'),
        ),
        FlowSubTask(
          blockTypeKey: 'summarize',
          blockLabel: 'Summarize transcript',
          subTaskId: 'step-2',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.succeeded,
          result: const FlowPayload.text('Summary from second step'),
        ),
        FlowSubTask(
          blockTypeKey: 'unknown',
          blockLabel: 'Extract audio',
          subTaskId: 'step-1',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.cancelled,
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TaskFlowCard(execution: execution)),
        ),
      ),
    );
    await tester.tap(find.text('Download and process'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsNothing);
    expect(find.text('Saved checkpoints'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    expect(find.text('Download and process'), findsOneWidget);
    expect(
      find.text('The last service request did not finish.'),
      findsOneWidget,
    );
    expect(find.text('Extract audio'), findsOneWidget);
    expect(find.text('clip.mp4'), findsOneWidget);
    expect(find.text('Transcript from first step'), findsOneWidget);
    expect(find.text('Summary from second step'), findsOneWidget);
  });

  testWidgets('expanded flow lists final files without previewing saved text', (
    tester,
  ) async {
    const savedText =
        'Meeting notes: https://example.org/docs/chapter?part=2 and /home/work notes';
    final execution = TaskFlowExecution(
      id: 'flow-final-files',
      flowId: 'flow',
      flowName: 'Export meeting notes',
      status: FlowExecutionStatus.completed,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'export',
          blockLabel: 'Export transcript',
          subTaskId: 'export-step',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.succeeded,
          result: FlowPayload.collection([
            FlowPayload.file(
              fileReference: '/tmp/meeting-transcript.txt',
              type: IOType.file,
              fileName: 'Meeting transcript.txt',
              temporaryArtifact: const FlowTemporaryArtifact(
                executionId: 'flow-final-files',
                blockId: 'export-step',
                reference: '/tmp/meeting-transcript.txt',
              ),
            ),
            const FlowPayload.text(savedText),
          ]),
          childOperations: [
            FlowChildOperation(
              sourceIndex: 0,
              input: 'summarize this text',
              durationSec: 0,
              outcome: FlowStepOutcome.succeeded,
              result: FlowPayload.file(
                fileReference: '/tmp/meeting-transcript.txt',
                type: IOType.file,
                fileName: 'Meeting transcript.txt',
                temporaryArtifact: const FlowTemporaryArtifact(
                  executionId: 'flow-final-files',
                  blockId: 'export-step',
                  reference: '/tmp/meeting-transcript.txt',
                ),
              ),
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
          taskFlowCheckpointAvailabilityCheckProvider.overrideWithValue(
            (executionId, blockId, payload) async => true,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TaskFlowCard(execution: execution)),
        ),
      ),
    );
    await tester.tap(find.text(execution.flowName));
    await tester.pumpAndSettle();

    expect(find.text('Meeting transcript.txt'), findsOneWidget);
    expect(find.text(savedText), findsNothing);
    expect(find.text('Item 1 · saved output'), findsNothing);
    expect(find.text('Item 1 · #1'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('task_flow_details_button')));
    await tester.pumpAndSettle();
    expect(find.text(savedText), findsOneWidget);
  });

  testWidgets('fallback subtask status reveals only when its slot clips it', (
    tester,
  ) async {
    final detector = VisibilityDetectorController.instance;
    final updateInterval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = updateInterval);
    tester.view.physicalSize = const Size(280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final execution = TaskFlowExecution(
      id: 'flow-1',
      flowId: 'flow',
      flowName: 'F',
      status: FlowExecutionStatus.waiting,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'unknown',
          blockLabel: 'A fallback block',
          subTaskId: 'step-1',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.interrupted,
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];

    Future<void> pumpCard(Locale locale, double textScale) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskFlowExecutionsProvider.overrideWith((ref) => executions),
          ],
          child: MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Scaffold(body: TaskFlowCard(execution: execution)),
          ),
        ),
      );
    }

    await pumpCard(const Locale('ar', 'SA'), 1.5);
    await tester.pump();
    await tester.tap(find.text('F'));
    await tester.pump();

    final strings = lookupAppLocalizations(const Locale('ar', 'SA'));
    final status = find.byWidgetPredicate(
      (widget) =>
          widget is ConstrainedText &&
          widget.data == strings.taskFlowCardInterrupted,
    );
    expect(status, findsOneWidget);
    expect(
      find.descendant(
        of: status,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == strings.taskFlowCardInterrupted,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final statusText = find.text(strings.taskFlowCardInterrupted);
    final start = tester.getTopLeft(statusText);
    await tester.pump(const Duration(milliseconds: 999));
    expect(tester.getTopLeft(statusText), start);
    await tester.pump(const Duration(milliseconds: 1));
    expect(tester.getTopLeft(statusText), start);
    await tester.pump(const Duration(milliseconds: 250));
    expect((tester.getTopLeft(statusText) - start).dx.abs(), greaterThan(1));

    tester.view.physicalSize = const Size(320, 640);
    await pumpCard(const Locale('de', 'DE'), 1);
    await tester.pump();
    await tester.pump();
    final germanStatus = lookupAppLocalizations(const Locale('de', 'DE'))
        .taskFlowCardInterrupted;
    final fittingStatus = find.text(germanStatus);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == germanStatus,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    final fittingStart = tester.getTopLeft(fittingStatus);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.getTopLeft(fittingStatus), fittingStart);
  });

  testWidgets('details retain saved child outputs after partial cancellation', (
    tester,
  ) async {
    final execution = TaskFlowExecution(
      id: 'partial-flow',
      flowId: 'flow',
      flowName: 'Collecting recordings',
      status: FlowExecutionStatus.cancelled,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'transcribe',
          blockLabel: 'Transcribe recordings',
          subTaskId: 'step-1',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.cancelled,
          childOperations: [
            const FlowChildOperation(
              sourceIndex: 0,
              input: 'https://example.test/first.wav?token=private',
              durationSec: 12,
              outcome: FlowStepOutcome.succeeded,
              result: FlowPayload.text('Saved child transcript'),
            ),
            const FlowChildOperation(
              sourceIndex: 1,
              input: 'https://example.test/second.wav',
              durationSec: 10,
              outcome: FlowStepOutcome.cancelled,
            ),
          ],
        ),
        FlowSubTask(
          blockTypeKey: 'collect',
          blockLabel: 'Collect results',
          subTaskId: 'step-2',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.succeeded,
          result: FlowPayload.collection([
            const FlowPayload.text('Collection transcript'),
          ]),
          childOperations: [
            const FlowChildOperation(
              sourceIndex: 2,
              input: 'https://example.test/third.wav',
              durationSec: 8,
              outcome: FlowStepOutcome.succeeded,
              result: FlowPayload.text('Collection transcript'),
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskFlowDetailsPage(executionId: execution.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Saved child transcript'), findsOneWidget);
    expect(find.text('Collection transcript'), findsOneWidget);
    expect(find.text('Item 2 · https://example.test'), findsOneWidget);
    expect(find.text('Inputs and saved files'), findsOneWidget);
    expect(find.text('Files and saved results'), findsNothing);
  });

  testWidgets('file details keep history scoped to the selected input', (
    tester,
  ) async {
    const firstInput = 'https://example.test/first.wav';
    const secondInput = 'https://example.test/second.wav';
    final execution = TaskFlowExecution(
      id: 'shared-child-id-flow',
      flowId: 'flow',
      flowName: 'Transcribe recordings',
      status: FlowExecutionStatus.failed,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'transcribe',
          blockLabel: 'Transcribe',
          subTaskId: 'transcribe-step',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.succeeded,
          childOperations: const [
            FlowChildOperation(
              sourceIndex: 1,
              input: firstInput,
              durationSec: 10,
              taskId: 'shared-child-id',
              outcome: FlowStepOutcome.succeeded,
              result: FlowPayload.file(
                fileReference: '/tmp/first.txt',
                type: IOType.file,
                fileName: 'First transcript.txt',
              ),
            ),
            FlowChildOperation(
              sourceIndex: 2,
              input: secondInput,
              durationSec: 12,
              taskId: 'shared-child-id',
              outcome: FlowStepOutcome.succeeded,
              result: FlowPayload.file(
                fileReference: '/tmp/second.txt',
                type: IOType.file,
                fileName: 'Second transcript.txt',
              ),
            ),
          ],
        ),
        FlowSubTask(
          blockTypeKey: 'summarize',
          blockLabel: 'Summarize',
          subTaskId: 'summarize-step',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.failed,
          childOperations: const [
            FlowChildOperation(
              sourceIndex: 0,
              input: '/tmp/first.txt',
              durationSec: 3,
              taskId: 'shared-child-id',
              outcome: FlowStepOutcome.failed,
              error: 'First item failure',
            ),
            FlowChildOperation(
              sourceIndex: 1,
              input: '/tmp/second.txt',
              durationSec: 4,
              taskId: 'shared-child-id',
              outcome: FlowStepOutcome.failed,
              error: 'Second item failure',
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskFlowDetailsPage(executionId: execution.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final firstFile = find.text('First transcript.txt');
    await tester.ensureVisible(firstFile);
    await tester.tap(firstFile);
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('First item failure')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Second item failure')),
      findsNothing,
    );
  });

  testWidgets('pending file availability does not open unavailable details', (
    tester,
  ) async {
    final availability = Completer<bool>();
    final execution = TaskFlowExecution(
      id: 'pending-file-flow',
      flowId: 'flow',
      flowName: 'Inspect saved result',
      status: FlowExecutionStatus.completed,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'transcribe',
          blockLabel: 'Transcribe',
          subTaskId: 'transcribe-step',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.succeeded,
          result: FlowPayload.file(
            fileReference: '/tmp/pending-result.txt',
            type: IOType.file,
            fileName: 'Pending result.txt',
            temporaryArtifact: const FlowTemporaryArtifact(
              executionId: 'pending-file-flow',
              blockId: 'transcribe-step',
              reference: '/tmp/pending-result.txt',
            ),
          ),
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
          taskFlowCheckpointAvailabilityCheckProvider.overrideWithValue(
            (executionId, blockId, payload) => availability.future,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskFlowDetailsPage(executionId: execution.id),
        ),
      ),
    );
    await tester.pump();

    final file = find.text('Pending result.txt');
    await tester.tap(file);
    await tester.pump();
    expect(find.byType(BottomSheet), findsNothing);

    availability.complete(true);
    await tester.pumpAndSettle();
    await tester.tap(file);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('details preserve CatCatch selection across provider updates', (
    tester,
  ) async {
    final detector = VisibilityDetectorController.instance;
    final updateInterval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = updateInterval);
    tester.view.physicalSize = const Size(280, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const media = MediaResource(
      url: 'https://example.test/clip.mp4',
      name: 'Clip',
      ext: 'mp4',
    );
    final child = catcatch.CatCatchTask(
      id: 'select-in-details',
      url: 'https://example.test/page',
      expectedDurationSec: 0,
      title: 'Example page',
      createdAt: DateTime(2026),
      steps: [
        catcatch.StepStatus.running(catcatch.StepType.userSelecting),
      ],
      detectedMedia: const [media],
    );
    final execution = TaskFlowExecution(
      id: 'selection-details-flow',
      flowId: 'flow',
      flowName: 'Choose a recording',
      status: FlowExecutionStatus.waiting,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'catcatch',
          blockLabel: 'Download recording',
          subTaskId: 'download-step',
          subTaskType: 'catcatch',
          outcome: FlowStepOutcome.pending,
          childOperations: const [
            FlowChildOperation(
              sourceIndex: 0,
              input: 'https://example.test/page',
              durationSec: 0,
              taskId: 'select-in-details',
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    late CatCatchNotifier catcatchNotifier;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
          catcatchTasksProvider.overrideWith((ref) {
            catcatchNotifier = CatCatchNotifier(ref)..state = [child];
            return catcatchNotifier;
          }),
          backgroundTasksProvider.overrideWith((ref) {
            return BackgroundTaskNotifier()..state = [];
          }),
          taskListProvider.overrideWith((ref) {
            return TaskListNotifier(ref)..state = [];
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskFlowCard(
                execution: execution,
                viewState: TaskFlowCardViewState()
                  ..initialized = true
                  ..expanded = true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mediaName = find.text('Clip.mp4');
    await tester.ensureVisible(mediaName);
    await tester.tap(mediaName);
    await tester.pump();
    expect(find.byIcon(Icons.check_box), findsOneWidget);

    final details = find.byKey(const ValueKey('task_flow_details_button'));
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.byType(TaskFlowDetailsPage), findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsOneWidget);

    catcatchNotifier.state = [child.copyWith(title: 'Updated page title')];
    await tester.pump();
    expect(
      find.byIcon(Icons.check_box),
      findsOneWidget,
      reason: 'a detail rebuild must keep the pending media selection',
    );

    await tester.ensureVisible(mediaName);
    await tester.tap(mediaName);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(mediaName, findsOneWidget);
    expect(find.byIcon(Icons.check_box), findsNothing);
  });

  testWidgets('details preserve background and synthesis expansion state', (
    tester,
  ) async {
    final detector = VisibilityDetectorController.instance;
    final updateInterval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = updateInterval);
    tester.view.physicalSize = const Size(280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    await WebFileStore.write('texts/recognized.txt', Uint8List.fromList([65]));
    final background = BackgroundTask(
      downloadedFilePath: 'recognized.txt',
      id: 'details-background-state',
      type: BackgroundTaskType.ocr,
      title: 'Background child',
      status: TaskStatus.completed,
      createdAt: DateTime(2026),
      steps: const [
        BgTaskStep(
            label: 'Background child detail', status: BgStepStatus.running),
      ],
    );
    final synthesis = SynthesisTask(
      id: 'details-synthesis-state',
      title: 'Synthesis child',
      status: TaskStatus.completed,
      text: 'Synthesis child detail',
      providerConfig: ProviderConfigItem(
        providerName: 'Test',
        host: 'https://test.example',
        key: 'test-key',
      ),
      modelConfig: ModelConfig(name: 'Test model', modelId: 'test-model'),
      createdAt: DateTime(2026),
    );
    final execution = TaskFlowExecution(
      id: 'child-state-flow',
      flowId: 'flow',
      flowName: 'Keep child details state',
      status: FlowExecutionStatus.running,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'background',
          blockLabel: 'Recognize image',
          subTaskId: 'background-step',
          subTaskType: 'background',
          outcome: FlowStepOutcome.succeeded,
          childOperations: const [
            FlowChildOperation(
              sourceIndex: 0,
              input: 'image-1.png',
              durationSec: 0,
              taskId: 'details-background-state',
            ),
          ],
        ),
        FlowSubTask(
          blockTypeKey: 'synthesis',
          blockLabel: 'Read summary',
          subTaskId: 'synthesis-step',
          subTaskType: 'synthesis',
          outcome: FlowStepOutcome.succeeded,
          childOperations: [
            FlowChildOperation(
              sourceIndex: 0,
              input: 'summary text',
              durationSec: 0,
              taskId: 'details-synthesis-state',
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    late BackgroundTaskNotifier backgroundNotifier;
    late TaskListNotifier synthesisNotifier;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
          catcatchTasksProvider.overrideWith((ref) {
            return CatCatchNotifier(ref)..state = [];
          }),
          backgroundTasksProvider.overrideWith((ref) {
            backgroundNotifier = BackgroundTaskNotifier()..state = [background];
            return backgroundNotifier;
          }),
          taskListProvider.overrideWith((ref) {
            synthesisNotifier = TaskListNotifier(ref)..state = [synthesis];
            return synthesisNotifier;
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskFlowDetailsPage(executionId: execution.id),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Background child detail'), findsOneWidget);
    expect(find.text('Synthesis child detail'), findsOneWidget);

    final backgroundCard = find.byKey(ValueKey('bg_${background.id}'));
    expect(
      tester.widget<BackgroundTaskCard>(backgroundCard).showOpenFileAction,
      isTrue,
      reason: 'bare OCR names resolve through the web text manifest',
    );
    final synthesisCard = find.byKey(ValueKey('tts_${synthesis.id}'));
    await tester.tap(
      find.descendant(
          of: backgroundCard, matching: find.text(background.title)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(
      find.descendant(of: synthesisCard, matching: find.text(synthesis.title)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<BackgroundTaskCard>(backgroundCard).viewState!.expanded,
      isFalse,
      reason: 'the background child header should collapse its card',
    );
    expect(
      tester.widget<SynthesisTaskCard>(synthesisCard).viewState!.expanded,
      isFalse,
      reason: 'the synthesis child header should collapse its card',
    );
    backgroundNotifier.state = [
      background.copyWith(
        steps: const [
          BgTaskStep(
              label: 'Updated background detail', status: BgStepStatus.running),
        ],
      ),
    ];
    synthesisNotifier.state = [
      SynthesisTask(
        id: synthesis.id,
        title: 'Synthesis update',
        status: synthesis.status,
        text: synthesis.text,
        providerConfig: synthesis.providerConfig,
        modelConfig: synthesis.modelConfig,
        createdAt: synthesis.createdAt,
      ),
    ];
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<BackgroundTaskCard>(backgroundCard).viewState!.expanded,
      isFalse,
      reason: 'a provider update must keep the background card collapsed',
    );
    expect(
      tester.widget<SynthesisTaskCard>(synthesisCard).viewState!.expanded,
      isFalse,
      reason: 'a provider update must keep the synthesis card collapsed',
    );
  });

  testWidgets('details hide open action for a stale child file path', (
    tester,
  ) async {
    final detector = VisibilityDetectorController.instance;
    final updateInterval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = updateInterval);
    final stalePath = File('pubspec.yaml').absolute.path;
    expect(File(stalePath).existsSync(), isTrue);
    WebFileStore.enableTestMode();
    addTearDown(WebFileStore.disableTestMode);
    final child = catcatch.CatCatchTask(
      id: 'stale-child-file',
      url: 'https://example.test/page',
      expectedDurationSec: 0,
      title: 'Stale result',
      status: catcatch.TaskStatus.completed,
      createdAt: DateTime(2026),
      downloadedFilePath: stalePath,
    );
    final output = FlowPayload.file(
      fileReference: stalePath,
      type: IOType.file,
      fileName: 'Missing result.txt',
    );
    final execution = TaskFlowExecution(
      id: 'stale-child-flow',
      flowId: 'flow',
      flowName: 'Inspect saved result',
      status: FlowExecutionStatus.completed,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'catcatch',
          blockLabel: 'Download file',
          subTaskId: 'download-step',
          subTaskType: 'catcatch',
          outcome: FlowStepOutcome.succeeded,
          result: output,
          childOperations: [
            FlowChildOperation(
              sourceIndex: 0,
              input: child.url,
              durationSec: 0,
              taskId: child.id,
              outcome: FlowStepOutcome.succeeded,
              result: output,
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
          catcatchTasksProvider.overrideWith((ref) {
            return CatCatchNotifier(ref)..state = [child];
          }),
          backgroundTasksProvider.overrideWith((ref) {
            return BackgroundTaskNotifier()..state = [];
          }),
          taskListProvider.overrideWith((ref) {
            return TaskListNotifier(ref)..state = [];
          }),
          taskFlowCheckpointAvailabilityCheckProvider.overrideWithValue(
            (executionId, blockId, payload) async => false,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskFlowDetailsPage(executionId: execution.id),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(find.text('Missing result.txt'), findsAtLeastNWidgets(1));
    expect(find.byTooltip('Open file'), findsNothing);
  });

  testWidgets('canceled details do not label active child operations running', (
    tester,
  ) async {
    final execution = TaskFlowExecution(
      id: 'cancelled-flow',
      flowId: 'flow',
      flowName: 'Collect recordings',
      status: FlowExecutionStatus.cancelled,
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'transcribe',
          blockLabel: 'Transcribe recordings',
          subTaskId: 'transcribe-step',
          subTaskType: 'unknown',
          outcome: FlowStepOutcome.cancelled,
          childOperations: const [
            FlowChildOperation(
              sourceIndex: 0,
              input: 'https://example.test/running.wav',
              durationSec: 0,
              outcome: FlowStepOutcome.running,
              result: FlowPayload.file(
                fileReference: '/tmp/canceled-result.txt',
                type: IOType.file,
                fileName: 'Canceled result.txt',
                temporaryArtifact: const FlowTemporaryArtifact(
                  executionId: 'cancelled-flow',
                  blockId: 'transcribe-step',
                  reference: '/tmp/canceled-result.txt',
                ),
              ),
            ),
            FlowChildOperation(
              sourceIndex: 1,
              input: 'https://example.test/waiting.wav',
              durationSec: 0,
              outcome: FlowStepOutcome.pending,
            ),
            FlowChildOperation(
              sourceIndex: 2,
              input: 'https://example.test/paused.wav',
              durationSec: 0,
              outcome: FlowStepOutcome.paused,
            ),
          ],
        ),
      ],
    );
    final executions = TaskFlowExecutionNotifier()..state = [execution];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          taskFlowExecutionsProvider.overrideWith((ref) => executions),
          taskFlowCheckpointAvailabilityCheckProvider.overrideWithValue(
            (executionId, blockId, payload) async => true,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TaskFlowDetailsPage(executionId: execution.id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final strings = lookupAppLocalizations(const Locale('en', 'US'));
    expect(find.text(strings.taskFlowCardRunning), findsNothing);
    expect(find.text(strings.taskFlowCardWaiting), findsNothing);
    expect(find.text(strings.taskFlowCardPaused), findsNothing);
    expect(find.text(strings.taskFlowCardCanceled), findsAtLeastNWidgets(1));

    final file = find.text('Canceled result.txt');
    await tester.ensureVisible(file);
    await tester.tap(file);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(
          of: sheet, matching: find.text(strings.taskFlowCardRunning)),
      findsNothing,
    );
    final canceledStatuses = find.descendant(
        of: sheet, matching: find.text(strings.taskFlowCardCanceled));
    expect(canceledStatuses, findsNWidgets(2));
    final stageStatus = tester.widget<Text>(canceledStatuses.last);
    expect(
      stageStatus.style?.color,
      Theme.of(tester.element(canceledStatuses.last))
          .colorScheme
          .onSurfaceVariant,
    );
  });
}
