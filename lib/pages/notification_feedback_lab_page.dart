import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../feedback/stroom_feedback.dart';
import '../l10n/app_localizations.dart';
import '../providers/long_running_progress_provider.dart';
import '../providers/notification_provider.dart';
import '../services/notification_service.dart';
import '../widgets/constrained_text.dart';
import '../widgets/island_feedback.dart'
    show IslandFeedback, IslandFeedbackScope;
import '../widgets/notification_flow_overlay.dart';

class _SampleInbox extends NotificationInboxNotifier {
  _SampleInbox(super.archive);

  void receive(NotificationPayload event) => state = [event, ...state];

  @override
  Future<void> markRead(String eventId,
      {NotificationSource source = NotificationSource.backgroundTask}) async {
    state = state
        .where((item) => item.eventId != eventId || item.source != source)
        .toList();
  }

  @override
  Future<void> markAllRead() async => state = const [];
}

class _Enabled extends InAppNotificationsNotifier {
  _Enabled() {
    state = true;
  }
}

final _tasks = StateProvider<List<LongRunningOperation>>((ref) => [
      for (final i in [1, 2])
        LongRunningOperation(
          id: 'sample-$i',
          kind: LongRunningOperationKind.asr,
          title: LongRunningOperationTitle.audioTranscription,
          phase: i == 1
              ? LongRunningOperationPhase.uploading
              : LongRunningOperationPhase.receiving,
          startedAt: DateTime.now().subtract(const Duration(seconds: 3)),
          order: i,
          progress: i == 1 ? .34 : .78,
        ),
    ]);

class NotificationFeedbackLabPage extends StatefulWidget {
  const NotificationFeedbackLabPage({super.key});

  @override
  State<NotificationFeedbackLabPage> createState() => _LabPageState();
}

class _LabPageState extends State<NotificationFeedbackLabPage> {
  int _session = 0;

  @override
  Widget build(BuildContext context) => kDebugMode
      ? _LabSession(
          key: ValueKey(_session), reset: () => setState(() => _session++))
      : const SizedBox.shrink();
}

class _LabSession extends StatefulWidget {
  const _LabSession({super.key, required this.reset});
  final VoidCallback reset;

  @override
  State<_LabSession> createState() => _LabSessionState();
}

class _LabSessionState extends State<_LabSession> {
  static const _spark = 'stroom.debug.notification-lab.spark';
  final _navigator = GlobalKey<NavigatorState>();
  final _container = ProviderContainer(overrides: [
    notificationInboxProvider.overrideWith((ref) =>
        _SampleInbox(ref.read(notificationReadArchiveProvider.notifier))),
    inAppNotificationsEnabledProvider.overrideWith((ref) => _Enabled()),
    longRunningProgressProvider.overrideWith((ref) => ref.watch(_tasks)),
  ]);
  NavigatorState? _feedbackNavigator;
  FeedbackKind _kind = FeedbackKind.success;
  int _count = 1;
  int _actions = 1;
  int _sequence = 0;
  bool _dark = false;
  bool _narrow = false;
  bool _large = false;
  String _message = '';
  String? _result;
  bool _zh = false;

  String _t(String en, String zh) => _zh ? zh : en;
  String get _title =>
      _message.isEmpty ? _t('Preview feedback', '通知示例') : _message;
  FeedbackMotion get _motion => _kind == FeedbackKind.info
      ? FeedbackMotion.custom(_spark)
      : FeedbackMotion.check;

  @override
  void initState() {
    super.initState();
    if (FeedbackMotion.rendererFor(_spark) == null) {
      FeedbackMotion.register(
          _spark,
          (context, progress, size, color, reduced) => Transform.rotate(
              angle: reduced ? 0 : (progress - 1) * 1.5,
              child: Icon(Icons.auto_awesome, size: size, color: color)));
    }
  }

  @override
  void dispose() {
    final navigator = _feedbackNavigator;
    if (navigator != null) IslandFeedback.disposeNavigator(navigator);
    _container.dispose();
    super.dispose();
  }

  void _show() {
    final scope = IslandFeedbackScope.forNavigator(
        _feedbackNavigator ??= _navigator.currentState!);
    for (var i = 1; i <= _count; i++) {
      final text = _count == 1 ? _title : '$_title · $i';
      late IslandFeedbackHandle handle;
      void undo() {
        handle.dismiss();
        setState(() => _result = _t('Undone', '已撤销'));
      }

      void retry() {
        handle.update(
            kind: FeedbackKind.info,
            content: Text(_t('Retrying sample', '正在重试示例')));
        setState(() => _result = _t('Retrying sample', '正在重试示例'));
      }

      handle = scope.show(
        content: _actions < 2
            ? Text(text)
            : Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(text),
                TextButton(onPressed: undo, child: Text(_t('Undo', '撤销')))
              ]),
        kind: _kind,
        motion: _motion,
        actionLabel: _actions == 0 ? null : _t('Retry', '重试'),
        onAction: _actions == 0 ? null : retry,
      );
    }
  }

  void _receive({String? task}) {
    final inbox =
        _container.read(notificationInboxProvider.notifier) as _SampleInbox;
    for (var i = 1; i <= (task == null ? _count : 1); i++) {
      final now = DateTime.now();
      final id = 'lab-${++_sequence}';
      final event = NotificationPayload(
        eventId: id,
        taskId: task ?? id,
        taskKind: NotificationTaskKind.asr,
        type: _kind == FeedbackKind.error
            ? NotificationType.taskFailed
            : NotificationType.taskCompleted,
        title: task != null
            ? _t('Transcription receipt', '转写回执')
            : _count == 1
                ? _title
                : '$_title · $i',
        typeLabel: 'ASR',
        createdAt: now,
        motionId: _motion.id,
        actions: [
          if (_actions > 0)
            const NotificationActionMetadata(
                action: NotificationActionId.retry),
          if (_actions > 1)
            const NotificationActionMetadata(
                action: NotificationActionId.openTarget),
        ],
      );
      inbox.receive(event);
      _container.read(notificationAnnouncementPayloadProvider.notifier).state =
          NotificationAnnouncement(payload: event, receivedAt: now);
      _container.read(notificationAnnouncementProvider.notifier).state++;
    }
  }

  void _handoff() {
    final tasks = _container.read(_tasks);
    if (tasks.isEmpty) {
      _container.invalidate(_tasks);
    } else {
      _container.read(_tasks.notifier).state = tasks.sublist(1);
      _receive(task: tasks.first.id);
    }
    setState(() {});
  }

  void _act(NotificationPayload event, NotificationActionId action) {
    if (action == NotificationActionId.retry) {
      final tasks = _container.read(_tasks.notifier);
      if (!tasks.state.any((item) => item.id == event.targetId)) {
        tasks.state = [
          ...tasks.state,
          LongRunningOperation(
              id: event.targetId,
              kind: LongRunningOperationKind.asr,
              title: LongRunningOperationTitle.audioTranscription,
              phase: LongRunningOperationPhase.preparing,
              startedAt: DateTime.now(),
              order: ++_sequence,
              progress: .1)
        ];
      }
    }
    setState(() => _result =
        '${action == NotificationActionId.retry ? _t("Retry", "重试") : _t("Sample task", "示例任务")} · ${event.targetId}');
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    _zh = locale.languageCode == 'zh';
    final direction = Directionality.of(context);
    final media = MediaQuery.of(context);
    final app = MaterialApp(
      navigatorKey: _navigator,
      debugShowCheckedModeBanner: false,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Theme.of(context).colorScheme.primary,
        brightness: _dark ? Brightness.dark : Brightness.light,
      ),
      builder: (context, child) => LayoutBuilder(
        builder: (_, constraints) => Directionality(
          textDirection: direction,
          child: MediaQuery(
            data: media.copyWith(
              size: constraints.biggest,
              textScaler:
                  _large ? const TextScaler.linear(1.5) : media.textScaler,
            ),
            child: Stack(fit: StackFit.expand, children: [
              // Keep a toolbar-height lane free for the production island.
              ColoredBox(
                color: Theme.of(context).colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.only(top: kToolbarHeight),
                  child: child!,
                ),
              ),
              NotificationFlowOverlay(
                  navigatorKey: _navigator, onSampleAction: _act),
            ]),
          ),
        ),
      ),
      home: Scaffold(
        appBar: AppBar(
          scrolledUnderElevation: 0,
          leading: BackButton(onPressed: () => Navigator.of(context).pop()),
          title: ConstrainedText(_t('Notification lab', '通知演示'), maxLines: 1),
          actions: [
            IconButton(
              tooltip: _t('Reset controls', '重置'),
              onPressed: widget.reset,
              icon: const Icon(Icons.restart_alt),
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: Builder(builder: _controls),
              ),
            ),
          ),
        ),
      ),
    );
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: Center(
        child: SizedBox(
          width: _narrow ? 320 : double.infinity,
          child: ClipRect(
              child:
                  UncontrolledProviderScope(container: _container, child: app)),
        ),
      ),
    );
  }

  Widget _controls(BuildContext context) {
    final theme = Theme.of(context);
    final tasks = _container.read(_tasks);
    Widget choices<T>(String title, Map<T, String> values, T selected,
            ValueChanged<T> change) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: theme.textTheme.titleSmall),
          Wrap(spacing: 8, children: [
            for (final option in values.entries)
              ChoiceChip(
                  label: ConstrainedText(option.value, maxLines: 1),
                  selected: selected == option.key,
                  onSelected: (_) => setState(() => change(option.key))),
          ]),
          const SizedBox(height: 12),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          _t('Samples stay on this page. Tap the floating ball to inspect tasks and receipts.',
              '示例仅在本页生效。轻触悬浮球查看任务与回执。'),
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      const SizedBox(height: 16),
      TextField(
          decoration: InputDecoration(
              border: const OutlineInputBorder(),
              label: ConstrainedText(_t('Message', '消息'), maxLines: 1)),
          onChanged: (value) => _message = value.trim()),
      const SizedBox(height: 16),
      choices(
          _t('Feedback', '反馈'),
          {
            FeedbackKind.success: _t('Success', '成功'),
            FeedbackKind.error: _t('Failure', '失败'),
            FeedbackKind.warning: _t('Warning', '警告'),
            FeedbackKind.info: _t('Custom icon', '自定义图标'),
          },
          _kind,
          (value) => _kind = value),
      choices(
          _t('Text actions', '文字操作'),
          {
            0: _t('No actions', '无操作'),
            1: _t('One action', '一个操作'),
            2: _t('Two actions', '两个操作')
          },
          _actions,
          (value) => _actions = value),
      choices(
          _t('Delivery', '发送方式'),
          {1: _t('Single', '单条'), 3: _t('Burst of 3', '连续三条')},
          _count,
          (value) => _count = value),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
            key: const ValueKey('show-feedback'),
            onPressed: _show,
            icon: const Icon(Icons.play_arrow),
            label: Text(_t('Show feedback', '显示反馈'))),
        OutlinedButton.icon(
            key: const ValueKey('show-notification-overlay'),
            onPressed: _receive,
            icon: const Icon(Icons.notifications_outlined),
            label: Text(_t('Send receipt', '发送回执'))),
      ]),
      const SizedBox(height: 16),
      Text(_t('Active tasks · ${tasks.length}', '运行中的任务 · ${tasks.length}'),
          style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      OutlinedButton.icon(
          key: const ValueKey('handoff-progress'),
          onPressed: _handoff,
          icon: const Icon(Icons.swap_horiz),
          label: Text(tasks.isEmpty
              ? _t('Restore two tasks', '恢复两个任务')
              : _t('Finish next task', '完成下一个任务'))),
      if (_result != null)
        Text(_result!, key: const ValueKey('preview-action-result')),
      const Divider(height: 32),
      Wrap(spacing: 8, children: [
        FilterChip(
            label: ConstrainedText(_t('Dark preview', '深色预览'), maxLines: 1),
            selected: _dark,
            onSelected: (value) => setState(() => _dark = value)),
        FilterChip(
            label: ConstrainedText(_t('Narrow preview', '窄屏预览'), maxLines: 1),
            selected: _narrow,
            onSelected: (value) => setState(() => _narrow = value)),
        FilterChip(
            label: ConstrainedText(_t('Large text', '大号字体'), maxLines: 1),
            selected: _large,
            onSelected: (value) => setState(() => _large = value)),
      ]),
    ]);
  }
}
