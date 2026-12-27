import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../render/chat_markdown.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/widgets/constrained_text.dart';

import 'package:stroom/widgets/llm/process_row.dart';

import '../chat_types.dart';
import 'turn_process.dart';

// A full-screen view can outlive the original turn. Never attach it to a
// different reply just because its reasoning section has the same index.
String? _reasoningConversation(WidgetRef ref, String messageId) {
  final conversation = ref.watch(activeConversationIdProvider);
  if (conversation == null) return null;
  final streaming = ref.watch(streamingMsgIdProvider(conversation));
  return streaming == null || streaming == messageId ? conversation : null;
}

/// Data model for the reasoning sections to display.
/// [texts] is a list of reasoning chain texts, one per reasoning round.
/// [streaming] indicates whether the last section is still being streamed.
/// [sectionIndices] maps each text to its section index for the panel
/// dialog. Must have same length as [texts]. Defaults to [0,1,2,...].
class ReasoningSectionData {
  final List<String> texts;
  final bool streaming;
  final List<int> sectionIndices;

  const ReasoningSectionData({
    required this.texts,
    this.streaming = false,
    this.sectionIndices = const [],
  });
}

/// Unnumbered timeline rows keep the raw section identity for streaming.
class ReasoningSection extends ConsumerWidget {
  final ReasoningSectionData sections;
  final String messageId;

  const ReasoningSection({
    super.key,
    required this.sections,
    required this.messageId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Skip empty placeholder texts: ReasoningSectionEndEvent appends an
    // empty '' section for the next round. Rendering it produced phantom
    // "思考" buttons whenever a round ended without any visible text
    // (the standard think → tool call pattern), piling them up until the
    // first text token triggered a full re-render.
    final texts = <String>[];
    final indices = <int>[];
    for (var i = 0; i < sections.texts.length; i++) {
      if (sections.texts[i].isEmpty) continue;
      texts.add(sections.texts[i]);
      indices.add(
        sections.sectionIndices.length == sections.texts.length
            ? sections.sectionIndices[i]
            : i,
      );
    }
    if (texts.isEmpty) return const SizedBox.shrink();

    final children = <Widget>[];
    for (int i = 0; i < texts.length; i++) {
      children.add(
        Padding(
          padding: EdgeInsets.only(bottom: i < texts.length - 1 ? 4 : 0),
          key: ValueKey('$messageId:${indices[i]}'),
          child: _ReasoningButton(
            key: ProcessKey('reasoning:$messageId:${indices[i]}'),
            reasoningText: texts[i],
            // Only mark the last section as streaming when the section
            // actually being streamed is visible: if the trailing raw text
            // is the empty '' placeholder (a round ended, the next one has
            // no content yet), no visible button is streaming — the last
            // sealed section must keep showing "思考".
            isStreaming: sections.streaming &&
                i == texts.length - 1 &&
                sections.texts.last.isNotEmpty,
            index: indices[i],
            messageId: messageId,
          ),
        ),
      );
    }

    // If multiple sections, show them in a column
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }
}

class _ReasoningButton extends ConsumerStatefulWidget {
  final String reasoningText;
  final bool isStreaming;
  final int index;
  final String messageId;

  const _ReasoningButton({
    super.key,
    required this.reasoningText,
    required this.isStreaming,
    required this.index,
    required this.messageId,
  });

  @override
  ConsumerState<_ReasoningButton> createState() => _ReasoningButtonState();
}

class _ReasoningButtonState extends ConsumerState<_ReasoningButton>
    with ProcessExpansion<_ReasoningButton> {
  ThinkingPreview? _preview;
  int _pendingLength = 0;
  String? _conversation;

  @override
  void didUpdateWidget(_ReasoningButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isStreaming ||
        widget.reasoningText != oldWidget.reasoningText) {
      _preview = null;
    }
  }

  String _livePreview() {
    final id = _reasoningConversation(ref, widget.messageId);
    if (id == null) return thinkingPreview(widget.reasoningText, active: true);
    if (_preview == null || _conversation != id) {
      _conversation = id;
      final manager = ref.read(chatStreamManagerProvider);
      final sections = manager.reasoningSectionsFor(id);
      final seeded = widget.index < sections.length;
      _preview = ThinkingPreview()
        ..append(seeded ? sections[widget.index] : widget.reasoningText);
      _pendingLength = seeded ? manager.pendingReasoningDeltaLengthFor(id) : 0;
    }
    ref.listen(streamingReasoningAppendProvider(id), (prev, next) {
      if (next == null || next.sectionIndex != widget.index) return;
      final offset = _pendingLength;
      _pendingLength = 0;
      if (next.text.length <= offset) return;
      final before = _preview!.value;
      _preview!.append(next.text.substring(offset));
      if (before != _preview!.value) setState(() {});
    });
    return _preview!.value;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final active = widget.isStreaming;
    final preview = active
        ? _livePreview()
        : thinkingPreview(widget.reasoningText, active: false);
    Widget content({required bool inline}) => _ReasoningContent(
          key: ValueKey((widget.messageId, widget.index, inline)),
          inline: inline,
          messageId: widget.messageId,
          sectionIndex: widget.index,
          initialReasoningText: widget.reasoningText,
          isStreaming: active,
        );
    return ProcessRow(
      label: active ? l.chatThinking : l.chatThinkingComplete,
      icon: active && !MediaQuery.disableAnimationsOf(context)
          ? const SizedBox.square(
              dimension: 14, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.psychology_outlined),
      expanded: expanded,
      onToggle: toggleExpansion,
      preview: preview,
      badge: expanded
          ? IconButton(
              icon: const Icon(Icons.open_in_full, size: 16),
              tooltip: l.htmlFullscreen,
              visualDensity: VisualDensity.compact,
              onPressed: () => showDialog(
                  context: context, builder: (_) => content(inline: false)),
            )
          : null,
      child: content(inline: true),
    );
  }
}

/// Shared incremental Markdown renderer for inline and dialog views.
///
/// Watches [streamingReasoningSectionsProvider] for live updates — during
/// streaming it shows incremental content for the active section.
/// Also watches [streamingHasFirstTokenProvider] and [isStreamingProvider]
/// to reactively update the header from "思考中" to "思考" when
/// reasoning completes (text content starts arriving or stream ends).
class _ReasoningContent extends ConsumerStatefulWidget {
  final String messageId;
  final int sectionIndex;
  final String initialReasoningText;
  final bool isStreaming;

  final bool inline;
  const _ReasoningContent({
    super.key,
    required this.inline,
    required this.messageId,
    required this.sectionIndex,
    required this.initialReasoningText,
    required this.isStreaming,
  });

  @override
  ConsumerState<_ReasoningContent> createState() => _ReasoningContentState();
}

class _ReasoningContentState extends ConsumerState<_ReasoningContent>
    with SingleTickerProviderStateMixin {
  late ScrollController _scrollController;
  bool _userScrolledUp = false;
  final _reading = <ReadingSelectionStarted>{};
  final StringBuffer _displayBuffer = StringBuffer();
  String? _displaySnapshot;
  String? _markdownAppend;
  int _markdownAppendSequence = 0;
  int _markdownAppendCount = 0;
  int _markdownSessionGeneration = 0;
  int _previousTextLength = 0;
  int _lastReasoningSequence = -1;
  int _pendingReasoningPrefixLength = 0;
  bool _hasSeededReasoning = false;

  /// Drives the completion sequence for the corner status icon: spinner
  /// fades out (0.5s) → checkmark pops in with a jelly bounce (0.5s) →
  /// holds (1s) → pops out with a jelly shrink (1s, as long as the
  /// fade-out + pop-in process) → corner empty.
  /// Total duration 3s. Both [TweenSequence]s below sum to 120 weight
  /// points (25ms per point) so their phases stay aligned.
  late final AnimationController _completionController;
  late final Animation<double> _spinnerOpacity;
  late final Animation<double> _checkmarkScale;

  /// Whether the first build has been tracked, and the completion state
  /// seen on the previous build. Used to detect completion transitions.
  bool _completionTracked = false;
  bool _prevComplete = false;

  /// Whether the pop animation has been started for the current completion.
  /// A panel opened after completion keeps [false] and shows an empty
  /// corner (the checkmark only plays as the spinner→complete transition);
  /// once a false→true transition is observed this becomes true and the
  /// corner rendering is driven by [_completionController].
  bool _completionAnimated = false;

  static const _spinnerKey = ValueKey('reasoning-corner-spinner');
  static const _checkKey = ValueKey('reasoning-corner-check');

  @override
  void initState() {
    super.initState();
    _setDisplayText(widget.initialReasoningText);
    _previousTextLength = _displayBuffer.length;
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
    _completionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    _spinnerOpacity = TweenSequence<double>([
      // Spinner fade-out over the first 0.5s ([0, 500ms]).
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 20,
      ),
      // Weights sum to 120 so the fade lands exactly on the same
      // 25ms-per-point grid as [_checkmarkScale] (fade ends at 500ms,
      // exactly when the checkmark starts popping in).
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 100),
    ]).animate(_completionController);
    _checkmarkScale = TweenSequence<double>([
      // Not visible during the fade-out.
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 20),
      // Jelly pop-in over 0.5s ([500ms, 1000ms]): elasticOut overshoots
      // past 1.0 (scale > 1) then settles, giving the 果冻弹跳 bounce.
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.elasticOut)),
        weight: 20,
      ),
      // Hold at full scale for 1s ([1000ms, 2000ms]).
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 40),
      // Jelly pop-out over 1s ([2000ms, 3000ms]): as long as the fade-out
      // + pop-in process. elasticOut.flipped shrinks with a wobble and
      // never goes negative (no mirrored blip).
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.elasticOut.flipped)),
        weight: 40,
      ),
    ]).animate(_completionController);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _completionController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    final isAtBottom = (maxScroll - currentScroll) <= 50;
    if (isAtBottom == _userScrolledUp) {
      setState(() => _userScrolledUp = !isAtBottom);
    }
  }

  void _scrollToBottom() {
    _userScrolledUp = false;
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  void _appendReasoningUpdate(StreamingReasoningAppend append) {
    if (append.sequence <= _lastReasoningSequence) return;
    _lastReasoningSequence = append.sequence;
    if (append.sectionIndex != widget.sectionIndex || append.text.isEmpty) {
      return;
    }
    final skippedLength = _pendingReasoningPrefixLength;
    _pendingReasoningPrefixLength = 0;
    if (append.text.length <= skippedLength) return;
    final delta = append.text.substring(skippedLength);
    _displayBuffer.write(delta);
    _displaySnapshot = null;
    _markdownAppend = delta;
    _markdownAppendSequence++;
    _markdownAppendCount++;
  }

  void _setDisplayText(String text) {
    if (_displayBuffer.length != text.length) {
      _markdownSessionGeneration++;
    }
    _displayBuffer
      ..clear()
      ..write(text);
    _displaySnapshot = text;
  }

  @override
  void didUpdateWidget(_ReasoningContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isStreaming &&
        (oldWidget.isStreaming ||
            widget.initialReasoningText != oldWidget.initialReasoningText)) {
      _setDisplayText(widget.initialReasoningText);
    }
    if (widget.isStreaming && !oldWidget.isStreaming) {
      _hasSeededReasoning = false;
    }
  }

  String get _displayText => _displaySnapshot ??= _displayBuffer.toString();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Watch all sections from provider and extract the one for this dialog.
    // If the section index is within range, use the provider's version
    // (which may have been updated since the dialog opened).
    final convId = widget.isStreaming
        ? _reasoningConversation(ref, widget.messageId)
        : null;
    final allSections = convId != null
        ? ref.watch(streamingReasoningSectionsProvider(convId))
        : const <String>[];
    final latestReasoningAppend = convId != null
        ? ref.watch(streamingReasoningAppendProvider(convId))
        : null;
    if (!_hasSeededReasoning) {
      if (widget.isStreaming && convId != null) {
        final manager = ref.read(chatStreamManagerProvider);
        final sections = manager.reasoningSectionsFor(convId);
        if (widget.sectionIndex < sections.length &&
            sections[widget.sectionIndex].isNotEmpty) {
          _setDisplayText(sections[widget.sectionIndex]);
        }
        _pendingReasoningPrefixLength =
            manager.pendingReasoningDeltaLengthFor(convId);
      }
      _lastReasoningSequence = convId == null
          ? -1
          : ref.read(streamingReasoningAppendProvider(convId))?.sequence ?? -1;
      _hasSeededReasoning = true;
    }
    final currentAppend = convId == null
        ? latestReasoningAppend
        : ref.read(streamingReasoningAppendProvider(convId));
    if (currentAppend != null) _appendReasoningUpdate(currentAppend);
    if (convId != null) {
      ref.listen(streamingReasoningAppendProvider(convId), (prev, next) {
        if (!mounted || next == null) return;
        setState(() => _appendReasoningUpdate(next));
      });
    }
    if (widget.sectionIndex < allSections.length &&
        allSections[widget.sectionIndex].length > _displayBuffer.length) {
      final providerText = allSections[widget.sectionIndex];
      _setDisplayText(providerText);
    }
    final displayLength = _displayBuffer.length;

    // Auto-scroll to bottom when new content arrives, unless the user
    // has manually scrolled up (interrupted auto-scroll).
    if (!widget.inline && displayLength > _previousTextLength) {
      _previousTextLength = displayLength;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_reading.isEmpty &&
            !_userScrolledUp &&
            _scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }

    // The inline row owns the current section flag. A dialog can outlive
    // that row, so follow its own round's answer or a later section. The
    // whole reply's first-token flag only describes the initial thought.
    final index = widget.sectionIndex;
    final isPanelStreaming = widget.inline
        ? widget.isStreaming
        : convId != null &&
            ref.watch(isStreamingProvider(convId)) &&
            allSections.length <= index + 1 &&
            !(index == 0 &&
                ref.watch(streamingHasFirstTokenProvider(convId))) &&
            !ref.watch(streamingTextSectionsProvider(convId).select(
              (chunks) => index < chunks.length && chunks[index].isNotEmpty,
            )) &&
            !ref.watch(streamingTextAppendProvider(convId).select(
              (delta) =>
                  delta != null &&
                  delta.chunkIndex >= index &&
                  delta.text.isNotEmpty,
            ));
    final isReasoningComplete = !isPanelStreaming;

    final showEmpty = displayLength == 0 && !isReasoningComplete;

    // Detect completion transitions to drive the corner checkmark sequence.
    // The first build only records the initial state (a panel opened after
    // completion shows an empty corner, no animation). On a false→true
    // transition the sequence plays once; on true→false (a new stream —
    // e.g. the next message — resets hasFirstToken and restarts streaming)
    // the animation resets so the next completion can replay it. Note that
    // additional reasoning rounds within one stream keep the completion
    // state sticky (like the pre-existing "思考" header) and do not
    // replay the animation.
    if (widget.inline || !_completionTracked) {
      _completionTracked = true;
      _prevComplete = isReasoningComplete;
    } else if (isReasoningComplete != _prevComplete) {
      _prevComplete = isReasoningComplete;
      if (isReasoningComplete) {
        _completionAnimated = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _completionController.forward(from: 0);
        });
      } else {
        _completionAnimated = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _completionController.reset();
        });
      }
    }

    final markdown = ChatMarkdown(
      key: ValueKey(
        'reasoning-markdown:${widget.messageId}:${widget.sectionIndex}',
      ),
      data: isPanelStreaming ? widget.initialReasoningText : _displayText,
      secondary: true,
      incremental: isPanelStreaming,
      incrementalKey: isPanelStreaming
          ? '$convId:${widget.messageId}:${widget.sectionIndex}:$isDark:$_markdownSessionGeneration'
          : null,
      incrementalAppend: isPanelStreaming ? _markdownAppend : null,
      incrementalSequence: isPanelStreaming && _markdownAppend != null
          ? _markdownAppendSequence
          : null,
      incrementalInitialUpdateCount: _markdownAppendCount,
      fullTextOnInvalidation: isPanelStreaming ? () => _displayText : null,
    );
    if (widget.inline) return markdown;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── Header ──
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.psychology_outlined,
                  size: 20,
                  color: Colors.orange[700],
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ConstrainedText(
                    isReasoningComplete
                        ? AppLocalizations.of(context)!.chatThinkingComplete
                        : AppLocalizations.of(context)!.chatThinking,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.orange[700]),
                    maxLines: 1,
                  ),
                ),
                // Corner status icon: the spinner while streaming, then on
                // completion it fades out (0.5s) and a checkmark pops in
                // with a jelly bounce (0.5s), holds 1s, then pops out with
                // a jelly shrink (1s — as long as the fade-out + pop-in
                // process) leaving the corner empty. The checkmark only
                // plays as the spinner→complete transition; a panel opened
                // after completion shows an empty corner. The slot keeps a
                // constant size so the close button never jumps during the
                // sequence.
                SizedBox(
                  width: 21,
                  height: 21,
                  child: AnimatedBuilder(
                    animation: _completionController,
                    builder: (context, _) {
                      final bool showSpinner;
                      final double spinnerOpacity;
                      final double checkScale;
                      if (!isReasoningComplete) {
                        showSpinner = true;
                        spinnerOpacity = 1;
                        checkScale = 0;
                      } else if (_completionAnimated) {
                        showSpinner = _spinnerOpacity.value > 0.001;
                        spinnerOpacity = _spinnerOpacity.value;
                        checkScale = _checkmarkScale.value;
                      } else {
                        // Panel opened after completion: no static
                        // checkmark — the corner stays empty.
                        showSpinner = false;
                        spinnerOpacity = 0;
                        checkScale = 0;
                      }
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          if (showSpinner)
                            Opacity(
                              key: _spinnerKey,
                              opacity: spinnerOpacity,
                              child: SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.orange[700],
                                ),
                              ),
                            ),
                          if (checkScale > 0.001)
                            Transform.scale(
                              key: _checkKey,
                              scale: checkScale,
                              // Scale about the slot center so the jelly
                              // bounce pops in place (原地弹出) instead of
                              // drifting down-right and clipping.
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.check,
                                size: 21,
                                color: Colors.green,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(context),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
              ],
            ),
          ),
          // ── Content (with auto-scroll) ──
          Flexible(
            child: showEmpty
                ? const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : Stack(
                    children: [
                      // Draggable scrollbar once the thinking has completed.
                      // While still streaming the scrollbar is kept fully
                      // hidden (no thumb, zero thickness so nothing paints)
                      // and the jump-to-bottom button below is the only
                      // scroll affordance. The scrollbar stays in the tree
                      // in both phases so the scroll position survives the
                      // streaming → completed transition.
                      Scrollbar(
                        controller: _scrollController,
                        thumbVisibility: !isPanelStreaming,
                        interactive: !isPanelStreaming,
                        thickness: isPanelStreaming ? 0 : null,
                        child: SingleChildScrollView(
                          controller: _scrollController,
                          padding: const EdgeInsets.all(16),
                          child: NotificationListener<ReadingSelectionStarted>(
                              onNotification: (selection) {
                                _reading.add(selection);
                                selection.onEnd =
                                    () => _reading.remove(selection);
                                return true;
                              },
                              child: markdown),
                        ),
                      ),
                      // "Jump to bottom" button — only while the reasoning
                      // is still streaming and the user has manually
                      // scrolled up (interrupted auto-scroll). Once the
                      // thinking completes the button disappears and the
                      // draggable scrollbar above takes over.
                      if (_userScrolledUp && isPanelStreaming)
                        Positioned(
                          right: 16,
                          bottom: 16,
                          child: Material(
                            elevation: 4,
                            shape: const CircleBorder(),
                            color: Colors.orange[700],
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: _scrollToBottom,
                              child: Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.arrow_downward,
                                  size: 20,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
