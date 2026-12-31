part of 'chat_composer_widget.dart';

typedef _ReferenceItem = ({
  String id,
  String name,
  String description,
  bool skill,
});

// ModalBarrier normally invokes maybePop, which treats outside taps as Back
// and would reopen a parent panel. Outside taps dismiss the entire menu.
class _ComposerPanelRoute extends DialogRoute<void> {
  _ComposerPanelRoute({
    required super.context,
    required super.builder,
    required super.themes,
    required super.barrierColor,
    super.requestFocus,
    required this.reducedMotion,
    this.initialBarrierProgress = 0,
  });

  final bool reducedMotion;
  final double initialBarrierProgress;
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
    super.dispose();
  }

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 240);

  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 180);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reducedMotion) return child;
    final transform = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: animation,
      child: AnimatedBuilder(
        animation: transform,
        child: ScaleTransition(
          alignment: Alignment.bottomCenter,
          scale: transform.drive(
            Tween<double>(
              begin: .95,
              end: 1,
            ).chain(CurveTween(curve: Curves.easeOutCubic)),
          ),
          child: child,
        ),
        builder: (context, scaledChild) => Transform.translate(
          key: const ValueKey('composer-panel-translation'),
          offset: Offset(0, 10 * (1 - transform.value)),
          child: scaledChild,
        ),
      ),
    );
  }

  VoidCallback? remeasure;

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

  Future<void> _loadMentionSkillCatalog() async {
    final requestId = ++_mentionCatalogRequestId;
    _mentionCatalogLoading = true;
    _mentionCatalogFailed = false;
    _mentionOverlayEntry?.markNeedsBuild();
    try {
      final catalog = await SkillToolService.availableSkillCatalog();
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
                  child: ListView.builder(
                    controller: _mentionListScrollController,
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    itemExtent: 54,
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final accent =
                          item.skill ? cs.primary : const Color(0xFF16A893);
                      final selected = index == _mentionHighlightedIndex;
                      final kind = item.skill ? strings.chatSkills : 'MCP';
                      return Semantics(
                        button: true,
                        selected: selected,
                        label: '${item.name}, $kind',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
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
                                        color: accent.withValues(alpha: .14),
                                        borderRadius: BorderRadius.circular(11),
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
            child: FadeTransition(
              key: const ValueKey('chat-reference-transition'),
              opacity: _mentionTransitionController,
              child: SlideTransition(
                position: _mentionTransitionController.drive(
                  Tween<Offset>(
                    begin: const Offset(0, .025),
                    end: Offset.zero,
                  ).chain(CurveTween(curve: Curves.easeOutCubic)),
                ),
                child: ScaleTransition(
                  alignment: Alignment.bottomCenter,
                  scale: _mentionTransitionController.drive(
                    Tween<double>(
                      begin: .95,
                      end: 1,
                    ).chain(CurveTween(curve: Curves.easeOutCubic)),
                  ),
                  child: SizedBox(width: panelWidth, child: panel),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showFloatingPanel(
    Widget child, {
    double width = 460,
    VoidCallback? back,
  }) {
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
                    builder: (ctx, bounds) {
                      if (bounds.maxHeight >= 210) return child;
                      return SingleChildScrollView(
                        child: SizedBox(height: 280, child: child),
                      );
                    },
                  ),
                );
                return PopScope(
                  canPop: back == null,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop && back != null && mounted) {
                      Navigator.pop(ctx);
                      back();
                    }
                  },
                  child: Dialog(
                    alignment: Alignment(alignment, 1),
                    backgroundColor: cs.brightness == Brightness.light
                        ? cs.surfaceContainerLowest
                        : cs.surfaceContainerHigh,
                    elevation: 5,
                    shadowColor: cs.shadow.withValues(alpha: .25),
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
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    clipBehavior: Clip.antiAlias,
                    constraints: BoxConstraints(
                      maxWidth: width,
                      maxHeight: (constraints.maxHeight * .72).clamp(
                        0.0,
                        560.0,
                      ),
                    ),
                    child: content,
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
        ref.read(reasoningEnabledProvider.notifier).state = value;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setBool('reasoning_enabled', value),
        );
      },
      onReasoningEffortToggle: (value) {
        ref.read(reasoningEffortEnabledProvider.notifier).state = value;
        // Keep the effort value in sync with the toggle: enabling writes
        // the default option (so the chip shows the value and the request
        // sends it), disabling removes it (so it stops being sent).
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        if (value) {
          // 运行时开关以已选值为准：开启时写入默认选项。布尔类型无选项
          // 值，开关即值（写入 'true'，与自定义参数面板的布尔约定一致）。
          if (effortParam != null &&
              (current[effortParam.paramName]?.isNotEmpty ?? false) != true) {
            if (effortParam.options.isNotEmpty) {
              current[effortParam.paramName] = effortParam.options.first;
              ref.read(reasoningParamValuesProvider.notifier).state = current;
            } else if (effortParam.type == 'boolean') {
              current[effortParam.paramName] = 'true';
              ref.read(reasoningParamValuesProvider.notifier).state = current;
            }
          }
        } else {
          if (effortParam != null &&
              current.remove(effortParam.paramName) != null) {
            ref.read(reasoningParamValuesProvider.notifier).state = current;
          }
        }
        // Keep reasoningEffortProvider in sync with the map so the two
        // sources of truth can't diverge after an off→on cycle (requests
        // use the map; this string is persisted alongside it).
        if (value && effortParam != null) {
          final mapValue = current[effortParam.paramName];
          if (mapValue != null && mapValue.isNotEmpty) {
            ref.read(reasoningEffortProvider.notifier).state = mapValue;
          } else if (effortParam.enabled && effortParam.options.isNotEmpty) {
            ref.read(reasoningEffortProvider.notifier).state =
                effortParam.options.first;
          }
        }
        // Effort toggle state is auto-persisted via the ref.listen in
        // chat_page.dart's _persistCurrentReasoningSettings mechanism.
      },
      onReasoningParamChanged: (paramName, value) {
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
        }
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
      onReasoningParamToggle: (param, enabled) {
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
      storedCustomValues ?? defaultValues(),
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
      present: (child) => _showFloatingPanel(child, back: back),
      showBack: back != null,
      customParams: widget.customParams,
      customParamSelections: customParamValues,
      onCustomParamChanged: (paramName, value) {
        final current = Map<String, String>.from(
          ref.read(customParamValuesProvider) ?? customParamValues,
        );
        current[paramName] = value;
        ref.read(customParamValuesProvider.notifier).state = current;
      },
      onCustomParamToggle: (param, enabled) {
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
