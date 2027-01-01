import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/services/notification_service.dart';

class _RejectNotificationWriteStore extends InMemorySharedPreferencesStore {
  _RejectNotificationWriteStore.withData(Map<String, Object> data)
      : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.notifications_enabled') return false;
    return super.setValue(valueType, key, value);
  }
}

class _DelayedRejectNotificationWriteStore
    extends InMemorySharedPreferencesStore {
  _DelayedRejectNotificationWriteStore.withData(Map<String, Object> data)
      : super.withData(data);

  final firstWriteStarted = Completer<void>();
  final rejectFirstWrite = Completer<void>();
  var _notificationWrites = 0;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.notifications_enabled' && _notificationWrites++ == 0) {
      firstWriteStarted.complete();
      await rejectFirstWrite.future;
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}

class _DelayedInboxWriteStore extends InMemorySharedPreferencesStore {
  _DelayedInboxWriteStore.withData(Map<String, Object> data)
      : super.withData(data);

  final firstWriteStarted = Completer<void>();
  final releaseFirstWrite = Completer<void>();
  bool blockNextWrite = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.in_app_notification_events_v1' && blockNextWrite) {
      blockNextWrite = false;
      firstWriteStarted.complete();
      await releaseFirstWrite.future;
    }
    return super.setValue(valueType, key, value);
  }
}

class _RejectInboxWriteStore extends InMemorySharedPreferencesStore {
  _RejectInboxWriteStore.withData(Map<String, Object> data)
      : super.withData(data);

  bool rejectInboxWrites = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (rejectInboxWrites && key == 'flutter.in_app_notification_events_v1') {
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}

class _RejectJournalRemovalStore extends InMemorySharedPreferencesStore {
  _RejectJournalRemovalStore.withData(Map<String, Object> data)
      : super.withData(data);

  @override
  Future<bool> remove(String key) async {
    if (key == 'flutter.in_app_notification_read_txn_v1') return false;
    return super.remove(key);
  }
}

NotificationPayload _notification(String eventId, String taskId) =>
    NotificationPayload(
      eventId: eventId,
      taskId: taskId,
      type: NotificationType.taskCompleted,
      title: 'Task $taskId completed',
      typeLabel: 'OCR',
      createdAt: DateTime.utc(2026, 2, 1),
      error: 'private path /Users/example/result.txt',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('visible chat pages remove only their own conversation', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final owners =
        container.read(visibleChatConversationOwnersProvider.notifier);
    final firstPage = Object();
    final secondPage = Object();

    owners.set(firstPage, 'conversation-one');
    owners.set(secondPage, 'conversation-two');
    expect(
      container.read(visibleChatConversationIdsProvider),
      {'conversation-one', 'conversation-two'},
    );

    owners.set(firstPage, null);

    expect(
      container.read(visibleChatConversationIdsProvider),
      {'conversation-two'},
    );
  });

  test('task visibility only signals the first frame of each visible period',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      setTaskResultVisibility(
        container,
        NotificationSource.backgroundTask,
        'task-42',
        visible: true,
      ),
      isTrue,
    );
    expect(
      setTaskResultVisibility(
        container,
        NotificationSource.backgroundTask,
        'task-42',
        visible: true,
      ),
      isFalse,
    );
    expect(
      setTaskResultVisibility(
        container,
        NotificationSource.backgroundTask,
        'task-42',
        visible: false,
      ),
      isFalse,
    );
    expect(
      setTaskResultVisibility(
        container,
        NotificationSource.backgroundTask,
        'task-42',
        visible: true,
      ),
      isTrue,
    );
  });

  test(
    'rejected setting write throws and keeps the previous provider value',
    () async {
      SharedPreferences.setMockInitialValues({'notifications_enabled': true});
      SharedPreferencesStorePlatform.instance =
          _RejectNotificationWriteStore.withData({
        'flutter.notifications_enabled': true,
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(notificationSettingsProvider.notifier).load();

      await expectLater(
        container.read(notificationSettingsProvider.notifier).setEnabled(false),
        throwsA(isA<StateError>()),
      );

      expect(container.read(notificationSettingsProvider), isTrue);
      expect(await NotificationService().isEnabled, isTrue);
    },
  );

  test(
    'successful setting write updates persisted and provider values',
    () async {
      SharedPreferences.setMockInitialValues({'notifications_enabled': false});

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(notificationSettingsProvider.notifier).load();
      await container
          .read(notificationSettingsProvider.notifier)
          .setEnabled(true);

      expect(container.read(notificationSettingsProvider), isTrue);
      expect(await NotificationService().isEnabled, isTrue);
    },
  );

  test(
    'a failed pending write stays hidden from reads and later successful saves',
    () async {
      SharedPreferences.setMockInitialValues({'notifications_enabled': false});
      final store = _DelayedRejectNotificationWriteStore.withData({
        'flutter.notifications_enabled': false,
      });
      SharedPreferencesStorePlatform.instance = store;

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(notificationSettingsProvider.notifier).load();

      final failedSave = container
          .read(notificationSettingsProvider.notifier)
          .setEnabled(false);
      await store.firstWriteStarted.future;
      var readCompleted = false;
      final readWhileSaving = NotificationService().isEnabled.then((value) {
        readCompleted = true;
        return value;
      });
      final successfulSave = container
          .read(notificationSettingsProvider.notifier)
          .setEnabled(true);
      await Future<void>.delayed(Duration.zero);
      expect(readCompleted, isFalse);
      store.rejectFirstWrite.complete();

      await expectLater(failedSave, throwsA(isA<StateError>()));
      expect(await readWhileSaving, isFalse);
      await successfulSave;

      expect(container.read(notificationSettingsProvider), isTrue);
      expect(await NotificationService().isEnabled, isTrue);
    },
  );

  test(
    'legacy notification preference migrates to independent channels',
    () async {
      SharedPreferences.setMockInitialValues({'notifications_enabled': true});

      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(notificationSettingsProvider.notifier).load();
      await container.read(inAppNotificationsEnabledProvider.notifier).load();

      expect(container.read(notificationSettingsProvider), isTrue);
      expect(container.read(inAppNotificationsEnabledProvider), isTrue);
      expect(await NotificationService().isInAppEnabled, isTrue);
      expect(await NotificationService().isEnabled, isTrue);

      await container
          .read(inAppNotificationsEnabledProvider.notifier)
          .setEnabled(false);
      expect(await NotificationService().isInAppEnabled, isFalse);
      expect(await NotificationService().isEnabled, isTrue);
    },
  );

  test(
    'notification inbox persists stable events and removes duplicates',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final inbox = container.read(notificationInboxProvider.notifier);

      await inbox.add(_notification('task-a:completed:100', 'task-a'));
      await inbox.add(_notification('task-a:completed:100', 'task-a'));

      expect(container.read(notificationInboxProvider), hasLength(1));
      final prefs = await SharedPreferences.getInstance();
      final encoded = prefs.getString('in_app_notification_events_v1')!;
      expect(encoded, contains('task-a:completed:100'));
      expect(encoded, isNot(contains('/Users/example')));
    },
  );

  test('queued arrival after mark-all-read remains unread', () async {
    SharedPreferences.setMockInitialValues({});
    final store = _DelayedInboxWriteStore.withData({});
    SharedPreferencesStorePlatform.instance = store;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);

    await inbox.add(_notification('task-a:completed:100', 'task-a'));
    store.blockNextWrite = true;
    final markAll = inbox.markAllRead();
    await store.firstWriteStarted.future;
    final arrival = inbox.add(_notification('task-b:failed:200', 'task-b'));
    store.releaseFirstWrite.complete();

    await markAll;
    await arrival;
    expect(
      container.read(notificationInboxProvider).map((item) => item.eventId),
      ['task-b:failed:200'],
    );
    expect(
      container
          .read(notificationReadArchiveProvider)
          .map((item) => item.eventId),
      ['task-a:completed:100'],
    );
  });

  test('failed inbox write does not leave a read archive record', () async {
    SharedPreferences.setMockInitialValues({});
    final store = _RejectInboxWriteStore.withData({});
    SharedPreferencesStorePlatform.instance = store;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(_notification('event-to-read', 'task-to-read'));
    store.rejectInboxWrites = true;

    await expectLater(inbox.markRead('event-to-read'), throwsStateError);

    expect(container.read(notificationInboxProvider), hasLength(1));
    expect(container.read(notificationReadArchiveProvider), isEmpty);
    expect(
      (await store.getAll())
          .containsKey('flutter.in_app_notification_read_archive_v1'),
      isFalse,
    );
  });

  test('startup replays an interrupted read transaction before loading',
      () async {
    final inboxSnapshot =
        jsonEncode([_notification('pending-read', 'task-1').toJson()]);
    final archiveSnapshot = jsonEncode([
      {
        'eventId': 'pending-read',
        'source': 'backgroundTask',
        'targetId': 'task-1',
        'succeeded': true,
        'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
      },
    ]);
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': inboxSnapshot,
      'in_app_notification_read_archive_v1': '[]',
      'in_app_notification_read_txn_v1': jsonEncode({
        'inbox': '[]',
        'archive': archiveSnapshot,
      }),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(notificationInboxProvider.notifier).load();

    expect(container.read(notificationInboxProvider), isEmpty);
    expect(
      container.read(notificationReadArchiveProvider).single.eventId,
      'pending-read',
    );
    expect(
      (await SharedPreferences.getInstance())
          .containsKey('in_app_notification_read_txn_v1'),
      isFalse,
    );
  });

  test('clearing resolves a pending read transaction before removing history',
      () async {
    final archiveSnapshot = jsonEncode([
      {
        'eventId': 'pending-read',
        'source': 'backgroundTask',
        'targetId': 'task-1',
        'succeeded': true,
        'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
      },
    ]);
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1':
          jsonEncode([_notification('pending-read', 'task-1').toJson()]),
      'in_app_notification_read_archive_v1': '[]',
      'in_app_notification_read_txn_v1': jsonEncode({
        'inbox': '[]',
        'archive': archiveSnapshot,
      }),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(notificationReadArchiveProvider.notifier).clear();

    final prefs = await SharedPreferences.getInstance();
    expect(container.read(notificationReadArchiveProvider), isEmpty);
    expect(prefs.getString('in_app_notification_read_archive_v1'), '[]');
    expect(prefs.containsKey('in_app_notification_read_txn_v1'), isFalse);
    expect(prefs.getString('in_app_notification_events_v1'), '[]');
  });

  test('clear does not proceed when a pending journal cannot be removed',
      () async {
    SharedPreferences.setMockInitialValues({});
    final archiveSnapshot = jsonEncode([
      {
        'eventId': 'pending-read',
        'source': 'backgroundTask',
        'targetId': 'task-1',
        'succeeded': true,
        'readAt': DateTime.utc(2026, 2, 1).millisecondsSinceEpoch,
      },
    ]);
    final store = _RejectJournalRemovalStore.withData({
      'flutter.in_app_notification_events_v1': '[]',
      'flutter.in_app_notification_read_archive_v1': '[]',
      'flutter.in_app_notification_read_txn_v1': jsonEncode({
        'inbox': '[]',
        'archive': archiveSnapshot,
      }),
    });
    SharedPreferencesStorePlatform.instance = store;
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await expectLater(
      container.read(notificationReadArchiveProvider.notifier).clear(),
      throwsStateError,
    );
    expect(
      jsonDecode(
        (await store.getAll())['flutter.in_app_notification_read_archive_v1']!
            as String,
      ),
      hasLength(1),
    );
  });

  test('marking read archives minimal metadata and clear removes it', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    final payload = _notification('archive-event', 'archive-task');
    await inbox.add(payload);

    await inbox.markRead(payload.eventId);

    final archive = container.read(notificationReadArchiveProvider);
    expect(archive, hasLength(1));
    expect(archive.single.eventId, payload.eventId);
    expect(archive.single.targetId, payload.targetId);
    expect(archive.single.source, payload.source);
    expect(archive.single.succeeded, isTrue);
    final stored = (await SharedPreferences.getInstance())
        .getString('in_app_notification_read_archive_v1')!;
    expect(stored, isNot(contains(payload.title)));
    expect(stored, isNot(contains(payload.error!)));

    await container.read(notificationReadArchiveProvider.notifier).clear();
    expect(container.read(notificationReadArchiveProvider), isEmpty);
  });

  test('archive rejects paths and URLs as notification identifiers', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    final payload = NotificationPayload(
      eventId: 'https://example.test/private',
      targetId: '/private/task-result.txt',
      type: NotificationType.taskFailed,
      title: 'Private file task',
      typeLabel: 'OCR',
      error: '/private/task-result.txt',
    );
    await inbox.add(payload);

    await inbox.markRead(payload.eventId);

    expect(container.read(notificationReadArchiveProvider), isEmpty);
    final stored = (await SharedPreferences.getInstance())
        .getString('in_app_notification_read_archive_v1');
    expect(jsonDecode(stored!), isEmpty);
  });

  test('read archive prunes targets that no longer exist', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    final payload = _notification('deleted-event', 'deleted-task');
    await inbox.add(payload);
    await inbox.markRead(payload.eventId);

    await inbox.retainTargetsBySource({
      NotificationSource.backgroundTask: <String>{},
      NotificationSource.synthesis: <String>{},
      NotificationSource.catCatch: <String>{},
      NotificationSource.taskFlow: <String>{},
      NotificationSource.conversation: <String>{},
    });

    expect(container.read(notificationReadArchiveProvider), isEmpty);
  });

  test('archive does not backfill unread rows and retains only latest 100',
      () async {
    final rows = List.generate(
      101,
      (index) => NotificationPayload(
        eventId: 'event-$index',
        targetId: 'task-$index',
        type: NotificationType.taskCompleted,
        title: 'Task $index completed',
        typeLabel: 'OCR',
        createdAt: DateTime.utc(2026, 2, 1).add(Duration(seconds: index)),
      ).toJson(),
    );
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': jsonEncode(rows),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);

    await inbox.load();
    expect(container.read(notificationReadArchiveProvider), isEmpty);
    await inbox.markAllRead();

    final archive = container.read(notificationReadArchiveProvider);
    expect(archive, hasLength(100));
    expect(archive.map((item) => item.eventId), contains('event-100'));
    expect(archive.map((item) => item.eventId), isNot(contains('event-0')));
  });

  test('arrival during inbox pruning survives load persistence', () async {
    final kept = _notification('kept:completed:100', 'kept');
    final removed = _notification('removed:completed:200', 'removed');
    final initialJson = jsonEncode([kept.toJson(), removed.toJson()]);
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': initialJson,
    });
    final store = _DelayedInboxWriteStore.withData({
      'flutter.in_app_notification_events_v1': initialJson,
    });
    store.blockNextWrite = true;
    SharedPreferencesStorePlatform.instance = store;

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);

    final loading = inbox.load(validTaskIds: {'kept'});
    await store.firstWriteStarted.future;
    final arrival = inbox.add(_notification('new:failed:300', 'new'));
    await Future<void>.delayed(Duration.zero);
    store.releaseFirstWrite.complete();

    await loading;
    await arrival;

    final persisted = jsonDecode(
      (await store.getAll())['flutter.in_app_notification_events_v1']!
          as String,
    ) as List;
    expect(persisted.whereType<Map>().map((row) => row['eventId']), [
      'new:failed:300',
      'kept:completed:100',
    ]);
  });

  test('load prunes deleted conversation notification targets', () async {
    final kept = NotificationPayload(
      eventId: 'kept-reply',
      source: NotificationSource.conversation,
      targetId: 'kept-chat',
      type: NotificationType.taskCompleted,
      title: 'Assistant replied',
      typeLabel: 'Chat',
      createdAt: DateTime.utc(2026, 2, 1),
    );
    final deleted = NotificationPayload(
      eventId: 'deleted-reply',
      source: NotificationSource.conversation,
      targetId: 'deleted-chat',
      type: NotificationType.taskCompleted,
      title: 'Assistant replied',
      typeLabel: 'Chat',
      createdAt: DateTime.utc(2026, 2, 2),
    );
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1':
          jsonEncode([kept.toJson(), deleted.toJson()]),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);

    await inbox.load(
      validTargetsBySource: {
        NotificationSource.conversation: {'kept-chat'},
      },
    );

    expect(
        container.read(notificationInboxProvider).map((item) => item.targetId),
        ['kept-chat']);
  });

  test('read and deleted tasks are removed from the persisted inbox', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(_notification('task-a:completed:100', 'task-a'));
    await inbox.add(_notification('task-b:failed:200', 'task-b'));

    await inbox.markRead('task-a:completed:100');
    await inbox.retainTaskIds({'task-b'});

    expect(
      container.read(notificationInboxProvider).map((item) => item.taskId),
      ['task-b'],
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('in_app_notification_events_v1'),
      isNot(contains('task-a:completed:100')),
    );
  });

  test('background pruning preserves typed non-background events', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(_notification('backgroundTask:task-a:completed', 'task-a'));
    await inbox.add(NotificationPayload(
      eventId: 'conversation:task-a:completed',
      source: NotificationSource.conversation,
      targetId: 'task-a',
      type: NotificationType.taskCompleted,
      title: 'Conversation finished',
      typeLabel: 'Conversation',
    ));

    await inbox.retainTaskIds({'some-other-background-task'});

    expect(container.read(notificationInboxProvider).map((e) => e.eventId),
        ['conversation:task-a:completed']);
  });

  test('source-scoped pruning removes deleted synthesis and CatCatch targets',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(NotificationPayload(
      eventId: 'tts-run-1',
      source: NotificationSource.synthesis,
      targetId: 'tts-task',
      type: NotificationType.taskCompleted,
      title: 'Speech',
      typeLabel: 'TTS',
    ));
    await inbox.add(NotificationPayload(
      eventId: 'download-run-1',
      source: NotificationSource.catCatch,
      targetId: 'download-task',
      type: NotificationType.taskFailed,
      title: 'Download',
      typeLabel: 'CatCatch',
    ));

    await inbox.retainTargetsBySource({
      NotificationSource.synthesis: {'another-task'},
      NotificationSource.catCatch: {'download-task'},
    });

    expect(
      container.read(notificationInboxProvider).map((event) => event.eventId),
      ['download-run-1'],
    );
  });

  test('restore drops stale typed targets and cancels their system notice',
      () async {
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': jsonEncode([
        {
          'eventId': 'deleted-download:failed:1',
          'source': NotificationSource.catCatch.name,
          'targetId': 'deleted-download',
          'type': NotificationType.taskFailed.name,
          'title': 'Download failed',
          'typeLabel': 'CatCatch',
          'createdAt': 1000,
        },
      ]),
      'system_notification_event_ids_v1': jsonEncode({
        '${NotificationSource.catCatch.name}:deleted-download:failed:1': 71,
      }),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(notificationInboxProvider.notifier).load(
      validTargetsBySource: {
        NotificationSource.backgroundTask: {},
        NotificationSource.synthesis: {},
        NotificationSource.catCatch: {},
      },
    );

    expect(container.read(notificationInboxProvider), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('legacy payloads restore as background task identities', () async {
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': jsonEncode([
        {
          'eventId': 'legacy:completed:1',
          'taskId': 'legacy',
          'type': 'taskCompleted',
          'title': 'Legacy task',
          'typeLabel': 'OCR',
          'createdAt': 1000,
        }
      ]),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(notificationInboxProvider.notifier).load(
      validTaskIds: {'legacy'},
    );

    final restored = container.read(notificationInboxProvider).single;
    expect(restored.source, NotificationSource.backgroundTask);
    expect(restored.targetId, 'legacy');
    expect(restored.taskId, 'legacy');
    final legacyTap = NotificationTapTarget.fromJson({
      'eventId': 'legacy:completed:1',
      'taskId': 'legacy',
    });
    expect(legacyTap.source, NotificationSource.backgroundTask);
    expect(legacyTap.targetId, 'legacy');
  });

  test('colliding event IDs remain source scoped for reads', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(_notification('same-event', 'task-a'));
    await inbox.add(NotificationPayload(
      eventId: 'same-event',
      source: NotificationSource.conversation,
      targetId: 'task-a',
      type: NotificationType.taskCompleted,
      title: 'Conversation',
      typeLabel: 'Conversation',
    ));

    expect(container.read(notificationInboxProvider), hasLength(2));
    await inbox.markRead('same-event',
        source: NotificationSource.backgroundTask);

    final remaining = container.read(notificationInboxProvider).single;
    expect(remaining.source, NotificationSource.conversation);
  });

  test('a new run replaces the stale event for its source and target',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(NotificationPayload(
      eventId: 'flow-1:failed:1',
      source: NotificationSource.taskFlow,
      targetId: 'flow-1',
      type: NotificationType.taskFailed,
      title: 'TaskFlow failed',
      typeLabel: 'TaskFlow',
      createdAt: DateTime.utc(2026, 2, 1),
    ));
    await inbox.add(NotificationPayload(
      eventId: 'flow-1:completed:2',
      source: NotificationSource.taskFlow,
      targetId: 'flow-1',
      type: NotificationType.taskCompleted,
      title: 'TaskFlow completed',
      typeLabel: 'TaskFlow',
      createdAt: DateTime.utc(2026, 2, 2),
    ));

    final remaining = container.read(notificationInboxProvider);
    expect(remaining, hasLength(1));
    expect(remaining.single.eventId, 'flow-1:completed:2');
  });

  test('removing a visible target clears its events by source and target',
      () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(NotificationPayload(
      eventId: 'flow-1:failed:1',
      source: NotificationSource.taskFlow,
      targetId: 'flow-1',
      type: NotificationType.taskFailed,
      title: 'TaskFlow failed',
      typeLabel: 'TaskFlow',
    ));
    await inbox.add(NotificationPayload(
      eventId: 'other:failed:1',
      source: NotificationSource.backgroundTask,
      targetId: 'flow-1',
      type: NotificationType.taskFailed,
      title: 'Background task failed',
      typeLabel: 'OCR',
    ));

    await inbox.removeTarget(NotificationSource.taskFlow, 'flow-1');

    final remaining = container.read(notificationInboxProvider);
    expect(remaining, hasLength(1));
    expect(remaining.single.source, NotificationSource.backgroundTask);
  });

  test('viewing a task result cancels its OS-only notification', () async {
    SharedPreferences.setMockInitialValues({
      'system_notification_event_ids_v1': jsonEncode({
        '@target:conversation:conversation-42': 142,
      }),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);

    markTaskNotificationsRead(
      container,
      NotificationSource.conversation,
      'conversation-42',
    );
    await Future<void>.delayed(Duration.zero);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('viewing a task target clears its inbox rows and OS-only alert',
      () async {
    SharedPreferences.setMockInitialValues({
      'system_notification_event_ids_v1': jsonEncode({
        'conversation:os-only-reply': 142,
        '@target:conversation:conversation-42': 142,
      }),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.add(const NotificationPayload(
      eventId: 'inbox-reply',
      source: NotificationSource.conversation,
      targetId: 'conversation-42',
      type: NotificationType.taskCompleted,
      title: 'Assistant replied',
      typeLabel: 'Conversation',
    ));

    markTaskNotificationsRead(
      container,
      NotificationSource.conversation,
      'conversation-42',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(container.read(notificationInboxProvider), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('pruning deleted targets cancels OS-only alerts without inbox rows',
      () async {
    SharedPreferences.setMockInitialValues({
      'system_notification_event_ids_v1': jsonEncode({
        '@target:synthesis:deleted-task': 143,
      }),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container
        .read(notificationInboxProvider.notifier)
        .retainTargetsBySource({
      NotificationSource.synthesis: <String>{},
    });

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('target pruning still cancels OS alerts if inbox persistence fails',
      () async {
    final stale = NotificationPayload(
      eventId: 'stale-task-event',
      source: NotificationSource.backgroundTask,
      targetId: 'deleted-task',
      type: NotificationType.taskCompleted,
      title: 'Private task title',
      typeLabel: 'Private type',
    );
    final inboxJson = jsonEncode([stale.toJson()]);
    final systemIdsJson = jsonEncode({
      'backgroundTask:stale-task-event': 144,
      '@target:backgroundTask:deleted-task': 144,
    });
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': inboxJson,
      'system_notification_event_ids_v1': systemIdsJson,
    });
    final store = _RejectInboxWriteStore.withData({
      'flutter.in_app_notification_events_v1': inboxJson,
      'flutter.system_notification_event_ids_v1': systemIdsJson,
    });
    SharedPreferencesStorePlatform.instance = store;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final inbox = container.read(notificationInboxProvider.notifier);
    await inbox.load();
    store.rejectInboxWrites = true;

    await expectLater(
      inbox.retainTargetsBySource({
        NotificationSource.backgroundTask: <String>{},
      }),
      throwsStateError,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('system_notification_event_ids_v1'), isNull);
  });

  test('restoration enforces the 100 item inbox bound', () async {
    final rows = List.generate(
      105,
      (index) => NotificationPayload(
        eventId: 'task-$index:completed:$index',
        taskId: 'task-$index',
        type: NotificationType.taskCompleted,
        title: 'Task $index',
        typeLabel: 'OCR',
        createdAt: DateTime.utc(2026, 2, 1).add(Duration(milliseconds: index)),
      ).toJson(),
    );
    SharedPreferences.setMockInitialValues({
      'in_app_notification_events_v1': jsonEncode(rows),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container.read(notificationInboxProvider.notifier).load();

    final restored = container.read(notificationInboxProvider);
    expect(restored, hasLength(100));
    expect(restored.first.taskId, 'task-104');
    final prefs = await SharedPreferences.getInstance();
    final persisted = jsonDecode(
      prefs.getString('in_app_notification_events_v1')!,
    ) as List;
    expect(persisted, hasLength(100));
  });
}
