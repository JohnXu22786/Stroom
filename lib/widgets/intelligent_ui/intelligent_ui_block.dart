import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:open_intelligent_ui_core/open_intelligent_ui_core.dart';

/// Renders one assistant-authored OpenUI block inside the chat timeline.
///
/// [source] is the complete block body so far. Keep this widget mounted while
/// it streams; OpenUiSession preserves local field state as the program grows.
class IntelligentUiBlock extends StatefulWidget {
  const IntelligentUiBlock({
    super.key,
    required this.source,
    required this.scopeId,
    required this.enabled,
    required this.complete,
    this.onSubmit,
  });

  final String source;
  final String scopeId;
  final bool enabled;
  final bool complete;
  final ValueChanged<String>? onSubmit;

  @override
  State<IntelligentUiBlock> createState() => _IntelligentUiBlockState();
}

class _IntelligentUiBlockState extends State<IntelligentUiBlock> {
  static const _maxSourceLength = 64000;
  static const _maxSavedScopes = 16;
  static const _maxSavedFields = 64;

  // Only small primitive field values are retained. The LRU and per-scope
  // field cap keep history remounts useful without retaining answer content.
  static final LinkedHashMap<String, Map<String, Object?>> _savedState =
      LinkedHashMap();

  OpenUiSession? _session;
  late String _scope;

  @override
  void initState() {
    super.initState();
    _scope = widget.scopeId;
    if (_canEvaluate) {
      final restored = _savedState.remove(_scope) ?? const <String, Object?>{};
      _session = _newSession(widget.source, widget.complete, restored);
    }
  }

  @override
  void didUpdateWidget(covariant IntelligentUiBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canEvaluate) {
      _saveState();
      _session?.dispose();
      _session = null;
      return;
    }
    if (_scope != widget.scopeId) {
      _saveState();
      _session?.dispose();
      _scope = widget.scopeId;
      final restored = _savedState.remove(_scope) ?? const <String, Object?>{};
      _session = _newSession(widget.source, widget.complete, restored);
      return;
    }
    if (_session == null) {
      final restored = _savedState.remove(_scope) ?? const <String, Object?>{};
      _session = _newSession(widget.source, widget.complete, restored);
      return;
    }
    if (oldWidget.source != widget.source ||
        oldWidget.complete != widget.complete) {
      _session!.update(widget.source, streaming: !widget.complete);
    }
  }

  OpenUiSession _newSession(
    String source,
    bool complete,
    Map<String, Object?> restored,
  ) {
    final session = OpenUiSession(_safeLibrary, initialState: restored);
    session.update(source, streaming: !complete, restoredState: restored);
    return session;
  }

  void _saveState() {
    final session = _session;
    if (session == null) return;
    final values = <String, Object?>{};
    for (final entry in session.state.entries.take(_maxSavedFields)) {
      final value = entry.value;
      if (value is bool || (value is num && value.isFinite)) {
        values[entry.key] = value;
      }
    }
    if (values.isEmpty) return;
    _savedState.remove(_scope);
    _savedState[_scope] = Map.unmodifiable(values);
    while (_savedState.length > _maxSavedScopes) {
      _savedState.remove(_savedState.keys.first);
    }
  }

  @override
  void dispose() {
    _saveState();
    _session?.dispose();
    super.dispose();
  }

  void _submit(ActionEvent event) {
    if (!widget.enabled || !widget.complete) return;
    final message = event.humanFriendlyMessage.trim();
    if (message.isNotEmpty) widget.onSubmit?.call(message);
  }

  @override
  Widget build(BuildContext context) {
    if (!_canEvaluate ||
        (widget.complete &&
            (_session!.root == null || _session!.errors.isNotEmpty))) {
      return _sourceFallback(context);
    }
    final material = Theme.of(context);
    final colors = material.colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final defaultOutline = colors.onSurface.withValues(
      alpha: isDark ? 0.20 : 0.16,
    );
    final strongOutline = colors.onSurface.withValues(
      alpha: isDark ? 0.28 : 0.24,
    );
    final openTheme = (isDark ? OpenUiTheme.dark : OpenUiTheme.light).copyWith(
      canvas: colors.surface,
      ink: colors.onSurface,
      onInk: colors.surface,
      muted: colors.onSurface.withValues(alpha: 0.6),
      accent: colors.primary,
      onAccent: colors.onPrimary,
      status: {
        ...(colors.brightness == Brightness.dark
            ? OpenUiTheme.dark.status
            : OpenUiTheme.light.status),
        'info': colors.onSurface,
        'danger': colors.error,
      },
      statusSoft: {
        ...(isDark
            ? OpenUiTheme.dark.statusSoft
            : OpenUiTheme.light.statusSoft),
        'info': colors.onSurface.withValues(alpha: 0.06),
        'danger': colors.errorContainer,
      },
      components: {
        ...(isDark
            ? OpenUiTheme.dark.components
            : OpenUiTheme.light.components),
        'Card.outline': OpenUiComponentStyle(border: defaultOutline),
        'Button.outline': OpenUiComponentStyle(border: strongOutline),
        'Table': OpenUiComponentStyle(border: defaultOutline),
      },
      fontFamily: material.textTheme.bodyMedium?.fontFamily,
    );
    return OpenUiThemeScope(
      theme: openTheme,
      child: OpenUiView(
        session: _session!,
        builders: _safeBuilders,
        onToAssistant: _submit,
        // The upstream default writes the OS clipboard even without a host.
        fallbackServices: OpenUiServices(copyText: (_) async {}),
        fallback: _sourceFallback(context),
      ),
    );
  }

  bool get _canEvaluate =>
      widget.enabled && widget.source.length <= _maxSourceLength;

  Widget _sourceFallback(BuildContext context) => SelectableText(
        widget.source,
        style: Theme.of(context).textTheme.bodyMedium,
      );
}

const _blockedComponents = <IuiComponent>{
  IuiComponent.link,
  IuiComponent.math,
  IuiComponent.searchImage,
  IuiComponent.image,
  IuiComponent.map,
  IuiComponent.mapMarker,
  IuiComponent.youTube,
  IuiComponent.htmlView,
};

OpenUiBuilder? _safeBuilders(String typeName) {
  for (final component in _blockedComponents) {
    if (component.typeName == typeName) return null;
  }
  final builder = openUiCoreBuilders(typeName);
  if (builder == null) return null;
  if (_nonSelectableComponents.contains(typeName)) {
    return (context, node) =>
        SelectionContainer.disabled(child: builder(context, node));
  }
  return builder;
}

const _nonSelectableComponents = <String>{
  'Button',
  'IconButton',
  'Pressable',
  'Input',
  'TextArea',
  'Select',
  'SegmentedControl',
  'Slider',
  'Checkbox',
  'RadioGroup',
  'DatePicker',
  'Timer',
};

final OpenUiLibrary _safeLibrary = intelligentUiFor(_safeBuilders);
