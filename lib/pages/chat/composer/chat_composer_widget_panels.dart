part of 'chat_composer_widget.dart';

Future<void> _reasoningEffortPreferenceWrite = Future<void>.value();

void _persistGlobalReasoningEffort(String value) {
  _reasoningEffortPreferenceWrite =
      _reasoningEffortPreferenceWrite.catchError((Object _) {}).then((_) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('global_reasoning_effort', value);
  });
}

typedef _ReferenceItem = ({
  String id,
  String name,
  String description,
  bool skill,
});

// ModalBarrier normally invokes maybePop, which treats outside taps as Back
// and would reopen a parent panel. Outside taps dismiss the entire menu.
class _ComposerPanelPage {
  const _ComposerPanelPage({
    required this.child,
    required this.version,
    this.back,
    this.backwards = false,
  });

  final Widget child;
  final int version;
  final VoidCallback? back;
  final bool backwards;
}

class _ReferenceChooserPanel extends StatefulWidget {
  const _ReferenceChooserPanel({
    required this.items,
    required this.onSelect,
    this.onBack,
    required this.onClose,
  });

  final List<_ReferenceItem> items;
  final ValueChanged<_ReferenceItem> onSelect;
  final VoidCallback? onBack;
  final VoidCallback onClose;

  @override
  State<_ReferenceChooserPanel> createState() => _ReferenceChooserPanelState();
}

class _ReferenceChooserPanelState extends State<_ReferenceChooserPanel> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxListHeight = constraints.maxHeight.isFinite
            ? (constraints.maxHeight - 54).clamp(0.0, 360.0).toDouble()
            : 360.0;
        return Column(
          key: const ValueKey('chat-reference-route-panel'),
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 54,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 8),
                child: Row(
                  children: [
                    if (widget.onBack != null)
                      IconButton(
                        tooltip: strings.actionBack,
                        onPressed: widget.onBack,
                        icon: const Icon(Icons.arrow_back),
                      )
                    else
                      const SizedBox(width: 48),
                    Expanded(
                      child: Text(
                        strings.chatReferenceSearch,
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                    IconButton(
                      tooltip: strings.searchClose,
                      onPressed: widget.onClose,
                      icon: Icon(Icons.close, color: cs.primary),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.items.isEmpty)
              SizedBox(
                height: 72,
                child: Center(
                  child: Text(
                    strings.chatReferenceNoMatches,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                ),
              )
            else
              SizedBox(
                height: (widget.items.length * 54.0).clamp(0.0, maxListHeight),
                child: _AnimatedReferenceList(
                  items: widget.items,
                  scrollController: _scrollController,
                  reducedMotion: MediaQuery.disableAnimationsOf(context),
                  itemBuilder: (item, _) {
                    final accent =
                        item.skill ? cs.primary : const Color(0xFF16A893);
                    final kind = item.skill ? strings.chatSkills : 'MCP';
                    return Semantics(
                      button: true,
                      label: '${item.name}, $kind',
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          onTap: () => widget.onSelect(item),
                          borderRadius: BorderRadius.circular(16),
                          key: ValueKey(
                            'chat-reference-option-${item.skill ? 'skill' : 'tool'}-${item.id}',
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              children: [
                                Icon(
                                  item.skill
                                      ? Icons.auto_awesome_outlined
                                      : Icons.build_outlined,
                                  color: accent,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  kind,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(color: accent),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ComposerPanelRoute extends DialogRoute<void> {
  _ComposerPanelRoute({
    required super.context,
    required super.builder,
    required super.themes,
    required super.barrierColor,
    super.requestFocus,
    required this.reducedMotion,
    required Widget initialChild,
    VoidCallback? initialBack,
    this.initialBarrierProgress = 0,
  }) : page = ValueNotifier(
          _ComposerPanelPage(
              child: initialChild, version: 0, back: initialBack),
        );

  final bool reducedMotion;
  final double initialBarrierProgress;
  final ValueNotifier<_ComposerPanelPage> page;
  int _pageVersion = 0;
  bool _barrierTransferred = false;
  Animation<double>? _observedAnimation;
  double? _reverseStartValue;
  double? _reverseStartOpacity;

  void transferBarrier() {
    _barrierTransferred = true;
    changedInternalState();
  }

  @override
  TickerFuture didPush() {
    final push = super.didPush();
    _observedAnimation = animation;
    _observedAnimation?.addStatusListener(_onAnimationStatusChanged);
    return push;
  }

  void _onAnimationStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.reverse && _reverseStartValue == null) {
      final value = animation?.value ?? 0;
      final opacity = _barrierOpacity(value);
      _reverseStartValue = value;
      _reverseStartOpacity = opacity;
    }
    changedInternalState();
  }

  double _barrierOpacity(double progress) {
    if (_barrierTransferred) return 0;
    final reverseStart = _reverseStartValue;
    if (reverseStart != null) {
      if (reverseStart <= 0) return 0;
      return ((_reverseStartOpacity ?? 0) * progress / reverseStart).clamp(
        0.0,
        1.0,
      );
    }
    return initialBarrierProgress +
        (1 - initialBarrierProgress) * barrierCurve.transform(progress);
  }

  double get currentBarrierOpacity => _barrierOpacity(animation?.value ?? 0);

  @override
  bool didPop(void result) {
    final value = animation?.value ?? 0;
    final opacity = _barrierOpacity(value);
    _reverseStartValue = value;
    _reverseStartOpacity = opacity;
    return super.didPop(result);
  }

  @override
  void dispose() {
    _observedAnimation?.removeStatusListener(_onAnimationStatusChanged);
    page.dispose();
    super.dispose();
  }

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 250);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reducedMotion) return child;
    // The route child fills the overlay, so reveal the panel itself in its
    // builder (where its surface can grow from the composer edge). Keep the
    // route transition neutral: scaling the full dialog also scales text and
    // never changes the panel's measured bounds.
    return child;
  }

  VoidCallback? remeasure;

  void replacePanel(
    Widget child, {
    VoidCallback? back,
    bool backwards = false,
  }) {
    page.value = _ComposerPanelPage(
      child: child,
      version: ++_pageVersion,
      back: back,
      backwards: backwards,
    );
  }

  void refreshPanel(Widget child) {
    final current = page.value;
    page.value = _ComposerPanelPage(
      child: child,
      version: current.version,
      back: current.back,
      backwards: current.backwards,
    );
  }

  @override
  Widget buildModalBarrier() {
    final scrimColor = barrierColor ?? Colors.transparent;
    return AnimatedBuilder(
      animation: animation!,
      builder: (context, _) => AnimatedModalBarrier(
        color: AlwaysStoppedAnimation(
          scrimColor.withValues(
            alpha: scrimColor.a * _barrierOpacity(animation!.value),
          ),
        ),
        semanticsLabel: barrierLabel,
        onDismiss: () {
          if (isCurrent) navigator?.pop();
        },
      ),
    );
  }
}

class _AnimatedReferenceRow {
  _AnimatedReferenceRow(this.item, this.index, {this.entering = false});

  _ReferenceItem item;
  int index;
  bool entering;
  bool exiting = false;
  Timer? timer;
}

class _AnimatedReferenceList extends StatefulWidget {
  const _AnimatedReferenceList({
    super.key,
    required this.items,
    required this.scrollController,
    required this.itemBuilder,
    required this.reducedMotion,
  });

  final List<_ReferenceItem> items;
  final ScrollController scrollController;
  final Widget Function(_ReferenceItem item, int index) itemBuilder;
  final bool reducedMotion;

  @override
  State<_AnimatedReferenceList> createState() => _AnimatedReferenceListState();
}

class _AnimatedReferenceListState extends State<_AnimatedReferenceList> {
  Duration get _motionDuration =>
      widget.reducedMotion ? Duration.zero : const Duration(milliseconds: 200);
  final _rows = <String, _AnimatedReferenceRow>{};

  String _key(_ReferenceItem item) =>
      '${item.skill ? 'skill' : 'tool'}:${item.id}';

  @override
  void initState() {
    super.initState();
    for (var index = 0; index < widget.items.length; index++) {
      final item = widget.items[index];
      _rows[_key(item)] = _AnimatedReferenceRow(item, index);
    }
  }

  @override
  void didUpdateWidget(covariant _AnimatedReferenceList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextKeys = <String>{};
    for (var index = 0; index < widget.items.length; index++) {
      final item = widget.items[index];
      final key = _key(item);
      nextKeys.add(key);
      final current = _rows[key];
      if (current == null) {
        final row = _AnimatedReferenceRow(item, index, entering: true);
        _rows[key] = row;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !identical(_rows[key], row)) return;
          setState(() => row.entering = false);
        });
      } else {
        current.timer?.cancel();
        current
          ..item = item
          ..index = index
          ..exiting = false;
      }
    }
    for (final entry in _rows.entries.toList()) {
      if (nextKeys.contains(entry.key) || entry.value.exiting) continue;
      final row = entry.value;
      row.exiting = true;
      row.timer = Timer(_motionDuration, () {
        if (mounted && identical(_rows[entry.key], row)) {
          setState(() => _rows.remove(entry.key));
        }
      });
    }
  }

  @override
  void dispose() {
    for (final row in _rows.values) {
      row.timer?.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxIndex = _rows.values.fold<int>(
      widget.items.length - 1,
      (maxIndex, row) => row.index > maxIndex ? row.index : maxIndex,
    );
    return SingleChildScrollView(
      controller: widget.scrollController,
      child: SizedBox(
        height: maxIndex < 0 ? 0 : (maxIndex + 1) * 54.0,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final row in _rows.values)
              AnimatedPositioned(
                key: ValueKey(_key(row.item)),
                left: 0,
                right: 0,
                top: row.index * 54.0,
                height: 54,
                duration: _motionDuration,
                curve: Curves.easeInOutCubic,
                child: IgnorePointer(
                  ignoring: row.exiting,
                  child: ExcludeSemantics(
                    excluding: row.exiting,
                    child: AnimatedOpacity(
                      opacity: row.exiting ? 0 : 1,
                      duration: _motionDuration,
                      child: AnimatedSlide(
                        offset: row.exiting
                            ? const Offset(-.12, 0)
                            : row.entering
                                ? const Offset(.12, 0)
                                : Offset.zero,
                        duration: _motionDuration,
                        curve: Curves.easeInOutCubic,
                        child: widget.itemBuilder(row.item, row.index),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

extension _ChatComposerPanelsExt on ChatComposerWidgetState {
  // ═══════════════════════════════════════════════════════════════
  // Settings panels
  // ═══════════════════════════════════════════════════════════════

  int get _mentionVisibleItemCount => _visibleMentionItems.length;

  List<_ReferenceItem> get _visibleMentionItems {
    if (_mentionOverlayClosing && _mentionExitingItems != null) {
      return _mentionExitingItems!;
    }
    final query = (_mentionQuery ?? '').trim().toLowerCase();
    final skills = _mentionCategory == 'tool'
        ? const <LocalSkillDescriptor>[]
        : _mentionSkillCatalog.where((skill) {
            if (!widget.skillIds.contains(skill.id) ||
                _selectedSkillIds.contains(skill.id)) {
              return false;
            }
            return query.isEmpty ||
                '${skill.name} ${skill.description} ${skill.id}'
                    .toLowerCase()
                    .contains(query);
          }).toList();
    final tools = _mentionCategory == 'skill'
        ? const <ToolDefinition>[]
        : widget.mcpTools.where((tool) {
            if (_selectedToolNames.contains(tool.name)) return false;
            return query.isEmpty ||
                '${tool.name} ${tool.description}'.toLowerCase().contains(
                      query,
                    );
          }).toList();
    return [
      for (final skill in skills)
        (
          id: skill.id,
          name: skill.name,
          description: skill.description,
          skill: true,
        ),
      for (final tool in tools)
        (
          id: tool.name,
          name: tool.name,
          description: tool.description,
          skill: false,
        ),
    ];
  }

  void _showReferenceChooser(String category, {String query = ''}) {
    _mentionCategory = category;
    _mentionQuery = query;
    _mentionHighlightedIndex = 0;
    _mentionPanelOpen = true;
    _mentionOverlayClosing = false;
    _mentionExitingItems = null;
    _mentionExitingLoading = false;
    final navigationController = HomeNavigationModalScope.maybeOf(context);
    if (navigationController != null) {
      _referenceNavigationController = navigationController;
      navigationController.register(
        this,
        HomeNavigationTapBlocker(
          label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
          onDismiss: _dismissReferenceChooser,
          scrimColor: Theme.of(context).colorScheme.scrim.withValues(
                alpha: 0.12,
              ),
        ),
      );
    }
    if (_mentionOverlayEntry == null) {
      final overlay = Overlay.of(context, rootOverlay: true);
      _mentionOverlayEntry = OverlayEntry(builder: _buildReferenceOverlay);
      overlay.insert(_mentionOverlayEntry!);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _mentionTransitionController.value = 1;
    } else {
      _mentionTransitionController.forward();
    }
    _mentionOverlayEntry?.markNeedsBuild();
    if (!_mentionCatalogLoaded && !_mentionCatalogLoading) {
      unawaited(_loadMentionSkillCatalog());
    }
  }

  void _showReferencePanel(String category, {VoidCallback? back}) {
    _mentionCategory = category;
    _mentionQuery = '';
    _mentionHighlightedIndex = 0;
    _mentionPanelOpen = false;
    _mentionOverlayClosing = false;
    _mentionExitingItems = null;
    if (!_mentionCatalogLoaded && !_mentionCatalogLoading) {
      unawaited(_loadMentionSkillCatalog());
    }
    _showFloatingPanel(
      _ReferenceChooserPanel(
        items: _visibleMentionItems,
        onBack: back,
        onClose: () => Navigator.of(context).pop(),
        onSelect: (item) {
          _selectReferenceItem(item);
          Navigator.of(context).pop();
        },
      ),
      back: back,
      replace: back != null,
    );
  }

  Future<void> _loadMentionSkillCatalog() async {
    final requestId = ++_mentionCatalogRequestId;
    _mentionCatalogLoading = true;
    _mentionCatalogFailed = false;
    _mentionOverlayEntry?.markNeedsBuild();
    try {
      final catalog = await SkillToolService.availableSkillCatalog(
        assistantSkills: widget.assistantSkills,
      );
      if (!mounted || requestId != _mentionCatalogRequestId) return;
      _mentionSkillCatalog = catalog;
      _mentionCatalogLoaded = true;
    } catch (_) {
      if (!mounted || requestId != _mentionCatalogRequestId) return;
      _mentionCatalogFailed = true;
    } finally {
      if (mounted && requestId == _mentionCatalogRequestId) {
        _mentionCatalogLoading = false;
        _mentionOverlayEntry?.markNeedsBuild();
        for (final route in _panelRoutes) {
          final current = route.page.value;
          if (current.child case final _ReferenceChooserPanel panel) {
            route.refreshPanel(
              _ReferenceChooserPanel(
                items: _visibleMentionItems,
                onSelect: panel.onSelect,
                onBack: panel.onBack,
                onClose: panel.onClose,
              ),
            );
          }
        }
      }
    }
  }

  void _dismissReferenceChooser({bool immediate = false}) {
    final entry = _mentionOverlayEntry;
    if (entry != null && !_mentionOverlayClosing) {
      _mentionExitingItems ??= _visibleMentionItems;
      _mentionExitingLoading = _mentionCatalogLoading;
    }
    _mentionPanelOpen = false;
    _mentionCatalogRequestId++;
    _mentionCatalogLoading = false;
    if (entry != null &&
        !immediate &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (_mentionOverlayClosing) return;
      _mentionOverlayClosing = true;
      _mentionTransitionController.reverse().whenComplete(() {
        if (identical(entry, _mentionOverlayEntry) && _mentionOverlayClosing) {
          _mentionOverlayEntry = null;
          _mentionOverlayClosing = false;
          _resetDismissedMentionChooser();
          _referenceNavigationController?.unregister(this);
          _referenceNavigationController = null;
          entry.remove();
          entry.dispose();
        }
      });
    } else if (entry != null) {
      _mentionOverlayEntry = null;
      _mentionOverlayClosing = false;
      _resetDismissedMentionChooser();
      _referenceNavigationController?.unregister(this);
      _referenceNavigationController = null;
      _mentionTransitionController.value = 0;
      entry.remove();
      entry.dispose();
    }
  }

  void _resetDismissedMentionChooser() {
    _mentionExitingItems = null;
    _mentionExitingLoading = false;
    _mentionCategory = 'all';
    _mentionQuery = null;
    _mentionStartOffset = null;
    _mentionEndOffset = null;
    _mentionHighlightedIndex = 0;
  }

  void _moveMentionHighlight(int delta) {
    final itemCount = _mentionVisibleItemCount;
    if (itemCount == 0) return;
    _mentionHighlightedIndex =
        (_mentionHighlightedIndex + delta + itemCount) % itemCount;
    _mentionOverlayEntry?.markNeedsBuild();
    if (_mentionListScrollController.hasClients) {
      final offset = (_mentionHighlightedIndex * 54.0).clamp(
        0.0,
        _mentionListScrollController.position.maxScrollExtent,
      );
      _mentionListScrollController.animateTo(
        offset,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    }
  }

  void _selectHighlightedMention() {
    final items = _visibleMentionItems;
    if (items.isEmpty) return;
    _selectReferenceItem(
      items[_mentionHighlightedIndex.clamp(0, items.length - 1)],
    );
  }

  void _selectReferenceItem(_ReferenceItem item) {
    _mentionExitingItems = _visibleMentionItems;
    final undoSnapshot = _captureInlineEditorSnapshot();
    if (item.skill) {
      _skillNames[item.id] = item.name;
      _setSelectedSkillIds([..._selectedSkillIds, item.id]);
    } else {
      _setSelectedToolNames([..._selectedToolNames, item.name]);
    }
    _finishMentionSelection(item, undoSnapshot: undoSnapshot);
    _dismissReferenceChooser();
    _focusNode.requestFocus();
  }

  Widget _buildReferenceOverlay(BuildContext overlayContext) {
    final target = _composerSurfaceKey.currentContext?.findRenderObject();
    final overlay = Overlay.of(
      context,
      rootOverlay: true,
    ).context.findRenderObject();
    if (target is! RenderBox ||
        !target.attached ||
        overlay is! RenderBox ||
        !overlay.attached) {
      return const SizedBox.shrink();
    }
    final origin = target.localToGlobal(Offset.zero, ancestor: overlay);
    final safeTop = MediaQuery.paddingOf(overlayContext).top;
    final availableAbove =
        (origin.dy - safeTop - 8).clamp(0.0, 360.0).toDouble();
    final maxPanelWidth =
        overlay.size.width > 16 ? overlay.size.width - 16 : overlay.size.width;
    final panelWidth = (target.size.width > 560 ? 560.0 : target.size.width)
        .clamp(0.0, maxPanelWidth)
        .toDouble();
    final items = _visibleMentionItems;
    final contentHeight = items.isEmpty
        ? (availableAbove >= 54 ? 54.0 : availableAbove)
        : availableAbove <= 54
            ? 0.0
            : (items.length * 54.0 + 8)
                .clamp(0.0, availableAbove - 54.0)
                .toDouble();
    final panelHeight =
        (54.0 + contentHeight).clamp(0.0, availableAbove).toDouble();
    final maxLeft = (overlay.size.width - panelWidth - 8).clamp(
      8.0,
      double.infinity,
    );
    final left = (origin.dx + target.size.width / 2 - panelWidth / 2)
        .clamp(8.0, maxLeft)
        .toDouble();
    final strings = AppLocalizations.of(overlayContext)!;
    final cs = Theme.of(overlayContext).colorScheme;
    final panel = Material(
      key: const ValueKey('chat-reference-panel'),
      color: cs.surfaceContainerHigh,
      elevation: 8,
      shadowColor: cs.shadow.withValues(alpha: .25),
      surfaceTintColor: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: FadeTransition(
        key: const ValueKey('chat-reference-transition'),
        opacity: _mentionTransitionController,
        child: AnimatedBuilder(
          animation: _mentionTransitionController,
          child: AnimatedSize(
            alignment: Alignment.bottomCenter,
            duration: MediaQuery.disableAnimationsOf(overlayContext)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              height: panelHeight,
              child: Column(
                mainAxisSize: MainAxisSize.max,
                children: [
                  SizedBox(
                    height: 54,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 20, right: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.chatReferenceSearch,
                              style: Theme.of(overlayContext)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ),
                          IconButton(
                            tooltip: strings.searchClose,
                            onPressed: _dismissReferenceChooser,
                            icon: Icon(Icons.close, color: cs.primary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if ((_mentionOverlayClosing
                          ? _mentionExitingLoading
                          : _mentionCatalogLoading) &&
                      items.isEmpty)
                    SizedBox(
                      height: contentHeight,
                      child: Center(
                        child: SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            semanticsLabel: strings.chatLoadingConversation,
                          ),
                        ),
                      ),
                    )
                  else if (items.isEmpty)
                    SizedBox(
                      height: contentHeight,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Text(
                            _mentionCatalogFailed
                                ? strings.skillPickerNoMatches
                                : strings.chatReferenceNoMatches,
                            style: Theme.of(overlayContext)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: contentHeight,
                      child: _AnimatedReferenceList(
                        key: ValueKey(
                          _mentionOverlayClosing
                              ? 'chat-reference-exiting-list'
                              : 'chat-reference-active-list',
                        ),
                        items: items,
                        scrollController: _mentionListScrollController,
                        reducedMotion: MediaQuery.disableAnimationsOf(
                          overlayContext,
                        ),
                        itemBuilder: (item, index) {
                          final accent =
                              item.skill ? cs.primary : const Color(0xFF16A893);
                          final selected = index == _mentionHighlightedIndex;
                          final kind = item.skill ? strings.chatSkills : 'MCP';
                          return Semantics(
                            button: true,
                            selected: selected,
                            label: '${item.name}, $kind',
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              child: Material(
                                color: selected
                                    ? cs.primary.withValues(alpha: .12)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  key: ValueKey(
                                    'chat-reference-option-${item.skill ? 'skill' : 'tool'}-${item.id}',
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _selectReferenceItem(item),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 34,
                                          height: 34,
                                          decoration: BoxDecoration(
                                            color: accent.withValues(
                                              alpha: .14,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              11,
                                            ),
                                          ),
                                          child: Icon(
                                            item.skill
                                                ? Icons.auto_awesome_outlined
                                                : Icons.build_outlined,
                                            size: 20,
                                            color: accent,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            item.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(overlayContext)
                                                .textTheme
                                                .bodyLarge,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          kind,
                                          style: Theme.of(overlayContext)
                                              .textTheme
                                              .labelLarge
                                              ?.copyWith(color: accent),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          builder: (context, child) => ClipRect(
            child: Align(
              alignment: Alignment.bottomCenter,
              heightFactor: Curves.easeInOutCubic.transform(
                _mentionTransitionController.value,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
    return Positioned(
      left: left,
      bottom: overlay.size.height - origin.dy + 8,
      child: IgnorePointer(
        key: const ValueKey('chat-reference-exiting-pointer'),
        ignoring: _mentionOverlayClosing,
        child: TapRegion(
          groupId: chatComposerTapRegionGroupId,
          onTapOutside:
              _mentionOverlayClosing ? null : (_) => _dismissReferenceChooser(),
          child: ExcludeSemantics(
            key: const ValueKey('chat-reference-exiting-semantics'),
            excluding: _mentionOverlayClosing,
            child: SizedBox(width: panelWidth, child: panel),
          ),
        ),
      ),
    );
  }

  void _showFloatingPanel(
    Widget child, {
    double width = 460,
    VoidCallback? back,
    bool replace = false,
    bool backwards = false,
  }) {
    final activeRoute =
        _panelRoutes.where((route) => route.isCurrent).lastOrNull;
    if (activeRoute != null &&
        (replace || activeRoute.page.value.back != null)) {
      final returningToParent =
          activeRoute.page.value.back != null && back == null;
      activeRoute.replacePanel(
        child,
        back: back,
        backwards: backwards || returningToParent,
      );
      return;
    }
    final outgoingRoute = _panelRoutes
        .where(
          (existing) => existing.animation?.status == AnimationStatus.reverse,
        )
        .lastOrNull;
    final initialBarrierProgress =
        outgoingRoute == null ? 0.0 : outgoingRoute.currentBarrierOpacity;
    outgoingRoute?.transferBarrier();
    final box = context.findRenderObject() as RenderBox;
    final overlay = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay!.context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final x = (origin.dx + box.size.width / 2);
    final navigator = Navigator.of(context, rootNavigator: true);
    double? anchorWidth;
    // DialogRoute supplies SafeArea, Dialog supplies the keyboard inset.
    // Tall drafts can take more than half the viewport. Keep the panel
    // scrollable within the space above them instead of overlapping the draft.
    double composerInset() {
      final viewport = Scrollable.maybeOf(
        context,
        axis: Axis.vertical,
      )?.context.findRenderObject() as RenderBox?;
      final media = MediaQuery.of(navigator.context);
      final available = (overlay.size.height -
              media.viewInsets.bottom -
              media.padding.vertical)
          .clamp(0.0, overlay.size.height);
      var top = box.localToGlobal(Offset.zero, ancestor: overlay).dy;
      if (viewport != null && viewport.attached) {
        // In a short window the draft can scroll above its visible area.
        final visibleTop =
            viewport.localToGlobal(Offset.zero, ancestor: overlay).dy;
        if (top < visibleTop) top = visibleTop;
      }
      final space = top - media.padding.top;
      // A standalone composer at the very top has no space above it.
      if (space <= 0) return available / 2;
      return (available - space).clamp(0.0, available / 2);
    }

    var bottom = composerInset();
    late final _ComposerPanelRoute route;
    route = _ComposerPanelRoute(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      // Composer panels must not take focus from the composing field.
      requestFocus: false,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
      initialChild: child,
      initialBack: back,
      initialBarrierProgress: initialBarrierProgress,
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: .12),
      builder: (ctx) {
        return LayoutBuilder(
          builder: (ctx, constraints) {
            // A responsive transition can move the composer to another pane.
            // Drop this anchor rather than leaving a popup over the sidebar.
            anchorWidth ??= constraints.maxWidth;
            if (anchorWidth != constraints.maxWidth &&
                _panelRoutes.contains(ModalRoute.of(ctx))) {
              _dismissOwnedPanels();
            }
            final extra = constraints.maxWidth - 28 - width;
            final alignment = extra > 0
                ? ((2 * x - constraints.maxWidth) / extra).clamp(-1.0, 1.0)
                : 0.0;
            final cs = Theme.of(ctx).colorScheme;
            return StatefulBuilder(
              builder: (ctx, refresh) {
                // The overlay may lay out before the page as the keyboard
                // moves. Remeasure all panels after both finish the frame.
                final available =
                    constraints.maxHeight - MediaQuery.viewInsetsOf(ctx).bottom;
                route.remeasure = () {
                  if (!mounted ||
                      !ctx.mounted ||
                      !box.attached ||
                      !overlay.attached) {
                    return;
                  }
                  final next = composerInset();
                  if (next != bottom) refresh(() => bottom = next);
                };
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => route.remeasure?.call(),
                );
                final compact = available - bottom < 108;
                final content = Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: compact ? 0 : 12,
                  ),
                  child: LayoutBuilder(
                    builder: (ctx, bounds) =>
                        ValueListenableBuilder<_ComposerPanelPage>(
                      valueListenable: route.page,
                      builder: (ctx, page, _) {
                        Widget switched = AnimatedSwitcher(
                          duration: route.reducedMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.bottomCenter,
                            fit: StackFit.loose,
                            children: [
                              // Keep outgoing pages at their own natural
                              // size while the new page is measured. A
                              // fill layer keeps the outgoing page out of
                              // the Stack's size calculation; its
                              // OverflowBox gives it back its own natural
                              // height instead of the incoming page's.
                              for (final outgoing in previous)
                                Positioned.fill(
                                  child: OverflowBox(
                                    alignment: Alignment.bottomCenter,
                                    minWidth: bounds.maxWidth,
                                    maxWidth: bounds.maxWidth,
                                    minHeight: 0,
                                    maxHeight: double.infinity,
                                    child: outgoing,
                                  ),
                                ),
                              if (current case final currentChild?)
                                currentChild,
                            ],
                          ),
                          transitionBuilder: (child, animation) {
                            final entering = page.backwards ? -1.0 : 1.0;
                            final isOutgoing =
                                child.key != ValueKey(page.version);
                            final progress = CurvedAnimation(
                              parent: animation,
                              curve: Curves.easeInOutCubic,
                            );
                            return IgnorePointer(
                              ignoring: isOutgoing,
                              child: ExcludeSemantics(
                                excluding: isOutgoing,
                                child: AnimatedBuilder(
                                  animation: progress,
                                  child: child,
                                  builder: (context, content) {
                                    final distance =
                                        isOutgoing ? -entering : entering;
                                    final offset =
                                        distance * (1 - progress.value);
                                    return FractionalTranslation(
                                      translation: Offset(offset, 0),
                                      child: Opacity(
                                        opacity: progress.value,
                                        child: content,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                          child: KeyedSubtree(
                            key: ValueKey(page.version),
                            child: page.child,
                          ),
                        );
                        if (!route.reducedMotion) {
                          switched = AnimatedSize(
                            alignment: Alignment.bottomCenter,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeInOutCubic,
                            child: switched,
                          );
                        }
                        if (bounds.maxHeight >= 210) return switched;
                        return SingleChildScrollView(
                          child: SizedBox(height: 280, child: switched),
                        );
                      },
                    ),
                  ),
                );
                final maxPanelHeight = (constraints.maxHeight * .72).clamp(
                  0.0,
                  560.0,
                );
                return ValueListenableBuilder<_ComposerPanelPage>(
                  valueListenable: route.page,
                  builder: (ctx, page, _) => PopScope(
                    canPop: page.back == null,
                    onPopInvokedWithResult: (didPop, _) {
                      if (!didPop && page.back != null && mounted) {
                        page.back!();
                      }
                    },
                    child: AnimatedBuilder(
                      key: const ValueKey('composer-panel-growth'),
                      animation: route.animation!,
                      builder: (context, _) {
                        final progress = Curves.easeInOutCubic.transform(
                          route.animation!.value,
                        );
                        final color = cs.brightness == Brightness.light
                            ? cs.surfaceContainerLowest
                            : cs.surfaceContainerHigh;
                        return Dialog(
                          alignment: Alignment(alignment, 1),
                          // Keep the Dialog scaffold transparent: Dialog's
                          // constrained Material can fill maxPanelHeight even
                          // when the animated child is still compact. The
                          // shaped inner Material below is the visible panel.
                          backgroundColor: Colors.transparent,
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          surfaceTintColor: Colors.transparent,
                          insetAnimationDuration: route.reducedMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 100),
                          insetPadding: EdgeInsets.fromLTRB(
                            14,
                            compact ? 0 : 12,
                            14,
                            bottom,
                          ),
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(24)),
                          ),
                          clipBehavior: Clip.none,
                          constraints: BoxConstraints(
                            maxWidth: width,
                            maxHeight: maxPanelHeight,
                          ),
                          child: MediaQuery.removeViewInsets(
                            context: context,
                            removeBottom: true,
                            child: Material(
                              key: const ValueKey('composer-panel-surface'),
                              color: color,
                              elevation: 5,
                              shadowColor: cs.shadow.withValues(alpha: .25),
                              surfaceTintColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ClipRect(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  heightFactor: progress,
                                  child: content,
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
    _panelRoutes.add(route);
    navigator.push(route).whenComplete(() => _panelRoutes.remove(route));
  }

  Future<void> _showModelPanel() async {
    if (widget.availableModels.isEmpty) {
      _showModelOrder();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || widget.availableModels.isEmpty) return;
    // The rows use the existing display order, which already resolves old
    // saved order keys. Tabs follow configured provider order independently.
    final models = widget.availableModels;
    final tabs = [...models]
      ..sort((a, b) => a.configIndex.compareTo(b.configIndex));
    final selected = models.elementAtOrNull(widget.selectedModelIndex);
    _showFloatingPanel(
      _ModelPicker(
        key: GlobalKey(),
        providers: {
          for (final model in tabs) model.providerConfigId: model.providerName,
        },
        models: models,
        selected: selected == null ? null : _identity(selected),
        onAccountOverrideTap: widget.onAccountOverrideTap,
        accountOverrideName: widget.accountOverrideName,
        preferences: prefs,
        select: (id) {
          // Resolve against the latest configuration in case it was reordered
          // while the picker was open. API IDs alone can match multiple rows.
          final index = widget.availableModels.indexWhere(
            (m) => _identity(m) == id,
          );
          if (index >= 0) widget.onModelSelected(index);
        },
        reorder: _showModelOrder,
      ),
    );
  }

  void _showModelOrder() {
    showModelPanel(
      present: (child) => _showFloatingPanel(child),
      context: context,
      models: widget.modelNames,
      modelIdentities: widget.modelIdentities,
      selectedModelIndex: widget.selectedModelIndex,
      onModelSelected: widget.onModelSelected,
      onModelIdentitySelected: widget.onModelIdentitySelected,
      onModelsReordered: widget.onModelsReordered,
      onModelIdentitiesReordered: (order) {
        _pendingModelOrder = order;
        widget.onModelIdentitiesReordered?.call(order);
      },
    );
  }

  void _showReasoningPanel({VoidCallback? back}) {
    final reasoningEnabled = ref.read(reasoningEnabledProvider);
    final reasoningEffortEnabled = ref.read(reasoningEffortEnabledProvider);
    final reasoningParamValues = ref.read(reasoningParamValuesProvider);
    final effortParam = findEffortParam(widget.reasoningParams);
    // 推理参数「可用」判定（与面板 hasParams 一致，见 ReasoningParam.isUsable）：
    // 已填写的开关参数、有选项值的参数、布尔类型参数。仅参数名
    // （无选项值、非布尔）不算。
    final hasUsableParams = widget.reasoningParams.any((p) => p.isUsable);
    // 力度参数不可用（仅参数名、无选项值、非布尔）时：开关既不可用，
    // 残留的已选值与开启标记也应一并清除——否则面板显示关闭但请求
    // 仍会发送该值（自愈：刷新持久化的 per-model 设置）。
    final effortUnusable = effortParam != null && !effortParam.isUsable;
    var panelParamValues = reasoningParamValues;
    if (effortUnusable &&
        ((reasoningParamValues[effortParam.paramName]?.isNotEmpty ?? false) ||
            reasoningEffortEnabled)) {
      panelParamValues = Map<String, String>.from(reasoningParamValues)
        ..remove(effortParam.paramName);
      ref.read(reasoningParamValuesProvider.notifier).state = panelParamValues;
      ref.read(reasoningEffortEnabledProvider.notifier).state = false;
    }
    // 无任何可用推理参数时，推理开关状态也无意义：一并关闭（与面板
    // 的灰色不可用开关一致，避免残留开启标记在参数恢复后悄悄生效）。
    if (!hasUsableParams && reasoningEnabled) {
      ref.read(reasoningEnabledProvider.notifier).state = false;
    }
    showReasoningPanel(
      context: context,
      present: (child) => _showFloatingPanel(child, back: back),
      showBack: back != null,
      reasoningEnabled: reasoningEnabled && hasUsableParams,
      reasoningEffortEnabled: effortUnusable ? false : reasoningEffortEnabled,
      reasoningParamSelections: panelParamValues,
      reasoningParams: widget.reasoningParams,
      onReasoningToggle: (value) {
        final toggle = widget.reasoningParams
            .where((p) => p.isReasoningToggle)
            .firstOrNull;
        if (toggle != null)
          widget.onParameterEdit?.call(toggle.paramName, {'enabled': value});
        ref.read(reasoningEnabledProvider.notifier).state = value;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setBool('reasoning_enabled', value),
        );
      },
      onReasoningEffortToggle: (value) {
        if (effortParam != null)
          widget.onParameterEdit
              ?.call(effortParam.paramName, {'enabled': value});
        ref.read(reasoningEffortEnabledProvider.notifier).state = value;
        // Keep the active effort in sync with the toggle. The remembered
        // value is retained separately and restored only when still valid.
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        if (value) {
          final remembered = ref.read(reasoningEffortMemoryProvider);
          if (effortParam != null &&
              effortParam.isUsable &&
              effortParam.options.contains(remembered)) {
            current[effortParam.paramName] = remembered;
            ref.read(reasoningParamValuesProvider.notifier).state = current;
            ref.read(reasoningEffortProvider.notifier).state = remembered;
          } else {
            if (effortParam != null) {
              current.remove(effortParam.paramName);
              ref.read(reasoningParamValuesProvider.notifier).state = current;
            }
            ref.read(reasoningEffortProvider.notifier).state = '';
          }
        } else {
          if (effortParam != null &&
              current.remove(effortParam.paramName) != null) {
            ref.read(reasoningParamValuesProvider.notifier).state = current;
          }
          ref.read(reasoningEffortProvider.notifier).state = '';
        }
        // Keep reasoningEffortProvider in sync with the map so the two
        // sources of truth can't diverge after an off→on cycle (requests
        // use the map; this string is persisted alongside it).
        if (value && effortParam != null) {
          final mapValue = current[effortParam.paramName];
          if (mapValue != null && mapValue.isNotEmpty) {
            ref.read(reasoningEffortProvider.notifier).state = mapValue;
          } else {
            ref.read(reasoningEffortProvider.notifier).state = '';
          }
        }
      },
      onReasoningParamChanged: (paramName, value) {
        widget.onParameterEdit?.call(paramName, {'value': value});
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        current[paramName] = value;
        ref.read(reasoningParamValuesProvider.notifier).state = current;
        // Sync reasoningEffortProvider when an effort param changes
        // so the effort value is available for API calls (chat_page sends
        // it via ChatAdapter.sendStreamWithTools).
        if (effortParam != null && paramName == effortParam.paramName) {
          ref.read(reasoningEffortProvider.notifier).state = value;
          ref.read(reasoningEffortMemoryProvider.notifier).state = value;
          _persistGlobalReasoningEffort(value);
        }
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
      onReasoningParamToggle: (param, enabled) {
        widget.onParameterEdit?.call(param.paramName, {'enabled': enabled});
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        if (enabled) {
          if (param.options.isNotEmpty) {
            current.putIfAbsent(param.paramName, () => param.options.first);
          } else if (param.type == 'boolean') {
            current[param.paramName] = 'true';
          }
        } else {
          current.remove(param.paramName);
        }
        ref.read(reasoningParamValuesProvider.notifier).state = current;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
    );
  }

  void _showCustomParamsPanel({VoidCallback? back}) {
    Map<String, String> defaultValues() => {
          for (final param in widget.customParams)
            if (param.paramName.trim().isNotEmpty &&
                (param.type == 'json'
                    ? param.defaultValue.trim().isNotEmpty
                    : param.options.isNotEmpty ||
                        (param.optionOrder.isEmpty &&
                            param.defaultValue.trim().isNotEmpty) ||
                        param.type == 'boolean'))
              param.paramName: param.type == 'json'
                  ? param.defaultValue
                  : param.options.isNotEmpty
                      ? param.options.first
                      : param.optionOrder.isEmpty &&
                              param.defaultValue.trim().isNotEmpty
                          ? param.defaultValue
                          : 'true',
        };
    final storedCustomValues = ref.read(customParamValuesProvider);
    final customParamValues = Map<String, String>.from(
      storedCustomValues ?? widget.resolvedCustomSelections ?? defaultValues(),
    );
    var normalizedJsonValues = false;
    for (final param in widget.customParams.where((p) => p.type == 'json')) {
      if (customParamValues.containsKey(param.paramName)) {
        if (param.defaultValue.trim().isEmpty) {
          customParamValues.remove(param.paramName);
          normalizedJsonValues = true;
        } else if (customParamValues[param.paramName] != param.defaultValue) {
          customParamValues[param.paramName] = param.defaultValue;
          normalizedJsonValues = true;
        }
      }
    }
    // Once the panel opens, store the visible defaults as its runtime state;
    // subsequent switches then form the complete set sent with requests.
    if (storedCustomValues == null || normalizedJsonValues) {
      ref.read(customParamValuesProvider.notifier).state =
          Map<String, String>.from(customParamValues);
    }
    showCustomParamsPanel(
      context: context,
      present: (child) =>
          _showFloatingPanel(child, back: back, replace: back != null),
      showBack: back != null,
      customParams: widget.customParams,
      customParamSelections: customParamValues,
      onCustomParamChanged: (paramName, value) {
        widget.onParameterEdit?.call(paramName, {'value': value});
        final current = Map<String, String>.from(
          ref.read(customParamValuesProvider) ?? customParamValues,
        );
        current[paramName] = value;
        ref.read(customParamValuesProvider.notifier).state = current;
      },
      onCustomParamToggle: (param, enabled) {
        widget.onParameterEdit?.call(param.paramName, {'enabled': enabled});
        if (param.paramName.trim().isEmpty) return;
        final current = Map<String, String>.from(
          ref.read(customParamValuesProvider) ?? customParamValues,
        );
        if (enabled) {
          if (param.type == 'json' && param.defaultValue.trim().isNotEmpty) {
            current[param.paramName] = param.defaultValue;
          } else {
            final options = param.optionOrder.isNotEmpty
                ? param.optionOrder
                : param.options;
            if (options.isNotEmpty) {
              if (!options.contains(current[param.paramName])) {
                current[param.paramName] = options.first;
              }
            } else if (param.type == 'boolean') {
              current[param.paramName] = 'true';
            } else if (param.defaultValue.trim().isNotEmpty) {
              current[param.paramName] = param.defaultValue;
            }
          }
        } else {
          current.remove(param.paramName);
        }
        ref.read(customParamValuesProvider.notifier).state = current;
      },
    );
  }
}
