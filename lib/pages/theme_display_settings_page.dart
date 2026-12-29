import '../widgets/constrained_text.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../l10n/locale_name_catalog.dart';
import '../providers/locale_provider.dart';
import '../providers/theme_provider.dart';

class ThemeDisplaySettingsPage extends ConsumerStatefulWidget {
  const ThemeDisplaySettingsPage({super.key});

  @override
  ConsumerState<ThemeDisplaySettingsPage> createState() =>
      _ThemeDisplaySettingsPageState();
}

class _ThemeDisplaySettingsPageState
    extends ConsumerState<ThemeDisplaySettingsPage> {
  final _languageSearchController = TextEditingController();
  String _languageQuery = '';

  @override
  void dispose() {
    _languageSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeProvider);
    final themeNotifier = ref.read(themeProvider.notifier);
    final selectedLocale = ref.watch(localeProvider);
    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final languageSearchHintStyle =
        (theme.useMaterial3
            ? theme.textTheme.bodyLarge
            : theme.textTheme.titleMedium) ??
        theme.textTheme.bodyMedium ??
        const TextStyle();
    final styledLanguageSearchHint = languageSearchHintStyle
        .copyWith(
          color: theme.useMaterial3
              ? theme.colorScheme.onSurfaceVariant
              : theme.hintColor,
        )
        .merge(theme.inputDecorationTheme.hintStyle);
    final normalizedQuery = _languageQuery.trim().toLowerCase();
    final matchingLanguages =
        supportedAppLocales
            .map(
              (locale) => _LanguageOption(
                locale: locale,
                displayName: localeDisplayName(strings, locale),
                nativeName: localeNativeName(locale),
                id: localeIdTag(locale),
              ),
            )
            .where((language) => language.searchText.contains(normalizedQuery))
            .toList()
          ..sort((left, right) => left.id.compareTo(right.id));

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          strings.themeDisplaySettingsTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
      ),
      body: ListView(
        key: const Key('theme-display-settings-list'),
        padding: const EdgeInsets.all(16),
        children: [
          _buildSectionHeader(
            context,
            strings.themeDisplayThemeSection,
            key: const Key('theme-display-settings-theme-header'),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final options = [
                    _buildThemeModeTile(
                      icon: Icons.light_mode,
                      iconColor: Colors.amber,
                      title: strings.themeModeLight,
                      value: ThemeMode.light,
                      groupValue: themeMode,
                      onSelected: themeNotifier.setLight,
                    ),
                    _buildThemeModeTile(
                      icon: Icons.dark_mode,
                      iconColor: Colors.indigo,
                      title: strings.themeModeDark,
                      value: ThemeMode.dark,
                      groupValue: themeMode,
                      onSelected: themeNotifier.setDark,
                    ),
                    _buildThemeModeTile(
                      icon: Icons.settings_suggest,
                      iconColor: Colors.grey,
                      title: strings.themeModeSystem,
                      value: ThemeMode.system,
                      groupValue: themeMode,
                      onSelected: themeNotifier.setSystem,
                    ),
                  ];
                  if (constraints.maxWidth >= 600) {
                    return Row(
                      children: options
                          .map((option) => Expanded(child: option))
                          .toList(),
                    );
                  }
                  return Column(
                    children: [
                      options[0],
                      const Divider(height: 1),
                      options[1],
                      const Divider(height: 1),
                      options[2],
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          _buildSectionHeader(context, strings.languageSettingsTitle),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  Semantics(
                    hint: strings.languageSearchHint,
                    child: TextField(
                      key: const Key('language-search-field'),
                      controller: _languageSearchController,
                      onChanged: (query) =>
                          setState(() => _languageQuery = query),
                      decoration: InputDecoration(
                        hint: ExcludeSemantics(
                          child: ConstrainedText(
                            strings.languageSearchHint,
                            style: styledLanguageSearchHint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        prefixIcon: const Icon(Icons.search),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        isDense: true,
                      ),
                    ),
                  ),
                  const Divider(height: 24),
                  _buildLocaleTile(
                    title: strings.followSystemLanguage,
                    selected: selectedLocale == null,
                    onTap: () =>
                        ref.read(localeProvider.notifier).followSystem(),
                  ),
                  const Divider(height: 1),
                  if (matchingLanguages.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(strings.languageNoMatches),
                    )
                  else
                    for (final language in matchingLanguages)
                      _buildLanguageTile(
                        context,
                        language,
                        selected: selectedLocale == language.locale,
                        onTap: () => ref
                            .read(localeProvider.notifier)
                            .setLocaleCode(localeCode(language.locale)),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocaleTile({
    required String title,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: const Icon(Icons.language, color: Colors.teal),
      title: Text(title),
      trailing: selected ? const Icon(Icons.check) : null,
      onTap: onTap,
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _buildLanguageTile(
    BuildContext context,
    _LanguageOption language, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: const Icon(Icons.language, color: Colors.teal),
      title: Text('${language.displayName}（${language.nativeName}）'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) ...[const Icon(Icons.check), const SizedBox(width: 8)],
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              language.id,
              style: TextStyle(
                color: colorScheme.onSecondaryContainer,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      onTap: onTap,
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title, {Key? key}) {
    return Padding(
      key: key,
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

  Widget _buildThemeModeTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required ThemeMode value,
    required ThemeMode groupValue,
    required VoidCallback onSelected,
  }) {
    if (MediaQuery.sizeOf(context).width >= 600) {
      final selected = value == groupValue;
      final isDark =
          value == ThemeMode.dark ||
          (value == ThemeMode.system &&
              Theme.of(context).brightness == Brightness.dark);
      final preview = isDark
          ? const ColorScheme.dark(
              primary: Color(0xff9ccaff),
              surface: Color(0xff191c20),
              onSurface: Color(0xffe2e2e9),
            )
          : const ColorScheme.light(
              primary: Color(0xff35628d),
              surface: Colors.white,
              onSurface: Color(0xff202124),
            );
      return Semantics(
        button: true,
        selected: selected,
        label: title,
        child: InkWell(
          onTap: onSelected,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                Container(
                  height: 152,
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: preview.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 22, color: iconColor),
                      const SizedBox(height: 6),
                      Container(
                        width: 58,
                        height: 7,
                        decoration: BoxDecoration(
                          color: preview.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: preview.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 50,
                            height: 7,
                            decoration: BoxDecoration(
                              color: preview.primary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: 100,
                        height: 6,
                        decoration: BoxDecoration(
                          color: preview.onSurface.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const Spacer(),
                      if (selected)
                        Align(
                          alignment: Alignment.bottomRight,
                          child: Icon(
                            Icons.check_circle,
                            color: Theme.of(context).colorScheme.primary,
                            size: 22,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Radio<ThemeMode>(
                  value: value,
                  // ignore: deprecated_member_use
                  groupValue: groupValue,
                  // ignore: deprecated_member_use
                  onChanged: (_) => onSelected(),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return ListTile(
      leading: Icon(icon, color: iconColor),
      title: Text(title),
      trailing: Radio<ThemeMode>(
        value: value,
        // ignore: deprecated_member_use
        groupValue: groupValue,
        // ignore: deprecated_member_use
        onChanged: (_) => onSelected(),
      ),
      onTap: onSelected,
      contentPadding: EdgeInsets.zero,
    );
  }
}

class _LanguageOption {
  const _LanguageOption({
    required this.locale,
    required this.displayName,
    required this.nativeName,
    required this.id,
  });

  final Locale locale;
  final String displayName;
  final String nativeName;
  final String id;

  String get searchText => '$displayName $nativeName $id'.toLowerCase();
}
