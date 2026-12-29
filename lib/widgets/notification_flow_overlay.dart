import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../pages/unified_task_list_page.dart';
import '../providers/background_task_provider.dart';
import '../providers/notification_provider.dart';
import '../providers/task_provider.dart' show TaskStatus;
import '../services/notification_service.dart';

enum _OverlayMode { hidden, island, ball, banner }

/// App-local notification surface: island entrance, persistent floating ball,
/// and one expandable banner backed by the persisted unread inbox.
class NotificationFlowOverlay extends ConsumerStatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  const NotificationFlowOverlay({super.key, required this.navigatorKey});

  @override
  ConsumerState<NotificationFlowOverlay> createState() =>
      _NotificationFlowOverlayState();
}

class _NotificationFlowOverlayState
    extends ConsumerState<NotificationFlowOverlay>
    with WidgetsBindingObserver {
  static const _ballSize = 56.0;
  static const _horizontalInset = 16.0;
  static const _islandHeight = 60.0;
  static const _islandWidth = 292.0;
  static const _islandDwell = Duration(seconds: 3);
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
  int _bannerOpenCount = 0;
  Timer? _dwellTimer;
  DateTime? _dwellDeadline;
  Duration? _dwellRemaining;
  Duration _animationDuration = _flightDuration;
  bool _draggingIsland = false;
  bool _openingAction = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadBallPosition();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(notificationInboxProvider).isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _flightDuration;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resumeDwellTimer();
    } else {
      _pauseDwellTimer();
    }
  }

  @override
  Future<bool> didPopRoute() async {
    if (_mode != _OverlayMode.banner) return false;
    _collapseBanner();
    return true;
  }

  Future<void> _loadBallPosition() async {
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

  Future<void> _saveBallPosition(Size size, double bottomInset) async {
    final top = _clampedBallTop(size, bottomInset, _ballVerticalFraction);
    _ballVerticalFraction = top / size.height;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_sideKey, _ballOnLeft);
      await prefs.setDouble(_verticalKey, _ballVerticalFraction!);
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
    _previewActive = true;
    _previewPayload = NotificationPayload(
      eventId: 'preview-only',
      taskId: 'preview-only',
      type: NotificationType.taskCompleted,
      title: strings.notificationTaskCompletedTitle('ASR'),
      typeLabel: 'ASR',
      createdAt: DateTime.now(),
    );
    _newItemsCount = 0;
    _openIsland();
  }

  void _hidePreview() {
    _previewActive = false;
    _previewPayload = null;
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _mode = ref.read(notificationInboxProvider).isEmpty
        ? _OverlayMode.hidden
        : _OverlayMode.ball;
    if (ref.read(notificationPreviewProvider)) {
      ref.read(notificationPreviewProvider.notifier).state = false;
    }
    if (mounted) setState(() {});
  }

  void _openIsland() {
    _dwellTimer?.cancel();
    _dwellRemaining = _islandDwell;
    setState(() {
      _mode = _OverlayMode.island;
      _dragOffset = Offset.zero;
    });
    _resumeDwellTimer();
  }

  void _openBanner() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
    _dwellDeadline = null;
    _dwellRemaining = null;
    setState(() {
      _mode = _OverlayMode.banner;
      _dragOffset = Offset.zero;
      _newItemsCount = 0;
      _bannerOpenCount = ref.read(notificationInboxProvider).length;
    });
  }

  void _collapseBanner() {
    if (_previewActive) {
      _hidePreview();
      return;
    }
    if (ref.read(notificationInboxProvider).isEmpty) {
      setState(() => _mode = _OverlayMode.hidden);
      return;
    }
    _openIsland();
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

  void _resumeDwellTimer() {
    if (!mounted || _mode != _OverlayMode.island || _draggingIsland) return;
    _dwellTimer?.cancel();
    final remaining = _dwellRemaining ?? _islandDwell;
    _dwellDeadline = DateTime.now().add(remaining);
    _dwellTimer = Timer(remaining, () {
      if (!mounted || _mode != _OverlayMode.island || _draggingIsland) return;
      setState(() {
        _mode = _OverlayMode.ball;
        _dragOffset = Offset.zero;
      });
      _dwellTimer = null;
      _dwellDeadline = null;
      _dwellRemaining = null;
    });
  }

  void _startIslandDrag() {
    _draggingIsland = true;
    _pauseDwellTimer();
  }

  void _endIslandDrag(DragEndDetails details, Size size) {
    final origin = Offset(
      size.width / 2,
      MediaQuery.paddingOf(context).top + 42,
    );
    final draggedCenter = origin + _dragOffset;
    final ballTop = _clampedBallTop(
      size,
      MediaQuery.viewInsetsOf(context).bottom,
      _ballVerticalFraction,
    );
    final target = Offset(
      _ballOnLeft
          ? _horizontalInset + _ballSize / 2
          : size.width - _horizontalInset - _ballSize / 2,
      ballTop + _ballSize / 2,
    );
    final velocity = details.velocity.pixelsPerSecond;
    final toTarget = target - draggedCenter;
    final flingTowardBall =
        velocity.distance > 720 &&
        velocity.dx * toTarget.dx + velocity.dy * toTarget.dy > 0;
    final nearBall = toTarget.distance < 120;
    _draggingIsland = false;
    if (nearBall || flingTowardBall) {
      _dwellTimer?.cancel();
      setState(() {
        _mode = _OverlayMode.ball;
        _dragOffset = Offset.zero;
      });
      return;
    }
    setState(() => _dragOffset = Offset.zero);
    _resumeDwellTimer();
  }

  Future<void> _openTask(NotificationPayload payload) async {
    if (_openingAction || _previewActive) return;
    _openingAction = true;
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) {
      _openingAction = false;
      return;
    }
    try {
      final future = navigator.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => UnifiedTaskListPage(initialTaskId: payload.taskId),
        ),
      );
      await ref
          .read(notificationInboxProvider.notifier)
          .markRead(payload.eventId);
      if (mounted) setState(() => _mode = _OverlayMode.ball);
      unawaited(future);
    } catch (_) {
      _showActionError();
    } finally {
      _openingAction = false;
    }
  }

  Future<void> _openResult(NotificationPayload payload, String path) async {
    if (_openingAction || _previewActive) return;
    _openingAction = true;
    try {
      if (!await openFile(path, context)) {
        _showActionError();
        return;
      }
      await ref
          .read(notificationInboxProvider.notifier)
          .markRead(payload.eventId);
      if (mounted && ref.read(notificationInboxProvider).isEmpty) {
        setState(() => _mode = _OverlayMode.hidden);
      }
    } catch (_) {
      _showActionError();
    } finally {
      _openingAction = false;
    }
  }

  void _showActionError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.notificationUnknownError),
      ),
    );
  }

  Future<void> _markRead(NotificationPayload payload) async {
    if (_previewActive) return;
    await ref
        .read(notificationInboxProvider.notifier)
        .markRead(payload.eventId);
    if (!mounted) return;
    if (ref.read(notificationInboxProvider).isEmpty) {
      setState(() => _mode = _OverlayMode.hidden);
    }
  }

  Future<void> _markAllRead() async {
    if (_previewActive) return;
    await ref.read(notificationInboxProvider.notifier).markAllRead();
    if (mounted) setState(() => _mode = _OverlayMode.hidden);
  }

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(notificationInboxProvider);
    final preview = ref.watch(notificationPreviewProvider);
    ref.watch(notificationAnnouncementProvider);
    ref.watch(notificationBannerRequestProvider);
    final strings = AppLocalizations.of(context)!;
    final media = MediaQuery.of(context);
    final size = media.size;
    final bottomInset = media.viewInsets.bottom;
    final items = _previewActive && _previewPayload != null
        ? <NotificationPayload>[_previewPayload!]
        : inbox;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _animationDuration = reduceMotion ? Duration.zero : _flightDuration;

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
      if (_mode == _OverlayMode.banner) {
        setState(
          () => _newItemsCount = math
              .max(1, inbox.length - _bannerOpenCount)
              .toInt(),
        );
      } else {
        _newItemsCount = inbox.length;
        _openIsland();
      }
    });
    ref.listen(notificationBannerRequestProvider, (previous, next) {
      if (next != previous && inbox.isNotEmpty) _openBanner();
    });
    ref.listen(notificationInboxProvider, (previous, next) {
      if (!_previewActive && next.isEmpty && _mode != _OverlayMode.hidden) {
        _dwellTimer?.cancel();
        setState(() => _mode = _OverlayMode.hidden);
      } else if (!_previewActive &&
          previous?.isEmpty == true &&
          next.isNotEmpty) {
        setState(() => _mode = _OverlayMode.ball);
      }
    });

    if (preview && !_previewActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(notificationPreviewProvider)) _showPreview();
      });
    }

    if (_mode == _OverlayMode.hidden || items.isEmpty) {
      return const SizedBox.shrink();
    }

    final colorScheme = Theme.of(context).colorScheme;
    final ballTop = _clampedBallTop(size, bottomInset, _ballVerticalFraction);
    final islandTop = media.padding.top + 12;
    final islandLeft =
        ((size.width - math.min(_islandWidth, size.width - 24)) / 2);
    final ballLeft = _ballOnLeft ? _horizontalInset : null;
    final ballRight = _ballOnLeft ? null : _horizontalInset;
    final isOrbVisible =
        _mode == _OverlayMode.island || _mode == _OverlayMode.ball;

    return IgnorePointer(
      ignoring: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_mode == _OverlayMode.banner)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _collapseBanner,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: .08),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.only(top: islandTop),
                      child: GestureDetector(
                        onTap: () {},
                        child: _buildBanner(
                          items,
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
          if (isOrbVisible)
            AnimatedPositioned(
              duration: _animationDuration,
              curve: Curves.easeInOutCubic,
              left: _mode == _OverlayMode.island
                  ? islandLeft + _dragOffset.dx
                  : ballLeft == null
                  ? null
                  : ballLeft + _dragOffset.dx,
              right: _mode == _OverlayMode.island
                  ? null
                  : ballRight == null
                  ? null
                  : ballRight - _dragOffset.dx,
              top:
                  (_mode == _OverlayMode.island ? islandTop : ballTop) +
                  _dragOffset.dy,
              width: _mode == _OverlayMode.island
                  ? math.min(_islandWidth, size.width - 24)
                  : _ballSize,
              height: _mode == _OverlayMode.island ? _islandHeight : _ballSize,
              child: GestureDetector(
                onTap: _openBanner,
                onPanStart: (_) {
                  if (_mode == _OverlayMode.island) _startIslandDrag();
                },
                onPanUpdate: (details) {
                  setState(() => _dragOffset += details.delta);
                },
                onPanEnd: (details) {
                  if (_mode == _OverlayMode.island) {
                    _endIslandDrag(details, size);
                  } else {
                    final globalX = details.globalPosition.dx;
                    _ballOnLeft = globalX < size.width / 2;
                    _ballVerticalFraction =
                        _clampedBallTop(
                          size,
                          bottomInset,
                          details.globalPosition.dy - _ballSize / 2,
                        ) /
                        size.height;
                    setState(() => _dragOffset = Offset.zero);
                    unawaited(_saveBallPosition(size, bottomInset));
                  }
                },
                child: AnimatedContainer(
                  duration: _animationDuration,
                  curve: Curves.easeInOutCubic,
                  decoration: BoxDecoration(
                    color: _mode == _OverlayMode.island
                        ? colorScheme.surfaceContainerHigh
                        : colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(
                      _mode == _OverlayMode.island ? 32 : 28,
                    ),
                    border: Border.all(color: colorScheme.outlineVariant),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .16),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: _mode == _OverlayMode.island
                      ? _buildIsland(items, colorScheme, strings)
                      : _buildBall(items.length, colorScheme),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildIsland(
    List<NotificationPayload> items,
    ColorScheme colorScheme,
    AppLocalizations strings,
  ) {
    final latest = items.first;
    final statusPayload = items.firstWhere(
      (item) => !item.success,
      orElse: () => latest,
    );
    final title = items.length == 1
        ? latest.title
        : items.length == 2
        ? '${latest.title} · ${items[1].title}'
        : '${latest.title} · ${items[1].title} +${items.length - 2}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _StatusIcon(payload: statusPayload, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.keyboard_arrow_down, color: colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }

  Widget _buildBall(int count, ColorScheme colorScheme) {
    final badgeText = count > 99 ? '99+' : '$count';
    return TweenAnimationBuilder<double>(
      key: const ValueKey('notification-ball-reception'),
      tween: Tween(begin: .72, end: 1),
      duration: _animationDuration,
      curve: Curves.elasticOut,
      builder: (context, scale, child) =>
          Transform.scale(scale: scale, child: child),
      child: Semantics(
        button: true,
        label: AppLocalizations.of(context)!.notificationInboxHeading,
        value: count > 99 ? '99+' : '$count',
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.notifications_active,
              color: colorScheme.onPrimaryContainer,
            ),
            Positioned(
              top: -4,
              right: -5,
              child: Container(
                constraints: const BoxConstraints(minWidth: 21, minHeight: 21),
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
          ],
        ),
      ),
    );
  }

  Widget _buildBanner(
    List<NotificationPayload> items,
    AppLocalizations strings,
    ColorScheme colorScheme,
    Size size,
    double bottomInset,
  ) {
    final availableHeight =
        size.height -
        MediaQuery.paddingOf(context).top -
        MediaQuery.paddingOf(context).bottom -
        bottomInset -
        32;
    final maxHeight = math.max(180.0, availableHeight * .62);
    final contentHeight = math.min(maxHeight, 120 + items.length * 142.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
      child: SizedBox(
        width: math.min(size.width - 32, 560),
        height: contentHeight,
        child: Material(
          color: colorScheme.surfaceContainerHigh,
          elevation: 8,
          shadowColor: Colors.black.withValues(alpha: .2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${strings.notificationInboxHeading}  ${items.length}',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_newItemsCount > 0 && !_previewActive)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          strings.notificationInboxNewItems,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: colorScheme.primary),
                        ),
                      ),
                    Semantics(
                      button: true,
                      label: strings.notificationInboxHeading,
                      child: IconButton(
                        onPressed: _collapseBanner,
                        icon: const Icon(Icons.keyboard_arrow_up),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: items.length,
                  findChildIndexCallback: (key) {
                    if (key is ValueKey<String>) {
                      final index = items.indexWhere(
                        (item) => item.eventId == key.value,
                      );
                      return index < 0 ? null : index;
                    }
                    return null;
                  },
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return _NotificationRow(
                      key: ValueKey(item.eventId),
                      payload: item,
                      isPreview: _previewActive,
                      onOpenTask: () => _openTask(item),
                      onOpenResult: (path) => _openResult(item, path),
                      onRead: () => _markRead(item),
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 12, 4),
                  child: TextButton(
                    onPressed: _previewActive
                        ? _hidePreview
                        : () => unawaited(_markAllRead()),
                    child: Text(
                      _previewActive
                          ? strings.notificationInboxRead
                          : strings.notificationInboxReadAll,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dwellTimer?.cancel();
    super.dispose();
  }
}

class _NotificationRow extends ConsumerWidget {
  final NotificationPayload payload;
  final bool isPreview;
  final VoidCallback onOpenTask;
  final ValueChanged<String> onOpenResult;
  final VoidCallback onRead;

  const _NotificationRow({
    super.key,
    required this.payload,
    required this.isPreview,
    required this.onOpenTask,
    required this.onOpenResult,
    required this.onRead,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final task = isPreview
        ? null
        : ref
              .watch(backgroundTasksProvider)
              .where((task) => task.id == payload.taskId)
              .firstOrNull;
    final resultPath = task?.status == TaskStatus.completed
        ? task?.downloadedFilePath
        : null;
    final actionLabel = resultPath == null
        ? strings.notificationInboxOpenTask
        : strings.notificationInboxOpenResult;
    return Column(
      children: [
        InkWell(
          onTap: isPreview ? null : onOpenTask,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _StatusIcon(payload: payload, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        payload.title,
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        payload.success
                            ? strings.notificationBannerTaskCompletedHeading
                            : strings.notificationBannerTaskFailedHeading,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (!isPreview) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onRead,
                    child: Text(strings.notificationInboxRead),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!isPreview)
          Padding(
            padding: const EdgeInsets.fromLTRB(54, 0, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: resultPath == null
                        ? onOpenTask
                        : () => onOpenResult(resultPath),
                    icon: Icon(
                      resultPath == null
                          ? Icons.open_in_new
                          : Icons.folder_open,
                      size: 18,
                    ),
                    label: Text(actionLabel, textAlign: TextAlign.center),
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 1, indent: 54, endIndent: 12),
      ],
    );
  }
}

class _StatusIcon extends StatelessWidget {
  final NotificationPayload payload;
  final double size;

  const _StatusIcon({required this.payload, required this.size});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = payload.success ? const Color(0xff75d2a1) : colorScheme.error;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .18),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Icon(
        payload.success ? Icons.check : Icons.priority_high,
        color: color,
        size: size * .64,
      ),
    );
  }
}
