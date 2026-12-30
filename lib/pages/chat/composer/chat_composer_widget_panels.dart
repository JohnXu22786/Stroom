part of 'chat_composer_widget.dart';

// ModalBarrier normally invokes maybePop, which treats outside taps as Back
// and would reopen a parent panel. Outside taps dismiss the entire menu.
class _ComposerPanelRoute extends DialogRoute<void> {
  _ComposerPanelRoute(
      {required super.context,
      required super.builder,
      required super.themes,
      required super.barrierColor,
      super.requestFocus});

  VoidCallback? remeasure;

  @override
  Widget buildModalBarrier() => AnimatedModalBarrier(
        color: animation!.drive(
            ColorTween(begin: Colors.transparent, end: barrierColor)
                .chain(CurveTween(curve: barrierCurve))),
        semanticsLabel: barrierLabel,
        onDismiss: () {
          if (isCurrent) navigator?.pop();
        },
      );
}

// Material paints discrete dots half a track height in from each end,
// but maps pointer positions using the continuous track rectangle. Match
// those bounds so tapping an outer dot selects the actual endpoint.
class _EffortTrack extends RoundedRectSliderTrackShape {
  const _EffortTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final track = super.getPreferredRect(
        parentBox: parentBox,
        offset: offset,
        sliderTheme: sliderTheme,
        isEnabled: isEnabled,
        isDiscrete: isDiscrete);
    if (isDiscrete || track.width <= track.height) return track;
    return Rect.fromCenter(
        center: track.center,
        width: track.width - track.height,
        height: track.height);
  }
}

// Only the area immediately behind the effort control loses focus. Keep
// this layer behind the text and slider, never on the full-screen barrier.
class _EffortBackdrop extends StatelessWidget {
  const _EffortBackdrop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
        top: -100,
        left: -68,
        right: -68,
        bottom: 0,
        child: IgnorePointer(
          child: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: CustomPaint(
                painter: _EffortFade(cs.surface.withValues(alpha: .8)),
              ),
            ),
          ),
        ),
      ),
      child,
    ]);
  }
}

// Paint directly into the filter's layer so the opacity gradient masks
// the blurred pixels together with their tint. A surrounding ShaderMask
// isolates the filter from the chat content it needs to sample.
class _EffortFade extends CustomPainter {
  const _EffortFade(this.tint);
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const clear = Colors.transparent;
    const opaque = Colors.white;
    canvas.drawRect(rect, Paint()..color = tint);
    final mask = Paint()..blendMode = BlendMode.dstIn;
    for (final gradient in const [
      LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [clear, Color(0x33ffffff), opaque, opaque, clear],
        stops: [0, .16, .44, .85, 1],
      ),
      LinearGradient(
        colors: [clear, opaque, opaque, clear],
        stops: [0, .16, .84, 1],
      ),
    ]) {
      canvas.drawRect(rect, mask..shader = gradient.createShader(rect));
    }
  }

  @override
  bool shouldRepaint(_EffortFade oldDelegate) => oldDelegate.tint != tint;
}

extension _ChatComposerPanelsExt on ChatComposerWidgetState {
  // ═══════════════════════════════════════════════════════════════
  // Settings panels
  // ═══════════════════════════════════════════════════════════════

  void _showFloatingPanel(Widget child,
      {double width = 460, VoidCallback? back, bool transparent = false}) {
    final box = context.findRenderObject() as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final x = (origin.dx + box.size.width / 2);
    final navigator = Navigator.of(context);
    double? anchorWidth;
    // DialogRoute supplies SafeArea, Dialog supplies the keyboard inset.
    // Tall drafts can take more than half the viewport. Let the slider
    // scroll within the space above them instead of overlapping the draft.
    double composerInset() {
      final viewport = Scrollable.maybeOf(context, axis: Axis.vertical)
          ?.context
          .findRenderObject() as RenderBox?;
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
      return (available - space)
          .clamp(0.0, transparent ? available : available / 2);
    }

    var bottom = composerInset();
    late final _ComposerPanelRoute route;
    route = _ComposerPanelRoute(
        context: context,
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        // Composer panels must not take focus from the composing field.
        requestFocus: false,
        barrierColor: transparent
            ? Colors.transparent
            : Theme.of(context).colorScheme.scrim.withValues(alpha: .12),
        builder: (ctx) {
          return LayoutBuilder(builder: (ctx, constraints) {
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
            return StatefulBuilder(builder: (ctx, refresh) {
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
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => route.remeasure?.call());
              // Short editing layouts leave only the header visible above
              // the composer. Give the slider all of that space to scroll.
              final compact = transparent && available - bottom < 108;
              final content = Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: 12, vertical: compact ? 0 : 12),
                child: LayoutBuilder(builder: (ctx, bounds) {
                  if (transparent || bounds.maxHeight >= 210) return child;
                  return SingleChildScrollView(
                      child: SizedBox(height: 280, child: child));
                }),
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
                    backgroundColor: transparent
                        ? Colors.transparent
                        : cs.brightness == Brightness.light
                            ? cs.surfaceContainerLowest
                            : cs.surfaceContainerHigh,
                    elevation: transparent ? 0 : 5,
                    shadowColor: cs.shadow.withValues(alpha: .25),
                    surfaceTintColor: Colors.transparent,
                    insetAnimationDuration: transparent
                        ? Duration.zero
                        : const Duration(milliseconds: 100),
                    insetPadding:
                        EdgeInsets.fromLTRB(14, compact ? 0 : 12, 14, bottom),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24)),
                    constraints: BoxConstraints(
                        maxWidth: width,
                        maxHeight:
                            (constraints.maxHeight * .72).clamp(0.0, 560.0)),
                    child:
                        transparent ? _EffortBackdrop(child: content) : content,
                  ));
            });
          });
        });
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
    _showFloatingPanel(_ModelPicker(
      key: GlobalKey(),
      providers: {
        for (final model in tabs) model.providerConfigId: model.providerName
      },
      models: models,
      selected: selected == null ? null : _identity(selected),
      preferences: prefs,
      select: (id) {
        // Resolve against the latest configuration in case it was reordered
        // while the picker was open. API IDs alone can match multiple rows.
        final index =
            widget.availableModels.indexWhere((m) => _identity(m) == id);
        if (index >= 0) widget.onModelSelected(index);
      },
      reorder: _showModelOrder,
    ));
  }

  void _showEffortSlider(ReasoningParam param, String value,
      {VoidCallback? returnToSettings}) {
    final values = param.options;
    var index = values.indexOf(value);
    if (index < 0) {
      _showReasoningPanel();
      return;
    }
    _showFloatingPanel(StatefulBuilder(builder: (ctx, setLocal) {
      final cs = Theme.of(ctx).colorScheme;
      return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(values[index],
            style: Theme.of(ctx)
                .textTheme
                .titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center),
        const SizedBox(height: 16),
        Container(
            decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: Color.alphaBlend(
                    cs.onSurface.withValues(alpha: .08), cs.surface)),
            padding: const EdgeInsets.all(10),
            child: LayoutBuilder(builder: (ctx, bounds) {
              // Flutter suppresses every tick if spacing is below three
              // diameters. Preserve all stops on narrow, many-option tracks.
              const height = 48.0;
              final tickRadius =
                  ((bounds.maxWidth - height) / (values.length - 1) / 6.1)
                      .clamp(0.0, 5.0);
              return SliderTheme(
                  data: SliderTheme.of(ctx).copyWith(
                    trackHeight: height,
                    trackShape: const _EffortTrack(),
                    thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 20,
                        elevation: 0,
                        pressedElevation: 0),
                    activeTrackColor: cs.primary,
                    inactiveTrackColor: Colors.transparent,
                    activeTickMarkColor: cs.onPrimary.withValues(alpha: .36),
                    inactiveTickMarkColor: cs.onSurface.withValues(alpha: .24),
                    tickMarkShape:
                        RoundSliderTickMarkShape(tickMarkRadius: tickRadius),
                    thumbColor: Colors.white,
                    thumbSize: const WidgetStatePropertyAll(Size.square(40)),
                    showValueIndicator: ShowValueIndicator.never,
                  ),
                  child: MergeSemantics(
                      child: Semantics(
                          label: AppLocalizations.of(ctx)!.chatReasoningEffort,
                          child: Slider(
                            padding: EdgeInsets.zero,
                            value: index.toDouble(),
                            max: (values.length - 1).toDouble(),
                            divisions: values.length - 1,
                            semanticFormatterCallback: (v) => values[v.round()],
                            onChanged: (v) {
                              if (!mounted ||
                                  !_panelRoutes.contains(ModalRoute.of(ctx))) {
                                return;
                              }
                              setLocal(() => index = v.round());
                              ref
                                  .read(reasoningParamValuesProvider.notifier)
                                  .state = {
                                ...ref.read(reasoningParamValuesProvider),
                                param.paramName: values[index]
                              };
                              ref.read(reasoningEffortProvider.notifier).state =
                                  values[index];
                            },
                          ))));
            })),
        const SizedBox(height: 6),
        TextButton.icon(
            icon: const Icon(Icons.chevron_right, size: 16),
            iconAlignment: IconAlignment.end,
            onPressed: () {
              Navigator.pop(ctx);
              if (returnToSettings != null) {
                returnToSettings();
                return;
              }
              _showReasoningPanel(back: () {
                final current =
                    ref.read(reasoningParamValuesProvider)[param.paramName];
                if (ref.read(reasoningEffortEnabledProvider) &&
                    current != null &&
                    values.contains(current)) {
                  _showEffortSlider(param, current);
                }
              });
            },
            label: ConstrainedText(
                AppLocalizations.of(ctx)!.chatReasoningSettings,
                maxLines: 1)),
      ]));
    }), width: 354, transparent: true, back: returnToSettings);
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

  void _showToolsPanel({VoidCallback? back}) {
    showToolsPanel(
      context: context,
      present: (child) => _showFloatingPanel(child, back: back),
      showBack: back != null,
      tools: widget.mcpTools,
      enabledTools: widget.enabledTools,
      onToolToggle: (toolName, enabled) {
        final current = Set<String>.from(widget.enabledTools);
        if (enabled) {
          current.add(toolName);
        } else {
          current.remove(toolName);
        }
        widget.onEnabledToolsChanged(current);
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
      openEffort: (param, value) => _showEffortSlider(param, value,
          returnToSettings: () => _showReasoningPanel(back: back)),
      openCustom: () =>
          _showCustomParamsPanel(back: () => _showReasoningPanel(back: back)),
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
        final current =
            Map<String, String>.from(ref.read(reasoningParamValuesProvider));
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
    showCustomReasoningParamsPanel(
      context: context,
      present: (child) => _showFloatingPanel(child, back: back),
      showBack: back != null,
      reasoningEnabled: ref.read(reasoningEnabledProvider),
      reasoningParamSelections: ref.read(reasoningParamValuesProvider),
      reasoningParams: widget.reasoningParams,
      onReasoningParamChanged: (paramName, value) {
        final current = Map<String, String>.from(
          ref.read(reasoningParamValuesProvider),
        );
        current[paramName] = value;
        ref.read(reasoningParamValuesProvider.notifier).state = current;
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setString('reasoning_params', current.toString()),
        );
      },
      onCustomParamToggle: (ReasoningParam param, enabled) {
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
      configuredCustomParams: widget.customParams,
      configuredCustomParamSelections: customParamValues,
      onConfiguredCustomParamChanged: (paramName, value) {
        final current = Map<String, String>.from(
          ref.read(customParamValuesProvider) ?? customParamValues,
        );
        current[paramName] = value;
        ref.read(customParamValuesProvider.notifier).state = current;
      },
      onConfiguredCustomParamToggle: (param, enabled) {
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
