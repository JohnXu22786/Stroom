part of 'chat_page.dart';

class _CachedStreamingMarkdown {
  final String text;
  final bool isDark;
  final bool isStreaming;
  final Widget widget;

  const _CachedStreamingMarkdown({
    required this.text,
    required this.isDark,
    required this.isStreaming,
    required this.widget,
  });
}

/// Exercises the streaming counter's recount and append paths in focused tests.
@visibleForTesting
List<int> countStreamingMarkdownSearchForTesting({
  required String initialText,
  required List<String> appendedParts,
  required String lowerQuery,
  required bool useAppendApi,
  bool useLiveFragmentsApi = false,
}) {
  final counter = _StreamingSearchOccurrenceCount();
  var text = initialText;
  counter.countFor(text, lowerQuery);
  final counts = <int>[];
  for (final appended in appendedParts) {
    text += appended;
    final count = useLiveFragmentsApi
        ? counter.countLiveFragmentsFor([text], lowerQuery)
        : useAppendApi
            ? counter.countForAppend(appended, text.length, lowerQuery) ??
                counter.countFor(text, lowerQuery)
            : counter.countFor(text, lowerQuery);
    counts.add(count);
  }
  return counts;
}

class _StreamingSearchOccurrenceCount {
  static final _caseIgnorablePattern = RegExp(
    r'^\p{Case_Ignorable}+$',
    unicode: true,
  );
  static final _blockMarkdownSyntaxPattern = RegExp(
    r'(^|\n) {0,3}(?:#{1,6}(?:[ \t]|$)|>|[-+](?:[ \t]|$)|'
    r'[0-9]{1,9}[.)](?:[ \t]|$)|(?:=+|-+)\s*$)',
  );

  String _query = '';
  int _textLength = 0;
  String _tail = '';
  int _count = 0;
  int _nextSearchIndex = 0;
  int _lowerTextLength = 0;
  int _liveRawTextLength = 0;
  bool _canAppendIncrementally = false;
  bool _hasPendingFinalSigma = false;
  String? _nodeBoundary;
  String? _unfinishedFenceChar;
  int _unfinishedFenceLength = 0;
  int _fenceLineStage = 0;
  int _fenceLineLeadingSpaces = 0;
  int _fenceLinePostQuoteSpaces = 0;
  int _fenceLineRunLength = 0;
  bool _fenceLineQuoteSpaceConsumed = false;
  bool _fencePreviousRawWasCr = false;
  bool _textEndsWithCr = false;
  int? _lastSequence;

  int countFor(String text, String lowerQuery, {int? sequence}) {
    if (_query != lowerQuery) _reset(lowerQuery);
    // Live text sections only append. Comparing lengths avoids rescanning the
    // growing prefix just to confirm that the new snapshot extends it.
    if (text.length == _textLength) {
      _lastSequence = sequence ?? _lastSequence;
      return _count;
    }

    if (_unfinishedFenceChar != null &&
        text.length > _textLength &&
        lowerQuery.isNotEmpty &&
        !_hasPendingFinalSigma) {
      if (_scanUnfinishedFence(text.substring(_textLength))) {
        _textLength = text.length;
        _lastSequence = sequence ?? _lastSequence;
        return _count;
      }
      // A closing fence changes the searchable text. Recount once at that
      // boundary; subsequent appends use the normal path.
      final count = _recount(text, lowerQuery);
      _lastSequence = sequence;
      return count;
    }

    if (_canAppendIncrementally &&
        text.length > _textLength &&
        lowerQuery.isNotEmpty) {
      var appended = text.substring(_textLength);
      if (_textEndsWithCr && appended.startsWith('\n')) {
        appended = appended.substring(1);
      }
      if (_hasMarkdownSyntax(appended) || appended.contains('\u03A3')) {
        return _recount(text, lowerQuery);
      }
      final normalizedAppended =
          appended.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      _appendLowerText(normalizedAppended.toLowerCase(), lowerQuery);
      _textLength = text.length;
      _textEndsWithCr = text.endsWith('\r');
      _lastSequence = sequence ?? _lastSequence;
      return _count;
    }

    final count = _recount(text, lowerQuery);
    _lastSequence = sequence;
    return count;
  }

  int? countForAppend(
    String appended,
    int sourceLength,
    String lowerQuery, {
    int? sequence,
  }) {
    if (_query != lowerQuery) return null;
    final lastSequence = _lastSequence;
    if (sequence != null &&
        lastSequence != null &&
        sequence > lastSequence + 1) {
      return null;
    }
    if (sourceLength == _textLength) {
      _lastSequence = sequence ?? lastSequence;
      return _count;
    }
    if (sourceLength < _textLength ||
        sourceLength != _textLength + appended.length ||
        lowerQuery.isEmpty) {
      return null;
    }

    if (_unfinishedFenceChar != null) {
      if (!_scanUnfinishedFence(appended)) return null;
      _textLength = sourceLength;
      _textEndsWithCr = appended.endsWith('\r');
      _lastSequence = sequence ?? lastSequence;
      return _count;
    }
    if (!_canAppendIncrementally ||
        _hasMarkdownSyntax(appended) ||
        appended.contains('\u03A3')) {
      return null;
    }

    var normalizedAppended = appended;
    if (_textEndsWithCr && normalizedAppended.startsWith('\n')) {
      normalizedAppended = normalizedAppended.substring(1);
    }
    normalizedAppended =
        normalizedAppended.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    _appendLowerText(normalizedAppended.toLowerCase(), lowerQuery);
    _textLength = sourceLength;
    _textEndsWithCr = appended.endsWith('\r');
    _lastSequence = sequence ?? lastSequence;
    return _count;
  }

  int countLiveFragmentsFor(List<String> fragments, String lowerQuery) {
    if (_query != lowerQuery) _reset(lowerQuery);
    var liveTextLength = 0;
    for (final fragment in fragments) {
      liveTextLength += fragment.length;
    }
    if (liveTextLength < _liveRawTextLength) _reset(lowerQuery);
    // Fragment snapshots are append-only; a rebuild with no new source text
    // cannot change contextual lowercase or the occurrence count.
    if (liveTextLength == _liveRawTextLength) return _count;

    final appendedLength = liveTextLength - _liveRawTextLength;
    final appendedParts = <String>[];
    var remaining = appendedLength;
    for (var i = fragments.length - 1; i >= 0 && remaining > 0; i--) {
      final fragment = fragments[i];
      final take = fragment.length < remaining ? fragment.length : remaining;
      appendedParts.add(fragment.substring(fragment.length - take));
      remaining -= take;
    }
    final appended = appendedParts.reversed.join();
    if (_hasPendingFinalSigma) {
      if (lowerQuery.isNotEmpty &&
          !appended.contains('\u03A3') &&
          _caseIgnorablePattern.hasMatch(appended)) {
        // Case-ignorable suffixes cannot settle the pending sigma. Count them
        // incrementally and keep waiting for a boundary or a cased character.
        _appendLowerText(appended.toLowerCase(), lowerQuery);
        _liveRawTextLength = liveTextLength;
        return _count;
      }
      final text = fragments.join();
      final count = _recount(text, lowerQuery);
      _liveRawTextLength = liveTextLength;
      return count;
    }

    if (appendedLength > 0 && lowerQuery.isNotEmpty) {
      if (!_canAppendIncrementally ||
          appended.contains('\u03A3') ||
          _hasMarkdownSyntax(appended)) {
        final text = fragments.join();
        final count = _recount(text, lowerQuery);
        _liveRawTextLength = liveTextLength;
        return count;
      }
      _appendLowerText(appended.toLowerCase(), lowerQuery);
    }
    _liveRawTextLength = liveTextLength;
    return _count;
  }

  int _recount(String text, String lowerQuery) {
    final searchableTextNodes = searchableMarkdownTextNodes(
      ChatMarkdown.searchSource(text),
    );
    final searchableText = searchableTextNodes.join();
    _nodeBoundary = _searchNodeBoundaryFor(searchableText, lowerQuery);
    final separator = _nodeBoundary ?? '';
    final lowerSearchableText =
        searchableTextNodes.map((node) => node.toLowerCase()).join(separator);
    _hasPendingFinalSigma = searchableTextNodes.any((node) {
      final lowerNode = node.toLowerCase();
      return _hasUnresolvedFinalSigma(node, lowerNode);
    });
    _count = 0;
    _nextSearchIndex = 0;
    _lowerTextLength = lowerSearchableText.length;
    _tail = '';
    if (lowerQuery.isNotEmpty) {
      var nodeOffset = 0;
      for (var nodeIndex = 0;
          nodeIndex < searchableTextNodes.length;
          nodeIndex++) {
        final node = searchableTextNodes[nodeIndex];
        final lowerNode = node.toLowerCase();
        var start = 0;
        while (true) {
          final index = lowerNode.indexOf(lowerQuery, start);
          if (index == -1) break;
          _nextSearchIndex = nodeOffset + index + lowerQuery.length;
          _count++;
          start = index + lowerQuery.length;
        }
        nodeOffset += lowerNode.length;
        if (nodeIndex + 1 < searchableTextNodes.length) {
          nodeOffset += separator.length;
        }
      }
    }
    _textLength = text.length;
    _textEndsWithCr = text.endsWith('\r');
    _setUnfinishedFenceState(text);
    _canAppendIncrementally = lowerQuery.isNotEmpty &&
        !_hasPendingFinalSigma &&
        _unfinishedFenceChar == null &&
        _nodeBoundary != null &&
        _hasAppendableTextSuffix(text);
    if (_canAppendIncrementally && lowerQuery.length > 1) {
      final tailLength = lowerQuery.length - 1;
      _tail = lowerSearchableText.length <= tailLength
          ? lowerSearchableText
          : lowerSearchableText.substring(
              lowerSearchableText.length - tailLength,
            );
    }
    return _count;
  }

  String? _searchNodeBoundaryFor(String text, String lowerQuery) {
    for (var codePoint = 0xe000; codePoint <= 0xf8ff; codePoint++) {
      final candidate = String.fromCharCode(codePoint);
      if (!text.contains(candidate) && !lowerQuery.contains(candidate)) {
        return candidate;
      }
    }
    for (var codePoint = 0xf0000; codePoint <= 0xffffd; codePoint++) {
      final candidate = String.fromCharCode(codePoint);
      if (!text.contains(candidate) && !lowerQuery.contains(candidate)) {
        return candidate;
      }
    }
    return null;
  }

  bool _hasAppendableTextSuffix(String text) {
    if (text.isEmpty || text.endsWith('\n') || text.endsWith('\r')) {
      return false;
    }
    const trailingSyntax = r'`*_~\<>$&;[]().#!-+=';
    return !trailingSyntax.contains(text.substring(text.length - 1));
  }

  bool _hasMarkdownSyntax(String text) =>
      text.contains('`') ||
      text.contains('*') ||
      text.contains('_') ||
      text.contains('~') ||
      text.contains(r'\') ||
      text.contains(r'$') ||
      text.contains('&') ||
      text.contains('[') ||
      text.contains(']') ||
      text.contains('.') ||
      text.contains(')') ||
      text.contains(';') ||
      text.contains('\n') ||
      text.contains('\r') ||
      text.contains('<') ||
      text.contains('>') ||
      _blockMarkdownSyntaxPattern.hasMatch(text);

  bool _hasUnresolvedFinalSigma(
    String searchableText,
    String lowerSearchableText,
  ) {
    final lastSigmaIndex = searchableText.lastIndexOf('\u03A3');
    if (lastSigmaIndex == -1) return false;
    final lowerSigmaIndex =
        searchableText.substring(0, lastSigmaIndex).toLowerCase().length;
    if (lowerSigmaIndex >= lowerSearchableText.length ||
        lowerSearchableText.codeUnitAt(lowerSigmaIndex) != 0x03C2) {
      return false;
    }
    // A later cased letter changes this sigma only when the current suffix
    // contains no non-case-ignorable boundary. Probe that exact condition
    // once after a recount; settled sigmas can then use the append path.
    final lowerWithFollowingCased = (searchableText + 'A').toLowerCase();
    return lowerWithFollowingCased.codeUnitAt(lowerSigmaIndex) == 0x03C3;
  }

  void _appendLowerText(String appended, String lowerQuery) {
    final searchText = _tail + appended;
    final tailStart = _lowerTextLength - _tail.length;
    var start = _nextSearchIndex > tailStart ? _nextSearchIndex - tailStart : 0;
    while (true) {
      final index = searchText.indexOf(lowerQuery, start);
      if (index == -1) break;
      if (index + lowerQuery.length > _tail.length) {
        _count++;
        _nextSearchIndex = tailStart + index + lowerQuery.length;
      }
      start = index + lowerQuery.length;
    }
    _lowerTextLength += appended.length;
    final tailLength = lowerQuery.length - 1;
    _tail = tailLength == 0 || searchText.length <= tailLength
        ? (tailLength == 0 ? '' : searchText)
        : searchText.substring(searchText.length - tailLength);
  }

  void _reset(String lowerQuery) {
    _query = lowerQuery;
    _textLength = 0;
    _tail = '';
    _count = 0;
    _nextSearchIndex = 0;
    _lowerTextLength = 0;
    _liveRawTextLength = 0;
    _canAppendIncrementally = false;
    _hasPendingFinalSigma = false;
    _nodeBoundary = null;
    _unfinishedFenceChar = null;
    _unfinishedFenceLength = 0;
    _resetFenceLineState();
    _fencePreviousRawWasCr = false;
    _textEndsWithCr = false;
    _lastSequence = null;
  }

  void _setUnfinishedFenceState(String text) {
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    var inFence = false;
    String? fenceChar;
    var fenceLength = 0;
    final lines = normalized.split('\n');
    var trailingLineIsFenceContent = false;
    for (final line in lines) {
      trailingLineIsFenceContent = inFence;
      final withoutQuote = _stripFenceBlockquote(line.trimRight());
      if (inFence) {
        if (_isFenceClosingLine(withoutQuote, fenceChar!, fenceLength)) {
          inFence = false;
          fenceChar = null;
          fenceLength = 0;
        }
      } else {
        final opening = _findFenceOpening(withoutQuote);
        if (opening != null) {
          inFence = true;
          fenceChar = opening.$1;
          fenceLength = opening.$2;
        }
      }
    }
    _unfinishedFenceChar = inFence ? fenceChar : null;
    _unfinishedFenceLength = inFence ? fenceLength : 0;
    _resetFenceLineState();
    if (inFence && trailingLineIsFenceContent) {
      final trailingLine = normalized.substring(
        normalized.lastIndexOf('\n') + 1,
      );
      for (final char in trailingLine.split('')) {
        _trackFenceLineChar(char);
      }
    }
    _fencePreviousRawWasCr = text.endsWith('\r');
  }

  /// Scans only newly received characters while an unterminated fence is
  /// active. The markdown stripper emits the same single trailing blank line
  /// regardless of how much more fence content arrives, so its searchable
  /// output and count remain unchanged until a closing fence appears.
  bool _scanUnfinishedFence(String appended) {
    final fenceLength = _unfinishedFenceLength;
    for (final char in appended.split('')) {
      if (_fencePreviousRawWasCr && char == '\n') {
        _fencePreviousRawWasCr = false;
        continue;
      }
      _fencePreviousRawWasCr = false;
      if (char == '\r') {
        if (_isFenceLineClosingCandidate(fenceLength)) {
          _unfinishedFenceChar = null;
          _unfinishedFenceLength = 0;
          _resetFenceLineState();
          return false;
        }
        _resetFenceLineState();
        _fencePreviousRawWasCr = true;
      } else if (char == '\n') {
        if (_isFenceLineClosingCandidate(fenceLength)) {
          _unfinishedFenceChar = null;
          _unfinishedFenceLength = 0;
          _resetFenceLineState();
          return false;
        }
        _resetFenceLineState();
      } else {
        _trackFenceLineChar(char);
      }
    }
    if (_isFenceLineClosingCandidate(fenceLength)) {
      _unfinishedFenceChar = null;
      _unfinishedFenceLength = 0;
      _resetFenceLineState();
      return false;
    }
    return true;
  }

  void _resetFenceLineState() {
    _fenceLineStage = 0;
    _fenceLineLeadingSpaces = 0;
    _fenceLinePostQuoteSpaces = 0;
    _fenceLineRunLength = 0;
    _fenceLineQuoteSpaceConsumed = false;
  }

  void _trackFenceLineChar(String char) {
    final fenceChar = _unfinishedFenceChar!;
    if (_fenceLineStage == 4) return;
    if (_fenceLineStage == 0) {
      if (char == ' ' && _fenceLineLeadingSpaces < 3) {
        _fenceLineLeadingSpaces++;
      } else if (char == '>') {
        _fenceLineStage = 1;
      } else if (char == fenceChar) {
        _fenceLineStage = 2;
        _fenceLineRunLength = 1;
      } else {
        _fenceLineStage = 4;
      }
      return;
    }
    if (_fenceLineStage == 1) {
      if (char == ' ' && !_fenceLineQuoteSpaceConsumed) {
        _fenceLineQuoteSpaceConsumed = true;
      } else if (char == ' ' && _fenceLinePostQuoteSpaces < 3) {
        _fenceLinePostQuoteSpaces++;
      } else if (char == fenceChar) {
        _fenceLineStage = 2;
        _fenceLineRunLength = 1;
      } else {
        _fenceLineStage = 4;
      }
      return;
    }
    if (_fenceLineStage == 2) {
      if (char == fenceChar) {
        _fenceLineRunLength++;
      } else if (_fenceLineRunLength >= _unfinishedFenceLength &&
          char.trim().isEmpty) {
        _fenceLineStage = 3;
      } else {
        _fenceLineStage = 4;
      }
      return;
    }
    if (char.trim().isNotEmpty) _fenceLineStage = 4;
  }

  bool _isFenceLineClosingCandidate(int fenceLength) =>
      (_fenceLineStage == 2 || _fenceLineStage == 3) &&
      _fenceLineRunLength >= fenceLength;

  static String _stripFenceBlockquote(String line) {
    var i = 0;
    while (i < line.length && i < 3 && line[i] == ' ') {
      i++;
    }
    if (i >= line.length || line[i] != '>') return line;
    i++;
    if (i < line.length && line[i] == ' ') i++;
    return line.substring(i);
  }

  static (String, int)? _findFenceOpening(String line) {
    var i = 0;
    while (i < line.length && i < 3 && line[i] == ' ') {
      i++;
    }
    if (i >= line.length || (line[i] != '`' && line[i] != '~')) return null;
    final char = line[i];
    var end = i;
    while (end < line.length && line[end] == char) {
      end++;
    }
    if (end - i < 3 || (char == '`' && line.substring(end).contains('`'))) {
      return null;
    }
    return (char, end - i);
  }

  static bool _isFenceClosingLine(String line, String char, int length) {
    var i = 0;
    while (i < line.length && i < 3 && line[i] == ' ') {
      i++;
    }
    final trimmed = line.substring(i).trimRight();
    if (trimmed.isEmpty || trimmed[0] != char) return false;
    var run = 0;
    while (run < trimmed.length && trimmed[run] == char) {
      run++;
    }
    return run >= length && trimmed.substring(run).trim().isEmpty;
  }
}

extension _ChatPageBubblesExt on _ChatPageState {
  /// Compact error alert. Raw request and response information is available
  /// through the details action instead of expanding the transcript inline.
  Widget _buildErrorMessageBubble({
    required BuildContext context,
    required TextMessage message,
    required ChatMessage? chatMsg,
    required VoidCallback? onRetry,
  }) {
    final cs = Theme.of(context).colorScheme;
    final details = chatMsg?.rawResponse;
    final responseText = details == null
        ? ''
        : formatErrorValueForDisplay(
            details['data'] ?? details['error'] ?? details,
          );
    final errorText = message.text.replaceFirst('错误: ', '').trim();
    final displayErrorText = errorText.isNotEmpty
        ? errorText
        : responseText.isNotEmpty
            ? responseText
            : AppLocalizations.of(context)!.chatSendFailed;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline,
                size: 20,
                color: cs.error,
                semanticLabel: AppLocalizations.of(context)!.chatSendFailed,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SelectableText(
                  displayErrorText,
                  style: TextStyle(color: cs.onSurface),
                ),
              ),
            ],
          ),
          if (onRetry != null ||
              errorText.length > 120 ||
              (chatMsg != null &&
                  (chatMsg.rawRequest != null || chatMsg.rawResponse != null)))
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 32, top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (onRetry != null)
                    FilledButton.tonalIcon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: Text(AppLocalizations.of(context)!.actionRetry),
                    ),
                  if ((chatMsg != null &&
                          (chatMsg.rawRequest != null ||
                              chatMsg.rawResponse != null)) ||
                      errorText.length > 120)
                    TextButton.icon(
                      icon: const Icon(Icons.expand_more, size: 18),
                      label: Text(
                        AppLocalizations.of(context)!.chatViewErrorDetails,
                      ),
                      onPressed: () => _showErrorDetailDialog(
                        context,
                        message.id,
                        fallbackErrorText: errorText,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Renders a list of [MessageSegment]s into widgets: text segments as
  /// Markdown, tool calls as [ToolCallCard]s, and reasoning sections as
  /// inline [ReasoningSection] buttons.
  ///
  /// Shared by the normal assistant bubble (text messages) and the
  /// textStream bubble so both render tool calls and reasoning identically
  /// during streaming.
  Widget _withUiReceipt(
    Widget child,
    String? topic,
    String messageId,
    int part,
    ChatMessage? saved,
  ) {
    if (topic == null) return child;
    final manager = ref.read(chatStreamManagerProvider);
    final activated =
        saved?.loadedSkillIds.contains(kIntelligentUiCapabilityId) == true ||
            (manager.streamingMsgIdFor(topic) == messageId &&
                manager
                    .loadedSkillIdsFor(topic)
                    .contains(kIntelligentUiCapabilityId));
    if (!activated) return child;
    return Consumer(
      builder: (context, scopedRef, _) {
        final conversation = scopedRef
            .watch(conversationsProvider)
            .where((c) => c.id == topic)
            .firstOrNull;
        final assistant = resolveAssistantForSend(
          conversationAssistantId: conversation?.assistantId,
          sessionAssistant: scopedRef.watch(selectedAssistantProvider),
          assistants: scopedRef.watch(assistantProvider),
        );
        final allowed = assistant != null &&
            conversation != null &&
            scopedRef
                    .watch(effectiveAssistantSkillIdsProvider(assistant.id))
                    .asData
                    ?.value
                    .contains(kIntelligentUiCapabilityId) ==
                true;
        return IntelligentUiScope(
          scopeId: '$topic:$messageId:$part',
          enabled: allowed,
          onSubmit: (text) async {
            if (!allowed ||
                text.length > 16000 ||
                !await CapabilityPermissionStore.instance
                    .allowsSkillForAssistantId(
                  assistant.id,
                  kIntelligentUiCapabilityId,
                )) return;
            if (!mounted ||
                !context.mounted ||
                ref.read(activeConversationIdProvider) != topic) return;
            final composer = _composerStateKey.currentState;
            if (composer is ChatComposerWidgetState)
              composer.insertUiDraft(text);
          },
          child: child,
        );
      },
    );
  }

  List<Widget> _buildSegmentWidgets({
    required String messageId,
    required List<MessageSegment> segments,
    ChatMessage? receipt,
    required bool isDark,
    required bool isStreaming,
    required bool hasSearchMatch,
    bool canFold = false,
  }) {
    // Merge consecutive TextSegments to avoid visual breaks
    // between arbitrary streaming chunk boundaries (e.g.
    // throttle intervals). Each text block renders in a
    // single ChatMarkdown for continuity.
    final process = <Widget>[];
    final answer = <Widget>[];
    // When searching, each text segment renders through a highlight-aware
    // markdown generator. Matches are re-found inside every text node, and
    // [occurrenceOffset] (how many occurrences appeared in earlier text
    // segments of this message) keeps the "current" highlight aligned with
    // the global navigation cursor across segments.
    final lowerQuery = hasSearchMatch ? _searchQuery.toLowerCase() : '';
    final messageFirstMatchIndex =
        hasSearchMatch ? _searchMatchFirstIndexByMessageId[messageId]! : 0;
    var occurrenceOffset = 0;
    final streamingConvId = isStreaming && messageId == _streamingMsgId
        ? ref.read(activeConversationIdProvider)
        : null;
    final liveTextChunkCount = streamingConvId == null
        ? 0
        : ref.read(streamingTextSectionsProvider(streamingConvId)).length;
    final reasoning = _reasoningContents[messageId] ?? const <String>[];
    final mergedSegments = mergeConsecutiveTextSegments(segments)
        .where(
          (seg) =>
              seg is! ReasoningSegment ||
              (seg.sectionIndex < reasoning.length &&
                  // The live marker is a space until the manager supplies
                  // a snapshot. Blank settled thoughts do not count as steps.
                  (seg.isStreaming
                      ? reasoning[seg.sectionIndex].isNotEmpty
                      : reasoning[seg.sectionIndex].trim().isNotEmpty)),
        )
        .toList();
    final uiTopic = ref.read(activeConversationIdProvider);
    var answerPart = 0;
    var toolIndex = 0;
    final plan = !canFold ||
            messageId == _keptOpenTurnId ||
            hasSearchMatch ||
            (isStreaming && messageId == _streamingMsgId)
        ? null
        : planTurn(mergedSegments);
    final lastTextSegmentIndex = mergedSegments.lastIndexWhere(
      (segment) => segment is TextSegment,
    );
    for (var segmentIndex = 0;
        segmentIndex < mergedSegments.length;
        segmentIndex++) {
      final seg = mergedSegments[segmentIndex];
      final widgets = segmentIndex == plan?.answerIndex ? answer : process;
      switch (seg) {
        case TextSegment s:
          final part = answerPart++;
          void addReply(Widget child) => widgets.add(
                _withUiReceipt(
                  KeyedSubtree(
                    key: _jumpMarkdownKeys
                        .putIfAbsent(messageId, () => {})
                        .putIfAbsent(part, GlobalKey.new),
                    child: child,
                  ),
                  uiTopic,
                  messageId,
                  part,
                  receipt,
                ),
              );
          if (s.liveMarkdownAppend != null) {
            final seed = s.liveMarkdownSeed ?? '';
            final append = s.liveMarkdownAppend!;
            final searchSourceConvId =
                streamingConvId ?? ref.read(activeConversationIdProvider);
            String materializeMarkdownChunk() {
              final legacySnapshot = searchSourceConvId == null
                  ? null
                  : _legacyFullReplySnapshots['$searchSourceConvId:$messageId'];
              if (legacySnapshot != null && s.chunkIndex == 0) {
                return legacySnapshot;
              }
              final convId =
                  streamingConvId ?? ref.read(activeConversationIdProvider);
              if (convId != null && s.chunkIndex != null) {
                final publishedText = ref
                    .read(chatStreamManagerProvider)
                    .publishedTextChunkFor(convId, s.chunkIndex!);
                if (publishedText != null) return publishedText;
              }
              return '$seed$append';
            }

            final legacyRenderGeneration = searchSourceConvId == null
                ? 0
                : _legacyFullReplyGenerations[
                        '$searchSourceConvId:$messageId'] ??
                    0;

            final searchSourceLength =
                searchSourceConvId != null && s.chunkIndex != null
                    ? ref
                        .read(chatStreamManagerProvider)
                        .publishedTextChunkLengthFor(
                          searchSourceConvId,
                          s.chunkIndex!,
                        )
                    : 0;
            final legacySnapshot = searchSourceConvId == null
                ? null
                : _legacyFullReplySnapshots['$searchSourceConvId:$messageId'];
            final effectiveSearchSourceLength =
                legacySnapshot?.length ?? searchSourceLength;

            if (hasSearchMatch &&
                !(isStreaming &&
                    messageId == _streamingMsgId &&
                    segmentIndex == lastTextSegmentIndex)) {
              final cacheKey = s.chunkIndex == null
                  ? '$messageId:live-segment:$segmentIndex'
                  : '$messageId:live-chunk:${s.chunkIndex}';
              final occurrenceCounter = _streamingSearchOccurrenceCache
                  .putIfAbsent(cacheKey, _StreamingSearchOccurrenceCount.new);
              final appendCount = occurrenceCounter.countForAppend(
                append,
                effectiveSearchSourceLength,
                lowerQuery,
                sequence: s.liveMarkdownSequence,
              );
              occurrenceOffset += appendCount ??
                  occurrenceCounter.countFor(
                    materializeMarkdownChunk(),
                    lowerQuery,
                    sequence: s.liveMarkdownSequence,
                  );
            }

            if (hasSearchMatch) {
              final previewKey = '$messageId:${s.chunkIndex}';
              final searchPreview = _liveMarkdownSearchPreviews.putIfAbsent(
                previewKey,
                () {
                  final initialUpdates =
                      _liveMarkdownAppendCounts[previewKey] ?? 0;
                  if (effectiveSearchSourceLength >
                          LiveMarkdownPreview.maxLength &&
                      searchSourceConvId != null &&
                      s.chunkIndex != null) {
                    if (legacySnapshot != null && s.chunkIndex == 0) {
                      final previewHalfLength =
                          LiveMarkdownPreview.previewHalfLength;
                      return LiveMarkdownPreview.fromExcerpt(
                        legacySnapshot.substring(0, previewHalfLength),
                        legacySnapshot.substring(
                          legacySnapshot.length - previewHalfLength,
                        ),
                        sourceLength: legacySnapshot.length,
                        initialUpdates: initialUpdates,
                        lastSequence: s.liveMarkdownSequence,
                      );
                    }
                    final excerpt = ref
                        .read(chatStreamManagerProvider)
                        .publishedTextChunkExcerptFor(
                          searchSourceConvId,
                          s.chunkIndex!,
                          LiveMarkdownPreview.maxLength,
                        );
                    if (excerpt != null && excerpt.length == 2) {
                      return LiveMarkdownPreview.fromExcerpt(
                        excerpt[0],
                        excerpt[1],
                        sourceLength: searchSourceLength,
                        initialUpdates: initialUpdates,
                        lastSequence: s.liveMarkdownSequence,
                      );
                    }
                  }
                  return LiveMarkdownPreview(
                    materializeMarkdownChunk(),
                    initialUpdates: initialUpdates,
                    lastSequence: s.liveMarkdownSequence,
                  );
                },
              );
              if (searchPreview.exceedsBudget) {
                addReply(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ChatMarkdown(
                      data: '',
                      livePreview: searchPreview,
                      fullTextOnInvalidation: materializeMarkdownChunk,
                    ),
                  ),
                );
              } else {
                final fullText = materializeMarkdownChunk();
                addReply(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ChatMarkdown(
                      data: fullText,
                      streaming: true,
                      search: (
                        query: _searchQuery,
                        start: messageFirstMatchIndex + occurrenceOffset,
                        current: _currentMatchIndex,
                      ),
                    ),
                  ),
                );
              }
            } else {
              addReply(
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: ChatMarkdown(
                    data: seed,
                    incremental: true,
                    incrementalKey:
                        '$messageId:${s.chunkIndex}:$isDark:$legacyRenderGeneration',
                    incrementalAppend: append,
                    incrementalSequence: s.liveMarkdownSequence,
                    incrementalInitialUpdateCount: _liveMarkdownAppendCounts[
                            '$messageId:${s.chunkIndex}'] ??
                        0,
                    fullTextOnInvalidation: materializeMarkdownChunk,
                  ),
                ),
              );
            }
            continue;
          }
          if (s.liveTextFragments != null) {
            if (hasSearchMatch &&
                !(isStreaming &&
                    messageId == _streamingMsgId &&
                    segmentIndex == lastTextSegmentIndex)) {
              final cacheKey = s.chunkIndex == null
                  ? '$messageId:live-segment:$segmentIndex'
                  : '$messageId:live-chunk:${s.chunkIndex}';
              occurrenceOffset += _streamingSearchOccurrenceCache
                  .putIfAbsent(cacheKey, _StreamingSearchOccurrenceCount.new)
                  .countLiveFragmentsFor(s.liveTextFragments!, lowerQuery);
            }
            addReply(
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ChatMarkdown(
                  data: '',
                  streaming: true,
                  plainText: TextSpan(
                    children: s.liveTextFragments!
                        .map((fragment) => TextSpan(text: fragment))
                        .toList(growable: false),
                  ),
                ),
              ),
            );
            continue;
          }
          final canReuseSealedText = !hasSearchMatch &&
              streamingConvId != null &&
              s.chunkIndex != null &&
              s.chunkIndex! < liveTextChunkCount - 1;
          final cacheKey =
              canReuseSealedText ? '$messageId:${s.chunkIndex}' : null;
          final cached =
              cacheKey == null ? null : _streamingMarkdownCache[cacheKey];
          final isActiveStreamingMarkdown = isStreaming &&
              messageId == _streamingMsgId &&
              segmentIndex == lastTextSegmentIndex &&
              s.chunkIndex != null;
          String materializeActiveMarkdownChunk() {
            if (streamingConvId != null && s.chunkIndex != null) {
              final publishedText = ref
                  .read(chatStreamManagerProvider)
                  .publishedTextChunkFor(streamingConvId, s.chunkIndex!);
              if (publishedText != null) return publishedText;
            }
            return s.text;
          }
          // Reading the published snapshot copies the entire growing chunk.
          // Keep that work on paths that need the complete source; the
          // incremental Markdown widget gets it lazily through its recovery
          // callback when it mounts or loses append events.
          final activeSearchPreviewKey = '$messageId:${s.chunkIndex}';
          final existingActiveSearchPreview =
              isActiveStreamingMarkdown && hasSearchMatch
                  ? _liveMarkdownSearchPreviews[activeSearchPreviewKey]
                  : null;
          final activeSearchConvId = isActiveStreamingMarkdown && hasSearchMatch
              ? streamingConvId
              : null;
          final activeSearchChunkIndex =
              isActiveStreamingMarkdown && hasSearchMatch ? s.chunkIndex : null;
          final activeSearchChunkLength = activeSearchConvId != null &&
                  activeSearchChunkIndex != null
              ? ref.read(chatStreamManagerProvider).publishedTextChunkLengthFor(
                    activeSearchConvId,
                    activeSearchChunkIndex,
                  )
              : 0;
          final activeMarkdownText = isActiveStreamingMarkdown &&
                  hasSearchMatch &&
                  !(existingActiveSearchPreview?.exceedsBudget ?? false) &&
                  activeSearchChunkLength <= LiveMarkdownPreview.maxLength
              ? materializeActiveMarkdownChunk()
              : s.text;
          final activeSearchPreview = isActiveStreamingMarkdown &&
                  hasSearchMatch
              ? existingActiveSearchPreview ??
                  _liveMarkdownSearchPreviews.putIfAbsent(
                    activeSearchPreviewKey,
                    () {
                      final initialUpdates =
                          _liveMarkdownAppendCounts[activeSearchPreviewKey] ??
                              0;
                      final sequence = s.liveMarkdownSequence;
                      if (activeSearchChunkLength >
                              LiveMarkdownPreview.maxLength &&
                          activeSearchConvId != null &&
                          activeSearchChunkIndex != null) {
                        final excerpt = ref
                            .read(chatStreamManagerProvider)
                            .publishedTextChunkExcerptFor(
                              activeSearchConvId,
                              activeSearchChunkIndex,
                              LiveMarkdownPreview.maxLength,
                            );
                        if (excerpt != null && excerpt.length == 2) {
                          return LiveMarkdownPreview.fromExcerpt(
                            excerpt[0],
                            excerpt[1],
                            sourceLength: activeSearchChunkLength,
                            initialUpdates: initialUpdates,
                            lastSequence: sequence,
                          );
                        }
                      }
                      return LiveMarkdownPreview(
                        activeMarkdownText,
                        initialUpdates: initialUpdates,
                        lastSequence: sequence,
                      );
                    },
                  )
              : null;
          final useRawActiveSearchPreview =
              activeSearchPreview?.exceedsBudget ?? false;
          if (cached != null &&
              identical(cached.text, s.text) &&
              cached.isDark == isDark &&
              cached.isStreaming == isStreaming) {
            addReply(cached.widget);
          } else {
            final textWidget = Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: useRawActiveSearchPreview
                  ? ChatMarkdown(
                      data: '',
                      livePreview: activeSearchPreview,
                      fullTextOnInvalidation: materializeActiveMarkdownChunk,
                    )
                  : hasSearchMatch
                      ? ChatMarkdown(
                          data: activeMarkdownText,
                          streaming: isActiveStreamingMarkdown,
                          search: (
                            query: _searchQuery,
                            start: messageFirstMatchIndex + occurrenceOffset,
                            current: _currentMatchIndex,
                          ),
                        )
                      : ChatMarkdown(
                          data: s.text,
                          incremental: isActiveStreamingMarkdown,
                          incrementalKey: isActiveStreamingMarkdown
                              ? '$messageId:${s.chunkIndex}:$isDark'
                              : null,
                          incrementalInitialUpdateCount:
                              isActiveStreamingMarkdown
                                  ? _liveMarkdownAppendCounts[
                                          '$messageId:${s.chunkIndex}'] ??
                                      0
                                  : 0,
                          fullTextOnInvalidation: isActiveStreamingMarkdown
                              ? materializeActiveMarkdownChunk
                              : null,
                        ),
            );
            addReply(textWidget);
            if (cacheKey != null) {
              _streamingMarkdownCache[cacheKey] = _CachedStreamingMarkdown(
                text: s.text,
                isDark: isDark,
                isStreaming: isStreaming,
                widget: textWidget,
              );
            }
          }
          // Count occurrences the highlight generator can actually paint
          // (matches inside code/math render as dedicated widgets and never
          // become highlightable text), so the offset stays aligned with the
          // per-segment ordinal of the next text segment.
          if (hasSearchMatch) {
            final isActiveStreamingSearch =
                isStreaming && messageId == _streamingMsgId;
            if (isActiveStreamingSearch &&
                segmentIndex == lastTextSegmentIndex) {
              // The trailing text block cannot shift a later segment's
              // highlight ordinal. Count it once after another text block
              // arrives and seals it instead of recounting it while growing.
            } else if (isActiveStreamingSearch) {
              final cacheKey = s.chunkIndex == null
                  ? '$messageId:segment:$segmentIndex'
                  : '$messageId:chunk:${s.chunkIndex}';
              occurrenceOffset += _streamingSearchOccurrenceCache
                  .putIfAbsent(cacheKey, _StreamingSearchOccurrenceCount.new)
                  .countFor(s.text, lowerQuery);
            } else {
              occurrenceOffset += countSearchableMarkdownOccurrences(
                ChatMarkdown.searchSource(s.text),
                lowerQuery,
              );
            }
          }
        case ErrorSegment s:
          widgets.add(
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: (isDark ? Colors.red[900] : Colors.red[50])!.withValues(
                  alpha: 0.7,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                s.message,
                style: TextStyle(
                  color: isDark ? Colors.red[200] : Colors.red[800],
                  fontSize: 13,
                ),
              ),
            ),
          );
        case ToolCallSegment s:
          // Only group settled successes. A running or failed call must
          // always stay visible, including in partially completed turns.
          final batch = <ToolCallData>[];
          for (var i = segmentIndex; i < mergedSegments.length; i++) {
            final item = mergedSegments[i];
            if (item is! ToolCallSegment ||
                item.data.loadedSkillId != null ||
                item.data.status != ToolCallStatus.completed) {
              break;
            }
            batch.add(item.data);
          }
          if (batch.isEmpty) batch.add(s.data);
          ProcessKey toolKey(int i) =>
              ProcessKey('tool:$messageId:${toolIndex + i}:${batch[i].id}');
          // A third success must not hide a result opened while there
          // were still only one or two standalone calls.
          final storage = PageStorage.maybeOf(context);
          final reading = batch.length >= 3 &&
              messageId == _keptOpenTurnId &&
              batch.asMap().keys.any(
                    (i) =>
                        storage?.readState(context, identifier: toolKey(i)) ==
                        true,
                  );
          if (batch.length >= 3 && !reading) {
            widgets.add(
              ToolGroup(
                key: ProcessKey('batch:$messageId:$toolIndex'),
                tools: batch,
              ),
            );
          } else {
            for (final (i, tool) in batch.indexed) {
              widgets.add(ToolCallCard(key: toolKey(i), data: tool));
            }
          }
          segmentIndex += batch.length - 1;
          toolIndex += batch.length;
        case ReasoningSegment s:
          final text = reasoning[s.sectionIndex];
          widgets.add(
            Padding(
              key: ValueKey('thought:$messageId:${s.sectionIndex}'),
              padding: const EdgeInsets.only(bottom: 4),
              child: ReasoningSection(
                sections: ReasoningSectionData(
                  texts: [text],
                  streaming: s.isStreaming &&
                      _isStreamingActive &&
                      messageId == _streamingMsgId,
                  sectionIndices: [s.sectionIndex],
                ),
                messageId: messageId,
              ),
            ),
          );
      }
    }
    if (plan == null) return process;
    // Only the first visible handoff from live rows animates. A history
    // rebuild or a later scroll back to the turn starts collapsed.
    final settle = messageId == _settlingTurnId;
    if (settle) _settlingTurnId = null;
    return [
      TurnProcess(
        key: ValueKey('turn-process:$messageId'),
        settle: settle,
        plan: plan,
        children: process,
      ),
      ...answer,
    ];
  }

  /// Bubble for a normal AI message with reasoning sections and segments.
  Widget _buildAiMessageBubble({
    required TextMessage message,
    required bool isDark,
    required bool isStreaming,
    required String? activeId,
    required ChatMessage? savedMessage,
  }) {
    final reasoningSections = _reasoningContents[message.id];
    final segments = _chatSegments[message.id];
    final saved = savedMessage;
    final assistantAttachments = saved?.attachments ?? const <Attachment>[];
    final canFold = saved?.isStreaming != true && saved?.isError != true;
    final isWaitingForFirstToken = message.id == _streamingMsgId &&
        message.text.isEmpty &&
        isStreaming &&
        activeId != null &&
        !ref.read(streamingHasFirstTokenProvider(activeId));
    final hasSearchMatch = _isSearching &&
        _searchQuery.isNotEmpty &&
        _searchMatchFirstIndexByMessageId.containsKey(message.id);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // During streaming, when first token hasn't arrived
          // and we don't have reasoning content, show JumpingDots.
          // Reasoning content already shows "推理中" button.
          if (isWaitingForFirstToken &&
              (reasoningSections == null || reasoningSections.isEmpty) &&
              (segments == null || segments.isEmpty))
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: JumpingDotsProgressIndicator(
                color: Colors.grey,
                fontSize: 14,
              ),
            )
          else if (segments != null && segments.isNotEmpty)
            ..._buildSegmentWidgets(
              receipt: saved,
              messageId: message.id,
              segments: segments,
              isDark: isDark,
              isStreaming: isStreaming,
              hasSearchMatch: hasSearchMatch,
              canFold: canFold,
            )
          else if (reasoningSections != null && reasoningSections.isNotEmpty)
            ..._buildSegmentWidgets(
              receipt: saved,
              messageId: message.id,
              segments: [
                for (var i = 0; i < reasoningSections.length; i++)
                  ReasoningSegment(sectionIndex: i),
                if (message.text.isNotEmpty) TextSegment(message.text),
              ],
              isDark: isDark,
              isStreaming: isStreaming,
              hasSearchMatch: hasSearchMatch,
              canFold: canFold,
            )
          else
            _withUiReceipt(
              KeyedSubtree(
                key: _jumpMarkdownKeys
                    .putIfAbsent(message.id, () => {})
                    .putIfAbsent(0, GlobalKey.new),
                child: ChatMarkdown(
                  data: message.text,
                  streaming: isStreaming && _streamingMsgId == message.id,
                  search: hasSearchMatch
                      ? (
                          query: _searchQuery,
                          start: _searchMatchFirstIndexByMessageId[message.id]!,
                          current: _currentMatchIndex,
                        )
                      : null,
                ),
              ),
              activeId,
              message.id,
              0,
              saved,
            ),
          if (assistantAttachments.isNotEmpty)
            Padding(
              key: const ValueKey('assistant-message-attachment-area'),
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: assistantAttachments
                    .map(_buildMessageAttachmentPreview)
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }

  /// Bubble for a user message with optional attachment previews.
  Widget? _buildUserMessageBubble({
    required TextMessage message,
    required int index,
    required bool isSentByMe,
  }) {
    final chatMsg = _historyMessageById(message.id);
    final attachments = chatMsg?.attachments ?? const <Attachment>[];
    final mediaAttachments = <Attachment>[];
    final otherAttachments = <Attachment>[];
    for (final attachment in attachments) {
      if (!attachment.missingOriginal &&
          (attachment.fileType == 'image' || attachment.fileType == 'video')) {
        mediaAttachments.add(attachment);
      } else {
        otherAttachments.add(attachment);
      }
    }
    final hasAttachments = attachments.isNotEmpty;
    // Only render the text bubble when the message actually has text:
    // attachment-only messages (files/images without any text) would
    // otherwise show an empty blue bubble. Whitespace-only content is
    // treated as no text (the composer already trims before sending).
    final hasText = message.text.trim().isNotEmpty;
    // A legacy empty record has no bubble or attachment to long-press.
    if (!hasText && !hasAttachments) return null;
    final hasSearchMatch = _isSearching &&
        _searchQuery.isNotEmpty &&
        _searchMatchFirstIndexByMessageId.containsKey(message.id);
    final theme = Theme.of(context);
    final background = theme.colorScheme.surfaceContainerHigh;
    final radius = BorderRadius.circular(20);
    const inset = EdgeInsets.symmetric(horizontal: 16, vertical: 8);
    return Column(
      crossAxisAlignment:
          isSentByMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (chatMsg != null &&
            chatMsg.inlineReferences.isEmpty &&
            (chatMsg.referencedSkillIds.isNotEmpty ||
                chatMsg.referencedToolNames.isNotEmpty))
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .82,
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final id in chatMsg.referencedSkillIds)
                  _messageReferenceLabel(
                    chatMsg.referencedSkillNames[id] ?? id,
                    skill: true,
                  ),
                for (final name in chatMsg.referencedToolNames)
                  _messageReferenceLabel(name, skill: false),
              ],
            ),
          ),
        if (hasText)
          LayoutBuilder(
            builder: (context, box) => ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .82),
              child: ReadingSelectionArea(
                // Win secondary taps inside SelectionArea. Touch long
                // presses and primary mouse drags stay native.
                child: Builder(
                  builder: (context) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onSecondaryTap: () {
                      final menu = context
                          .findAncestorWidgetOfExactType<UserMessageMenu>();
                      if (menu != null)
                        menu.actions.openMenu(
                          context,
                          timestamp: menu.timestamp,
                        );
                    },
                    child: chatMsg?.inlineReferences.isNotEmpty == true
                        ? Container(
                            padding: inset,
                            decoration: BoxDecoration(
                              color: background,
                              borderRadius: radius,
                            ),
                            child: _buildInlineReferenceBubbleText(
                              message.text,
                              chatMsg!.inlineReferences,
                              messageId: message.id,
                            ),
                          )
                        : hasSearchMatch
                            ? Container(
                                padding: inset,
                                decoration: BoxDecoration(
                                  color: background,
                                  borderRadius: radius,
                                ),
                                child: _buildHighlightedText(
                                  message.text,
                                  message.id,
                                ),
                              )
                            : SimpleTextMessage(
                                message: message,
                                index: index,
                                showTime: false,
                                padding: inset,
                                borderRadius: radius,
                                sentBackgroundColor: background,
                                sentTextStyle:
                                    theme.textTheme.bodyLarge?.copyWith(
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                  ),
                ),
              ),
            ),
          ),
        if (mediaAttachments.isNotEmpty || otherAttachments.isNotEmpty)
          Padding(
            key: const ValueKey('user-message-attachment-area'),
            padding: EdgeInsetsDirectional.only(
              start: 4,
              end: 4,
              top: hasText ? 8 : 0,
              bottom: hasText ? 4 : 0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (mediaAttachments.isNotEmpty)
                  SentMediaStrip(
                    attachments: mediaAttachments,
                    heroTagFor: (attachment) {
                      final identity = attachment.hash.isNotEmpty
                          ? attachment.hash
                          : attachment.storagePath;
                      return ValueKey(
                        'chat-message-image-preview-${attachment.id}-$identity',
                      );
                    },
                    onTap: (attachment) {
                      final identity = attachment.hash.isNotEmpty
                          ? attachment.hash
                          : attachment.storagePath;
                      final heroTag = ValueKey(
                        'chat-message-image-preview-${attachment.id}-$identity',
                      );
                      _showAttachmentPreview(
                        attachment,
                        sourceImage: attachment.fileType == 'image'
                            ? ChatThumbnailLoader.peek(identity, size: 256)
                            : null,
                        sourceHeroTag: attachment.fileType == 'image'
                            ? heroTag
                            : null,
                      );
                    },
                    onMore: _showAttachmentActions,
                  ),
                for (var attachmentIndex = 0;
                    attachmentIndex < otherAttachments.length;
                    attachmentIndex++) ...[
                  if (mediaAttachments.isNotEmpty || attachmentIndex > 0)
                    const SizedBox(height: 6),
                  _buildSentUserAttachment(otherAttachments[attachmentIndex]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildSentUserAttachment(Attachment attachment) {
    if (attachment.missingOriginal) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: _buildMessageAttachmentPreview(attachment),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SentFileCard(
        attachment: attachment,
        onTap: () => _showAttachmentPreview(attachment),
        onMore: () => _showAttachmentActions(attachment),
      ),
    );
  }

  Widget _buildInlineReferenceBubbleText(
    String text,
    List<InlineMessageReference> references, {
    required String messageId,
  }) {
    final valid = references
        .where(
          (reference) =>
              reference.start >= 0 &&
              reference.end <= text.length &&
              reference.end > reference.start &&
              text.substring(reference.start, reference.end) ==
                  reference.displayText,
        )
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final matches =
        _searchMatches.where((match) => match.messageId == messageId).toList();
    final spans = <InlineSpan>[];
    void addPlainText(int start, int end) {
      var cursor = start;
      for (final match in matches) {
        if (match.matchStart < cursor || match.matchEnd > end) continue;
        if (match.matchStart > cursor)
          spans.add(TextSpan(text: text.substring(cursor, match.matchStart)));
        final current = _searchMatches.indexOf(match) == _currentMatchIndex;
        spans.add(
          TextSpan(
            text: text.substring(match.matchStart, match.matchEnd),
            style: TextStyle(
              backgroundColor: current ? Colors.orangeAccent : Colors.yellow,
              color: Colors.black87,
              fontWeight: current ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        );
        cursor = match.matchEnd;
      }
      if (cursor < end) spans.add(TextSpan(text: text.substring(cursor, end)));
    }

    var cursor = 0;
    for (final reference in valid) {
      if (reference.start < cursor) continue;
      if (reference.start > cursor) addPlainText(cursor, reference.start);
      final color = reference.skill
          ? Theme.of(context).colorScheme.primary
          : const Color(0xFF16A893);
      final matching = matches
          .where(
            (match) =>
                match.matchStart < reference.end &&
                match.matchEnd > reference.start,
          )
          .toList();
      final highlighted = matching.isNotEmpty;
      final currentMatch = matching.any(
        (match) => _searchMatches.indexOf(match) == _currentMatchIndex,
      );
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: highlighted
                  ? (currentMatch ? Colors.orangeAccent : Colors.yellow)
                  : color.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  reference.skill ? Icons.auto_awesome : Icons.build_outlined,
                  size: 14,
                  color: highlighted ? Colors.black87 : color,
                ),
                const SizedBox(width: 3),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    reference.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: highlighted ? Colors.black87 : color,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      cursor = reference.end;
    }
    if (cursor < text.length) addPlainText(cursor, text.length);
    return Text.rich(
      TextSpan(
        style: Theme.of(context)
            .textTheme
            .bodyLarge
            ?.copyWith(color: Theme.of(context).colorScheme.onSurface),
        children: spans,
      ),
    );
  }

  Widget _messageReferenceLabel(String label, {required bool skill}) {
    final cs = Theme.of(context).colorScheme;
    final color = skill ? cs.primary : const Color(0xFF16A893);
    return Chip(
      visualDensity: VisualDensity.compact,
      avatar: Icon(
        skill ? Icons.auto_awesome : Icons.build_outlined,
        size: 15,
        color: color,
      ),
      label: Text(label),
      labelStyle: TextStyle(color: color),
      backgroundColor: color.withValues(alpha: .12),
      side: BorderSide.none,
      padding: EdgeInsets.zero,
    );
  }
}
