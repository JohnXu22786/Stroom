part of 'chat_composer_widget.dart';

String _modelLabel(AvailableModel model) {
  final suffix = ' | ${model.providerName}';
  return model.displayName.endsWith(suffix)
      ? model.displayName.substring(0, model.displayName.length - suffix.length)
      : model.displayName;
}

String _identity(AvailableModel model) => providerModelIdentity(
    model.providerConfigId, model.localModelId ?? model.modelId);

class _ModelPicker extends StatefulWidget {
  const _ModelPicker(
      {super.key,
      required this.models,
      required this.providers,
      required this.selected,
      this.onAccountOverrideTap,
      this.accountOverrideName,
      required this.preferences,
      required this.select,
      required this.reorder});
  final List<AvailableModel> models;
  final Map<String, String> providers;
  final String? selected;
  final VoidCallback? onAccountOverrideTap;
  final String? accountOverrideName;
  final SharedPreferences preferences;
  final ValueChanged<String> select;
  final VoidCallback reorder;
  @override
  State<_ModelPicker> createState() => _ModelPickerState();
}

enum _ModelView { models, providers, search }

class _ModelPickerState extends State<_ModelPicker> {
  static const _key = 'chat_model_favorites';
  late final favorites =
      (widget.preferences.getStringList(_key) ?? []).toSet().toList();
  Map<String, String> get providers => widget.providers;
  late String? provider = widget.models
          .where((m) => _identity(m) == widget.selected)
          .firstOrNull
          ?.providerConfigId ??
      providers.keys.firstOrNull;
  _ModelView view = _ModelView.models;
  String query = '';
  final _tabKeys = <String, GlobalKey>{};
  final _hintStates = WidgetStatesController();

  @override
  void dispose() {
    _hintStates.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _revealTab();
  }

  void _revealTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final tab = _tabKeys[provider]?.currentContext;
      if (tab != null) Scrollable.ensureVisible(tab, alignment: .5);
    });
  }

  void _browse(String? id) {
    setState(() {
      provider = id;
      view = _ModelView.models;
      query = '';
    });
    _revealTab();
  }

  void _save() {
    setState(() {});
    unawaited(widget.preferences.setStringList(_key, List.of(favorites)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final search = view == _ModelView.search;
    final list = view == _ModelView.providers;
    final starred = provider == null && !search;
    final byId = {for (final m in widget.models) _identity(m): m};
    final visible = search
        ? widget.models
            .where((m) =>
                '${m.displayName} ${m.modelId}'.toLowerCase().contains(query))
            .toList()
        : starred
            ? favorites
                .map((id) => byId[id])
                .whereType<AvailableModel>()
                .toList()
            : widget.models
                .where((m) => m.providerConfigId == provider)
                .toList();
    Widget row(BuildContext context, int index) {
      final model = visible[index];
      final id = _identity(model);
      final selected = id == widget.selected;
      final favorite = favorites.contains(id);
      return ListTile(
        key: ValueKey(id),
        contentPadding: const EdgeInsetsDirectional.only(start: 10),
        selected: selected,
        selectedTileColor: cs.onSurface.withValues(alpha: .045),
        selectedColor: cs.onSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: starred
            ? ReorderableDragStartListener(
                index: index,
                child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: Tooltip(
                        message: l.ocrReorderAction,
                        child: const SizedBox(
                            width: 32,
                            height: 48,
                            child: Icon(Icons.pause_rounded)))))
            : null,
        title: ConstrainedText(_modelLabel(model),
            maxLines: 1,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400)),
        subtitle: search || starred
            ? ConstrainedText(model.providerName, maxLines: 1)
            : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (selected) Icon(Icons.check, color: cs.primary, size: 18),
          IconButton(
              tooltip: l.chatFavorites,
              isSelected: favorite,
              icon: const Icon(Icons.star_border_rounded),
              selectedIcon: Icon(Icons.star_rounded, color: cs.primary),
              onPressed: () {
                if (!favorites.remove(id)) favorites.add(id);
                _save();
              }),
        ]),
        onTap: () {
          Navigator.pop(context);
          widget.select(id);
        },
      );
    }

    Widget tab(String? id, String text) => Padding(
          key: id == null ? null : _tabKeys.putIfAbsent(id, () => GlobalKey()),
          padding: const EdgeInsetsDirectional.only(end: 4),
          child: ChoiceChip(
              showCheckmark: false,
              shape: const StadiumBorder(side: BorderSide.none),
              side: BorderSide.none,
              selectedColor: cs.onSurface.withValues(alpha: .07),
              backgroundColor: Colors.transparent,
              labelStyle: TextStyle(
                  fontWeight:
                      provider == id ? FontWeight.bold : FontWeight.normal),
              label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: ConstrainedText(text, maxLines: 1)),
              selected: provider == id,
              onSelected: (_) => _browse(id)),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (search || list)
          IconButton(
              onPressed: () => _browse(provider),
              icon: const Icon(Icons.arrow_back),
              tooltip: l.actionBack)
        else
          IconButton(
              onPressed: () {
                Navigator.pop(context);
                widget.reorder();
              },
              icon: const Icon(Icons.sort),
              tooltip: l.ocrReorderAction),
        if (!search &&
            !list &&
            widget.onAccountOverrideTap == null &&
            MediaQuery.sizeOf(context).width >= 360)
          const SizedBox(width: 48),
        Expanded(
            child: search
                ? TextField(
                    autofocus: true,
                    statesController: _hintStates,
                    decoration: InputDecoration(
                        hint: ConstrainedInputHint(l.conversationSearch,
                            statesController: _hintStates),
                        border: InputBorder.none),
                    onChanged: (s) =>
                        setState(() => query = s.trim().toLowerCase()))
                : ConstrainedText(list ? l.chatAllProviders : l.chatSelectModel,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600))),
        if (!search && !list)
          if (widget.onAccountOverrideTap != null)
            IconButton(
              key: const ValueKey('model-account-override'),
              onPressed: () async {
                Navigator.pop(context);
                await Future<void>.delayed(Duration.zero);
                widget.onAccountOverrideTap?.call();
              },
              tooltip: widget.accountOverrideName ?? l.llmAccountForThisRequest,
              icon: Icon(
                Icons.manage_accounts_outlined,
                color: widget.accountOverrideName == null
                    ? cs.onSurfaceVariant
                    : cs.primary,
                size: 20,
              ),
            ),
        if (!search && !list)
          IconButton(
              key: const ValueKey('model-search'),
              onPressed: () => setState(() => view = _ModelView.search),
              tooltip: l.conversationSearch,
              icon: Icon(Icons.search, color: cs.primary, size: 20)),
        IconButton(
            onPressed: () => Navigator.pop(context),
            tooltip: l.actionClose,
            icon: Icon(Icons.close, color: cs.primary, size: 19)),
      ]),
      if (!search && !list)
        Row(children: [
          Expanded(
              child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    tab(null, l.chatFavorites),
                    for (final entry in providers.entries)
                      tab(entry.key, entry.value),
                  ]))),
          IconButton(
              onPressed: () => setState(() => view = _ModelView.providers),
              tooltip: l.chatAllProviders,
              icon: const Icon(Icons.expand_more)),
        ]),
      Divider(
          height: 10,
          thickness: .6,
          color: cs.outlineVariant.withValues(alpha: .65)),
      Flexible(
          child: list
              ? ListView(shrinkWrap: true, children: [
                  for (final entry in providers.entries)
                    ListTile(
                        title: ConstrainedText(entry.value, maxLines: 1),
                        selected: entry.key == provider,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        trailing: Icon(entry.key == provider
                            ? Icons.check
                            : Icons.chevron_right),
                        onTap: () => _browse(entry.key)),
                ])
              : visible.isEmpty
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                          starred ? l.chatNoFavorites : l.batchDlgNoMatches))
                  : starred
                      ? ReorderableListView.builder(
                          shrinkWrap: true,
                          buildDefaultDragHandles: false,
                          itemCount: visible.length,
                          itemBuilder: row,
                          onReorderItem: (from, to) {
                            final reordered = visible.map(_identity).toList();
                            reordered.insert(to, reordered.removeAt(from));
                            // Keep unavailable configurations in their slots until re-enabled.
                            var next = 0;
                            for (var i = 0; i < favorites.length; i++) {
                              if (byId.containsKey(favorites[i])) {
                                favorites[i] = reordered[next++];
                              }
                            }
                            _save();
                          })
                      : ListView.builder(
                          key: ValueKey((provider, query)),
                          shrinkWrap: true,
                          itemCount: visible.length,
                          itemBuilder: row)),
    ]);
  }
}
