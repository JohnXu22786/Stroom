import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../l10n/app_localizations.dart';
import '../code_block_source_widget.dart';
import 'science_renderer.dart';

/// Identifies the chat that owns cached results, including block math and
/// reasoning nested inside Markdown. Other previews never write to disk.
class ScienceSession extends InheritedWidget {
  const ScienceSession(
      {super.key,
      required this.conversation,
      required this.temporary,
      this.active = true,
      this.renderer,
      required super.child});

  final String? conversation;
  final bool temporary;
  final bool active;
  final ScienceRenderer? renderer;

  @override
  bool updateShouldNotify(ScienceSession oldWidget) =>
      oldWidget.conversation != conversation ||
      oldWidget.temporary != temporary ||
      oldWidget.active != active ||
      oldWidget.renderer != renderer;
}

/// A native preview. All blocks share the same offline rendering worker.
class ScientificDiagram extends StatefulWidget {
  const ScientificDiagram({
    super.key,
    required this.language,
    required this.source,
    required this.streaming,
    this.renderer,
  });

  final String language;
  final String source;
  final bool streaming;
  final ScienceRenderer? renderer;

  @override
  State<ScientificDiagram> createState() => _ScientificDiagramState();
}

class _ScientificDiagramState extends State<ScientificDiagram> {
  ScienceRequest? _job;
  ScienceRenderer? _renderer;
  String? _conversation;
  bool _temporary = false;
  (String, String)? _preparing;
  Future<ScienceResult>? _future;
  bool _showCode = false;
  CodeSelectionStarted? _reading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(ScientificDiagram oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    final session =
        context.dependOnInheritedWidgetOfExactType<ScienceSession>();
    if (session?.active == false) {
      _job = null;
      _future = null;
      _preparing = null;
      _reading = null;
      return;
    }
    final renderer =
        widget.renderer ?? session?.renderer ?? ScienceRenderer.shared;
    final temporary = session?.temporary ?? widget.renderer == null;
    if (_renderer != renderer ||
        _conversation != session?.conversation ||
        temporary != _temporary) {
      _renderer = renderer;
      _conversation = session?.conversation;
      _temporary = temporary;
      _job = null;
      _future = null;
      _preparing = null;
    }
    final language = widget.language.toLowerCase();
    // Renew the idle deadline only while the fence is still growing.
    // The renderer coalesces hints across bubbles and throttles by engine.
    final hint = (language, widget.source);
    if (widget.streaming && _preparing != hint) {
      _preparing = hint;
      unawaited(renderer.prepare(language));
    }
    if (!widget.streaming) _preparing = null;
    final job = widget.streaming
        ? null
        : (
            language: language,
            source: widget.source,
            dark: Theme.of(context).brightness == Brightness.dark,
          );
    if (_job == job) return;
    _reading = null;
    _job = job;
    _showCode = false;
    _future = job == null
        ? null
        : renderer.render(job,
            conversation: _conversation, temporary: _temporary);
    // Retry can fail between the tap and the frame that subscribes to this
    // future. FutureBuilder still receives that error and offers the source.
    _future?.ignore();
  }

  Widget _source([Widget? action]) => CodeBlockSourceView(
        code: widget.source,
        language: widget.language,
        isStreaming: widget.streaming,
        actionButtons: [if (action != null) action],
      );

  Widget _failure([Object? error]) {
    final l = AppLocalizations.of(context)!;
    if (error is UnsupportedError || !ScienceRenderer.accepts(_job!)) {
      final limit = ScienceRenderer.sourceLimit(_job!.language);
      return _source(IconButton(
          tooltip: widget.source.trim().length > limit
              ? l.ttsTextLimitWarning(limit)
              : l.catcatchPreviewUnsupported,
          icon: const Icon(Icons.refresh),
          onPressed: null));
    }
    return _source(
      IconButton(
        tooltip: '${l.chatPreviewLoadFailed} · ${l.actionRetry}',
        color: Theme.of(context).colorScheme.error,
        icon: const Icon(Icons.refresh),
        onPressed: () => setState(() {
          _renderer!
              .evict(_job!, conversation: _conversation, temporary: _temporary);
          _job = null;
          _update();
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    if (_future == null) return _source();
    if (_showCode) {
      return _source(
        IconButton(
          tooltip: l.mediaPreview,
          icon: const Icon(Icons.image),
          onPressed: () => setState(() => _showCode = false),
        ),
      );
    }
    return FutureBuilder<ScienceResult>(
      key: ObjectKey(_future),
      future: _future,
      builder: (context, snapshot) {
        // Keep the editable source mounted until the reader dismisses
        // the selection, even when a render finishes in the meantime.
        final loading = snapshot.connectionState != ConnectionState.done;
        if (loading || _reading != null) {
          return NotificationListener<CodeSelectionStarted>(
              onNotification: (selection) {
                _reading = selection;
                selection.onEnd(() {
                  if (_reading != selection) return;
                  _reading = null;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() {});
                  });
                });
                return false;
              },
              child: Stack(
                children: [
                  _source(),
                  if (loading)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        semanticsLabel: l.mermaidLoadingDiagram,
                      ),
                    ),
                ],
              ));
        }
        if (snapshot.hasError) return _failure(snapshot.error);
        return SizedBox(
          height: 240,
          child: _Preview(
            image: snapshot.requireData,
            fallback: _failure,
            showSource: () => setState(() => _showCode = true),
          ),
        );
      },
    );
  }
}

class _Preview extends StatefulWidget {
  const _Preview({
    required this.image,
    required this.fallback,
    this.showSource,
  });

  final ScienceResult image;
  final Widget Function() fallback;
  final VoidCallback? showSource;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _zoom(double factor, Offset center) {
    final scale = _transform.value.getMaxScaleOnAxis();
    final ratio = (scale * factor).clamp(1.0, 8.0) / scale;
    _transform.value = ratio * scale <= 1.0
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(center.dx, center.dy, 0, 1)
          ..scaleByDouble(ratio, ratio, 1, 1)
          ..translateByDouble(-center.dx, -center.dy, 0, 1)
          ..multiply(_transform.value));
  }

  void _fullscreen() {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: SafeArea(
          child: _Preview(
            image: widget.image,
            fallback: () =>
                const Center(child: Icon(Icons.broken_image_outlined)),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final png = widget.image.png;
    Widget raster() => png == null
        ? widget.fallback()
        : Image.memory(
            png,
            fit: BoxFit.contain,
            semanticLabel: l.mediaPreview,
            errorBuilder: (_, _, _) => widget.fallback(),
          );
    final image = ScienceRenderer.preferRaster(widget.image)
        ? raster()
        : SvgPicture.string(
            widget.image.svg,
            semanticsLabel: l.mediaPreview,
            errorBuilder: (_, _, _) => raster(),
          );
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: colors.outlineVariant, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final canvasHeight = (constraints.maxHeight - 48).clamp(1.0, 10000.0);
          final center = Offset(constraints.maxWidth / 2, canvasHeight / 2);
          return Column(
            children: [
              Align(
                alignment: Alignment.topRight,
                child: Material(
                  color: colors.surface.withValues(alpha: 0.88),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: 0.45),
                        width: 0.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: l.htmlFullscreen,
                        icon: const Icon(Icons.fullscreen, size: 22),
                        onPressed: _fullscreen,
                      ),
                      PopupMenuButton<String>(
                        useRootNavigator: true,
                        clipBehavior: Clip.antiAlias,
                        tooltip:
                            MaterialLocalizations.of(context).showMenuTooltip,
                        icon: const Icon(Icons.more_horiz, size: 22),
                        onSelected: (action) {
                          switch (action) {
                            case 'zoom_in':
                              _zoom(1.25, center);
                              break;
                            case 'zoom_out':
                              _zoom(0.8, center);
                              break;
                            case 'source':
                              widget.showSource?.call();
                              break;
                            case 'close':
                              Navigator.of(context).pop();
                              break;
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'zoom_in',
                            child: ListTile(
                              leading: const Icon(Icons.zoom_in),
                              title: Text(l.chatZoomIn),
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          PopupMenuItem(
                            value: 'zoom_out',
                            child: ListTile(
                              leading: const Icon(Icons.zoom_out),
                              title: Text(l.chatZoomOut),
                              contentPadding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          if (widget.showSource != null)
                            PopupMenuItem(
                              value: 'source',
                              child: ListTile(
                                leading: const Icon(Icons.code),
                                title: Text(l.mermaidSourceButton),
                                contentPadding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                            )
                          else
                            PopupMenuItem(
                              value: 'close',
                              child: ListTile(
                                leading: const Icon(Icons.close),
                                title: Text(MaterialLocalizations.of(context)
                                    .closeButtonLabel),
                                contentPadding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: 1,
                  maxScale: 8,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: image,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
