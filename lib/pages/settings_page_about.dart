part of 'settings_page.dart';

extension _SettingsPageAboutExt on _SettingsPageState {
  // ================================================================
  // 关于
  // ================================================================

  Widget _buildAboutSection() {
    final updateState = ref.watch(updateProvider);
    final theme = Theme.of(context);
    return Column(
      children: [
        _buildAboutHeader(theme),
        const SizedBox(height: 16),
        _buildAboutMenu(theme, updateState),
      ],
    );
  }

  Widget _buildAboutHeader(ThemeData theme) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final desiredDimension = 174 * scale;
    final availableDimension = MediaQuery.sizeOf(context).width - 32;
    final dimension = desiredDimension < availableDimension
        ? desiredDimension
        : availableDimension;
    return Center(
      child: SizedBox.square(
        dimension: dimension,
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('settings-about-version-card'),
            onTap: _showVersionInfoDialog,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.auto_awesome,
                    size: 42,
                    semanticLabel:
                        AppLocalizations.of(context)!.aboutVersionInfo,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Stroom',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    appVersion,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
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

  Widget _buildAboutMenu(ThemeData theme, UpdateState updateState) {
    final strings = AppLocalizations.of(context)!;
    final cs = theme.colorScheme;
    return Column(
      children: [
        if (!kIsWeb) ...[
          _buildSettingsCard([
            _buildListTile(
              leading: updateState.isChecking
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.system_update_alt, color: cs.primary),
              title: strings.aboutCheckUpdates,
              subtitle: _updateStatusLabel(updateState),
              trailing: updateState.updateAvailable &&
                      !updateState.isDownloading &&
                      !updateState.downloadComplete &&
                      updateState.downloadError == null
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              'v${updateState.latestVersion}',
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: strings.actionRetry,
                          visualDensity: VisualDensity.compact,
                          onPressed: _checkForUpdate,
                          icon: const Icon(Icons.refresh, size: 19),
                        ),
                        const Icon(Icons.chevron_right, size: 20),
                      ],
                    )
                  : const Icon(Icons.chevron_right),
              onTap: updateState.isDownloading
                  ? _showUpdateDialog
                  : updateState.isChecking
                      ? () {}
                      : updateState.updateAvailable ||
                              updateState.downloadComplete ||
                              updateState.downloadError != null
                          ? _showUpdateDialog
                          : _checkForUpdate,
            ),
            if (updateState.isDownloading)
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
                child: LinearProgressIndicator(
                  value: updateState.downloadTotalBytes == null
                      ? null
                      : updateState.downloadProgress,
                  minHeight: 3,
                ),
              ),
            if (updateState.downloadError != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: updateState.downloadError != null
                      ? _showUpdateDialog
                      : _checkForUpdate,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(strings.actionRetry),
                ),
              ),
            _buildListTile(
              leading: Icon(
                Icons.science,
                color:
                    updateState.acceptPreRelease ? Colors.orange : Colors.grey,
              ),
              title: AppLocalizations.of(context)!.aboutPreviewUpdates,
              subtitle:
                  AppLocalizations.of(context)!.aboutPreviewUpdatesDescription,
              trailing: Switch(
                value: updateState.acceptPreRelease,
                onChanged: (value) async {
                  await ref
                      .read(updateProvider.notifier)
                      .setAcceptPreRelease(value);
                  final updateState = ref.read(updateProvider);
                  if (mounted &&
                      !updateState.isDownloading &&
                      !updateState.isVerifying &&
                      !updateState.downloadComplete &&
                      updateState.downloadError == null &&
                      !updateState.isInstalling) {
                    await _checkForUpdate();
                  }
                },
                activeThumbColor: Colors.orange,
              ),
              onTap: () {},
            ),
          ]),
          const SizedBox(height: 12),
        ],
        _buildSettingsCard([
          _buildListTile(
            leading: const Icon(Icons.link, color: Colors.blueGrey),
            title: AppLocalizations.of(context)!.aboutProjectHome,
            subtitle: 'https://github.com/JohnXu22786/Stroom',
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _openUrl('https://github.com/JohnXu22786/Stroom'),
          ),
          _buildListTile(
            leading: const Icon(Icons.bug_report, color: Colors.deepOrange),
            title: AppLocalizations.of(context)!.aboutFeedback,
            subtitle: 'GitHub Issues',
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () =>
                _openUrl('https://github.com/JohnXu22786/Stroom/issues'),
          ),
          _buildListTile(
            leading: const Icon(Icons.privacy_tip, color: Colors.indigo),
            title: AppLocalizations.of(context)!.aboutPrivacyPolicy,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showPrivacyDialog(),
          ),
          _buildListTile(
            leading: const Icon(Icons.description, color: Colors.brown),
            title: AppLocalizations.of(context)!.aboutOpenSourceAgreement,
            subtitle: 'GNU Affero General Public License v3.0',
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () => _openUrl(
              'https://github.com/JohnXu22786/Stroom/blob/main/LICENSE',
            ),
          ),
          _buildListTile(
            leading: const Icon(Icons.code, color: Colors.teal),
            title: AppLocalizations.of(context)!.aboutOpenSourceLicenses,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showLicenseDialog(),
          ),
        ]),
      ],
    );
  }

  String _updateStatusLabel(UpdateState state) {
    final strings = AppLocalizations.of(context)!;
    if (state.isChecking) return strings.aboutCheckingUpdates;
    if (state.isDownloading) return _downloadProgressLabel(state);
    if (state.downloadComplete) return strings.updateDownloadComplete;
    if (state.downloadError != null) return state.downloadError!;
    if (state.error != null) return strings.aboutUpdateCheckFailed;
    if (state.updateAvailable && state.latestVersion != null) {
      return '$appVersion → ${state.latestVersion}';
    }
    return appVersion;
  }

  int _downloadPercent(double progress) => (progress * 100).toInt();

  String _downloadProgressLabel(UpdateState state) {
    final strings = AppLocalizations.of(context)!;
    final received = _formatBytes(state.downloadReceivedBytes);
    final total = state.downloadTotalBytes;
    if (total == null || total <= 0) {
      return '${strings.updateDownloading} $received';
    }
    return '${strings.updateDownloading} $received / ${_formatBytes(total)} (${_downloadPercent(state.downloadProgress)}%)';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  Future<void> _checkForUpdate() async {
    _updateCheckFeedback?.dismiss();
    final strings = AppLocalizations.of(context)!;
    final feedback = StroomFeedback.show(
      context,
      content: ConstrainedText(
        strings.aboutCheckingUpdates,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      kind: IslandFeedbackKind.progress,
      // The check dismisses this progress indicator when it completes or the
      // Settings route is disposed.
      duration: const Duration(minutes: 1),
    );
    await _runUpdateCheck(feedback, showProgress: false);
  }

  Future<void> _runUpdateCheck(
    IslandFeedbackHandle feedback, {
    bool showProgress = true,
  }) async {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      feedback.dismiss();
      return;
    }
    _updateCheckFeedback = feedback;
    if (showProgress) {
      feedback.update(
        content: ConstrainedText(
          AppLocalizations.of(context)!.aboutCheckingUpdates,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        kind: IslandFeedbackKind.progress,
        duration: const Duration(minutes: 1),
      );
    }
    final notifier = ref.read(updateProvider.notifier);
    final beforeCheck = ref.read(updateProvider);
    if (beforeCheck.isDownloading ||
        beforeCheck.isVerifying ||
        beforeCheck.downloadComplete ||
        beforeCheck.isInstalling) {
      feedback.dismiss();
      if (identical(_updateCheckFeedback, feedback)) {
        _updateCheckFeedback = null;
      }
      _showUpdateDialog();
      return;
    }
    await notifier.checkForUpdate();
    if (!identical(_updateCheckFeedback, feedback)) return;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      feedback.dismiss();
      _updateCheckFeedback = null;
      return;
    }
    final state = ref.read(updateProvider);
    if (state.isDownloading ||
        state.isVerifying ||
        state.downloadComplete ||
        state.isInstalling) {
      feedback.dismiss();
      if (identical(_updateCheckFeedback, feedback)) {
        _updateCheckFeedback = null;
      }
      _showUpdateDialog();
      return;
    }

    if (state.error == null) _updateCheckFeedback = null;

    if (state.error != null) {
      feedback.updateText(
        _localizedUpdateError(state.error!),
        kind: IslandFeedbackKind.error,
        actionLabel: AppLocalizations.of(context)!.actionRetry,
        onAction: () => _runUpdateCheck(feedback),
      );
    } else if (state.updateAvailable) {
      feedback.dismiss();
      _showUpdateDialog();
    } else {
      feedback.updateText(
        AppLocalizations.of(context)!.aboutUpToDate,
        kind: IslandFeedbackKind.success,
      );
    }
  }

  String _localizedUpdateError(String error) {
    final strings = AppLocalizations.of(context)!;
    const networkPrefix = '网络错误: ';
    if (error.startsWith(networkPrefix)) {
      return strings.aboutUpdateCheckFailed;
    }

    final httpStatus = RegExp(r'^检查更新失败: HTTP (\d+)$').firstMatch(error);
    if (httpStatus != null) {
      return strings.aboutUpdateHttpError(httpStatus.group(1)!);
    }

    if (error == '检查更新失败: 服务器返回了无法识别的数据') {
      return strings.aboutUpdateInvalidResponse;
    }

    return strings.aboutUpdateCheckFailed;
  }

  void _showVersionInfoDialog() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => const VersionInfoDialog(),
    );
  }

  Future<void> _showUpdateDialog() async {
    if (!mounted) return;
    await UpdateDialogPresentation.show(
      context,
      beforeShow: () => UpdateDialogPresentation.prepareForShow(ref),
    );
  }

  void _showLicenseDialog() {
    showLicensePage(
      context: context,
      applicationName: 'Stroom',
      applicationVersion: appVersion,
      applicationLegalese: '© 2023 Stroom Team',
    );
  }

  void _showPrivacyDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(
                Icons.privacy_tip,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: ConstrainedText(
                  AppLocalizations.of(context)!.aboutPrivacyPolicy,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Text(AppLocalizations.of(context)!.aboutPrivacyContent),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: ConstrainedText(
                AppLocalizations.of(context)!.aboutClose,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openUrl(String urlString) async {
    final uri = Uri.tryParse(urlString);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}
