import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb, setEquals, TargetPlatform;
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' as material_ui;
import 'package:dynamic_color/dynamic_color.dart';

import 'dart:async';
import 'dart:io' show exit, Platform;

import 'l10n/app_localizations.dart';
import 'pages/home_page.dart';
import 'pages/assistant_selection_page.dart' show rootRouteObserver;
import 'pages/chat_page.dart';
import 'pages/files_page.dart';
import 'pages/settings_page.dart';
import 'pages/unified_task_list_page.dart';
import 'pages/unified_task_list/task_utils.dart'
    show validTaskNotificationTargets;
import 'providers/theme_provider.dart';
import 'providers/locale_provider.dart';
import 'providers/update_provider.dart';
import 'providers/notification_provider.dart';
import 'providers/conversation_provider.dart';
import 'providers/background_task_provider.dart';
import 'catcatch/providers/catcatch_provider.dart';
import 'providers/task_provider.dart';
import 'services/app_log_service.dart';
import 'services/background_service.dart';
import 'services/desktop_app_service.dart';
import 'services/macos_menu_service.dart';
import 'services/notification_service.dart';
import 'task_flow/providers/task_flow_execution_provider.dart';
import 'services/snapshot_service.dart';
import 'widgets/update_dialog.dart';
import 'widgets/quit_confirmation_dialog.dart';
import 'widgets/tap_outside_unfocus.dart';
import 'widgets/stroom_menu_style.dart';
import 'widgets/notification_flow_overlay.dart';
import 'pages/video_gallery_shared.dart' show galleryFullscreen;

import 'widgets/constrained_text.dart';

/// 启动后任务（更新检查 + 备份检查）的进程级去重标记。
///
/// 放在 State 之外：错误边界「重试」会重新挂载 [Application]
/// （State 字段会复位导致任务重复执行、弹窗叠加），而应用进程
/// 内这些任务只需要执行一次。
bool _postStartupTasksStarted = false;

/// 启动页渐出完成通知。
///
/// 启动后任务（更新检查/备份检查）的对话框必须在启动页不再遮挡 UI
/// 之后才显示 —— 否则对话框渲染在不透明的启动页之下，用户看不到也
/// 无法交互。StartupApp 在开始渐出时置为 `true`；
/// 测试中直接泵 Application 时手动置位。
final ValueNotifier<bool> startupReadyNotifier = ValueNotifier<bool>(false);

/// 复位启动后任务标记。
///
/// 生产用途：错误边界「重试」前调用 —— 第一次启动构建失败时任务
/// 已在坏实例上启动过（标记被消耗），重试后的健康实例必须重新执行
/// 更新检查与备份检查。
/// 测试用途：每个测试用例复位以获得完整的启动后流程。
void resetPostStartupTasksFlag() {
  _postStartupTasksStarted = false;
}

class Application extends ConsumerStatefulWidget {
  const Application({super.key});

  static const localizationsDelegates = [
    ...AppLocalizations.localizationsDelegates,
    // ProImageEditor and its subroutes use material_ui's own localizations.
    ...material_ui.GlobalMaterialLocalizations.delegates,
  ];

  @override
  ConsumerState<Application> createState() => _ApplicationState();
}

class _ApplicationState extends ConsumerState<Application>
    with WidgetsBindingObserver {
  /// Global key for the MaterialApp's Navigator, used to show the
  /// update dialog from a context that is INSIDE the navigator.
  ///
  /// This is necessary because [_checkForUpdatesOnStartup] runs from
  /// [initState], whose BuildContext lives ABOVE the MaterialApp's
  /// Navigator. Using [navigatorKey.currentContext] ensures
  /// [showDialog] can find [MaterialLocalizations] and the
  /// [NavigatorState] it needs.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  MacOSMenuService? _macOSMenuService;
  bool _desktopQuitConfirmationRegistered = false;
  Future<void> _showUpdateDialog() async {
    if (!mounted) return;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    await UpdateDialogPresentation.show(
      context,
      beforeShow: () async {
        final notifier = ref.read(updateProvider.notifier);
        notifier.keepDownloadInForeground();
        var restoredReadyPackage = false;
        for (final payload in ref.read(notificationInboxProvider)) {
          const suffix = ':updateReady';
          if (payload.source != NotificationSource.appUpdate ||
              payload.targetId != 'app-update' ||
              payload.type != NotificationType.updateReady ||
              !payload.eventId.endsWith(suffix)) {
            continue;
          }
          final attemptId = payload.eventId.substring(
            0,
            payload.eventId.length - suffix.length,
          );
          final version = payload.typeLabel.replaceFirst(RegExp(r'^v'), '');
          final current = ref.read(updateProvider);
          final currentAttempt = current.updateAttemptId;
          if (attemptId.isEmpty ||
              version.isEmpty ||
              (current.latestVersion != null &&
                  current.latestVersion != version) ||
              (currentAttempt != null && currentAttempt != attemptId)) {
            continue;
          }
          restoredReadyPackage = await notifier.restoreCompletedUpdateAttempt(
            attemptId: attemptId,
            version: version,
          );
          if (restoredReadyPackage) break;
        }
        // A ready event is the durable reference that lets startup retain and
        // restore its staged package. Keep it until the user installs or
        // dismisses that update. Other update notices are consumed on open.
        if (!restoredReadyPackage &&
            ref.read(notificationInboxProvider).any(
              (item) => item.source == NotificationSource.appUpdate,
            )) {
          try {
            await ref
                .read(notificationInboxProvider.notifier)
                .removeTarget(NotificationSource.appUpdate, 'app-update');
          } catch (error) {
            debugPrint(
              '[Application] Could not clear update notification: $error',
            );
          }
        }
      },
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ref.read(localeProvider.notifier).load());

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
      _macOSMenuService = MacOSMenuService(_navigatorKey)..attach();
    }

    // 桌面端：把「退出确认」注入托盘服务（关闭窗口/完全退出时使用），
    // 并在首帧后启用「关闭窗口 → 最小化到托盘」行为。
    if (DesktopAppService.isDesktopPlatform) {
      _desktopQuitConfirmationRegistered = true;
      DesktopAppService.instance.onQuitConfirmation = _confirmQuitBeforeExit;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(DesktopAppService.instance.setupTrayAndCloseBehavior());
      });
    }

    // 在进入主界面后执行启动后流程（非 Web 端）：
    // 1. 检查更新（必须弹窗而非静默）
    // 2. 检查备份存储授权 + 自动备份（与检查更新并行）
    // 启动后任务等 StartupApp 开始渐出（startupReadyNotifier）后才执行：
    // 对话框不能被不透明的启动页遮住。
    if (!kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        startupReadyNotifier.addListener(_onStartupReady);
        if (startupReadyNotifier.value) {
          _onStartupReady();
        }
      });
    }

    final notifications = NotificationService();
    notifications.onNotificationEvent = (payload, _) async {
      if (!mounted) return NotificationEventResult.persistenceFailed;
      try {
        final accepted =
            await ref.read(notificationInboxProvider.notifier).add(payload);
        if (!accepted) return NotificationEventResult.duplicate;
        return NotificationEventResult.stored;
      } catch (error) {
        debugPrint('[Application] Could not save in-app notification: $error');
        return NotificationEventResult.persistenceFailed;
      }
    };
    notifications.onInAppNotification = (payload) {
      if (!mounted) return;
      final provider = notificationAnnouncementProvider.notifier;
      ref.read(provider).state++;
    };
    notifications.isConversationTargetValid = (conversationId) => ref
        .read(conversationsProvider)
        .any((conversation) => conversation.id == conversationId);
    notifications.isNotificationTargetValid = (source, targetId) =>
        !ref.read(taskNotificationTargetsReadyProvider) ||
        (_notificationTargets()[source]?.contains(targetId) ?? false);
    notifications.isTaskResultVisible = (source, targetId) =>
        source == NotificationSource.conversation
            ? _isConversationVisible(targetId)
            : ref
                .read(visibleTaskResultTargetsProvider)
                .contains(notificationTargetVisibilityKey(source, targetId));
    notifications.onNotificationTargetReplaced = (source, targetId) async {
      unawaited(
        ref
            .read(notificationInboxProvider.notifier)
            .removeTarget(
              source,
              targetId,
              cancelSystemNotifications: false,
            )
            .catchError((Object error) {
          debugPrint(
              '[Application] Could not clear replaced notification: $error');
        }),
      );
    };
    notifications.onNotificationEventDiscarded =
        (payload) => ref.read(notificationInboxProvider.notifier).removeEvent(
              payload.source,
              payload.eventId,
            );
    notifications.onNotificationTap = _openSystemNotification;
  }

  Future<bool> _openSystemNotification(NotificationTapTarget target) async {
    if (!mounted ||
        !ref.read(taskNotificationTargetsReadyProvider) ||
        !{
          NotificationSource.backgroundTask,
          NotificationSource.synthesis,
          NotificationSource.catCatch,
          NotificationSource.taskFlow,
          NotificationSource.conversation,
          NotificationSource.appUpdate,
        }.contains(target.source) ||
        !_hasNotificationTarget(target)) {
      return false;
    }
    final accepted = Completer<bool>();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        accepted.complete(false);
        return;
      }
      final navigator = _navigatorKey.currentState;
      if (navigator == null) {
        accepted.complete(false);
        return;
      }
      try {
        if (target.source == NotificationSource.appUpdate) {
          if (target.targetId != 'app-update' || target.eventId == null) {
            accepted.complete(false);
            return;
          }
          final payload = ref
              .read(notificationInboxProvider)
              .where((item) => item.source == target.source)
              .where((item) => item.eventId == target.eventId)
              .firstOrNull;
          if (payload == null) {
            accepted.complete(false);
            return;
          }
          final typeSuffix = ':${payload.type.name}';
          if (!payload.eventId.endsWith(typeSuffix)) {
            accepted.complete(false);
            return;
          }
          final attemptId =
              payload.eventId.substring(0, payload.eventId.length - typeSuffix.length);
          final version = payload.typeLabel.replaceFirst(RegExp(r'^v'), '');
          final notifier = ref.read(updateProvider.notifier);
          var update = ref.read(updateProvider);
          if (update.updateAttemptId != null &&
              update.updateAttemptId != attemptId) {
            await ref
                .read(notificationInboxProvider.notifier)
                .removeEvent(payload.source, payload.eventId);
            accepted.complete(false);
            return;
          }
          if (payload.type != NotificationType.updateReady &&
              (update.latestVersion != version || !update.updateAvailable)) {
            if (update.error == null) {
              await notifier.checkForUpdate(silent: false, manual: true);
              update = ref.read(updateProvider);
            }
            if (update.error != null) {
              final restored = notifier.restoreFailedUpdateAttempt(
                attemptId: attemptId,
                version: version,
                verificationFailed:
                    payload.type == NotificationType.updateVerificationFailed,
              );
              if (!restored) {
                await ref
                    .read(notificationInboxProvider.notifier)
                    .removeEvent(payload.source, payload.eventId);
                accepted.complete(false);
                return;
              }
              update = ref.read(updateProvider);
            } else {
              final matchingReleaseIndex = update.availableVersions?.indexWhere(
                    (release) => release.version == version,
                  ) ??
                  -1;
              if (matchingReleaseIndex < 0) {
                await ref
                    .read(notificationInboxProvider.notifier)
                    .removeEvent(payload.source, payload.eventId);
                accepted.complete(false);
                return;
              }
              notifier.selectVersion(matchingReleaseIndex);
              update = ref.read(updateProvider);
            }
          }
          if (update.updateAttemptId != attemptId ||
              (!update.downloadComplete && update.downloadError == null)) {
            if (payload.type == NotificationType.updateReady) {
              final restored = await notifier.restoreCompletedUpdateAttempt(
                attemptId: attemptId,
                version: version,
              );
              if (!restored) {
                await ref
                    .read(notificationInboxProvider.notifier)
                    .removeEvent(payload.source, payload.eventId);
                accepted.complete(false);
                return;
              }
            } else if (payload.type == NotificationType.updateFailed ||
                payload.type == NotificationType.updateVerificationFailed) {
              notifier.restoreFailedUpdateAttempt(
                attemptId: attemptId,
                version: version,
                verificationFailed:
                    payload.type == NotificationType.updateVerificationFailed,
              );
            }
            update = ref.read(updateProvider);
          }
          if (update.updateAttemptId != attemptId ||
              (!update.downloadComplete && update.downloadError == null)) {
            accepted.complete(false);
            return;
          }
          unawaited(_showUpdateDialog());
          accepted.complete(true);
          return;
        }
        if (target.source == NotificationSource.conversation) {
          if (_isConversationVisible(target.targetId)) {
            accepted.complete(true);
            return;
          }
          if (!ref
              .read(conversationsProvider)
              .any((item) => item.id == target.targetId)) {
            accepted.complete(false);
            return;
          }
          ref.read(activeConversationIdProvider.notifier).state =
              target.targetId;
          ref.read(selectedPageProvider.notifier).state = AppPage.chat;
          unawaited(navigator.pushNamed<void>('/chat'));
          WidgetsBinding.instance.addPostFrameCallback((_) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) {
                accepted.complete(false);
                return;
              }
              accepted.complete(_isConversationVisible(target.targetId));
            });
            WidgetsBinding.instance.ensureVisualUpdate();
          });
          WidgetsBinding.instance.ensureVisualUpdate();
          return;
        }
        unawaited(navigator.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => UnifiedTaskListPage(
              initialTaskId: target.targetId,
              initialTaskSource: target.source,
              initialNotificationEventId: target.eventId,
            ),
          ),
        ));
        accepted.complete(true);
      } catch (error) {
        debugPrint('[Application] Could not open notification: $error');
        accepted.complete(false);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    final opened = await accepted.future;
    // A system tap may target an already visible conversation. Clear the
    // conversation target even when the OS-only alert has no inbox row.
    if (opened && mounted && target.source == NotificationSource.conversation) {
      await ref
          .read(notificationInboxProvider.notifier)
          .removeTarget(target.source, target.targetId);
    }
    return opened;
  }

  bool _hasNotificationTarget(NotificationTapTarget target) =>
      _notificationTargets()[target.source]?.contains(target.targetId) ?? false;

  bool _isConversationVisible(String conversationId) =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ref.read(selectedPageProvider) == AppPage.chat &&
      ref.read(activeConversationIdProvider) == conversationId &&
      ref.read(visibleChatConversationIdsProvider).contains(conversationId);

  Map<NotificationSource, Set<String>> _notificationTargets() {
    final update = ref.read(updateProvider);
    final hasPersistedUpdateEvent = ref
        .read(notificationInboxProvider)
        .any((payload) => payload.source == NotificationSource.appUpdate);
    final updateTargetIds = hasPersistedUpdateEvent ||
            (update.updateAttemptId != null &&
                (update.downloadComplete || update.downloadError != null))
        ? <String>{'app-update'}
        : <String>{};
    return {
      NotificationSource.appUpdate: updateTargetIds,
      ...validTaskNotificationTargets(
        flowExecutions: ref.read(taskFlowExecutionsProvider),
        backgroundTasks: ref.read(backgroundTasksProvider),
        synthesisTasks: ref.read(taskListProvider),
        catCatchTasks: ref.read(catcatchTasksProvider),
      ),
      NotificationSource.conversation: ref
          .read(conversationsProvider)
          .map((conversation) => conversation.id)
          .toSet(),
    };
  }

  void _retainNotificationTargets() {
    if (!mounted || !ref.read(taskNotificationTargetsReadyProvider)) return;
    unawaited(
      ref
          .read(notificationInboxProvider.notifier)
          .retainTargetsBySource(_notificationTargets())
          .catchError((Object error) {
        debugPrint('[Application] Notification cleanup failed: $error');
      }),
    );
  }

  bool _sameTaskIds<T>(
    List<T>? previous,
    List<T> current,
    String Function(T) idOf,
  ) {
    if (previous == null || previous.length != current.length) return false;
    final previousIds = previous.map(idOf).toSet();
    return current.every((task) => previousIds.contains(idOf(task)));
  }

  /// 「关闭即退出」模式下，确认对话框打开期间的重复关闭事件保护。
  /// （拦截永远开启，每次点 X 都会触发 onWindowClose。）
  bool _quitConfirmInProgress = false;

  /// 桌面端「关闭即退出」/「完全退出应用」前的确认。
  ///
  /// 退出会立即中断所有运行中的任务：若有任务正在运行，弹窗确认；
  /// 没有运行任务时直接放行。返回 true 表示用户确认退出。
  Future<bool> _confirmQuitBeforeExit() async {
    if (_quitConfirmInProgress) return false;
    _quitConfirmInProgress = true;
    try {
      final runningCount = ref
          .read(backgroundTasksProvider)
          .where((t) => t.status == TaskStatus.running)
          .length;
      if (runningCount == 0) return true;

      final navigatorContext = _navigatorKey.currentContext;
      if (navigatorContext == null || !navigatorContext.mounted) return true;

      try {
        return await showQuitConfirmationDialog(
          navigatorContext,
          runningTaskCount: runningCount,
        );
      } catch (e) {
        // 对话框异常（例如导航器不可用）：降级为直接退出，
        // 绝不阻塞用户关闭窗口。
        debugPrint('[Application] 退出确认对话框失败: $e');
        return true;
      }
    } catch (e) {
      debugPrint('[Application] 检查运行任务失败，放行退出: $e');
      return true;
    } finally {
      _quitConfirmInProgress = false;
    }
  }

  @override
  void dispose() {
    NotificationService()
      ..onNotificationEvent = null
      ..onNotificationTargetReplaced = null
      ..onNotificationEventDiscarded = null
      ..onNotificationTap = null
      ..onInAppNotification = null
      ..isTaskResultVisible = null
      ..isConversationTargetValid = null
      ..isNotificationTargetValid = null;
    _macOSMenuService?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    startupReadyNotifier.removeListener(_onStartupReady);
    if (_desktopQuitConfirmationRegistered &&
        DesktopAppService.instance.onQuitConfirmation ==
            _confirmQuitBeforeExit) {
      DesktopAppService.instance.onQuitConfirmation = null;
    }
    _desktopQuitConfirmationRegistered = false;
    super.dispose();
  }

  /// 启动页开始渐出（或测试中手动置位）后执行启动后任务。
  void _onStartupReady() {
    if (!mounted) return;
    unawaited(NotificationService().retryPendingNotificationTap());
    _runPostStartupTasks();
  }

  /// 执行启动后流程：
  /// - 检查更新（有更新必须弹窗）
  /// - 创建私有目录结构化快照（静默，1 小时规则限频；失败只记日志）
  Future<void> _runPostStartupTasks() async {
    if (_postStartupTasksStarted) return;
    _postStartupTasksStarted = true;

    await AppLogService.info('Application', '开始执行启动后任务');
    // 启动时清理过期日志
    unawaited(AppLogService.cleanupOldLogs().catchError((_) {}));

    // 并行执行两个启动后任务：
    // 1. 检查更新（含清理残留安装包）
    // 2. 静默创建结构化快照
    await Future.wait([_checkForUpdatesOnStartup(), _createStartupSnapshot()]);
    await AppLogService.info('Application', '启动后任务执行完成');
  }

  /// 启动后静默创建结构化快照。
  ///
  /// 新架构下自动备份完全隐形：私有目录、结构化数据、启动动画后
  /// 执行、1 小时规则限频。快照失败 ≠ 数据损坏 —— 只记日志跳过，
  /// 由数据完整性校验 + 自动回滚体系兜底，不打扰用户。
  Future<void> _createStartupSnapshot() async {
    try {
      final snapshot = await SnapshotService.createSnapshot();
      if (snapshot != null) {
        debugPrint('[Application] 启动后快照完成: ${snapshot.path}');
      }
    } catch (e, stack) {
      debugPrint('[Application] 启动后快照失败: $e');
      debugPrint('[Application] Snapshot stack: $stack');
    }
  }

  // ---------------------------------------------------------------
  // 生命周期检测：更新后热恢复处理
  // ---------------------------------------------------------------
  //
  // 设计原理：
  //
  // 当用户在 app 内触发 APK 安装后，有两种可能的后续路径：
  //
  // 路径 A — Kotlin onNewIntent 处理（首选）
  //   用户从安装器点击"打开" → 系统发送 Intent → Kotlin onNewIntent()
  //   检测到 SharedPreferences 标记 → 清标记 → 调度 AlarmManager →
  //   finishAffinity() + killProcess() → 干净的冷启动
  //   这是首选路径，对用户无感。
  //
  // 路径 B — Dart 热恢复处理（备选）
  //   如果 Kotlin 处理失败（例如异常、权限不足），
  //   didChangeAppLifecycleState(resumed) 被调用。
  //   此处理程序检查 SharedPreferences 标记，
  //   如果存在则提示用户手动重启。
  //
  // 用户取消安装的场景：
  //   用户按返回键取消安装器 → app 恢复 → resumed 被调用。
  //   此时 isPendingRestartInMemory 为 false（已在 paused 时清除），
  //   但 SharedPreferences 标记仍在。然而 dialog 只会在
  //   isPendingRestartInMemory 为 true 时触发，因为 SharedPreferences
  //   标记无法区分"安装完成"和"安装取消"。
  //   所以正确的行为是：仅当 in-memory 标记为 true 时才显示 dialog。
  //   但 in-memory 标记在 paused 时已清除... 这又回到了原点。
  //
  // 最终方案：
  //   paused 时不清除 in-memory 标记。
  //   而是利用 Kotlin onNewIntent() 作为主要处理方式。
  //   Dart 侧仅作为备选：当 Kotlin 处理失败时，
  //   检查 SharedPreferences 标记，如果存在则提示用户。
  //   Kotlin 处理成功后进程被杀死，Dart 备选不会执行。
  //
  //   用户取消安装的场景：
  //   - Kotlin onNewIntent 不触发（没有新的 Intent）
  //   - Dart resumed 被调用，isPendingRestartInMemory 为 true
  //   - 检查 SharedPreferences 标记 → 仍存在
  //   - 但我们无法区分"安装完成"和"取消"
  //   - 用 hasPendingUpdateRestart 验证标记确实存在
  //   - 如果存在：显示对话框让用户选择是否重启（无害）
  //   - 如果用户选择"稍后"：清除标记，继续使用
  // ---------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(NotificationService().retryPendingNotificationTap());

    // Android：回到前台时补武装保活看门狗。
    // 系统撤销「精确闹钟」权限会静默删除所有精确闹钟且不发广播，
    // 应用回到前台是唯一可靠的补武装时机。
    unawaited(rearmKeepAliveOnResume());

    if (!isPendingRestartInMemory) return;

    // Check SharedPreferences flag to confirm it's a real update scenario
    // (not a stale in-memory flag from a previous failed install).
    hasPendingUpdateRestart().then<void>((bool hasPrefsFlag) {
      if (!hasPrefsFlag) {
        // SharedPreferences flag cleared externally（例如 Kotlin 侧已处理）：
        // 同步清除内存标记，避免每次 resume 都重复读取 prefs。
        setPendingRestartInMemory(false);
        return;
      }
      if (!mounted) return;

      final navigatorContext = _navigatorKey.currentContext;
      if (navigatorContext == null || !navigatorContext.mounted) return;

      debugPrint(
        '[Application] Warm resume after APK install detected — '
        'showing restart dialog (Kotlin handler may have failed)',
      );

      // Clear both flags immediately to prevent re-entry
      setPendingRestartInMemory(false);
      unawaited(
        clearPendingUpdateRestart().catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          debugPrint(
            '[Application] Failed to clear update restart flag: $error',
          );
        }),
      );

      showDialog<void>(
        context: navigatorContext,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                Icons.system_update,
                color: Theme.of(ctx).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ConstrainedText(
                  AppLocalizations.of(ctx)!.updateRestartDialogTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: Text(AppLocalizations.of(ctx)!.updateRestartDialogBody),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                // User chose to continue — hope for the best
              },
              child: ConstrainedText(
                AppLocalizations.of(ctx)!.updateRestartDialogLater,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _exitApp();
              },
              child: ConstrainedText(
                AppLocalizations.of(ctx)!.updateRestartDialogNow,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }).catchError((Object error, StackTrace stackTrace) {
      debugPrint(
        '[Application] Failed to read update restart flag: $error',
      );
    });
  }

  /// Exits the application (triggers clean cold start on next launch).
  void _exitApp() {
    try {
      if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        SystemNavigator.pop();
      } else if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
        exit(0);
      }
    } catch (e) {
      debugPrint('[Application] Failed to exit app: $e');
    }
  }

  Future<void> _checkForUpdatesOnStartup() async {
    final notifier = ref.read(updateProvider.notifier);

    // Preserve completed packages only while their matching ready event is
    // still actionable in the persisted in-app notification inbox.
    final resumableAttempts = <String, String>{};
    for (final payload in ref.read(notificationInboxProvider)) {
      const suffix = ':updateReady';
      if (payload.source != NotificationSource.appUpdate ||
          payload.targetId != 'app-update' ||
          payload.type != NotificationType.updateReady ||
          !payload.eventId.endsWith(suffix)) {
        continue;
      }
      final attemptId =
          payload.eventId.substring(0, payload.eventId.length - suffix.length);
      final version = payload.typeLabel.replaceFirst(RegExp(r'^v'), '');
      if (attemptId.isNotEmpty && version.isNotEmpty) {
        resumableAttempts[attemptId] = version;
      }
    }
    await notifier.cleanupStaleInstallerFiles(
      resumableAttempts: resumableAttempts,
    );

    // Load persisted pre-release preference before checking
    await notifier.loadAcceptPreRelease();

    // 直接请求 GitHub API 检查最新版本
    // silent=false 表示有更新时必须弹窗通知用户
    await notifier.checkForUpdate(silent: false, manual: false);

    // 如果发现有新版本，弹出更新面板
    if (mounted) {
      final state = ref.read(updateProvider);
      if (state.updateAvailable) {
        unawaited(_showUpdateDialog());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(updateProvider, (previous, next) {
      final oldAttempt = previous?.updateAttemptId;
      final newAttempt = next.updateAttemptId;
      if (newAttempt != null && oldAttempt != newAttempt) {
        final hasMatchingReadyEvent = next.downloadComplete &&
            ref.read(notificationInboxProvider).any(
                  (payload) =>
                      payload.source == NotificationSource.appUpdate &&
                      payload.targetId == 'app-update' &&
                      payload.type == NotificationType.updateReady &&
                      payload.eventId == '$newAttempt:updateReady' &&
                      payload.typeLabel.replaceFirst(RegExp(r'^v'), '') ==
                          next.latestVersion,
                );
        if (hasMatchingReadyEvent) return;
        unawaited(
          ref
              .read(notificationInboxProvider.notifier)
              .removeTarget(NotificationSource.appUpdate, 'app-update'),
        );
      }
    });
    ref.listen(taskNotificationTargetsReadyProvider, (_, ready) {
      if (!ready) return;
      _retainNotificationTargets();
      unawaited(NotificationService().retryPendingNotificationTap());
    });
    ref.listen(conversationsProvider, (previous, conversations) {
      if (ref.read(taskNotificationTargetsReadyProvider) &&
          !_sameTaskIds(
            previous,
            conversations,
            (conversation) => conversation.id,
          )) {
        _retainNotificationTargets();
      }
    });
    ref.listen(backgroundTasksProvider, (previous, tasks) {
      if (ref.read(taskNotificationTargetsReadyProvider) &&
          !_sameTaskIds(previous, tasks, (task) => task.id)) {
        _retainNotificationTargets();
      }
    });
    ref.listen(taskListProvider, (previous, tasks) {
      if (ref.read(taskNotificationTargetsReadyProvider) &&
          !_sameTaskIds(previous, tasks, (task) => task.id)) {
        _retainNotificationTargets();
      }
    });
    ref.listen(catcatchTasksProvider, (previous, tasks) {
      if (ref.read(taskNotificationTargetsReadyProvider) &&
          !_sameTaskIds(previous, tasks, (task) => task.id)) {
        _retainNotificationTargets();
      }
    });
    ref.listen(taskFlowExecutionsProvider, (previous, flows) {
      if (!ref.read(taskNotificationTargetsReadyProvider)) return;
      final previousTaskIds = previous
          ?.expand((flow) => flow.subTasks)
          .map((step) => step.subTaskId)
          .toSet();
      final taskIds = flows
          .expand((flow) => flow.subTasks)
          .map((step) => step.subTaskId)
          .toSet();
      if (!_sameTaskIds(previous, flows, (flow) => flow.id) ||
          previousTaskIds == null ||
          !setEquals(previousTaskIds, taskIds)) {
        _retainNotificationTargets();
      }
    });
    final themeMode = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);
    NotificationService().updateLocaleOverride(locale);
    if (DesktopAppService.isDesktopPlatform) {
      DesktopAppService.instance.updateLocaleOverride(locale);
    }

    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        ColorScheme lightColorScheme;
        ColorScheme darkColorScheme;

        if (lightDynamic != null && darkDynamic != null) {
          // dynamic_color 2.x builds schemes using material_ui. Copy the
          // matching Material 3 roles into Flutter's framework ColorScheme so
          // the existing Flutter Material widget tree keeps its theme types.
          lightColorScheme = ColorScheme(
            brightness: Brightness.light,
            primary: lightDynamic.primary,
            onPrimary: lightDynamic.onPrimary,
            primaryContainer: lightDynamic.primaryContainer,
            onPrimaryContainer: lightDynamic.onPrimaryContainer,
            primaryFixed: lightDynamic.primaryFixed,
            primaryFixedDim: lightDynamic.primaryFixedDim,
            onPrimaryFixed: lightDynamic.onPrimaryFixed,
            onPrimaryFixedVariant: lightDynamic.onPrimaryFixedVariant,
            secondary: lightDynamic.secondary,
            onSecondary: lightDynamic.onSecondary,
            secondaryContainer: lightDynamic.secondaryContainer,
            onSecondaryContainer: lightDynamic.onSecondaryContainer,
            secondaryFixed: lightDynamic.secondaryFixed,
            secondaryFixedDim: lightDynamic.secondaryFixedDim,
            onSecondaryFixed: lightDynamic.onSecondaryFixed,
            onSecondaryFixedVariant: lightDynamic.onSecondaryFixedVariant,
            tertiary: lightDynamic.tertiary,
            onTertiary: lightDynamic.onTertiary,
            tertiaryContainer: lightDynamic.tertiaryContainer,
            onTertiaryContainer: lightDynamic.onTertiaryContainer,
            tertiaryFixed: lightDynamic.tertiaryFixed,
            tertiaryFixedDim: lightDynamic.tertiaryFixedDim,
            onTertiaryFixed: lightDynamic.onTertiaryFixed,
            onTertiaryFixedVariant: lightDynamic.onTertiaryFixedVariant,
            error: lightDynamic.error,
            onError: lightDynamic.onError,
            errorContainer: lightDynamic.errorContainer,
            onErrorContainer: lightDynamic.onErrorContainer,
            surface: lightDynamic.surface,
            onSurface: lightDynamic.onSurface,
            surfaceDim: lightDynamic.surfaceDim,
            surfaceBright: lightDynamic.surfaceBright,
            surfaceContainerLowest: lightDynamic.surfaceContainerLowest,
            surfaceContainerLow: lightDynamic.surfaceContainerLow,
            surfaceContainer: lightDynamic.surfaceContainer,
            surfaceContainerHigh: lightDynamic.surfaceContainerHigh,
            surfaceContainerHighest: lightDynamic.surfaceContainerHighest,
            onSurfaceVariant: lightDynamic.onSurfaceVariant,
            outline: lightDynamic.outline,
            outlineVariant: lightDynamic.outlineVariant,
            shadow: lightDynamic.shadow,
            scrim: lightDynamic.scrim,
            inverseSurface: lightDynamic.inverseSurface,
            onInverseSurface: lightDynamic.onInverseSurface,
            inversePrimary: lightDynamic.inversePrimary,
            surfaceTint: lightDynamic.surfaceTint,
          );
          darkColorScheme = ColorScheme(
            brightness: Brightness.dark,
            primary: darkDynamic.primary,
            onPrimary: darkDynamic.onPrimary,
            primaryContainer: darkDynamic.primaryContainer,
            onPrimaryContainer: darkDynamic.onPrimaryContainer,
            primaryFixed: darkDynamic.primaryFixed,
            primaryFixedDim: darkDynamic.primaryFixedDim,
            onPrimaryFixed: darkDynamic.onPrimaryFixed,
            onPrimaryFixedVariant: darkDynamic.onPrimaryFixedVariant,
            secondary: darkDynamic.secondary,
            onSecondary: darkDynamic.onSecondary,
            secondaryContainer: darkDynamic.secondaryContainer,
            onSecondaryContainer: darkDynamic.onSecondaryContainer,
            secondaryFixed: darkDynamic.secondaryFixed,
            secondaryFixedDim: darkDynamic.secondaryFixedDim,
            onSecondaryFixed: darkDynamic.onSecondaryFixed,
            onSecondaryFixedVariant: darkDynamic.onSecondaryFixedVariant,
            tertiary: darkDynamic.tertiary,
            onTertiary: darkDynamic.onTertiary,
            tertiaryContainer: darkDynamic.tertiaryContainer,
            onTertiaryContainer: darkDynamic.onTertiaryContainer,
            tertiaryFixed: darkDynamic.tertiaryFixed,
            tertiaryFixedDim: darkDynamic.tertiaryFixedDim,
            onTertiaryFixed: darkDynamic.onTertiaryFixed,
            onTertiaryFixedVariant: darkDynamic.onTertiaryFixedVariant,
            error: darkDynamic.error,
            onError: darkDynamic.onError,
            errorContainer: darkDynamic.errorContainer,
            onErrorContainer: darkDynamic.onErrorContainer,
            surface: darkDynamic.surface,
            onSurface: darkDynamic.onSurface,
            surfaceDim: darkDynamic.surfaceDim,
            surfaceBright: darkDynamic.surfaceBright,
            surfaceContainerLowest: darkDynamic.surfaceContainerLowest,
            surfaceContainerLow: darkDynamic.surfaceContainerLow,
            surfaceContainer: darkDynamic.surfaceContainer,
            surfaceContainerHigh: darkDynamic.surfaceContainerHigh,
            surfaceContainerHighest: darkDynamic.surfaceContainerHighest,
            onSurfaceVariant: darkDynamic.onSurfaceVariant,
            outline: darkDynamic.outline,
            outlineVariant: darkDynamic.outlineVariant,
            shadow: darkDynamic.shadow,
            scrim: darkDynamic.scrim,
            inverseSurface: darkDynamic.inverseSurface,
            onInverseSurface: darkDynamic.onInverseSurface,
            inversePrimary: darkDynamic.inversePrimary,
            surfaceTint: darkDynamic.surfaceTint,
          );
        } else {
          // Fallback color schemes if dynamic color is not available
          lightColorScheme = ColorScheme.fromSeed(seedColor: Colors.blue);
          darkColorScheme = ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.dark,
          );
        }

        final colorScheme = themeMode == ThemeMode.light
            ? lightColorScheme
            : themeMode == ThemeMode.dark
                ? darkColorScheme
                : MediaQuery.platformBrightnessOf(context) == Brightness.light
                    ? lightColorScheme
                    : darkColorScheme;

        return Directionality(
          textDirection: textDirectionForLocale(locale),
          child: MaterialApp(
            title: 'Stroom',
            navigatorKey: _navigatorKey,
            navigatorObservers: [rootRouteObserver],
            theme: ThemeData(
              useMaterial3: true,
              colorScheme: colorScheme,
              appBarTheme: const AppBarTheme(
                surfaceTintColor: Colors.transparent,
              ),
              cardTheme: const CardThemeData(elevation: 0),
              popupMenuTheme: StroomMenuStyle.popupMenu(colorScheme),
              dropdownMenuTheme: DropdownMenuThemeData(
                menuStyle: StroomMenuStyle.dropdownMenu(colorScheme),
              ),
              pageTransitionsTheme: PageTransitionsTheme(
                builders: {
                  TargetPlatform.android: CupertinoPageTransitionsBuilder(),
                  TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                },
              ),
            ),
            darkTheme: ThemeData(
              useMaterial3: true,
              colorScheme: darkColorScheme,
              appBarTheme: const AppBarTheme(
                surfaceTintColor: Colors.transparent,
              ),
              cardTheme: const CardThemeData(elevation: 0),
              popupMenuTheme: StroomMenuStyle.popupMenu(darkColorScheme),
              dropdownMenuTheme: DropdownMenuThemeData(
                menuStyle: StroomMenuStyle.dropdownMenu(darkColorScheme),
              ),
              pageTransitionsTheme: PageTransitionsTheme(
                builders: {
                  TargetPlatform.android: CupertinoPageTransitionsBuilder(),
                  TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                },
              ),
            ),
            themeMode: themeMode,
            localizationsDelegates: Application.localizationsDelegates,
            supportedLocales: supportedAppLocales,
            locale: locale,
            localeResolutionCallback: (deviceLocale, _) =>
                resolveSystemLocale(deviceLocale ?? const Locale('en')),
            home: const HomePage(),
            routes: {
              '/home': (context) => const HomePage(),
              '/chat': (context) => const ChatPage(),
              '/files': (context) => const FilesPage(),
              '/settings': (context) => const SettingsPage(),
            },
            debugShowCheckedModeBanner: false,
            // Make tapping outside a focused text field blur it on
            // EVERY platform and pointer kind. Flutter's default only
            // unfocuses on desktop (and mouse/stylus events on mobile);
            // a mobile touch outside a focused field leaves the cursor
            // and soft keyboard stuck there — the "can't leave this
            // input" bug. (Fields with their own onTapOutside keep
            // their custom behavior.)
            builder: (context, child) => Stack(
              fit: StackFit.expand,
              children: [
                TapOutsideUnfocus(child: child ?? const SizedBox.shrink()),
                ValueListenableBuilder<bool>(
                  valueListenable: galleryFullscreen,
                  builder: (_, fullscreen, child) =>
                      fullscreen ? const SizedBox.shrink() : child!,
                  child: NotificationFlowOverlay(navigatorKey: _navigatorKey),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
