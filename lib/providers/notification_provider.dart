import 'dart:async';
import 'dart:convert';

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

class NotificationInboxNotifier
    extends StateNotifier<List<NotificationPayload>> {
  NotificationInboxNotifier() : super(const []);

  Future<void> _mutationQueue = Future<void>.value();

  Future<void> load({Set<String>? validTaskIds}) => _enqueue(() async {
        final prefs = await SharedPreferences.getInstance();
        final encoded = prefs.getString(_notificationInboxKey);
        final restored = <NotificationPayload>[];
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
                      !eventIds.add(payload.eventId) ||
                      (validTaskIds != null &&
                          !validTaskIds.contains(payload.taskId))) {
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
        state = List.unmodifiable(_newestFirst(restored));
        if (restored.length !=
            (encoded == null ? 0 : _decodedRowCount(encoded))) {
          await _persist(state);
        }
      });

  Future<void> add(NotificationPayload payload) => _enqueue(() async {
        if (payload.eventId.isEmpty ||
            state.any((item) => item.eventId == payload.eventId)) {
          return;
        }
        final next = List<NotificationPayload>.unmodifiable(
          _newestFirst([payload, ...state]).take(100),
        );
        await _persist(next);
        state = next;
      });

  Future<void> markRead(String eventId) => _enqueue(() async {
        final next = state.where((item) => item.eventId != eventId).toList();
        if (next.length == state.length) return;
        await _persist(next);
        state = List.unmodifiable(next);
        await _cancelSystemNotifications([eventId]);
      });

  Future<void> markAllRead() {
    // Snapshot at tap time, before waiting behind a pending arrival.
    final ids = state.map((e) => e.eventId).toSet();
    return _enqueue(() async {
      if (ids.isEmpty) return;
      final next = state.where((e) => !ids.contains(e.eventId)).toList();
      await _persist(next);
      state = List.unmodifiable(next);
      await _cancelSystemNotifications(ids);
    });
  }

  Future<void> retainTaskIds(Set<String> validTaskIds) => _enqueue(() async {
        final next = state
            .where((item) => validTaskIds.contains(item.taskId))
            .toList(growable: false);
        if (next.length == state.length) return;
        final removedEventIds = state
            .where((item) => !validTaskIds.contains(item.taskId))
            .map((item) => item.eventId)
            .toList();
        await _persist(next);
        state = List.unmodifiable(next);
        await _cancelSystemNotifications(removedEventIds);
      });

  Future<void> _cancelSystemNotifications(Iterable<String> eventIds) async {
    for (final eventId in eventIds) {
      try {
        await NotificationService().cancelSystemNotificationForEvent(eventId);
      } catch (_) {
        // The inbox read state is authoritative even when an OS cancel fails.
      }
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
