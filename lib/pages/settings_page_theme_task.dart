part of 'settings_page.dart';

extension _SettingsPageThemeTaskExt on _SettingsPageState {
  // ================================================================
  // 主题设置
  // ================================================================

  Widget _buildGeneralSettings() {
    return _buildSettingsCard([
      _buildListTile(
        leading: const Icon(Icons.palette_outlined, color: Colors.deepPurple),
        title: AppLocalizations.of(context)!.settingsThemeDisplay,
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ThemeDisplaySettingsPage()),
          );
        },
      ),
      _buildTemporaryConversationRetentionSettings(),
      _buildNotificationSettings(),
      _buildBackgroundOptimizationSettings(),
    ]);
  }

  // ================================================================
  // 通知设置
  // ================================================================

  Widget _buildNotificationSettings() {
    return _buildListTile(
      leading: Icon(Icons.notifications_active, color: Colors.blue),
      title: AppLocalizations.of(context)!.settingsTaskNotifications,
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NotificationSettingsPage()),
        );
      },
    );
  }

  Widget _buildBackgroundOptimizationSettings() {
    return _buildListTile(
      leading: const Icon(Icons.speed, color: Colors.teal),
      title: AppLocalizations.of(context)!.settingsBackgroundOptimization,
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const BackgroundOptimizationPage()),
        );
      },
    );
  }
}

extension _TemporaryConversationRetentionSettingsExt on _SettingsPageState {
  Widget _buildTemporaryConversationRetentionSettings() {
    final strings = AppLocalizations.of(context)!;
    final duration = ref.watch(temporaryConversationDurationProvider);
    final selectionLabel = _temporaryConversationDurationLabel(
      strings,
      duration.inMinutes,
    );
    final selection = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedText(
          selectionLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const Icon(Icons.chevron_right),
      ],
    );
    final compactSelection = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ConstrainedText(
          selectionLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const Icon(Icons.chevron_right),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stackSelection =
            constraints.maxWidth < 400 ||
            MediaQuery.textScalerOf(context).scale(14) >= 20;
        return InkWell(
          onTap: _showTemporaryConversationDurationPicker,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(
                  width: 56,
                  child: Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(Icons.timer_outlined, color: Colors.deepOrange),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedText(
                        strings.temporaryConversationRetention,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(strings.temporaryConversationRetentionDescription),
                      if (stackSelection)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: compactSelection,
                          ),
                        ),
                    ],
                  ),
                ),
                if (!stackSelection) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: selection,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showTemporaryConversationDurationPicker() async {
    final strings = AppLocalizations.of(context)!;
    final notifier = ref.read(temporaryConversationDurationProvider.notifier);
    final selected = ref.read(temporaryConversationDurationProvider);
    await showDialog<void>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(strings.temporaryConversationRetentionPickerTitle),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(
              strings.temporaryConversationRetentionResumeDescription,
            ),
          ),
          RadioGroup<int>(
            groupValue: selected.inMinutes,
            onChanged: (value) {
              if (value != null) {
                notifier.setDuration(Duration(minutes: value));
                Navigator.pop(context);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final minutes in kTemporaryConversationDurationOptions)
                  RadioListTile<int>(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                    title: Text(
                      _temporaryConversationDurationLabel(strings, minutes),
                    ),
                    value: minutes,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _temporaryConversationDurationLabel(
    AppLocalizations strings,
    int minutes,
  ) {
    return switch (minutes) {
      5 => strings.temporaryConversationDuration5Minutes,
      15 => strings.temporaryConversationDuration15Minutes,
      30 => strings.temporaryConversationDuration30Minutes,
      60 => strings.temporaryConversationDuration1Hour,
      1440 => strings.temporaryConversationDuration24Hours,
      _ => strings.temporaryConversationDuration1Hour,
    };
  }
}
