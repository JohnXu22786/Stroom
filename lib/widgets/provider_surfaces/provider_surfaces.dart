import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/constrained_text.dart';

import 'dart:math' as math;

Widget _providerLabel(
  String text, {
  int maxLines = 1,
  TextStyle? style,
  TextAlign? textAlign,
}) => ConstrainedText(
  text,
  maxLines: maxLines,
  overflow: TextOverflow.ellipsis,
  style: style,
  textAlign: textAlign,
);

/// Shared provider and model management scaffold. Feature pages own their data
/// and can keep specialized controls in the supplied tab builders.
class ProviderSurfacesShell extends StatefulWidget {
  const ProviderSurfacesShell({
    super.key,
    required this.title,
    required this.providersBuilder,
    required this.modelsBuilder,
    this.onBack,
    this.onAdd,
    this.initialTab = 0,
  });

  final String title;
  final WidgetBuilder providersBuilder;
  final WidgetBuilder modelsBuilder;
  final VoidCallback? onBack;
  final VoidCallback? onAdd;
  final int initialTab;

  @override
  State<ProviderSurfacesShell> createState() => _ProviderSurfacesShellState();
}

class _ProviderSurfacesShellState extends State<ProviderSurfacesShell>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 1),
  );

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: l10n.providerSurfacesBack,
              onPressed: widget.onBack ?? () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back),
            ),
            Expanded(
              child: _providerLabel(
                widget.title,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: l10n.providerSurfacesAdd,
              onPressed: widget.onAdd,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: l10n.providerSurfacesProviders),
            Tab(text: l10n.providerSurfacesModels),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              Builder(builder: widget.providersBuilder),
              Builder(builder: widget.modelsBuilder),
            ],
          ),
        ),
      ],
    );
  }
}

/// Search field shared by provider and model lists.
class ProviderSurfaceSearchField extends StatefulWidget {
  const ProviderSurfaceSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.onClear,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  @override
  State<ProviderSurfaceSearchField> createState() =>
      _ProviderSurfaceSearchFieldState();
}

class _ProviderSurfaceSearchFieldState
    extends State<ProviderSurfaceSearchField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant ProviderSurfaceSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: TextField(
      controller: widget.controller,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search),
        hintText: widget.hintText,
        suffixIcon: widget.controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: AppLocalizations.of(context)!.providerSurfacesClear,
                onPressed: () {
                  widget.controller.clear();
                  widget.onClear?.call();
                  widget.onChanged?.call('');
                },
                icon: const Icon(Icons.clear),
              ),
        border: const OutlineInputBorder(),
      ),
    ),
  );
}

/// One brand directory option. It intentionally has no built-in provider list.
class ProviderBrandOption {
  const ProviderBrandOption({
    required this.id,
    required this.name,
    this.logo,
    this.description,
  });
  final String id;
  final String name;
  final Widget? logo;
  final String? description;
}

class ProviderBrandDirectory extends StatefulWidget {
  const ProviderBrandDirectory({
    super.key,
    required this.options,
    required this.onSelected,
    this.searchController,
    this.customOption,
    this.onCustom,
    this.empty,
  });

  final List<ProviderBrandOption> options;
  final ValueChanged<ProviderBrandOption> onSelected;
  final TextEditingController? searchController;
  final Widget? customOption;
  final VoidCallback? onCustom;
  final Widget? empty;

  @override
  State<ProviderBrandDirectory> createState() => _ProviderBrandDirectoryState();
}

class _ProviderBrandDirectoryState extends State<ProviderBrandDirectory> {
  late final TextEditingController _internalSearch = TextEditingController();
  TextEditingController get _searchController =>
      widget.searchController ?? _internalSearch;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant ProviderBrandDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldController = oldWidget.searchController ?? _internalSearch;
    if (oldController != _searchController) {
      oldController.removeListener(_refresh);
      _searchController.addListener(_refresh);
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_refresh);
    _internalSearch.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final query = _searchController.text.trim().toLowerCase();
    final options = widget.options
        .where((option) => option.name.toLowerCase().contains(query))
        .toList();
    return ListView(
      children: [
        ProviderSurfaceSearchField(
          controller: _searchController,
          hintText: l10n.providerSurfacesSearchProviders,
        ),
        if (options.isEmpty && widget.empty != null) widget.empty!,
        if (options.isEmpty && widget.empty == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n.providerSurfacesNoResults,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        for (final option in options)
          ListTile(
            leading: option.logo ?? const Icon(Icons.dns_outlined),
            title: _providerLabel(option.name),
            subtitle: option.description == null
                ? null
                : _providerLabel(option.description!, maxLines: 2),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => widget.onSelected(option),
          ),
        if (widget.customOption != null)
          InkWell(onTap: widget.onCustom, child: widget.customOption),
      ],
    );
  }
}

/// Theme-aware neutral group used on the provider home and account picker.
class ProviderGroupCard extends StatelessWidget {
  const ProviderGroupCard({
    super.key,
    required this.name,
    required this.accountCount,
    required this.logo,
    required this.expanded,
    required this.onToggle,
    required this.children,
  });
  final String name;
  final int accountCount;
  final Widget logo;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    return Card(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  SizedBox(width: 28, height: 28, child: Center(child: logo)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _providerLabel(
                      name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  _providerLabel(
                    l10n.providerSurfacesAccountCount(accountCount),
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  Icon(expanded ? Icons.expand_less : Icons.chevron_right),
                ],
              ),
            ),
          ),
          if (expanded)
            for (final child in children) ...[
              Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: scheme.outlineVariant,
              ),
              child,
            ],
        ],
      ),
    );
  }
}

class ProviderAccountRow extends StatelessWidget {
  const ProviderAccountRow({
    super.key,
    required this.title,
    required this.authSummary,
    required this.modelCount,
    this.onTap,
    this.onMenu,
    this.enabled = true,
    this.trailing,
  });
  final String title;
  final String authSummary;
  final int modelCount;
  final VoidCallback? onTap;
  final VoidCallback? onMenu;
  final bool enabled;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      leading: const Icon(Icons.person_outline),
      title: _providerLabel(title),
      subtitle: _providerLabel(
        '$authSummary · ${l10n.providerSurfacesModelCount(modelCount)}',
        maxLines: 2,
      ),
      onTap: onTap,
      trailing:
          trailing ??
          IconButton(
            tooltip: l10n.providerSurfacesAccountActions,
            onPressed: onMenu,
            icon: const Icon(Icons.more_vert),
          ),
      enabled: enabled,
    );
  }
}

/// Search/filter strip and group-management affordance for cross-account models.
/// The account grouping and specialized model controls remain caller-owned.
class ProviderModelControls extends StatelessWidget {
  const ProviderModelControls({
    super.key,
    required this.searchController,
    required this.filters,
    required this.selectedFilter,
    required this.onFilterChanged,
    this.onManageGroups,
    this.trailing,
  });
  final TextEditingController searchController;
  final List<String> filters;
  final String selectedFilter;
  final ValueChanged<String> onFilterChanged;
  final VoidCallback? onManageGroups;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProviderSurfaceSearchField(
          controller: searchController,
          hintText: l10n.providerSurfacesSearchModels,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final filter in filters)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            label: _providerLabel(filter),
                            selected: filter == selectedFilter,
                            onSelected: (_) => onFilterChanged(filter),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ?trailing,
              if (onManageGroups != null)
                IconButton(
                  tooltip: l10n.providerSurfacesManageGroups,
                  onPressed: onManageGroups,
                  icon: const Icon(Icons.tune),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Compact reusable-account entry shown above an account form when candidates
/// exist. The screen decides when to show it; an empty list is never rendered.
class ProviderAccountReuseEntry extends StatelessWidget {
  const ProviderAccountReuseEntry({
    super.key,
    required this.accountCount,
    required this.onPressed,
    this.subtitle,
  });
  final int accountCount;
  final VoidCallback onPressed;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    child: ListTile(
      leading: const Icon(Icons.link),
      title: _providerLabel(
        AppLocalizations.of(context)!.providerSurfacesReuseAccount,
      ),
      subtitle: _providerLabel(
        subtitle ??
            AppLocalizations.of(context)!
                .providerSurfacesAvailableAccounts(accountCount),
        maxLines: 2,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onPressed,
    ),
  );
}

class ProviderReusableAccount {
  const ProviderReusableAccount({
    required this.id,
    required this.name,
    required this.authSummary,
  });
  final String id;
  final String name;
  final String authSummary;
}

/// Presents all reusable account candidates in a bounded searchable modal.
Future<ProviderReusableAccount?> showProviderAccountPicker({
  required BuildContext context,
  required List<ProviderReusableAccount> accounts,
}) => showModalBottomSheet<ProviderReusableAccount>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ProviderAccountPicker(accounts: accounts),
);

class _ProviderAccountPicker extends StatefulWidget {
  const _ProviderAccountPicker({required this.accounts});
  final List<ProviderReusableAccount> accounts;

  @override
  State<_ProviderAccountPicker> createState() => _ProviderAccountPickerState();
}

class _ProviderAccountPickerState extends State<_ProviderAccountPicker> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final filtered = widget.accounts.where((account) {
      final query = _search.text.trim().toLowerCase();
      return query.isEmpty || account.name.toLowerCase().contains(query);
    }).toList();
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    final panel = SizedBox(
      width: width >= 600 ? math.min(640, width - 48) : width,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: math.min(height * .8, 640)),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _providerLabel(
                        l10n.providerSurfacesChooseAccount,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.providerSurfacesClose,
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                ProviderSurfaceSearchField(
                  controller: _search,
                  hintText: l10n.providerSurfacesSearchAccounts,
                  onChanged: (_) => setState(() {}),
                ),
                Flexible(
                  child: filtered.isEmpty
                      ? Center(
                          child: Text(l10n.providerSurfacesNoAccountsFound),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final account = filtered[index];
                            return ListTile(
                              leading: const Icon(Icons.person_outline),
                              title: _providerLabel(account.name),
                              subtitle: _providerLabel(
                                account.authSummary,
                                maxLines: 2,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(context, account),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: width >= 600 ? 24 : 0),
        child: panel,
      ),
    );
  }
}

/// A's compact four-row form surface. Controllers and protocol values belong to
/// the caller, so existing validation and specialized options can be preserved.
/// In a read-only credential state, provide only a masked presentation value in
/// [apiKeyController]; the actual secret must stay in its secure credential
/// owner and must never be fetched to render this widget.
class ProviderFormSurface extends StatelessWidget {
  const ProviderFormSurface({
    super.key,
    required this.nameController,
    required this.apiKeyController,
    required this.urlController,
    required this.protocol,
    required this.protocols,
    required this.credentialIdentity,
    required this.onProtocolChanged,
    this.credentialReadOnly = false,
    this.nameReadOnly = false,
    this.advanced,
    this.errorText,
  });
  final TextEditingController nameController;
  final TextEditingController apiKeyController;
  final TextEditingController urlController;
  final String protocol;
  final List<String> protocols;

  /// Stable identity for the displayed account or draft. Changing it clears
  /// any revealed-secret state before the next credential is rendered.
  final Object? credentialIdentity;
  final ValueChanged<String?> onProtocolChanged;
  final bool credentialReadOnly;
  final bool nameReadOnly;
  final Widget? advanced;
  final String? errorText;

  @override
  Widget build(BuildContext context) => _ProviderFormSurfaceStateful(
    nameController: nameController,
    apiKeyController: apiKeyController,
    urlController: urlController,
    protocol: protocol,
    protocols: protocols,
    credentialIdentity: credentialIdentity,
    onProtocolChanged: onProtocolChanged,
    credentialReadOnly: credentialReadOnly,
    nameReadOnly: nameReadOnly,
    advanced: advanced,
    errorText: errorText,
  );
}

class _ProviderFormSurfaceStateful extends StatefulWidget {
  const _ProviderFormSurfaceStateful({
    required this.nameController,
    required this.apiKeyController,
    required this.urlController,
    required this.protocol,
    required this.protocols,
    required this.credentialIdentity,
    required this.onProtocolChanged,
    required this.credentialReadOnly,
    required this.nameReadOnly,
    required this.advanced,
    required this.errorText,
  });
  final TextEditingController nameController;
  final TextEditingController apiKeyController;
  final TextEditingController urlController;
  final String protocol;
  final List<String> protocols;
  final Object? credentialIdentity;
  final ValueChanged<String?> onProtocolChanged;
  final bool credentialReadOnly;
  final bool nameReadOnly;
  final Widget? advanced;
  final String? errorText;

  @override
  State<_ProviderFormSurfaceStateful> createState() =>
      _ProviderFormSurfaceStatefulState();
}

class _ProviderFormSurfaceStatefulState
    extends State<_ProviderFormSurfaceStateful> {
  bool _showKey = false;

  @override
  void didUpdateWidget(covariant _ProviderFormSurfaceStateful oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.credentialIdentity != widget.credentialIdentity) {
      _showKey = false;
    }
  }

  Widget _row({required IconData icon, required Widget field}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: field),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: scheme.surfaceContainerLow,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _row(
                icon: Icons.label_outline,
                field: TextField(
                  controller: widget.nameController,
                  readOnly: widget.nameReadOnly,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      l10n.providerSurfacesAccountName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    border: InputBorder.none,
                  ),
                ),
              ),
              Divider(
                height: 1,
                indent: 56,
                endIndent: 16,
                color: scheme.outlineVariant,
              ),
              _row(
                icon: Icons.key_outlined,
                field: TextField(
                  controller: widget.apiKeyController,
                  readOnly: widget.credentialReadOnly,
                  obscureText: !_showKey,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      l10n.providerSurfacesApiKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    border: InputBorder.none,
                    suffixIcon: IconButton(
                      tooltip: _showKey
                          ? l10n.providerSurfacesHideKey
                          : l10n.providerSurfacesShowKey,
                      onPressed: () => setState(() => _showKey = !_showKey),
                      icon: Icon(
                        _showKey ? Icons.visibility_off : Icons.visibility,
                      ),
                    ),
                  ),
                ),
              ),
              Divider(
                height: 1,
                indent: 56,
                endIndent: 16,
                color: scheme.outlineVariant,
              ),
              _row(
                icon: Icons.link,
                field: TextField(
                  controller: widget.urlController,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      l10n.providerSurfacesServiceUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    border: InputBorder.none,
                  ),
                ),
              ),
              Divider(
                height: 1,
                indent: 56,
                endIndent: 16,
                color: scheme.outlineVariant,
              ),
              _row(
                icon: Icons.dns_outlined,
                field: DropdownButtonFormField<String>(
                  key: ValueKey(widget.protocol),
                  initialValue: widget.protocols.contains(widget.protocol)
                      ? widget.protocol
                      : null,
                  items: [
                    for (final value in widget.protocols)
                      DropdownMenuItem(
                        value: value,
                        child: _providerLabel(value),
                      ),
                  ],
                  onChanged: widget.onProtocolChanged,
                  decoration: InputDecoration(
                    label: ConstrainedText(
                      l10n.providerSurfacesProtocol,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    border: InputBorder.none,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (widget.errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              widget.errorText!,
              style: TextStyle(color: scheme.error),
            ),
          ),
        if (widget.advanced != null) widget.advanced!,
      ],
    );
  }
}
