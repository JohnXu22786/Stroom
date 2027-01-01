part of 'chat_page.dart';

// ignore_for_file: invalid_use_of_protected_member

// The expanded assistant list previews exactly the topic a tap will open.
// Reading a topic does not change its modification date.
Conversation? _assistantTopic(
  List<Conversation> all,
  String assistantId,
  SharedPreferences? prefs,
  String? active,
) {
  final saved = prefs?.getString('chat_last_topic_$assistantId');
  // Background tasks can add topics without opening them. Never guess the
  // last open topic from list order when the saved one is absent or gone.
  final topics = all.where((c) => c.assistantId == assistantId);
  return topics.where((c) => c.id == active).firstOrNull ??
      topics.where((c) => c.id == saved).firstOrNull;
}

extension _ChatNavigation on _ChatPageState {
  void _closeDrawer() => _shellKey.currentState?.closeDrawer();

  void _setDrawerBottomNavigationBarrier(bool open) {
    if (!open) {
      _drawerNavigationController?.unregister(this);
      _drawerNavigationController = null;
      return;
    }
    if (!mounted) return;
    final controller = HomeNavigationModalScope.maybeOf(context);
    if (controller == null) return;
    _drawerNavigationController = controller;
    controller.register(
      this,
      HomeNavigationTapBlocker(
        label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
        onDismiss: _closeDrawer,
        scrimColor: Colors.black54,
        onSwipeDismiss: _closeDrawer,
      ),
    );
  }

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

  Future<void> _switchAssistant(
    Assistant assistant, {
    bool automatic = false,
  }) async {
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
    ref
        .read(conversationsProvider.notifier)
        .selectConversation(topic.id, bindIfUnassigned: assistant?.id);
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 640;
        final previousCompact = _lastCompactSidebarLayout;
        _lastCompactSidebarLayout = compact;
        if (previousCompact == true && !compact) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _lastCompactSidebarLayout != false) return;
            _setDrawerBottomNavigationBarrier(false);
            if (_compactSidebarShowsNames.value) {
              _compactSidebarShowsNames.value = false;
            }
          });
        }
        final panelWidth = (constraints.maxWidth - 32).clamp(200.0, 340.0);
        final wideSidebarWidth =
            64.0 + (constraints.maxWidth * .28).clamp(220.0, 280.0);
        Widget sidebar({bool expanded = false}) {
          final child = _ChatSidebar(
            key: compact ? _compactSidebarKey : null,
            compact: compact,
            topicWidth: (constraints.maxWidth * .28).clamp(220.0, 280.0),
            compactShowNames: expanded,
            compactDrawerWidth: panelWidth,
            onNamesChanged: (visible) =>
                _compactSidebarShowsNames.value = visible,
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
            onMarket: () => showBuiltInPromptSelector(
              this.context,
              ref,
              onGoToChat: (assistant) => _switchAssistant(assistant),
            ),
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
              ref.read(conversationsProvider.notifier).selectConversation(
                    topic.id,
                    bindIfUnassigned: assistant?.id,
                  );
            },
            onSearchTopic: (topic) => _searchTopic(topic, assistant),
            onRenameTopic: _showRenameConversationDialog,
            onDeleteTopic: _confirmDeleteConversation,
            onNew: () => _newTopic(assistant),
            onClose: compact
                ? _closeDrawer
                : () => setState(() => _sidebarVisible = false),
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
                  builder: (_) => const TopicSelectionPage(returnToChat: true),
                ),
              );
            },
          );
          // Keep the focused search field mounted as the keyboard opens.
          return SingleChildScrollView(
            primary: false,
            child: SizedBox(
              height: constraints.maxHeight.clamp(320.0, double.infinity),
              child: child,
            ),
          );
        }

        return Scaffold(
          key: _shellKey,
          // A drawer covers the reply without changing the current route.
          // Retry the visibility probe once it closes on the same topic.
          onDrawerChanged: (open) {
            if (!mounted) return;
            _setDrawerBottomNavigationBarrier(open);
            if (!open) {
              _compactSidebarKey.currentState?._hidePreview();
              _compactSidebarShowsNames.value = false;
            }
            if (!open && _pendingReplyRead != null) setState(() {});
          },
          resizeToAvoidBottomInset: false,
          backgroundColor: cs.surfaceContainerLow,
          drawer: compact
              ? Drawer(
                  width: panelWidth,
                  shape: const RoundedRectangleBorder(),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _compactSidebarShowsNames,
                    builder: (_, expanded, child) =>
                        sidebar(expanded: expanded),
                  ),
                )
              : null,
          body: Row(
            children: [
              if (!compact)
                _WideSidebarMotion(
                  width: wideSidebarWidth,
                  open: _sidebarVisible,
                  animate: !MediaQuery.disableAnimationsOf(context),
                  child: sidebar(),
                ),
              Expanded(key: const ValueKey('chat-pane'), child: page),
            ],
          ),
        );
      },
    );
  }

  void _toggleNavigation() {
    final scaffold = _shellKey.currentState!;
    if (scaffold.hasDrawer) {
      scaffold.openDrawer();
    } else {
      setState(() => _sidebarVisible = !_sidebarVisible);
    }
  }
}

class _WideSidebarMotion extends StatefulWidget {
  const _WideSidebarMotion({
    required this.width,
    required this.open,
    required this.animate,
    required this.child,
  });

  final double width;
  final bool open;
  final bool animate;
  final Widget child;

  @override
  State<_WideSidebarMotion> createState() => _WideSidebarMotionState();
}

class _WideSidebarMotionState extends State<_WideSidebarMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: widget.open ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant _WideSidebarMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.open != widget.open || oldWidget.animate != widget.animate) {
      _controller.duration =
          widget.animate ? const Duration(milliseconds: 250) : Duration.zero;
      _controller.animateTo(widget.open ? 1 : 0, curve: Curves.easeInOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final progress = _controller.value;
          return SizedBox(
            key: const ValueKey('chat-sidebar-width-motion'),
            width: widget.width * progress,
            child: ClipRect(
              child: progress <= 0
                  ? const SizedBox.shrink()
                  : OverflowBox(
                      alignment: AlignmentDirectional.centerStart,
                      minWidth: widget.width,
                      maxWidth: widget.width,
                      child: IgnorePointer(
                        ignoring: !widget.open,
                        child: ExcludeFocus(
                          excluding: !widget.open,
                          child: ExcludeSemantics(
                            excluding: !widget.open,
                            child: child,
                          ),
                        ),
                      ),
                    ),
            ),
          );
        },
      );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

class _ChatSidebar extends ConsumerStatefulWidget {
  const _ChatSidebar({
    super.key,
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
    required this.manageTopics,
  });
  final bool compact;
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
  final VoidCallback onNew, onClose, manageTopics;
  @override
  ConsumerState<_ChatSidebar> createState() => _ChatSidebarState();
}

class _ChatSidebarState extends ConsumerState<_ChatSidebar> {
  void _openTopicActions(
    BuildContext context,
    Conversation topic,
    AppLocalizations l,
  ) {
    showContextualActionMenu(
      context: context,
      title: l.chatManageTopics,
      actions: [
        ContextualAction(
          icon: Icons.search,
          label: l.chatSearchMessages,
          onPressed: () => widget.onSearchTopic(topic),
        ),
        ContextualAction(
          icon: Icons.edit_outlined,
          label: l.chatEditConversationTitle,
          onPressed: () => widget.onRenameTopic(topic),
        ),
        ContextualAction(
          icon: topic.isPinned ? Icons.push_pin_outlined : Icons.push_pin,
          label: topic.isPinned ? l.conversationUnpin : l.conversationPin,
          onPressed: () =>
              ref.read(conversationsProvider.notifier).togglePin(topic.id),
        ),
        ContextualAction(
          icon: Icons.delete_outline,
          label: l.actionDelete,
          destructive: true,
          onPressed: () => widget.onDeleteTopic(topic),
        ),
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
          onPressed: () => widget.onEdit(assistant),
        ),
        ContextualAction(
          icon: Icons.delete_outline,
          label: l.fileManagerDelete,
          destructive: true,
          onPressed: () => widget.onDeleteAssistant(assistant),
        ),
      ],
    );
  }

  void _openAssistantDetails(
    BuildContext anchor,
    Assistant assistant,
    AppLocalizations l,
  ) {
    final box = anchor.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final bottomRight = box.localToGlobal(
      box.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    final availableWidth = widget.compact
        ? widget.compactDrawerWidth - 64 - 24
        : (MediaQuery.sizeOf(context).width * .28).clamp(220.0, 280.0) - 16;
    final detailWidth = availableWidth.clamp(176.0, 264.0);
    final detailHeight = (overlay.size.height - bottomRight.dy - 24).clamp(
      120.0,
      420.0,
    );
    showMenu<void>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(topLeft.dx, bottomRight.dy + 4, box.size.width, 0),
        Offset.zero & overlay.size,
      ),
      constraints: BoxConstraints(minWidth: detailWidth, maxWidth: detailWidth),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      items: [
        PopupMenuItem<void>(
          height: 0,
          onTap: () {},
          padding: EdgeInsets.zero,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: detailHeight),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 10, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _emoji(assistant, size: 28, fontSize: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            assistant.name,
                            style: Theme.of(context).textTheme.titleSmall,
                            softWrap: true,
                          ),
                        ),
                        IconButton(
                          tooltip: l.actionClose,
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    if (assistant.description.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        assistant.description,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onEdit(assistant);
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(l.assistantEditTitle),
                    ),
                    if (assistant.remoteAssistantId != null ||
                        assistant.official) ...[
                      const SizedBox(height: 4),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: AssistantUpdateService.isSubscribed(assistant),
                        title: Text(l.assistantUpdateSubscription),
                        onChanged: (enabled) async {
                          Navigator.of(context).pop();
                          final saved = await ref
                              .read(assistantProvider.notifier)
                              .setRemoteUpdatePolicy(
                                assistant.id,
                                enabled ? 'notify' : 'off',
                              );
                          if (!mounted || saved) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                l.assistantUpdatePreferenceSaveFailed,
                              ),
                            ),
                          );
                        },
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          unawaited(
                            AssistantEntryUpdate(
                              context,
                              ref,
                            ).check(assistant, manual: true),
                          );
                        },
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(l.assistantCheckForUpdates),
                      ),
                      if (assistant.previousPrompt != null)
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.of(context).pop();
                            final saved = await ref
                                .read(assistantProvider.notifier)
                                .restoreRemoteAssistant(assistant.id);
                            if (!mounted) return;
                            if (!saved) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(l.assistantRestoreSaveFailed),
                                ),
                              );
                              return;
                            }
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  l.assistantPreviousVersionRestored,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.undo, size: 18),
                          label: Text(l.assistantRestorePreviousVersion),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  SharedPreferences? _preferences;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      _preferences = prefs;
      // Only the assistant subtitles read preferences. Do not rebuild the
      // topic list during the first frames of a native drawer opening.
      if (names) setState(() {});
    });
  }

  bool names = false;
  // Reset the departing buttons' ink on their next visit, without remounting
  // the list or interrupting a reversal before the panel has settled.
  final _headerKeys = <bool, Key>{};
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
  GlobalKey<_SidebarAssistantHoldOverlayState> _previewKey =
      GlobalKey<_SidebarAssistantHoldOverlayState>();
  Timer? hover;
  Timer? holdTimer;
  int? holdPointer;
  PointerDeviceKind? holdKind;
  Offset? holdOrigin;
  bool holdOpened = false;
  bool previewPinned = false;
  bool hoverPreview = false;
  bool consumeHoldReleaseTap = false;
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
    if (oldWidget.assistant?.id != widget.assistant?.id) {
      _topicSearchFocus.unfocus();
      _topicSearch.clear();
      _topicSearching = false;
      _assistantSearchFocus.unfocus();
      _assistantSearch.clear();
      _assistantSearching = false;
      names = false;
      if (widget.compact && widget.compactShowNames) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onNamesChanged(false);
        });
      }
    }
  }

  void _installNamesHistory() {
    if (_namesHistoryEntry != null) return;
    // Match DrawerController: this nested back step has no app-bar button.
    // Otherwise every toggle invalidates the entire route on the next frame.
    _namesHistoryEntry = LocalHistoryEntry(
      impliesAppBarDismissal: false,
      onRemove: () {
        _namesHistoryEntry = null;
        _removeNamesDismissLayer();
        if (mounted && !_disposing && widget.compactShowNames) {
          widget.onNamesChanged(false);
        }
      },
    );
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

  void _hidePreview({bool animate = true}) {
    hover?.cancel();
    holdTimer?.cancel();
    holdTimer = null;
    holdPointer = null;
    holdKind = null;
    holdOrigin = null;
    holdOpened = false;
    previewPinned = false;
    hoverPreview = false;
    consumeHoldReleaseTap = false;
    if (preview != null) widget.onPreview(false);
    final oldPreview = preview;
    if (animate && oldPreview != null && _previewKey.currentState != null) {
      _previewKey.currentState!.dismiss(() {
        oldPreview.remove();
        oldPreview.dispose();
      });
    } else {
      oldPreview?.remove();
      oldPreview?.dispose();
    }
    preview = null;
  }

  @override
  void dispose() {
    _disposing = true;
    _removeNamesHistory();
    _hidePreview(animate: false);
    _topicSearch.dispose();
    _assistantSearch.dispose();
    _topicSearchFocus.dispose();
    _assistantSearchFocus.dispose();
    _topicHintStates.dispose();
    _assistantHintStates.dispose();
    super.dispose();
  }

  void _preview(
    BuildContext origin,
    Assistant assistant, {
    bool pinned = false,
    bool animateHold = false,
    Offset? anchor,
  }) {
    _hidePreview();
    final box = origin.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context);
    final position = box.localToGlobal(
      Offset.zero,
      ancestor: overlay.context.findRenderObject(),
    );
    final avatarCenter = anchor ?? position + const Offset(24, 24);
    _previewKey = GlobalKey<_SidebarAssistantHoldOverlayState>();
    previewPinned = pinned;
    hoverPreview = !pinned && !animateHold;
    preview = OverlayEntry(
      builder: (ctx) => _SidebarAssistantHoldOverlay(
        key: _previewKey,
        assistant: assistant,
        top: avatarCenter.dy -
            24 -
            MediaQuery.paddingOf(ctx).top.clamp(8.0, double.infinity),
        left: avatarCenter.dx -
            24 -
            MediaQuery.paddingOf(ctx).left.clamp(8.0, double.infinity),
        direction: Directionality.of(ctx),
        opening: animateHold,
        dismissOnTap: pinned || (animateHold && previewPinned),
        onDismiss: () {
          consumeHoldReleaseTap = false;
          _hidePreview();
        },
        emojiBuilder: _emoji,
      ),
    );
    overlay.insert(preview!);
    widget.onPreview(true);
  }

  void _startHold(
    BuildContext origin,
    Assistant assistant,
    PointerDownEvent event,
  ) {
    final supportsHold = event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus ||
        (event.kind == PointerDeviceKind.mouse && event.buttons == 1);
    if (!supportsHold) {
      if (previewPinned) _hidePreview();
      return;
    }
    if (previewPinned) {
      _hidePreview();
      return;
    }
    _preview(origin, assistant, animateHold: true, anchor: event.position);
    holdPointer = event.pointer;
    holdKind = event.kind;
    holdOrigin = event.position;
    holdOpened = false;
    holdTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || holdPointer != event.pointer) return;
      holdOpened = true;
      previewPinned = true;
      _previewKey.currentState?.open();
      preview?.markNeedsBuild();
    });
  }

  void _moveHold(PointerMoveEvent event) {
    if (holdPointer != event.pointer || holdOrigin == null) return;
    if ((event.position - holdOrigin!).distance > 18) {
      _hidePreview();
    }
  }

  void _endHold(PointerEvent event) {
    if (holdPointer != event.pointer) return;
    holdTimer?.cancel();
    holdTimer = null;
    holdPointer = null;
    holdKind = null;
    holdOrigin = null;
    if (holdOpened) {
      // A completed touch hold stays visible after release. The next tap is
      // consumed by the overlay and dismisses the tag.
      consumeHoldReleaseTap = true;
      holdOpened = false;
    } else {
      _hidePreview();
    }
  }

  Widget _emoji(Assistant a, {double size = 48, double fontSize = 24}) =>
      SizedBox.square(
        dimension: size,
        child: Center(
          child: Text(
            a.emoji,
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: fontSize),
          ),
        ),
      );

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
    ref.listen(assistantProvider, (_, _) => _hidePreview());
    final assistants = ref.watch(assistantProvider);
    final active = ref.watch(activeConversationIdProvider);
    final running = ref.watch(streamingConversationsProvider);
    final assistant = widget.assistant;
    final all = ref.watch(conversationsProvider);
    final loading = ref.watch(conversationsInitialLoadProvider).isLoading ||
        ref.watch(assistantInitialLoadProvider).isLoading;
    Widget buildPanel(bool showNames) => _buildPanel(
          showNames: showNames,
          l: l,
          cs: cs,
          assistants: assistants,
          active: active,
          running: running,
          assistant: assistant,
          all: all,
          loading: loading,
        );

    final showNames = names;
    final panel = _SidebarPanelMotion(
      onParked: (names) => _headerKeys[names] = UniqueKey(),
      names: showNames,
      animate: !MediaQuery.disableAnimationsOf(context),
      background: Color.alphaBlend(
        cs.onSurface.withValues(alpha: .025),
        cs.surface,
      ),
      compact: widget.compact,
      prepareNames: () => buildPanel(true),
      child: buildPanel(showNames),
    );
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
    return SizedBox(width: 64 + widget.topicWidth, child: namesDismissPortal);
  }

  Widget _buildPanel({
    required bool showNames,
    required AppLocalizations l,
    required ColorScheme cs,
    required List<Assistant> assistants,
    required String? active,
    required Set<String> running,
    required Assistant? assistant,
    required List<Conversation> all,
    required bool loading,
  }) {
    final topics = showNames
        ? const <Conversation>[]
        : pinnedFirstStable(
            all
                .where(
                  (c) =>
                      c.assistantId == assistant?.id || c.assistantId == null,
                )
                .toList(),
          );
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
    // Find active/saved topics in one pass instead of scanning the entire
    // history twice per assistant. Never substitute an arbitrary recent topic.
    final recent = <String, Conversation>{};
    final withHistory = <String>{};
    if (showNames) {
      final saved = {
        for (final a in assistants)
          a.id: _preferences?.getString('chat_last_topic_${a.id}'),
      };
      for (final topic in all) {
        final id = topic.assistantId;
        if (id == null) continue;
        withHistory.add(id);
        if (topic.id == active) {
          recent[id] = topic;
        } else if (topic.id == saved[id]) {
          recent.putIfAbsent(id, () => topic);
        }
      }
    }
    final activeSearch = showNames ? _assistantSearch : _topicSearch;
    final activeHintStates =
        showNames ? _assistantHintStates : _topicHintStates;
    final searching = showNames ? _assistantSearching : _topicSearching;
    final query = activeSearch.text.trim().toLowerCase();
    final matches =
        assistants.where((a) => a.name.toLowerCase().contains(query)).toList();
    final filtered = query.isEmpty
        ? topics
        : topics
            .where((c) => topicName(c).toLowerCase().contains(query))
            .toList();
    void toggleNames() {
      _hidePreview();
      _topicSearchFocus.unfocus();
      _assistantSearchFocus.unfocus();
      setState(() => names = !showNames);
      if (widget.compact) widget.onNamesChanged(!showNames);
    }

    Widget railItem(Assistant a) => Builder(
          builder: (ctx) {
            final selected = assistant?.id == a.id;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Semantics(
                label: a.name,
                selected: selected,
                button: true,
                child: MouseRegion(
                  onEnter: (event) {
                    if (event.kind != PointerDeviceKind.mouse) return;
                    final anchor = event.position;
                    if (!previewPinned) _hidePreview();
                    hover = Timer(const Duration(milliseconds: 450), () {
                      if (ctx.mounted && !previewPinned) {
                        _preview(ctx, a, anchor: anchor);
                      }
                    });
                  },
                  onExit: (_) {
                    hover?.cancel();
                    hover = null;
                    if (holdKind == PointerDeviceKind.mouse && !holdOpened) {
                      _hidePreview();
                    } else if (hoverPreview) {
                      _hidePreview();
                    }
                  },
                  child: Listener(
                    onPointerDown: (event) => _startHold(ctx, a, event),
                    onPointerMove: _moveHold,
                    onPointerUp: _endHold,
                    onPointerCancel: (event) {
                      if (holdPointer == event.pointer) _hidePreview();
                    },
                    child: Material(
                      color: selected ? cs.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: ValueKey('rail-${a.id}'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          if (consumeHoldReleaseTap) {
                            consumeHoldReleaseTap = false;
                            return;
                          }
                          if (previewPinned) {
                            _hidePreview();
                            return;
                          }
                          _hidePreview();
                          widget.onAssistant(a);
                        },
                        child: Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [
                            _emoji(a),
                            if (selected)
                              Container(
                                  width: 3, height: 23, color: cs.primary),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
    Widget assistantRow(Assistant a) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
                _openAssistantActions(a, l),
            const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
                _openAssistantActions(a, l),
          },
          child: GestureDetector(
            onSecondaryTap: () => _openAssistantActions(a, l),
            child: ListTile(
              dense: true,
              contentPadding:
                  const EdgeInsetsDirectional.only(start: 8, end: 4),
              horizontalTitleGap: 8,
              minLeadingWidth: 32,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              selected: assistant?.id == a.id,
              selectedTileColor: cs.primaryContainer,
              leading: _emoji(a, size: 32, fontSize: 24),
              title: ConstrainedText(a.name, maxLines: 2),
              subtitle: ConstrainedText(
                recent[a.id] == null
                    ? withHistory.contains(a.id)
                        ? l.topicSelectionNewTopic
                        : l.topicSelectionEmptyTitle
                    : topicName(recent[a.id]!),
                maxLines: 1,
              ),
              trailing: SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  tooltip: l.assistantMoreActions,
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => _openAssistantActions(a, l),
                ),
              ),
              onTap: () {
                toggleNames();
                widget.onAssistant(a);
              },
              onLongPress: () => widget.onEdit(a),
            ),
          ),
        );

    Widget panelList() {
      final prefix = <Widget>[
        if (!searching)
          _navigationAction(
            key: const ValueKey('chat-sidebar-search'),
            icon: const Icon(Icons.search_rounded, size: 18),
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
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted || names != showNames) return;
                (showNames ? _assistantSearchFocus : _topicSearchFocus)
                    .requestFocus();
              });
            },
          )
        else
          TextField(
            key: ValueKey(showNames),
            controller: activeSearch,
            focusNode: showNames ? _assistantSearchFocus : _topicSearchFocus,
            statesController: activeHintStates,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              isDense: true,
              suffixIcon: IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: l.searchClose,
                onPressed: () => setState(() {
                  (showNames ? _assistantSearchFocus : _topicSearchFocus)
                      .unfocus();
                  activeSearch.clear();
                  if (showNames) {
                    _assistantSearching = false;
                  } else {
                    _topicSearching = false;
                  }
                }),
              ),
              hint: ConstrainedInputHint(
                l.conversationSearch,
                statesController: activeHintStates,
              ),
              filled: true,
              fillColor: cs.surface,
              border: OutlineInputBorder(
                borderSide: BorderSide.none,
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        if (!showNames) ...[
          const SizedBox(height: 4),
          _navigationAction(
            key: const ValueKey('chat-sidebar-new-topic'),
            icon: Icon(
              CupertinoIcons.square_pencil,
              color: cs.primary,
              size: 19,
            ),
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
            Text(
              assistants.isEmpty ? l.assistantEmptyState : l.batchDlgNoMatches,
            ),
        ] else ...[
          if (filtered.isEmpty)
            Text(
              topics.isEmpty
                  ? l.topicSelectionEmptyTitle
                  : l.conversationNoMatches,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ];
      final count =
          loading ? 0 : (showNames ? matches.length : filtered.length);
      return ListView.builder(
        key: PageStorageKey<String>(
          showNames ? 'chat-sidebar-assistant-names' : 'chat-sidebar-topics',
        ),
        primary: false,
        // Keep about two rows ahead without laying out a long offscreen tail
        // when restoring the list during the reverse transition.
        scrollCacheExtent: const ScrollCacheExtent.pixels(96),
        itemCount: prefix.length + count,
        itemBuilder: (context, index) {
          if (index < prefix.length) return prefix[index];
          final i = index - prefix.length;
          if (showNames) return assistantRow(matches[i]);
          final c = filtered[i];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (i == 0 || section(c) != section(filtered[i - 1]))
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: ConstrainedText(
                    section(c),
                    maxLines: 1,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
                      _openTopicActions(context, c, l),
                  const SingleActivator(
                    LogicalKeyboardKey.f10,
                    shift: true,
                  ): () => _openTopicActions(context, c, l),
                },
                child: GestureDetector(
                  onSecondaryTap: () => _openTopicActions(context, c, l),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: active == c.id,
                    selectedTileColor: cs.surfaceContainerHighest,
                    selectedColor: cs.onSurface,
                    title: ConstrainedText(
                      c.title.isEmpty ? l.conversationNew : c.title,
                      maxLines: 1,
                      style: TextStyle(
                        fontWeight: active == c.id
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                    onTap: () => widget.onTopic(c),
                    onLongPress: () => _openTopicActions(context, c, l),
                    trailing: c.isPinned
                        ? const Icon(Icons.push_pin_outlined, size: 16)
                        : c.isUnread(isRunning: running.contains(c.id))
                            ? const Icon(Icons.circle, size: 8)
                            : null,
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    Widget namesEntry(Widget button) {
      if (showNames || widget.compact) return button;
      return Builder(
        builder: (context) {
          final motion =
              context.findAncestorStateOfType<_SidebarPanelMotionState>();
          return MouseRegion(
            onEnter: (_) => motion?.scheduleWarmup(),
            onExit: (_) => motion?.cancelWarmup(),
            child: button,
          );
        },
      );
    }

    final body = Material(
      color: Color.alphaBlend(cs.onSurface.withValues(alpha: .025), cs.surface),
      child: Row(
        children: [
          if (!showNames)
            Container(
              width: 64,
              color: Color.alphaBlend(
                cs.onSurface.withValues(alpha: .045),
                cs.surface,
              ),
              child: Column(
                children: [
                  Semantics(
                    key: _headerKeys[false],
                    expanded: showNames,
                    child: namesEntry(
                      IconButton(
                        icon: const Icon(CupertinoIcons.sidebar_left),
                        tooltip: l.chatAssistantNames,
                        onPressed: toggleNames,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      primary: false,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      children: [for (final a in assistants) railItem(a)],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.storefront),
                    tooltip: l.assistantMarketTooltip,
                    onPressed: widget.onMarket,
                  ),
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: l.assistantCreateNew,
                    onPressed: widget.onCreate,
                  ),
                ],
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                children: [
                  Row(
                    key: _headerKeys[showNames],
                    children: [
                      if (showNames)
                        Semantics(
                          button: true,
                          expanded: true,
                          label: l.actionBack,
                          child: IconButton(
                            tooltip: l.actionBack,
                            onPressed: toggleNames,
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                        ),
                      Expanded(
                        child: Semantics(
                          expanded: showNames,
                          child: showNames
                              ? Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: ConstrainedText(
                                    l.chatAssistants,
                                    maxLines: 1,
                                    style:
                                        Theme.of(context).textTheme.titleSmall,
                                  ),
                                )
                              : Builder(
                                  builder: (anchor) => TextButton(
                                    onPressed: () {
                                      if (assistant == null) {
                                        toggleNames();
                                      } else {
                                        _openAssistantDetails(
                                          anchor,
                                          assistant,
                                          l,
                                        );
                                      }
                                    },
                                    onLongPress: assistant == null
                                        ? null
                                        : () => widget.onEdit(assistant),
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: ConstrainedText(
                                            assistant?.name ??
                                                l.assistantSelectionTitle,
                                            maxLines: 1,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall,
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_right,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      if (!showNames)
                        IconButton(
                          onPressed: widget.onClose,
                          tooltip: l.actionClose,
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                    ],
                  ),
                  Expanded(child: panelList()),
                  Row(
                    children: [
                      if (showNames)
                        IconButton(
                          icon: const Icon(Icons.add),
                          tooltip: l.assistantCreateNew,
                          onPressed: widget.onCreate,
                        ),
                      if (!showNames)
                        Expanded(
                          child: TextButton(
                            onPressed: widget.manageTopics,
                            child: ConstrainedText(
                              l.conversationsTitle,
                              maxLines: 1,
                            ),
                          ),
                        ),
                      if (showNames)
                        IconButton(
                          onPressed: widget.onMarket,
                          tooltip: l.assistantMarketTooltip,
                          icon: const Icon(Icons.storefront_outlined),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(iconSize: 20, foregroundColor: cs.primary),
      ),
      child: body,
    );
  }
}

/// Both layouts keep their final width. Slide an opaque panel over the topics so
/// unrelated lines of text never overlap. Zero is topics, one is assistants.
class _SidebarPanelMotion extends StatefulWidget {
  const _SidebarPanelMotion({
    required this.onParked,
    required this.prepareNames,
    required this.compact,
    required this.names,
    required this.animate,
    required this.background,
    required this.child,
  });
  final ValueChanged<bool> onParked;
  final Widget Function() prepareNames;
  final bool compact;
  final bool names;
  final bool animate;
  final Color background;
  final Widget child;

  @override
  State<_SidebarPanelMotion> createState() => _SidebarPanelMotionState();
}

class _SidebarPanelMotionState extends State<_SidebarPanelMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    value: widget.names ? 1 : 0,
  )..addStatusListener(_settled);
  // Drive both translations and the topic dimming from the same progress.
  // Only SlideTransition rebuilds on ticks. FadeTransition updates the layer.
  late final _progress = _controller.drive(
    CurveTween(curve: Curves.fastOutSlowIn),
  );
  late final _namesPosition = _progress.drive(
    Tween<Offset>(begin: const Offset(-1, 0), end: Offset.zero),
  );
  late final _topicsPosition = _progress.drive(
    Tween<Offset>(begin: Offset.zero, end: const Offset(.18, 0)),
  );
  late final _topicsOpacity = _progress.drive(
    Tween<double>(begin: 1, end: .75),
  );

  Widget? _outgoing;
  Timer? _warmup;
  bool _parked = false;
  bool _dropOnSettle = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Mounting the drawer signals intent. A permanent wide sidebar alone
    // does not: wait for a hover on either assistant entry in that layout.
    if (widget.compact) scheduleWarmup();
  }

  void cancelWarmup() => _warmup?.cancel();

  void scheduleWarmup() {
    if (!widget.animate || widget.names || _outgoing != null) return;
    cancelWarmup();
    final delay = Duration(milliseconds: widget.compact ? 320 : 120);
    _warmup = Timer(delay, () {
      if (!mounted ||
          !widget.animate ||
          widget.names ||
          _outgoing != null ||
          !TickerMode.valuesOf(context).enabled ||
          !ChatTabVisibility.of(context) ||
          !RootRouteVisibilityScope.of(context) ||
          ModalRoute.isCurrentOf(context) == false ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
        return;
      }
      setState(() {
        _outgoing = widget.prepareNames();
        _parked = true;
      });
    });
  }

  @override
  void didHaveMemoryPressure() {
    _warmup?.cancel();
    _dropOnSettle = _controller.isAnimating;
    if (_parked) {
      setState(() {
        _outgoing = null;
        _parked = false;
      });
    }
  }

  void _settled(AnimationStatus status) {
    if (!status.isAnimating && _outgoing != null) {
      // Retain one inactive viewport only while the sidebar is mounted.
      // On return the retained elements receive fresh data from widget.child.
      if (_dropOnSettle) {
        _dropOnSettle = false;
        setState(() => _outgoing = null);
      } else {
        widget.onParked(!widget.names);
        setState(() => _parked = true);
      }
    }
  }

  @override
  void didUpdateWidget(covariant _SidebarPanelMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate || !oldWidget.animate) {
      _warmup?.cancel();
      _parked = false;
      _outgoing = null;
      _dropOnSettle = false;
      _controller.value = widget.names ? 1 : 0;
    } else if (oldWidget.names != widget.names) {
      _warmup?.cancel();
      _parked = false;
      _outgoing = oldWidget.child;
      if (widget.names) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _warmup?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Widget _layer(bool names) {
    final active = names == widget.names;
    final hidden = !active && _parked;
    // Absorb only the translated outgoing bounds so taps cannot fall through.
    final content = AbsorbPointer(
      absorbing: !active,
      child: RepaintBoundary(child: active ? widget.child : _outgoing),
    );
    return Offstage(
      key: ValueKey(names ? 'sidebar-names-layer' : 'sidebar-topics-layer'),
      offstage: hidden,
      child: TickerMode(
        enabled: !hidden,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: SlideTransition(
              position: names ? _namesPosition : _topicsPosition,
              textDirection: Directionality.of(context),
              child: names
                  ? content
                  : FadeTransition(opacity: _topicsOpacity, child: content),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: widget.background,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!widget.names || _outgoing != null) _layer(false),
            if (widget.names || _outgoing != null) _layer(true),
          ],
        ),
      ),
    );
  }
}

// The name can occupy several times its nominal height at large text scales.
// Position after layout so even the bottom rail item has room for both lines.
class _SidebarAssistantHoldOverlay extends StatefulWidget {
  const _SidebarAssistantHoldOverlay({
    super.key,
    required this.assistant,
    required this.top,
    required this.left,
    required this.direction,
    required this.opening,
    required this.dismissOnTap,
    required this.onDismiss,
    required this.emojiBuilder,
  });

  final Assistant assistant;
  final double top;
  final double left;
  final TextDirection direction;
  final bool opening;
  final bool dismissOnTap;
  final VoidCallback onDismiss;
  final Widget Function(Assistant, {double size, double fontSize}) emojiBuilder;

  @override
  State<_SidebarAssistantHoldOverlay> createState() =>
      _SidebarAssistantHoldOverlayState();
}

class _SidebarAssistantHoldOverlayState
    extends State<_SidebarAssistantHoldOverlay> with TickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  )..forward();
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  bool _closing = false;
  bool _reducedMotion = false;
  bool _opened = false;

  bool _handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onDismiss();
      return true;
    }
    return false;
  }

  void open() {
    _opened = true;
    if (_reducedMotion) {
      _reveal.value = 1;
    } else {
      _reveal.forward();
    }
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    if (!widget.opening) _reveal.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion) {
      _hold.value = 0;
      if (widget.dismissOnTap) _reveal.value = 1;
    }
    // A hold timer can pin the preview before an OverlayEntry receives its
    // first frame. In that case didUpdateWidget has no mounted state to call
    // open() on, so honor the initially pinned widget after reading motion.
    if (widget.dismissOnTap && !_opened) open();
  }

  @override
  void didUpdateWidget(covariant _SidebarAssistantHoldOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.dismissOnTap && widget.dismissOnTap) {
      open();
    }
  }

  void dismiss(VoidCallback after) {
    if (_closing) return;
    _closing = true;
    if (_reducedMotion || !_opened) {
      after();
    } else {
      _reveal.duration = const Duration(milliseconds: 240);
      _reveal.reverse(from: _reveal.value);
      Future<void>.delayed(const Duration(milliseconds: 240), after);
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _hold.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dismissOnTap = widget.dismissOnTap || _opened;
    final maxLabelWidth = (MediaQuery.sizeOf(context).width - 104).clamp(
      96.0,
      360.0,
    );
    return IgnorePointer(
      ignoring: !dismissOnTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onDismiss,
        child: AnimatedBuilder(
          animation: Listenable.merge([_hold, _reveal]),
          builder: (context, _) {
            final h = widget.opening && !_reducedMotion ? _hold.value : 0.0;
            final r = Curves.easeInOutCubic.transform(_reveal.value);
            final scale = _reducedMotion
                ? 1.0
                : _closing
                    ? 1 + .045 * r
                    : !widget.opening
                        ? 1.0
                        : !dismissOnTap
                            ? 1 - .13 * h
                            : r < .4
                                ? .87 + .27 * Curves.easeOut.transform(r / .4)
                                : 1.14 -
                                    .095 *
                                        Curves.easeOut.transform((r - .4) / .6);
            return Stack(
              children: [
                Positioned.fill(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 6 * r, sigmaY: 6 * r),
                    child: ColoredBox(
                      color: cs.surface.withValues(alpha: .36 * r),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: SafeArea(
                    minimum: const EdgeInsets.all(8),
                    child: CustomSingleChildLayout(
                      delegate: _PreviewLayout(
                        widget.top,
                        widget.left,
                        widget.direction,
                      ),
                      child: UnconstrainedBox(
                        alignment: AlignmentDirectional.topStart,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform.scale(
                              key: const ValueKey(
                                'assistant-hold-preview-avatar',
                              ),
                              scale: scale,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: [
                                    BoxShadow(
                                      color: cs.primary.withValues(
                                        alpha: .22 *
                                            h *
                                            (1 - r) *
                                            (_closing ? r : 1),
                                      ),
                                      spreadRadius: 4 * h * (1 - r),
                                    ),
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: .20 * r,
                                      ),
                                      blurRadius: 9 * r,
                                      offset: Offset(0, 3 * r),
                                    ),
                                  ],
                                ),
                                child: Material(
                                  color: cs.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  child: widget.emojiBuilder(widget.assistant),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            ClipRect(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                widthFactor: r,
                                child: Opacity(
                                  key: const ValueKey(
                                    'assistant-hold-label-opacity',
                                  ),
                                  opacity: r,
                                  child: Transform.translate(
                                    offset: Offset(
                                      (Directionality.of(context) ==
                                                  TextDirection.ltr
                                              ? -18
                                              : 18) *
                                          (1 - r),
                                      0,
                                    ),
                                    child: Material(
                                      color: cs.surface,
                                      elevation: 3 * r,
                                      borderRadius: BorderRadius.circular(16),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxWidth: maxLabelWidth,
                                          ),
                                          child: ConstrainedText(
                                            widget.assistant.name,
                                            maxLines: 2,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PreviewLayout extends SingleChildLayoutDelegate {
  const _PreviewLayout(this.top, this.avatarLeft, this.direction);

  final double top;
  final double avatarLeft;
  final TextDirection direction;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.copyWith(minWidth: 0, minHeight: 0);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = direction == TextDirection.ltr
        ? avatarLeft
        : avatarLeft + 48 - childSize.width;
    return Offset(
      left.clamp(0.0, (size.width - childSize.width).clamp(0.0, size.width)),
      top.clamp(0.0, size.height - childSize.height),
    );
  }

  @override
  bool shouldRelayout(_PreviewLayout oldDelegate) =>
      top != oldDelegate.top ||
      avatarLeft != oldDelegate.avatarLeft ||
      direction != oldDelegate.direction;
}
