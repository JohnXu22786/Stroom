import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride, debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/feedback/notice.dart';
import 'package:stroom/services/notification_service.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// 记录插件 show 调用时使用的通知 ID。
final shownIds = <int>[];
final cancelledIds = <int>[];
final shownNotifications = <Map>[];
Map? initializationSettings;
bool failNextShow = false;
bool failNextCancel = false;
Completer<void>? cancelStartedForTest;
Completer<void>? releaseCancelForTest;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    NotificationService()
      ..onNotificationEvent = null
      ..onInAppNotification = null
      ..onNotificationTargetReplaced = null
      ..onNotificationEventDiscarded = null
      ..isTaskResultVisible = null
      ..isConversationTargetValid = null
      ..isNotificationTargetValid = null;
    shownIds.clear();
    cancelledIds.clear();
    shownNotifications.clear();
    initializationSettings = null;
    failNextShow = false;
    failNextCancel = false;
    cancelStartedForTest = null;
    releaseCancelForTest = null;
    NotificationService().updateLocaleOverride(null);
    SharedPreferences.setMockInitialValues({'notifications_enabled': true});

    // 模拟通知插件的方法通道：initialize 返回成功，show 记录通知 ID。
    // （插件在测试环境中没有原生端，通道调用永远不会完成，必须 mock。）
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (MethodCall call) async {
        if (call.method == 'initialize') {
          initializationSettings = call.arguments as Map;
          return true;
        }
        if (call.method == 'show') {
          if (failNextShow) {
            failNextShow = false;
            throw StateError('mock notification display failure');
          }
          final args = call.arguments as Map;
          shownIds.add(args['id'] as int);
          shownNotifications.add(args);
          return null;
        }
        if (call.method == 'cancel') {
          if (failNextCancel) {
            failNextCancel = false;
            final started = cancelStartedForTest;
            if (started != null && !started.isCompleted) started.complete();
            await releaseCancelForTest?.future;
            throw StateError('mock notification cancellation failure');
          }
          cancelledIds.add((call.arguments as Map)['id'] as int);
          return null;
        }
        return null;
      },
    );

    // 让插件平台分发（resolvePlatformSpecificImplementation）能拿到
    // Android 实现（默认实例在测试环境中未注册，访问会抛错）。
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
  });

  testWidgets('iOS notification permission request returns the system result', (
    tester,
  ) async {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    FlutterLocalNotificationsPlatform.instance =
        IOSFlutterLocalNotificationsPlugin();

    final service = NotificationService();
    await service.initialize();

    expect(initializationSettings?['requestAlertPermission'], isFalse);
    expect(initializationSettings?['requestBadgePermission'], isFalse);
    expect(initializationSettings?['requestSoundPermission'], isFalse);

    var requestResult = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'checkPermissionStatus') return 0;
      if (call.method == 'requestPermissions') {
        return <int, int>{17: requestResult};
      }
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    expect(
      await service.requestPermission(usageReason: 'test'),
      isFalse,
      reason: 'a denied system response must not be treated as permission',
    );

    requestResult = 1;
    expect(
      await service.requestPermission(usageReason: 'test'),
      isTrue,
      reason: 'a granted system response should enable notifications',
    );
    debugDefaultTargetPlatformOverride = null;
  });

  test('system delivery deduplicates stable events and reserves positive IDs',
      () async {
    final service = NotificationService();
    await service.initialize();

    // 同一任务多次完成（旧实现用 taskId.hashCode 会导致 ID 相同，
    // 后一条通知覆盖前一条）。
    await service.showTaskCompletionNotification(
      taskId: 'task-a',
      title: '测试OCR',
      typeLabel: '文字识别',
      success: true,
    );
    await service.showTaskCompletionNotification(
      taskId: 'task-a',
      title: '测试OCR',
      typeLabel: '文字识别',
      success: true,
    );
    // 不同任务（失败路径同样需要唯一 ID）。
    await service.showTaskCompletionNotification(
      taskId: 'task-b',
      title: '测试ASR',
      typeLabel: '音频转写',
      success: false,
      error: '网络超时',
    );

    expect(shownIds.length, 2);
    expect(
      shownIds[1],
      greaterThan(shownIds[0]),
      reason: '同一任务的通知 ID 也必须递增，不能互相覆盖',
    );
    expect(
      shownIds.every((id) => id > 0),
      isTrue,
      reason: '通知 ID 不能为负数（部分 ROM 对负 ID 处理异常）',
    );
  });

  test('notice adapter and metadata round trip safely', () async {
    final payload = NotificationPayload(
      eventId: 'run-1',
      source: NotificationSource.taskFlow,
      targetId: 'flow-1',
      resultId: 'result-1',
      type: NotificationType.taskCompleted,
      title: 'Finished',
      body: 'Your flow finished',
      typeLabel: 'Flow',
      actions: [
        NotificationActionMetadata(
          action: NotificationActionId.openResult,
        ),
      ],
      motionId: 'check',
      createdAt: DateTime.fromMillisecondsSinceEpoch(1234),
    );

    final restored = NotificationPayload.fromJson(payload.toJson());
    expect(payload.toJson().containsKey('body'), isFalse);
    expect(restored.body, isNull);
    expect(restored.motionId, 'check');
    expect(
      restored.actions?.map((action) => action.action.name).toList(),
      ['openResult'],
    );

    final malformedOptionalMotion = <String, dynamic>{
      ...payload.toJson(),
      'motionId': 42,
      'actions': [
        {'action': 'retry'},
        {'action': 'retry'},
        {'action': 'unknown'},
        {'action': 'share'},
        {'action': 'openTarget'},
      ],
    };
    final safelyRestored =
        NotificationPayload.fromJson(malformedOptionalMotion);
    expect(safelyRestored.motionId, isNull);
    expect(
      safelyRestored.actions?.map((action) => action.action).toList(),
      [
        NotificationActionId.retry,
        NotificationActionId.share,
        NotificationActionId.openTarget,
      ],
    );

    final withUnknownAction = <String, dynamic>{
      ...payload.toJson(),
      'actions': [
        {'action': 'deleteEverything'},
      ],
    };
    expect(NotificationPayload.fromJson(withUnknownAction).actions, isEmpty);

    final customActions = NotificationPayload.fromJson({
      ...payload.toJson(),
      'actions': [
        {'customId': 'synthesis:open-result'},
        {'customId': 'synthesis:open-result'},
        {'customId': 'builtin:read'},
        {'customId': 'synthesis:ambiguous', 'action': 'retry'},
        {'customId': '/tmp/private.txt'},
        {'customId': 'invalid'},
        {'customId': 'invalid', 'action': 'openTarget'},
      ],
    });
    expect(customActions.actions?.map((action) => action.id),
        ['synthesis:open-result']);
    expect(customActions.toJson()['actions'], [
      {'customId': 'synthesis:open-result'},
    ]);

    final legacy = NotificationPayload.fromJson({
      ...payload.toJson()..remove('body'),
      'actions': [
        {'action': 'futureAction', 'placement': 'leading'},
      ],
    });
    expect(legacy.body, isNull);
    expect(legacy.actions, isEmpty);

    SharedPreferences.setMockInitialValues({
      'in_app_notifications_enabled': true,
      'notifications_enabled': false,
    });
    NotificationPayload? emitted;
    NotificationService().onNotificationEvent = (payload, _) {
      emitted = payload;
      return NotificationEventResult.stored;
    };
    await StroomNotice.notify(
      NoticeRequest(
        id: 'notice-2',
        title: 'Ready',
        typeLabel: 'Task flow',
        body: 'A flow finished',
        target: const NoticeTarget(
          source: NoticeSource.taskFlow,
          id: 'flow-2',
          resultId: 'result-2',
        ),
        kind: NoticeKind.taskCompleted,
        success: true,
        actions: const [NoticeAction(NoticeActionKind.openResult)],
        motionId: 'check',
      ),
    );
    expect(emitted?.eventId, 'notice-2');
    expect(emitted?.source, NotificationSource.taskFlow);
    expect(emitted?.resultId, 'result-2');
    expect(emitted?.body, 'A flow finished');
    expect(emitted?.actions?.single.action, NotificationActionId.openResult);
  });

  test('a newer run replaces its OS alert when in-app delivery is disabled',
      () async {
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
      'system_notification_event_ids_v1':
          jsonEncode({'catCatch:group:failed:0': 777}),
    });
    final service = NotificationService();
    await service.initialize();

    for (final eventId in ['group:failed:1', 'group:completed:2']) {
      await service.showNotification(
        source: NotificationSource.catCatch,
        targetId: 'group',
        eventId: eventId,
        title: 'CatCatch group summary',
        typeLabel: 'CatCatch',
        success: eventId.contains('completed'),
      );
    }

    expect(shownIds, hasLength(2));
    expect(cancelledIds, [777, shownIds.first]);
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds['catCatch:group:completed:2'], shownIds.last);
    expect(eventIds['@target:catCatch:group'], shownIds.last);
    expect(eventIds.containsKey('catCatch:group:failed:0'), isFalse);
    expect(eventIds.containsKey('catCatch:group:failed:1'), isFalse);
  });

  test('a visible new result clears prior in-app and OS notifications',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
    });
    final service = NotificationService();
    await service.initialize();
    await service.showNotification(
      source: NotificationSource.taskFlow,
      targetId: 'visible-flow',
      eventId: 'visible-flow:failed:1',
      title: 'Old failure',
      typeLabel: 'TaskFlow',
      success: false,
    );
    final clearedTargets = <String>[];
    service.isTaskResultVisible = (source, targetId) =>
        source == NotificationSource.taskFlow && targetId == 'visible-flow';
    service.onNotificationTargetReplaced = (source, targetId) async {
      clearedTargets.add('${source.name}:$targetId');
    };
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await service.showNotification(
      source: NotificationSource.taskFlow,
      targetId: 'visible-flow',
      eventId: 'visible-flow:completed:2',
      title: 'New result already visible',
      typeLabel: 'TaskFlow',
      success: true,
    );

    expect(shownIds, hasLength(1));
    expect(cancelledIds, [shownIds.single]);
    expect(clearedTargets, ['taskFlow:visible-flow']);
  });

  test('opening a conversation cancels its OS-only notification', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
    });
    final service = NotificationService();
    await service.initialize();

    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'conversation-42',
      eventId: 'reply-1',
      title: 'Private conversation',
      typeLabel: 'New reply',
      success: true,
    );
    expect(shownIds, hasLength(1));

    await service.cancelSystemNotificationsForTarget(
      NotificationSource.conversation,
      'conversation-42',
    );

    expect(cancelledIds, [shownIds.single]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('background target replacement reads legacy prefixed event keys',
      () async {
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
      'system_notification_event_ids_v1': jsonEncode({
        'backgroundTask:backgroundTask:retry-task:failed': 778,
      }),
    });
    final service = NotificationService();
    await service.initialize();

    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'retry-task',
      eventId: 'backgroundTask:retry-task:completed',
      title: 'Task completed',
      typeLabel: 'OCR',
      success: true,
    );

    expect(cancelledIds, [778]);
  });

  test('replacing a target keeps a longer prefixed target alert', () async {
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
      'system_notification_event_ids_v1': jsonEncode({
        'backgroundTask:backgroundTask:job-old:failed': 779,
        '@target:backgroundTask:job-old': 779,
      }),
    });
    final service = NotificationService();
    await service.initialize();

    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'job',
      eventId: 'job:completed:2',
      title: 'Task completed',
      typeLabel: 'OCR',
      success: true,
    );

    expect(cancelledIds, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds['backgroundTask:backgroundTask:job-old:failed'], 779);
    expect(eventIds['@target:backgroundTask:job-old'], 779);
  });

  test(
    'notification IDs continue past persisted IDs after a process restart',
    () async {
      final service = NotificationService();
      await service.initialize();

      // The previous allocator used epoch seconds, with the first ID at the
      // process start second plus one. New IDs must use a separate range.
      final legacyRangeStart = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await service.showTaskCompletionNotification(
        taskId: 'before-restart',
        title: '测试OCR',
        typeLabel: '文字识别',
        success: true,
      );
      expect(
        shownIds.single,
        greaterThan(legacyRangeStart),
        reason: 'upgraded IDs must continue above the legacy timestamp range',
      );

      // Retain the stored sequence while resetting the in-memory preferences,
      // as if the process had restarted within the same second.
      final prefs = await SharedPreferences.getInstance();
      final persistedId = prefs.getInt('last_notification_id')!;
      SharedPreferences.setMockInitialValues({
        'notifications_enabled': true,
        'last_notification_id': persistedId,
      });
      shownIds.clear();

      await service.showTaskCompletionNotification(
        taskId: 'after-restart',
        title: '测试OCR',
        typeLabel: '文字识别',
        success: true,
      );

      expect(shownIds, hasLength(1));
      expect(
        shownIds.single,
        greaterThan(persistedId),
        reason: 'a restarted process must not reuse a previously issued ID',
      );
    },
  );

  test(
    'reading an in-app event cancels its linked system notification',
    () async {
      final service = NotificationService();
      await service.initialize();
      await service.showTaskCompletionNotification(
        taskId: 'cancel-task',
        title: 'OCR output',
        typeLabel: 'OCR',
        success: true,
        eventId: 'cancel-task:completed:400',
      );
      final prefs = await SharedPreferences.getInstance();
      final links = jsonDecode(
        prefs.getString('system_notification_event_ids_v1')!,
      ) as Map;
      final id = links['backgroundTask:cancel-task:completed:400'] as int;

      await service.cancelSystemNotificationForEvent(
        'cancel-task:completed:400',
      );

      expect(cancelledIds, [id]);
      expect(prefs.getString('system_notification_event_ids_v1'), isNull);
    },
  );

  test('notifications are not sent when the user has disabled them', () async {
    SharedPreferences.setMockInitialValues({'notifications_enabled': false});

    final service = NotificationService();
    await service.initialize();

    await service.showTaskCompletionNotification(
      taskId: 'task-c',
      title: '测试OCR',
      typeLabel: '文字识别',
      success: true,
    );

    expect(shownIds, isEmpty, reason: '关闭通知设置后不应发送任何系统通知');
  });

  test(
    'system notifications localize trusted type and outcome only',
    () async {
      final service = NotificationService();
      await service.initialize();

      service.updateLocaleOverride(const Locale('en', 'US'));
      await service.showTaskCompletionNotification(
        taskId: 'task-en',
        title: 'OCR report',
        typeLabel: 'OCR',
        success: true,
      );
      service.updateLocaleOverride(const Locale('zh', 'CN'));
      await service.showTaskCompletionNotification(
        taskId: 'task-zh',
        title: '识别报告',
        typeLabel: 'OCR',
        success: false,
        error: 'provider error',
      );

      expect(shownNotifications, hasLength(2));
      expect(shownNotifications[0]['title'], 'Task completed');
      expect(shownNotifications[0]['body'], 'Task: 1 completed, 0 failed');
      final englishTap = jsonDecode(shownNotifications[0]['payload'] as String);
      expect(englishTap['eventId'], isA<String>());
      expect(englishTap['taskId'], 'task-en');
      expect(englishTap['source'], 'backgroundTask');
      expect(englishTap['targetId'], 'task-en');
      expect(shownNotifications[1]['title'], '任务失败');
      expect(shownNotifications[1]['body'], '任务：完成 0 项，失败 1 项');
      final chineseTap = jsonDecode(shownNotifications[1]['payload'] as String);
      expect(chineseTap['eventId'], isA<String>());
      expect(chineseTap['taskId'], 'task-zh');
      expect(chineseTap['source'], 'backgroundTask');
      expect(shownNotifications[0]['body'], isNot(contains('OCR report')));
      expect(shownNotifications[1]['body'], isNot(contains('识别报告')));
      expect(shownNotifications[1]['body'], isNot(contains('provider error')));
    },
  );

  test('conversation system alerts use reply outcomes without fake counts',
      () async {
    final service = NotificationService();
    await service.initialize();

    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'chat-success',
      eventId: 'reply-success',
      title: 'Private chat title',
      typeLabel: 'Private type label',
      success: true,
    );
    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'chat-failed',
      eventId: 'reply-failed',
      title: 'Another private chat title',
      typeLabel: 'Another private label',
      success: false,
    );

    expect(shownNotifications.map((item) => item['title']), [
      'Assistant replied',
      'Reply failed',
    ]);
    expect(shownNotifications.map((item) => item['body']), [
      'Conversation',
      'Conversation',
    ]);
    final restoredPayload = NotificationPayload.fromJson({
      'eventId': 'legacy-reply',
      'source': 'conversation',
      'taskKind': 'conversation',
      'targetId': 'legacy-chat',
      'type': 'taskCompleted',
      'title': 'Private title',
      'typeLabel': 'Private label',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
    expect(restoredPayload.completedCount, 0);
    expect(restoredPayload.failedCount, 0);
    expect(restoredPayload.taskKind, NotificationTaskKind.conversation);
    expect(restoredPayload.toJson()['taskKind'], 'conversation');
  });

  test('typed producers keep same event IDs isolated by source', () async {
    final service = NotificationService();
    await service.initialize();
    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'shared-id',
      title: 'Private task name',
      typeLabel: 'Private OCR label',
      success: true,
      eventId: 'same-event',
    );
    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'shared-id',
      resultId: 'run-2',
      title: 'Private conversation name',
      typeLabel: 'Private conversation label',
      success: true,
      eventId: 'same-event',
    );

    expect(shownNotifications, hasLength(2));
    final taskTap = jsonDecode(shownNotifications[0]['payload'] as String);
    final conversationTap =
        jsonDecode(shownNotifications[1]['payload'] as String);
    expect(taskTap['source'], 'backgroundTask');
    expect(conversationTap['source'], 'conversation');
    expect(conversationTap['targetId'], 'shared-id');
    expect(conversationTap['resultId'], 'run-2');
    expect(
        shownNotifications.every((item) =>
            !item['title'].toString().contains('Private') &&
            !item['body'].toString().contains('Private')),
        isTrue);
  });

  test('OS notification map eviction cancels evicted tray alerts', () async {
    final service = NotificationService();
    await service.initialize();

    for (var i = 0; i < 101; i++) {
      await service.showNotification(
        source: NotificationSource.backgroundTask,
        targetId: 'task-$i',
        title: 'Private title $i',
        typeLabel: 'Private type $i',
        success: true,
        eventId: 'event-$i',
      );
    }

    expect(shownIds, hasLength(101));
    expect(cancelledIds, [shownIds.first]);
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds, hasLength(200));
  });

  test('failed eviction cancellation keeps the old tray alert mapped',
      () async {
    final service = NotificationService();
    await service.initialize();

    for (var i = 0; i < 100; i++) {
      await service.showNotification(
        source: NotificationSource.backgroundTask,
        targetId: 'task-$i',
        title: 'Private title $i',
        typeLabel: 'Private type $i',
        success: true,
        eventId: 'event-$i',
      );
    }

    failNextCancel = true;
    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'task-100',
      title: 'New private title',
      typeLabel: 'New private type',
      success: true,
      eventId: 'event-100',
    );

    expect(shownIds, hasLength(100));
    expect(cancelledIds, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds['backgroundTask:event-0'], shownIds.first);
    expect(eventIds['@target:backgroundTask:task-0'], shownIds.first);
    expect(eventIds.containsKey('backgroundTask:event-100'), isFalse);
    expect(eventIds, hasLength(200));
  });

  test('concurrent target alerts wait for cancellation recovery', () async {
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
    });
    final service = NotificationService();
    await service.initialize();
    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'race-chat',
      eventId: 'old-event',
      title: 'Old private title',
      typeLabel: 'Private type',
      success: true,
    );

    final cancelStarted = Completer<void>();
    final releaseCancel = Completer<void>();
    cancelStartedForTest = cancelStarted;
    releaseCancelForTest = releaseCancel;
    failNextCancel = true;
    final firstDelivery = service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'race-chat',
      eventId: 'replacement-1',
      title: 'Replacement one',
      typeLabel: 'Private type',
      success: true,
    );
    await cancelStarted.future;
    final secondDelivery = service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'race-chat',
      eventId: 'replacement-2',
      title: 'Replacement two',
      typeLabel: 'Private type',
      success: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final prefs = await SharedPreferences.getInstance();
    final eventIdsBeforeRelease = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    final firstClaimId = eventIdsBeforeRelease['backgroundTask:replacement-1'];
    final targetClaimBeforeRelease =
        eventIdsBeforeRelease['@target:backgroundTask:race-chat'];

    releaseCancel.complete();
    await Future.wait([firstDelivery, secondDelivery]);

    expect(targetClaimBeforeRelease, firstClaimId);
    expect(shownIds, hasLength(2));
    expect(cancelledIds, contains(shownIds.first));
  });

  test('queued alert is discarded if its target becomes visible', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
    });
    final service = NotificationService();
    await service.initialize();
    var visible = false;
    var visibilityChecks = 0;
    final secondPassedInitialCheck = Completer<void>();
    service.isTaskResultVisible = (_, _) {
      visibilityChecks++;
      if (visibilityChecks == 3 && !secondPassedInitialCheck.isCompleted) {
        secondPassedInitialCheck.complete();
      }
      return visible;
    };
    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'visible-after-queue',
      eventId: 'old-event',
      title: 'Old private title',
      typeLabel: 'Private type',
      success: true,
    );

    final cancelStarted = Completer<void>();
    final releaseCancel = Completer<void>();
    cancelStartedForTest = cancelStarted;
    releaseCancelForTest = releaseCancel;
    failNextCancel = true;
    final firstDelivery = service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'visible-after-queue',
      eventId: 'replacement-1',
      title: 'Replacement one',
      typeLabel: 'Private type',
      success: true,
    );
    await cancelStarted.future;
    final queuedDelivery = service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'visible-after-queue',
      eventId: 'replacement-2',
      title: 'Replacement two',
      typeLabel: 'Private type',
      success: true,
    );
    await secondPassedInitialCheck.future;
    visible = true;
    releaseCancel.complete();
    await Future.wait([firstDelivery, queuedDelivery]);

    expect(shownIds, hasLength(1));
    expect(cancelledIds, [shownIds.single]);
  });

  test('deleted task target cancels alerts queued during replacement',
      () async {
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
    });
    final service = NotificationService();
    await service.initialize();
    var targetExists = true;
    service.isNotificationTargetValid = (_, _) => targetExists;
    await service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'deleted-after-queue',
      eventId: 'old-event',
      title: 'Old private title',
      typeLabel: 'Private type',
      success: true,
    );

    final cancelStarted = Completer<void>();
    final releaseCancel = Completer<void>();
    cancelStartedForTest = cancelStarted;
    releaseCancelForTest = releaseCancel;
    failNextCancel = true;
    final firstDelivery = service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'deleted-after-queue',
      eventId: 'replacement-1',
      title: 'Replacement one',
      typeLabel: 'Private type',
      success: true,
    );
    await cancelStarted.future;
    final queuedDelivery = service.showNotification(
      source: NotificationSource.backgroundTask,
      targetId: 'deleted-after-queue',
      eventId: 'replacement-2',
      title: 'Replacement two',
      typeLabel: 'Private type',
      success: true,
    );
    targetExists = false;
    final pruning = service.retainSystemNotificationTargetsBySource({
      NotificationSource.backgroundTask: <String>{},
    });

    releaseCancel.complete();
    await Future.wait([firstDelivery, queuedDelivery, pruning]);

    expect(shownIds, hasLength(1));
    expect(cancelledIds, [shownIds.single]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('source target pruning cancels OS-only deleted target alerts', () async {
    final service = NotificationService();
    await service.initialize();
    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'deleted-chat',
      title: 'Private conversation',
      typeLabel: 'Private label',
      success: false,
      eventId: 'reply-1',
    );
    await service.retainSystemNotificationTargetsBySource({
      NotificationSource.conversation: <String>{},
    });

    expect(cancelledIds, [shownIds.single]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('source pruning removes legacy event-only target mappings', () async {
    SharedPreferences.setMockInitialValues({
      'system_notification_event_ids_v1': jsonEncode({
        'backgroundTask:backgroundTask:deleted-prefixed:failed': 701,
        'deleted-unprefixed:completed:10': 702,
        'synthesis:deleted-synthesis:failed:11': 703,
        'catCatch:kept-cat:completed:12': 704,
        'taskFlow:kept-flow:completed:13': 705,
      }),
    });
    final service = NotificationService();
    await service.initialize();

    await service.retainSystemNotificationTargetsBySource({
      NotificationSource.backgroundTask: <String>{},
      NotificationSource.synthesis: <String>{},
      NotificationSource.catCatch: {'kept-cat'},
      NotificationSource.taskFlow: {'kept-flow'},
    });

    expect(cancelledIds, unorderedEquals([701, 702, 703]));
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds, {
      'catCatch:kept-cat:completed:12': 704,
      'taskFlow:kept-flow:completed:13': 705,
    });
  });

  test('failed source pruning cancellation keeps the tray alert mapped',
      () async {
    final service = NotificationService();
    await service.initialize();
    await service.showNotification(
      source: NotificationSource.synthesis,
      targetId: 'deleted-synthesis',
      title: 'Private synthesis title',
      typeLabel: 'Private type label',
      success: true,
      eventId: 'synthesis-1',
    );

    failNextCancel = true;
    await service.retainSystemNotificationTargetsBySource({
      NotificationSource.synthesis: <String>{},
    });

    expect(cancelledIds, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds['synthesis:synthesis-1'], shownIds.single);
    expect(eventIds['@target:synthesis:deleted-synthesis'], shownIds.single);
  });

  test('failed viewed target cancellation keeps the tray alert mapped',
      () async {
    final service = NotificationService();
    await service.initialize();
    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'viewed-chat',
      title: 'Private conversation title',
      typeLabel: 'Private type label',
      success: true,
      eventId: 'reply-1',
    );

    failNextCancel = true;
    await service.cancelSystemNotificationsForTarget(
      NotificationSource.conversation,
      'viewed-chat',
    );

    expect(cancelledIds, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    final eventIds = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(eventIds['conversation:reply-1'], shownIds.single);
    expect(eventIds['@target:conversation:viewed-chat'], shownIds.single);
  });

  test('conversation completion is suppressed only for the visible chat',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final service = NotificationService();
    await service.initialize();
    await service.setInAppEnabled(true);
    final delivered = <String>[];
    service.onNotificationEvent = (payload, announce) {
      delivered.add(payload.targetId);
      return NotificationEventResult.stored;
    };
    service.isTaskResultVisible = (source, targetId) =>
        source == NotificationSource.conversation && targetId == 'visible';

    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'visible',
      eventId: 'reply-1',
      title: 'Private conversation',
      typeLabel: 'New reply',
      success: true,
    );
    await service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'left',
      eventId: 'reply-2',
      title: 'Private conversation',
      typeLabel: 'New reply',
      success: false,
    );

    expect(delivered, ['left']);
    expect(shownNotifications, isEmpty);
  });

  test('update ready emits a deduplicated in-app only event', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final service = NotificationService();
    await service.setInAppEnabled(true);
    await service.setEnabled(true);
    final delivered = <NotificationPayload>[];
    final announcements = <NotificationPayload>[];
    service.onNotificationEvent = (payload, announce) {
      expect(announce, isFalse);
      if (delivered.any((item) => item.identityKey == payload.identityKey)) {
        return NotificationEventResult.duplicate;
      }
      delivered.add(payload);
      return NotificationEventResult.stored;
    };
    service.onInAppNotification = announcements.add;

    await service.updateReady(attemptId: 'attempt-1', version: '0.5.9');
    await service.updateReady(attemptId: 'attempt-1', version: '0.5.9');
    await service.updateFailed(
      attemptId: 'attempt-2',
      version: '0.5.10',
      error: 'Download failed',
    );
    await service.updateVerificationFailed(
      attemptId: 'attempt-3',
      version: '0.5.11',
      error: 'Package integrity check failed',
    );

    expect(delivered, hasLength(3));
    expect(delivered.first.source, NotificationSource.appUpdate);
    expect(delivered.first.type, NotificationType.updateReady);
    expect(delivered.first.targetId, 'app-update');
    expect(delivered.first.typeLabel, 'v0.5.9');
    expect(delivered[1].type, NotificationType.updateFailed);
    expect(delivered[1].error, 'Download failed');
    expect(delivered[2].type, NotificationType.updateVerificationFailed);
    expect(delivered[2].error, 'Package integrity check failed');
    expect(delivered[2].toJson(), isNot(contains('error')));
    await service.setInAppEnabled(false);
    await service.updateReady(attemptId: 'attempt-4', version: '0.5.12');
    expect(delivered, hasLength(3));
    expect(announcements, isEmpty);
    expect(shownNotifications, isEmpty);
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  test('conversation opened during inbox persistence is suppressed', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final service = NotificationService();
    await service.initialize();
    await service.setInAppEnabled(true);
    var visible = false;
    final handlerStarted = Completer<void>();
    final releaseHandler = Completer<void>();
    final removedTargets = <String>[];
    final announced = <String>[];
    service.isTaskResultVisible = (source, targetId) =>
        source == NotificationSource.conversation && visible;
    service.onNotificationEvent = (payload, announce) async {
      handlerStarted.complete();
      await releaseHandler.future;
      return NotificationEventResult.stored;
    };
    service.onNotificationTargetReplaced = (source, targetId) async {
      removedTargets.add(targetId);
    };
    service.onInAppNotification = (payload) => announced.add(payload.targetId);

    final delivery = service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'opened-chat',
      eventId: 'reply-4',
      title: 'New notifications',
      typeLabel: 'Conversations',
      success: true,
    );
    await handlerStarted.future;
    visible = true;
    releaseHandler.complete();
    await delivery;

    expect(removedTargets, ['opened-chat']);
    expect(announced, isEmpty);
    expect(shownNotifications, isEmpty);
  });

  test('backgrounding during inbox persistence delivers an OS notification',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService();
    await service.initialize();
    await service.setInAppEnabled(true);
    final handlerStarted = Completer<void>();
    final releaseHandler = Completer<void>();
    final announced = <String>[];
    service.isTaskResultVisible = (_, _) => false;
    service.onNotificationEvent = (payload, announce) async {
      handlerStarted.complete();
      await releaseHandler.future;
      return NotificationEventResult.stored;
    };
    service.onInAppNotification = (payload) => announced.add(payload.targetId);

    final delivery = service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'backgrounded-chat',
      eventId: 'reply-5',
      title: 'New notifications',
      typeLabel: 'Conversations',
      success: true,
    );
    await handlerStarted.future;
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    releaseHandler.complete();
    await delivery;

    expect(announced, isEmpty);
    expect(shownNotifications, hasLength(1));
    expect(shownNotifications.single['title'], 'Assistant replied');
    expect(
      shownNotifications.single['body'],
      'Conversation',
    );
  });

  test('stale stream generation is discarded after inbox persistence',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService();
    await service.initialize();
    var current = true;
    final handlerStarted = Completer<void>();
    final releaseHandler = Completer<void>();
    final discarded = <String>[];
    final announced = <String>[];
    service.isTaskResultVisible = (_, _) => false;
    service.onNotificationEvent = (payload, announce) async {
      handlerStarted.complete();
      await releaseHandler.future;
      return NotificationEventResult.stored;
    };
    service.onNotificationEventDiscarded = (payload) async {
      discarded.add(payload.eventId);
    };
    service.onInAppNotification = (payload) => announced.add(payload.eventId);

    final delivery = service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'reused-chat',
      eventId: 'old-reply',
      title: 'Assistant replied',
      typeLabel: 'Chat',
      success: true,
      isEventCurrent: () => current,
    );
    await handlerStarted.future;
    current = false;
    releaseHandler.complete();
    await delivery;

    expect(discarded, ['old-reply']);
    expect(announced, isEmpty);
    expect(shownNotifications, isEmpty);
  });

  test('deleted conversation is revalidated before OS delivery', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService();
    await service.initialize();
    var targetExists = true;
    final handlerStarted = Completer<void>();
    final releaseHandler = Completer<void>();
    final removedTargets = <String>[];
    service.isConversationTargetValid = (_) => targetExists;
    service.onNotificationEvent = (payload, announce) async {
      handlerStarted.complete();
      await releaseHandler.future;
      return NotificationEventResult.stored;
    };
    service.onNotificationTargetReplaced = (source, targetId) async {
      removedTargets.add(targetId);
    };

    final delivery = service.showNotification(
      source: NotificationSource.conversation,
      targetId: 'deleted-chat',
      eventId: 'reply-3',
      title: 'New notifications',
      typeLabel: 'Conversations',
      success: true,
    );
    await handlerStarted.future;
    targetExists = false;
    releaseHandler.complete();
    await delivery;

    expect(removedTargets, ['deleted-chat']);
    expect(shownNotifications, isEmpty);
  });

  test('background OS delivery survives inbox persistence failure', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService();
    await service.initialize();
    service.onNotificationEvent =
        (payload, announce) async => NotificationEventResult.persistenceFailed;

    await service.showTaskCompletionNotification(
      taskId: 'background-storage-failure',
      title: 'Private result name',
      typeLabel: 'OCR',
      success: true,
      eventId: 'storage-failure-event',
    );

    expect(shownNotifications, hasLength(1));
    expect(shownNotifications.single['body'], 'Task: 1 completed, 0 failed');
  });

  test('background OS delivery works before the inbox callback is attached',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService()..onNotificationEvent = null;
    await service.initialize();

    await service.showTaskCompletionNotification(
      taskId: 'early-background-task',
      title: 'Private result',
      typeLabel: 'OCR',
      success: true,
    );

    expect(shownNotifications, hasLength(1));
  });

  test('foreground persistence failure does not duplicate to the OS', () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService();
    await service.initialize();
    service.onNotificationEvent =
        (payload, announce) async => NotificationEventResult.persistenceFailed;

    await service.showTaskCompletionNotification(
      taskId: 'foreground-storage-failure',
      title: 'Private result name',
      typeLabel: 'OCR',
      success: true,
      eventId: 'foreground-storage-event',
    );

    expect(shownNotifications, isEmpty);
  });

  test('failed OS display releases its dedup claim for retry', () async {
    final service = NotificationService();
    await service.initialize();
    failNextShow = true;

    await service.showTaskCompletionNotification(
      taskId: 'retry-task',
      title: 'Private result',
      typeLabel: 'OCR',
      success: true,
      eventId: 'retry-event',
    );
    await service.showTaskCompletionNotification(
      taskId: 'retry-task',
      title: 'Private result',
      typeLabel: 'OCR',
      success: true,
      eventId: 'retry-event',
    );

    expect(shownIds, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    final links = jsonDecode(
      prefs.getString('system_notification_event_ids_v1')!,
    ) as Map;
    expect(links['backgroundTask:retry-event'], shownIds.single);
  });

  test('failed OS delivery logs no notification content or target', () async {
    const canary = 'notification-private-canary';
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': false,
    });
    final service = NotificationService();
    await service.initialize();
    failNextShow = true;

    final lines = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => lines.add(message ?? '');
    try {
      await service.showNotification(
        source: NotificationSource.backgroundTask,
        targetId: canary,
        eventId: canary,
        title: canary,
        typeLabel: canary,
        success: false,
        error: canary,
      );
    } finally {
      debugPrint = previousDebugPrint;
    }

    final output = lines.join('\n');
    expect(output, contains('module=notification'));
    expect(output, contains('result=failure'));
    expect(output, isNot(contains(canary)));
  });

  test('duplicate inbox event can retry a failed background OS delivery',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized()
        .handleAppLifecycleStateChanged(AppLifecycleState.paused);
    SharedPreferences.setMockInitialValues({
      'notifications_enabled': true,
      'in_app_notifications_enabled': true,
    });
    final service = NotificationService();
    await service.initialize();
    var eventStored = false;
    service.onNotificationEvent = (payload, announce) async {
      if (eventStored) return NotificationEventResult.duplicate;
      eventStored = true;
      return NotificationEventResult.stored;
    };
    failNextShow = true;

    for (var attempt = 0; attempt < 2; attempt++) {
      await service.showTaskCompletionNotification(
        taskId: 'inbox-retry-task',
        title: 'Private result',
        typeLabel: 'OCR',
        success: true,
        eventId: 'inbox-retry-event',
      );
    }

    expect(shownIds, hasLength(1));
  });

  test('cold tap stays pending until typed navigation accepts it', () async {
    final service = NotificationService();
    var attempts = 0;
    NotificationTapTarget? target;
    service.onNotificationTap = (value) async {
      attempts++;
      target = value;
      return attempts > 1;
    };
    service.dispatchNotificationTapForTesting(jsonEncode({
      'eventId': 'conversation-event',
      'source': 'conversation',
      'targetId': 'conversation-42',
      'resultId': 'result-7',
    }));
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 1);
    expect(target?.source, NotificationSource.conversation);
    expect(target?.targetId, 'conversation-42');

    await service.retryPendingNotificationTap();

    expect(attempts, 2);
  });

  test(
    'foreground in-app events are persisted without OS duplicates',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized()
          .handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      SharedPreferences.setMockInitialValues({
        'notifications_enabled': true,
        'in_app_notifications_enabled': true,
      });
      final service = NotificationService();
      await service.initialize();
      NotificationPayload? delivered;
      var announced = false;
      service.onNotificationEvent = (payload, announce) async {
        delivered = payload;
        announced = announce;
        return NotificationEventResult.stored;
      };

      await service.showTaskCompletionNotification(
        taskId: 'foreground-task',
        title: 'OCR result',
        typeLabel: 'OCR',
        success: true,
        eventId: 'foreground-task:completed:300',
        occurredAt: DateTime.utc(2026, 2, 1),
      );

      expect(delivered?.eventId, 'foreground-task:completed:300');
      expect(announced, isTrue);
      expect(shownIds, isEmpty);
    },
  );

  test('blocked permission guidance follows the selected locale', () {
    final service = NotificationService();

    service.updateLocaleOverride(const Locale('en', 'US'));
    expect(
      service.blockedGuide,
      'Notifications are blocked. Open system settings and allow notifications for Stroom.',
    );
    service.updateLocaleOverride(const Locale('zh', 'CN'));
    expect(service.blockedGuide, '通知已被系统屏蔽，请前往系统设置允许 Stroom 的通知权限。');
  });

  testWidgets('in-app banner localizes its heading and preserves task title', (
    tester,
  ) async {
    for (final locale in const [Locale('en', 'US'), Locale('zh', 'CN')]) {
      final strings = lookupAppLocalizations(locale);
      for (final (type, heading) in [
        (
          NotificationType.taskCompleted,
          strings.notificationBannerTaskCompletedHeading,
        ),
        (
          NotificationType.taskFailed,
          strings.notificationBannerTaskFailedHeading,
        ),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: InAppNotificationBanner(
              locale: locale,
              payload: NotificationPayload(
                taskId: 'task-banner',
                type: type,
                title: 'OCR report',
                typeLabel: 'OCR',
              ),
              isDark: false,
              onDismiss: () {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text(heading), findsOneWidget);
        expect(find.text('OCR report'), findsOneWidget);
      }
    }

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
  testWidgets(
    'fitting in-app banner title still dismisses after four seconds',
    (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: InAppNotificationBanner(
            payload: const NotificationPayload(
              taskId: 'fitting-title',
              type: NotificationType.taskCompleted,
              title: 'Done',
              typeLabel: 'Task',
            ),
            isDark: false,
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 3599));
      expect(dismissed, isFalse);
      await tester.pump(const Duration(milliseconds: 401));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    },
  );

  testWidgets('clipped in-app title remains visible for the complete reveal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var dismissed = false;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppNotificationBanner(
          payload: NotificationPayload(
            taskId: 'clipped-title',
            type: NotificationType.taskCompleted,
            title: List.filled(100, 'long task title').join(' '),
            typeLabel: 'Task',
          ),
          isDark: false,
          onDismiss: () => dismissed = true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 5));
    expect(dismissed, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
    expect(dismissed, isFalse);
  });

  // Unit owner: vertical_banner_return.
  // Functional suite mapping: application-shared includes this service test.
  testWidgets(
    'clipped in-app title completes both reveal passes and endpoint pauses before dismissal',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const title =
          'Completed audio separation for the selected recording and saved the generated tracks';
      var dismissed = false;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: InAppNotificationBanner(
            payload: const NotificationPayload(
              taskId: 'full-reveal-cycle',
              type: NotificationType.taskCompleted,
              title: title,
              typeLabel: 'Audio separation',
            ),
            isDark: false,
            onDismiss: () => dismissed = true,
          ),
        ),
      );

      final width = tester.getSize(find.byType(ConstrainedText)).width;
      final naturalText = TextPainter(
        text: const TextSpan(text: title, style: TextStyle(fontSize: 12)),
        textDirection: TextDirection.ltr,
      )..layout();
      final overflow = naturalText.width - width;
      expect(overflow, greaterThan(0), reason: 'fixture title must be clipped');
      final travel = Duration(milliseconds: (overflow / 24 * 1000).round());
      final revealCycle = const Duration(seconds: 5) + travel * 2;
      final oldSinglePassTimeout = Duration(
        milliseconds: 3400 + (overflow / 24 * 1000).ceil(),
      );

      // The former one-pass timeout elapses here, but the title is still on its
      // return trip or endpoint pause and must remain available.
      await tester.pump(
        oldSinglePassTimeout + const Duration(milliseconds: 500),
      );
      expect(dismissed, isFalse);

      final timeUntilFinalPauseEnds = revealCycle -
          oldSinglePassTimeout -
          const Duration(milliseconds: 500);
      await tester.pump(
        timeUntilFinalPauseEnds - const Duration(milliseconds: 100),
      );
      expect(dismissed, isFalse);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);
    },
  );

  testWidgets('a narrower banner viewport extends the clipped-title cycle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const title =
        'Completed audio separation for the selected recording and saved the generated tracks';
    var dismissed = false;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppNotificationBanner(
          payload: const NotificationPayload(
            taskId: 'resized-reveal-cycle',
            type: NotificationType.taskCompleted,
            title: title,
            typeLabel: 'Audio separation',
          ),
          isDark: false,
          onDismiss: () => dismissed = true,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));

    tester.view.physicalSize = const Size(280, 640);
    await tester.pump();
    final width = tester.getSize(find.byType(ConstrainedText)).width;
    final naturalText = TextPainter(
      text: const TextSpan(text: title, style: TextStyle(fontSize: 12)),
      textDirection: TextDirection.ltr,
    )..layout();
    final overflow = naturalText.width - width;
    expect(overflow, greaterThan(0), reason: 'fixture title must stay clipped');
    final travel = Duration(milliseconds: (overflow / 24 * 1000).round());
    final revealCycle = const Duration(seconds: 5) + travel * 2;

    await tester.pump(revealCycle - const Duration(milliseconds: 100));
    expect(dismissed, isFalse);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });

  testWidgets('manual banner dismissal wins an auto-dismiss race', (
    tester,
  ) async {
    var dismissals = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppNotificationBanner(
          payload: const NotificationPayload(
            taskId: 'manual-dismiss',
            type: NotificationType.taskCompleted,
            title: 'Done',
            typeLabel: 'Task',
          ),
          isDark: false,
          onDismiss: () => dismissals++,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(dismissals, 1);
    await tester.pump(const Duration(seconds: 5));
    expect(dismissals, 1);
  });

  testWidgets('banner auto dismissal pauses while the app is hidden', (
    tester,
  ) async {
    var dismissed = false;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppNotificationBanner(
          payload: const NotificationPayload(
            taskId: 'hidden-banner',
            type: NotificationType.taskCompleted,
            title: 'Done',
            typeLabel: 'Task',
          ),
          isDark: false,
          onDismiss: () => dismissed = true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 3));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(seconds: 10));
    expect(dismissed, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(dismissed, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(const Duration(seconds: 10));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    expect(dismissed, isFalse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });

  testWidgets('reduced motion wraps a clipped in-app banner title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final title = List.filled(20, 'long task title').join(' ');
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: InAppNotificationBanner(
            payload: NotificationPayload(
              taskId: 'reduced-motion-title',
              type: NotificationType.taskCompleted,
              title: title,
              typeLabel: 'Task',
            ),
            isDark: false,
            onDismiss: () {},
          ),
        ),
      ),
    );
    final titleWidget = tester.widget<Text>(find.text(title));
    expect(titleWidget.maxLines, isNull);
  });

  testWidgets('updated banner title cancels a stale slide-out dismissal', (
    tester,
  ) async {
    var dismissals = 0;
    Widget banner(String title) => Directionality(
          textDirection: TextDirection.ltr,
          child: InAppNotificationBanner(
            key: const ValueKey('updated-banner'),
            payload: NotificationPayload(
              taskId: 'same-task',
              type: NotificationType.taskCompleted,
              title: title,
              typeLabel: 'Task',
            ),
            isDark: false,
            onDismiss: () => dismissals++,
          ),
        );

    await tester.pumpWidget(banner('Original title'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(banner('Updated title'));
    await tester.pumpAndSettle();

    expect(find.text('Updated title'), findsOneWidget);
    expect(dismissals, 0);
  });

  testWidgets('updated banner status cancels a stale slide-out dismissal', (
    tester,
  ) async {
    var dismissals = 0;
    Widget banner(NotificationType type) => Directionality(
          textDirection: TextDirection.ltr,
          child: InAppNotificationBanner(
            key: const ValueKey('updated-status-banner'),
            payload: NotificationPayload(
              taskId: 'same-task',
              type: type,
              title: 'Same title',
              typeLabel: 'Task',
            ),
            isDark: false,
            onDismiss: () => dismissals++,
          ),
        );

    await tester.pumpWidget(banner(NotificationType.taskFailed));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpWidget(banner(NotificationType.taskCompleted));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(dismissals, 0);
  });

  testWidgets('banner does not schedule dismissal after becoming hidden', (
    tester,
  ) async {
    var dismissed = false;
    tester.binding.addPostFrameCallback((_) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    });
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: InAppNotificationBanner(
          payload: const NotificationPayload(
            taskId: 'hidden-before-layout',
            type: NotificationType.taskCompleted,
            title: 'Done',
            typeLabel: 'Task',
          ),
          isDark: false,
          onDismiss: () => dismissed = true,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(dismissed, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
  });
}
