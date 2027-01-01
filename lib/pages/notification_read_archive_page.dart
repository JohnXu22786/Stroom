import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../l10n/app_localizations.dart';
import '../providers/notification_provider.dart';
import '../services/notification_service.dart';
import '../widgets/island_feedback.dart';

class NotificationReadArchivePage extends ConsumerStatefulWidget {
  const NotificationReadArchivePage({super.key});

  @override
  ConsumerState<NotificationReadArchivePage> createState() =>
      _NotificationReadArchivePageState();
}

class _NotificationReadArchivePageState
    extends ConsumerState<NotificationReadArchivePage> {
  AppLocalizations get _strings => AppLocalizations.of(context)!;

  @override
  void initState() {
    super.initState();
    ref.read(notificationReadArchiveProvider.notifier).load();
  }

  Future<void> _clearArchive() async {
    final archive = ref.read(notificationReadArchiveProvider.notifier);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_strings.notificationReadArchiveClearTitle),
        content: Text(_strings.notificationReadArchiveClearMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(_strings.notificationReadArchiveCancel),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_strings.notificationReadArchiveClear),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    final feedback = StroomFeedback.capture(context);
    try {
      final recoveredPendingTransaction = await archive.clear();
      if (mounted && recoveredPendingTransaction) {
        await ref.read(notificationInboxProvider.notifier).load();
      }
    } catch (_) {
      feedback.showText(
        _strings.notificationReadArchiveClearFailed,
        kind: IslandFeedbackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final records = ref.watch(notificationReadArchiveProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_strings.notificationReadArchiveTitle),
        actions: [
          IconButton(
            key: const ValueKey('notification-read-archive-clear'),
            tooltip: _strings.notificationReadArchiveClear,
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: records.isEmpty ? null : _clearArchive,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: records.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _strings.notificationReadArchiveEmpty,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: records.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) =>
                  _buildRecord(context, records[index], theme),
            ),
    );
  }

  Widget _buildRecord(
    BuildContext context,
    NotificationReadRecord record,
    ThemeData theme,
  ) {
    final source = switch (record.source) {
      NotificationSource.backgroundTask => _strings.notificationReadArchiveTask,
      NotificationSource.synthesis => _strings.notificationReadArchiveSynthesis,
      NotificationSource.catCatch => _strings.notificationReadArchiveCatCatch,
      NotificationSource.taskFlow => _strings.notificationReadArchiveTaskFlow,
      NotificationSource.conversation =>
        _strings.notificationReadArchiveConversation,
      NotificationSource.appUpdate => _strings.updateDialogTitle,
      NotificationSource.unknown => _strings.notificationReadArchiveUnknown,
    };
    final outcome = record.succeeded
        ? _strings.notificationReadArchiveSucceeded
        : _strings.notificationReadArchiveFailed;
    final localizations = MaterialLocalizations.of(context);
    final readDate = localizations.formatFullDate(record.readAt);
    final readTime = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(record.readAt),
    );
    return ListTile(
      key: ValueKey('notification-read-archive-${record.identityKey}'),
      minVerticalPadding: 8,
      leading: Icon(
        record.succeeded ? Icons.check_circle_outline : Icons.error_outline,
        color: record.succeeded
            ? theme.colorScheme.primary
            : theme.colorScheme.error,
      ),
      title: Text('$source · $outcome'),
      subtitle: Text('$readDate · $readTime'),
      trailing: IconButton(
        key: ValueKey('notification-read-archive-open-${record.identityKey}'),
        tooltip: _strings.notificationReadArchiveOpen,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        onPressed: () => _openRecord(record),
        icon: const Icon(Icons.open_in_new),
      ),
    );
  }

  Future<void> _openRecord(NotificationReadRecord record) async {
    final feedback = StroomFeedback.capture(context);
    try {
      final opened = await NotificationService().resolveNotificationTarget(
        NotificationTapTarget(
          eventId: record.eventId,
          source: record.source,
          targetId: record.targetId,
        ),
      );
      if (!opened) {
        feedback.showText(
          _strings.notificationReadArchiveOpenUnavailable,
          kind: IslandFeedbackKind.error,
        );
      }
    } catch (_) {
      feedback.showText(
        _strings.notificationReadArchiveOpenUnavailable,
        kind: IslandFeedbackKind.error,
      );
    }
  }
}
