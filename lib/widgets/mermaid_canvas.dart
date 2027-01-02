import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/utils/mermaid_rule.dart';
import 'package:stroom/widgets/constrained_text.dart';

// Core 0.8 mixes fixed dark ink or fixed light badges with theme colors.
const _lightCharts = {
  'packet',
  'wardley',
  'eventModeling',
  'cynefin',
  'c4',
  'kanban'
};

core.MermaidTheme diagramTheme(ThemeData theme, String? type) {
  final base = MaterialMermaidTheme.fromTheme(theme);
  if (!_lightCharts.contains(type)) return base;
  // Kanban uses a fixed dark heading for all twelve column colors.
  final palette = type == 'kanban'
      ? core.MermaidTheme.defaultTheme
          .copyWith(fontFamily: base.fontFamily, fontSize: base.fontSize)
      : base;
  final colors = theme.colorScheme;
  final dark = colors.brightness == Brightness.dark;
  final ink = core.Color(
      (dark ? colors.onInverseSurface : colors.onSurface).toARGB32());
  return palette.copyWith(
      textColor: ink,
      primaryTextColor: ink,
      titleColor: ink,
      lineColor: ink,
      background: core.Color(
          (dark ? colors.inverseSurface : colors.surface).toARGB32()));
}

/// Shared viewport for the editor, inline diagrams and fullscreen chat.
class MermaidCanvas extends StatefulWidget {
  const MermaidCanvas(
      {super.key,
      required this.source,
      this.showZoomControls = true,
      this.selectedNode,
      this.selectedEdge,
      this.onNodeTap,
      this.onEdgeTap,
      this.errorBuilder,
      this.editor = false});
  final String source;
  final String? selectedNode;
  final int? selectedEdge;
  final bool showZoomControls, editor;
  final MermaidNodeTapCallback? onNodeTap;
  final MermaidEdgeTapCallback? onEdgeTap;
  final MermaidErrorWidgetBuilder? errorBuilder;
  @override
  MermaidCanvasState createState() => MermaidCanvasState();
}

class MermaidCanvasState extends State<MermaidCanvas> {
  final _transform = TransformationController();
  final _area = GlobalKey();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Object? _error;
  Size _scene = Size.zero;
  bool? _transparent;
  Map<String, ({Rect rect, String label, Uri uri})> _links = {};
  Size? _viewport;
  double _limit = 10;

  @override
  void didUpdateWidget(covariant MermaidCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _error = null;
      _links = {};
      _transparent = null;
      _viewport = null;
    }
  }

  // A global tap callback would announce every node as a button. In
  // read-only views add targets only where core resolved an external link.
  void _sceneChanged(core.RenderScene scene) {
    final size = Size(scene.size.width, scene.size.height);
    final links = <String, ({Rect rect, String label, Uri uri})>{};
    void collect(Iterable<core.SceneNode> nodes) {
      for (final group in nodes.whereType<core.SceneGroup>()) {
        if (group.link != null) {
          final uri = Uri.tryParse(group.link!);
          final bounds = core.sceneBounds(group.children);
          if (bounds != null &&
              uri != null &&
              ['https', 'http'].contains(uri.scheme) &&
              uri.host.isNotEmpty) {
            links[group.id ?? uri.toString()] = (
              rect: Rect.fromLTWH(
                  bounds.left, bounds.top, bounds.width, bounds.height),
              label: group.semanticLabel ?? group.id ?? uri.host,
              uri: uri
            );
          }
        }
        collect(group.children);
      }
    }

    if (!widget.editor && widget.onNodeTap == null) collect(scene.nodes);
    final transparent = (scene.background?.value ?? 0) == 0;
    if (_scene != size ||
        !mapEquals(_links, links) ||
        _transparent != transparent)
      setState(() {
        _scene = size;
        _transparent = transparent;
        _links = links;
      });
  }

  Future<void> _openLink(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Exception catch (e) {
      debugPrint('Unable to open diagram link: $e');
    }
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final keys = HardwareKeyboard.instance;
    if (!keys.isControlPressed &&
        !keys.isMetaPressed &&
        Scrollable.maybeOf(context) != null) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _zoom(math.exp(-event.scrollDelta.dy / 200), event.localPosition);
    });
  }

  void zoomIn() => _zoom(1.25);

  void zoomOut() => _zoom(0.8);

  void fit() => _transform.value = Matrix4.identity();

  void _zoom(double factor, [Offset? anchor]) {
    final center = anchor ?? _area.currentContext!.size!.center(Offset.zero);
    final point = _transform.toScene(center);
    final scale =
        (_transform.value.getMaxScaleOnAxis() * factor).clamp(.25, _limit);
    _transform.value = Matrix4.identity()
      ..translateByDouble(
          center.dx - scale * point.dx, center.dy - scale * point.dy, 0, 1)
      ..scaleByDouble(scale, scale, scale, 1);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final error = _error;
    if (error != null) {
      return widget.errorBuilder?.call(context, error) ??
          Center(
              child: ConstrainedText(strings.mermaidRenderErrorTitle,
                  maxLines: 2));
    }
    return LayoutBuilder(builder: (context, c) {
      if (_viewport != c.biggest) {
        _viewport = c.biggest;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _transform.value = Matrix4.identity();
        });
      }
      final show = widget.showZoomControls && c.maxHeight >= 160;
      // FittedBox maps an arbitrarily long diagram to the available viewport.
      // Allow zooming it back to natural size even in a short chat bubble.
      _limit = math.max(
          10.0,
          math.max(_scene.width / math.max(1.0, c.maxWidth - 24),
              _scene.height / math.max(1.0, c.maxHeight - (show ? 64 : 24))));
      final bar = Material(
          color: theme.colorScheme.surfaceContainer,
          shape: const StadiumBorder(),
          child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    tooltip: strings.mermaidZoomOut,
                    onPressed: () => _zoom(.8),
                    icon: Icon(widget.editor ? Icons.remove : Icons.zoom_out)),
                if (widget.editor)
                  ValueListenableBuilder(
                      valueListenable: _transform,
                      builder: (_, m, _) =>
                          Text('${(m.getMaxScaleOnAxis() * 100).round()}%')),
                IconButton(
                    tooltip: strings.mermaidZoomIn,
                    onPressed: () => _zoom(1.25),
                    icon: Icon(widget.editor ? Icons.add : Icons.zoom_in)),
                IconButton(
                    tooltip: strings.mermaidWorkspace('Fit'),
                    onPressed: () => _transform.value = Matrix4.identity(),
                    icon: const Icon(Icons.fit_screen)),
              ])));
      final type = chartType(widget.source);
      final base = diagramTheme(theme, type);
      final resolved =
          core.Mermaid(measurer: const FlutterTextMeasurer(), theme: base)
              .themeFor(widget.source);
      bool dark(core.Color color) =>
          ThemeData.estimateBrightnessForColor(Color(color.value)) ==
          Brightness.dark;
      // The native engine resolves source themes after the Material theme.
      // Override low-contrast ink only in the displayed copy of light lanes.
      var displaySource = widget.source;
      final resetColumns = type == 'kanban' && resolved.cScale.any(dark);
      if (_lightCharts.contains(type) &&
          (resetColumns ||
              !dark(resolved.textColor) ||
              !dark(resolved.primaryTextColor) ||
              !dark(resolved.titleColor) ||
              !dark(resolved.lineColor))) {
        final ink =
            base.textColor.value.toRadixString(16).padLeft(8, '0').substring(2);
        final palette = resetColumns ? '"theme":"default",' : '';
        displaySource +=
            '\n%%{init: {${palette}"themeVariables":{"textColor":"#$ink","primaryTextColor":"#$ink","titleColor":"#$ink","lineColor":"#$ink"}}}%%';
      }
      final darkText = _lightCharts.contains(type) || dark(resolved.textColor);
      final backdrop = theme.colorScheme.inverseSurface;
      final diagram = MermaidDiagram(
          source: displaySource,
          semanticNodes: true,
          nodePaintOverrides: {
            if (widget.selectedNode != null)
              widget.selectedNode!: core.FlowNodePaintOverride(
                  stroke: core.Color(theme.colorScheme.primary.toARGB32()),
                  strokeWidth: 4)
          },
          linkPaintOverrides: {
            if (widget.selectedEdge != null)
              widget.selectedEdge!: core.FlowLinkPaintOverride(
                  stroke: core.Color(theme.colorScheme.primary.toARGB32()),
                  strokeWidth: 4)
          },
          onSceneChanged: _sceneChanged,
          theme: base,
          onNodeTap: widget.onNodeTap,
          keepLastGoodSceneOnError: false,
          onEdgeTap: widget.onEdgeTap,
          errorBuilder: (ctx, error) {
            final source = widget.source;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && source == widget.source)
                setState(() => _error = error);
            });
            return const SizedBox.shrink();
          });
      return Stack(children: [
        if ((_transparent ?? (resolved.background.value == 0)) &&
            darkText == (theme.brightness == Brightness.dark))
          Positioned.fill(
              child: ColoredBox(
                  key: const ValueKey('mermaid-backdrop'), color: backdrop)),
        Positioned.fill(
            child: ClipRect(
                child: MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                        gestureSettings:
                            const DeviceGestureSettings(touchSlop: 6)),
                    child: Listener(
                        onPointerSignal: _wheel,
                        child: InteractiveViewer(
                            // Resolve mouse wheel signals in the listener so that
                            // ordinary scrolling belongs to a surrounding chat.
                            scaleFactor: double.infinity,
                            key: _area,
                            transformationController: _transform,
                            minScale: .25,
                            maxScale: _limit,
                            boundaryMargin:
                                const EdgeInsets.all(double.infinity),
                            child: SizedBox.expand(
                                child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                        12, 12, 12, show ? 52 : 12),
                                    child: FittedBox(
                                        fit: BoxFit.contain,
                                        child: Stack(children: [
                                          if (type == 'ishikawa')
                                            spacedFishbone(diagram, (scene) {
                                              if (mounted &&
                                                  diagram.source ==
                                                      widget.source)
                                                _sceneChanged(scene);
                                            })
                                          else
                                            diagram,
                                          for (final link in _links.entries)
                                            Positioned.fromRect(
                                                rect: link.value.rect,
                                                child: Semantics(
                                                    key: ValueKey(
                                                        'mermaid-link:${link.key}'),
                                                    link: true,
                                                    label: link.value.label,
                                                    child: Material(
                                                        type: MaterialType
                                                            .transparency,
                                                        child: InkWell(
                                                            onTap: () =>
                                                                _openLink(link
                                                                    .value
                                                                    .uri)))))
                                        ]))))))))),
        if (!show && widget.showZoomControls && c.maxHeight >= 48)
          PositionedDirectional(
              end: 0,
              bottom: 0,
              child: IconButton(
                  tooltip: strings.mermaidWorkspace('Fit'),
                  icon: const Icon(Icons.fit_screen),
                  onPressed: () => _transform.value = Matrix4.identity())),
        if (show)
          PositionedDirectional(
              end: 4,
              bottom: 4,
              child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: (c.maxWidth - 8).clamp(0, double.infinity)),
                  child: bar)),
      ]);
    });
  }
}

/// Core 0.8 places each pair at the preceding pair's left edge without
/// allowing for the width of the next centered label. Move whole branches,
/// including child bones and arrows, and extend only the horizontal spine.
/// Unrecognized scene formats use the native widget unchanged.
Widget spacedFishbone(MermaidDiagram diagram,
    [ValueChanged<core.RenderScene>? onLayout]) {
  final core.RenderScene scene;
  try {
    scene = core.Mermaid(
            measurer: const FlutterTextMeasurer(), theme: diagram.theme)
        .render(diagram.source);
  } catch (_) {
    return diagram;
  }
  final nodes = scene.nodes;
  if (nodes.length < 7 || nodes.last is! core.SceneShape) return diagram;
  final spine = nodes.last as core.SceneShape;
  if (spine.geometry is! core.PathGeometry) return diagram;
  final path = (spine.geometry as core.PathGeometry).commands;
  if (path case [core.MoveTo(p: final left), core.LineTo(p: final right)]
      when left.y == right.y) {
    // Each top-level cause contains a diagonal, its arrow, a box and text.
    final boxes = [
      for (final (i, node) in nodes.indexed)
        if (node is core.SceneShape && node.geometry is core.RectGeometry) i
    ];
    if (boxes.isEmpty || boxes.first != 4) return diagram;
    final sections = <({double shift, List<core.SceneNode> nodes})>[];
    double shift = 0;
    var boundary = right.x;
    for (int i = 0; i < boxes.length; i += 2) {
      final end = i + 2 < boxes.length ? boxes[i + 2] - 2 : nodes.length - 1;
      final pair = nodes.sublist(boxes[i] - 2, end);
      final bounds = core.sceneBounds(pair);
      if (bounds == null) return diagram;
      shift = math.max(shift, bounds.right - boundary + 10);
      boundary = bounds.left - shift;
      sections.add((shift: shift, nodes: pair));
    }
    if (shift <= 0) return diagram;
    final size = core.Size(scene.size.width + shift, scene.size.height);
    final frame =
        core.RenderScene(size: size, background: scene.background, nodes: [
      spine.copyWith(
          geometry: core.PathGeometry([
        core.MoveTo(left),
        core.LineTo(core.Point(right.x + shift, right.y))
      ]))
    ]);
    if (onLayout != null)
      WidgetsBinding.instance.addPostFrameCallback((_) => onLayout(frame));
    sections.add((shift: 0, nodes: nodes.take(2).toList()));
    return Semantics(
        image: true,
        label: nodes
            .whereType<core.SceneText>()
            .map((node) => node.text)
            .join(', '),
        child: SizedBox(
            width: size.width,
            height: size.height,
            child: Stack(children: [
              Positioned.fill(child: CustomPaint(painter: ScenePainter(frame))),
              for (final section in sections)
                Positioned(
                    left: shift - section.shift,
                    top: 0,
                    width: scene.size.width,
                    height: scene.size.height,
                    child: CustomPaint(
                        painter: ScenePainter(core.RenderScene(
                            size: scene.size, nodes: section.nodes))))
            ])));
  }
  return diagram;
}
