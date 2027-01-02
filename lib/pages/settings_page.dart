import 'package:flutter/material.dart';
import 'package:stroom/feedback/stroom_feedback.dart';

import '../widgets/island_feedback.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';

import '../l10n/app_localizations.dart';
import '../models/built_in_assistants.dart';
import '../providers/context_management_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/system_assistant_provider.dart';
import '../providers/temporary_conversation_settings_provider.dart';
import '../providers/provider_config.dart';
import '../providers/provider_config_display_names.dart';
import '../providers/update_provider.dart';
import '../services/builtin_skills.dart';
import '../services/chat_adapter.dart'
    show AvailableModel, availableLlmModels, resolveModelRef;
import '../utils/app_version.dart';
import '../utils/model_order.dart' show applySavedOrder;
import '../widgets/update_dialog.dart';
import '../widgets/version_info_dialog.dart';
import 'provider_config_page.dart';
import 'backup_restore_page.dart';
import 'background_optimization_page.dart';
import 'notification_settings_page.dart';
import 'browser_cookies_page.dart';
import 'log_viewer_page.dart';
import 'theme_display_settings_page.dart';
import 'camera_capture_settings_page.dart';
import 'capabilities_page.dart';

import '../widgets/constrained_text.dart';

part 'settings_page_theme_task.dart';
part 'settings_page_provider_system.dart';
part 'settings_page_context_management.dart';
part 'settings_page_data_sections.dart';
part 'settings_page_about.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsDestination {
  const _SettingsDestination(
    this.id,
    this.title,
    this.group,
    this.icon,
    this.trailing,
    this.builder, {
    this.searchText = '',
  });
  final String id;
  final String title;
  final String group;
  final IconData icon;
  final Widget trailing;
  final Widget Function() builder;
  final String searchText;
  Widget build() => builder();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final ScrollController _scrollController = ScrollController();
  IslandFeedbackHandle? _updateCheckFeedback;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String _selectedDestination = 'appearance';
  String? _mobileDestination;

  @override
  void dispose() {
    _updateCheckFeedback?.dismiss();
    _updateCheckFeedback = null;
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 800;
        final filtered = _settingsDestinations(strings)
            .where(
              (entry) => '${entry.title} ${entry.group} ${entry.searchText}'
                  .toLowerCase()
                  .contains(_query.trim().toLowerCase()),
            )
            .toList();
        if (!wide) {
          if (_mobileDestination != null) {
            final destination = _settingsDestinations(strings)
                .firstWhere((item) => item.id == _mobileDestination);
            // Appearance and capabilities own their Scaffold and are pushed
            // by _openDestination. Only embedded details need this back action.
            return PopScope<Object?>(
              canPop: false,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop) setState(() => _mobileDestination = null);
              },
              child: Scaffold(
                appBar: AppBar(
                  leading: BackButton(
                    onPressed: () => setState(() => _mobileDestination = null),
                  ),
                  title: ConstrainedText(
                    destination.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  centerTitle: true,
                ),
                body: destination.id == 'notifications'
                    ? destination.build()
                    : ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          destination.id == 'assistant'
                              ? _buildAssistantContextSettings()
                              : destination.build(),
                        ],
                      ),
              ),
            );
          }
          return Scaffold(
            appBar: AppBar(
              title: ConstrainedText(
                strings.settingsPageTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              centerTitle: false,
            ),
            body: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              children: [
                _searchField(strings),
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: Text(strings.batchDlgNoMatches)),
                  ),
                for (final group in _settingGroups(strings)) ...[
                  if (filtered.any((item) => item.group == group)) ...[
                    const SizedBox(height: 20),
                    _buildSectionHeader(group),
                    _destinationCard(
                      filtered.where((item) => item.group == group).toList(),
                      onTap: _openDestination,
                    ),
                  ],
                ],
                const SizedBox(height: 32),
              ],
            ),
          );
        }
        final selected = _settingsDestinations(strings)
            .firstWhere((item) => item.id == _selectedDestination);
        return Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: constraints.maxWidth < 1100 ? 280 : 290,
                child: _settingsRail(strings, filtered),
              ),
              VerticalDivider(
                width: 1,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              Expanded(child: _destinationDetail(selected)),
            ],
          ),
        );
      },
    );
  }

  Widget _searchField(AppLocalizations strings) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: TextField(
          key: const Key('settings-search-field'),
          controller: _searchController,
          onChanged: (value) => setState(() => _query = value),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: strings.settingsSearchHint,
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: strings.providerClearSearch,
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
            filled: true,
            fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      );

  List<String> _settingGroups(AppLocalizations s) => [
        s.settingsGroupGeneral,
        s.settingsGroupModelConversation,
        s.settingsGroupDataApp,
      ];

  List<_SettingsDestination> _settingsDestinations(AppLocalizations s) => [
        _SettingsDestination(
          'appearance',
          s.settingsThemeDisplay,
          s.settingsGroupGeneral,
          Icons.palette_outlined,
          const Icon(Icons.chevron_right),
          () => const ThemeDisplaySettingsPage(),
          searchText:
              '${s.themeDisplayThemeSection} ${s.languageSettingsTitle} ${s.languageSearchHint}',
        ),
        _SettingsDestination(
          'camera',
          s.cameraCaptureSettings,
          s.settingsGroupGeneral,
          Icons.camera_alt_outlined,
          const Icon(Icons.chevron_right),
          () => const CameraCaptureSettingsPage(),
          searchText:
              '${s.cameraCaptureSettings} ${s.cameraCaptureStroom} ${s.cameraCaptureSystem}',
        ),
        _SettingsDestination(
          'notifications',
          s.settingsDestinationNotificationsBackground,
          s.settingsGroupGeneral,
          Icons.notifications_active_outlined,
          const Icon(Icons.chevron_right),
          () => NotificationSettingsPage(
            embedded: true,
            footer: _buildSettingsCard([
              _buildTemporaryConversationRetentionSettings(),
              _buildBackgroundOptimizationSettings(),
            ]),
          ),
          searchText:
              '${s.notificationSettingsPageTitle} ${s.temporaryConversationRetention} ${s.settingsBackgroundOptimization}',
        ),
        _SettingsDestination(
          'providers',
          s.settingsDestinationProviderSettings,
          s.settingsGroupModelConversation,
          Icons.business_outlined,
          const Icon(Icons.chevron_right),
          () => _buildProviderSettings(),
          searchText:
              '${s.providerServicesAndTools} ${ref.watch(providerEntriesProvider).entries.map((entry) => providerEntryDisplayName(entry, s)).join(' ')}',
        ),
        _SettingsDestination(
          'assistant',
          s.settingsDestinationSystemAssistantContext,
          s.settingsGroupModelConversation,
          Icons.auto_awesome_outlined,
          const Icon(Icons.chevron_right),
          () => _buildAssistantContextSettings(),
          searchText:
              '${s.systemAssistantTitleName} ${s.systemAssistantCompactionName} ${s.contextCompactionTriggerSettings}',
        ),
        _SettingsDestination(
          'capabilities',
          s.capabilitiesSettingsTitle,
          s.settingsGroupModelConversation,
          Icons.extension_outlined,
          const Icon(Icons.chevron_right),
          () => const CapabilitiesPage(),
          searchText:
              'MCP ${BuiltinSkills.listings.map((skill) => skill.name).join(' ')} ${s.capabilitiesSkillsTab} ${s.capabilitiesToolsTab} ${s.providerBuiltinTools} ${s.providerManageServicesDescription}',
        ),
        _SettingsDestination(
          'data',
          s.settingsDestinationDataPrivacy,
          s.settingsGroupDataApp,
          Icons.cloud_upload_outlined,
          const Icon(Icons.chevron_right),
          () => _buildManagementSettings(),
          searchText:
              '${s.settingsBackupRestore} ${s.settingsCookies} ${s.settingsAppLogs}',
        ),
        _SettingsDestination(
          'about',
          s.settingsDestinationAbout,
          s.settingsGroupDataApp,
          Icons.info_outline,
          const Icon(Icons.chevron_right),
          () => _buildAboutSection(),
          searchText:
              '$appVersion ${s.aboutCheckUpdates} ${s.aboutProjectHome} ${s.aboutFeedback} ${s.aboutPrivacyPolicy} ${s.aboutOpenSourceLicenses}',
        ),
      ];

  Widget _mobileTrailing(_SettingsDestination item) {
    if (MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(14) > 17) {
      return item.trailing;
    }
    final strings = AppLocalizations.of(context)!;
    final hint = switch (item.id) {
      'appearance' => switch (ref.watch(themeProvider)) {
          ThemeMode.system => strings.themeModeSystem,
          ThemeMode.light => strings.themeModeLight,
          ThemeMode.dark => strings.themeModeDark,
        },
      'capabilities' =>
        '${strings.capabilitiesSkillsTab} · ${strings.capabilitiesToolsTab}',
      'about' => appVersion,
      _ => null,
    };
    if (hint == null) return item.trailing;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 94),
          child: Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        item.trailing,
      ],
    );
  }

  Widget _destinationCard(
    List<_SettingsDestination> entries, {
    required ValueChanged<_SettingsDestination> onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 52, end: 16),
                child: Divider(height: 1),
              ),
            ListTile(
              leading: Icon(entries[i].icon, color: cs.primary),
              title: ConstrainedText(
                entries[i].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: _mobileTrailing(entries[i]),
              onTap: () => onTap(entries[i]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _settingsRail(
    AppLocalizations strings,
    List<_SettingsDestination> filtered,
  ) =>
      ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              strings.settingsPageTitle,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          _searchField(strings),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(child: Text(strings.batchDlgNoMatches)),
            ),
          for (final group in _settingGroups(strings))
            if (filtered.any((e) => e.group == group)) ...[
              const SizedBox(height: 14),
              _buildSectionHeader(group),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0;
                        i < filtered.where((e) => e.group == group).length;
                        i++) ...[
                      if (i > 0)
                        const Padding(
                          padding:
                              EdgeInsetsDirectional.only(start: 52, end: 16),
                          child: Divider(height: 1),
                        ),
                      Builder(
                        builder: (context) {
                          final item = filtered
                              .where((e) => e.group == group)
                              .toList()[i];
                          final active = item.id == _selectedDestination;
                          return ListTile(
                            selected: active,
                            selectedTileColor: Theme.of(context)
                                .colorScheme
                                .secondaryContainer,
                            leading: Icon(
                              item.icon,
                              color: active
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                            ),
                            title: ConstrainedText(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _openDestination(item),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
        ],
      );

  void _openDestination(_SettingsDestination item) {
    // Use the width left by the desktop navigation rail.
    final width = context.size?.width ?? MediaQuery.sizeOf(context).width;
    if (width >= 800) {
      if (item.id == 'capabilities' && width < 1050) {
        Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => item.build()),
        );
        return;
      }
      setState(() => _selectedDestination = item.id);
      return;
    }
    if (item.id == 'appearance' || item.id == 'capabilities') {
      Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => item.build()),
      );
      return;
    }
    setState(() => _mobileDestination = item.id);
  }

  Widget _destinationDetail(_SettingsDestination item) => Align(
        alignment: Alignment.topCenter,
        child: item.id == 'capabilities'
            ? item.build()
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: item.id == 'appearance' || item.id == 'capabilities'
                    ? item.build()
                    : item.id == 'notifications'
                        ? Scaffold(
                            appBar: AppBar(
                              title: ConstrainedText(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            body: item.build(),
                          )
                        : ListView(
                            padding: const EdgeInsets.all(32),
                            children: [
                              Text(
                                item.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 24),
                              item.build(),
                            ],
                          ),
              ),
      );

  Widget _buildAssistantContextSettings() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSystemAssistantSettings(),
          const SizedBox(height: 24),
          _buildSectionHeader(
            AppLocalizations.of(context)!.settingsSectionContextManagement,
          ),
          _buildContextManagementSettings(),
        ],
      );

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildListTile({
    required Widget leading,
    required String title,
    String? subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: leading,
      title: ConstrainedText(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: subtitle != null
          ? ConstrainedText(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      trailing: trailing,
      onTap: onTap,
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _buildSettingsCard(List<Widget> tiles) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              tiles[i],
            ],
          ],
        ),
      ),
    );
  }
}
