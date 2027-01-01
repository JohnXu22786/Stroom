import 'dart:async';
import 'dart:math' as math;
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../pages/unified_task_list_page.dart';
import '../pages/asr_page.dart';
import '../pages/ocr_page.dart';
import '../pages/audio_separation_page.dart';
import '../pages/tts_create_page.dart';
import '../catcatch/models/catcatch_task.dart' as catcatch;
import '../catcatch/providers/catcatch_provider.dart';
import '../task_flow/providers/task_flow_execution_provider.dart';
import '../providers/background_task_provider.dart';
import '../providers/conversation_provider.dart';
import '../providers/notification_provider.dart';
import '../providers/long_running_progress_provider.dart';
import '../providers/task_provider.dart';
import '../services/notification_service.dart';
import 'constrained_text.dart';
import 'island_feedback.dart';
import 'notification_ball_avoidance.dart';

enum _OverlayMode { hidden, island, ball, banner }

Color _notificationStatusColor(ColorScheme colorScheme, bool success) => success
    ? (colorScheme.brightness == Brightness.dark
        ? const Color(0xff90deb9)
        : const Color(0xff126746))
    : colorScheme.error;

bool _isBackgroundLifecycleState(AppLifecycleState state) =>
    state == AppLifecycleState.inactive ||
    state == AppLifecycleState.paused ||
    state == AppLifecycleState.hidden;

NotificationPayload? _representativeStatusPayload(
  List<NotificationPayload> items, {
  NotificationPayload? preferred,
}) {
  final fallback = preferred ?? items.firstOrNull;
  if (fallback == null) return null;
  return items.firstWhere((item) => !item.success, orElse: () => fallback);
}

/// App-local notification surface: island entrance, persistent floating ball,
/// and one expandable banner backed by the persisted unread inbox.
class NotificationFlowOverlay extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final bool hasActiveTaskProgress;
  final Future<bool> Function(NotificationPayload payload)? onShareNotification;

  /// In-memory developer lab actions. Never resolve real targets or save the
  /// ball position while demonstrating synthetic notifications.
  final void Function(NotificationPayload, NotificationActionId)?
      onSampleAction;

  const NotificationFlowOverlay({
    super.key,
    required this.navigatorKey,
    this.hasActiveTaskProgress = false,
    this.onShareNotification,
    this.onSampleAction,
  });

  static Widget debugPreview({
    required GlobalKey<NavigatorState> navigatorKey,
    required void Function(NotificationPayload, NotificationActionId)
        onSampleAction,
    required Widget child,
  }) {
    if (!kDebugMode) return child;
    return Builder(
      builder: (context) => Stack(
        fit: StackFit.expand,
        children: [
          // Keep a toolbar-height lane free for the production island.
          ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.only(top: kToolbarHeight),
              child: child,
            ),
          ),
          NotificationFlowOverlay(
            navigatorKey: navigatorKey,
            onSampleAction: onSampleAction,
          ),
        ],
      ),
    );
  }

  @override
  ConsumerState<NotificationFlowOverlay> createState() =>
      _NotificationFlowOverlayState();
}

class _NotificationFlowOverlayState
    extends ConsumerState<NotificationFlowOverlay>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const _ballSize = 56.0;
  static const _ballIdleDwell = Duration(seconds: 5);
  static const _horizontalInset = 16.0;
  static const _islandHeight = 48.0;
  static const _islandWidth = 224.0;
  static const _islandDwell = Duration(seconds: 3);
  static const _islandGroupWindow = Duration(seconds: 3);
  static const _flightDuration = Duration(milliseconds: 480);
  static const _sideKey = 'in_app_notification_ball_left';
  static const _verticalKey = 'in_app_notification_ball_y';

  _OverlayMode _mode = _OverlayMode.hidden;
  NotificationPayload? _previewPayload;
  bool _previewActive = false;
  bool _ballOnLeft = false;
  double? _ballVerticalFraction;
  Offset _dragOffset = Offset.zero;
  int _seenAnnouncement = 0;
  int _newItemsCount = 0;
  final _bannerScroll = ScrollController();
  List<String> _bannerOrder = <String>[];
  late final AnimationController _flight;
  late final AnimationController _ballReception;
  late final AnimationController _surfaceMorph;
  late final AnimationController _ballStatus;
  late final AnimationController _islandEntry;
  NotificationPayload? _ballStatusPayload;
  List<NotificationPayload>? _morphItems;
  Rect? _morphFrom;
  Rect? _morphTo;
  Rect? _bannerBounds;
  Rect? _morphHeaderTitleFrom;
  bool _morphToBanner = true;
  bool _morphFromBall = false;
  bool _morphActive = false;
  bool _justCollapsedToIsland = false;
  bool _collapseAfterOpen = false;
  final _bannerMeasureKey = GlobalKey();
  final _ballPositionKey = GlobalKey();
  final _collapseHeaderMeasureKey = GlobalKey();
  Offset _ballDragUserDelta = Offset.zero;
  Offset _ballDragStartOffset = Offset.zero;
  bool _avoidanceTrackingMotion = false;
  Timer? _avoidanceMotionTimer;
  bool _draggingBall = false;
  bool _ballHovered = false;
  bool _ballFocused = false;
  bool _ballHeld = false;
  bool _ballIdle = false;
  Timer? _ballIdleTimer;
  Timer? _progressExitTimer;
  bool _progressExit = false;
  bool _progressBannerClosing = false;
  bool _progressBannerTargetBall = false;
  List<LongRunningOperation> _progressExitItems = const [];
  late final FocusNode _ballFocusNode;
  bool _hasBall = false;
  bool _pendingIsland = false;
  int _storedCount = 0;
  final _burst = Stopwatch();
  DateTime? _islandGroupStartedAt;
  NotificationSource? _islandGroupSource;
  NotificationTaskKind? _islandGroupTaskKind;
  String? _islandGroupTypeLabel;
  List<NotificationPayload>? _interactionFrozenItems;
  NotificationPayload? _islandLatestPayload;
  NotificationPayload? _interactionFrozenPayload;
  final List<NotificationAnnouncement> _deferredIslandAnnouncements = [];
  final List<String> _recentAnnouncementIdentityKeys = [];
  final Set<String> _islandGroupTargetKeys = {};
  bool _paused = false;
  final Set<String> _pendingAppUpdateResumeEvents = <String>{};
  Timer? _dwellTimer;
  DateTime? _dwellDeadline;
  Duration? _dwellRemaining;
  Duration _animationDuration = _flightDuration;
  bool _draggingIsland = false;
  bool _openingAction = false;
  bool _feedbackShowing = false;
  NavigatorState? _feedbackNavigator;
  void Function(bool)? _feedbackChangeCallback;

  @override
  void initState() {
    super.initState();
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _paused =
        lifecycleState != null && _isBackgroundLifecycleState(lifecycleState);
    _ballFocusNode = FocusNode(debugLabel: 'notification ball');
    WidgetsBinding.instance.addObserver(this);
    NotificationAvoidanceRegistry.instance.addListener(_obstaclesChanged);
    _flight = AnimationController(vsync: this, duration: _flightDuration)
      ..addStatusListener((status) {
        if (status != AnimationStatus.completed || !mounted) return;
        _arrive();
      });
    _ballReception = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    )..value = 1;
    _ballStatus = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    )
      ..value = 1
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && _ballIdleTimer == null) {
          _armBallIdleTimer();
        }
      });
    _islandEntry = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 662),
      value: 1,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _resumeDwellTimer();
      });
    _surfaceMorph = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 440),
    )..addStatusListener((status) {
        if (status != AnimationStatus.completed || !_morphActive || !mounted) {
          return;
        }
        _completeSurfaceMorph();
      });
    _loadBallPosition();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final navigator = widget.navigatorKey.currentState;
      if (navigator != null) {
        _feedbackNavigator = navigator;
        _feedbackChangeCallback = (showing) {
          if (!mounted) return;
          final shouldShow = showing &&
              !_coveredByLab &&
              _mode != _OverlayMode.banner &&
              !_morphActive &&
              !_flight.isAnimating &&
              !_draggingIsland &&
              !_draggingBall;
          IslandFeedback.setDeferred(navigator, showing && !shouldShow);
          if (_feedbackShowing != shouldShow) {
            _feedbackShowing = shouldShow;
            if (shouldShow) {
              _pauseDwellTimer();
            } else {
              _resumeDwellTimer();
            }
          }
          setState(() {});
        };
        IslandFeedback.attach(navigator, _feedbackChangeCallback!);
      }
      final hasInbox = ref.read(notificationInboxProvider).isNotEmpty;
      final hasProgress = ref.read(inAppNotificationsEnabledProvider) &&
          ref.read(longRunningProgressProvider).isNotEmpty;
      if (_mode == _OverlayMode.hidden && (hasInbox || hasProgress)) {
        setState(() => _mode = _OverlayMode.ball);
        _armBallIdleTimer();
      }
    });
  }

  void _obstaclesChanged() {
    if (!mounted) return;
    final trackingMotion = WidgetsBinding.instance.transientCallbackCount > 0;
    if (trackingMotion) {
      _avoidanceTrackingMotion = true;
      _avoidanceMotionTimer?.cancel();
      _avoidanceMotionTimer = Timer(const Duration(milliseconds: 100), () {
        if (!mounted) return;
        setState(() => _avoidanceTrackingMotion = false);
      });
    }
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _flightDuration;
    _islandEntry.duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 662);
  }

  @override
  void didUpdateWidget(covariant NotificationFlowOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasActiveTaskProgress != widget.hasActiveTaskProgress) {
      if (widget.hasActiveTaskProgress) {
        _ballIdleTimer?.cancel();
        _ballIdleTimer = null;
        if (_ballIdle) setState(() => _ballIdle = false);
      } else {
        _armBallIdleTimer();
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      _burst.start();
      final inbox = ref.read(notificationInboxProvider);
      final liveUpdateEvents = inbox
          .where((item) => item.source == NotificationSource.appUpdate)
          .map((item) => item.identityKey)
          .toSet();
      final hasDeferredUpdate =
          _pendingAppUpdateResumeEvents.any(liveUpdateEvents.contains);
      _pendingAppUpdateResumeEvents
        ..retainAll(liveUpdateEvents)
        ..clear();
      if (_flight.value > 0 && !_flight.isCompleted) {
        _flight.forward();
      } else if (_pendingIsland && !_draggingIsland && !_draggingBall) {
        _pendingIsland = false;
        _openIsland();
      } else if (hasDeferredUpdate) {
        _queueIslandReminder();
      } else {
        _resumeDwellTimer();
        _armBallIdleTimer();
      }
    } else {
      _paused = _isBackgroundLifecycleState(state);
      _burst.stop();
      _flight.stop();
      _pauseDwellTimer();
      _ballIdleTimer?.cancel();
      _ballIdleTimer = null;
    }
  }

  @override
  Future<bool> didPopRoute() async {
    if (_morphActive) {
      if (!_morphToBanner) return false;
      _collapseAfterOpen = true;
      return true;
    }
    if (_mode != _OverlayMode.banner) return false;
    _collapseBanner();
    return true;
  }

  Future<void> _loadBallPosition() async {
    if (widget.onSampleAction != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _ballOnLeft = prefs.getBool(_sideKey) ?? false;
        _ballVerticalFraction = prefs.getDouble(_verticalKey);
      });
    } catch (_) {
      // Position is a convenience preference; the default remains usable.
    }
  }

  Future<void> _saveBallPosition({required bool saveVertical}) async {
    if (widget.onSampleAction != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_sideKey, _ballOnLeft);
      final fraction = _ballVerticalFraction;
      if (saveVertical && fraction != null) {
        await prefs.setDouble(_verticalKey, fraction);
      }
    } catch (_) {
      // Notification behavior does not depend on the remembered position.
    }
  }

  double _clampedBallTop(Size size, double bottomInset, double? fraction) {
    final minTop = MediaQuery.paddingOf(context).top + 8;
    final maxTop = math.max(
      minTop,
      size.height -
          bottomInset -
          MediaQuery.paddingOf(context).bottom -
          _ballSize -
          8,
    );
    final value = fraction == null ? size.height * .72 : size.height * fraction;
    return value.clamp(minTop, maxTop).toDouble();
  }

  void _showPreview() {
    final strings = AppLocalizations.of(context)!;
    _flight.reset();
    _pendingIsland = false;
    _previewActive = true;
    _previewPayload = NotificationPayload(
      eventId: 'preview-only',
      taskId: 'preview-only',
      type: NotificationType.taskCompleted,
      title: strings.notificationTaskCompletedTitle('ASR'),
      typeLabel: 'ASR',
      taskKind: NotificationTaskKind.asr,
      createdAt: DateTime.now(),
    );
    _clearIslandGroup();
    _islandLatestPayload = _previewPayload;
    _newItemsCount = 0;
    _openIsland();
  }

  void _hidePreview() {
    _progressExitTimer?.cancel();
    _progressExitTimer = null;
    _progressExit = false;
    _progressBannerClosing = false;
    _progressBannerTargetBall = false;
    _progressExitItems = const [];
    _flight.reset();
    _islandEntry.stop();
    _islandEntry.value = 1;
    _cancelSurfaceMorph();
    _cancelBallStatus();
    _pendingIsland = false;
    _previewActive = false;
    _previewPayload = null;
    _islandLatestPayload = null;
    _clearIslandGroup();
    _dwellTimer?.cancel();
    _dwellTimer = null;
    final hasInbox = ref.read(notificationInboxProvider).isNotEmpty;
    final hasProgress = ref.read(inAppNotificationsEnabledProvider) &&
        ref.read(longRunningProgressProvider).isNotEmpty;
    _mode = hasInbox || hasProgress ? _OverlayMode.ball : _OverlayMode.hidden;
    if (_mode == _OverlayMode.ball) _armBallIdleTimer();
    if (ref.read(notificationPreviewProvider)) {
      ref.read(notificationPreviewProvider.notifier).state = false;
    }
    if (mounted) setState(() {});
  }

  void _arrive() {
    _burst.stop();
    _burst.reset();
    final arrivedItems = _previewActive && _previewPayload != null
        ? <NotificationPayload>[_previewPayload!]
        : ref.read(notificationInboxProvider);
    final statusPayload = _representativeStatusPayload(arrivedItems);
    _storedCount = arrivedItems.length;
    if (_animationDuration == Duration.zero) {
      _ballReception.value = 1;
    } else {
      _ballReception.forward(from: 0);
    }
    if (statusPayload != null && _animationDuration != Duration.zero) {
      _ballStatusPayload = statusPayload;
      _ballStatus.forward(from: 0);
    } else {
      _cancelBallStatus();
    }
    _ballHovered = false;
    _ballFocused = false;
    _ballHeld = false;
    setState(() {
      _mode = _OverlayMode.ball;
      _dragOffset = Offset.zero;
      _hasBall = false;
    });
    _wakeBall();
    _refreshDeferredFeedback();
    if (_pendingIsland) {
      _pendingIsland = false;
      _openIsland();
    }
  }

  void _cancelBallStatus() {
    _ballStatus.stop();
    _ballStatus.value = 1;
    _ballStatusPayload = null;
  }

  bool get _ballIdleBlocked {
    if (_previewActive ||
        _progressExit ||
        widget.hasActiveTaskProgress ||
        ref.read(longRunningProgressProvider).isNotEmpty ||
        _ballHovered ||
        _ballFocused ||
        _ballHeld ||
        _draggingBall ||
        _paused ||
        _mode != _OverlayMode.ball) {
      return true;
    }
    return ref.read(notificationInboxProvider).any((item) => !item.success);
  }

  void _wakeBall() {
    _ballIdleTimer?.cancel();
    _ballIdleTimer = null;
    if (_ballIdle && mounted) setState(() => _ballIdle = false);
    _armBallIdleTimer();
  }

  void _armBallIdleTimer() {
    _ballIdleTimer?.cancel();
    _ballIdleTimer = null;
    if (!mounted || _ballIdleBlocked) return;
    // Reading progress above can flush a provider update and re-enter this
    // method through its listener. Cancel that timer before replacing it.
    _ballIdleTimer?.cancel();
    late final Timer timer;
    timer = Timer(_ballIdleDwell, () {
      if (!identical(_ballIdleTimer, timer)) return;
      _ballIdleTimer = null;
      if (!mounted || _ballIdleBlocked || _ballIdle || _ballIdleTimer != null) {
        return;
      }
      setState(() => _ballIdle = true);
    });
    _ballIdleTimer = timer;
  }

  void _fly() {
    _islandEntry.stop();
    _islandEntry.value = 1;
    _dwellTimer?.cancel();
    if (_animationDuration == Duration.zero) {
      _arrive();
      return;
    }
    setState(() {
      _flight.forward(from: 0);
    });
    _refreshDeferredFeedback();
  }

  void _openIsland() {
    _justCollapsedToIsland = false;
    if (_flight.isAnimating || _draggingBall) {
      _pendingIsland = true;
      return;
    }
    final freshIsland = _mode != _OverlayMode.island;
    if (freshIsland) {
      if (_deferredIslandAnnouncements.isNotEmpty) {
        _islandGroupStartedAt = null;
      }
      _burst.reset();
      _hasBall = _mode == _OverlayMode.ball &&
          !_previewActive &&
          (_storedCount > 0 ||
              (ref.read(inAppNotificationsEnabledProvider) &&
                  ref.read(longRunningProgressProvider).isNotEmpty));
    }
    _burst.start();
    _ballIdleTimer?.cancel();
    _ballIdleTimer = null;
    _dwellTimer?.cancel();
    final left = const Duration(seconds: 8) - _burst.elapsed;
    _dwellRemaining = left < _islandDwell
        ? (left.isNegative ? Duration.zero : left)
        : _islandDwell;
    setState(() {
      _mode = _OverlayMode.island;
      _dragOffset = Offset.zero;
      if (freshIsland) _islandEntry.forward(from: 0);
    });
    _flushDeferredIslandAnnouncements();
    if (!freshIsland) _resumeDwellTimer();
  }

  void _openBanner({bool fromBall = false}) {
    if (_mode == _OverlayMode.banner || _morphActive) return;
    _ballIdleTimer?.cancel();
    _ballIdleTimer = null;
    _ballIdle = false;
    _ballHovered = false;
    _ballFocused = false;
    _ballHeld = false;
    _ballFocusNode.unfocus();
    _pendingIsland = false;
    _clearIslandGroup();
    _islandLatestPayload = null;
    _islandEntry.stop();
    _islandEntry.value = 1;
    _surfaceMorph.stop();
    _surfaceMorph.duration = _animationDuration == Duration.zero
        ? Duration.zero
        : const Duration(milliseconds: 440);
    _surfaceMorph.value = _animationDuration == Duration.zero ? 1 : 0;
    _flight.reset();
    _pendingIsland = false;
    _burst.stop();
    _hasBall = false;
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellDeadline = null;
    _dwellRemaining = null;
    // A manual inbox request may have no visible surface to expand from.
    if (_mode == _OverlayMode.hidden) {
      setState(() {
        _mode = _OverlayMode.banner;
        _newItemsCount = 0;
        _bannerOrder = ref
            .read(notificationInboxProvider)
            .map((e) => e.identityKey)
            .toList(growable: false);
      });
      _refreshDeferredFeedback();
      return;
    }
    final media = MediaQuery.of(context);
    final size = media.size;
    final top = media.padding.top + 12;
    final available = math.max(
      0.0,
      size.height - media.padding.vertical - media.viewInsets.bottom - 28,
    );
    final height = math.min(
      math.max(0.0, size.height - media.padding.vertical - 20),
      math.max(160.0, math.min(available, math.max(240.0, available * .62))),
    );
    final width = math.max(0.0, math.min(size.width - 32, 560)).toDouble();
    final source = _surfaceRect(size, media.padding.top, fromBall: fromBall);
    setState(() {
      _morphFrom = source;
      _morphTo = Rect.fromLTWH((size.width - width) / 2, top, width, height);
      _morphToBanner = true;
      _morphFromBall = fromBall || _mode == _OverlayMode.ball;
      _morphActive = true;
      _morphItems = _previewActive && _previewPayload != null
          ? <NotificationPayload>[_previewPayload!]
          : List<NotificationPayload>.of(ref.read(notificationInboxProvider));
      _dragOffset = Offset.zero;
      _newItemsCount = 0;
      _bannerOrder = ref
          .read(notificationInboxProvider)
          .map((e) => e.identityKey)
          .toList(growable: false);
    });
    _refreshDeferredFeedback();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_morphActive || !_morphToBanner) return;
      final box =
          _bannerMeasureKey.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final width = box.size.width;
        final height = box.size.height;
        setState(() {
          _bannerBounds = Rect.fromLTWH(
            (size.width - width) / 2,
            top,
            width,
            height,
          );
          _morphTo = _bannerBounds;
        });
      }
      if (_animationDuration == Duration.zero) {
        _surfaceMorph.value = 1;
        _completeSurfaceMorph();
      } else {
        _surfaceMorph.forward(from: 0);
      }
    });
  }

  void _completeSurfaceMorph() {
    if (!_morphActive || !mounted) return;
    final toBanner = _morphToBanner;
    setState(() {
      _morphActive = false;
      _morphItems = null;
      _morphHeaderTitleFrom = null;
      _mode = toBanner ? _OverlayMode.banner : _OverlayMode.island;
      _justCollapsedToIsland = !toBanner;
      if (toBanner && _collapseAfterOpen) {
        _collapseAfterOpen = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _mode == _OverlayMode.banner) _collapseBanner();
        });
      }
      _dragOffset = Offset.zero;
    });
    if (!toBanner) {
      _burst.reset();
      _burst.start();
      _dwellRemaining = _islandDwell;
      _resumeDwellTimer();
    }
    _refreshDeferredFeedback();
  }

  void _collapseBanner() {
    if (!_previewActive && ref.read(notificationInboxProvider).isEmpty) {
      final progress = ref.read(longRunningProgressProvider);
      if (progress.isNotEmpty &&
          ref.read(inAppNotificationsEnabledProvider) &&
          _mode == _OverlayMode.banner) {
        _collapseProgressBanner();
        return;
      }
      setState(() {
        _mode = progress.isEmpty ? _OverlayMode.hidden : _OverlayMode.ball;
      });
      _refreshDeferredFeedback();
      return;
    }
    if (_mode != _OverlayMode.banner || _morphActive) return;
    final media = MediaQuery.of(context);
    final size = media.size;
    final top = media.padding.top + 12;
    final available = math.max(
      0.0,
      size.height - media.padding.vertical - media.viewInsets.bottom - 28,
    );
    final height = math.min(
      math.max(0.0, size.height - media.padding.vertical - 20),
      math.max(160.0, math.min(available, math.max(240.0, available * .62))),
    );
    final width = math.max(0.0, math.min(size.width - 32, 560)).toDouble();
    final islandWidth = math.min(_islandWidth, size.width - 24);
    final currentBanner =
        _bannerMeasureKey.currentContext?.findRenderObject() as RenderBox?;
    final currentHeader = _collapseHeaderMeasureKey.currentContext
        ?.findRenderObject() as RenderBox?;
    final overlay = context.findRenderObject();
    final headerTitleRect = currentHeader != null && currentHeader.hasSize
        ? Rect.fromPoints(
            currentHeader.localToGlobal(Offset.zero, ancestor: overlay),
            currentHeader.localToGlobal(
              Offset(currentHeader.size.width, currentHeader.size.height),
              ancestor: overlay,
            ),
          )
        : null;
    final bannerBounds = currentBanner != null && currentBanner.hasSize
        ? Rect.fromLTWH(
            (size.width - currentBanner.size.width) / 2,
            top,
            currentBanner.size.width,
            currentBanner.size.height,
          )
        : _bannerBounds;
    setState(() {
      _morphFrom = bannerBounds ??
          Rect.fromLTWH((size.width - width) / 2, top, width, height);
      _morphTo = Rect.fromLTWH(
        (size.width - islandWidth) / 2,
        _islandTop(media.padding.top),
        islandWidth,
        _islandHeight,
      );
      _morphToBanner = false;
      _morphActive = true;
      _morphHeaderTitleFrom = headerTitleRect;
      _mode = _OverlayMode.hidden;
      _dragOffset = Offset.zero;
    });
    _surfaceMorph.duration = _animationDuration == Duration.zero
        ? Duration.zero
        : const Duration(milliseconds: 480);
    if (_animationDuration == Duration.zero) {
      _surfaceMorph.value = 1;
      _completeSurfaceMorph();
    } else {
      _surfaceMorph.forward(from: 0);
    }
  }

  void _collapseProgressBanner() {
    _progressExitTimer?.cancel();
    _progressExitItems = const [];
    setState(() {
      _progressBannerClosing = true;
      _progressBannerTargetBall = true;
    });
    late final Timer timer;
    timer = Timer(
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      () {
        if (!identical(_progressExitTimer, timer)) return;
        _progressExitTimer = null;
        if (!mounted) return;
        final hasProgress = ref.read(inAppNotificationsEnabledProvider) &&
            ref.read(longRunningProgressProvider).isNotEmpty;
        final hasInbox = ref.read(notificationInboxProvider).isNotEmpty;
        setState(() {
          _mode =
              hasProgress || hasInbox ? _OverlayMode.ball : _OverlayMode.hidden;
          _progressBannerClosing = false;
          _progressBannerTargetBall = false;
          _progressExitItems = const [];
        });
        if (hasProgress || hasInbox) _wakeBall();
        _refreshDeferredFeedback();
      },
    );
    _progressExitTimer = timer;
  }

  void _exitProgressSurface([
    List<LongRunningOperation> lastProgress = const [],
  ]) {
    if (_mode == _OverlayMode.banner) {
      _progressExitTimer?.cancel();
      _progressExitItems = lastProgress;
      setState(() {
        _progressBannerClosing = true;
        _progressBannerTargetBall = false;
      });
      late final Timer timer;
      timer = Timer(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        () {
          if (!identical(_progressExitTimer, timer)) return;
          _progressExitTimer = null;
          if (!mounted ||
              ref.read(longRunningProgressProvider).isNotEmpty ||
              ref.read(notificationInboxProvider).isNotEmpty) {
            return;
          }
          setState(() {
            _mode = _OverlayMode.hidden;
            _progressBannerClosing = false;
            _progressBannerTargetBall = false;
            _progressExitItems = const [];
          });
          _refreshDeferredFeedback();
        },
      );
      _progressExitTimer = timer;
      return;
    }
    if (_progressExit) return;
    _cancelSurfaceMorph();
    _progressExitTimer?.cancel();
    _progressExitItems = lastProgress;
    _storedCount = 0;
    setState(() {
      _mode = _OverlayMode.ball;
      _progressExit = true;
    });
    late final Timer timer;
    timer = Timer(
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      () {
        if (!identical(_progressExitTimer, timer)) return;
        _progressExitTimer = null;
        if (!mounted ||
            ref.read(longRunningProgressProvider).isNotEmpty ||
            ref.read(notificationInboxProvider).isNotEmpty) {
          return;
        }
        setState(() {
          _mode = _OverlayMode.hidden;
          _progressExit = false;
          _progressExitItems = const [];
        });
        _refreshDeferredFeedback();
      },
    );
    _progressExitTimer = timer;
  }

  double _collapseHeaderAlignmentOffset(TextDirection textDirection) {
    final title = _morphHeaderTitleFrom;
    final from = _morphFrom;
    if (title == null || from == null) return 0;
    return switch (textDirection) {
      TextDirection.ltr =>
        (title.left - (from.left + 52)).clamp(-16.0, 16.0).toDouble(),
      TextDirection.rtl =>
        (title.right + 52 - from.right).clamp(-16.0, 16.0).toDouble(),
    };
  }

  void _cancelSurfaceMorph() {
    if (!_morphActive) return;
    _surfaceMorph.stop();
    _morphActive = false;
    _morphItems = null;
    _morphHeaderTitleFrom = null;
    _collapseAfterOpen = false;
  }

  double _islandTop(double safeTopInset) => safeTopInset + 4;

  double _islandCenterY(double safeTopInset) =>
      _islandTop(safeTopInset) + _islandHeight / 2;

  NotificationBallPlacement _ballPlacement(Size size) {
    final media = MediaQuery.of(context);
    final preferredTop =
        _clampedBallTop(size, media.viewInsets.bottom, _ballVerticalFraction);
    return NotificationBallPlacement.resolve(
      viewport: Offset.zero & size,
      safeInsets: media.viewPadding,
      keyboardInset: media.viewInsets.bottom,
      ballSize: _ballSize,
      breathingRoom: 12,
      preferredLeft: _ballOnLeft,
      preferredTop: preferredTop,
      obstacles: NotificationAvoidanceRegistry.instance.obstacles,
    );
  }

  Rect _surfaceRect(Size size, double topInset, {bool fromBall = false}) {
    if (_mode == _OverlayMode.island && !fromBall) {
      final width = math.min(_islandWidth, size.width - 24);
      return Rect.fromLTWH(
        (size.width - width) / 2,
        _islandTop(topInset),
        width,
        _islandHeight,
      );
    }
    final placement = _ballPlacement(size);
    final left = placement.left
        ? MediaQuery.paddingOf(context).left + _horizontalInset
        : size.width -
            MediaQuery.paddingOf(context).right -
            _horizontalInset -
            _ballSize;
    return Rect.fromLTWH(left, placement.top, _ballSize, _ballSize);
  }

  Widget _buildMorphBanner(
    List<NotificationPayload> items,
    AppLocalizations strings,
    ColorScheme colorScheme,
    Size size,
    double bottomInset,
  ) {
    final bounds = _morphToBanner ? _morphTo! : _morphFrom!;
    return OverflowBox(
      alignment: Alignment.topCenter,
      minWidth: bounds.width,
      maxWidth: bounds.width,
      minHeight: bounds.height,
      maxHeight: bounds.height,
      child: SizedBox(
        width: bounds.width,
        height: bounds.height,
        child: _buildBanner(
          items,
          ref.read(longRunningProgressProvider).isNotEmpty
              ? ref.read(longRunningProgressProvider)
              : _progressExitItems,
          strings,
          colorScheme,
          size,
          bottomInset,
          hideCollapseHeader: !_morphToBanner,
        ),
      ),
    );
  }

  void _pauseDwellTimer() {
    final timer = _dwellTimer;
    if (timer == null) return;
    _dwellRemaining =
        _dwellDeadline?.difference(DateTime.now()) ?? _islandDwell;
    if (_dwellRemaining! < Duration.zero) _dwellRemaining = Duration.zero;
    timer.cancel();
    _dwellTimer = null;
    _dwellDeadline = null;
  }

  bool get _coveredByLab =>
      kDebugMode && ref.read(notificationLabVisibleProvider);

  void _resumeDwellTimer() {
    if (!mounted ||
        _paused ||
        _coveredByLab ||
        _mode != _OverlayMode.island ||
        _feedbackShowing ||
        _islandEntry.isAnimating ||
        _draggingIsland) {
      return;
    }
    _dwellTimer?.cancel();
    final remaining = _dwellRemaining ?? _islandDwell;
    _dwellDeadline = DateTime.now().add(remaining);
    _dwellTimer = Timer(remaining, () {
      if (!mounted ||
          _paused ||
          _mode != _OverlayMode.island ||
          _draggingIsland) {
        return;
      }
      _fly();
      _dwellTimer = null;
      _dwellDeadline = null;
      _dwellRemaining = null;
    });
  }

  void _refreshDeferredFeedback() {
    final navigator = _feedbackNavigator;
    if (navigator == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (IslandFeedback.isShowing(navigator)) {
        IslandFeedback.refresh(navigator);
      } else {
        IslandFeedback.setDeferred(navigator, false);
      }
    });
  }

  void _queueIslandReminder() {
    if (_paused || _draggingIsland || _flight.isAnimating || _draggingBall) {
      _pendingIsland = true;
      return;
    }
    if (_mode == _OverlayMode.island) return;
    _openIsland();
  }

  void _recordIslandAnnouncement(NotificationAnnouncement announcement) {
    final payload = announcement.payload;
    if (payload.identityKey.isEmpty ||
        _recentAnnouncementIdentityKeys.contains(payload.identityKey)) {
      return;
    }
    _recentAnnouncementIdentityKeys.add(payload.identityKey);
    if (_recentAnnouncementIdentityKeys.length > 100) {
      _recentAnnouncementIdentityKeys.removeAt(0);
    }
    _islandLatestPayload = payload;

    if (!payload.success ||
        payload.source == NotificationSource.unknown ||
        payload.taskKind == null ||
        payload.targetId.isEmpty) {
      _clearIslandGroup();
      return;
    }
    final elapsed = _islandGroupStartedAt == null
        ? null
        : announcement.receivedAt.difference(_islandGroupStartedAt!);
    final sameGroup = elapsed != null &&
        !elapsed.isNegative &&
        elapsed <= _islandGroupWindow &&
        payload.source == _islandGroupSource &&
        payload.taskKind == _islandGroupTaskKind;
    if (!sameGroup) {
      _clearIslandGroup();
      _islandGroupStartedAt = announcement.receivedAt;
      _islandGroupSource = payload.source;
      _islandGroupTaskKind = payload.taskKind;
      _islandGroupTypeLabel = payload.typeLabel;
      _islandGroupTargetKeys.add(_groupTargetKey(payload));
    } else {
      _islandGroupTargetKeys.add(_groupTargetKey(payload));
    }
  }

  void _clearIslandGroup() {
    _islandGroupStartedAt = null;
    _islandGroupSource = null;
    _islandGroupTaskKind = null;
    _islandGroupTypeLabel = null;
    _islandGroupTargetKeys.clear();
  }

  String _groupTargetKey(NotificationPayload payload) =>
      '${payload.source.name}:${payload.targetId}';

  void _flushDeferredIslandAnnouncements() {
    if (_deferredIslandAnnouncements.isEmpty) return;
    final announcements = List<NotificationAnnouncement>.of(
      _deferredIslandAnnouncements,
    );
    _deferredIslandAnnouncements.clear();
    for (final announcement in announcements) {
      _recordIslandAnnouncement(announcement);
    }
  }

  void _beginOpeningAction() {
    _interactionFrozenItems = List<NotificationPayload>.of(
      _previewActive && _previewPayload != null
          ? <NotificationPayload>[_previewPayload!]
          : ref.read(notificationInboxProvider),
    );
    _interactionFrozenPayload = _islandLatestPayload;
    _openingAction = true;
  }

  void _finishOpeningAction() {
    _openingAction = false;
    _interactionFrozenItems = null;
    _interactionFrozenPayload = null;
    if (!mounted) return;
    final deferredCount = _deferredIslandAnnouncements.length;
    _flushDeferredIslandAnnouncements();
    // A silent replacement also needs a frame after releasing the snapshot.
    setState(() {
      if (_mode == _OverlayMode.banner || (_morphActive && _morphToBanner)) {
        _newItemsCount += deferredCount;
      }
    });
  }

  List<NotificationPayload> _orderedBannerItems(
    List<NotificationPayload> items,
  ) {
    final byIdentity = {for (final item in items) item.identityKey: item};
    final ordered = <NotificationPayload>[];
    final seen = <String>{};
    for (final identityKey in _bannerOrder) {
      final item = byIdentity[identityKey];
      if (item != null && seen.add(identityKey)) ordered.add(item);
    }
    for (final item in items) {
      if (seen.add(item.identityKey)) ordered.add(item);
    }
    return ordered;
  }

  void _startIslandDrag() {
    _interactionFrozenItems = List<NotificationPayload>.of(
      _previewActive && _previewPayload != null
          ? <NotificationPayload>[_previewPayload!]
          : ref.read(notificationInboxProvider),
    );
    _interactionFrozenPayload = _islandLatestPayload;
    _draggingIsland = true;
    _pauseDwellTimer();
  }

  void _endIslandDrag(DragEndDetails details, Size size) {
    final origin = Offset(
      size.width / 2,
      _islandCenterY(MediaQuery.paddingOf(context).top),
    );
    final draggedCenter = origin + _dragOffset;
    final placement = _ballPlacement(size);
    final target = Offset(
      placement.left
          ? MediaQuery.viewPaddingOf(context).left +
              _horizontalInset +
              _ballSize / 2
          : size.width -
              MediaQuery.viewPaddingOf(context).right -
              _horizontalInset -
              _ballSize / 2,
      placement.top + _ballSize / 2,
    );
    final velocity = details.velocity.pixelsPerSecond;
    final toTarget = target - draggedCenter;
    final flingTowardBall = velocity.distance > 720 &&
        velocity.dx * toTarget.dx + velocity.dy * toTarget.dy > 0;
    final nearBall = toTarget.distance < 120;
    _draggingIsland = false;
    _interactionFrozenItems = null;
    _interactionFrozenPayload = null;
    if (nearBall || flingTowardBall) {
      _fly();
      return;
    }
    _pendingIsland = false;
    _flushDeferredIslandAnnouncements();
    setState(() => _dragOffset = Offset.zero);
    _resumeDwellTimer();
    _refreshDeferredFeedback();
  }

  Future<void> _openTask(NotificationPayload payload, [Widget? retry]) async {
    if (_openingAction || _previewActive) return;
    _beginOpeningAction();
    if (retry == null) {
      try {
        await _openTypedTarget(payload);
      } finally {
        _finishOpeningAction();
      }
      return;
    }
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) {
      _finishOpeningAction();
      return;
    }
    try {
      final future = navigator.push<void>(
        MaterialPageRoute<void>(builder: (_) => retry),
      );
      await ref
          .read(notificationInboxProvider.notifier)
          .markRead(payload.eventId, source: payload.source);
      if (mounted && ref.read(notificationInboxProvider).isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
        _wakeBall();
      }
      unawaited(future);
    } catch (_) {
      _showActionError();
    } finally {
      _finishOpeningAction();
    }
  }

  String? _currentResultPath(NotificationPayload payload) =>
      switch (payload.source) {
        NotificationSource.backgroundTask => ref
            .read(backgroundTasksProvider)
            .where((task) => task.id == payload.targetId)
            .where((task) =>
                task.status == TaskStatus.completed && payload.success)
            .firstOrNull
            ?.downloadedFilePath,
        NotificationSource.synthesis => ref
            .read(taskListProvider)
            .where((task) => task.id == payload.targetId)
            .where((task) =>
                task.status == TaskStatus.completed && payload.success)
            .firstOrNull
            ?.downloadedFilePath,
        NotificationSource.catCatch => ref
            .read(catcatchTasksProvider)
            .where((task) => task.id == payload.targetId)
            .where((task) =>
                task.status == catcatch.TaskStatus.completed && payload.success)
            .firstOrNull
            ?.downloadedFilePath,
        _ => null,
      };

  Future<void> _openResult(NotificationPayload payload) async {
    if (_openingAction || _previewActive) return;
    _beginOpeningAction();
    try {
      final path = _currentResultPath(payload);
      final target = widget.navigatorKey.currentState?.overlay?.context;
      if (path == null ||
          target == null ||
          !await openFile(path, target) ||
          !mounted) {
        _showActionError();
        return;
      }
      await ref
          .read(notificationInboxProvider.notifier)
          .markRead(payload.eventId, source: payload.source);
      if (mounted && ref.read(notificationInboxProvider).isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
        _wakeBall();
      }
    } catch (_) {
      _showActionError();
    } finally {
      _finishOpeningAction();
    }
  }

  Future<bool> _shareNotification(NotificationPayload payload) async {
    final share = widget.onShareNotification;
    if (_openingAction || _previewActive || share == null) return false;
    _beginOpeningAction();
    try {
      if (_currentResultPath(payload) == null) {
        _showActionError();
        return false;
      }
      final shared = await share(payload);
      if (!shared || !mounted) return false;
      await ref
          .read(notificationInboxProvider.notifier)
          .markRead(payload.eventId, source: payload.source);
      if (mounted && ref.read(notificationInboxProvider).isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
        _wakeBall();
      }
      return true;
    } catch (_) {
      _showActionError();
      return false;
    } finally {
      _finishOpeningAction();
    }
  }

  void _retryCatCatch(NotificationPayload payload) {
    if (!mounted ||
        _openingAction ||
        _pendingReads > 0 ||
        _previewActive ||
        !ref.read(notificationInboxProvider).contains(payload)) {
      return;
    }
    final task = ref
        .read(catcatchTasksProvider)
        .where((item) => item.id == payload.targetId)
        .firstOrNull;
    if (task == null ||
        task.status != catcatch.TaskStatus.failed ||
        task.groupParentId != null) {
      return;
    }
    final notifier = ref.read(catcatchTasksProvider.notifier);
    if (task.isGroupTask) {
      notifier.retryFailedGroupTasks(task.id);
    } else {
      notifier.retryTask(task.id);
    }
    unawaited(_markRead(payload));
  }

  int _pendingReads = 0;

  bool _hasCustomTarget(NotificationPayload payload) {
    final id = payload.targetId;
    return switch (payload.source) {
      NotificationSource.backgroundTask =>
        ref.read(backgroundTasksProvider).any((item) => item.id == id),
      NotificationSource.synthesis =>
        ref.read(taskListProvider).any((item) => item.id == id),
      NotificationSource.catCatch =>
        ref.read(catcatchTasksProvider).any((item) => item.id == id),
      NotificationSource.conversation =>
        ref.read(conversationsProvider).any((item) => item.id == id),
      NotificationSource.taskFlow =>
        ref.read(taskFlowExecutionRestoreStatusProvider) ==
                FlowExecutionRestoreStatus.ready &&
            ref.read(taskFlowExecutionsProvider).any((item) => item.id == id),
      NotificationSource.appUpdate => id == 'app-update',
      NotificationSource.unknown => false,
    };
  }

  Future<bool> _runCustomNotificationAction(
    NotificationPayload payload,
    String actionId,
  ) async {
    if (!mounted ||
        _openingAction ||
        _pendingReads > 0 ||
        _previewActive ||
        !ref.read(notificationInboxProvider).contains(payload) ||
        payload.actions?.any((entry) => entry.customId == actionId) != true ||
        !_hasCustomTarget(payload) ||
        _customLabel(context, actionId) == null) {
      return false;
    }
    final target = _customTarget(payload);
    _beginOpeningAction();
    try {
      final succeeded = await NoticeActionRegistry.invoke(
        actionId,
        target,
        payload.identityKey,
      );
      if (!succeeded ||
          !mounted ||
          !ref.read(notificationInboxProvider).contains(payload)) {
        return false;
      }
      await ref.read(notificationInboxProvider.notifier).markRead(
            payload.eventId,
            source: payload.source,
          );
      if (mounted && ref.read(notificationInboxProvider).isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
        _wakeBall();
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      _finishOpeningAction();
    }
  }

  Future<void> _openTypedTarget(NotificationPayload payload) async {
    try {
      final accepted = await NotificationService().resolveNotificationTarget(
        NotificationTapTarget(
          eventId: payload.eventId,
          source: payload.source,
          targetId: payload.targetId,
          resultId: payload.resultId,
        ),
      );
      if (!accepted) {
        _showActionError();
        return;
      }
      final taskResult = {
        NotificationSource.backgroundTask,
        NotificationSource.synthesis,
        NotificationSource.catCatch,
        NotificationSource.taskFlow,
      }.contains(payload.source);
      if (!taskResult) {
        await ref
            .read(notificationInboxProvider.notifier)
            .markRead(payload.eventId, source: payload.source);
      }
      if (mounted && ref.read(notificationInboxProvider).isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
        _wakeBall();
      }
    } catch (_) {
      _showActionError();
    }
  }

  void _showActionError() {
    if (!mounted) return;
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) return;
    final overlay = navigator.overlay;
    if (overlay == null) return;
    StroomFeedback.showText(
      overlay.context,
      AppLocalizations.of(context)!.notificationUnknownError,
      kind: IslandFeedbackKind.error,
    );
  }

  Future<void> _markRead(NotificationPayload payload) async {
    if (_previewActive) return _hidePreview();
    await _readNotifications(() => ref
        .read(notificationInboxProvider.notifier)
        .markRead(payload.eventId, source: payload.source));
  }

  Future<void> _markAllRead() => _readNotifications(
      () => ref.read(notificationInboxProvider.notifier).markAllRead());

  Future<void> _readNotifications(Future<void> Function() read) async {
    if (_openingAction) return;
    _pendingReads++;
    try {
      await read();
    } catch (_) {
      _showActionError();
    } finally {
      _pendingReads--;
    }
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(notificationInboxProvider);
    final progress = ref.watch(longRunningProgressProvider);
    final displayProgress = progress.isNotEmpty ? progress : _progressExitItems;
    final preview = ref.watch(notificationPreviewProvider);
    ref.watch(notificationAnnouncementProvider);
    ref.watch(notificationBannerRequestProvider);
    final strings = AppLocalizations.of(context)!;
    final media = MediaQuery.of(context);
    final size = media.size;
    final bottomInset = media.viewInsets.bottom;
    final liveItems = _previewActive && _previewPayload != null
        ? <NotificationPayload>[_previewPayload!]
        : inbox;
    final items =
        (_draggingIsland || _openingAction) && _interactionFrozenItems != null
            ? _interactionFrozenItems!
            : liveItems;
    final morphItems =
        _morphActive && _morphToBanner ? (_morphItems ?? items) : items;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _animationDuration = reduceMotion ? Duration.zero : _flightDuration;
    _surfaceMorph.duration = _animationDuration == Duration.zero
        ? Duration.zero
        : Duration(milliseconds: _morphToBanner ? 440 : 480);

    ref.listen(inAppNotificationsEnabledProvider, (previous, enabled) {
      if (!enabled && !_previewActive) {
        _progressExitTimer?.cancel();
        _progressExitTimer = null;
        _progressExit = false;
        _progressBannerClosing = false;
        _progressBannerTargetBall = false;
        _progressExitItems = const [];
        _flight.reset();
        _islandEntry.stop();
        _islandEntry.value = 1;
        _cancelSurfaceMorph();
        _cancelBallStatus();
        _dwellTimer?.cancel();
        _clearIslandGroup();
        _islandLatestPayload = null;
        _deferredIslandAnnouncements.clear();
        setState(() => _mode = _OverlayMode.hidden);
      } else if (enabled &&
          (inbox.isNotEmpty ||
              ref.read(longRunningProgressProvider).isNotEmpty) &&
          _mode == _OverlayMode.hidden) {
        setState(() => _mode = _OverlayMode.ball);
        _wakeBall();
      }
    });
    if (kDebugMode) {
      ref.listen(notificationLabVisibleProvider, (_, covered) {
        if (covered) {
          _pauseDwellTimer();
        } else {
          _resumeDwellTimer();
        }
        _refreshDeferredFeedback();
      });
    }
    ref.listen(notificationPreviewProvider, (previous, next) {
      if (next && previous != true) {
        _showPreview();
      } else if (!next && previous == true && _previewActive) {
        _hidePreview();
      }
    });
    ref.listen(notificationAnnouncementProvider, (previous, next) {
      if (next <= _seenAnnouncement) return;
      _seenAnnouncement = next;
      if (_previewActive) return;
      final announcement = ref.read(notificationAnnouncementPayloadProvider);
      if (_openingAction) {
        if (announcement != null) {
          _deferredIslandAnnouncements.add(announcement);
        }
        return;
      }
      if (_mode == _OverlayMode.banner || (_morphActive && _morphToBanner)) {
        setState(() => _newItemsCount++);
      } else {
        if (announcement != null) {
          if (_draggingIsland || _draggingBall) {
            _deferredIslandAnnouncements.add(announcement);
          } else {
            _recordIslandAnnouncement(announcement);
          }
        }
        _queueIslandReminder();
      }
    });
    ref.listen(notificationBannerRequestProvider, (previous, next) {
      if (next != previous && inbox.isNotEmpty) _openBanner();
    });
    ref.listen(notificationInboxProvider, (previous, next) {
      final liveUpdateEvents = next
          .where((item) => item.source == NotificationSource.appUpdate)
          .map((item) => item.identityKey)
          .toSet();
      _pendingAppUpdateResumeEvents.retainAll(liveUpdateEvents);
      if (_paused) {
        for (final item in next) {
          if (item.source == NotificationSource.appUpdate &&
              !(previous ?? const <NotificationPayload>[])
                  .any((old) => old.identityKey == item.identityKey)) {
            _pendingAppUpdateResumeEvents.add(item.identityKey);
          }
        }
      }
      if (!_previewActive &&
          next.isEmpty &&
          (_mode != _OverlayMode.hidden || _morphActive)) {
        _cancelSurfaceMorph();
        _islandEntry.stop();
        _islandEntry.value = 1;
        _dwellTimer?.cancel();
        _flight.reset();
        _cancelBallStatus();
        _pendingIsland = false;
        final hasProgress = ref.read(inAppNotificationsEnabledProvider) &&
            ref.read(longRunningProgressProvider).isNotEmpty;
        final keepBanner = _mode == _OverlayMode.banner;
        _storedCount = 0;
        _clearIslandGroup();
        _islandLatestPayload = null;
        setState(() => _mode = _OverlayMode.hidden);
        if (hasProgress) {
          _mode = keepBanner ? _OverlayMode.banner : _OverlayMode.ball;
        }
        _refreshDeferredFeedback();
      } else if (!_previewActive &&
          _islandLatestPayload != null &&
          !next.any((item) =>
              item.identityKey == _islandLatestPayload!.identityKey)) {
        _islandLatestPayload = next.firstOrNull;
      } else if (!_previewActive &&
          previous?.isEmpty == true &&
          next.isNotEmpty) {
        _progressExitTimer?.cancel();
        _progressExitTimer = null;
        _progressBannerClosing = false;
        _progressBannerTargetBall = false;
        _progressExitItems = const [];
        setState(() {
          _progressExit = false;
          _mode = _OverlayMode.ball;
        });
        _wakeBall();
      }
    });
    ref.listen(longRunningProgressProvider, (previous, next) {
      final enabled = ref.read(inAppNotificationsEnabledProvider);
      if (next.isNotEmpty && enabled) {
        final closingProgressBanner =
            _mode == _OverlayMode.banner && _progressBannerClosing;
        final previousTaskIds =
            previous?.map((operation) => operation.id).toSet() ??
                const <String>{};
        final hasNewTask =
            next.any((operation) => !previousTaskIds.contains(operation.id));
        final keepBanner = closingProgressBanner && hasNewTask;
        if (_mode == _OverlayMode.hidden || _progressExit || keepBanner) {
          _progressExitTimer?.cancel();
          _progressExitTimer = null;
          setState(() {
            _mode = keepBanner ? _OverlayMode.banner : _OverlayMode.ball;
            _progressExit = false;
            _progressBannerClosing = false;
            _progressBannerTargetBall = false;
            _progressExitItems = const [];
          });
        }
      } else if (next.isEmpty &&
          enabled &&
          ref.read(notificationInboxProvider).isEmpty &&
          !_previewActive &&
          (_mode == _OverlayMode.ball || _mode == _OverlayMode.banner)) {
        _exitProgressSurface(previous ?? const []);
      }
      if (next.isNotEmpty && enabled) {
        _ballIdleTimer?.cancel();
        _ballIdleTimer = null;
        if (_ballIdle) setState(() => _ballIdle = false);
      } else {
        _armBallIdleTimer();
      }
    });
    if (preview && !_previewActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(notificationPreviewProvider)) _showPreview();
      });
    }

    if (!_feedbackShowing &&
        !_progressExit &&
        ((_mode == _OverlayMode.hidden && !_morphActive) ||
            (items.isEmpty &&
                displayProgress.isEmpty &&
                !_progressBannerClosing))) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final placement = _ballPlacement(size);
    final ballTop = placement.top;
    final bannerTop = media.padding.top + 12;
    final titleCenterY = _islandCenterY(media.padding.top);
    final islandRestTop = _islandTop(media.padding.top);
    final ballLeft = placement.left
        ? media.padding.left + _horizontalInset
        : size.width - media.padding.right - _horizontalInset - _ballSize;
    final island = _mode == _OverlayMode.island;
    final islandWidth = math.min(_islandWidth, size.width - 24);
    final destination = Offset(ballLeft, ballTop);
    if (_mode == _OverlayMode.ball && !_previewActive) {
      _storedCount = items.length;
    }
    if ((size.width < 88 || size.height < 64) && !_feedbackShowing) {
      return const SizedBox.shrink();
    }
    final isOrbVisible =
        _mode == _OverlayMode.island || _mode == _OverlayMode.ball;

    return Visibility(
      visible: !kDebugMode || !ref.watch(notificationLabVisibleProvider),
      maintainState: true,
      maintainAnimation: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!_feedbackShowing &&
              _mode == _OverlayMode.banner &&
              !_morphActive)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _collapseBanner,
                child: AnimatedOpacity(
                  opacity: _progressBannerClosing ? 0 : 1,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: .08),
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: bannerTop),
                        child: GestureDetector(
                          onTap: () {},
                          child: KeyedSubtree(
                            key: const ValueKey('notification-banner-panel'),
                            child: KeyedSubtree(
                              key: _bannerMeasureKey,
                              child: _buildBanner(
                                items,
                                displayProgress,
                                strings,
                                colorScheme,
                                size,
                                bottomInset,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (_mode == _OverlayMode.banner &&
              _progressBannerClosing &&
              _progressBannerTargetBall)
            Positioned(
              left: ballLeft,
              top: ballTop,
              width: _ballSize,
              height: _ballSize,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                builder: (context, opacity, child) => Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: .72 + .28 * opacity,
                    child: child,
                  ),
                ),
                child: _buildBall(0, colorScheme, displayProgress),
              ),
            ),
          if (_morphActive && _morphToBanner)
            Positioned.fill(
              child: Offstage(
                offstage: true,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: EdgeInsets.only(top: bannerTop),
                    child: KeyedSubtree(
                      key: _bannerMeasureKey,
                      child: _buildBanner(
                        morphItems,
                        displayProgress,
                        strings,
                        colorScheme,
                        size,
                        bottomInset,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (!_morphActive && island && (_hasBall || _draggingIsland))
            Positioned(
              left: ballLeft,
              top: ballTop,
              width: _ballSize,
              height: _ballSize,
              child: AnimatedBuilder(
                animation: _flight,
                builder: (context, _) {
                  final anticipation = Curves.easeOutCubic.transform(
                    ((_flight.value - .7) / .2).clamp(0.0, 1.0),
                  );
                  final shellScale =
                      _flight.isAnimating ? 1 + .035 * anticipation : 1.0;
                  return Opacity(
                    opacity: _hasBall ? 1 : .45,
                    child: GestureDetector(
                      onTap: () => _openBanner(fromBall: true),
                      child: Stack(
                        alignment: Alignment.center,
                        clipBehavior: Clip.none,
                        children: [
                          Transform.scale(
                            key: const ValueKey(
                              'notification-ball-anticipation-shell',
                            ),
                            scale: shellScale,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colorScheme.primaryContainer,
                                shape: BoxShape.circle,
                              ),
                              child: const SizedBox.square(
                                dimension: _ballSize,
                              ),
                            ),
                          ),
                          if (_hasBall)
                            SizedBox.square(
                              dimension: _ballSize,
                              child: _buildBall(
                                _storedCount,
                                colorScheme,
                                displayProgress,
                              ),
                            )
                          else
                            const Icon(Icons.notifications_outlined),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          if (!_feedbackShowing &&
              !_morphActive &&
              island &&
              _flight.isAnimating)
            AnimatedBuilder(
              animation: _flight,
              builder: (context, child) {
                final t = _flight.value;
                final approach = Curves.easeInOutCubic.transform(
                  (t / .84).clamp(0.0, 1.0),
                );
                final start =
                    Offset(size.width / 2, titleCenterY) + _dragOffset;
                final end = destination + const Offset(28, 28);
                final mid = Offset(end.dx, start.dy);
                final center = start * ((1 - approach) * (1 - approach)) +
                    mid * (2 * approach * (1 - approach)) +
                    end * (approach * approach);
                final width =
                    56 + (islandWidth - 56) * math.pow(1 - approach, 4);
                final shellFade = ((t - .72) / .18).clamp(0.0, 1.0);
                // Fade before the incoming glyph can cover a live task ring.
                // A drag can start much closer to the ball than a timed flight.
                final clearance = displayProgress.isNotEmpty && _hasBall
                    ? ((center - end).distance / _ballSize - .45)
                        .clamp(0.0, 1.0)
                    : 1.0;
                final shellOpacity = (1 - Curves.easeIn.transform(shellFade)) *
                    Curves.easeInOut.transform(clearance);
                final iconScale = t < .84
                    ? 1 + .04 * Curves.easeOutCubic.transform(t / .84)
                    : 1.04 -
                        .08 * Curves.easeInCubic.transform((t - .84) / .16);
                return Positioned(
                  key: const ValueKey('notification-flight-shell'),
                  left: center.dx - width / 2,
                  top: center.dy - 28,
                  width: width.toDouble(),
                  height: 56,
                  child: Opacity(
                    key: const ValueKey('notification-flight-shell-opacity'),
                    opacity: shellOpacity,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        color: colorScheme.surfaceContainerHighest,
                      ),
                      child: Center(
                        child: Transform.scale(
                          key: const ValueKey('notification-flight-icon-scale'),
                          scale: iconScale,
                          child: _flightStatusIndicator(
                            _representativeStatusPayload(items)!,
                            t,
                            colorScheme,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            )
          else if (!_morphActive &&
              isOrbVisible &&
              (!_feedbackShowing || _mode == _OverlayMode.ball))
            AnimatedBuilder(
              animation: _islandEntry,
              builder: (context, _) {
                final entering = island && _islandEntry.value < 1;
                final raw = _islandEntry.value;
                final elapsedMs = raw * 662;
                final widthT = (elapsedMs / 500).clamp(0.0, 1.0);
                final widthSmooth = widthT * widthT * (3 - 2 * widthT);
                final widthProgress = 1 - math.pow(1 - widthSmooth, 2);
                final heightT = (elapsedMs / 290).clamp(0.0, 1.0);
                final heightSmooth = heightT * heightT * (3 - 2 * heightT);
                final surfaceT = (elapsedMs / 190).clamp(0.0, 1.0);
                final surfaceSmooth = surfaceT * surfaceT * (3 - 2 * surfaceT);
                final width = island && entering
                    ? 30 + (islandWidth - 30) * widthProgress
                    : island
                        ? islandWidth
                        : _ballSize;
                final height = island && entering
                    ? 12 + 36 * heightSmooth
                    : (island ? _islandHeight : _ballSize);
                final top = island
                    ? (entering ? titleCenterY - height / 2 : islandRestTop)
                    : ballTop;
                final left = island ? size.width / 2 - width / 2 : ballLeft;
                final contentT = ((elapsedMs - 252) / 185).clamp(0.0, 1.0);
                final contentOpacity =
                    entering ? contentT * contentT * (3 - 2 * contentT) : 1.0;
                return AnimatedPositioned(
                  key: island ? null : _ballPositionKey,
                  duration: island ||
                          _avoidanceTrackingMotion ||
                          _draggingBall ||
                          _draggingIsland ||
                          MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  left: left + _dragOffset.dx,
                  top: top + _dragOffset.dy,
                  width: width,
                  height: height,
                  child: GestureDetector(
                    onTap: _openBanner,
                    onPanStart: (_) {
                      if (island) {
                        _startIslandDrag();
                      } else {
                        _draggingBall = true;
                        _ballDragUserDelta = Offset.zero;
                        final render =
                            _ballPositionKey.currentContext?.findRenderObject();
                        if (render is RenderBox && render.hasSize) {
                          final displayedTopLeft = render.localToGlobal(
                              Offset.zero,
                              ancestor: this.context.findRenderObject());
                          _dragOffset =
                              displayedTopLeft - Offset(ballLeft, ballTop);
                        }
                        _ballDragStartOffset = _dragOffset;
                        _feedbackChangeCallback?.call(
                          IslandFeedback.isShowing(_feedbackNavigator),
                        );
                      }
                    },
                    onPanCancel: () {
                      _draggingIsland = _draggingBall = false;
                      _interactionFrozenItems = null;
                      _interactionFrozenPayload = null;
                      _pendingIsland = false;
                      _flushDeferredIslandAnnouncements();
                      setState(() => _dragOffset = Offset.zero);
                      _resumeDwellTimer();
                      _refreshDeferredFeedback();
                    },
                    onPanUpdate: (details) {
                      setState(() {
                        if (!island) _ballDragUserDelta += details.delta;
                        _dragOffset += details.delta;
                        if (!island) {
                          _dragOffset = Offset(
                            _dragOffset.dx
                                .clamp(
                                  16 - ballLeft,
                                  size.width - 72 - ballLeft,
                                )
                                .toDouble(),
                            _clampedBallTop(
                                  size,
                                  bottomInset,
                                  (ballTop + _dragOffset.dy) / size.height,
                                ) -
                                ballTop,
                          );
                        }
                      });
                    },
                    onPanEnd: (details) {
                      if (_mode == _OverlayMode.island) {
                        _endIslandDrag(details, size);
                      } else {
                        _draggingBall = false;
                        final velocity = details.velocity.pixelsPerSecond;
                        final movedHorizontally =
                            _ballDragUserDelta.dx.abs() > .5;
                        final movedVertically =
                            _ballDragUserDelta.dy.abs() > .5;
                        if (movedHorizontally) {
                          final globalX = ballLeft + 28 + _dragOffset.dx;
                          final projectedX = velocity.dx.abs() > 720
                              ? globalX + velocity.dx * .18
                              : globalX;
                          _ballOnLeft = projectedX < size.width / 2;
                        }
                        if (movedVertically) {
                          final userTop = ballTop +
                              _ballDragStartOffset.dy +
                              _ballDragUserDelta.dy;
                          _ballVerticalFraction = _clampedBallTop(
                                size,
                                bottomInset,
                                userTop / size.height,
                              ) /
                              size.height;
                        }
                        setState(() => _dragOffset = Offset.zero);
                        if (!_previewActive &&
                            (movedHorizontally || movedVertically)) {
                          unawaited(
                              _saveBallPosition(saveVertical: movedVertically));
                        }
                        _ballDragUserDelta = Offset.zero;
                        if (_pendingIsland) {
                          _pendingIsland = false;
                          _openIsland();
                        }
                        _refreshDeferredFeedback();
                      }
                    },
                    child: AnimatedOpacity(
                      opacity: _progressExit ? 0 : 1,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: AnimatedScale(
                        scale: _progressExit ? .72 : 1,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeInCubic,
                        child: _withBallInteractions(
                          island: island,
                          child: AnimatedContainer(
                            key: island
                                ? const ValueKey('notification-island-surface')
                                : const ValueKey('notification-ball-shell'),
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            decoration: BoxDecoration(
                              color: _mode == _OverlayMode.island
                                  ? colorScheme.surfaceContainerHigh.withValues(
                                      alpha: entering ? surfaceSmooth : 1,
                                    )
                                  : _ballIdle
                                      ? colorScheme.surfaceContainerHigh
                                      : colorScheme.primaryContainer,
                              borderRadius:
                                  BorderRadius.circular(island ? 32 : 28),
                              border: Border.all(
                                color: _ballFocused
                                    ? colorScheme.primary
                                    : colorScheme.outlineVariant.withValues(
                                        alpha: entering ? surfaceSmooth : 1,
                                      ),
                                width: _ballFocused ? 2 : 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: entering
                                        ? .16 * raw
                                        : (_ballIdle ? .06 : .16),
                                  ),
                                  blurRadius: _ballIdle ? 8 : 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: island
                                ? ClipRect(
                                    child: Opacity(
                                      opacity: contentOpacity,
                                      alwaysIncludeSemantics: true,
                                      child: OverflowBox(
                                        alignment: Alignment.center,
                                        minWidth: islandWidth,
                                        maxWidth: islandWidth,
                                        minHeight: _islandHeight,
                                        maxHeight: _islandHeight,
                                        child: SizedBox(
                                          width: islandWidth,
                                          height: _islandHeight,
                                          child: _buildIsland(
                                            items,
                                            colorScheme,
                                            strings,
                                            animateStatus: false,
                                            entryProgress:
                                                entering ? raw : null,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : _buildBall(
                                    items.length, colorScheme, displayProgress),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          if (_morphActive && _morphFrom != null && _morphTo != null)
            AnimatedBuilder(
              animation: _surfaceMorph,
              builder: (context, _) {
                final progress = _surfaceMorph.value;
                const collapseCurve = Cubic(.32, 0, .22, 1);
                final t = _morphToBanner
                    ? (_morphFromBall
                        ? const Cubic(.36, 0, .22, 1).transform(progress)
                        : Curves.easeInOutCubicEmphasized.transform(progress))
                    : collapseCurve.transform(progress);
                final heightT = collapseCurve.transform(
                  (progress / .9).clamp(0.0, 1.0),
                );
                final widthT = collapseCurve.transform(
                  ((progress - .1) / .9).clamp(0.0, 1.0),
                );
                final rect = _morphToBanner
                    ? Rect.lerp(_morphFrom, _morphTo, t)!
                    : Rect.fromCenter(
                        center: Offset(
                          _morphFrom!.center.dx +
                              (_morphTo!.center.dx - _morphFrom!.center.dx) *
                                  widthT,
                          _morphFrom!.center.dy +
                              (_morphTo!.center.dy - _morphFrom!.center.dy) *
                                  heightT,
                        ),
                        width: _morphFrom!.width +
                            (_morphTo!.width - _morphFrom!.width) * widthT,
                        height: _morphFrom!.height +
                            (_morphTo!.height - _morphFrom!.height) * heightT,
                      );
                // Follow the first visible title, including the space occupied
                // by the inbox heading. Larger groups use the heading itself.
                final titleY = _morphHeaderTitleFrom?.center.dy;
                final startY = _morphFrom!.top + _islandHeight / 2;
                final followTitle = titleY != null &&
                    titleY >= _morphFrom!.top &&
                    titleY <= _morphFrom!.bottom;
                final titleOffset = items.length >= 3
                    ? 2.0 *
                        (Directionality.of(context) == TextDirection.ltr
                            ? 1
                            : -1)
                    : _collapseHeaderAlignmentOffset(
                        Directionality.of(context),
                      );
                final headerRect = !_morphToBanner
                    ? Rect.fromCenter(
                        center: Offset.lerp(
                          Offset(
                            _morphFrom!.center.dx + titleOffset,
                            followTitle ? titleY : startY,
                          ),
                          _morphTo!.center,
                          heightT,
                        )!,
                        width: _morphFrom!.width +
                            (_morphTo!.width - _morphFrom!.width) * widthT,
                        height: _islandHeight,
                      )
                    : rect;
                final sourceRadius = _morphFromBall ? 28.0 : 32.0;
                final radius = _morphToBanner
                    ? sourceRadius + (22 - sourceRadius) * t
                    : 22 + (32 - 22) * t;
                final sourceFade = _morphToBanner
                    ? ((t - .1) / .35).clamp(0.0, 1.0)
                    : 1 -
                        Curves.easeInOutCubic.transform(
                          (progress / .4).clamp(0.0, 1.0),
                        );
                final bannerFade =
                    _morphToBanner ? ((t - .5) / .5).clamp(0.0, 1.0) : 1.0;
                final sourceColor = _morphToBanner && _morphFromBall
                    ? colorScheme.primaryContainer
                    : colorScheme.surfaceContainerHigh;
                return Positioned.fromRect(
                  key: const ValueKey('notification-surface-morph'),
                  rect: rect,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.lerp(
                        sourceColor,
                        colorScheme.surfaceContainerHigh,
                        t,
                      ),
                      borderRadius: BorderRadius.circular(radius),
                      border: Border.all(color: colorScheme.outlineVariant),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .16),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: _morphToBanner
                        ? Stack(
                            fit: StackFit.expand,
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(radius),
                                child: Opacity(
                                  opacity: bannerFade,
                                  child: _buildMorphBanner(
                                    morphItems,
                                    strings,
                                    colorScheme,
                                    size,
                                    bottomInset,
                                  ),
                                ),
                              ),
                              Opacity(
                                opacity: 1 - sourceFade,
                                child: Center(
                                  child: _morphFromBall
                                      ? _buildBall(
                                          items.length,
                                          colorScheme,
                                          displayProgress,
                                        )
                                      : _buildIsland(
                                          items,
                                          colorScheme,
                                          strings,
                                          animateStatus: false,
                                        ),
                                ),
                              ),
                            ],
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Opacity(
                                  key: const ValueKey(
                                    'notification-collapse-source',
                                  ),
                                  opacity: sourceFade,
                                  child: _buildMorphBanner(
                                    morphItems,
                                    strings,
                                    colorScheme,
                                    size,
                                    bottomInset,
                                  ),
                                ),
                                Opacity(
                                  key: const ValueKey(
                                    'notification-collapse-target',
                                  ),
                                  opacity: bannerFade,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Positioned(
                                        left: headerRect.left - rect.left,
                                        top: headerRect.top - rect.top,
                                        width: headerRect.width,
                                        height: headerRect.height,
                                        child: _buildIsland(
                                          items,
                                          colorScheme,
                                          strings,
                                          animateStatus: false,
                                          detailOpacity: 1 - sourceFade,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                );
              },
            ),
          if (_morphActive)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: const ColoredBox(color: Colors.transparent),
              ),
            ),
          if (_feedbackShowing)
            if (widget.navigatorKey.currentState case final navigator?)
              IslandFeedback.layer(navigator),
        ],
      ),
    );
  }

  Widget _flightStatusIndicator(
    NotificationPayload payload,
    double progress,
    ColorScheme colorScheme,
  ) {
    final motionId = payload.motionId;
    if (FeedbackMotion.rendererFor(motionId) == null) {
      return Icon(
        payload.success ? Icons.check : Icons.priority_high,
        color: colorScheme.primary,
      );
    }
    return FeedbackMotionIndicator(
      motionId: motionId,
      progress: progress,
      size: 24,
      color: _notificationStatusColor(colorScheme, payload.success),
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      success: payload.success,
    );
  }

  Widget _buildIsland(
    List<NotificationPayload> items,
    ColorScheme colorScheme,
    AppLocalizations strings, {
    bool animateStatus = true,
    double detailOpacity = 1,
    double? entryProgress,
  }) {
    final latest =
        (_draggingIsland || _openingAction) && _interactionFrozenPayload != null
            ? _interactionFrozenPayload!
            : _islandLatestPayload ?? items.first;
    final statusPayload = _representativeStatusPayload(
      items,
      preferred: _islandLatestPayload != null ? latest : null,
    )!;
    final failures = items.where((e) => !e.success).length;
    final groupedCount = items
        .where((item) =>
            item.success &&
            item.source == _islandGroupSource &&
            item.taskKind == _islandGroupTaskKind &&
            _islandGroupTargetKeys.contains(_groupTargetKey(item)))
        .map(_groupTargetKey)
        .toSet()
        .length;
    final groupedTitle = groupedCount > 1 && latest.success
        ? strings.notificationTaskCompletedBody(
            '${_islandGroupTypeLabel!} × $groupedCount')
        : null;
    final title = groupedTitle ??
        (!latest.success
            ? latest.source == NotificationSource.appUpdate
                ? latest.title
                : strings.notificationBannerTaskFailedHeading
            : _islandLatestPayload != null || items.length < 3
                ? latest.title
                : strings.notificationInboxHeading);
    final counter = items.length <= 1
        ? ''
        : groupedCount > 1
            ? (items.length > groupedCount
                ? '${items.length}${failures > 0 ? " · ! $failures" : ""}'
                : '')
            : items.length == 2
                ? '+1${failures > 0 ? " · ! $failures" : ""}'
                : '${items.length}${failures > 0 ? " · ! $failures" : ""}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 176) {
            return Align(
              alignment: Alignment.centerLeft,
              child: _StatusIcon(
                key: const ValueKey('notification-island-status'),
                payload: statusPayload,
                size: 26,
                animate: animateStatus,
                progress: entryProgress,
              ),
            );
          }
          return Row(
            children: [
              // A grouped heading starts without an icon. Make room as it appears.
              Opacity(
                opacity: items.length >= 3 ? detailOpacity : 1,
                child: Align(
                  widthFactor: items.length >= 3 ? detailOpacity : 1,
                  child: _StatusIcon(
                    key: const ValueKey('notification-island-status'),
                    payload: statusPayload,
                    size: 26,
                    animate: animateStatus,
                    progress: entryProgress,
                  ),
                ),
              ),
              SizedBox(width: items.length >= 3 ? 10 * detailOpacity : 10),
              Expanded(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    fit: StackFit.passthrough,
                    clipBehavior: Clip.hardEdge,
                    children: [
                      if (previousChildren.isNotEmpty) previousChildren.last,
                      if (currentChild != null) currentChild,
                    ],
                  ),
                  transitionBuilder: (child, animation) => SlideTransition(
                    position: animation.drive(
                      Tween<Offset>(
                        begin: const Offset(0, .35),
                        end: Offset.zero,
                      ),
                    ),
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: ConstrainedText(
                    title,
                    key: ValueKey(title),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ),
              if (counter.isNotEmpty)
                Opacity(
                  opacity: detailOpacity,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 72),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                          alignment: Alignment.center,
                          fit: StackFit.passthrough,
                          clipBehavior: Clip.hardEdge,
                          children: [
                            if (previousChildren.isNotEmpty)
                              previousChildren.last,
                            if (currentChild != null) currentChild,
                          ],
                        ),
                        transitionBuilder: (child, animation) =>
                            SlideTransition(
                          position: animation.drive(
                            Tween<Offset>(
                              begin: const Offset(0, .35),
                              end: Offset.zero,
                            ),
                          ),
                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        ),
                        child: Text(
                          counter,
                          key: ValueKey(counter),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Opacity(
                opacity: detailOpacity,
                child: Icon(
                  Icons.keyboard_arrow_down,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBall(
    int count,
    ColorScheme colorScheme, [
    List<LongRunningOperation> progress = const [],
  ]) {
    final badgeText = count > 99 ? '99+' : '$count';
    return Semantics(
      button: true,
      label: progress.isNotEmpty
          ? _progressLabel(AppLocalizations.of(context)!, progress.last)
          : AppLocalizations.of(context)!.notificationInboxHeading,
      value: count == 0 ? null : (count > 99 ? '99+' : '$count'),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          if (progress.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: KeyedSubtree(
                  key: const ValueKey('notification-ball-progress-ring'),
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(
                        'notification-ball-progress-${progress.last.id}',
                      ),
                      tween: Tween(
                        begin: progress.last.progress ?? 0,
                        end: progress.last.progress ?? 0,
                      ),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      builder: (context, value, _) => CustomPaint(
                        size: Size.infinite,
                        painter: _ProgressRingPainter(
                          colorScheme.onPrimaryContainer,
                          progress.last.progress == null ? null : value,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          AnimatedBuilder(
            key: const ValueKey('notification-ball-reception'),
            animation: _ballReception,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _ballStatus,
                  builder: (context, _) {
                    final rawProgress = _ballStatus.value;
                    final statusProgress = Curves.easeOutCubic.transform(
                      (rawProgress / .38).clamp(0.0, 1.0),
                    );
                    final statusOpacity = 1 -
                        Curves.easeInOut.transform(
                          ((rawProgress - .66) / .34).clamp(0.0, 1.0),
                        );
                    final statusPayload = _ballStatusPayload;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Opacity(
                          key: const ValueKey('notification-ball-bell'),
                          opacity:
                              statusPayload == null ? 1 : 1 - statusOpacity,
                          child: AnimatedSwitcher(
                            duration: MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : const Duration(milliseconds: 140),
                            child: Icon(
                              key: ValueKey(
                                progress.isNotEmpty
                                    ? 'progress-${progress.last.id}-${progress.last.title.name}'
                                    : 'notification-bell',
                              ),
                              progress.isNotEmpty
                                  ? _progressIcon(progress.last.title)
                                  : Icons.notifications_active,
                              color: _ballIdle
                                  ? colorScheme.onSurface
                                  : colorScheme.onPrimaryContainer,
                              semanticLabel: progress.isNotEmpty
                                  ? _progressLabel(
                                      AppLocalizations.of(context)!,
                                      progress.last,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        if (statusPayload case final payload?)
                          Opacity(
                            key: const ValueKey(
                                'notification-ball-status-opacity'),
                            opacity: statusOpacity,
                            child: IgnorePointer(
                              child: FeedbackMotion.rendererFor(
                                          payload.motionId) ==
                                      null
                                  ? CustomPaint(
                                      key: const ValueKey(
                                          'notification-ball-status'),
                                      size: const Size.square(24),
                                      painter: _StatusPainter(
                                        _notificationStatusColor(
                                            colorScheme, payload.success),
                                        payload.success,
                                        statusProgress,
                                      ),
                                    )
                                  : _StatusIcon(
                                      key: const ValueKey(
                                          'notification-ball-status'),
                                      payload: payload,
                                      size: 24,
                                      animate: false,
                                      progress: statusProgress,
                                    ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
            builder: (context, child) {
              final t = _ballReception.value;
              final scale = t < .55
                  ? .96 + .065 * Curves.easeOutCubic.transform(t / .55)
                  : 1.025 -
                      .025 * Curves.easeOutCubic.transform((t - .55) / .45);
              return Transform.scale(scale: scale, child: child);
            },
          ),
          if (count > 0)
            Positioned(
              key: const ValueKey('notification-ball-badge-position'),
              top: -4,
              right: -5,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: .72, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                builder: (context, scale, child) => Transform.scale(
                  key: const ValueKey('notification-ball-badge-scale'),
                  scale: scale,
                  child: child,
                ),
                child: Container(
                  key: const ValueKey('notification-ball-badge'),
                  constraints:
                      const BoxConstraints(minWidth: 21, minHeight: 21),
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: colorScheme.error,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    badgeText,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colorScheme.onError,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ),
            ),
          if (progress.length > 1)
            Positioned(
              key: const ValueKey('notification-ball-task-count-position'),
              left: -11,
              bottom: -5,
              child: Semantics(
                container: true,
                excludeSemantics: true,
                label: AppLocalizations.of(context)!
                    .notificationActiveTaskCount(progress.length),
                value: progress.length > 99 ? '99+' : '${progress.length}',
                child: Container(
                  key: const ValueKey('notification-ball-task-count'),
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 21),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colorScheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.layers_outlined,
                        size: 12,
                        color: colorScheme.onSecondaryContainer,
                      ),
                      const SizedBox(width: 2),
                      AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 140),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, .25),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: Text(
                          progress.length > 99 ? '99+' : '${progress.length}',
                          key: ValueKey('task-count-${progress.length}'),
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSecondaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBanner(
    List<NotificationPayload> items,
    List<LongRunningOperation> progress,
    AppLocalizations strings,
    ColorScheme colorScheme,
    Size size,
    double bottomInset, {
    bool hideCollapseHeader = false,
  }) {
    final single = items.length == 1 && progress.isEmpty;
    final media = MediaQuery.of(context);
    final available = math.max(
      0.0,
      size.height - media.padding.vertical - bottomInset - 28,
    );
    final height = math.min(available, math.max(240.0, available * .62));
    // With an IME covering nearly the whole screen, borrow enough room
    // above it to keep both actions reachable and the list scrollable.
    final panelHeight = math.min(
      math.max(0.0, size.height - media.padding.vertical - 20),
      math.max(160.0, height),
    );
    final barHeight = math.min(64.0, panelHeight * .30);
    final list = _orderedBannerItems(items);
    final collapse = IconButton(
      onPressed: _collapseBanner,
      icon: Icon(
        Icons.keyboard_arrow_up,
        semanticLabel: MaterialLocalizations.of(context).closeButtonTooltip,
      ),
    );
    final header = Row(
      children: [
        const SizedBox(width: 18),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              items.isEmpty
                  ? strings.statusInProgress
                  : '${strings.notificationInboxHeading}  ${items.length}',
              key: !_morphActive && items.length >= 3
                  ? _collapseHeaderMeasureKey
                  : null,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
        collapse,
      ],
    );
    final footer = Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: _markAllRead,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(strings.notificationInboxReadAll),
        ),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: math.max(0, math.min(size.width - 32, 560)),
        maxHeight: panelHeight,
      ),
      child: Material(
        color: colorScheme.surfaceContainerHigh,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!single && (items.isNotEmpty || progress.isNotEmpty))
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: barHeight),
                child: hideCollapseHeader && items.length >= 3
                    ? Visibility(
                        visible: false,
                        maintainState: true,
                        maintainAnimation: true,
                        maintainSize: true,
                        child: header,
                      )
                    : header,
              ),
            Flexible(
              child: ListView(
                controller: _bannerScroll,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final operation in progress)
                    ListTile(
                      key: ValueKey('notification-progress-${operation.id}'),
                      leading: Icon(_progressIcon(operation.title),
                          color: colorScheme.primary),
                      title: Text(_progressLabel(strings, operation)),
                    ),
                  if (_newItemsCount > 0)
                    TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _bannerOrder = list
                              .map((e) => e.identityKey)
                              .toList(growable: false);
                          _newItemsCount = 0;
                        });
                        if (_bannerScroll.hasClients) _bannerScroll.jumpTo(0);
                      },
                      icon: const Icon(Icons.arrow_upward, size: 16),
                      label: Text(strings.notificationInboxNewItems),
                    ),
                  for (final item in list)
                    _NotificationRow(
                      key: ValueKey(item.identityKey),
                      payload: item,
                      onShare: widget.onShareNotification == null
                          ? null
                          : _shareNotification,
                      onCustomAction: _runCustomNotificationAction,
                      isPreview: _previewActive,
                      collapse: single ? collapse : null,
                      hideHeader: hideCollapseHeader &&
                          items.length < 3 &&
                          item.identityKey == items.first.identityKey,
                      animateStatus: !hideCollapseHeader,
                      measureHeaderKey: items.length < 3 &&
                              !_morphActive &&
                              _mode == _OverlayMode.banner &&
                              item.identityKey == items.first.identityKey
                          ? _collapseHeaderMeasureKey
                          : null,
                      onSampleRetry: widget.onSampleAction == null
                          ? null
                          : () => widget.onSampleAction!(
                              item, NotificationActionId.retry),
                      onOpenTask: () => widget.onSampleAction == null
                          ? _openTask(item)
                          : widget.onSampleAction!(
                              item, NotificationActionId.openTarget),
                      onRetry: (page) => _openTask(item, page),
                      onCatCatchRetry: () => _retryCatCatch(item),
                      onOpenResult: () => _openResult(item),
                      onRead: () => _markRead(item),
                    ),
                ],
              ),
            ),
            if (!single && items.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: barHeight),
                child: footer,
              ),
          ],
        ),
      ),
    );
  }

  Widget _withBallInteractions({
    required bool island,
    required Widget child,
  }) =>
      MouseRegion(
        onEnter: (_) {
          _ballHovered = true;
          _wakeBall();
        },
        onExit: (_) {
          _ballHovered = false;
          _armBallIdleTimer();
        },
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.enter): () =>
                _openBanner(fromBall: !island),
            const SingleActivator(LogicalKeyboardKey.space): () =>
                _openBanner(fromBall: !island),
          },
          child: Focus(
            key: const ValueKey('notification-ball-focus'),
            focusNode: _ballFocusNode,
            onFocusChange: (focused) {
              if (mounted) setState(() => _ballFocused = focused);
              if (focused) {
                _wakeBall();
              } else {
                _armBallIdleTimer();
              }
            },
            child: Listener(
              onPointerDown: (_) {
                _ballHeld = true;
                _wakeBall();
              },
              onPointerUp: (_) {
                _ballHeld = false;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _wakeBall();
                });
              },
              onPointerCancel: (_) {
                _ballHeld = false;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _wakeBall();
                });
              },
              child: child,
            ),
          ),
        ),
      );

  String _progressLabel(AppLocalizations strings, LongRunningOperation item) {
    final title = switch (item.title) {
      LongRunningOperationTitle.audioTranscription => strings.asrPageTitle,
      LongRunningOperationTitle.updateDownload => strings.updateDownloading,
    };
    final phase = switch (item.phase) {
      LongRunningOperationPhase.uploading => strings.asrFailureStageUploading,
      LongRunningOperationPhase.receiving => strings.asrFailureStageReceiving,
      _ => strings.statusInProgress,
    };
    final percentage = item.progress;
    return percentage == null
        ? '$title, $phase'
        : '$title, $phase, ${(percentage * 100).round()}%';
  }

  IconData _progressIcon(LongRunningOperationTitle title) => switch (title) {
        LongRunningOperationTitle.audioTranscription => Icons.mic_none,
        LongRunningOperationTitle.updateDownload => Icons.system_update_alt,
      };

  @override
  void dispose() {
    final navigator = _feedbackNavigator;
    final callback = _feedbackChangeCallback;
    if (navigator != null && callback != null) {
      IslandFeedback.detach(navigator, callback);
    }
    _flight.dispose();
    _ballReception.dispose();
    _surfaceMorph.dispose();
    _ballStatus.dispose();
    _islandEntry.dispose();
    _bannerScroll.dispose();
    _ballFocusNode.dispose();
    WidgetsBinding.instance.removeObserver(this);
    NotificationAvoidanceRegistry.instance.removeListener(_obstaclesChanged);
    _avoidanceMotionTimer?.cancel();
    _dwellTimer?.cancel();
    _ballIdleTimer?.cancel();
    _progressExitTimer?.cancel();
    super.dispose();
  }
}

NoticeTarget _customTarget(NotificationPayload payload) => NoticeTarget(
      source: NoticeSource.values.byName(payload.source.name),
      id: payload.targetId,
      resultId: payload.resultId,
    );

String? _customLabel(BuildContext context, String id) {
  try {
    final label = NoticeActionRegistry.lookup(id)?.labelBuilder(context);
    return label == null || label.trim().isEmpty ? null : label;
  } catch (_) {
    return null;
  }
}

class _NotificationRow extends ConsumerWidget {
  final NotificationPayload payload;
  final Future<bool> Function(NotificationPayload payload)? onShare;
  final Future<bool> Function(NotificationPayload payload, String actionId)
      onCustomAction;
  final bool isPreview;
  final VoidCallback onOpenTask;
  final VoidCallback onOpenResult;
  final VoidCallback? onSampleRetry;
  final ValueChanged<Widget> onRetry;
  final VoidCallback onCatCatchRetry;
  final VoidCallback onRead;
  final Widget? collapse;
  final bool animateStatus;
  final bool hideHeader;
  final GlobalKey? measureHeaderKey;
  const _NotificationRow({
    super.key,
    required this.payload,
    this.onShare,
    required this.onCustomAction,
    required this.isPreview,
    required this.onOpenTask,
    required this.onOpenResult,
    this.onSampleRetry,
    required this.onRetry,
    required this.onCatCatchRetry,
    required this.onRead,
    this.collapse,
    required this.animateStatus,
    this.hideHeader = false,
    this.measureHeaderKey,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final sample = onSampleRetry != null;
    final backgroundTask = sample ||
            isPreview ||
            payload.source != NotificationSource.backgroundTask
        ? null
        : ref
            .watch(backgroundTasksProvider)
            .where((e) => e.id == payload.targetId)
            .firstOrNull;
    final synthesisTask =
        sample || isPreview || payload.source != NotificationSource.synthesis
            ? null
            : ref
                .watch(taskListProvider)
                .where((e) => e.id == payload.targetId)
                .firstOrNull;
    final catCatchTask =
        sample || isPreview || payload.source != NotificationSource.catCatch
            ? null
            : ref
                .watch(catcatchTasksProvider)
                .where((e) => e.id == payload.targetId)
                .firstOrNull;
    final conversationTitle =
        !sample && payload.source == NotificationSource.conversation
            ? ref
                .watch(conversationsProvider)
                .where((conversation) => conversation.id == payload.targetId)
                .firstOrNull
                ?.title
            : null;
    final safeConversationTitle = conversationTitle?.trim().isNotEmpty == true
        ? conversationTitle!.trim()
        : strings.conversationNew;
    final taskFlowReady = !sample &&
        ref.watch(taskFlowExecutionRestoreStatusProvider) ==
            FlowExecutionRestoreStatus.ready;
    final flowExecutions =
        sample ? null : ref.watch(taskFlowExecutionsProvider);
    final flowManaged = taskFlowReady &&
        flowExecutions!.any(
          (flow) =>
              flow.subTasks.any((step) => step.subTaskId == payload.targetId),
        );
    final flowTargetAvailable = taskFlowReady &&
        flowExecutions!.any((flow) => flow.id == payload.targetId);
    final result = switch (payload.source) {
      NotificationSource.backgroundTask
          when backgroundTask?.status == TaskStatus.completed &&
              payload.success =>
        backgroundTask?.downloadedFilePath,
      NotificationSource.synthesis
          when synthesisTask?.status == TaskStatus.completed &&
              payload.success =>
        synthesisTask?.downloadedFilePath,
      NotificationSource.catCatch
          when catCatchTask?.status == catcatch.TaskStatus.completed &&
              payload.success =>
        catCatchTask?.downloadedFilePath,
      _ => null,
    };
    final retry = sample ||
        !isPreview &&
            !payload.success &&
            (payload.source == NotificationSource.appUpdate ||
                (taskFlowReady &&
                    !flowManaged &&
                    switch (payload.source) {
                      NotificationSource.backgroundTask =>
                        backgroundTask?.status == TaskStatus.failed &&
                            backgroundTask?.type != BackgroundTaskType.chat,
                      NotificationSource.synthesis =>
                        synthesisTask?.status == TaskStatus.failed,
                      NotificationSource.catCatch =>
                        catCatchTask?.status == catcatch.TaskStatus.failed &&
                            catCatchTask?.groupParentId == null,
                      _ => false,
                    }));
    void openRetry() {
      if (sample) return onSampleRetry!();
      switch (payload.source) {
        case NotificationSource.backgroundTask:
          final task = backgroundTask;
          if (task == null) return;
          switch (task.type) {
            case BackgroundTaskType.asr:
              onRetry(AsrPage(retryData: task.retryData, retryTaskId: task.id));
            case BackgroundTaskType.ocr:
              onRetry(
                OcrPage(
                  retryData: task.retryData,
                  retryTaskId: task.id,
                  retryTaskGeneration: task,
                  retryPageOutcomes: task.ocrPageOutcomes,
                ),
              );
            case BackgroundTaskType.audioSeparation:
              onRetry(AudioSeparationPage(retryData: task.retryData));
            case BackgroundTaskType.chat:
              break;
          }
        case NotificationSource.synthesis:
          final task = synthesisTask;
          if (task != null) onRetry(TTSCreatePage(retryTask: task));
        case NotificationSource.catCatch:
          onCatCatchRetry();
        case NotificationSource.taskFlow:
        case NotificationSource.conversation:
        case NotificationSource.appUpdate:
        case NotificationSource.unknown:
          if (payload.source == NotificationSource.appUpdate) onOpenTask();
          break;
      }
    }

    final targetAvailable = sample ||
        switch (payload.source) {
          NotificationSource.backgroundTask => backgroundTask != null,
          NotificationSource.synthesis => synthesisTask != null,
          NotificationSource.catCatch => catCatchTask != null,
          NotificationSource.conversation => conversationTitle != null,
          NotificationSource.taskFlow => flowTargetAvailable,
          NotificationSource.appUpdate => true,
          NotificationSource.unknown => false,
        };
    final defaultAction = payload.actions == null;
    final actionEntries = <NotificationActionMetadata>[];
    final customLabels = <String, String>{};
    if (defaultAction) {
      actionEntries.add(NotificationActionMetadata(
        action: retry
            ? NotificationActionId.retry
            : result != null
                ? NotificationActionId.openResult
                : NotificationActionId.openTarget,
      ));
    } else {
      final seen = <String>{};
      for (final metadata in payload.actions!) {
        if (actionEntries.length == 2 || !seen.add(metadata.id)) continue;
        final action = metadata.action;
        final customId = metadata.customId;
        if (customId != null) {
          if (isPreview ||
              !targetAvailable ||
              (payload.source == NotificationSource.appUpdate &&
                  payload.targetId != 'app-update') ||
              !NoticeActionRegistry.isEligible(
                  customId, _customTarget(payload))) {
            continue;
          }
          final label = _customLabel(context, customId);
          if (label != null) {
            customLabels[customId] = label;
            actionEntries.add(metadata);
          }
          continue;
        }
        final eligible = switch (action) {
          NotificationActionId.openTarget => targetAvailable,
          NotificationActionId.openResult => result != null,
          NotificationActionId.retry => retry,
          NotificationActionId.share => onShare != null && result != null,
          NotificationActionId.custom => false,
        };
        if (eligible) actionEntries.add(metadata);
      }
    }
    final actionButtons = actionEntries.map((metadata) {
      final id = metadata.action;
      final label = switch (id) {
        NotificationActionId.openTarget =>
          payload.source == NotificationSource.appUpdate
              ? strings.appUpdateOpenAction
              : payload.source == NotificationSource.conversation
                  ? strings.notificationInboxOpenConversation
                  : strings.notificationInboxOpenTask,
        NotificationActionId.openResult =>
          payload.source == NotificationSource.synthesis
              ? strings.unifiedTaskPlayAudio
              : payload.source == NotificationSource.catCatch
                  ? strings.unifiedTaskOpenFile
                  : strings.notificationInboxOpenResult,
        NotificationActionId.retry =>
          payload.source == NotificationSource.appUpdate
              ? payload.type == NotificationType.updateVerificationFailed
                  ? strings.appUpdateVerificationRetryAction
                  : strings.appUpdateRetryAction
              : strings.unifiedTaskRetry,
        NotificationActionId.share =>
          MaterialLocalizations.of(context).shareButtonLabel,
        NotificationActionId.custom => customLabels[metadata.customId]!,
      };
      return TextButton(
        key: ValueKey(
            'notification-action-${metadata.customId ?? id.name}-${payload.identityKey}'),
        style: TextButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          foregroundColor: theme.colorScheme.primary,
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          textStyle:
              theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w500),
        ),
        onPressed: isPreview
            ? null
            : switch (id) {
                NotificationActionId.openTarget => onOpenTask,
                NotificationActionId.openResult =>
                  result == null ? null : onOpenResult,
                NotificationActionId.retry => openRetry,
                NotificationActionId.share => result == null || onShare == null
                    ? null
                    : () async {
                        await onShare!(payload);
                      },
                NotificationActionId.custom => () =>
                    onCustomAction(payload, metadata.customId!),
              },
        child: Text(label),
      );
    }).toList(growable: false);
    final read = TextButton(
      key: ValueKey('notification-read-${payload.identityKey}'),
      onPressed: onRead,
      child: Text(strings.notificationInboxRead),
    );
    return InkWell(
      onTap: isPreview ? null : onOpenTask,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 2),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Visibility.maintain(
                    visible: !hideHeader,
                    child: _StatusIcon(
                      payload: payload,
                      size: 23,
                      animate: animateStatus,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Visibility.maintain(
                          visible: !hideHeader,
                          child: Text(
                            payload.title,
                            key: measureHeaderKey,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          payload.source == NotificationSource.conversation
                              ? safeConversationTitle
                              : payload.source == NotificationSource.appUpdate
                                  ? '${payload.typeLabel} · ${payload.success ? strings.appUpdateReadyStatus : payload.type == NotificationType.updateVerificationFailed ? strings.appUpdateVerificationFailedStatus : strings.appUpdateFailedStatus}'
                                  : '${payload.typeLabel} · ${payload.success ? strings.notificationBannerTaskCompletedHeading : strings.notificationBannerTaskFailedHeading}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (payload.body?.trim().isNotEmpty == true)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              payload.body!,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (collapse != null) collapse!,
              ],
            ),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, box) {
                if (box.maxWidth < 240 ||
                    MediaQuery.textScalerOf(context).scale(14) > 21) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 33),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(spacing: 16, children: actionButtons),
                        ),
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: read,
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 33),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Wrap(spacing: 16, children: actionButtons),
                        ),
                      ),
                    ),
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: read,
                      ),
                    ),
                  ],
                );
              },
            ),
            if (collapse == null) const Divider(height: 1, endIndent: 10),
          ],
        ),
      ),
    );
  }
}

class _StatusIcon extends StatelessWidget {
  final NotificationPayload payload;
  final double size;
  final bool animate;
  final double? progress;

  const _StatusIcon({
    super.key,
    required this.payload,
    required this.size,
    this.animate = true,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = _notificationStatusColor(colorScheme, payload.success);
    if (progress != null) {
      final statusProgress =
          ((progress! - 252 / 662) / (410 / 662)).clamp(0.0, 1.0) / 1.3;
      return FeedbackMotion.rendererFor(payload.motionId) == null
          ? CustomPaint(
              size: Size.square(size),
              painter: _StatusPainter(color, payload.success, statusProgress),
            )
          : FeedbackMotionIndicator(
              motionId: payload.motionId,
              progress: statusProgress,
              size: size,
              color: color,
              reducedMotion: MediaQuery.disableAnimationsOf(context),
              success: payload.success,
            );
    }
    if (!animate) {
      return FeedbackMotion.rendererFor(payload.motionId) == null
          ? CustomPaint(
              size: Size.square(size),
              painter: _StatusPainter(color, payload.success, 1),
            )
          : FeedbackMotionIndicator(
              motionId: payload.motionId,
              progress: 1,
              size: size,
              color: color,
              reducedMotion: MediaQuery.disableAnimationsOf(context),
              success: payload.success,
            );
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(payload.identityKey),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 650),
      tween: Tween(begin: 0, end: 1),
      builder: (_, t, child) => Transform.scale(
        scale: 1 + .11 * math.sin(math.pi * ((t - .72) / .28).clamp(0, 1)),
        child: FeedbackMotion.rendererFor(payload.motionId) == null
            ? CustomPaint(
                size: Size.square(size),
                painter: _StatusPainter(color, payload.success, t),
              )
            : FeedbackMotionIndicator(
                motionId: payload.motionId,
                progress: t,
                size: size,
                color: color,
                reducedMotion: MediaQuery.disableAnimationsOf(context),
                success: payload.success,
              ),
      ),
    );
  }
}

class _StatusPainter extends CustomPainter {
  final Color color;
  final bool success;
  final double progress;
  _StatusPainter(this.color, this.success, this.progress);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawArc(
      const Rect.fromLTWH(1.5, 1.5, 21, 21),
      -math.pi / 2,
      2 * math.pi * (progress * 2).clamp(0, 1),
      false,
      pen,
    );
    final path = success
        ? (Path()
          ..moveTo(7, 12)
          ..lineTo(10.5, 15.5)
          ..lineTo(17, 8.5))
        : (Path()
          ..moveTo(12, 7)
          ..lineTo(12, 13));
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(
        0,
        metric.length * ((progress - .35) * 2.4).clamp(0, 1),
      ),
      pen,
    );
    if (!success && progress > .7) {
      canvas.drawCircle(const Offset(12, 17), 1.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) =>
      progress != old.progress || color != old.color || success != old.success;
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter(this.color, this.progress);

  final Color color;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = (size.shortestSide - 5) / 2;
    final ring = Paint()
      ..color = color.withValues(alpha: .34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(rect.center, radius, ring);
    if (progress != null) {
      ring.color = color;
      canvas.drawArc(
        Rect.fromCircle(center: rect.center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * progress!.clamp(0.0, 1.0),
        false,
        ring,
      );
    }
  }

  @override
  bool shouldRepaint(_ProgressRingPainter old) =>
      color != old.color || progress != old.progress;
}
