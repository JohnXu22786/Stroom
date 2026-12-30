import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    show Provider, ProviderContainer;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/notification_service.dart';

// ============================================================================
// Persisted in-app notification inbox and overlay requests
// ============================================================================

const _notificationInboxKey = 'in_app_notification_events_v1';

final notificationInboxProvider =
    StateNotifierProvider<NotificationInboxNotifier, List<NotificationPayload>>(
  (ref) => NotificationInboxNotifier(),
);

/// Incremented only for foreground events. Restored unread items appear as a
/// ball and do not replay their original island entrance on every launch.
final notificationAnnouncementProvider = StateProvider<int>((ref) => 0);

/// Settings preview state is kept outside the inbox so sample data can never
/// be persisted or accidentally invoke a task action.
final notificationPreviewProvider = StateProvider<bool>((ref) => false);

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
  NotificationInboxNotifier() : super(const []);

  Future<void> _mutationQueue = Future<void>.value();

  Future<void> load({
    Set<String>? validTaskIds,
    Map<NotificationSource, Set<String>>? validTargetsBySource,
  }) =>
      _enqueue(() async {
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
          // OS-only notices must still be pruned if inbox persistence fails.
          await NotificationService().retainSystemNotificationTargetsBySource(
            validTargets,
          );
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
        await _persist(next);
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
      await _persist(next);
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
