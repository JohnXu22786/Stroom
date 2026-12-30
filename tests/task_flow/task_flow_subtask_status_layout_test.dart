import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_task_list/task_flow_card.dart';
import 'package:stroom/task_flow/models/flow_payload.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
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
}
