import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/pages/task_flow_run_page.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _RunPageExecutions extends TaskFlowExecutionNotifier {
  _RunPageExecutions(List<TaskFlowExecution> executions) {
    state = executions;
  }
}

void main() {
  testWidgets('run page content stays centered at the desktop width limit',
      (tester) async {
    final detector = VisibilityDetectorController.instance;
    final updateInterval = detector.updateInterval;
    detector.updateInterval = Duration.zero;
    addTearDown(() => detector.updateInterval = updateInterval);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    final execution = TaskFlowExecution(
      id: 'run',
      flowId: 'sample',
      flowName: 'Sample run',
      status: FlowExecutionStatus.completed,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        taskFlowExecutionsProvider.overrideWith(
          (ref) => _RunPageExecutions([execution]),
        ),
        taskFlowExecutionRestoreStatusProvider.overrideWith(
          (ref) => FlowExecutionRestoreStatus.ready,
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const TaskFlowRunPage(executionIds: ['run']),
      ),
    ));
    await tester.pumpAndSettle();

    final listRect =
        tester.getRect(find.byKey(const ValueKey('task_flow_run_list')));
    expect(listRect.width, 680);
    expect(listRect.center.dx, 640);
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
