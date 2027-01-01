import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Provider, ProviderContainer;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/notification_service.dart';

// ============================================================================
// Persisted in-app notification inbox and overlay requests
// ============================================================================

const _notificationInboxKey = 'in_app_notification_events_v1';
const _notificationReadArchiveKey = 'in_app_notification_read_archive_v1';
const _notificationReadTransactionKey = 'in_app_notification_read_txn_v1';

final notificationReadArchiveProvider = StateNotifierProvider<
    NotificationReadArchiveNotifier, List<NotificationReadRecord>>(
  (ref) => NotificationReadArchiveNotifier(),
);

@immutable
class NotificationReadRecord {
  const NotificationReadRecord({
    required this.eventId,
    required this.source,
    required this.targetId,
    required this.succeeded,
    required this.readAt,
  });

  final String eventId;
  final NotificationSource source;
  final String targetId;
  final bool succeeded;
  final DateTime readAt;

  String get identityKey => '${source.name}:$eventId';

  Map<String, Object?> toJson() => {
        'eventId': eventId,
        'source': source.name,
        'targetId': targetId,
        'succeeded': succeeded,
        'readAt': readAt.millisecondsSinceEpoch,
      };

  static NotificationReadRecord? fromJson(Object? value) {
    if (value is! Map) return null;
    final eventId = value['eventId'];
    final sourceName = value['source'];
    final targetId = value['targetId'];
    final succeeded = value['succeeded'];
    final readAt = value['readAt'];
    final source =
        NotificationSource.values.where((item) => item.name == sourceName);
    if (eventId is! String ||
        !_isArchiveId(eventId) ||
        targetId is! String ||
        !_isArchiveId(targetId) ||
        sourceName is! String ||
        source.isEmpty ||
        source.single == NotificationSource.unknown ||
        succeeded is! bool ||
        readAt is! int) {
      return null;
    }
    return NotificationReadRecord(
      eventId: eventId,
      source: source.single,
      targetId: targetId,
      succeeded: succeeded,
      readAt: DateTime.fromMillisecondsSinceEpoch(readAt),
    );
  }
}

bool _isArchiveId(String value) =>
    value.length <= 512 && RegExp(r'^[-A-Za-z0-9._:]+$').hasMatch(value);

class NotificationReadArchiveNotifier
    extends StateNotifier<List<NotificationReadRecord>> {
  NotificationReadArchiveNotifier() : super(const []);

  Future<void> _mutationQueue = Future<void>.value();

  Future<void> load() => _enqueue(() async {
        await _recoverPendingTransaction();
        final prefs = await SharedPreferences.getInstance();
        final encoded = prefs.getString(_notificationReadArchiveKey);
        final records = <NotificationReadRecord>[];
        final seen = <String>{};
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (decoded is List) {
              for (final row in decoded) {
                final record = NotificationReadRecord.fromJson(row);
                if (record != null && seen.add(record.identityKey)) {
                  records.add(record);
                }
              }
            }
          } catch (_) {
            // A malformed archive should not prevent the notification page opening.
          }
        }
        records.sort((a, b) => b.readAt.compareTo(a.readAt));
        state = List.unmodifiable(records.take(100));
        if (encoded != null &&
            encoded !=
                jsonEncode(state.map((item) => item.toJson()).toList())) {
          await _persist(state);
        }
      });

  Future<bool> clear() => _enqueue(() async {
        final recoveredPendingTransaction = await _recoverPendingTransaction();
        await _persist(const []);
        state = const [];
        return recoveredPendingTransaction;
      });

  Future<void> retainTargetsBySource(
    Map<NotificationSource, Set<String>> validTargets,
  ) =>
      _enqueue(() async {
        final next = state
            .where((item) =>
                validTargets[item.source]?.contains(item.targetId) ?? false)
            .toList(growable: false);
        if (next.length == state.length) return;
        await _persist(next);
        state = List.unmodifiable(next);
      });

  Future<void> recordBatchAfterInboxWrite(
    Iterable<NotificationReadRecord> records,
    List<NotificationPayload> nextInbox,
  ) =>
      _enqueue(() async {
        final merged = <String, NotificationReadRecord>{
          for (final item in records) item.identityKey: item,
          for (final item in state) item.identityKey: item,
        };
        final next = merged.values.toList()
          ..sort((a, b) => b.readAt.compareTo(a.readAt));
        final bounded =
            List<NotificationReadRecord>.unmodifiable(next.take(100));
        final prefs = await SharedPreferences.getInstance();
        final previousInbox = prefs.getString(_notificationInboxKey);
        final previousArchive = prefs.getString(_notificationReadArchiveKey);
        final inboxJson =
            jsonEncode(nextInbox.map((item) => item.toJson()).toList());
        final archiveJson =
            jsonEncode(bounded.map((item) => item.toJson()).toList());
        final journalJson = jsonEncode({
          'inbox': inboxJson,
          'archive': archiveJson,
        });
        if (!await prefs.setString(
            _notificationReadTransactionKey, journalJson)) {
          throw StateError(
              'Could not prepare the notification read transaction.');
        }
        try {
          await _writeString(prefs, _notificationReadArchiveKey, archiveJson);
          await _writeString(prefs, _notificationInboxKey, inboxJson);
          await _removeJournal(prefs);
        } catch (error) {
          try {
            await _writeString(
              prefs,
              _notificationReadArchiveKey,
              previousArchive,
            );
            await _writeString(prefs, _notificationInboxKey, previousInbox);
            await _removeJournal(prefs);
          } catch (_) {
            // Keep the journal so the next archive load can finish the commit.
          }
          rethrow;
        }
        state = bounded;
      });

  Future<bool> _recoverPendingTransaction() async {
    final prefs = await SharedPreferences.getInstance();
    final journal = prefs.getString(_notificationReadTransactionKey);
    if (journal == null) return false;
    final decoded = jsonDecode(journal);
    if (decoded is! Map ||
        decoded['inbox'] is! String ||
        decoded['archive'] is! String) {
      await _removeJournal(prefs);
      return false;
    }
    await _writeString(
        prefs, _notificationInboxKey, decoded['inbox'] as String);
    await _writeString(
        prefs, _notificationReadArchiveKey, decoded['archive'] as String);
    await _removeJournal(prefs);
    return true;
  }

  Future<void> _removeJournal(SharedPreferences prefs) async {
    if (!await prefs.remove(_notificationReadTransactionKey)) {
      throw StateError('Could not finish the notification read transaction.');
    }
  }

  Future<void> _writeString(
    SharedPreferences prefs,
    String key,
    String? value,
  ) async {
    final success = value == null
        ? await prefs.remove(key)
        : await prefs.setString(key, value);
    if (!success) throw StateError('Could not persist notification state.');
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final previous = _mutationQueue.catchError((_) {});
    final result = previous.then((_) => action());
    _mutationQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> _persist(List<NotificationReadRecord> records) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _notificationReadArchiveKey,
      jsonEncode(records.map((item) => item.toJson()).toList()),
    )) {
      throw StateError('Could not persist the notification read archive.');
    }
  }
}

final notificationInboxProvider =
    StateNotifierProvider<NotificationInboxNotifier, List<NotificationPayload>>(
  (ref) => NotificationInboxNotifier(
    ref.read(notificationReadArchiveProvider.notifier),
  ),
);

/// Incremented only for foreground events. Restored unread items appear as a
/// ball and do not replay their original island entrance on every launch.
final notificationAnnouncementProvider = StateProvider<int>((ref) => 0);

class NotificationAnnouncement {
  final NotificationPayload payload;
  final DateTime receivedAt;

  const NotificationAnnouncement({
    required this.payload,
    required this.receivedAt,
  });
}

/// The exact foreground event associated with the announcement counter.
final notificationAnnouncementPayloadProvider =
    StateProvider<NotificationAnnouncement?>((ref) => null);

/// NotificationService's foreground callback, scoped to the receiving inbox.
/// The debug lab uses the same delivery path in its isolated container.
final notificationAnnouncerProvider =
    Provider<void Function(NotificationPayload)>(
      (ref) => (payload) {
        ref
            .read(notificationAnnouncementPayloadProvider.notifier)
            .state = NotificationAnnouncement(
          payload: payload,
          receivedAt: DateTime.now(),
        );
        final provider = notificationAnnouncementProvider.notifier;
        ref.read(provider).state++;
      },
    );

/// Settings preview state is kept outside the inbox so sample data can never
/// be persisted or accidentally invoke a task action.
final notificationPreviewProvider = StateProvider<bool>((ref) => false);

/// The debug lab has its own overlay. Keep the app overlay mounted behind it.
final notificationLabVisibleProvider = StateProvider<bool>((ref) => false);

/// A task-list action can ask the app-shell overlay to open its banner.
final notificationBannerRequestProvider = StateProvider<int>((ref) => 0);

/// Becomes true after startup restores every task source and loads the inbox.
/// Until then, source pruning and cold-start notification routing wait.
final taskNotificationTargetsReadyProvider =
    StateProvider<bool>((ref) => false);

/// Task results that are expanded and actually intersecting the visible list.
final visibleTaskResultTargetsProvider =
    StateProvider<Set<String>>((ref) => const <String>{});

/// Each retained chat page owns its registration so one route cannot clear
/// another route's visibility when it is covered or disposed.
final visibleChatConversationOwnersProvider = StateNotifierProvider<
    VisibleChatConversationOwnersNotifier, Map<Object, String>>(
  (ref) => VisibleChatConversationOwnersNotifier(),
);

/// Conversation IDs whose owning chat page is currently visible.
final visibleChatConversationIdsProvider = Provider<Set<String>>((ref) =>
    Set<String>.unmodifiable(
        ref.watch(visibleChatConversationOwnersProvider).values));

class VisibleChatConversationOwnersNotifier
    extends StateNotifier<Map<Object, String>> {
  VisibleChatConversationOwnersNotifier() : super(const {});

  void set(Object owner, String? conversationId) {
    final previous = state[owner];
    if (previous == conversationId &&
        (conversationId != null || !state.containsKey(owner))) {
      return;
    }

    final next = Map<Object, String>.of(state);
    if (conversationId == null) {
      next.remove(owner);
    } else {
      next[owner] = conversationId;
    }
    state = Map<Object, String>.unmodifiable(next);
  }
}

String notificationTargetVisibilityKey(
  NotificationSource source,
  String targetId,
) =>
    '${source.name}:$targetId';

bool setTaskResultVisibility(
  ProviderContainer container,
  NotificationSource source,
  String targetId, {
  required bool visible,
}) {
  final key = notificationTargetVisibilityKey(source, targetId);
  final current = container.read(visibleTaskResultTargetsProvider);
  final becameVisible = visible && !current.contains(key);
  final next = Set<String>.of(current);
  if (visible) {
    next.add(key);
  } else {
    next.remove(key);
  }
  if (next.length != current.length || !next.containsAll(current)) {
    container.read(visibleTaskResultTargetsProvider.notifier).state = next;
  }
  return becameVisible;
}

void markTaskNotificationsRead(
  ProviderContainer container,
  NotificationSource source,
  String targetId,
) {
  final inbox = container.read(notificationInboxProvider.notifier);
  for (final event in container.read(notificationInboxProvider)) {
    if (event.source == source && event.targetId == targetId) {
      unawaited(inbox
          .markRead(event.eventId, source: source)
          .catchError((Object _) {}));
    }
  }
  unawaited(NotificationService()
      .cancelSystemNotificationsForTarget(source, targetId)
      .catchError((Object _) {}));
}

class NotificationInboxNotifier
    extends StateNotifier<List<NotificationPayload>> {
  NotificationInboxNotifier(this._archive) : super(const []);

  final NotificationReadArchiveNotifier _archive;

  Future<void> _mutationQueue = Future<void>.value();

  Future<void> load({
    Set<String>? validTaskIds,
    Map<NotificationSource, Set<String>>? validTargetsBySource,
  }) =>
      _enqueue(() async {
        await _archive.load();
        final prefs = await SharedPreferences.getInstance();
        final encoded = prefs.getString(_notificationInboxKey);
        final restored = <NotificationPayload>[];
        final invalidTargets = <NotificationPayload>[];
        final eventIds = <String>{};
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (decoded is List) {
              for (final row in decoded) {
                if (row is! Map) continue;
                try {
                  final payload = NotificationPayload.fromJson(
                    Map<String, dynamic>.from(row),
                  );
                  if (payload.eventId.isEmpty ||
                      !eventIds.add(payload.identityKey)) {
                    continue;
                  }
                  if (!_hasValidTarget(
                    payload,
                    validTaskIds,
                    validTargetsBySource,
                  )) {
                    invalidTargets.add(payload);
                    continue;
                  }
                  restored.add(payload);
                } catch (_) {
                  // Drop only malformed rows; other unread events remain usable.
                }
              }
            }
          } catch (_) {
            // A damaged inbox must not block startup or task restoration.
          }
        }
        state = List.unmodifiable(_newestFirst(restored).take(100));
        if (state.length != (encoded == null ? 0 : _decodedRowCount(encoded))) {
          await _persist(state);
        }
        await _cancelSystemNotifications(invalidTargets);
        if (validTargetsBySource != null) {
          await _archive.retainTargetsBySource(validTargetsBySource);
        }
      });

  bool _hasValidTarget(
    NotificationPayload payload,
    Set<String>? validTaskIds,
    Map<NotificationSource, Set<String>>? validTargetsBySource,
  ) {
    final sourceTargets = validTargetsBySource?[payload.source];
    if (sourceTargets != null) return sourceTargets.contains(payload.targetId);
    return payload.source != NotificationSource.backgroundTask ||
        validTaskIds == null ||
        validTaskIds.contains(payload.targetId);
  }

  Future<void> retainTargetsBySource(
    Map<NotificationSource, Set<String>> validTargets,
  ) =>
      _enqueue(() async {
        try {
          final removed = state.where((item) {
            final ids = validTargets[item.source];
            return ids != null && !ids.contains(item.targetId);
          }).toList(growable: false);
          if (removed.isNotEmpty) {
            final removedKeys = removed.map((item) => item.identityKey).toSet();
            final next = state
                .where((item) => !removedKeys.contains(item.identityKey))
                .toList(growable: false);
            await _persist(next);
            state = List.unmodifiable(next);
            await _cancelSystemNotifications(removed);
          }
        } finally {
          try {
            await _archive.retainTargetsBySource(validTargets);
          } finally {
            // OS-only notices must still be pruned if either store fails.
            await NotificationService()
                .retainSystemNotificationTargetsBySource(validTargets);
          }
        }
      });

  Future<void> removeTarget(
    NotificationSource source,
    String targetId, {
    bool cancelSystemNotifications = true,
  }) =>
      _enqueue(() async {
        final removed = state
            .where((item) => item.source == source && item.targetId == targetId)
            .toList(growable: false);
        try {
          if (removed.isNotEmpty) {
            final removedKeys = removed.map((item) => item.identityKey).toSet();
            final next = state
                .where((item) => !removedKeys.contains(item.identityKey))
                .toList(growable: false);
            await _persist(next);
            state = List.unmodifiable(next);
            if (cancelSystemNotifications) {
              await _cancelSystemNotifications(removed);
            }
          }
        } finally {
          if (cancelSystemNotifications) {
            await _cancelSystemNotificationsForTarget(source, targetId);
          }
        }
      });

  Future<void> removeEvent(
    NotificationSource source,
    String eventId,
  ) =>
      _enqueue(() async {
        final removed = state
            .where((item) => item.source == source && item.eventId == eventId)
            .toList(growable: false);
        if (removed.isEmpty) return;
        final removedKeys = removed.map((item) => item.identityKey).toSet();
        final next = state
            .where((item) => !removedKeys.contains(item.identityKey))
            .toList(growable: false);
        await _persist(next);
        state = List.unmodifiable(next);
        await _cancelSystemNotifications(removed);
      });

  Future<bool> add(NotificationPayload payload) async {
    var accepted = false;
    await _enqueue(() async {
      if (payload.eventId.isEmpty ||
          state.any((item) => item.identityKey == payload.identityKey)) {
        return;
      }
      final replaced = state
          .where((item) =>
              item.source == payload.source &&
              item.targetId == payload.targetId &&
              item.eventId != payload.eventId)
          .toList(growable: false);
      final replacedKeys = replaced.map((item) => item.identityKey).toSet();
      final next = List<NotificationPayload>.unmodifiable(
        _newestFirst([
          payload,
          ...state.where((item) => !replacedKeys.contains(item.identityKey)),
        ]).take(100),
      );
      await _persist(next);
      state = next;
      await _cancelSystemNotifications(replaced);
      accepted = true;
    });
    return accepted;
  }

  Future<void> markRead(
    String eventId, {
    NotificationSource source = NotificationSource.backgroundTask,
  }) =>
      _enqueue(() async {
        final removed = state
            .where((item) => item.eventId == eventId && item.source == source)
            .toList(growable: false);
        if (removed.isEmpty) return;
        final next = state.where((item) => !removed.contains(item)).toList();
        if (next.length == state.length) return;
        final records =
            removed.map(_recordFor).whereType<NotificationReadRecord>();
        await _archive.recordBatchAfterInboxWrite(records, next);
        state = List.unmodifiable(next);
        await _cancelSystemNotifications(removed);
      });

  Future<void> markAllRead() {
    // Snapshot at tap time, before waiting behind a pending arrival.
    final ids = state.map((e) => e.identityKey).toSet();
    return _enqueue(() async {
      if (ids.isEmpty) return;
      final removed = state.where((e) => ids.contains(e.identityKey)).toList();
      final next = state.where((e) => !ids.contains(e.identityKey)).toList();
      final records =
          removed.map(_recordFor).whereType<NotificationReadRecord>();
      // Records are committed as a group with the inbox snapshot. The archive
      // notifier serializes clears and other archive writes against this batch.
      await _archive.recordBatchAfterInboxWrite(records, next);
      state = List.unmodifiable(next);
      await _cancelSystemNotifications(removed);
    });
  }

  Future<void> retainTaskIds(Set<String> validTaskIds) => _enqueue(() async {
        final next = state
            .where((item) =>
                item.source != NotificationSource.backgroundTask ||
                validTaskIds.contains(item.targetId))
            .toList(growable: false);
        if (next.length == state.length) return;
        final removedEvents = state
            .where((item) =>
                item.source == NotificationSource.backgroundTask &&
                !validTaskIds.contains(item.targetId))
            .toList(growable: false);
        await _persist(next);
        state = List.unmodifiable(next);
        await _cancelSystemNotifications(removedEvents);
      });

  Future<void> _cancelSystemNotifications(
    Iterable<NotificationPayload> payloads,
  ) async {
    for (final payload in payloads) {
      try {
        await NotificationService().cancelSystemNotificationForIdentity(
          payload.source,
          payload.eventId,
        );
      } catch (_) {
        // The inbox read state is authoritative even when an OS cancel fails.
      }
    }
  }

  NotificationReadRecord? _recordFor(NotificationPayload payload) {
    if (payload.source == NotificationSource.unknown ||
        !_isArchiveId(payload.eventId) ||
        !_isArchiveId(payload.targetId)) {
      return null;
    }
    return NotificationReadRecord(
      eventId: payload.eventId,
      source: payload.source,
      targetId: payload.targetId,
      succeeded: payload.success,
      readAt: DateTime.now(),
    );
  }

  Future<void> _cancelSystemNotificationsForTarget(
    NotificationSource source,
    String targetId,
  ) async {
    try {
      await NotificationService().cancelSystemNotificationsForTarget(
        source,
        targetId,
      );
    } catch (_) {
      // The inbox read state is authoritative even when an OS cancel fails.
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final previous = _mutationQueue.catchError((_) {});
    _mutationQueue = previous.then((_) => action());
    return _mutationQueue;
  }

  Future<void> _persist(List<NotificationPayload> next) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(next.map((item) => item.toJson()).toList());
    if (!await prefs.setString(_notificationInboxKey, encoded)) {
      throw StateError('Could not persist the in-app notification inbox.');
    }
  }

  int _decodedRowCount(String encoded) {
    try {
      final value = jsonDecode(encoded);
      return value is List ? value.length : 0;
    } catch (_) {
      return 0;
    }
  }

  List<NotificationPayload> _newestFirst(List<NotificationPayload> items) {
    final ordered = items.toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return ordered;
  }
}

// ============================================================================
// Independent notification settings
// ============================================================================

final notificationSettingsProvider =
    StateNotifierProvider<NotificationSettingsNotifier, bool>((ref) {
  return NotificationSettingsNotifier();
});

final inAppNotificationsEnabledProvider =
    StateNotifierProvider<InAppNotificationsNotifier, bool>((ref) {
  return InAppNotificationsNotifier();
});

class InAppNotificationsNotifier extends StateNotifier<bool> {
  InAppNotificationsNotifier() : super(false);

  Future<void> load() async {
    await NotificationService().migrateLegacySettings();
    state = await NotificationService().isInAppEnabled;
  }

  Future<void> setEnabled(bool value) async {
    await NotificationService().setInAppEnabled(value);
    state = value;
  }
}

class NotificationSettingsNotifier extends StateNotifier<bool> {
  NotificationSettingsNotifier() : super(false);

  Future<void> load() async {
    final service = NotificationService();
    await service.migrateLegacySettings();
    state = await service.isEnabled;
  }

  Future<void> setEnabled(bool value) async {
    await NotificationService().setEnabled(value);
    state = value;
  }
}
