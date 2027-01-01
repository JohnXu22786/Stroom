import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/l10n/app_localizations_en.dart';
import 'package:stroom/widgets/constrained_text.dart';

import 'dart:math' as math;

Widget _providerLabel(
  String text, {
  int maxLines = 1,
  TextStyle? style,
  TextAlign? textAlign,
}) =>
    ConstrainedText(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: style,
      textAlign: textAlign,
    );

AppLocalizations _providerSurfaceL10n(BuildContext context) =>
    AppLocalizations.of(context) ?? AppLocalizationsEnUs();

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
    this.onAddModel,
    this.initialTab = 0,
  });

  final String title;
  final WidgetBuilder providersBuilder;
  final WidgetBuilder modelsBuilder;
  final VoidCallback? onBack;

  /// Adds a provider from the Providers tab.
  final VoidCallback? onAdd;

  /// Adds a model group from the Models tab.
  final VoidCallback? onAddModel;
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
  void initState() {
    super.initState();
    _tabs.addListener(_handleTabChange);
  }

  void _handleTabChange() => setState(() {});

  @override
  void dispose() {
    _tabs.removeListener(_handleTabChange);
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = _providerSurfaceL10n(context);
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
              onPressed: _tabs.index == 0 ? widget.onAdd : widget.onAddModel,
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
                    tooltip:
                        _providerSurfaceL10n(context).providerSurfacesClear,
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
    final l10n = _providerSurfaceL10n(context);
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
    final l10n = _providerSurfaceL10n(context);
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final count = _providerLabel(
                    l10n.providerSurfacesAccountCount(accountCount),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  );
                  final compact = constraints.maxWidth < 360;
                  return Row(
                    children: [
                      SizedBox(
                        width: 28,
                        height: 28,
                        child: Center(child: logo),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: compact
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _providerLabel(
                                    name,
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                  count,
                                ],
                              )
                            : _providerLabel(
                                name,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                      ),
                      if (!compact) ...[const SizedBox(width: 8), count],
                      Icon(expanded ? Icons.expand_less : Icons.chevron_right),
                    ],
                  );
                },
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
    final l10n = _providerSurfaceL10n(context);
    return ListTile(
      leading: Icon(
        Icons.person_outline,
        color: enabled ? null : Theme.of(context).colorScheme.outline,
      ),
      title: DefaultTextStyle.merge(
        style: enabled
            ? null
            : TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        child: _providerLabel(title),
      ),
      subtitle: _providerLabel(
        '$authSummary · ${l10n.providerSurfacesModelCount(modelCount)}',
        maxLines: 2,
      ),
      onTap: onTap,
      trailing: trailing ??
          IconButton(
            tooltip: l10n.providerSurfacesAccountActions,
            onPressed: onMenu,
            icon: const Icon(Icons.more_vert),
          ),
      // Disabled accounts still need edit, enable and delete controls.
      enabled: true,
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
    this.filterLabels = const {},
    this.onManageGroups,
    this.trailing,
  });
  final TextEditingController searchController;

  /// Stable filter keys; callers can provide compact user-facing labels.
  final List<String> filters;
  final Map<String, String> filterLabels;
  final String selectedFilter;
  final ValueChanged<String> onFilterChanged;
  final VoidCallback? onManageGroups;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final l10n = _providerSurfaceL10n(context);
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
                            label: _providerLabel(
                              filterLabels[filter] ?? filter,
                            ),
                            selected: filter == selectedFilter,
                            onSelected: (_) => onFilterChanged(filter),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (trailing case final action?) action,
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
            _providerSurfaceL10n(context).providerSurfacesReuseAccount,
          ),
          subtitle: _providerLabel(
            subtitle ??
                _providerSurfaceL10n(context)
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
}) {
  final size = MediaQuery.sizeOf(context);
  return showModalBottomSheet<ProviderReusableAccount>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: Colors.transparent,
    constraints: BoxConstraints(
      maxWidth: size.width >= 600 ? math.min(640, size.width - 48) : size.width,
      maxHeight: math.min(size.height * .8, 640),
    ),
    builder: (_) => _ProviderAccountPicker(accounts: accounts),
  );
}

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
    final l10n = _providerSurfaceL10n(context);
    final filtered = widget.accounts.where((account) {
      final query = _search.text.trim().toLowerCase();
      return query.isEmpty || account.name.toLowerCase().contains(query);
    }).toList();
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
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
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    l10n.providerSurfacesNoAccountsFound,
                    textAlign: TextAlign.center,
                  ),
                )
              else
                Flexible(
                  child: ListView.builder(
                    primary: false,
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
    );
  }
}

/// A's compact four-row form surface. Controllers and protocol values belong to
/// the caller, so existing validation and specialized options can be preserved.
/// Read-only credentials are never read from [apiKeyController]. That
/// controller is used only for editable drafts. Reveals stay private here.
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
    this.protocolLabels = const {},
    this.credentialReadOnly = false,
    this.nameReadOnly = false,
    this.urlReadOnly = false,
    this.nameFieldKey,
    this.apiKeyFieldKey,
    this.urlFieldKey,
    this.protocolFieldKey,
    this.onNameChanged,
    this.onApiKeyChanged,
    this.onUrlChanged,
    this.nameFocusNode,
    this.apiKeyFocusNode,
    this.urlFocusNode,
    this.nameErrorText,
    this.apiKeyErrorText,
    this.urlErrorText,
    this.credentialMaskSuffix,
    this.onRevealCredential,
    this.advanced,
    this.errorText,
  });
  final TextEditingController nameController;
  final TextEditingController apiKeyController;
  final TextEditingController urlController;

  /// Stable storage code for the selected protocol.
  final String protocol;
  final List<String> protocols;

  /// Optional localized display names keyed by the stable [protocol] code.
  final Map<String, String> protocolLabels;

  /// Stable identity for the displayed account or draft. Changing it clears
  /// any revealed-secret state before the next credential is rendered.
  final Object? credentialIdentity;
  final ValueChanged<String?> onProtocolChanged;
  final bool credentialReadOnly;
  final bool nameReadOnly;
  final bool urlReadOnly;
  final Key? nameFieldKey;
  final Key? apiKeyFieldKey;
  final Key? urlFieldKey;
  final Key? protocolFieldKey;
  final ValueChanged<String>? onNameChanged;
  final ValueChanged<String>? onApiKeyChanged;
  final ValueChanged<String>? onUrlChanged;
  final FocusNode? nameFocusNode;
  final FocusNode? apiKeyFocusNode;
  final FocusNode? urlFocusNode;
  final String? nameErrorText;
  final String? apiKeyErrorText;
  final String? urlErrorText;

  /// A safe suffix such as `94b8` for a protected credential, never the secret.
  final String? credentialMaskSuffix;

  /// Called only after the user presses the reveal control for a read-only key.
  /// The result is displayed in this widget's private state and never copied to
  /// [apiKeyController]. Return null when the credential cannot be revealed.
  final Future<String?> Function()? onRevealCredential;

  final Widget? advanced;
  final String? errorText;

  @override
  Widget build(BuildContext context) => _ProviderFormSurfaceStateful(
        nameController: nameController,
        apiKeyController: apiKeyController,
        urlController: urlController,
        protocol: protocol,
        protocols: protocols,
        protocolLabels: protocolLabels,
        credentialIdentity: credentialIdentity,
        onProtocolChanged: onProtocolChanged,
        credentialReadOnly: credentialReadOnly,
        nameReadOnly: nameReadOnly,
        urlReadOnly: urlReadOnly,
        nameFieldKey: nameFieldKey,
        apiKeyFieldKey: apiKeyFieldKey,
        urlFieldKey: urlFieldKey,
        protocolFieldKey: protocolFieldKey,
        onNameChanged: onNameChanged,
        onApiKeyChanged: onApiKeyChanged,
        onUrlChanged: onUrlChanged,
        nameFocusNode: nameFocusNode,
        apiKeyFocusNode: apiKeyFocusNode,
        urlFocusNode: urlFocusNode,
        nameErrorText: nameErrorText,
        apiKeyErrorText: apiKeyErrorText,
        urlErrorText: urlErrorText,
        credentialMaskSuffix: credentialMaskSuffix,
        onRevealCredential: onRevealCredential,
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
    required this.protocolLabels,
    required this.credentialIdentity,
    required this.onProtocolChanged,
    required this.credentialReadOnly,
    required this.nameReadOnly,
    required this.urlReadOnly,
    required this.nameFieldKey,
    required this.apiKeyFieldKey,
    required this.urlFieldKey,
    required this.protocolFieldKey,
    required this.onNameChanged,
    required this.onApiKeyChanged,
    required this.onUrlChanged,
    required this.nameFocusNode,
    required this.apiKeyFocusNode,
    required this.urlFocusNode,
    required this.nameErrorText,
    required this.apiKeyErrorText,
    required this.urlErrorText,
    required this.credentialMaskSuffix,
    required this.onRevealCredential,
    required this.advanced,
    required this.errorText,
  });
  final TextEditingController nameController;
  final TextEditingController apiKeyController;
  final TextEditingController urlController;
  final String protocol;
  final List<String> protocols;
  final Map<String, String> protocolLabels;
  final Object? credentialIdentity;
  final ValueChanged<String?> onProtocolChanged;
  final bool credentialReadOnly;
  final bool nameReadOnly;
  final bool urlReadOnly;
  final Key? nameFieldKey;
  final Key? apiKeyFieldKey;
  final Key? urlFieldKey;
  final Key? protocolFieldKey;
  final ValueChanged<String>? onNameChanged;
  final ValueChanged<String>? onApiKeyChanged;
  final ValueChanged<String>? onUrlChanged;
  final FocusNode? nameFocusNode;
  final FocusNode? apiKeyFocusNode;
  final FocusNode? urlFocusNode;
  final String? nameErrorText;
  final String? apiKeyErrorText;
  final String? urlErrorText;
  final String? credentialMaskSuffix;
  final Future<String?> Function()? onRevealCredential;
  final Widget? advanced;
  final String? errorText;

  @override
  State<_ProviderFormSurfaceStateful> createState() =>
      _ProviderFormSurfaceStatefulState();
}

class _ProviderFormSurfaceStatefulState
    extends State<_ProviderFormSurfaceStateful> with WidgetsBindingObserver {
  late final TextEditingController _readOnlyKeyController;
  bool _showKey = false;
  bool _revealPending = false;
  int _revealGeneration = 0;

  @override
  void initState() {
    super.initState();
    _readOnlyKeyController = TextEditingController(
      text: widget.credentialReadOnly ? _maskedKeyText() : '',
    );
    widget.apiKeyController.addListener(_handleCredentialSourceChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMaskedKey();
  }

  @override
  void didUpdateWidget(covariant _ProviderFormSurfaceStateful oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiKeyController != widget.apiKeyController) {
      oldWidget.apiKeyController.removeListener(_handleCredentialSourceChanged);
      widget.apiKeyController.addListener(_handleCredentialSourceChanged);
    }
    final credentialSourceChanged =
        oldWidget.credentialIdentity != widget.credentialIdentity ||
            oldWidget.credentialReadOnly != widget.credentialReadOnly ||
            oldWidget.credentialMaskSuffix != widget.credentialMaskSuffix ||
            oldWidget.apiKeyController != widget.apiKeyController;
    if (credentialSourceChanged) {
      _resetCredentialVisibility();
    } else if (widget.credentialReadOnly && !_showKey) {
      _syncMaskedKey();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (_showKey || _revealPending)) {
      setState(_resetCredentialVisibility);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.apiKeyController.removeListener(_handleCredentialSourceChanged);
    _revealGeneration++;
    _readOnlyKeyController.clear();
    _readOnlyKeyController.dispose();
    super.dispose();
  }

  String _maskedKeyText() {
    final suffix = widget.credentialMaskSuffix;
    if (suffix == null || suffix.isEmpty) return '••••••••';
    return '••••  $suffix';
  }

  void _syncMaskedKey() {
    if (!widget.credentialReadOnly || _showKey) return;
    final maskedKey = _maskedKeyText();
    if (_readOnlyKeyController.text != maskedKey) {
      _readOnlyKeyController.value = TextEditingValue(
        text: maskedKey,
        selection: TextSelection.collapsed(offset: maskedKey.length),
      );
    }
  }

  void _resetCredentialVisibility() {
    _revealGeneration++;
    _showKey = false;
    _revealPending = false;
    _readOnlyKeyController.value = TextEditingValue(
      text: _maskedKeyText(),
      selection: TextSelection.collapsed(offset: _maskedKeyText().length),
    );
  }

  void _handleCredentialSourceChanged() {
    if (!mounted || !widget.credentialReadOnly) return;
    setState(_resetCredentialVisibility);
  }

  Future<void> _toggleKeyVisibility() async {
    if (!widget.credentialReadOnly) {
      setState(() => _showKey = !_showKey);
      return;
    }
    if (_showKey) {
      setState(_resetCredentialVisibility);
      return;
    }

    final revealCredential = widget.onRevealCredential;
    if (revealCredential == null || _revealPending) return;
    final identity = widget.credentialIdentity;
    final generation = ++_revealGeneration;
    setState(() => _revealPending = true);
    try {
      final credential = await revealCredential();
      if (!mounted ||
          generation != _revealGeneration ||
          widget.credentialIdentity != identity) {
        return;
      }
      if (credential == null || credential.isEmpty) {
        setState(_resetCredentialVisibility);
        return;
      }
      setState(() {
        _revealPending = false;
        _showKey = true;
        _readOnlyKeyController.value = TextEditingValue(
          text: credential,
          selection: TextSelection.collapsed(offset: credential.length),
        );
      });
    } catch (_) {
      if (!mounted || generation != _revealGeneration) return;
      setState(_resetCredentialVisibility);
    }
  }

  Color _fieldAccent(int fieldIndex, ColorScheme scheme) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (fieldIndex) {
      0 => dark ? const Color(0xFF57D9C8) : const Color(0xFF00695C),
      1 => dark ? const Color(0xFFF5C76A) : const Color(0xFF805500),
      2 => dark ? const Color(0xFFFFB66D) : const Color(0xFF8A4C00),
      _ => scheme.primary,
    };
  }

  Widget _fieldLabel(String text) =>
      ConstrainedText(text, maxLines: 1, overflow: TextOverflow.ellipsis);

  Widget _row({
    required IconData icon,
    required Color iconColor,
    required Widget field,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, color: iconColor),
            const SizedBox(width: 12),
            Expanded(child: field),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = _providerSurfaceL10n(context);
    final scheme = Theme.of(context).colorScheme;
    final nameColor = _fieldAccent(0, scheme);
    final keyColor = _fieldAccent(1, scheme);
    final urlColor = _fieldAccent(2, scheme);
    final protocolColor = _fieldAccent(3, scheme);
    final readOnlyKey = widget.credentialReadOnly;
    final canRevealReadOnlyKey = widget.onRevealCredential != null;
    final keyTooltip = readOnlyKey && !canRevealReadOnlyKey
        ? l10n.providerSurfacesRevealUnavailable
        : _showKey
            ? l10n.providerSurfacesHideKey
            : l10n.providerSurfacesShowKey;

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
                iconColor: nameColor,
                field: TextField(
                  key: widget.nameFieldKey,
                  controller: widget.nameController,
                  onChanged: widget.onNameChanged,
                  focusNode: widget.nameFocusNode,
                  readOnly: widget.nameReadOnly,
                  decoration: InputDecoration(
                    label: _fieldLabel(l10n.providerSurfacesAccountName),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: l10n.providerSurfacesAccountNameHint,
                    border: InputBorder.none,
                    errorText: widget.nameErrorText,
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
                iconColor: keyColor,
                field: TextField(
                  key: widget.apiKeyFieldKey,
                  controller: readOnlyKey
                      ? _readOnlyKeyController
                      : widget.apiKeyController,
                  onChanged: readOnlyKey ? null : widget.onApiKeyChanged,
                  readOnly: readOnlyKey,
                  focusNode: widget.apiKeyFocusNode,
                  enableInteractiveSelection: !readOnlyKey,
                  obscureText: !readOnlyKey && !_showKey,
                  decoration: InputDecoration(
                    label: _fieldLabel(l10n.providerSurfacesApiKey),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText:
                        readOnlyKey ? null : l10n.providerSurfacesApiKeyHint,
                    border: InputBorder.none,
                    errorText: widget.apiKeyErrorText,
                    suffixIcon: IconButton(
                      tooltip: keyTooltip,
                      onPressed: readOnlyKey && !canRevealReadOnlyKey
                          ? null
                          : _revealPending
                              ? null
                              : _toggleKeyVisibility,
                      icon: _revealPending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _showKey
                                  ? Icons.visibility_off
                                  : Icons.visibility,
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
                iconColor: urlColor,
                field: TextField(
                  key: widget.urlFieldKey,
                  controller: widget.urlController,
                  onChanged: widget.onUrlChanged,
                  focusNode: widget.urlFocusNode,
                  readOnly: widget.urlReadOnly,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                  minLines: 1,
                  maxLines: 2,
                  inputFormatters: [
                    FilteringTextInputFormatter.deny(RegExp(r'[\r\n]')),
                  ],
                  decoration: InputDecoration(
                    label: _fieldLabel(l10n.providerSurfacesServiceUrl),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: l10n.providerSurfacesServiceUrlHint,
                    border: InputBorder.none,
                    errorText: widget.urlErrorText,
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
                iconColor: protocolColor,
                field: DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: widget.protocolFieldKey ?? ValueKey(widget.protocol),
                  initialValue: widget.protocols.contains(widget.protocol)
                      ? widget.protocol
                      : null,
                  items: [
                    for (final value in widget.protocols)
                      DropdownMenuItem(
                        value: value,
                        child: _providerLabel(
                          widget.protocolLabels[value] ?? value,
                        ),
                      ),
                  ],
                  onChanged: widget.onProtocolChanged,
                  decoration: InputDecoration(
                    label: _fieldLabel(l10n.providerSurfacesProtocol),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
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
