import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../providers/notification_provider.dart';
import '../providers/update_provider.dart';
import '../services/notification_service.dart';
import '../utils/app_version.dart';

import 'constrained_text.dart';

/// A shared update dialog used by both the settings page and the
/// application startup flow.
///
/// Shows update version info, release notes, and action buttons.
///
/// Downloading and installer actions remain explicit and cancellable.
class UpdateDialog extends ConsumerStatefulWidget {
  const UpdateDialog({super.key});

  @override
  ConsumerState<UpdateDialog> createState() => _UpdateDialogState();
}

/// Shares one modal lease across startup and Settings entry points.
class UpdateDialogPresentation {
  static bool _isOpen = false;
  static Route<void>? _activeRoute;
  static int _nextLease = 0;
  static int? _activeLease;

  /// Prepares one shared dialog entry and retains a validated staged package
  /// while its matching ready event remains the durable startup reference.
  static Future<void> prepareForShow(WidgetRef ref) async {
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
      final currentAttempt = ref.read(updateProvider).updateAttemptId;
      if (attemptId.isEmpty ||
          version.isEmpty ||
          (currentAttempt != null && currentAttempt != attemptId)) {
        continue;
      }
      restoredReadyPackage = await notifier.restoreCompletedUpdateAttempt(
        attemptId: attemptId,
        version: version,
      );
      if (restoredReadyPackage) break;
    }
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
            '[UpdateDialog] Could not clear update notification: $error');
      }
    }
  }

  static Future<bool> show(
    BuildContext context, {
    Future<void> Function()? beforeShow,
  }) async {
    if (_isOpen && _activeRoute != null && !_activeRoute!.isActive) {
      _isOpen = false;
      _activeRoute = null;
      _activeLease = null;
    }
    if (_isOpen || !context.mounted) return false;
    final lease = ++_nextLease;
    _activeLease = lease;
    _isOpen = true;
    try {
      await beforeShow?.call();
      if (!context.mounted) return false;
      final navigator = Navigator.of(context, rootNavigator: true);
      final route = DialogRoute<void>(
        context: context,
        builder: (_) => const UpdateDialog(),
        barrierDismissible: true,
        barrierLabel:
            MaterialLocalizations.of(context).modalBarrierDismissLabel,
        themes: InheritedTheme.capture(from: context, to: navigator.context),
      );
      _activeRoute = route;
      await navigator.push<void>(route);
      return true;
    } finally {
      if (_activeLease == lease) {
        _isOpen = false;
        _activeRoute = null;
        _activeLease = null;
      }
    }
  }
}

class _UpdateDialogState extends ConsumerState<UpdateDialog> {
  final ScrollController _releaseNotesController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(updateProvider.notifier).bringDownloadToForeground();
      }
    });
  }

  /// Whether the download URL points to a GitHub release page (not a direct asset).
  /// When true, the "立即更新" button is replaced with "前往浏览器下载".
  bool get _isHtmlUrlFallback {
    final url = ref.read(updateProvider).downloadUrl;
    if (url == null) return false;
    return url.contains('/releases/tag/');
  }

  @override
  void dispose() {
    _releaseNotesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(updateProvider);
    final cs = Theme.of(context).colorScheme;
    final strings = AppLocalizations.of(context)!;
    final ready = state.downloadComplete &&
        state.downloadError == null &&
        !state.isInstalling;
    final headerTitle = state.isInstalling
        ? strings.updateInstalling
        : state.isVerifying
            ? strings.updateVerifying
            : state.isDownloading
                ? strings.updateDownloading
                : state.downloadError != null
                    ? strings.appUpdateFailedTitle
                    : ready
                        ? strings.appUpdateReadyTitle
                        : strings.updateDialogTitle;
    final headerIcon = state.isInstalling
        ? Icons.system_update_alt
        : state.isVerifying
            ? Icons.fact_check
            : state.downloadError != null
                ? Icons.error_outline
                : ready
                    ? Icons.check
                    : state.isDownloading
                        ? Icons.downloading
                        : Icons.system_update_alt;
    final availableWidth = MediaQuery.sizeOf(context).width - 48;
    final dialogWidth = math.min(520.0, availableWidth.clamp(0.0, 520.0));

    // Prevent dialog dismissal during download or install.
    // The user must not accidentally dismiss the dialog while
    // a critical operation is in progress.
    final canPop = (!state.isDownloading || state.downloadInBackground) &&
        !state.isInstalling;

    return PopScope(
      canPop: canPop,
      child: Center(
        child: SizedBox(
          width: dialogWidth,
          child: AlertDialog(
            insetPadding: const EdgeInsets.symmetric(vertical: 24),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
            titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
            actionsAlignment: MainAxisAlignment.center,
            title: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: state.downloadError != null
                        ? cs.errorContainer
                        : cs.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    headerIcon,
                    color: state.downloadError != null
                        ? cs.onErrorContainer
                        : cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  headerTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ],
            ),
            contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'v${appVersion.replaceFirst(RegExp(r'^v'), '')} → '
                    'v${(state.latestVersion ?? '').replaceFirst(RegExp(r'^v'), '')}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: state.downloadError != null
                              ? cs.error
                              : cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  if (!state.isDownloading &&
                      !state.downloadComplete &&
                      state.downloadError == null &&
                      state.releaseNotes != null &&
                      state.releaseNotes!.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.24,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Scrollbar(
                            controller: _releaseNotesController,
                            thumbVisibility: true,
                            child: SingleChildScrollView(
                              controller: _releaseNotesController,
                              child: _buildReleaseNotes(
                                state.releaseNotes!,
                                Theme.of(context),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  // Installing state while the explicit installer action runs.
                  if (state.isInstalling) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cs.tertiaryContainer.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(8),
                        border:
                            Border.all(color: cs.tertiaryContainer, width: 0.5),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                cs.onTertiaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: ConstrainedText(
                              strings.updateInstalling,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: cs.onTertiaryContainer,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (state.isDownloading) ...[
                    const SizedBox(height: 16),
                    _buildDownloadProgress(state),
                  ],
                  // Download error section
                  if (state.downloadError != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.error_outline, color: cs.error, size: 18),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            _localizedDownloadError(
                              state.downloadError!,
                              AppLocalizations.of(context)!,
                            ),
                            style: TextStyle(color: cs.error),
                          ),
                        ),
                      ],
                    ),
                  ],
                  // Download complete state stays actionable until the user closes it.
                  if (state.downloadComplete && !state.isInstalling) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.check_circle, color: cs.primary, size: 18),
                        const SizedBox(width: 4),
                        Flexible(
                          child: ConstrainedText(
                            strings.updateDownloadComplete,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: cs.primary),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actions: _buildActions(state),
          ),
        ),
      ),
    );
  }

  Widget _buildReleaseNotes(String markdown, ThemeData theme) {
    final children = <Widget>[];
    for (final sourceLine in markdown.split('\n')) {
      final line = sourceLine.trimRight();
      if (line.trim().isEmpty) {
        children.add(const SizedBox(height: 6));
        continue;
      }
      final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line.trim());
      final bullet = RegExp(r'^\s*[-*+]\s+(.*)$').firstMatch(line);
      if (heading != null) {
        children.add(Text(
          heading.group(1)!,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ));
      } else if (bullet != null) {
        children.add(Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('•  '),
              Expanded(child: Text(bullet.group(1)!)),
            ],
          ),
        ));
      } else {
        children.add(Text(line));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  List<Widget> _buildActions(UpdateState state) {
    final strings = AppLocalizations.of(context)!;
    final notifier = ref.read(updateProvider.notifier);

    // During download, keep cancellation and background actions fixed below progress.
    if (state.isDownloading) {
      return [
        _actionColumn(
          primary: FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () {
              notifier.downloadInBackground();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted) Navigator.of(context).pop();
              });
            },
            child: ConstrainedText(strings.updateDownloadInBackground,
                maxLines: 1),
          ),
          secondary: TextButton(
            onPressed: notifier.cancelDownload,
            child: ConstrainedText(strings.updateCancelDownload, maxLines: 1),
          ),
        ),
      ];
    }

    // Keep the action area stable while an explicit installer opens.
    if (state.isInstalling) {
      return [];
    }

    // A completed package remains available for an explicit open action.
    if (state.downloadComplete) {
      if (state.downloadError != null) {
        return [
          _actionColumn(
            primary: FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: notifier.retryInstall,
              child: ConstrainedText(strings.updateManualInstall, maxLines: 1),
            ),
            secondary: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: ConstrainedText(strings.updateRemindLater, maxLines: 1),
            ),
          ),
        ];
      }
      // No error — show close and reopen buttons.
      // The "打开安装包" button allows the user to manually re-open the
      // installer if they accidentally closed it without installing.
      return [
        _actionColumn(
          primary: FilledButton(
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: notifier.retryInstall,
            child: ConstrainedText(strings.updateOpenInstaller, maxLines: 1),
          ),
          secondary: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: ConstrainedText(strings.updateRemindLater, maxLines: 1),
          ),
        ),
      ];
    }

    // A release-page fallback cannot be retried as a direct package download.
    if (state.downloadError != null) {
      final isNonRecoverable = _isHtmlUrlFallback;
      return [
        if (isNonRecoverable)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: ConstrainedText(strings.updateClose, maxLines: 1),
          )
        else
          _actionColumn(
            primary: FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48)),
              onPressed: () async {
                final attemptId = state.updateAttemptId;
                final version = state.latestVersion;
                if (state.downloadUrl != null) {
                  await notifier.downloadUpdate();
                  return;
                }
                if (attemptId == null || version == null) return;
                final canRetry = await notifier.retryFailedUpdate(
                  attemptId: attemptId,
                  version: version,
                );
                if (!canRetry && context.mounted) {
                  Navigator.of(context).pop();
                }
              },
              child: ConstrainedText(strings.updateRetryDownload, maxLines: 1),
            ),
            secondary: TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: ConstrainedText(strings.updateClose, maxLines: 1),
            ),
          ),
      ];
    }

    // Initial state: check if the download URL is a release page (html fallback)
    if (_isHtmlUrlFallback) {
      return _buildInitialActions(
        state,
        primaryAction: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: () => _openInBrowser(state.downloadUrl!),
          child: ConstrainedText(
            strings.updateOpenBrowser,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }

    // Initial state with direct download URL: show all action buttons
    return _buildInitialActions(
      state,
      primaryAction: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: () => notifier.downloadUpdate(),
        icon: const Icon(Icons.download),
        label: ConstrainedText(strings.updateNow, maxLines: 1),
      ),
    );
  }

  List<Widget> _buildInitialActions(
    UpdateState state, {
    required Widget primaryAction,
  }) {
    final strings = AppLocalizations.of(context)!;
    final notifier = ref.read(updateProvider.notifier);
    final skipAction = TextButton(
      onPressed: () {
        if (state.latestVersion != null) {
          notifier.skipVersion(state.latestVersion!);
        }
        Navigator.of(context).pop();
      },
      child: ConstrainedText(
        strings.updateSkipVersion,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final remindAction = TextButton(
      onPressed: () => Navigator.of(context).pop(),
      child: ConstrainedText(
        strings.updateRemindLater,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return [
      _actionColumn(
        primary: primaryAction,
        secondary: Wrap(
          alignment: WrapAlignment.spaceBetween,
          runAlignment: WrapAlignment.center,
          spacing: 4,
          children: [skipAction, remindAction],
        ),
      ),
    ];
  }

  Widget _actionColumn({required Widget primary, required Widget secondary}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: double.infinity, child: primary),
          const SizedBox(height: 4),
          Align(alignment: Alignment.center, child: secondary),
        ],
      );

  /// Builds the download progress card shown in the actions area.
  Widget _buildDownloadProgress(UpdateState state) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.primaryContainer, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: state.downloadTotalBytes == null
                  ? null
                  : state.downloadProgress,
              minHeight: 10,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(cs.primary),
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.center,
            child: Text(
              state.isVerifying
                  ? AppLocalizations.of(context)!.updateVerifying
                  : switch (state.downloadTotalBytes) {
                      final int total when total > 0 =>
                        '${_formatBytes(state.downloadReceivedBytes)} / ${_formatBytes(total)}  ·  ${(state.downloadProgress * 100).toInt()}%',
                      _ => _formatBytes(state.downloadReceivedBytes),
                    },
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _localizedDownloadError(String error, AppLocalizations strings) {
    if (error == '下载地址不可用') return strings.updateDownloadUrlUnavailable;
    if (error.startsWith('当前平台暂无直接下载链接')) {
      return strings.updateNoDirectDownloadLink;
    }

    final httpStatus = RegExp(r'^下载失败: HTTP (\d+)$').firstMatch(error);
    if (httpStatus != null) {
      return strings.updateDownloadHttpFailed(httpStatus.group(1)!);
    }
    if (error.startsWith('自动安装失败: ')) {
      return strings.updateAutomaticInstallFailed(
        error.substring('自动安装失败: '.length),
      );
    }
    if (error.startsWith('下载失败: ')) {
      return strings.updateDownloadFailed(error.substring('下载失败: '.length));
    }
    if (error.startsWith('无法打开文件，请手动安装: ')) {
      return strings.updateManualInstallFileError(
        error.substring('无法打开文件，请手动安装: '.length),
      );
    }
    if (error == '安装失败，请手动打开 APK 安装') {
      return strings.updateApkInstallFailedNoDetails;
    }
    if (error.startsWith('安装失败，请手动打开 APK 安装: ')) {
      return strings.updateApkInstallFailed(
        error.substring('安装失败，请手动打开 APK 安装: '.length),
      );
    }
    if (error.startsWith('安装失败: ')) {
      return strings.updateInstallFailed(error.substring('安装失败: '.length));
    }
    if (error.startsWith('更新失败: ')) {
      return strings.updateFailed(error.substring('更新失败: '.length));
    }
    return error;
  }

  Future<void> _openInBrowser(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
