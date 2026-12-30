part of 'chat_page.dart';

// ignore_for_file: invalid_use_of_protected_member

// The expanded assistant list previews exactly the topic a tap will open.
// Reading a topic does not change its modification date.
Conversation? _assistantTopic(List<Conversation> all, String assistantId,
    SharedPreferences? prefs, String? active) {
  final saved = prefs?.getString('chat_last_topic_$assistantId');
  // Background tasks can add topics without opening them. Never guess the
  // last open topic from list order when the saved one is absent or gone.
  final topics = all.where((c) => c.assistantId == assistantId);
  return topics.where((c) => c.id == active).firstOrNull ??
      topics.where((c) => c.id == saved).firstOrNull;
}

extension _ChatNavigation on _ChatPageState {
  void _closeDrawer() => _shellKey.currentState?.closeDrawer();

  Future<void> _newTopic(Assistant? assistant) async {
    final request = ++_switchRequest;
    final admission = _savingUserMessage;
    if (admission != null) await admission.future;
    if (!mounted || request != _switchRequest) return;
    _closeDrawer();
    ref.read(selectedAssistantIdProvider.notifier).state = assistant?.id;
    ref
        .read(conversationsProvider.notifier)
        .createConversation(assistantId: assistant?.id);
  }

  bool get _canRestoreTopic =>
      ChatTabVisibility.of(context) &&
      RootRouteVisibilityScope.of(context) &&
      ModalRoute.isCurrentOf(context) == true;

  Future<void> _switchAssistant(Assistant assistant,
      {bool automatic = false}) async {
    final request = ++_switchRequest;
    final previous = ref.read(activeConversationIdProvider);
    await ref.read(conversationsProvider.notifier).ready;
    final prefs = await SharedPreferences.getInstance();
    final admission = _savingUserMessage;
    if (admission != null) await admission.future;
    if (!mounted ||
        (automatic && !_canRestoreTopic) ||
        request != _switchRequest ||
        previous != ref.read(activeConversationIdProvider) ||
        !ref.read(assistantProvider).any((a) => a.id == assistant.id)) {
      return;
    }
    _closeDrawer();
    final all = ref.read(conversationsProvider);
    final current = all.where((c) => c.id == previous).firstOrNull;
    if (current?.assistantId == assistant.id) return;
    final target = _assistantTopic(all, assistant.id, prefs, previous);
    ref.read(selectedAssistantIdProvider.notifier).state = assistant.id;
    final notifier = ref.read(conversationsProvider.notifier);
    if (target == null) {
      notifier.createConversation(assistantId: assistant.id);
    } else {
      notifier.selectConversation(target.id);
    }
  }

  Future<void> _searchTopic(Conversation topic, Assistant? assistant) async {
    final request = ++_switchRequest;
    final admission = _savingUserMessage;
    if (admission != null) await admission.future;
    if (!mounted || request != _switchRequest) return;
    _closeDrawer();
    ref.read(selectedAssistantIdProvider.notifier).state = assistant?.id;
    ref.read(conversationsProvider.notifier).selectConversation(
          topic.id,
          bindIfUnassigned: assistant?.id,
        );
    if (!mounted ||
        request != _switchRequest ||
        ref.read(activeConversationIdProvider) != topic.id) {
      return;
    }
    setState(() {
      _isSearching = true;
      _searchMode = SearchMode.current;
      _searchQuery = '';
      _searchTextController.clear();
      _searchMatches.clear();
      _searchMatchFirstIndexByMessageId.clear();
      _currentMatchIndex = 0;
      _liveMarkdownSearchPreviews.clear();
      _pendingSearchScroll = null;
    });
  }

  Widget _buildChatShell(Widget page, Assistant? assistant) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 640;
      final previousCompact = _lastCompactSidebarLayout;
      _lastCompactSidebarLayout = compact;
      if (previousCompact == true && !compact && _compactSidebarShowsNames) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              _lastCompactSidebarLayout != false ||
              !_compactSidebarShowsNames) {
            return;
          }
          setState(() => _compactSidebarShowsNames = false);
        });
      }
      final panelWidth = (constraints.maxWidth - 32).clamp(200.0, 340.0);
      Widget sidebar() {
        final child = _ChatSidebar(
          rail: compact || _railVisible,
          topics: compact || _topicsVisible,
          compact: compact,
          topicWidth: (constraints.maxWidth * .28).clamp(220.0, 280.0),
          compactShowNames: _compactSidebarShowsNames,
          compactDrawerWidth: panelWidth,
          onNamesChanged: (visible) =>
              setState(() => _compactSidebarShowsNames = visible),
          assistant: assistant,
          onAssistant: _switchAssistant,
          onPreview: (visible) {
            _assistantPreviewVisible = visible;
            if (visible || _pendingReplyRead == null) return;
            // A preview may close while its sidebar is being removed. Retry
            // the visibility probe after the new layout or topic is ready.
            scheduleMicrotask(() {
              if (mounted &&
                  !_assistantPreviewVisible &&
                  _pendingReplyRead != null) {
                setState(() {});
              }
            });
          },
          onCreate: () => showCreateAssistantDialog(
            this.context,
            ref,
            onCreated: (created) => _switchAssistant(created),
          ),
          onMarket: () => showBuiltInPromptSelector(this.context, ref),
          onEdit: (a) => showAssistantFullEditDialog(this.context, ref, a),
          onDeleteAssistant: (a) =>
              showDeleteAssistantConfirmation(this.context, ref, a),
          onTopic: (topic) async {
            final request = ++_switchRequest;
            final admission = _savingUserMessage;
            if (admission != null) await admission.future;
            if (!mounted || request != _switchRequest) return;
            _closeDrawer();
            ref.read(selectedAssistantIdProvider.notifier).state =
                assistant?.id;
            ref
                .read(conversationsProvider.notifier)
                .selectConversation(topic.id, bindIfUnassigned: assistant?.id);
          },
          onSearchTopic: (topic) => _searchTopic(topic, assistant),
          onRenameTopic: _showRenameConversationDialog,
          onDeleteTopic: _confirmDeleteConversation,
          onNew: () => _newTopic(assistant),
          onClose: compact
              ? _closeDrawer
              : () => setState(() => _topicsVisible = false),
          onRail: () => setState(() => _railVisible = !_railVisible),
          manageTopics: () async {
            final admission = _savingUserMessage;
            if (admission != null) await admission.future;
            if (!context.mounted) return;
            _closeDrawer();
            ref.read(selectedAssistantIdProvider.notifier).state =
                assistant?.id;
            Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) =>
                        const TopicSelectionPage(returnToChat: true)));
          },
        );
        // Keep the focused search field mounted as the keyboard opens.
        return SingleChildScrollView(
            primary: false,
            child: SizedBox(
              height: constraints.maxHeight.clamp(320.0, double.infinity),
              child: child,
            ));
      }

      return Scaffold(
        key: _shellKey,
        // A drawer covers the reply without changing the current route.
        // Retry the visibility probe once it closes on the same topic.
        onDrawerChanged: (open) {
          if (!mounted) return;
          setState(() {
            if (!open) _compactSidebarShowsNames = false;
          });
          if (!open && _pendingReplyRead != null) setState(() {});
        },
        resizeToAvoidBottomInset: false,
        backgroundColor: cs.surfaceContainerLow,
        drawer: compact
            ? Drawer(
                width: panelWidth,
                shape: const RoundedRectangleBorder(),
                child: sidebar())
            : null,
        body: Row(children: [
          if (!compact && (_railVisible || _topicsVisible)) sidebar(),
          Expanded(key: const ValueKey('chat-pane'), child: page),
        ]),
      );
    });
  }

  void _toggleNavigation() {
    final scaffold = _shellKey.currentState!;
    if (scaffold.hasDrawer) {
      scaffold.openDrawer();
    } else {
      setState(() {
        if (!_topicsVisible) _railVisible = true;
        _topicsVisible = !_topicsVisible;
      });
    }
  }
}

class _ChatSidebar extends ConsumerStatefulWidget {
  const _ChatSidebar(
      {required this.rail,
      required this.topics,
      required this.compact,
      required this.topicWidth,
      required this.assistant,
      required this.onAssistant,
      required this.onPreview,
      required this.onNamesChanged,
      required this.compactShowNames,
      required this.compactDrawerWidth,
      required this.onCreate,
      required this.onMarket,
      required this.onEdit,
      required this.onDeleteAssistant,
      required this.onTopic,
      required this.onSearchTopic,
      required this.onRenameTopic,
      required this.onDeleteTopic,
      required this.onNew,
      required this.onClose,
      required this.onRail,
      required this.manageTopics});
  final bool rail, topics, compact;
  final double topicWidth;
  final Assistant? assistant;
  final ValueChanged<Assistant> onAssistant, onEdit;
  final ValueChanged<bool> onPreview;
  final ValueChanged<bool> onNamesChanged;
  final bool compactShowNames;
  final double compactDrawerWidth;
  final VoidCallback onCreate, onMarket;
  final ValueChanged<Assistant> onDeleteAssistant;
  final ValueChanged<Conversation> onTopic;
  final ValueChanged<Conversation> onSearchTopic;
  final ValueChanged<Conversation> onRenameTopic, onDeleteTopic;
  final VoidCallback onNew, onClose, onRail, manageTopics;
  @override
  ConsumerState<_ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends ConsumerState<_ChatSidebar> {
  void _openTopicActions(
      BuildContext context, Conversation topic, AppLocalizations l) {
    showContextualActionMenu(
      context: context,
      title: l.chatManageTopics,
      actions: [
        ContextualAction(
            icon: Icons.search,
            label: l.chatSearchMessages,
            onPressed: () => widget.onSearchTopic(topic)),
        ContextualAction(
            icon: Icons.edit_outlined,
            label: l.chatEditConversationTitle,
            onPressed: () => widget.onRenameTopic(topic)),
        ContextualAction(
            icon: topic.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
            label: topic.isPinned ? l.conversationUnpin : l.conversationPin,
            onPressed: () =>
                ref.read(conversationsProvider.notifier).togglePin(topic.id)),
        ContextualAction(
            icon: Icons.delete_outline,
            label: l.actionDelete,
            destructive: true,
            onPressed: () => widget.onDeleteTopic(topic)),
      ],
    );
  }

  void _openAssistantActions(Assistant assistant, AppLocalizations l) {
    showContextualActionMenu(
      context: context,
      title: assistant.name,
      mobileHorizontalInset: 16,
      actions: [
        ContextualAction(
            icon: Icons.edit_outlined,
            label: l.imagePreviewEdit,
            onPressed: () => widget.onEdit(assistant)),
        if (!assistant.official)
          ContextualAction(
              icon: Icons.delete_outline,
              label: l.fileManagerDelete,
              destructive: true,
              onPressed: () => widget.onDeleteAssistant(assistant)),
      ],
    );
  }

  SharedPreferences? _preferences;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) setState(() => _preferences = prefs);
    });
  }

  bool names = false;
  LocalHistoryEntry? _namesHistoryEntry;
  final _namesDismissController = OverlayPortalController();
  bool _disposing = false;
  double _namesScrimDragDistance = 0;
  bool _namesScrimSwipeHandled = false;
  // The names panel and topic list retain independent filters.
  final _topicSearch = TextEditingController();
  final _assistantSearch = TextEditingController();
  final _topicSearchFocus = FocusNode();
  final _assistantSearchFocus = FocusNode();
  final _topicHintStates = WidgetStatesController();
  final _assistantHintStates = WidgetStatesController();
  bool _topicSearching = false;
  bool _assistantSearching = false;
  OverlayEntry? preview;
  Timer? hover;
  @override
  void didUpdateWidget(_ChatSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.compact && !widget.compact) {
      // The native drawer is removed when the layout becomes wide. Remove its
      // temporary back/scrim layer after this frame without calling setState
      // on the parent during disposal.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _disposing = true;
        _removeNamesHistory();
        _disposing = false;
        if (widget.compactShowNames) widget.onNamesChanged(false);
      });
    }
    if (oldWidget.compactShowNames != widget.compactShowNames) {
      final visible = widget.compactShowNames;
      names = visible;
      if (!visible) {
        _topicSearchFocus.unfocus();
        _assistantSearchFocus.unfocus();
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.compactShowNames != visible) return;
        if (visible) {
          _installNamesHistory();
        } else {
          _removeNamesHistory();
        }
      });
    }
    if (oldWidget.assistant?.id != widget.assistant?.id ||
        oldWidget.topics != widget.topics) {
      _topicSearchFocus.unfocus();
      _topicSearch.clear();
      _topicSearching = false;
      if (oldWidget.assistant?.id != widget.assistant?.id) {
        _assistantSearchFocus.unfocus();
        _assistantSearch.clear();
        _assistantSearching = false;
      }
      names = false;
      if (widget.compact && widget.compactShowNames) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onNamesChanged(false);
        });
      }
    }
    if (!widget.rail) _hidePreview();
  }

  void _installNamesHistory() {
    if (_namesHistoryEntry != null) return;
    _namesHistoryEntry = LocalHistoryEntry(onRemove: () {
      _namesHistoryEntry = null;
      _removeNamesDismissLayer();
      if (mounted && !_disposing && widget.compactShowNames) {
        widget.onNamesChanged(false);
      }
    });
    ModalRoute.of(context)?.addLocalHistoryEntry(_namesHistoryEntry!);
    _namesDismissController.show();
  }

  void _removeNamesDismissLayer() {
    if (_namesDismissController.isShowing) _namesDismissController.hide();
  }

  void _removeNamesHistory() {
    final entry = _namesHistoryEntry;
    _namesHistoryEntry = null;
    entry?.remove();
    _removeNamesDismissLayer();
  }

  void _dismissNames() {
    final entry = _namesHistoryEntry;
    if (entry == null) {
      widget.onClose();
      return;
    }
    _namesHistoryEntry = null;
    entry.remove();
    _removeNamesDismissLayer();
  }

  void _hidePreview() {
    hover?.cancel();
    if (preview != null) widget.onPreview(false);
    preview?.remove();
    preview?.dispose();
    preview = null;
  }

  @override
  void dispose() {
    _disposing = true;
    _removeNamesHistory();
    _hidePreview();
    _topicSearch.dispose();
    _assistantSearch.dispose();
    _topicSearchFocus.dispose();
    _assistantSearchFocus.dispose();
    _topicHintStates.dispose();
    _assistantHintStates.dispose();
    super.dispose();
  }

  void _preview(BuildContext origin, Assistant assistant) {
    _hidePreview();
    final box = origin.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context);
    final position = box.localToGlobal(Offset.zero,
        ancestor: overlay.context.findRenderObject());
    final cs = Theme.of(context).colorScheme;

    preview = OverlayEntry(
        builder: (ctx) => IgnorePointer(
                child: Stack(children: [
              Positioned.fill(
                  child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
                      child: ColoredBox(
                          color: cs.surface.withValues(alpha: .36)))),
              Positioned.fill(
                  child: SafeArea(
                      minimum: const EdgeInsets.all(8),
                      child: CustomSingleChildLayout(
                          delegate: _PreviewLayout(position.dy -
                              MediaQuery.paddingOf(ctx)
                                  .top
                                  .clamp(8.0, double.infinity)),
                          child: Row(children: [
                            Material(
                                color: cs.surface,
                                elevation: 3,
                                borderRadius: BorderRadius.circular(14),
                                child: _emoji(assistant)),
                            const SizedBox(width: 12),
                            Flexible(
                                child: Material(
                                    color: cs.surface,
                                    elevation: 3,
                                    borderRadius: BorderRadius.circular(16),
                                    child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: ConstrainedText(assistant.name,
                                            maxLines: 2,
                                            style: Theme.of(ctx)
                                                .textTheme
                                                .titleMedium))))
                          ]))))
            ])));
    overlay.insert(preview!);
    widget.onPreview(true);
  }

  Widget _emoji(Assistant a, {double size = 48, double fontSize = 24}) =>
      SizedBox.square(
          dimension: size,
          child: Center(
              child: Text(a.emoji,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: fontSize))));

  Widget _navigationAction({
    required Key key,
    required Widget icon,
    required String label,
    required Color backgroundColor,
    required VoidCallback onPressed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(14),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              SizedBox(width: 48, height: 44, child: Center(child: icon)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: colorScheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    // MouseRegion.onExit is skipped if a hovered item is removed.
    ref.listen(assistantProvider, (_, __) => _hidePreview());
    final assistants = ref.watch(assistantProvider);
    final active = ref.watch(activeConversationIdProvider);
    final running = ref.watch(streamingConversationsProvider);
    final assistant = widget.assistant;
    final all = ref.watch(conversationsProvider);
    final topics = pinnedFirstStable(all
        .where((c) => c.assistantId == assistant?.id || c.assistantId == null)
        .toList());
    final loading = ref.watch(conversationsInitialLoadProvider).isLoading ||
        ref.watch(assistantInitialLoadProvider).isLoading;
    final today = DateUtils.dateOnly(DateTime.now());
    String section(Conversation topic) {
      if (topic.isPinned) return l.chatTopicsPinned;
      final day = topic.updatedAt.toLocal();
      if (DateUtils.isSameDay(today, day)) {
        return l.chatTopicsToday;
      }
      if (DateUtils.isSameDay(DateUtils.addDaysToDate(today, -1), day)) {
        return l.chatTopicsYesterday;
      }
      return MaterialLocalizations.of(context).formatShortDate(day);
    }

    String topicName(Conversation c) =>
        c.title.isEmpty ? l.conversationNew : c.title;
    final recent = {
      if (names)
        for (final a in assistants)
          a.id: _assistantTopic(all, a.id, _preferences, active)
    };
    final withHistory = {
      if (names)
        for (final topic in all) topic.assistantId
    };
    final showNames = names;
    final activeSearch = showNames ? _assistantSearch : _topicSearch;
    final activeHintStates =
        showNames ? _assistantHintStates : _topicHintStates;
    final searching = showNames ? _assistantSearching : _topicSearching;
    final query = activeSearch.text.trim().toLowerCase();
    final matches =
        assistants.where((a) => a.name.toLowerCase().contains(query)).toList();
    final filtered = topics
        .where((c) => topicName(c).toLowerCase().contains(query))
        .toList();
    void toggleNames() {
      _hidePreview();
      _topicSearchFocus.unfocus();
      _assistantSearchFocus.unfocus();
      setState(() => names = !showNames);
      if (widget.compact) widget.onNamesChanged(!showNames);
    }

    Widget railItem(Assistant a) => Builder(builder: (ctx) {
          final selected = assistant?.id == a.id;
          return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Semantics(
                label: a.name,
                selected: selected,
                button: true,
                child: MouseRegion(
                    onEnter: (_) {
                      _hidePreview();
                      hover = Timer(const Duration(milliseconds: 450), () {
                        if (ctx.mounted) _preview(ctx, a);
                      });
                    },
                    onExit: (_) => _hidePreview(),
                    child: GestureDetector(
                      onLongPressStart: (_) => _preview(ctx, a),
                      onLongPressEnd: (_) => _hidePreview(),
                      onLongPressCancel: _hidePreview,
                      child: Material(
                          color: selected ? cs.surface : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            key: ValueKey('rail-${a.id}'),
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              _hidePreview();
                              widget.onAssistant(a);
                            },
                            child: Stack(
                                alignment: AlignmentDirectional.centerStart,
                                children: [
                                  _emoji(a),
                                  if (selected)
                                    Container(
                                        width: 3, height: 23, color: cs.primary)
                                ]),
                          )),
                    )),
              ));
        });
    final body = Material(
        color:
            Color.alphaBlend(cs.onSurface.withValues(alpha: .025), cs.surface),
        child: Row(children: [
          if (widget.rail && !showNames)
            Container(
                width: 64,
                color: Color.alphaBlend(
                    cs.onSurface.withValues(alpha: .045), cs.surface),
                child: Column(children: [
                  Semantics(
                      expanded: showNames,
                      child: IconButton(
                          icon: const Icon(CupertinoIcons.sidebar_left),
                          tooltip: l.chatAssistantNames,
                          onPressed: toggleNames)),
                  Expanded(
                      child: ListView(
                          primary: false,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          children: [for (final a in assistants) railItem(a)])),
                  IconButton(
                      icon: const Icon(Icons.storefront),
                      tooltip: l.assistantMarketTooltip,
                      onPressed: widget.onMarket),
                  IconButton(
                      icon: const Icon(Icons.add),
                      tooltip: l.assistantCreateNew,
                      onPressed: widget.onCreate),
                ])),
          if (widget.topics || showNames)
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Column(children: [
                      Row(children: [
                        if (!widget.rail && !showNames)
                          Semantics(
                              expanded: false,
                              child: IconButton(
                                  onPressed: widget.onRail,
                                  tooltip: l.chatAssistantRail,
                                  icon:
                                      const Icon(CupertinoIcons.sidebar_left))),
                        Expanded(
                            child: Semantics(
                                expanded: showNames,
                                child: Tooltip(
                                    message: l.chatAssistantNames,
                                    child: TextButton(
                                        onPressed: toggleNames,
                                        child: Row(children: [
                                          Flexible(
                                              child: ConstrainedText(
                                                  showNames
                                                      ? l.chatAssistants
                                                      : assistant?.name ??
                                                          l
                                                              .assistantSelectionTitle,
                                                  maxLines: 1,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleSmall)),
                                          Icon(
                                              showNames
                                                  ? Icons.expand_less
                                                  : Icons.expand_more,
                                              size: 18)
                                        ]))))),
                        IconButton(
                            onPressed: showNames ? toggleNames : widget.onClose,
                            tooltip: l.actionClose,
                            icon: const Icon(Icons.close_rounded, size: 18))
                      ]),
                      Expanded(
                          child: AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 200),
                              reverseDuration:
                                  MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) {
                                final activeKey = PageStorageKey<String>(
                                    showNames
                                        ? 'chat-sidebar-assistant-names'
                                        : 'chat-sidebar-topics');
                                final activeChild = child.key == activeKey;
                                return IgnorePointer(
                                  ignoring: !activeChild,
                                  child: ExcludeSemantics(
                                    excluding: !activeChild,
                                    child: FadeTransition(
                                      opacity: animation,
                                      child: SlideTransition(
                                          position: Tween<Offset>(
                                            begin: Offset(
                                                showNames ? .06 : -.06, 0),
                                            end: Offset.zero,
                                          ).animate(animation),
                                          child: child),
                                    ),
                                  ),
                                );
                              },
                              child: ListView(
                                  key: PageStorageKey<String>(showNames
                                      ? 'chat-sidebar-assistant-names'
                                      : 'chat-sidebar-topics'),
                                  primary: false,
                                  children: [
                                    if (!searching)
                                      _navigationAction(
                                        key: const ValueKey(
                                            'chat-sidebar-search'),
                                        icon: const Icon(Icons.search_rounded,
                                            size: 18),
                                        label: l.conversationSearch,
                                        backgroundColor: cs.surface,
                                        onPressed: () {
                                          setState(() {
                                            if (showNames) {
                                              _assistantSearching = true;
                                            } else {
                                              _topicSearching = true;
                                            }
                                          });
                                          WidgetsBinding.instance
                                              .addPostFrameCallback((_) {
                                            if (!mounted || names != showNames)
                                              return;
                                            (showNames
                                                    ? _assistantSearchFocus
                                                    : _topicSearchFocus)
                                                .requestFocus();
                                          });
                                        },
                                      )
                                    else
                                      TextField(
                                          key: ValueKey(showNames),
                                          controller: activeSearch,
                                          focusNode: showNames
                                              ? _assistantSearchFocus
                                              : _topicSearchFocus,
                                          statesController: activeHintStates,
                                          onChanged: (_) => setState(() {}),
                                          decoration: InputDecoration(
                                              isDense: true,
                                              suffixIcon: IconButton(
                                                  icon: const Icon(
                                                      Icons.close_rounded),
                                                  tooltip: l.searchClose,
                                                  onPressed: () => setState(() {
                                                        (showNames
                                                                ? _assistantSearchFocus
                                                                : _topicSearchFocus)
                                                            .unfocus();
                                                        activeSearch.clear();
                                                        if (showNames) {
                                                          _assistantSearching =
                                                              false;
                                                        } else {
                                                          _topicSearching =
                                                              false;
                                                        }
                                                      })),
                                              hint: ConstrainedInputHint(
                                                  l.conversationSearch,
                                                  statesController:
                                                      activeHintStates),
                                              filled: true,
                                              fillColor: cs.surface,
                                              border: OutlineInputBorder(
                                                  borderSide: BorderSide.none,
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          14)))),
                                    if (!showNames) ...[
                                      const SizedBox(height: 4),
                                      _navigationAction(
                                        key: const ValueKey(
                                            'chat-sidebar-new-topic'),
                                        icon: Icon(CupertinoIcons.square_pencil,
                                            color: cs.primary, size: 19),
                                        label: l.topicSelectionNewTopic,
                                        backgroundColor: Colors.transparent,
                                        onPressed: widget.onNew,
                                      ),
                                    ],
                                    const SizedBox(height: 8),
                                    if (loading)
                                      Text(l.chatLoadingConversation)
                                    else if (showNames) ...[
                                      if (matches.isEmpty)
                                        Text(assistants.isEmpty
                                            ? l.assistantEmptyState
                                            : l.batchDlgNoMatches),
                                      for (final a in matches)
                                        CallbackShortcuts(
                                          bindings: {
                                            const SingleActivator(
                                                LogicalKeyboardKey
                                                    .contextMenu): () =>
                                                _openAssistantActions(a, l),
                                            const SingleActivator(
                                                    LogicalKeyboardKey.f10,
                                                    shift: true):
                                                () =>
                                                    _openAssistantActions(a, l),
                                          },
                                          child: GestureDetector(
                                            onSecondaryTap: () =>
                                                _openAssistantActions(a, l),
                                            child: ListTile(
                                              dense: true,
                                              contentPadding:
                                                  const EdgeInsetsDirectional
                                                      .only(start: 8, end: 4),
                                              horizontalTitleGap: 8,
                                              minLeadingWidth: 32,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          12)),
                                              selected: assistant?.id == a.id,
                                              selectedTileColor:
                                                  cs.primaryContainer,
                                              leading: _emoji(a,
                                                  size: 32, fontSize: 24),
                                              title: ConstrainedText(a.name,
                                                  maxLines: 2),
                                              subtitle: ConstrainedText(
                                                  recent[a.id] == null
                                                      ? withHistory
                                                              .contains(a.id)
                                                          ? l.topicSelectionNewTopic
                                                          : l.topicSelectionEmptyTitle
                                                      : topicName(recent[a.id]!),
                                                  maxLines: 1),
                                              trailing: SizedBox(
                                                width: 44,
                                                height: 44,
                                                child: IconButton(
                                                  tooltip:
                                                      l.assistantMoreActions,
                                                  icon: const Icon(
                                                      Icons.more_vert),
                                                  onPressed: () =>
                                                      _openAssistantActions(
                                                          a, l),
                                                ),
                                              ),
                                              onTap: () {
                                                toggleNames();
                                                widget.onAssistant(a);
                                              },
                                              onLongPress: () =>
                                                  widget.onEdit(a),
                                            ),
                                          ),
                                        )
                                    ] else ...[
                                      if (filtered.isEmpty)
                                        Text(
                                            topics.isEmpty
                                                ? l.topicSelectionEmptyTitle
                                                : l.conversationNoMatches,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall),
                                      for (final (i, c)
                                          in filtered.indexed) ...[
                                        if (i == 0 ||
                                            section(c) !=
                                                section(filtered[i - 1]))
                                          Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                      12, 12, 12, 4),
                                              child: ConstrainedText(section(c),
                                                  maxLines: 1,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                          color: cs
                                                              .onSurfaceVariant))),
                                        CallbackShortcuts(
                                          bindings: {
                                            const SingleActivator(
                                                LogicalKeyboardKey
                                                    .contextMenu): () =>
                                                _openTopicActions(
                                                    context, c, l),
                                            const SingleActivator(
                                                    LogicalKeyboardKey.f10,
                                                    shift: true):
                                                () => _openTopicActions(
                                                    context, c, l),
                                          },
                                          child: GestureDetector(
                                            onSecondaryTap: () =>
                                                _openTopicActions(
                                                    context, c, l),
                                            child: ListTile(
                                              dense: true,
                                              contentPadding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          12)),
                                              selected: active == c.id,
                                              selectedTileColor:
                                                  cs.surfaceContainerHighest,
                                              selectedColor: cs.onSurface,
                                              title: ConstrainedText(
                                                  c.title.isEmpty
                                                      ? l.conversationNew
                                                      : c.title,
                                                  maxLines: 1,
                                                  style: TextStyle(
                                                      fontWeight: active == c.id
                                                          ? FontWeight.bold
                                                          : FontWeight.normal)),
                                              onTap: () => widget.onTopic(c),
                                              onLongPress: () =>
                                                  _openTopicActions(
                                                      context, c, l),
                                              trailing: c.isPinned
                                                  ? const Icon(
                                                      Icons.push_pin_outlined,
                                                      size: 16)
                                                  : c.isUnread(
                                                          isRunning: running
                                                              .contains(c.id))
                                                      ? const Icon(Icons.circle,
                                                          size: 8)
                                                      : null,
                                            ),
                                          ),
                                        ),
                                      ]
                                    ]
                                  ]))),
                      Row(children: [
                        if (showNames)
                          IconButton(
                              icon: const Icon(Icons.add),
                              tooltip: l.assistantCreateNew,
                              onPressed: widget.onCreate),
                        if (!showNames)
                          Expanded(
                              child: TextButton(
                                  onPressed: widget.manageTopics,
                                  child: ConstrainedText(l.conversationsTitle,
                                      maxLines: 1))),
                        if (showNames)
                          IconButton(
                              onPressed: widget.onMarket,
                              tooltip: l.assistantMarketTooltip,
                              icon: const Icon(Icons.storefront_outlined)),
                      ])
                    ])))
        ]));
    final panel = IconButtonTheme(
        data: IconButtonThemeData(
            style: IconButton.styleFrom(
                iconSize: 20, foregroundColor: cs.primary)),
        child: body);
    // Keep the dismiss scrim inside this route's overlay order. A standalone
    // OverlayEntry can sit above later dialogs and intercept their actions.
    final namesDismissPortal = OverlayPortal(
      controller: _namesDismissController,
      overlayChildBuilder: (context) => PositionedDirectional(
        start: widget.compactDrawerWidth,
        top: 0,
        bottom: 0,
        end: 0,
        child: GestureDetector(
          key: const ValueKey('chat-sidebar-scrim'),
          behavior: HitTestBehavior.translucent,
          onTap: _dismissNames,
          onHorizontalDragStart: (_) {
            _namesScrimDragDistance = 0;
            _namesScrimSwipeHandled = false;
          },
          onHorizontalDragUpdate: (details) {
            _namesScrimDragDistance += details.primaryDelta ?? 0;
            final closesDrawer = Directionality.of(context) == TextDirection.ltr
                ? _namesScrimDragDistance < -72
                : _namesScrimDragDistance > 72;
            if (closesDrawer && !_namesScrimSwipeHandled) {
              _namesScrimSwipeHandled = true;
              widget.onClose();
            }
          },
          child: const ColoredBox(color: Colors.transparent),
        ),
      ),
      child: panel,
    );
    if (widget.compact) return namesDismissPortal;
    // Opening names temporarily expands the rail without changing the user's
    // topic visibility preference. Closing or selecting restores its width.
    return SizedBox(
      width: (widget.rail ? 64.0 : 0) +
          (widget.topics || showNames ? widget.topicWidth : 0),
      child: namesDismissPortal,
    );
  }
}

// The name can occupy several times its nominal height at large text scales.
// Position after layout so even the bottom rail item has room for both lines.
class _PreviewLayout extends SingleChildLayoutDelegate {
  const _PreviewLayout(this.top);
  final double top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.copyWith(minHeight: 0);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(0, top.clamp(0.0, size.height - childSize.height));

  @override
  bool shouldRelayout(_PreviewLayout oldDelegate) => top != oldDelegate.top;
}
