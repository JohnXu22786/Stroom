import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';

class _DocumentsDirectory extends PathProviderPlatform {
  _DocumentsDirectory(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TaskFlow terminal outcomes notify once and cancellation stays silent',
      () async {
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final events = <NotificationPayload>[];
    final service = NotificationService()
      ..onNotificationEvent = (payload, _) {
        events.add(payload);
        return NotificationEventResult.stored;
      };
    final notifier = TaskFlowExecutionNotifier();

    final failedId = notifier.addExecution(
      flowId: 'flow-1',
      flowName: 'Private flow title',
      subTasks: [
        FlowSubTask(
          blockTypeKey: 'ocr',
          blockLabel: 'Private completed step',
          subTaskId: 'step-1',
          subTaskType: 'ocr',
          status: TaskStatus.completed,
        ),
        FlowSubTask(
          blockTypeKey: 'tts',
          blockLabel: 'Private failed step',
          subTaskId: 'step-2',
          subTaskType: 'tts',
          status: TaskStatus.failed,
        ),
      ],
    );
    notifier.failExecution(failedId, error: 'private input path');
    notifier.failExecution(failedId, error: 'duplicate terminal update');

    final interruptedId = notifier.addExecution(
      flowId: 'flow-1',
      flowName: 'Another private flow title',
    );
    notifier.interruptExecution(interruptedId, error: 'private step detail');

    final completedId = notifier.addExecution(
      flowId: 'flow-1',
      flowName: 'Completed flow',
    );
    notifier.completeExecution(completedId);

    final cancelledId = notifier.addExecution(
      flowId: 'flow-1',
      flowName: 'Cancelled flow',
    );
    notifier.cancelExecution(cancelledId);

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events, hasLength(3));
    expect(events.map((event) => event.source),
        everyElement(NotificationSource.taskFlow));
    expect(events.map((event) => event.targetId), [
      failedId,
      interruptedId,
      completedId,
    ]);
    expect(events[0].success, isFalse);
    expect(events[0].completedCount, 1);
    expect(events[0].failedCount, 1);
    expect(events[0].title, contains('1 completed, 1 failed'));
    expect(events[1].title, contains('manual recovery'));
    expect(events[2].success, isTrue);
    expect(events[2].completedCount, 0);
    expect(events[2].failedCount, 0);
    expect(events.map((event) => event.title),
        everyElement(isNot(contains('Private'))));

    service.onNotificationEvent = null;
    notifier.dispose();
  });

  test('restoring a running flow records one silent recovery notice', () async {
    final directory = await Directory.systemTemp.createTemp('flow_notice_');
    final originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsDirectory(directory.path);
    AppStorage.resetCache();
    addTearDown(() async {
      PathProviderPlatform.instance = originalPathProvider;
      AppStorage.resetCache();
      await directory.delete(recursive: true);
    });
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService()..onNotificationEvent = null;
    addTearDown(() => service.onNotificationEvent = null);
    final original = TaskFlowExecutionNotifier();
    final executionId = original.addExecution(
      flowId: 'flow-1',
      flowName: 'Private flow title',
    );
    expect(await original.persist(), isTrue);
    original.dispose();

    final events = <NotificationPayload>[];
    final announcements = <bool>[];
    final inbox = ProviderContainer();
    addTearDown(inbox.dispose);
    final restored = TaskFlowExecutionNotifier();
    addTearDown(restored.dispose);

    expect(await restored.restoreFromPersistence(), isTrue);
    expect(restored.state.single.status, FlowExecutionStatus.interrupted);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events, isEmpty,
        reason:
            'startup may restore a flow before the app installs its inbox callback');

    service.onNotificationEvent = (payload, announce) async {
      events.add(payload);
      announcements.add(announce);
      await inbox.read(notificationInboxProvider.notifier).add(payload);
      return NotificationEventResult.stored;
    };
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events, hasLength(1));
    expect(announcements, [false]);
    expect(events.single.title, contains('manual recovery'));

    await inbox.read(notificationInboxProvider.notifier).load(
      validTargetsBySource: {
        NotificationSource.taskFlow: {executionId},
      },
    );
    expect(inbox.read(notificationInboxProvider), hasLength(1),
        reason:
            'the later startup inbox load keeps the buffered recovery notice');

    expect(await restored.restoreFromPersistence(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(events, hasLength(1));
  });
}
