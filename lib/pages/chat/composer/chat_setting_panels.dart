import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/provider_config.dart'
    show CustomParam, ReasoningParam, findEffortParam;
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';

import 'setting_panels_shared.dart';

import '../../../widgets/constrained_text.dart';

// ═══════════════════════════════════════════════════════════════
// Model Panel
// ═══════════════════════════════════════════════════════════════

// A switch and its adjacent label are one screen-reader control.
Widget _switchRow({required List<Widget> children}) =>
    MergeSemantics(child: Row(children: children));

class _ReasoningEffortTrack extends RoundedRectSliderTrackShape {
  const _ReasoningEffortTrack({required this.tickCount});

  final int tickCount;

  // The continuous slider uses this rect for both hit testing and thumb
  // travel. Inset it once, without Flutter's extra rounded-track clamp.
  @override
  bool get isRounded => false;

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
      isDiscrete: isDiscrete,
    );
    if (track.width <= track.height) return track;
    return Rect.fromCenter(
      center: track.center,
      width: track.width - track.height,
      height: track.height,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    // Paint the full rounded rail, including the caps beyond thumb travel.
    const RoundedRectSliderTrackShape().paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final tick = sliderTheme.tickMarkShape!;
    final spacing = rect.width / (tickCount - 1);
    final size = tick.getPreferredSize(
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
    );
    if (spacing < 3 * size.width) return;
    for (var index = 0; index < tickCount; index++) {
      tick.paint(
        context,
        Offset(rect.left + index * spacing, rect.center.dy),
        parentBox: parentBox,
        sliderTheme: sliderTheme,
        enableAnimation: enableAnimation,
        textDirection: textDirection,
        thumbCenter: thumbCenter,
        isEnabled: isEnabled,
      );
    }
  }
}

class _EffortOptionLabel extends StatefulWidget {
  const _EffortOptionLabel({
    required this.value,
    required this.index,
    required this.style,
  });

  final String value;
  final int index;
  final TextStyle? style;

  @override
  State<_EffortOptionLabel> createState() => _EffortOptionLabelState();
}

class _AnimatedEffortSlider extends StatefulWidget {
  const _AnimatedEffortSlider({
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
  });

  final int value;
  final List<String> options;
  final String label;
  final ValueChanged<double> onChanged;

  @override
  State<_AnimatedEffortSlider> createState() => _AnimatedEffortSliderState();
}

class _AnimatedEffortSliderState extends State<_AnimatedEffortSlider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;
  final FocusNode _sliderFocusNode = FocusNode(canRequestFocus: false);
  double _from = 0;
  double _to = 0;
  Offset? _pointerOrigin;
  bool _dragging = false;
  bool _hasFocus = false;
  bool? _reducedMotion;
  late int _lastEmittedIndex;

  double get _value => _from + (_to - _from) * _curve.value;

  @override
  void initState() {
    super.initState();
    _lastEmittedIndex = widget.value;
    _from = _to = widget.value.toDouble();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() => setState(() {}));
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic);
  }

  @override
  void didUpdateWidget(covariant _AnimatedEffortSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) _lastEmittedIndex = widget.value;
    if (!listEquals(widget.options, oldWidget.options)) {
      _controller.stop();
      _from = _to = widget.value.toDouble();
      _controller.value = 1;
      return;
    }
    if (widget.value != oldWidget.value && !_dragging) {
      _from = _value;
      _to = widget.value.toDouble();
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.stop();
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion && _reducedMotion == false && _controller.isAnimating) {
      _controller.stop();
      _from = _to = widget.value.toDouble();
      _controller.value = 1;
    }
    _reducedMotion = reducedMotion;
  }

  void _pointerDown(PointerDownEvent event) {
    _pointerOrigin = event.position;
    _dragging = false;
  }

  void _pointerMove(PointerMoveEvent event) {
    if (!_dragging &&
        _pointerOrigin != null &&
        (event.position - _pointerOrigin!).distance > kTouchSlop) {
      _dragging = true;
      _controller.stop();
      _from = _to = _value;
      _controller.value = 1;
    }
  }

  void _pointerEnd(PointerEvent event) {
    _pointerOrigin = null;
    if (_dragging) {
      _from = _value;
      _to = widget.value.toDouble();
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
    _dragging = false;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final decrease = event.logicalKey == LogicalKeyboardKey.arrowDown ||
        (event.logicalKey == LogicalKeyboardKey.arrowLeft && !rtl) ||
        (event.logicalKey == LogicalKeyboardKey.arrowRight && rtl);
    final increase = event.logicalKey == LogicalKeyboardKey.arrowUp ||
        (event.logicalKey == LogicalKeyboardKey.arrowRight && !rtl) ||
        (event.logicalKey == LogicalKeyboardKey.arrowLeft && rtl);
    if (!decrease && !increase) return KeyEventResult.ignored;
    final next = (widget.value + (increase ? 1 : -1)).clamp(
      0,
      widget.options.length - 1,
    );
    _emitValue(next.toDouble());
    return KeyEventResult.handled;
  }

  void _emitValue(double value) {
    final next = value.round().clamp(0, widget.options.length - 1);
    if (next == _lastEmittedIndex) return;
    _lastEmittedIndex = next;
    widget.onChanged(next.toDouble());
  }

  void _onFocusChange(bool focused) {
    if (_hasFocus == focused) return;
    setState(() => _hasFocus = focused);
  }

  @override
  void dispose() {
    _controller.dispose();
    _sliderFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _pointerDown,
        onPointerMove: _pointerMove,
        onPointerUp: _pointerEnd,
        onPointerCancel: _pointerEnd,
        child: Semantics(
          slider: true,
          label: widget.label,
          value: widget.options[widget.value],
          increasedValue: widget.value < widget.options.length - 1
              ? widget.options[widget.value + 1]
              : null,
          decreasedValue:
              widget.value > 0 ? widget.options[widget.value - 1] : null,
          onIncrease: widget.value < widget.options.length - 1
              ? () => _emitValue((widget.value + 1).toDouble())
              : null,
          onDecrease: widget.value > 0
              ? () => _emitValue((widget.value - 1).toDouble())
              : null,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: StadiumBorder(
                side: BorderSide(
                  color: _hasFocus
                      ? Theme.of(context).colorScheme.primary
                      : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
            child: Focus(
              onKeyEvent: _onKeyEvent,
              onFocusChange: _onFocusChange,
              child: ExcludeSemantics(
                child: Slider(
                  padding: EdgeInsets.zero,
                  value: _value,
                  max: (widget.options.length - 1).toDouble(),
                  focusNode: _sliderFocusNode,
                  onChanged: (value) {
                    if (_dragging) {
                      _from = _to = value;
                      _controller.value = 1;
                    }
                    _emitValue(value);
                  },
                ),
              ),
            ),
          ),
        ),
      );
}

class _EffortOptionLabelState extends State<_EffortOptionLabel> {
  double _direction = 1;

  @override
  void didUpdateWidget(covariant _EffortOptionLabel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final labelHeight = (widget.style?.fontSize ?? 19) *
        textScale *
        (widget.style?.height ?? 1.2);
    return ClipRect(
      child: SizedBox(
        height: labelHeight,
        child: AnimatedSwitcher(
          duration:
              reducedMotion ? Duration.zero : const Duration(milliseconds: 240),
          switchInCurve: Curves.easeInOutCubic,
          switchOutCurve: Curves.easeInOutCubic,
          layoutBuilder: (currentChild, previousChildren) => Stack(
            alignment: Alignment.center,
            children: <Widget>[
              ...previousChildren,
              if (currentChild != null) currentChild,
            ],
          ),
          transitionBuilder: (child, animation) {
            final incoming = child.key == ValueKey<int>(widget.index);
            final position = incoming
                ? Tween<Offset>(
                    begin: Offset(0, _direction),
                    end: Offset.zero,
                  ).animate(animation)
                : Tween<Offset>(
                    begin: Offset(0, -_direction),
                    end: Offset.zero,
                  ).animate(animation);
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(position: position, child: child),
            );
          },
          child: Text(
            widget.value,
            key: ValueKey<int>(widget.index),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}

Widget _panelHeading(BuildContext context, String title, {bool back = false}) {
  final cs = Theme.of(context).colorScheme;
  final l = AppLocalizations.of(context)!;
  return Row(
    children: [
      if (back)
        IconButton(
          onPressed: () => Navigator.maybePop(context),
          tooltip: l.actionBack,
          icon: Icon(Icons.arrow_back, color: cs.primary, size: 19),
        )
      else
        const SizedBox(width: 48),
      Expanded(
        child: ConstrainedText(
          title,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      IconButton(
        onPressed: () => Navigator.pop(context),
        tooltip: l.actionClose,
        icon: Icon(Icons.close, color: cs.primary, size: 19),
      ),
    ],
  );
}

/// Shows a modal bottom sheet for selecting the AI model.
/// Supports drag-and-drop reordering via [onModelsReordered].
void showModelPanel({
  ValueChanged<Widget>? present,
  required BuildContext context,
  required List<String> models,
  List<String>? modelIdentities,
  required int selectedModelIndex,
  required ValueChanged<int> onModelSelected,
  ValueChanged<String>? onModelIdentitySelected,
  ValueChanged<List<String>>? onModelsReordered,
  ValueChanged<List<String>>? onModelIdentitiesReordered,
}) {
  var localSelectedIndex = selectedModelIndex;
  var localModels = List<String>.from(models);
  final localModelIdentities =
      modelIdentities == null ? null : List<String>.from(modelIdentities);

  void handleReorder(int oldIndex, int newIndex) {
    // onReorderItem 的 newIndex 已是移除 oldIndex 项之后调整过的索引，
    // 不能再做 `if (newIndex > oldIndex) newIndex--;`（那是旧 onReorder
    // 回调的写法，双重调整会导致向下拖动一格无效）。
    final item = localModels.removeAt(oldIndex);
    localModels.insert(newIndex, item);
    if (localModelIdentities != null) {
      final identity = localModelIdentities.removeAt(oldIndex);
      localModelIdentities.insert(newIndex, identity);
    }

    // Update selected index to follow the dragged model
    if (localSelectedIndex == oldIndex) {
      localSelectedIndex = newIndex;
    } else if (oldIndex < localSelectedIndex &&
        newIndex >= localSelectedIndex) {
      localSelectedIndex--;
    } else if (oldIndex > localSelectedIndex &&
        newIndex <= localSelectedIndex) {
      localSelectedIndex++;
    }

    onModelsReordered?.call(List<String>.from(localModels));
    if (localModelIdentities != null) {
      onModelIdentitiesReordered?.call(List<String>.from(localModelIdentities));
    }
  }

  _showSettings(
    context: context,
    present: present,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return StatefulBuilder(
        builder: (context, setState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: Column(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  if (present == null)
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (present != null)
                    _panelHeading(
                      ctx,
                      AppLocalizations.of(ctx)!.chatSelectModel,
                    )
                  else
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.teal.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.smart_toy_outlined,
                            size: 18,
                            color: Colors.teal,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ConstrainedText(
                            AppLocalizations.of(context)!.chatSelectModel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  SizedBox(height: present == null ? 16 : 8),
                  if (localModels.isEmpty)
                    Flexible(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              AppLocalizations.of(context)!
                                  .chatNoModelsAvailable,
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ReorderableListView.builder(
                        shrinkWrap: true,
                        buildDefaultDragHandles: false,
                        itemCount: localModels.length,
                        onReorderItem: (oldIndex, newIndex) {
                          handleReorder(oldIndex, newIndex);
                        },
                        proxyDecorator: (child, index, animation) {
                          return AnimatedBuilder(
                            animation: animation,
                            builder: (context, child) {
                              final elevation = Tween<double>(
                                begin: 0,
                                end: 4,
                              ).animate(animation).value;
                              return Material(
                                elevation: elevation,
                                color: Colors.transparent,
                                shadowColor: Colors.black26,
                                borderRadius: BorderRadius.circular(12),
                                clipBehavior: Clip.antiAlias,
                                child: child,
                              );
                            },
                            child: child,
                          );
                        },
                        itemBuilder: (context, i) {
                          final isSelected = localSelectedIndex == i;
                          return Padding(
                            key: ValueKey('model_${localModels[i]}_$i'),
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Card(
                              elevation: 0,
                              clipBehavior: Clip.antiAlias,
                              color: isSelected
                                  ? cs.primaryContainer
                                  : cs.surfaceContainerHighest.withValues(
                                      alpha: 0.3,
                                    ),
                              child: ListTile(
                                dense: true,
                                // 与工具面板的开关行一致：M3 ListTile 默认
                                // contentPadding 为 start 16 / end 24，改为
                                // 对称 16，使拖动手柄/勾选图标与文字到边缘
                                // 的距离一致。
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                leading: ReorderableDragStartListener(
                                  index: i,
                                  child: Icon(
                                    Icons.drag_indicator,
                                    size: 20,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                title: Text(
                                  localModels[i],
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: cs.onSurface,
                                  ),
                                ),
                                trailing: isSelected
                                    ? Icon(
                                        Icons.check,
                                        size: 18,
                                        color: cs.primary,
                                      )
                                    : null,
                                onTap: () {
                                  setState(() => localSelectedIndex = i);
                                  final identity = localModelIdentities;
                                  if (identity != null &&
                                      onModelIdentitySelected != null) {
                                    onModelIdentitySelected(identity[i]);
                                  } else {
                                    onModelSelected(i);
                                  }
                                  Navigator.pop(context);
                                },
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

// ═══════════════════════════════════════════════════════════════
// Tools Panel
// ═══════════════════════════════════════════════════════════════

void _showSettings({
  required BuildContext context,
  required ValueChanged<Widget>? present,
  required WidgetBuilder builder,
}) {
  if (present != null) {
    present(Builder(builder: builder));
    return;
  }
  showModalBottomSheet(
    context: context,
    useRootNavigator: true,
    constraints: modalBottomSheetWidthConstraints(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: builder,
  );
}

/// Shows a modal bottom sheet for toggling MCP tools.
void showToolsPanel({
  required BuildContext context,
  ValueChanged<Widget>? present,
  bool showBack = false,
  required List<ToolDefinition> tools,
  required Set<String> enabledTools,
  required void Function(String toolName, bool enabled) onToolToggle,
}) {
  var localEnabledTools = Set<String>.from(enabledTools);
  _showSettings(
    context: context,
    present: present,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return StatefulBuilder(
        builder: (context, setState) {
          return SafeArea(
            child: Padding(
              padding: present == null
                  ? const EdgeInsets.fromLTRB(16, 12, 16, 24)
                  : const EdgeInsets.all(4),
              child: Column(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  if (present == null)
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (present != null)
                    _panelHeading(
                      ctx,
                      AppLocalizations.of(ctx)!.chatAvailableTools,
                      back: showBack,
                    )
                  else
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: cs.tertiary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(
                            Icons.build_outlined,
                            size: 18,
                            color: cs.tertiary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ConstrainedText(
                            AppLocalizations.of(context)!.chatAvailableTools,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  SizedBox(height: present == null ? 16 : 8),
                  if (tools.isEmpty)
                    Flexible(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              AppLocalizations.of(context)!
                                  .chatNoToolsAvailable,
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        itemCount: tools.length,
                        itemBuilder: (context, index) {
                          final tool = tools[index];
                          final isEnabled = localEnabledTools.contains(
                            tool.name,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Material(
                              color: present != null
                                  ? Colors.transparent
                                  : cs.surfaceContainerHighest.withValues(
                                      alpha: 0.3,
                                    ),
                              borderRadius: BorderRadius.circular(8),
                              child: SwitchListTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                dense: true,
                                // M3 ListTile 默认 contentPadding 为
                                // start 16 / end 24，导致开关比文字更远离
                                // 边缘。改为对称 16，与推理/自定义参数面板
                                // 的开关行（horizontal 16）保持一致。
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                value: isEnabled,
                                onChanged: (enabled) {
                                  setState(() {
                                    if (enabled) {
                                      localEnabledTools.add(tool.name);
                                    } else {
                                      localEnabledTools.remove(tool.name);
                                    }
                                  });
                                  onToolToggle(tool.name, enabled);
                                },
                                activeThumbColor:
                                    present == null ? cs.primary : cs.onPrimary,
                                activeTrackColor:
                                    present == null ? null : cs.primary,
                                title: ConstrainedText(
                                  tool.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: cs.onSurface,
                                  ),
                                ),
                                subtitle: tool.description.isNotEmpty
                                    ? ConstrainedText(
                                        tool.description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

// ═══════════════════════════════════════════════════════════════
// Reasoning Panel
// ═══════════════════════════════════════════════════════════════

Widget _reasoningExtraParamRow({
  required BuildContext context,
  required ReasoningParam param,
  required bool panelPresented,
  required bool reasoningEnabled,
  required String? selectedValue,
  required ValueChanged<bool> onToggle,
  required ValueChanged<String> onSelect,
}) {
  final cs = Theme.of(context).colorScheme;
  final missingOptions = param.options.isEmpty && param.type != 'boolean';
  final showSelection = (reasoningEnabled || panelPresented) &&
      (selectedValue?.isNotEmpty ?? false);
  final currentValue =
      selectedValue ?? (param.options.isNotEmpty ? param.options.first : '');

  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: panelPresented
                ? Colors.transparent
                : cs.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: EdgeInsets.symmetric(
            horizontal: panelPresented ? 6 : 16,
            vertical: 4,
          ),
          child: _switchRow(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      param.paramName,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface,
                      ),
                    ),
                    if (missingOptions)
                      Text(
                        AppLocalizations.of(context)!.chatNoOptionValues,
                        style: TextStyle(
                          fontSize: 11,
                          color: cs.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                      ),
                  ],
                ),
              ),
              if (!missingOptions)
                Switch(
                  value: showSelection,
                  activeThumbColor: panelPresented ? cs.onPrimary : cs.primary,
                  activeTrackColor: panelPresented ? cs.primary : null,
                  onChanged: reasoningEnabled ? onToggle : null,
                ),
            ],
          ),
        ),
        AnimatedSize(
          alignment: Alignment.topCenter,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          clipBehavior: Clip.hardEdge,
          child: showSelection && param.options.isNotEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: param.options.map((option) {
                      return _OptionChip(
                        flat: panelPresented,
                        label: option,
                        selected: currentValue == option,
                        onTap: reasoningEnabled ? () => onSelect(option) : null,
                      );
                    }).toList(),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    ),
  );
}

/// Shows a modal bottom sheet for reasoning settings.
/// [reasoningParams] is the list of configurable reasoning parameters from the
/// current model. Each param has a [paramName] and [options] (user-defined list
/// of selectable values). When [reasoningParams] is empty, the panel shows a
/// disabled state.
///
/// The panel contains the global reasoning toggle, effort toggle and all
/// additional model reasoning parameters.
///
/// The effort section is ALWAYS visible — the effort toggle is independent
/// of the global reasoning toggle. Whether the effort param is actually
/// SENT is decided at request time: it is only included when the global
/// reasoning toggle is on (see ChatService._buildExtraParams).
///
void showReasoningPanel({
  required BuildContext context,
  ValueChanged<Widget>? present,
  bool showBack = false,
  required bool reasoningEnabled,
  required bool reasoningEffortEnabled,
  required Map<String, String> reasoningParamSelections,
  required List<ReasoningParam> reasoningParams,
  required ValueChanged<bool> onReasoningToggle,
  required ValueChanged<bool> onReasoningEffortToggle,
  required void Function(String paramName, String value)
      onReasoningParamChanged,
  void Function(ReasoningParam param, bool enabled)? onReasoningParamToggle,
}) {
  var localEnabled = reasoningEnabled;
  var localEffortEnabled = reasoningEffortEnabled;
  var localSelections = Map<String, String>.from(reasoningParamSelections);

  // Find the effort param (the one marked as isEffortParam=true, with a
  // legacy fallback for models saved before the flag existed)
  final ReasoningParam? effortParam = findEffortParam(reasoningParams);

  // The global reasoning switch controls the configured reasoning toggle,
  // so it is available only when that toggle has a complete configuration.
  final hasReasoningToggle = reasoningParams.any(
    (p) => p.isReasoningToggle && p.isFilledToggle,
  );
  // Other controls still use their own usable parameter configuration.
  final hasParams = reasoningParams.any((p) => p.isUsable);
  final hasEffortParam = effortParam != null;
  final additionalReasoningParams = reasoningParams
      .where(
        (param) =>
            param.paramName.trim().isNotEmpty &&
            !param.isReasoningToggle &&
            !param.isEffortParam &&
            param != effortParam,
      )
      .toList();
  // 力度参数「可用」：有选项值，或布尔类型（布尔无选项值，开关即值，
  // 与自定义参数面板的布尔约定一致）。仅声明参数名且非布尔 → 不可用。
  final effortUsable = hasEffortParam && effortParam.isUsable;

  _showSettings(
    context: context,
    present: present,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return StatefulBuilder(
        builder: (context, setState) {
          return SafeArea(
            child: Padding(
              padding: present == null
                  ? const EdgeInsets.fromLTRB(16, 12, 16, 24)
                  : const EdgeInsets.all(4),
              child: Column(
                mainAxisSize:
                    present == null ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  if (present == null)
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (present != null)
                    _panelHeading(
                      ctx,
                      AppLocalizations.of(ctx)!.chatReasoningSettings,
                      back: showBack,
                    )
                  else
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.purple.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.psychology_outlined,
                            size: 18,
                            color: Colors.purple,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ConstrainedText(
                            AppLocalizations.of(context)!.chatReasoningSettings,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  SizedBox(height: present == null ? 16 : 8),
                  Flexible(
                    fit: present == null ? FlexFit.tight : FlexFit.loose,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // ── Section 1: Reasoning toggle ──
                          Container(
                            decoration: BoxDecoration(
                              color: present != null
                                  ? Colors.transparent
                                  : cs.surfaceContainerHighest.withValues(
                                      alpha: 0.5,
                                    ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: present == null ? 16 : 6,
                              vertical: 4,
                            ),
                            child: _switchRow(
                              children: [
                                Expanded(
                                  child: Text(
                                    AppLocalizations.of(context)!.chatReasoning,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                                Switch(
                                  value: localEnabled && hasReasoningToggle,
                                  activeThumbColor: present == null
                                      ? cs.primary
                                      : cs.onPrimary,
                                  activeTrackColor:
                                      present == null ? null : cs.primary,
                                  onChanged: hasReasoningToggle
                                      ? (value) {
                                          setState(() => localEnabled = value);
                                          onReasoningToggle(value);
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          // Hint when no params configured
                          if (!hasReasoningToggle && !hasParams)
                            Padding(
                              padding: const EdgeInsets.only(top: 8, left: 4),
                              child: Text(
                                AppLocalizations.of(context)!
                                    .chatReasoningNotConfigured,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                            ),
                          // ── Section 2: Reasoning effort (力度) ──
                          // Always visible: the effort toggle is independent
                          // of the global reasoning toggle. The effort param
                          // is only SENT when the global toggle is on
                          // (see ChatService._buildExtraParams).
                          if (present != null)
                            Divider(
                              height: 8,
                              thickness: .6,
                              color: cs.outlineVariant.withValues(alpha: .65),
                            )
                          else
                            const SizedBox(height: 12),
                          Container(
                            decoration: BoxDecoration(
                              color: present != null
                                  ? Colors.transparent
                                  : cs.surfaceContainerHighest.withValues(
                                      alpha: 0.5,
                                    ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: present == null ? 16 : 6,
                              vertical: 4,
                            ),
                            child: _switchRow(
                              children: [
                                Expanded(
                                  child: Text(
                                    AppLocalizations.of(context)!
                                        .chatReasoningEffort,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                      color: cs.onSurface,
                                    ),
                                  ),
                                ),
                                Switch(
                                  value: localEffortEnabled && effortUsable,
                                  activeThumbColor: present == null
                                      ? cs.primary
                                      : cs.onPrimary,
                                  activeTrackColor:
                                      present == null ? null : cs.primary,
                                  onChanged: effortUsable
                                      ? (value) {
                                          setState(() {
                                            localEffortEnabled = value;
                                            if (!value) {
                                              localSelections.remove(
                                                effortParam.paramName,
                                              );
                                            }
                                          });
                                          onReasoningEffortToggle(value);
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          if (!hasEffortParam)
                            Padding(
                              padding: const EdgeInsets.only(top: 8, left: 4),
                              child: Text(
                                AppLocalizations.of(context)!
                                    .chatReasoningEffortNotConfigured,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                            ),
                          if (hasEffortParam &&
                              effortParam.options.isEmpty &&
                              effortParam.type != 'boolean')
                            // 仅声明参数名（无选项值）的力度参数：
                            // 开关不可用（灰色关闭），给出引导而非死开关。
                            // 布尔类型例外：无选项值但开关即值，可正常切换。
                            Padding(
                              padding: const EdgeInsets.only(top: 8, left: 4),
                              child: Text(
                                AppLocalizations.of(context)!
                                    .chatParameterNoOptions,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                              ),
                            )
                          else
                            Builder(
                              builder: (context) {
                                final options = Column(
                                  children: [
                                    if (effortUsable &&
                                        localEffortEnabled &&
                                        effortParam.options.isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      if (effortParam.options.length > 1)
                                        Builder(
                                          builder: (context) {
                                            final values = effortParam.options;
                                            final selection = localSelections[
                                                effortParam.paramName];
                                            final current = selection != null &&
                                                    values.contains(selection)
                                                ? selection
                                                : values.first;
                                            final selectedIndex =
                                                values.indexOf(current);
                                            return Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _EffortOptionLabel(
                                                  value: current,
                                                  index: selectedIndex,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleLarge
                                                      ?.copyWith(
                                                        color: cs.primary,
                                                        fontSize: 19,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                      ),
                                                ),
                                                const SizedBox(height: 8),
                                                Container(
                                                  decoration: ShapeDecoration(
                                                    shape:
                                                        const StadiumBorder(),
                                                    color: Color.alphaBlend(
                                                      cs.onSurface.withValues(
                                                        alpha: .08,
                                                      ),
                                                      cs.surface,
                                                    ),
                                                  ),
                                                  padding: const EdgeInsets.all(
                                                    10,
                                                  ),
                                                  child: LayoutBuilder(
                                                    builder: (context, bounds) {
                                                      const trackHeight = 48.0;
                                                      final tickRadius = ((bounds
                                                                      .maxWidth -
                                                                  trackHeight) /
                                                              (values.length -
                                                                  1) /
                                                              6.1)
                                                          .clamp(0.0, 5.0);
                                                      return SliderTheme(
                                                        data: SliderTheme.of(
                                                                context)
                                                            .copyWith(
                                                          trackHeight:
                                                              trackHeight,
                                                          trackShape:
                                                              _ReasoningEffortTrack(
                                                            tickCount:
                                                                values.length,
                                                          ),
                                                          thumbShape:
                                                              const RoundSliderThumbShape(
                                                            enabledThumbRadius:
                                                                20,
                                                            elevation: 0,
                                                            pressedElevation: 0,
                                                          ),
                                                          activeTrackColor:
                                                              cs.primary,
                                                          inactiveTrackColor:
                                                              Colors
                                                                  .transparent,
                                                          activeTickMarkColor:
                                                              cs.onPrimary
                                                                  .withValues(
                                                            alpha: .36,
                                                          ),
                                                          inactiveTickMarkColor:
                                                              cs.onSurface
                                                                  .withValues(
                                                            alpha: .24,
                                                          ),
                                                          tickMarkShape:
                                                              RoundSliderTickMarkShape(
                                                            tickMarkRadius:
                                                                tickRadius,
                                                          ),
                                                          thumbColor:
                                                              Colors.white,
                                                          thumbSize:
                                                              const WidgetStatePropertyAll(
                                                            Size.square(40),
                                                          ),
                                                          showValueIndicator:
                                                              ShowValueIndicator
                                                                  .never,
                                                        ),
                                                        child:
                                                            _AnimatedEffortSlider(
                                                          value: selectedIndex,
                                                          options: values,
                                                          label: AppLocalizations
                                                                  .of(
                                                            context,
                                                          )!
                                                              .chatReasoningEffort,
                                                          onChanged: (v) {
                                                            final value =
                                                                values[
                                                                    v.round()];
                                                            setState(() {
                                                              localSelections[
                                                                      effortParam
                                                                          .paramName] =
                                                                  value;
                                                            });
                                                            onReasoningParamChanged(
                                                              effortParam
                                                                  .paramName,
                                                              value,
                                                            );
                                                          },
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        )
                                      else
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          children: effortParam.options.map((
                                            option,
                                          ) {
                                            final currentValue =
                                                localSelections[effortParam
                                                        .paramName] ??
                                                    (effortParam
                                                            .options.isNotEmpty
                                                        ? effortParam
                                                            .options.first
                                                        : '');
                                            final isSelected =
                                                currentValue == option;
                                            return _OptionChip(
                                              label: option,
                                              selected: isSelected,
                                              onTap: () {
                                                setState(() {
                                                  localSelections[effortParam
                                                      .paramName] = option;
                                                });
                                                onReasoningParamChanged(
                                                  effortParam.paramName,
                                                  option,
                                                );
                                              },
                                            );
                                          }).toList(),
                                        ),
                                    ],
                                  ],
                                );
                                if (MediaQuery.disableAnimationsOf(context)) {
                                  return options;
                                }
                                return AnimatedSize(
                                  key: const ValueKey(
                                    'reasoning-effort-options',
                                  ),
                                  alignment: Alignment.topCenter,
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  clipBehavior: Clip.hardEdge,
                                  child: options,
                                );
                              },
                            ),
                          if (additionalReasoningParams.isNotEmpty) ...[
                            Divider(
                              height: 20,
                              thickness: .6,
                              color: cs.outlineVariant.withValues(alpha: .65),
                            ),
                            for (final param in additionalReasoningParams)
                              _reasoningExtraParamRow(
                                context: context,
                                param: param,
                                panelPresented: present != null,
                                reasoningEnabled: localEnabled,
                                selectedValue: localSelections[param.paramName],
                                onToggle: (enabled) {
                                  setState(() {
                                    if (enabled) {
                                      if (param.options.isNotEmpty) {
                                        localSelections.putIfAbsent(
                                          param.paramName,
                                          () => param.options.first,
                                        );
                                      } else if (param.type == 'boolean') {
                                        localSelections[param.paramName] =
                                            'true';
                                      }
                                    } else {
                                      localSelections.remove(param.paramName);
                                    }
                                  });
                                  onReasoningParamToggle?.call(param, enabled);
                                },
                                onSelect: (value) {
                                  setState(() {
                                    localSelections[param.paramName] = value;
                                  });
                                  onReasoningParamChanged(
                                    param.paramName,
                                    value,
                                  );
                                },
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Shows the model's ordinary custom parameters. Reasoning parameters are
/// managed together in [showReasoningPanel].
void showCustomParamsPanel({
  required BuildContext context,
  ValueChanged<Widget>? present,
  bool showBack = false,
  List<CustomParam> customParams = const [],
  Map<String, String> customParamSelections = const {},
  void Function(String paramName, String value)? onCustomParamChanged,
  void Function(CustomParam param, bool enabled)? onCustomParamToggle,
}) {
  final localConfiguredSelections = Map<String, String>.from(
    customParamSelections,
  );
  final configuredByRow = <ReasoningParam, CustomParam>{};
  final configuredDisplayParams = <ReasoningParam>[];
  for (final param in customParams) {
    if (param.paramName.trim().isEmpty) continue;
    final row = ReasoningParam(
      paramName: param.paramName,
      options: param.type == 'json'
          ? param.defaultValue.trim().isNotEmpty
              ? [param.defaultValue]
              : const []
          : param.optionOrder.isNotEmpty
              ? param.optionOrder
              : param.options.isNotEmpty
                  ? param.options
                  : param.defaultValue.trim().isNotEmpty
                      ? [param.defaultValue]
                      : const [],
      type: param.type,
    );
    configuredByRow[row] = param;
    configuredDisplayParams.add(row);
  }
  final displayParams = configuredDisplayParams;

  _showSettings(
    context: context,
    present: present,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return StatefulBuilder(
        builder: (context, setState) {
          return SafeArea(
            child: Padding(
              padding: present == null
                  ? const EdgeInsets.fromLTRB(16, 12, 16, 24)
                  : const EdgeInsets.all(4),
              child: Column(
                mainAxisSize:
                    present == null ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  if (present == null)
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  if (present != null)
                    _panelHeading(
                      ctx,
                      AppLocalizations.of(ctx)!.chatCustomParameters,
                      back: showBack,
                    )
                  else
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.tune,
                            size: 18,
                            color: Colors.blue,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ConstrainedText(
                            AppLocalizations.of(context)!.chatCustomParameters,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  SizedBox(height: present == null ? 16 : 8),
                  if (displayParams.isEmpty)
                    Flexible(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: Text(
                              AppLocalizations.of(context)!
                                  .chatCustomParamsNotConfigured,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: cs.onSurfaceVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      fit: present == null ? FlexFit.tight : FlexFit.loose,
                      child: ListView.builder(
                        shrinkWrap: present != null,
                        itemCount: displayParams.length,
                        itemBuilder: (context, index) {
                          final param = displayParams[index];
                          final missingOptions =
                              param.options.isEmpty && param.type != 'boolean';
                          final configuredParam = configuredByRow[param]!;
                          final l = AppLocalizations.of(context)!;
                          final group = l.settingsSectionGeneral;
                          final selections = localConfiguredSelections;
                          final showSelection =
                              selections[param.paramName]?.isNotEmpty ?? false;
                          final currentValue = selections[param.paramName] ??
                              (param.options.isNotEmpty
                                  ? param.options.first
                                  : '');
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (present != null && index == 0) ...[
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        group,
                                        style: Theme.of(ctx)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                                // Switch row (like effort section)
                                Container(
                                  decoration: BoxDecoration(
                                    color: present != null
                                        ? Colors.transparent
                                        : cs.surfaceContainerHighest.withValues(
                                            alpha: 0.5,
                                          ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: present == null ? 16 : 6,
                                    vertical: 4,
                                  ),
                                  child: _switchRow(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              param.paramName,
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w500,
                                                color: cs.onSurface,
                                              ),
                                            ),
                                            if (missingOptions)
                                              // 无选项值的参数（供应商仅声明参数名）：
                                              // 开关无法产生值，给出引导而非死开关
                                              Text(
                                                AppLocalizations.of(context)!
                                                    .chatNoOptionValues,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: cs.onSurfaceVariant
                                                      .withValues(alpha: 0.6),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      if (!missingOptions)
                                        Switch(
                                          // 开关状态以已选值是否存在为准（运行时
                                          // 状态存于 reasoningParamSelections）：
                                          // 面板切换通过写入/移除参数值生效，
                                          // 不依赖参数对象上可变的 enabled 标记。
                                          // boolean 类型参数：开 = 'true'，
                                          // 关 = 'false'（无选项也提供开关）。
                                          value: showSelection,
                                          activeThumbColor: present == null
                                              ? cs.primary
                                              : cs.onPrimary,
                                          activeTrackColor: present == null
                                              ? null
                                              : cs.primary,
                                          onChanged: (value) {
                                            setState(() {
                                              if (value) {
                                                if (param.options.isNotEmpty) {
                                                  final selected = selections[
                                                      param.paramName];
                                                  if (!param.options.contains(
                                                    selected,
                                                  )) {
                                                    selections[
                                                            param.paramName] =
                                                        param.options.first;
                                                  } else {
                                                    selections.putIfAbsent(
                                                      param.paramName,
                                                      () => param.options.first,
                                                    );
                                                  }
                                                } else if (param.type ==
                                                    'boolean') {
                                                  // 布尔参数：开 → 'true'（直接写入，
                                                  // 不走 putIfAbsent 避免被旧值挡住）
                                                  selections[param.paramName] =
                                                      'true';
                                                }
                                              } else {
                                                selections.remove(
                                                  param.paramName,
                                                );
                                              }
                                            });
                                            // Sync the selected-value map so the chip
                                            // color and API request follow the switch.
                                            onCustomParamToggle?.call(
                                              configuredParam,
                                              value,
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                                // Options (only shown when the param is
                                // active — 与开关同一判定：已选值存在)
                                if (showSelection &&
                                    param.options.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: param.options.map((option) {
                                      final isSelected = currentValue == option;
                                      return _OptionChip(
                                        flat: present != null,
                                        label: option,
                                        selected: isSelected,
                                        onTap: () {
                                          setState(() {
                                            selections[param.paramName] =
                                                option;
                                          });
                                          onCustomParamChanged?.call(
                                            param.paramName,
                                            option,
                                          );
                                        },
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// A chip/button for selecting a reasoning parameter option.
typedef _OptionChip = OptionChip;
