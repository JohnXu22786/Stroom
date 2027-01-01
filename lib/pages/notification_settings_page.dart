import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/material.dart';

import '../widgets/island_feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../l10n/app_localizations.dart';
import '../providers/notification_provider.dart';
import '../services/notification_service.dart';

import '../widgets/constrained_text.dart';

/// A page that detects current system environment, checks notification
/// permission status, and provides a switch to enable/disable task completion
/// notifications. The switch is only enabled when the system permission is
/// granted or provisionally granted.
class NotificationSettingsPage extends ConsumerStatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  ConsumerState<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState
    extends ConsumerState<NotificationSettingsPage> {
  AppLocalizations get _strings => AppLocalizations.of(context)!;

  // ── Detection results ────────────────────────────────────────────────
  String _platformName = '';
  IconData _platformIcon = Icons.devices;
  Color _platformColor = Colors.grey;
  String _platformVersion = '';
  bool _isCheckingPermission = true;
  PermissionStatus _permissionStatus = PermissionStatus.denied;
  bool _notificationsEnabled = false;
  bool _inAppNotificationsEnabled = false;
  int _notificationSettingRevision = 0;
  int _inAppRevision = 0;

  @override
  void initState() {
    super.initState();
    _detectPlatform();
    _loadSettings();
    ref.read(notificationReadArchiveProvider.notifier).load();
  }

  // ── Platform Detection ───────────────────────────────────────────────

  void _detectPlatform() {
    if (kIsWeb) {
      _platformName = 'Web';
      _platformIcon = Icons.web;
      _platformColor = Colors.blue;
      _platformVersion = '';
      return;
    }

    final platform = defaultTargetPlatform;
    switch (platform) {
      case TargetPlatform.android:
        _platformName = 'Android';
        _platformIcon = Icons.android;
        _platformColor = Colors.green;
        break;
      case TargetPlatform.iOS:
        _platformName = 'iOS';
        _platformIcon = Icons.phone_iphone;
        _platformColor = Colors.grey;
        break;
      case TargetPlatform.windows:
        _platformName = 'Windows';
        _platformIcon = Icons.desktop_windows;
        _platformColor = Colors.blue;
        break;
      case TargetPlatform.macOS:
        _platformName = 'macOS';
        _platformIcon = Icons.desktop_mac;
        _platformColor = Colors.blueGrey;
        break;
      case TargetPlatform.linux:
        _platformName = 'Linux';
        _platformIcon = Icons.terminal;
        _platformColor = Colors.orange;
        break;
      case TargetPlatform.fuchsia:
        _platformName = 'Fuchsia';
        _platformIcon = Icons.devices;
        _platformColor = Colors.purple;
        break;
    }

    // Try to get OS version from dart:io Platform
    try {
      _platformVersion =
          '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
    } catch (_) {
      _platformVersion = _platformName;
    }
  }

  // ── Permission Check ─────────────────────────────────────────────────

  Future<void> _loadSettings() async {
    final revision = _notificationSettingRevision;
    final appRevision = _inAppRevision;
    await _checkPermission();
    final enabled = await NotificationService().isEnabled;
    final inAppEnabled = await NotificationService().isInAppEnabled;
    if (mounted && appRevision == _inAppRevision) {
      setState(() => _inAppNotificationsEnabled = inAppEnabled);
    }
    if (mounted && revision == _notificationSettingRevision) {
      setState(() {
        _notificationsEnabled = enabled;
      });
    }
  }

  Future<void> _reloadSettingsAfterFailedSave(int revision) async {
    if (!mounted || revision != _notificationSettingRevision) return;
    try {
      await _loadSettings();
    } catch (_) {
      // Keep the save error as the visible failure if the preference read fails.
    }
  }

  Future<void> _checkPermission() async {
    if (!mounted) return;

    if (kIsWeb) {
      setState(() {
        _permissionStatus = PermissionStatus.denied;
        _isCheckingPermission = false;
      });
      return;
    }

    setState(() {
      _isCheckingPermission = true;
    });

    try {
      final status = await Permission.notification.status;
      if (mounted) {
        setState(() {
          _permissionStatus = status;
          _isCheckingPermission = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _permissionStatus = PermissionStatus.denied;
          _isCheckingPermission = false;
        });
      }
    }
  }

  Future<void> _requestPermission() async {
    final revision = ++_notificationSettingRevision;
    final service = NotificationService();
    final granted = await service.requestPermission(
      usageReason: _strings.notificationSettingsUsageReason,
    );
    if (!mounted) return;
    await _checkPermission();
    if (!mounted) return;

    try {
      await ref.read(notificationSettingsProvider.notifier).setEnabled(granted);
    } catch (_) {
      await _reloadSettingsAfterFailedSave(revision);
      _showNotificationSaveError();
      return;
    }
    if (!mounted || revision != _notificationSettingRevision) return;
    setState(() {
      _notificationsEnabled = granted;
    });
  }

  void _showNotificationSaveError() {
    if (!mounted) return;
    final isChinese = Localizations.localeOf(context).languageCode == 'zh';
    IslandFeedback.show(
      context,
      content: Text(
        isChinese
            ? '通知设置保存失败，请重试。'
            : 'Could not save notification settings. Please try again.',
      ),
      kind: IslandFeedbackKind.error,
    );
  }

  Future<void> _openSystemSettings() async {
    await openAppSettings();
  }

  // ── Is the switch allowed? ───────────────────────────────────────────

  bool get _canToggle {
    // Only allow toggling when permission is granted and we're not on web
    if (kIsWeb) return false;
    return _permissionStatus.isGranted || _permissionStatus.isProvisional;
  }

  // ── Permission status label ──────────────────────────────────────────

  String get _permissionLabel {
    if (kIsWeb) return _strings.notificationSettingsWebUnsupported;
    if (_isCheckingPermission) return _strings.notificationSettingsChecking;
    switch (_permissionStatus) {
      case PermissionStatus.granted:
      case PermissionStatus.limited:
        return _strings.notificationSettingsPermissionGranted;
      case PermissionStatus.denied:
        return _strings.notificationSettingsPermissionDenied;
      case PermissionStatus.restricted:
        return _strings.notificationSettingsPermissionRestricted;
      case PermissionStatus.permanentlyDenied:
        return _strings.notificationSettingsPermissionBlocked;
      case PermissionStatus.provisional:
        return _strings.notificationSettingsPermissionProvisional;
    }
  }

  Color get _permissionColor {
    if (kIsWeb) return Colors.grey;
    if (_isCheckingPermission) return Colors.grey;
    switch (_permissionStatus) {
      case PermissionStatus.granted:
      case PermissionStatus.limited:
      case PermissionStatus.provisional:
        return Colors.green;
      case PermissionStatus.denied:
        return Colors.orange;
      case PermissionStatus.restricted:
      case PermissionStatus.permanentlyDenied:
        return Colors.red;
    }
  }

  IconData get _permissionIcon {
    if (kIsWeb) return Icons.warning_amber_rounded;
    if (_isCheckingPermission) return Icons.hourglass_empty;
    switch (_permissionStatus) {
      case PermissionStatus.granted:
      case PermissionStatus.limited:
      case PermissionStatus.provisional:
        return Icons.check_circle;
      case PermissionStatus.denied:
        return Icons.warning_amber_rounded;
      case PermissionStatus.restricted:
      case PermissionStatus.permanentlyDenied:
        return Icons.cancel;
    }
  }

  String get _permissionGuide {
    if (kIsWeb) return _strings.notificationSettingsWebGuide;
    if (_isCheckingPermission) {
      return _strings.notificationSettingsCheckingPermission;
    }
    switch (_permissionStatus) {
      case PermissionStatus.granted:
      case PermissionStatus.limited:
      case PermissionStatus.provisional:
        return _strings.notificationSettingsPermissionGrantedGuide;
      case PermissionStatus.denied:
        return _strings.notificationSettingsPermissionDeniedGuide;
      case PermissionStatus.restricted:
        return _strings.notificationSettingsPermissionRestrictedGuide;
      case PermissionStatus.permanentlyDenied:
        if (defaultTargetPlatform == TargetPlatform.android) {
          return _strings.notificationSettingsPermissionBlockedAndroid;
        }
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          return _strings.notificationSettingsPermissionBlockedIos;
        }
        return _strings.notificationSettingsPermissionBlockedGuide;
    }
  }

  Widget _buildInAppNotificationToggle(ThemeData theme) {
    return SwitchListTile.adaptive(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      secondary: Icon(
        Icons.notifications_active_outlined,
        color: _inAppNotificationsEnabled
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(_strings.notificationSettingsInAppTitle),
      subtitle: Text(_strings.notificationSettingsInAppDescription),
      value: _inAppNotificationsEnabled,
      onChanged: (value) async {
        final revision = ++_inAppRevision;
        try {
          await ref
              .read(inAppNotificationsEnabledProvider.notifier)
              .setEnabled(value);
          if (!mounted || revision != _inAppRevision) return;
          setState(() => _inAppNotificationsEnabled = value);
        } catch (_) {
          if (!mounted || revision != _inAppRevision) return;
          _showNotificationSaveError();
        }
      },
    );
  }

  // ── Build ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          _strings.notificationSettingsPageTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildSectionHeader(_strings.notificationSettingsEnvironment, theme),
          const SizedBox(height: 8),
          _buildPlatformDetectionCard(theme),
          const SizedBox(height: 24),
          _buildSectionHeader(
            _strings.notificationSettingsPermissionSection,
            theme,
          ),
          const SizedBox(height: 8),
          _buildPermissionStatusCard(theme),
          const SizedBox(height: 24),
          _buildSectionHeader(_strings.notificationSettingsInAppSection, theme),
          const SizedBox(height: 8),
          _buildInAppNotificationCard(theme),
          const SizedBox(height: 24),
          _buildSectionHeader(_strings.notificationReadArchiveTitle, theme),
          const SizedBox(height: 8),
          _buildReadArchiveCard(theme),
          const SizedBox(height: 24),
          _buildSectionHeader(
            _strings.notificationSettingsPlatformGuides,
            theme,
          ),
          const SizedBox(height: 8),
          _buildDescription(_strings.notificationSettingsGuideIntro, theme),
          const SizedBox(height: 12),
          _buildPlatformGuideCard(theme),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _clearReadArchive() async {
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
    if (confirmed == true && mounted) {
      await ref.read(notificationReadArchiveProvider.notifier).clear();
      await ref.read(notificationInboxProvider.notifier).load();
    }
  }

  Widget _buildReadArchiveCard(ThemeData theme) {
    final records = ref.watch(notificationReadArchiveProvider);
    if (records.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _strings.notificationReadArchiveEmpty,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          for (var index = 0; index < records.length; index++) ...[
            if (index > 0) const Divider(height: 1),
            _buildReadArchiveRow(records[index], theme),
          ],
          const Divider(height: 1),
          Padding(
            padding:
                const EdgeInsetsDirectional.only(end: 12, top: 8, bottom: 8),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: _clearReadArchive,
                icon: const Icon(Icons.delete_outline),
                label: Text(_strings.notificationReadArchiveClear),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReadArchiveRow(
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
      leading: Icon(
        record.succeeded ? Icons.check_circle_outline : Icons.error_outline,
        color: record.succeeded
            ? theme.colorScheme.primary
            : theme.colorScheme.error,
      ),
      title: Text('$source · $outcome'),
      subtitle: Text('$readDate · $readTime'),
      trailing: IconButton(
        tooltip: _strings.notificationReadArchiveOpen,
        onPressed: () => _openReadArchiveRecord(record),
        icon: const Icon(Icons.open_in_new),
      ),
    );
  }

  Future<void> _openReadArchiveRecord(NotificationReadRecord record) async {
    final feedback = IslandFeedback.capture(context);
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

  Widget _buildInAppNotificationCard(ThemeData theme) {
    return Card(
      child: Column(
        children: [
          _buildInAppNotificationToggle(theme),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                onPressed: () {
                  ref.read(notificationPreviewProvider.notifier).state = true;
                },
                icon: const Icon(Icons.play_circle_outline, size: 18),
                label: Text(_strings.notificationInboxPreview),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Platform Detection Card ──────────────────────────────────────────

  Widget _buildPlatformDetectionCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: _platformColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(28),
              ),
              alignment: Alignment.center,
              child: Icon(_platformIcon, size: 32, color: _platformColor),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _platformName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    kIsWeb
                        ? _strings.backgroundOptimizationBrowserEnvironment
                        : _platformVersion,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.check_circle, color: _platformColor, size: 28),
          ],
        ),
      ),
    );
  }

  // ── Permission Status Card ───────────────────────────────────────────

  Widget _buildPermissionStatusCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status row
            Row(
              children: [
                _isCheckingPermission
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(_permissionIcon, color: _permissionColor, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _permissionLabel,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: _permissionColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Guide text
            Text(
              _permissionGuide,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            // Notification toggle row
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.3,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Icon(
                    Icons.notifications_active,
                    color: _notificationsEnabled && _canToggle
                        ? Colors.blue
                        : Colors.grey,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _strings.systemNotificationsTitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          _strings.systemNotificationsDescription,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const ValueKey('system-notification-toggle'),
                    value: _notificationsEnabled && _canToggle,
                    activeThumbColor: Colors.blue,
                    onChanged: _canToggle
                        ? (value) async {
                            final revision = ++_notificationSettingRevision;
                            try {
                              await ref
                                  .read(notificationSettingsProvider.notifier)
                                  .setEnabled(value);
                              if (!mounted ||
                                  revision != _notificationSettingRevision) {
                                return;
                              }
                              setState(() {
                                _notificationsEnabled = value;
                              });
                            } catch (_) {
                              await _reloadSettingsAfterFailedSave(revision);
                              _showNotificationSaveError();
                            }
                          }
                        : null,
                  ),
                ],
              ),
            ),
            // Action buttons
            const SizedBox(height: 16),
            Row(
              children: [
                // Retry check button
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isCheckingPermission ? null : _checkPermission,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: ConstrainedText(
                      _strings.notificationSettingsCheckAgain,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                // Go to system settings button (only when permanently denied)
                if (_permissionStatus == PermissionStatus.permanentlyDenied ||
                    _permissionStatus == PermissionStatus.restricted) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _openSystemSettings,
                      icon: const Icon(Icons.settings, size: 18),
                      label: ConstrainedText(
                        _strings.notificationSettingsOpenSystemSettings,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                // Request permission button (only when denied, not permanently)
                if (_permissionStatus == PermissionStatus.denied) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed:
                          _isCheckingPermission ? null : _requestPermission,
                      icon: const Icon(Icons.notifications, size: 18),
                      label: ConstrainedText(
                        _strings.notificationSettingsRequestPermission,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Platform Guide Card ──────────────────────────────────────────────

  Widget _buildPlatformGuideCard(ThemeData theme) {
    final steps = _getGuideSteps();
    if (steps.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _strings.notificationSettingsGuideUnsupported,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        ...List.generate(steps.length, (index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            steps[index].title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            steps[index].description,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              height: 1.5,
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
        }),
      ],
    );
  }

  List<_GuideStep> _getGuideSteps() {
    final platform = _platformName;
    switch (platform) {
      case 'Android':
        return [
          _GuideStep(
            title: _strings.notificationSettingsAndroidEnableTitle,
            description: _strings.notificationSettingsAndroidEnableDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsAndroidDndTitle,
            description: _strings.notificationSettingsAndroidDndDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsAndroidPopupTitle,
            description: _strings.notificationSettingsAndroidPopupDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsReturnTitle,
            description: _strings.notificationSettingsAndroidReturnDescription,
          ),
        ];
      case 'iOS':
        return [
          _GuideStep(
            title: _strings.notificationSettingsAndroidEnableTitle,
            description: _strings.notificationSettingsIosEnableDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsIosFocusTitle,
            description: _strings.notificationSettingsIosFocusDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsReturnTitle,
            description: _strings.notificationSettingsIosReturnDescription,
          ),
        ];
      case 'Windows':
        return [
          _GuideStep(
            title: _strings.notificationSettingsWindowsEnableTitle,
            description: _strings.notificationSettingsWindowsEnableDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsWindowsFocusTitle,
            description: _strings.notificationSettingsWindowsFocusDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsReturnTitle,
            description: _strings.notificationSettingsAndroidReturnDescription,
          ),
        ];
      case 'macOS':
        return [
          _GuideStep(
            title: _strings.notificationSettingsMacEnableTitle,
            description: _strings.notificationSettingsMacEnableDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsIosFocusTitle,
            description: _strings.notificationSettingsMacFocusDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsReturnTitle,
            description: _strings.notificationSettingsAndroidReturnDescription,
          ),
        ];
      case 'Linux':
        return [
          _GuideStep(
            title: _strings.notificationSettingsLinuxDesktopTitle,
            description: _strings.notificationSettingsLinuxDesktopDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsLinuxDaemonTitle,
            description: _strings.notificationSettingsLinuxDaemonDescription,
          ),
          _GuideStep(
            title: _strings.notificationSettingsReturnTitle,
            description: _strings.notificationSettingsAndroidReturnDescription,
          ),
        ];
      default:
        return [];
    }
  }

  // ── Helpers ──────────────────────────────────────────────────────────

  Widget _buildSectionHeader(String title, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildDescription(String text, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),
    );
  }
}

class _GuideStep {
  final String title;
  final String description;

  const _GuideStep({required this.title, required this.description});
}
