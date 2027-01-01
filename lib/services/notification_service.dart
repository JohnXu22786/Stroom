import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart'
    show
        debugPrint,
        defaultTargetPlatform,
        kIsWeb,
        TargetPlatform,
        visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';

import '../feedback/notice.dart';
import '../l10n/app_localizations.dart';
import '../providers/locale_provider.dart';
import 'operation_log.dart';

import '../widgets/constrained_text.dart';

// ============================================================================
// Notification settings keys
// ============================================================================

const _notificationsEnabledKey = 'notifications_enabled';
const _inAppNotificationsEnabledKey = 'in_app_notifications_enabled';
const _notificationsPermissionRequestedKey =
    'notifications_permission_requested';
const _lastNotificationIdKey = 'last_notification_id';
const _systemNotificationEventIdsKey = 'system_notification_event_ids_v1';
const _notificationIdNamespaceStart = 2000000000;
const _legacyNotificationIdSafetyMargin = 10000000;

// ============================================================================
// Notification Service
// ============================================================================

/// Notification service for in-app banner and system notifications.
///
/// Handles:
/// - In-app top banner when task completes while app is in foreground
/// - System notification when task completes while app is in background
/// - Permission request with rationale
/// - Settings persistence
class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;
  NotificationService._();

  FlutterLocalNotificationsPlugin? _plugin;
  bool _initialized = false;
  Locale? _localeOverride;
  NotificationTapTarget? _pendingNotificationTap;
  NotificationNavigationResolver? _notificationTapHandler;
  bool _pendingTapDelivery = false;
  FutureOr<NotificationEventResult> Function(
    NotificationPayload payload,
    bool announce,
  )? _notificationEventHandler;
  final List<NotificationPayload> _pendingSilentEvents = [];
  bool _pendingSilentEventFlushRunning = false;

  /// Keeps service strings in sync with the app's selected locale.
  void updateLocaleOverride(Locale? locale) => _localeOverride = locale;

  /// Serializes ID reservations so overlapping notifications cannot store
  /// the same value in shared preferences.
  Future<void> _notificationIdReservationQueue = Future.value();
  Future<void> _notificationSettingQueue = Future.value();
  Future<void> _inAppNotificationSettingQueue = Future.value();
  Future<void> _systemNotificationEventMapQueue = Future<void>.value();
  Future<void> _systemNotificationDeliveryQueue = Future<void>.value();

  /// The pre-redesign setting controlled both delivery channels. Preserve its
  /// value for users who already chose a preference, while keeping new
  /// installs opt-in for each channel.
  Future<void> migrateLegacySettings() async {
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getBool(_notificationsEnabledKey);
    if (legacy == null) return;
    if (!prefs.containsKey(_inAppNotificationsEnabledKey)) {
      await prefs.setBool(_inAppNotificationsEnabledKey, legacy);
    }
  }

  Future<bool> get isInAppEnabled {
    final completer = Completer<bool>();
    _inAppNotificationSettingQueue = _inAppNotificationSettingQueue.then((
      _,
    ) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        completer.complete(
          prefs.getBool(_inAppNotificationsEnabledKey) ?? false,
        );
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> setInAppEnabled(bool value) {
    final write = _inAppNotificationSettingQueue.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final previousValue = prefs.getBool(_inAppNotificationsEnabledKey);
      try {
        if (!await prefs.setBool(_inAppNotificationsEnabledKey, value)) {
          throw StateError('Failed to save in-app notification setting.');
        }
      } catch (error) {
        _logNotificationWarning(error, OperationLogStage.writing);
        if (previousValue == null) {
          await prefs.remove(_inAppNotificationsEnabledKey);
        } else {
          await prefs.setBool(_inAppNotificationsEnabledKey, previousValue);
        }
        rethrow;
      }
    });
    _inAppNotificationSettingQueue = write.catchError((Object _) {});
    return write;
  }

  /// Callback for in-app notification display.
  /// Set by the app shell to show an in-app banner.
  void Function(NotificationPayload)? onInAppNotification;

  /// Receives every in-app-enabled event for persistence. [announce] is true
  /// only when the app was visible at completion time.
  FutureOr<NotificationEventResult> Function(
    NotificationPayload payload,
    bool announce,
  )? get onNotificationEvent => _notificationEventHandler;

  set onNotificationEvent(
    FutureOr<NotificationEventResult> Function(
      NotificationPayload payload,
      bool announce,
    )? handler,
  ) {
    _notificationEventHandler = handler;
    if (handler != null && _pendingSilentEvents.isNotEmpty) {
      unawaited(_flushPendingSilentEvents());
    }
  }

  void _queuePendingSilentEvent(NotificationPayload payload) {
    if (_pendingSilentEvents
        .any((item) => item.identityKey == payload.identityKey)) {
      return;
    }
    if (_pendingSilentEvents.length >= 100) _pendingSilentEvents.removeAt(0);
    _pendingSilentEvents.add(payload);
  }

  Future<void> _flushPendingSilentEvents() async {
    if (_pendingSilentEventFlushRunning) return;
    _pendingSilentEventFlushRunning = true;
    try {
      while (_pendingSilentEvents.isNotEmpty) {
        final handler = _notificationEventHandler;
        if (handler == null) return;
        final payload = _pendingSilentEvents.removeAt(0);
        try {
          await handler(payload, false);
        } catch (error) {
          _logNotificationWarning(error, OperationLogStage.writing);
        }
      }
    } finally {
      _pendingSilentEventFlushRunning = false;
      if (_notificationEventHandler != null &&
          _pendingSilentEvents.isNotEmpty) {
        unawaited(_flushPendingSilentEvents());
      }
    }
  }

  Future<void> Function(NotificationSource source, String targetId)?
      onNotificationTargetReplaced;

  Future<void> Function(NotificationPayload payload)?
      onNotificationEventDiscarded;

  /// Returns true only while the matching terminal task result is expanded
  /// and intersects the visible task list.
  bool Function(NotificationSource source, String targetId)?
      isTaskResultVisible;

  /// Validates a conversation target again after asynchronous notification work.
  bool Function(String conversationId)? isConversationTargetValid;

  /// Validates task targets after startup has restored the available results.
  bool Function(NotificationSource source, String targetId)?
      isNotificationTargetValid;

  set onNotificationTap(
    NotificationNavigationResolver? handler,
  ) {
    _notificationTapHandler = handler;
    if (handler != null) unawaited(retryPendingNotificationTap());
  }

  /// Retries a cold-start tap until the app accepts its navigation target.
  Future<void> retryPendingNotificationTap() async {
    final target = _pendingNotificationTap;
    final handler = _notificationTapHandler;
    if (target == null || handler == null || _pendingTapDelivery) return;
    _pendingTapDelivery = true;
    try {
      if (await resolveNotificationTarget(target) &&
          identical(_pendingNotificationTap, target)) {
        _pendingNotificationTap = null;
      }
    } catch (error) {
      _logNotificationWarning(error, OperationLogStage.validating);
    } finally {
      _pendingTapDelivery = false;
      if (_pendingNotificationTap != null &&
          !identical(_pendingNotificationTap, target)) {
        unawaited(retryPendingNotificationTap());
      }
    }
  }

  /// Invokes the app's typed destination resolver for OS and inbox actions.
  /// `false` means no destination accepted the target, so it stays unread.
  Future<bool> resolveNotificationTarget(NotificationTapTarget target) async {
    final resolver = _notificationTapHandler;
    if (resolver == null) return false;
    return await resolver(target);
  }

  // ========================================================================
  // Initialization
  // ========================================================================

  /// Initialize the notification plugin.
  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _localeOverride ??= localeFromCode(prefs.getString(localePreferenceKey));
      _plugin = FlutterLocalNotificationsPlugin();

      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );

      // 桌面端也需要初始化：窗口最小化/关闭后任务完成通知
      // 仍要通过系统通知提示用户（in-app 横幅不可见）。
      final strings = appLocalizationsForLocale(_localeOverride);
      final settings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
        macOS: iosSettings,
        linux: LinuxInitializationSettings(
          defaultActionName: strings.desktopTrayOpen,
        ),
        windows: WindowsInitializationSettings(
          appName: 'Stroom',
          appUserModelId: 'com.johntsui.stroom',
          guid: '1a2b3c4d-0000-4000-8000-000000000000',
        ),
      );

      await _plugin!.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _onNotificationResponse,
      );

      final launchDetails = await _plugin!.getNotificationAppLaunchDetails();
      final launchPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true &&
          launchPayload != null) {
        _dispatchNotificationTap(launchPayload);
      }

      _initialized = true;
      debugPrint('[NotificationService] Initialized');
    } catch (e) {
      final operation = OperationLog.start(
        OperationLogModule.notification,
        OperationLogAction.process,
      );
      operation.fail(e);
    }
  }

  // ========================================================================
  // Permissions
  // ========================================================================

  /// Check if notifications are enabled (user setting).
  Future<bool> get isEnabled {
    if (kIsWeb) return Future.value(false);
    final completer = Completer<bool>();
    _notificationSettingQueue = _notificationSettingQueue.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        completer.complete(prefs.getBool(_notificationsEnabledKey) ?? false);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  /// Set whether notifications are enabled.
  Future<void> setEnabled(bool value) {
    final completer = Completer<void>();
    _notificationSettingQueue = _notificationSettingQueue.then((_) async {
      try {
        await _writeEnabled(value);
        completer.complete();
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  /// Lets widget tests drain work before a fake-async zone is closed.
  @visibleForTesting
  Future<void> get notificationSettingQueueForTesting =>
      _notificationSettingQueue;

  /// Detaches the next test from a previous test's async zone.
  @visibleForTesting
  void resetNotificationSettingQueueForTesting() {
    _systemNotificationEventMapQueue = Future<void>.value();
    _systemNotificationDeliveryQueue = Future<void>.value();
    _notificationIdReservationQueue = Future<void>.value();
    _notificationSettingQueue = Future<void>.value();
    _inAppNotificationSettingQueue = Future<void>.value();
  }

  Future<void> _writeEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    final previousValue = prefs.getBool(_notificationsEnabledKey);
    try {
      if (!await prefs.setBool(_notificationsEnabledKey, value)) {
        throw StateError('Failed to save notification setting.');
      }
    } catch (error) {
      _logNotificationWarning(error, OperationLogStage.cleanup);
      if (previousValue == null) {
        await prefs.remove(_notificationsEnabledKey);
      } else {
        await prefs.setBool(_notificationsEnabledKey, previousValue);
      }
      rethrow;
    }
  }

  /// Check if permission has been requested before.
  Future<bool> get hasPermissionBeenRequested async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_notificationsPermissionRequestedKey) ?? false;
  }

  /// Request notification permission with rationale.
  ///
  /// Returns true if permission is granted.
  Future<bool> requestPermission({required String usageReason}) async {
    if (kIsWeb) return false;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_notificationsPermissionRequestedKey, true);

      // On Android 13+, notification permission is needed
      if (Platform.isAndroid) {
        final status = await Permission.notification.status;
        if (status.isGranted) return true;

        final result = await Permission.notification.request();
        if (result.isGranted) return true;

        if (result.isPermanentlyDenied) {
          debugPrint('[NotificationService] Permission permanently denied');
        }
        return false;
      }

      // On iOS, permission is handled by the plugin
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final status = await Permission.notification.status;
        if (status.isGranted) return true;

        final result = await Permission.notification.request();
        return result.isGranted;
      }

      return false;
    } catch (e) {
      final operation = OperationLog.start(
        OperationLogModule.notification,
        OperationLogAction.request,
      );
      operation.fail(e);
      return false;
    }
  }

  /// Check the system permission status.
  Future<PermissionStatus> get systemPermissionStatus async {
    if (kIsWeb) return PermissionStatus.granted;
    return await Permission.notification.status;
  }

  /// Open app settings.
  Future<bool> openAppSystemSettings() async {
    return await openAppSettings();
  }

  // ========================================================================
  // Show Notifications
  // ========================================================================

  /// Show a notification for task completion.
  ///
  /// If the app is in the foreground, shows an in-app banner.
  /// Otherwise, shows a system notification.
  Future<void> showTaskCompletionNotification({
    required String taskId,
    required String title,
    required String typeLabel,
    NotificationTaskKind? taskKind,
    required bool success,
    String? error,
    String? eventId,
    DateTime? occurredAt,
  }) =>
      showNotification(
        source: NotificationSource.backgroundTask,
        targetId: taskId,
        // Background task IDs are unique per run and remain stable on restore.
        eventId: eventId ??
            '${NotificationSource.backgroundTask.name}:$taskId:${success ? "completed" : "failed"}',
        title: title,
        typeLabel: typeLabel,
        taskKind: taskKind,
        success: success,
        error: error,
        occurredAt: occurredAt,
      );

  /// Emits a terminal event for a persisted synthesis task.
  Future<void> showSynthesisTaskNotification({
    required String taskId,
    required String title,
    required String typeLabel,
    NotificationTaskKind? taskKind = NotificationTaskKind.synthesis,
    required bool success,
    String? error,
    DateTime? occurredAt,
  }) =>
      showNotification(
        source: NotificationSource.synthesis,
        targetId: taskId,
        eventId:
            '$taskId:${success ? "completed" : "failed"}:${occurredAt?.microsecondsSinceEpoch ?? DateTime.now().microsecondsSinceEpoch}',
        title: title,
        typeLabel: typeLabel,
        taskKind: taskKind,
        success: success,
        error: error,
        occurredAt: occurredAt,
      );

  /// Announces a completed background update through the existing in-app
  /// notification island and inbox. App updates never use OS notifications.
  Future<void> updateReady({
    required String attemptId,
    required String version,
    bool Function()? isAttemptCurrent,
  }) =>
      _showAppUpdateNotification(
        attemptId: attemptId,
        version: version,
        type: NotificationType.updateReady,
        success: true,
        isAttemptCurrent: isAttemptCurrent,
      );

  /// Announces a failed background download or validation through the same
  /// typed app-update event path.
  Future<void> updateFailed({
    required String attemptId,
    required String version,
    required String error,
    bool Function()? isAttemptCurrent,
  }) =>
      _showAppUpdateNotification(
        attemptId: attemptId,
        version: version,
        type: NotificationType.updateFailed,
        success: false,
        error: error,
        isAttemptCurrent: isAttemptCurrent,
      );

  Future<void> updateVerificationFailed({
    required String attemptId,
    required String version,
    required String error,
    bool Function()? isAttemptCurrent,
  }) =>
      _showAppUpdateNotification(
        attemptId: attemptId,
        version: version,
        type: NotificationType.updateVerificationFailed,
        success: false,
        error: error,
        isAttemptCurrent: isAttemptCurrent,
      );

  Future<void> _showAppUpdateNotification({
    required String attemptId,
    required String version,
    required NotificationType type,
    required bool success,
    String? error,
    bool Function()? isAttemptCurrent,
  }) async {
    final strings = appLocalizationsForLocale(_localeOverride);
    final title = switch (type) {
      NotificationType.updateReady => strings.appUpdateReadyTitle,
      NotificationType.updateVerificationFailed =>
        strings.appUpdateVerificationFailedTitle,
      _ => strings.appUpdateFailedTitle,
    };
    await showNotification(
      source: NotificationSource.appUpdate,
      targetId: 'app-update',
      eventId: '$attemptId:${type.name}',
      title: title,
      typeLabel: 'v$version',
      success: success,
      notificationType: type,
      error: error,
      allowSystemNotification: false,
      isEventCurrent: isAttemptCurrent,
    );
  }

  /// Shared notification entry point for typed event producers.
  ///
  /// [eventId] must be stable for one run/result and unique for later runs.
  Future<void> showNotification({
    required NotificationSource source,
    required String targetId,
    required String eventId,
    String? resultId,
    required String title,
    String? body,
    required String typeLabel,
    NotificationTaskKind? taskKind,
    required bool success,
    String? error,
    DateTime? occurredAt,
    int? completedCount,
    int? failedCount,
    List<NotificationActionMetadata>? actions,
    String? motionId,
    bool silent = false,
    bool allowSystemNotification = true,
    NotificationType? notificationType,
    bool Function()? isEventCurrent,
  }) async {
    final inAppEnabled = await isInAppEnabled;
    final systemEnabled = source != NotificationSource.appUpdate &&
        allowSystemNotification &&
        await isEnabled;
    if (!inAppEnabled && !systemEnabled) return;
    if (!_isNotificationEventCurrent(source, targetId, isEventCurrent)) return;

    final eventTime = occurredAt ?? DateTime.now();
    final payload = NotificationPayload(
      eventId: eventId,
      source: source,
      targetId: targetId,
      resultId: resultId,
      type: notificationType ??
          (success
              ? NotificationType.taskCompleted
              : NotificationType.taskFailed),
      title: title,
      body: body,
      typeLabel: typeLabel,
      taskKind: taskKind,
      error: error,
      createdAt: eventTime,
      completedCount: math.max(
        0,
        completedCount ??
            (source == NotificationSource.conversation ||
                    source == NotificationSource.appUpdate ||
                    !success
                ? 0
                : 1),
      ),
      failedCount: math.max(
        0,
        failedCount ??
            (source == NotificationSource.conversation ||
                    source == NotificationSource.appUpdate ||
                    success
                ? 0
                : 1),
      ),
      actions: actions,
      motionId: motionId,
    );

    if (silent) {
      if (inAppEnabled) {
        final handler = _notificationEventHandler;
        if (handler == null) {
          _queuePendingSilentEvent(payload);
        } else {
          await handler(payload, false);
        }
      }
      return;
    }

    var foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (await _clearVisibleNotificationTarget(source, targetId)) return;
    if (inAppEnabled) {
      final result =
          await _notificationEventHandler?.call(payload, foreground) ??
              NotificationEventResult.persistenceFailed;
      foreground =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      if (!_isNotificationTargetCurrent(source, targetId)) {
        try {
          await onNotificationTargetReplaced?.call(source, targetId);
        } catch (error) {
          _logNotificationWarning(error, OperationLogStage.validating);
        }
        await cancelSystemNotificationsForTarget(source, targetId);
        return;
      }
      if (!_isNotificationEventCurrent(source, targetId, isEventCurrent)) {
        try {
          await onNotificationEventDiscarded?.call(payload);
        } catch (error) {
          _logNotificationWarning(error, OperationLogStage.validating);
        }
        await cancelSystemNotificationForIdentity(source, eventId);
        return;
      }
      // Inbox persistence can await disk work while the user opens the target
      // conversation. Recheck visibility before emitting any foreground alert.
      if (foreground &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          isTaskResultVisible?.call(source, targetId) == true) {
        try {
          await onNotificationTargetReplaced?.call(source, targetId);
        } catch (error) {
          _logNotificationWarning(error, OperationLogStage.validating);
        }
        await cancelSystemNotificationsForTarget(source, targetId);
        return;
      }
      if (result == NotificationEventResult.duplicate) {
        if (!foreground && systemEnabled)
          await _showSystemNotification(
            payload,
            isEventCurrent: isEventCurrent,
          );
        return;
      }
      if (foreground && result == NotificationEventResult.stored) {
        onInAppNotification?.call(payload);
      }
      if (result == NotificationEventResult.persistenceFailed &&
          !foreground &&
          systemEnabled) {
        await _showSystemNotification(
          payload,
          isEventCurrent: isEventCurrent,
        );
        return;
      }
    }
    if ((!foreground || !inAppEnabled) &&
        systemEnabled &&
        _isNotificationEventCurrent(source, targetId, isEventCurrent)) {
      // Background and minimized apps only use the OS channel. Foreground
      // in-app delivery never duplicates the same event as an OS alert.
      await _showSystemNotification(
        payload,
        isEventCurrent: isEventCurrent,
      );
    }
  }

  bool _isNotificationTargetCurrent(
    NotificationSource source,
    String targetId,
  ) {
    if (source == NotificationSource.conversation) {
      return isConversationTargetValid?.call(targetId) != false;
    }
    return isNotificationTargetValid?.call(source, targetId) != false;
  }

  bool _isNotificationEventCurrent(
    NotificationSource source,
    String targetId,
    bool Function()? isEventCurrent,
  ) =>
      _isNotificationTargetCurrent(source, targetId) &&
      isEventCurrent?.call() != false;

  Future<bool> _clearVisibleNotificationTarget(
    NotificationSource source,
    String targetId,
  ) async {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        isTaskResultVisible?.call(source, targetId) != true) {
      return false;
    }
    try {
      await onNotificationTargetReplaced?.call(source, targetId);
    } catch (error) {
      _logNotificationWarning(error, OperationLogStage.validating);
    }
    await _cancelSystemNotificationsForTarget(source, targetId);
    return true;
  }

  Future<void> _showSystemNotification(
    NotificationPayload payload, {
    bool Function()? isEventCurrent,
  }) =>
      _enqueueSystemNotificationDelivery(() async {
        await _deliverSystemNotification(
          payload,
          isEventCurrent: isEventCurrent,
        );
      });

  Future<T> _enqueueSystemNotificationDelivery<T>(
    Future<T> Function() action,
  ) {
    final delivery = _systemNotificationDeliveryQueue.then((_) => action());
    _systemNotificationDeliveryQueue = delivery.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {
        // The delivery operation records a safe failure category.
      },
    );
    return delivery;
  }

  Future<void> _deliverSystemNotification(
    NotificationPayload payload, {
    bool Function()? isEventCurrent,
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.notification,
      OperationLogAction.deliver,
    );
    try {
      if (_plugin == null ||
          !_initialized ||
          !_isNotificationEventCurrent(
            payload.source,
            payload.targetId,
            isEventCurrent,
          )) {
        operation.cancel();
        return;
      }
      if (await _clearVisibleNotificationTarget(
        payload.source,
        payload.targetId,
      )) {
        operation.cancel();
        return;
      }
    } catch (error) {
      operation.fail(error);
      return;
    }

    int? reservedNotificationId;
    try {
      final strings = appLocalizationsForLocale(_localeOverride);
      final androidDetails = AndroidNotificationDetails(
        'task_completion',
        strings.notificationSettingsTaskCompleteTitle,
        channelDescription: strings.notificationSettingsTaskCompleteDescription,
        importance: Importance.high,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
      );

      final iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      final details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
        macOS: iosDetails,
        linux: LinuxNotificationDetails(
          defaultActionName: strings.desktopTrayOpen,
        ),
        windows: const WindowsNotificationDetails(),
      );

      final isConversation = payload.source == NotificationSource.conversation;
      final title = isConversation
          ? payload.success
              ? strings.notificationConversationReplySuccess
              : strings.notificationConversationReplyFailed
          : payload.success
              ? strings.notificationBannerTaskCompletedHeading
              : strings.notificationBannerTaskFailedHeading;
      // Only source enums and numeric outcome totals may reach the lock screen.
      final body = isConversation
          ? strings.notificationSystemTypeConversation
          : strings.notificationGroupSummary(
              _localizedSystemType(strings, payload.source),
              payload.completedCount,
              payload.failedCount,
            );

      // Persist each ID before showing it so a quick process restart cannot
      // reuse an ID that is still present in the system notification tray.
      final notificationId = await _reserveNotificationId();
      reservedNotificationId = notificationId;
      final replacedNotificationIds = <int>{};
      final evictedNotificationIds = <int>{};
      final removedNotificationEntries = <int, Map<String, int>>{};
      final claimed = await _updateSystemNotificationEventMap<bool>(
        (eventIds) {
          if (eventIds.containsKey(payload.identityKey) ||
              (payload.source == NotificationSource.backgroundTask &&
                  eventIds.containsKey(payload.eventId))) {
            return false;
          }
          final targetKey = _systemNotificationTargetKey(payload);
          final previousId = eventIds.remove(targetKey);
          if (previousId != null) {
            replacedNotificationIds.add(previousId);
            removedNotificationEntries[previousId] = {targetKey: previousId};
          }
          final legacyPrefix = '${payload.source.name}:${payload.targetId}:';
          final legacyIds = eventIds.entries
              .where((entry) => entry.key.startsWith(legacyPrefix))
              .map((entry) => entry.value)
              .toSet();
          if (payload.source == NotificationSource.backgroundTask) {
            legacyIds.addAll(eventIds.entries
                .where((entry) =>
                    entry.key.startsWith(
                        'backgroundTask:backgroundTask:${payload.targetId}:') ||
                    entry.key.startsWith('${payload.targetId}:'))
                .map((entry) => entry.value));
          }
          replacedNotificationIds.addAll(legacyIds);
          for (final entry in eventIds.entries) {
            if (replacedNotificationIds.contains(entry.value)) {
              removedNotificationEntries.putIfAbsent(
                  entry.value, () => <String, int>{})[entry.key] = entry.value;
            }
          }
          eventIds.removeWhere(
            (key, id) => replacedNotificationIds.contains(id),
          );
          eventIds[payload.identityKey] = notificationId;
          eventIds[targetKey] = notificationId;
          while (
              eventIds.keys.where((key) => !key.startsWith('@target:')).length >
                  100) {
            final oldestEventKey =
                eventIds.keys.firstWhere((key) => !key.startsWith('@target:'));
            final oldId = eventIds[oldestEventKey];
            if (oldId != null) {
              evictedNotificationIds.add(oldId);
              removedNotificationEntries[oldId] = {
                for (final entry in eventIds.entries)
                  if (entry.value == oldId) entry.key: entry.value,
              };
            }
            eventIds.removeWhere(
              (_, id) => id == oldId,
            );
          }
          return true;
        },
      );
      if (!claimed) {
        operation.cancel();
        return;
      }
      final cancelledOldIds = <int>{};
      for (final oldId in {
        ...replacedNotificationIds,
        ...evictedNotificationIds,
      }) {
        try {
          await _plugin!.cancel(id: oldId);
          cancelledOldIds.add(oldId);
        } catch (error) {
          final stillTrackedEntries = <String, int>{
            for (final entry in removedNotificationEntries.entries)
              if (!cancelledOldIds.contains(entry.key)) ...entry.value,
          };
          try {
            await _restoreSystemNotificationClaimAfterCancelFailure(
              payload: payload,
              claimedNotificationId: notificationId,
              entriesToRestore: stillTrackedEntries,
            );
          } catch (_) {
            operation.warn(OperationLogStage.cleanup);
          }
          operation.fail(error);
          return;
        }
      }
      if (!_isNotificationEventCurrent(
        payload.source,
        payload.targetId,
        isEventCurrent,
      )) {
        await _cancelSystemNotificationForIdentity(
          payload.source,
          payload.eventId,
        );
        operation.cancel();
        return;
      }
      if (await _clearVisibleNotificationTarget(
        payload.source,
        payload.targetId,
      )) {
        operation.cancel();
        return;
      }
      await _plugin!.show(
        id: notificationId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: jsonEncode({
          'eventId': payload.eventId,
          'source': payload.source.name,
          'targetId': payload.targetId,
          'resultId': payload.resultId,
          // Keep this field for older application builds that read taskId.
          'taskId': payload.taskId,
        }),
      );
      operation.success();
    } catch (e) {
      operation.fail(e);
      // A failed OS call must not permanently suppress a later retry.
      try {
        await _updateSystemNotificationEventMap<void>((eventIds) {
          if (eventIds[payload.identityKey] == reservedNotificationId) {
            _removeSystemNotificationIdentity(
              eventIds,
              payload.source,
              payload.eventId,
            );
          }
        });
      } catch (_) {
        // Keep the original display error as the useful diagnostic.
      }
    }
  }

  void _logNotificationWarning(Object error, OperationLogStage stage) {
    final operation = OperationLog.start(
      OperationLogModule.notification,
      OperationLogAction.process,
    );
    operation.warn(stage, error: error);
    operation.success();
  }

  String _localizedSystemType(
    AppLocalizations strings,
    NotificationSource source,
  ) =>
      switch (source) {
        NotificationSource.backgroundTask => strings.notificationSystemTypeTask,
        NotificationSource.synthesis => strings.notificationSystemTypeSynthesis,
        NotificationSource.catCatch => strings.notificationSystemTypeDownload,
        NotificationSource.taskFlow => strings.notificationSystemTypeFlow,
        NotificationSource.conversation =>
          strings.notificationSystemTypeConversation,
        NotificationSource.appUpdate => strings.updateDialogTitle,
        NotificationSource.unknown => strings.notificationSystemTypeUnknown,
      };

  Future<int> _reserveNotificationId() {
    final completer = Completer<int>();
    _notificationIdReservationQueue = _notificationIdReservationQueue.then((
      _,
    ) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final currentSecond = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final firstId = _notificationIdNamespaceStart >
                currentSecond + _legacyNotificationIdSafetyMargin
            ? _notificationIdNamespaceStart
            : currentSecond + _legacyNotificationIdSafetyMargin;
        final lastId = prefs.getInt(_lastNotificationIdKey) ?? firstId - 1;
        if (lastId >= 0x7fffffff) {
          throw StateError('Notification ID range is exhausted');
        }
        final nextId = lastId + 1;
        if (!await prefs.setInt(_lastNotificationIdKey, nextId)) {
          throw StateError('Could not persist the next notification ID');
        }
        completer.complete(nextId);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  void _onNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null) _dispatchNotificationTap(payload);
  }

  @visibleForTesting
  void dispatchNotificationTapForTesting(String payload) =>
      _dispatchNotificationTap(payload);

  /// Cancels the OS notification associated with an event when its in-app row
  /// is read or removed. An already dismissed notification is harmless.
  Future<void> cancelSystemNotificationForEvent(String eventId) async {
    await cancelSystemNotificationForIdentity(
      NotificationSource.backgroundTask,
      eventId,
    );
  }

  Future<void> cancelSystemNotificationForIdentity(
    NotificationSource source,
    String eventId,
  ) =>
      _enqueueSystemNotificationDelivery(
        () => _cancelSystemNotificationForIdentity(source, eventId),
      );

  Future<void> _cancelSystemNotificationForIdentity(
    NotificationSource source,
    String eventId,
  ) async {
    final notificationId = await _updateSystemNotificationEventMap<int?>(
      (eventIds) =>
          eventIds['${source.name}:$eventId'] ??
          (source == NotificationSource.backgroundTask
              ? eventIds[eventId]
              : null),
    );
    if (notificationId == null) return;
    await _cancelTrackedSystemNotificationIds({notificationId});
  }

  Future<void> _cancelTrackedSystemNotificationIds(
    Set<int> notificationIds,
  ) async {
    if (notificationIds.isEmpty) return;
    final plugin = _plugin;
    if (plugin == null || !_initialized) {
      await _updateSystemNotificationEventMap<void>(
        (eventIds) => eventIds.removeWhere(
          (_, id) => notificationIds.contains(id),
        ),
      );
      return;
    }

    final cancelledIds = <int>{};
    for (final id in notificationIds) {
      try {
        await plugin.cancel(id: id);
        cancelledIds.add(id);
      } catch (error) {
        _logNotificationWarning(error, OperationLogStage.cleanup);
      }
    }
    if (cancelledIds.isEmpty) return;
    await _updateSystemNotificationEventMap<void>(
      (eventIds) => eventIds.removeWhere(
        (_, id) => cancelledIds.contains(id),
      ),
    );
  }

  Future<void> _restoreSystemNotificationClaimAfterCancelFailure({
    required NotificationPayload payload,
    required int claimedNotificationId,
    required Map<String, int> entriesToRestore,
  }) =>
      _updateSystemNotificationEventMap<void>((eventIds) {
        final targetKey = _systemNotificationTargetKey(payload);
        if (eventIds[payload.identityKey] != claimedNotificationId ||
            eventIds[targetKey] != claimedNotificationId) {
          return;
        }
        _removeSystemNotificationIdentity(
          eventIds,
          payload.source,
          payload.eventId,
        );
        for (final entry in entriesToRestore.entries) {
          eventIds.putIfAbsent(entry.key, () => entry.value);
        }
      });

  Future<void> cancelSystemNotificationsForTarget(
    NotificationSource source,
    String targetId,
  ) =>
      _enqueueSystemNotificationDelivery(
        () => _cancelSystemNotificationsForTarget(source, targetId),
      );

  Future<void> _cancelSystemNotificationsForTarget(
    NotificationSource source,
    String targetId,
  ) async {
    final notificationIds = await _updateSystemNotificationEventMap<Set<int>>(
      (eventIds) {
        final keys = <String>{
          '@target:${source.name}:$targetId',
          ...eventIds.keys.where(
            (key) => key.startsWith('${source.name}:$targetId:'),
          ),
          if (source == NotificationSource.backgroundTask)
            ...eventIds.keys.where((key) =>
                key.startsWith('backgroundTask:backgroundTask:$targetId:') ||
                key.startsWith('$targetId:')),
        };
        return keys.map((key) => eventIds[key]).whereType<int>().toSet();
      },
    );
    await _cancelTrackedSystemNotificationIds(notificationIds);
  }

  /// Removes system alerts for targets that no longer exist, including alerts
  /// created while in-app notifications were disabled.
  Future<void> retainSystemNotificationTargetsBySource(
    Map<NotificationSource, Set<String>> validTargets,
  ) =>
      _enqueueSystemNotificationDelivery(
        () => _retainSystemNotificationTargetsBySource(validTargets),
      );

  Future<void> _retainSystemNotificationTargetsBySource(
    Map<NotificationSource, Set<String>> validTargets,
  ) async {
    final notificationIds = await _updateSystemNotificationEventMap<Set<int>>(
      (eventIds) {
        final removedIds = <int>{};
        for (final entry in eventIds.entries.toList(growable: false)) {
          if (entry.key.startsWith('@target:')) {
            final target = entry.key.substring('@target:'.length);
            final separator = target.indexOf(':');
            if (separator < 0) continue;
            final source = NotificationSource.values.where(
              (value) => value.name == target.substring(0, separator),
            );
            if (source.isEmpty) continue;
            final validIds = validTargets[source.single];
            if (validIds == null ||
                validIds.contains(target.substring(separator + 1))) {
              continue;
            }
            removedIds.add(entry.value);
            continue;
          }
          for (final source in NotificationSource.values) {
            final targetId = _legacySystemNotificationTargetId(
              entry.key,
              source,
            );
            if (targetId == null) continue;
            final validIds = validTargets[source];
            if (validIds == null || !validIds.contains(targetId)) {
              removedIds.add(entry.value);
            }
            break;
          }
        }
        return removedIds;
      },
    );
    await _cancelTrackedSystemNotificationIds(notificationIds);
  }

  String? _legacySystemNotificationTargetId(
    String key,
    NotificationSource source,
  ) {
    const terminalStatuses = {'completed', 'failed', 'interrupted'};
    final parts = key.split(':');
    if (source == NotificationSource.backgroundTask) {
      if (parts.length >= 4 &&
          parts[0] == source.name &&
          parts[1] == source.name &&
          terminalStatuses.contains(parts[3])) {
        return parts[2];
      }
      if (parts.length >= 3 &&
          parts[0] == source.name &&
          terminalStatuses.contains(parts[2])) {
        return parts[1];
      }
      if (parts.length >= 2 && terminalStatuses.contains(parts[1])) {
        return parts[0];
      }
      return null;
    }
    if (parts.length >= 3 &&
        parts[0] == source.name &&
        terminalStatuses.contains(parts[2])) {
      return parts[1];
    }
    return null;
  }

  int? _removeSystemNotificationIdentity(
    Map<String, int> eventIds,
    NotificationSource source,
    String eventId,
  ) {
    final notificationId = eventIds.remove('${source.name}:$eventId') ??
        (source == NotificationSource.backgroundTask
            ? eventIds.remove(eventId)
            : null);
    if (notificationId != null) {
      eventIds.removeWhere(
        (key, id) => key.startsWith('@target:') && id == notificationId,
      );
    }
    return notificationId;
  }

  String _systemNotificationTargetKey(NotificationPayload payload) =>
      '@target:${payload.source.name}:${payload.targetId}';

  Future<T> _updateSystemNotificationEventMap<T>(
    T Function(Map<String, int> eventIds) update,
  ) {
    final completer = Completer<T>();
    _systemNotificationEventMapQueue = _systemNotificationEventMapQueue.then((
      _,
    ) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final encoded = prefs.getString(_systemNotificationEventIdsKey);
        final eventIds = <String, int>{};
        if (encoded != null) {
          try {
            final decoded = jsonDecode(encoded);
            if (decoded is Map) {
              for (final entry in decoded.entries) {
                if (entry.key is String && entry.value is int) {
                  eventIds[entry.key as String] = entry.value as int;
                }
              }
            }
          } catch (error) {
            _logNotificationWarning(error, OperationLogStage.cleanup);
          }
        }
        final previousEventIds = Map<String, int>.of(eventIds);
        final result = update(eventIds);
        final unchanged = previousEventIds.length == eventIds.length &&
            previousEventIds.entries.every(
              (entry) => eventIds[entry.key] == entry.value,
            );
        if (unchanged) {
          completer.complete(result);
          return;
        }
        if (eventIds.isEmpty) {
          await prefs.remove(_systemNotificationEventIdsKey);
        } else if (!await prefs.setString(
          _systemNotificationEventIdsKey,
          jsonEncode(eventIds),
        )) {
          throw StateError('Could not persist system notification links.');
        }
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  void _dispatchNotificationTap(String payload) {
    NotificationTapTarget target;
    try {
      final decoded = jsonDecode(payload);
      target = decoded is Map
          ? NotificationTapTarget.fromJson(Map<String, dynamic>.from(decoded))
          : NotificationTapTarget(targetId: payload);
    } catch (_) {
      // Older notifications stored just the task ID in their payload.
      target = NotificationTapTarget(targetId: payload);
    }
    _pendingNotificationTap = target;
    unawaited(retryPendingNotificationTap());
  }

  // ========================================================================
  // Blocked/Denied Guide
  // ========================================================================

  /// Get a guide string for when notifications are blocked by the system.
  String get blockedGuide {
    final strings = appLocalizationsForLocale(_localeOverride);
    if (Platform.isAndroid) {
      return strings.notificationSettingsPermissionBlockedAndroid;
    } else if (Platform.isIOS) {
      return strings.notificationSettingsPermissionBlockedIos;
    }
    return strings.notificationSettingsPermissionBlockedGuide;
  }
}

/// Stroom adapter for the portable durable-notice request model.
class StroomNotice {
  const StroomNotice._();

  static Future<void> notify(NoticeRequest request) =>
      NotificationService().showNotification(
        source: NotificationSource.values.byName(request.target.source.name),
        targetId: request.target.id,
        eventId: request.id,
        resultId: request.target.resultId,
        title: request.title,
        body: request.body,
        typeLabel: request.typeLabel,
        success: request.success,
        error: request.error,
        taskKind: request.taskKind == null
            ? null
            : NotificationTaskKind.values.byName(request.taskKind!.name),
        notificationType: NotificationType.values.byName(request.kind.name),
        actions: request.actions
            ?.map((action) => action.kind == NoticeActionKind.custom
                ? NotificationActionMetadata.custom(action.customId!)
                : NotificationActionMetadata(
                    action:
                        NotificationActionId.values.byName(action.kind.name),
                  ))
            .toList(growable: false),
        motionId: request.motionId,
        occurredAt: request.occurredAt,
        completedCount: request.completedCount,
        failedCount: request.failedCount,
        silent: request.silent,
        allowSystemNotification: request.allowSystemNotification,
        isEventCurrent: request.isEventCurrent,
      );
}

// ============================================================================
// Payload
// ============================================================================

enum NotificationType {
  taskCompleted,
  taskFailed,
  updateReady,
  updateFailed,
  updateVerificationFailed,
}

enum NotificationEventResult { stored, duplicate, persistenceFailed }

/// Typed owners for notification destinations. New producers can add events
/// without borrowing background task IDs or changing existing task routing.
enum NotificationSource {
  backgroundTask,
  synthesis,
  catCatch,
  taskFlow,
  conversation,
  appUpdate,
  unknown,
}

/// Stable work kinds used to group foreground task results across locales.
enum NotificationTaskKind {
  ocr,
  asr,
  audioSeparation,
  chat,
  synthesis,
  taskFlow,
  catCatch,
  conversation,
}

class NotificationTapTarget {
  final String? eventId;
  final NotificationSource source;
  final String targetId;
  final String? resultId;

  const NotificationTapTarget({
    this.eventId,
    this.source = NotificationSource.backgroundTask,
    required this.targetId,
    this.resultId,
  });

  String get taskId => targetId;

  factory NotificationTapTarget.fromJson(Map<String, dynamic> json) {
    final sourceName = json['source'];
    final source = sourceName == null
        ? NotificationSource.backgroundTask
        : NotificationSource.values.firstWhere(
            (value) => value.name == sourceName,
            orElse: () => NotificationSource.unknown,
          );
    return NotificationTapTarget(
      eventId: json['eventId'] as String?,
      source: source,
      targetId: json['targetId'] as String? ?? json['taskId'] as String? ?? '',
      resultId: json['resultId'] as String?,
    );
  }
}

typedef NotificationNavigationResolver = Future<bool> Function(
  NotificationTapTarget target,
);

List<NotificationActionMetadata>? _restoreNotificationActions(Object? raw) {
  if (raw == null) return null;
  if (raw is! List) return const [];
  final restored = <NotificationActionMetadata>[];
  final seen = <String>{};
  for (final value in raw) {
    if (value is! Map || !value.keys.every((key) => key is String)) continue;
    final action = NotificationActionMetadata.fromJson(
      Map<String, dynamic>.from(value),
    );
    if (action == null || !seen.add(action.id)) continue;
    restored.add(action);
  }
  return List.unmodifiable(restored);
}

class NotificationPayload {
  final String eventId;
  final NotificationSource source;
  final NotificationTaskKind? taskKind;
  final String targetId;
  final String? resultId;
  final NotificationType type;
  final String title;
  final String? body;
  final String typeLabel;
  final List<NotificationActionMetadata>? actions;
  final String? motionId;
  final String? error;
  final DateTime? createdAt;
  final int completedCount;
  final int failedCount;

  const NotificationPayload({
    this.eventId = '',
    String? taskId,
    String? targetId,
    this.resultId,
    this.source = NotificationSource.backgroundTask,
    this.taskKind,
    required this.type,
    required this.title,
    this.body,
    required this.typeLabel,
    this.actions,
    this.motionId,
    this.error,
    this.createdAt,
    this.completedCount = 0,
    this.failedCount = 0,
  }) : targetId = targetId ?? taskId ?? '';

  /// Backwards-compatible accessor for background task producers and UI.
  String get taskId => targetId;

  bool get success =>
      type == NotificationType.taskCompleted ||
      type == NotificationType.updateReady;

  String get identityKey => '${source.name}:$eventId';

  DateTime get timestamp => createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, Object?> toJson() => {
        'eventId': eventId,
        'source': source.name,
        'targetId': targetId,
        'resultId': resultId,
        'taskId': taskId,
        'type': type.name,
        'title': title,
        'typeLabel': typeLabel,
        if (actions != null)
          'actions': actions!
              .where((entry) =>
                  entry.action != NotificationActionId.custom ||
                  NoticeActionRegistry.isValidId(entry.customId ?? ''))
              .map((entry) => entry.toJson())
              .toList(),
        if (motionId != null) 'motionId': motionId,
        if (taskKind != null) 'taskKind': taskKind!.name,
        'completedCount': completedCount,
        'failedCount': failedCount,
        'createdAt': timestamp.millisecondsSinceEpoch,
      };

  factory NotificationPayload.fromJson(Map<String, dynamic> json) {
    final typeName = json['type'];
    final type = NotificationType.values.firstWhere(
      (value) => value.name == typeName,
      orElse: () => throw const FormatException('Unknown notification type'),
    );
    final eventId = json['eventId'];
    final sourceName = json['source'];
    final source = sourceName == null
        ? NotificationSource.backgroundTask
        : NotificationSource.values.firstWhere(
            (value) => value.name == sourceName,
            orElse: () => NotificationSource.unknown,
          );
    final taskKindName = json['taskKind'];
    final taskKind = taskKindName is String
        ? NotificationTaskKind.values
            .where((value) => value.name == taskKindName)
            .firstOrNull
        : null;
    final targetId = json['targetId'] ?? json['taskId'];
    final resultId = json['resultId'];
    final title = json['title'];
    final rawActions = json['actions'];
    final motionId = json['motionId'];
    final typeLabel = json['typeLabel'];
    final completedCount = json['completedCount'];
    final failedCount = json['failedCount'];
    final createdAt = json['createdAt'];
    if (eventId is! String ||
        targetId is! String ||
        (resultId != null && resultId is! String) ||
        title is! String ||
        typeLabel is! String ||
        (completedCount != null && completedCount is! int) ||
        (failedCount != null && failedCount is! int) ||
        createdAt is! int) {
      throw const FormatException('Invalid notification record');
    }
    return NotificationPayload(
      eventId: eventId,
      source: source,
      taskKind: taskKind,
      targetId: targetId,
      resultId: resultId as String?,
      type: type,
      title: title,
      body: null,
      typeLabel: typeLabel,
      actions: _restoreNotificationActions(rawActions),
      motionId: motionId is String ? motionId : null,
      completedCount: math.max(
        0,
        completedCount as int? ??
            (source == NotificationSource.conversation
                ? 0
                : type == NotificationType.taskCompleted
                    ? 1
                    : 0),
      ),
      failedCount: math.max(
        0,
        failedCount as int? ??
            (source == NotificationSource.conversation
                ? 0
                : type == NotificationType.taskFailed
                    ? 1
                    : 0),
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAt),
    );
  }
}

/// Persistable, allowlisted action metadata. Unknown or malformed records are
/// ignored during restore so older/newer versions can share an inbox safely.
enum NotificationActionId { openTarget, openResult, retry, share, custom }

class NotificationActionMetadata {
  final NotificationActionId action;
  final String? customId;

  String get id => customId ?? 'builtin:${action.name}';

  const NotificationActionMetadata({
    required this.action,
  }) : customId = null;

  const NotificationActionMetadata.custom(String id)
      : customId = id,
        action = NotificationActionId.custom;

  Map<String, Object?> toJson() =>
      customId == null ? {'action': action.name} : {'customId': customId};

  static NotificationActionMetadata? fromJson(Map<String, dynamic> json) {
    if (json.containsKey('customId')) {
      final customId = json['customId'];
      if (customId is String &&
          !json.containsKey('action') &&
          NoticeActionRegistry.isValidId(customId)) {
        return NotificationActionMetadata.custom(customId);
      }
      return null;
    }
    final actionName = json['action'];
    if (actionName is! String) {
      return null;
    }
    final action = NotificationActionId.values
        .where((value) => value.name == actionName)
        .firstOrNull;
    if (action == null || action == NotificationActionId.custom) return null;
    return NotificationActionMetadata(action: action);
  }
}

// ============================================================================
// In-App Banner Widget
// ============================================================================

/// Shows an animated floating frosted-glass banner inside the app when a
/// notification arrives.
class InAppNotificationBanner extends StatefulWidget {
  final NotificationPayload payload;
  final Locale? locale;
  final bool isDark;
  final VoidCallback onDismiss;

  const InAppNotificationBanner({
    super.key,
    required this.payload,
    this.locale,
    required this.isDark,
    required this.onDismiss,
  });

  @override
  State<InAppNotificationBanner> createState() =>
      _InAppNotificationBannerState();
}

class _InAppNotificationBannerState extends State<InAppNotificationBanner>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late final Animation<Offset> _slideAnimation;
  Timer? _dismissTimer;
  Duration? _scheduledDismissal;
  Duration? _remainingDismissal;
  int _dismissalGeneration = 0;
  bool _dismissStarted = false;
  bool _appVisible = false;
  bool _tickerEnabled = true;
  double _measuredOverflow = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _appVisible =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    _controller.forward();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appVisible = state == AppLifecycleState.resumed;
    _scheduleDismissal(_measuredOverflow, _appVisible && _tickerEnabled);
  }

  @override
  void didUpdateWidget(covariant InAppNotificationBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.payload.taskId != widget.payload.taskId ||
        oldWidget.payload.type != widget.payload.type ||
        oldWidget.payload.title != widget.payload.title) {
      _dismissTimer?.cancel();
      _dismissTimer = null;
      _scheduledDismissal = null;
      _remainingDismissal = null;
      _dismissStarted = false;
      _dismissalGeneration++;
      _controller.forward();
    }
  }

  void _dismiss() {
    if (_dismissStarted) return;
    _dismissStarted = true;
    final generation = ++_dismissalGeneration;
    _dismissTimer?.cancel();
    _dismissTimer = null;
    _controller.reverse().then((_) {
      if (mounted && generation == _dismissalGeneration) widget.onDismiss();
    });
  }

  void _scheduleDismissal(double overflow, bool visible) {
    if (!visible) {
      _pauseDismissalTimer();
      return;
    }
    // ConstrainedText waits 1s before motion, traverses each way at 24 px/s,
    // and pauses 2s at both endpoints. The banner entrance runs concurrently
    // with the initial wait, so it does not add to the reveal cycle.
    final travelMilliseconds = math.max(1, (overflow / 24 * 1000).round());
    final duration = overflow <= 0
        ? const Duration(seconds: 4)
        : Duration(milliseconds: 5000 + 2 * travelMilliseconds);
    if (_dismissStarted) return;
    if (duration == _scheduledDismissal && _dismissTimer != null) return;
    if (duration != _scheduledDismissal) {
      _dismissTimer?.cancel();
      _dismissTimer = null;
      _remainingDismissal = duration;
      _scheduledDismissal = duration;
    }
    _remainingDismissal ??= duration;
    const tick = Duration(milliseconds: 50);
    _dismissTimer = Timer.periodic(tick, (timer) {
      final remaining = _remainingDismissal ?? Duration.zero;
      if (remaining <= tick) {
        timer.cancel();
        _dismissTimer = null;
        _remainingDismissal = Duration.zero;
        if (mounted) _dismiss();
      } else {
        _remainingDismissal = remaining - tick;
      }
    });
  }

  void _pauseDismissalTimer() {
    final timer = _dismissTimer;
    if (timer == null) return;
    timer.cancel();
    _dismissTimer = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isSuccess = widget.payload.success;
    final strings = appLocalizationsForLocale(widget.locale);
    final isDark = widget.isDark;
    // 前景色：浅色主题用深色文字，深色主题用白色文字。
    final fg = isDark ? Colors.white : Colors.black87;
    // 成功/失败色只用在最前面的图标块上，卡片本身是毛玻璃透明。
    final accent = isSuccess ? Colors.green.shade600 : Colors.red.shade600;

    return SlideTransition(
      position: _slideAnimation,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          // 悬浮阴影，让卡片与页面内容分离。
          // 注意：阴影位于 BackdropFilter 之下，会被模糊采样进卡片
          // 内部，因此透明度/偏移不宜过大，否则卡片内部会染上
          // 不均匀的暗色（深色模式下尤其明显）。
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.15),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          // 毛玻璃：模糊背景 + 半透明填充 + 细描边
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.6),
                border: Border.all(
                  color: Colors.white.withValues(alpha: isDark ? 0.15 : 0.5),
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  // 唯一带纯色的元素：成功打勾（绿）/ 失败（红）
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isSuccess ? Icons.check : Icons.close,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isSuccess
                              ? strings.notificationBannerTaskCompletedHeading
                              : strings.notificationBannerTaskFailedHeading,
                          style: TextStyle(
                            color: fg,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 2),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final titleStyle = TextStyle(
                              color: fg.withValues(alpha: 0.7),
                              fontSize: 12,
                            );
                            final direction = Directionality.of(context);
                            final textScaler = MediaQuery.textScalerOf(context);
                            final locale = widget.locale ??
                                Localizations.maybeLocaleOf(context);
                            final painter = TextPainter(
                              text: TextSpan(
                                text: widget.payload.title,
                                style: titleStyle,
                              ),
                              textDirection: direction,
                              textScaler: textScaler,
                              locale: locale,
                              maxLines: 1,
                              ellipsis: '…',
                            )..layout(maxWidth: constraints.maxWidth);
                            final measured = TextPainter(
                              text: TextSpan(
                                text: widget.payload.title,
                                style: titleStyle,
                              ),
                              textDirection: direction,
                              textScaler: textScaler,
                              locale: locale,
                              maxLines: 1,
                            )..layout();
                            final overflow = painter.didExceedMaxLines
                                ? (measured.width - constraints.maxWidth)
                                    .clamp(0.0, double.infinity)
                                    .toDouble()
                                : 0.0;
                            final reducedMotion =
                                MediaQuery.disableAnimationsOf(context);
                            _tickerEnabled =
                                TickerMode.valuesOf(context).enabled;
                            final timingOverflow =
                                reducedMotion ? 0.0 : overflow;
                            _measuredOverflow = timingOverflow;
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted) {
                                _scheduleDismissal(
                                  _measuredOverflow,
                                  _appVisible && _tickerEnabled,
                                );
                              }
                            });
                            return ConstrainedText(
                              widget.payload.title,
                              style: titleStyle,
                              locale: locale,
                              maxLines:
                                  reducedMotion && overflow > 0 ? null : 1,
                              overflow: TextOverflow.ellipsis,
                              semanticsLabel: widget.payload.title,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _dismiss,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close,
                        color: fg.withValues(alpha: 0.7),
                        size: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
