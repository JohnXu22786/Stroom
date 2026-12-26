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
    final searchableTextNodes = searchableMarkdownTextNodes(text);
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

/// Bounded raw-source fallback used by active Markdown segments while search
/// is enabled. Search highlighting uses the full renderer only within the
/// same update/size budget as incremental Markdown streaming.
class _LiveMarkdownSearchPreview {
  static const int _maxFragments = 32;
  static const int _maxUpdates = 64;
  static const int _maxLength = 16 * 1024;
  static const int _previewHalfLength = _maxLength ~/ 2;
  static const String _omissionMarker = '\n… earlier output omitted …\n';

  final List<String> fragments = [];
  int length = 0;
  int updates = 0;
  int? lastSequence;
  String? _beginning;
  String? _tail;

  _LiveMarkdownSearchPreview(
    String initialText, {
    int initialUpdates = 0,
    this.lastSequence,
  }) : updates = initialUpdates {
    _append(initialText, countUpdate: false);
  }

  factory _LiveMarkdownSearchPreview.fromExcerpt(
    String beginning,
    String tail, {
    required int sourceLength,
    int initialUpdates = 0,
    int? lastSequence,
  }) {
    return _LiveMarkdownSearchPreview(
      '',
      initialUpdates: initialUpdates,
      lastSequence: lastSequence,
    )..recoverWithExcerpt(
        beginning,
        tail,
        sourceLength: sourceLength,
        updateCount: initialUpdates,
        sequence: lastSequence,
      );
  }

  bool get exceedsBudget => length > _maxLength || updates > _maxUpdates;

  Iterable<String> get displayFragments {
    final beginning = _beginning;
    final tail = _tail;
    if (beginning == null || tail == null) return fragments;
    return [beginning, _omissionMarker, tail];
  }

  void append(String text, {int? sequence}) {
    _append(text, countUpdate: true);
    lastSequence = sequence ?? lastSequence;
  }

  void recoverWithExcerpt(
    String beginning,
    String tail, {
    required int sourceLength,
    required int updateCount,
    required int? sequence,
  }) {
    fragments.clear();
    _beginning = beginning;
    _tail = tail;
    length = sourceLength;
    updates = updateCount;
    lastSequence = sequence;
  }

  void _append(String text, {required bool countUpdate}) {
    if (text.isEmpty) return;
    final beginning = _beginning;
    final tail = _tail;
    if (beginning != null && tail != null) {
      _appendToTail(text);
    } else {
      fragments.add(text);
    }
    length += text.length;
    if (countUpdate) updates++;
    if (_beginning == null && length > _maxLength) {
      var remaining = _previewHalfLength;
      final beginning = StringBuffer();
      for (final fragment in fragments) {
        if (remaining == 0) break;
        final take = fragment.length < remaining ? fragment.length : remaining;
        final prefix = _prefixCharacters(fragment, take);
        beginning.write(prefix);
        remaining -= prefix.length;
      }
      _beginning = beginning.toString();
      _tail = text.length >= _previewHalfLength
          ? _lastCharactersFromNewFragment(text, _previewHalfLength)
          : _tailFromFragments(text);
      fragments.clear();
      return;
    }
    while (fragments.length > _maxFragments) {
      var mergeIndex = 0;
      var shortestPairLength = fragments[0].length + fragments[1].length;
      for (var i = 1; i < fragments.length - 1; i++) {
        final pairLength = fragments[i].length + fragments[i + 1].length;
        if (pairLength < shortestPairLength) {
          mergeIndex = i;
          shortestPairLength = pairLength;
        }
      }
      fragments[mergeIndex] += fragments.removeAt(mergeIndex + 1);
    }
  }

  void _appendToTail(String text) {
    final tail = _tail!;
    _tail = _lastCharactersAfterAppend(tail, text, _previewHalfLength);
  }

  String _tailFromFragments(String text) {
    var remaining = _previewHalfLength - text.length;
    final suffixes = <String>[];
    for (var index = fragments.length - 2;
        index >= 0 && remaining > 0;
        index--) {
      final fragment = fragments[index];
      final take = fragment.length < remaining ? fragment.length : remaining;
      final suffix = _lastCharacters(fragment, take);
      suffixes.add(suffix);
      remaining -= suffix.length;
    }
    return _lastCharacters(
      '${suffixes.reversed.join()}$text',
      _previewHalfLength,
    );
  }

  String _lastCharactersFromNewFragment(String text, int count) {
    if (text.length == count &&
        text.codeUnitAt(0) >= 0xdc00 &&
        text.codeUnitAt(0) <= 0xdfff &&
        fragments.length > 1) {
      final previous = fragments[fragments.length - 2];
      if (previous.isNotEmpty &&
          previous.codeUnitAt(previous.length - 1) >= 0xd800 &&
          previous.codeUnitAt(previous.length - 1) <= 0xdbff) {
        return '${previous.substring(previous.length - 1)}$text';
      }
    }
    return _lastCharacters(text, count);
  }

  static String _prefixCharacters(String text, int count) {
    var end = count < text.length ? count : text.length;
    if (end > 0 && end < text.length) {
      final before = text.codeUnitAt(end - 1);
      final after = text.codeUnitAt(end);
      if (before >= 0xd800 &&
          before <= 0xdbff &&
          after >= 0xdc00 &&
          after <= 0xdfff) {
        end--;
      }
    }
    return text.substring(0, end);
  }

  static String _lastCharacters(String text, int count) {
    if (text.length <= count) return text;
    var start = text.length - count;
    if (start > 0) {
      final before = text.codeUnitAt(start - 1);
      final atStart = text.codeUnitAt(start);
      if (before >= 0xd800 &&
          before <= 0xdbff &&
          atStart >= 0xdc00 &&
          atStart <= 0xdfff) {
        start++;
      }
    }
    return text.substring(start);
  }

  static String _lastCharactersAfterAppend(
    String previousTail,
    String text,
    int count,
  ) {
    if (text.length < count) {
      return _lastCharacters('$previousTail$text', count);
    }
    if (text.length == count &&
        text.codeUnitAt(0) >= 0xdc00 &&
        text.codeUnitAt(0) <= 0xdfff &&
        previousTail.isNotEmpty &&
        previousTail.codeUnitAt(previousTail.length - 1) >= 0xd800 &&
        previousTail.codeUnitAt(previousTail.length - 1) <= 0xdbff) {
      return '${previousTail.substring(previousTail.length - 1)}$text';
    }
    return _lastCharacters(text, count);
  }
}

extension _ChatPageBubblesExt on _ChatPageState {
  /// Error bubble for failed AI messages with status code, response body
  /// and original error text.
  Widget _buildErrorMessageBubble({
    required BuildContext context,
    required TextMessage message,
    required ChatMessage? chatMsg,
    required bool isDark,
  }) {
    // Extract error details from rawResponse
    final resp = chatMsg?.rawResponse ?? {};
    final statusCode = resp['statusCode'];
    final responseBodyData = resp['data'];
    final responseError = resp['error'];
    final originalErrorText = message.text.replaceAll('错误: ', '');

    // Build the list of error info widgets
    final errorWidgets = <Widget>[];

    // Status Code (new — shown first)
    if (statusCode != null) {
      errorWidgets.add(
        SelectableText(
          'Status Code: $statusCode',
          style: TextStyle(
            color: isDark ? Colors.red[200] : Colors.red[800],
            fontSize: 13,
          ),
        ),
      );
    }

    // Response Body error (new — shown second)
    if (responseBodyData != null || responseError != null) {
      final bodyText = responseBodyData != null
          ? formatErrorValueForDisplay(responseBodyData)
          : formatErrorValueForDisplay(responseError);
      errorWidgets.add(
        SelectableText(
          bodyText,
          style: TextStyle(
            color: isDark ? Colors.red[200] : Colors.red[800],
            fontSize: 13,
          ),
        ),
      );
    }

    // Blank line before original error
    if (errorWidgets.isNotEmpty && originalErrorText.isNotEmpty) {
      errorWidgets.add(const SizedBox(height: 8));
    }

    // Original error (DIO Exception etc.)
    if (originalErrorText.isNotEmpty) {
      errorWidgets.add(
        SelectableText(
          originalErrorText,
          style: TextStyle(
            color: isDark ? Colors.red[200] : Colors.red[800],
            fontSize: 13,
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 2),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: (isDark ? Colors.red[900] : Colors.red[50])!.withValues(
          alpha: 0.7,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.info_outline,
                size: 14,
                color: isDark ? Colors.red[300] : Colors.red[700],
              ),
              const SizedBox(width: 4),
              Flexible(
                child: ConstrainedText(
                  AppLocalizations.of(context)!.chatSendFailed,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark ? Colors.red[300] : Colors.red[700],
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...errorWidgets,
          if (chatMsg != null &&
              (chatMsg.rawRequest != null || chatMsg.rawResponse != null))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton.icon(
                icon: Icon(
                  Icons.preview,
                  size: 14,
                  color: isDark ? Colors.red[300] : Colors.red[700],
                ),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.chatViewErrorDetails,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.red[300] : Colors.red[700],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () => _showErrorDetailDialog(context, message.id),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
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
  List<Widget> _buildSegmentWidgets({
    required String messageId,
    required List<MessageSegment> segments,
    required bool isDark,
    required bool isStreaming,
    required bool hasSearchMatch,
    bool canFold = false,
  }) {
    // Merge consecutive TextSegments to avoid visual breaks
    // between arbitrary streaming chunk boundaries (e.g.
    // throttle intervals). Each text block renders in a
    // single MarkdownWidget for continuity.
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
        .where((seg) =>
            seg is! ReasoningSegment ||
            (seg.sectionIndex < reasoning.length &&
                // The live marker is a space until the manager supplies
                // a snapshot. Blank settled thoughts do not count as steps.
                (seg.isStreaming
                    ? reasoning[seg.sectionIndex].isNotEmpty
                    : reasoning[seg.sectionIndex].trim().isNotEmpty)))
        .toList();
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
          if (s.liveMarkdownAppend != null) {
            final seed = s.liveMarkdownSeed ?? '';
            final append = s.liveMarkdownAppend!;
            final streamingFenceInfoCache =
                _streamingFenceInfoCaches.putIfAbsent(
              '$messageId:${s.chunkIndex}',
              StreamingFenceInfoCache.new,
            );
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
                          _LiveMarkdownSearchPreview._maxLength &&
                      searchSourceConvId != null &&
                      s.chunkIndex != null) {
                    if (legacySnapshot != null && s.chunkIndex == 0) {
                      final previewHalfLength =
                          _LiveMarkdownSearchPreview._previewHalfLength;
                      return _LiveMarkdownSearchPreview.fromExcerpt(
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
                          _LiveMarkdownSearchPreview._maxLength,
                        );
                    if (excerpt != null && excerpt.length == 2) {
                      return _LiveMarkdownSearchPreview.fromExcerpt(
                        excerpt[0],
                        excerpt[1],
                        sourceLength: searchSourceLength,
                        initialUpdates: initialUpdates,
                        lastSequence: s.liveMarkdownSequence,
                      );
                    }
                  }
                  return _LiveMarkdownSearchPreview(
                    materializeMarkdownChunk(),
                    initialUpdates: initialUpdates,
                    lastSequence: s.liveMarkdownSequence,
                  );
                },
              );
              if (searchPreview.exceedsBudget) {
                widgets.add(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: SelectableText.rich(
                      TextSpan(
                        children: [
                          for (final fragment in searchPreview.displayFragments)
                            TextSpan(text: fragment),
                        ],
                      ),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                );
              } else {
                final fullText = materializeMarkdownChunk();
                widgets.add(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: MarkdownWidget(
                      data: fullText,
                      selectable: true,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      config: buildMessageMarkdownConfig(
                        isDark: isDark,
                        conversationIsStreaming: isStreaming,
                        streamingMsgId: _streamingMsgId,
                        messageId: messageId,
                        streamingText: fullText,
                        streamingFenceInfoCache: streamingFenceInfoCache,
                      ),
                      markdownGenerator: buildSearchMarkdownGenerator(
                        query: _searchQuery,
                        messageFirstMatchIndex: messageFirstMatchIndex,
                        occurrenceOffset: occurrenceOffset,
                        currentMatchIndex: _currentMatchIndex,
                      ),
                    ),
                  ),
                );
              }
            } else {
              widgets.add(
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: MarkdownWidget(
                    key: ValueKey(
                      'streaming-markdown:$messageId:${s.chunkIndex}',
                    ),
                    data: seed,
                    selectable: true,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    incremental: true,
                    incrementalKey:
                        '$messageId:${s.chunkIndex}:$isDark:$legacyRenderGeneration',
                    incrementalAppend: append,
                    incrementalSequence: s.liveMarkdownSequence,
                    incrementalInitialUpdateCount: _liveMarkdownAppendCounts[
                            '$messageId:${s.chunkIndex}'] ??
                        0,
                    fullTextOnInvalidation: materializeMarkdownChunk,
                    activeConfigBuilderKey: (isDark, isStreaming),
                    activeConfigBuilder: (activeText) =>
                        buildMessageMarkdownConfig(
                      isDark: isDark,
                      conversationIsStreaming: isStreaming,
                      streamingMsgId: _streamingMsgId,
                      messageId: messageId,
                      streamingText: activeText,
                      streamingFenceInfoCache: streamingFenceInfoCache,
                    ),
                    config: buildMessageMarkdownConfig(
                      isDark: isDark,
                      conversationIsStreaming: isStreaming,
                      streamingMsgId: _streamingMsgId,
                      messageId: messageId,
                      streamingText: seed,
                      streamingFenceInfoCache: streamingFenceInfoCache,
                    ),
                    markdownGenerator: markdownGenerator,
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
            widgets.add(
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: SelectableText.rich(
                  TextSpan(
                    children: s.liveTextFragments!
                        .map((fragment) => TextSpan(text: fragment))
                        .toList(growable: false),
                  ),
                  style: Theme.of(context).textTheme.bodyMedium,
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
          final streamingFenceInfoCache = isStreaming &&
                  messageId == _streamingMsgId &&
                  s.chunkIndex != null
              ? _streamingFenceInfoCaches.putIfAbsent(
                  '$messageId:${s.chunkIndex}',
                  StreamingFenceInfoCache.new,
                )
              : null;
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
                  activeSearchChunkLength <=
                      _LiveMarkdownSearchPreview._maxLength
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
                              _LiveMarkdownSearchPreview._maxLength &&
                          activeSearchConvId != null &&
                          activeSearchChunkIndex != null) {
                        final excerpt = ref
                            .read(chatStreamManagerProvider)
                            .publishedTextChunkExcerptFor(
                              activeSearchConvId,
                              activeSearchChunkIndex,
                              _LiveMarkdownSearchPreview._maxLength,
                            );
                        if (excerpt != null && excerpt.length == 2) {
                          return _LiveMarkdownSearchPreview.fromExcerpt(
                            excerpt[0],
                            excerpt[1],
                            sourceLength: activeSearchChunkLength,
                            initialUpdates: initialUpdates,
                            lastSequence: sequence,
                          );
                        }
                      }
                      return _LiveMarkdownSearchPreview(
                        activeMarkdownText,
                        initialUpdates: initialUpdates,
                        lastSequence: sequence,
                      );
                    },
                  )
              : null;
          final useRawActiveSearchPreview =
              activeSearchPreview?.exceedsBudget ?? false;
          final messageMarkdownConfig = buildMessageMarkdownConfig(
            isDark: isDark,
            conversationIsStreaming: isStreaming,
            streamingMsgId: _streamingMsgId,
            messageId: messageId,
            streamingText: activeMarkdownText,
            streamingFenceInfoCache: streamingFenceInfoCache,
          );
          if (cached != null &&
              identical(cached.text, s.text) &&
              cached.isDark == isDark &&
              cached.isStreaming == isStreaming) {
            widgets.add(cached.widget);
          } else {
            final textWidget = Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: useRawActiveSearchPreview
                  ? SelectableText.rich(
                      TextSpan(
                        children: [
                          for (final fragment
                              in activeSearchPreview!.displayFragments)
                            TextSpan(text: fragment),
                        ],
                      ),
                      style: Theme.of(context).textTheme.bodyMedium,
                    )
                  : hasSearchMatch
                      ? MarkdownWidget(
                          data: activeMarkdownText,
                          selectable: true,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          config: messageMarkdownConfig,
                          markdownGenerator: buildSearchMarkdownGenerator(
                            query: _searchQuery,
                            messageFirstMatchIndex: messageFirstMatchIndex,
                            occurrenceOffset: occurrenceOffset,
                            currentMatchIndex: _currentMatchIndex,
                          ),
                        )
                      : MarkdownWidget(
                          key: isActiveStreamingMarkdown
                              ? ValueKey(
                                  'streaming-markdown:$messageId:${s.chunkIndex}',
                                )
                              : null,
                          data: s.text,
                          selectable: true,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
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
                          activeConfigBuilderKey: isActiveStreamingMarkdown
                              ? (isDark, isStreaming)
                              : null,
                          activeConfigBuilder: isActiveStreamingMarkdown
                              ? (activeText) => buildMessageMarkdownConfig(
                                    isDark: isDark,
                                    conversationIsStreaming: isStreaming,
                                    streamingMsgId: _streamingMsgId,
                                    messageId: messageId,
                                    streamingText: activeText,
                                    streamingFenceInfoCache:
                                        streamingFenceInfoCache,
                                  )
                              : null,
                          // Per-segment streaming config: each segment
                          // is parsed by its OWN MarkdownWidget, so the
                          // fence-completion check must run against that
                          // segment's text.
                          config: messageMarkdownConfig,
                          markdownGenerator: markdownGenerator,
                        ),
            );
            widgets.add(textWidget);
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
                s.text,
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
              batch.asMap().keys.any((i) =>
                  storage?.readState(context, identifier: toolKey(i)) == true);
          if (batch.length >= 3 && !reading) {
            widgets.add(ToolGroup(
                key: ProcessKey('batch:$messageId:$toolIndex'), tools: batch));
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
          children: process),
      ...answer,
    ];
  }

  /// Bubble for a normal AI message with reasoning sections and segments.
  Widget _buildAiMessageBubble({
    required TextMessage message,
    required bool isDark,
    required bool isStreaming,
    required String? activeId,
  }) {
    final reasoningSections = _reasoningContents[message.id];
    final segments = _chatSegments[message.id];
    final saved = _history.where((item) => item.id == message.id).firstOrNull;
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

    // Per-message markdown config: only the message that is currently
    // being generated uses the streaming config (mermaid blocks show the
    // "正在生成..." placeholder). All other messages — including old
    // messages while a NEW message streams — keep their regular config,
    // so already-rendered mermaid diagrams are neither hidden behind the
    // loading placeholder nor re-rendered.
    //
    // While streaming, each text segment gets its OWN config carrying the
    // segment's raw text as streamingText, so mermaid blocks whose fence
    // has already closed render immediately; only the still-open trailing
    // block keeps the loading placeholder (see isStreamingMermaidTail).
    // The fallback MarkdownWidgets below (messages without segments) pass
    // the message text as streamingText for the same fence-completion
    // check, so a closed block in a streaming message is never treated as
    // still being generated.
    final streamingFenceInfoCache = isStreaming && _streamingMsgId == message.id
        ? _streamingFenceInfoCaches.putIfAbsent(
            '${message.id}:fallback',
            StreamingFenceInfoCache.new,
          )
        : null;
    final markdownConfig = buildMessageMarkdownConfig(
      isDark: isDark,
      conversationIsStreaming: isStreaming,
      streamingMsgId: _streamingMsgId,
      messageId: message.id,
      streamingText: message.text,
      streamingFenceInfoCache: streamingFenceInfoCache,
    );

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
              messageId: message.id,
              segments: segments,
              isDark: isDark,
              isStreaming: isStreaming,
              hasSearchMatch: hasSearchMatch,
              canFold: canFold,
            )
          else if (reasoningSections != null && reasoningSections.isNotEmpty)
            ..._buildSegmentWidgets(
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
          else if (hasSearchMatch)
            MarkdownWidget(
              data: message.text,
              selectable: true,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              config: markdownConfig,
              markdownGenerator: buildSearchMarkdownGenerator(
                query: _searchQuery,
                messageFirstMatchIndex:
                    _searchMatchFirstIndexByMessageId[message.id]!,
                occurrenceOffset: 0,
                currentMatchIndex: _currentMatchIndex,
              ),
            )
          else
            MarkdownWidget(
              data: message.text,
              selectable: true,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              config: markdownConfig,
              markdownGenerator: markdownGenerator,
            ),
          if (assistantAttachments.isNotEmpty)
            Padding(
              key: const ValueKey('assistant-message-attachment-area'),
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: SizedBox(
                height: 120,
                child: ListView.builder(
                  shrinkWrap: true,
                  scrollDirection: Axis.horizontal,
                  itemCount: assistantAttachments.length,
                  itemBuilder: (context, index) =>
                      _buildMessageAttachmentPreview(
                    assistantAttachments[index],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Bubble for a user message with optional attachment previews.
  Widget _buildUserMessageBubble({
    required TextMessage message,
    required int index,
    required bool isSentByMe,
  }) {
    final chatMsg = _history.where((m) => m.id == message.id).firstOrNull;
    final hasAttachments = chatMsg?.attachments.isNotEmpty == true;
    // Only render the text bubble when the message actually has text:
    // attachment-only messages (files/images without any text) would
    // otherwise show an empty blue bubble. Whitespace-only content is
    // treated as no text (the composer already trims before sending).
    final hasText = message.text.trim().isNotEmpty;
    // A legacy empty record has no bubble or attachment to long-press.
    if (!hasText && !hasAttachments) {
      return Builder(
          builder: (context) => IconButton(
                icon: const Icon(Icons.more_horiz),
                tooltip: AppLocalizations.of(context)!.assistantMoreActions,
                onPressed: () => MenuController.maybeOf(context)?.open(),
              ));
    }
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
        if (hasAttachments)
          Padding(
            key: const ValueKey('user-message-attachment-area'),
            padding: EdgeInsets.only(
              left: 4,
              right: 4,
              bottom: hasText ? 8 : 4,
            ),
            child: SizedBox(
              height: 120,
              child: ListView.builder(
                // 不用 reverse（原实现为让横条贴住气泡右缘而 reverse，
                // 但会把可见顺序镜像成待发/API 发送顺序的反向——模型按
                // 请求顺序读文件，记录里却倒着显示）。shrinkWrap 让横条
                // 收缩到内容宽度，靠外层 Column 的 end 对齐贴住右缘；
                // 顺序即附件列表顺序（第一个文件最左，与待发条一致）。
                // 溢出时视口默认停靠 offset 0 → 第一个文件可见，且懒
                // 列表回收重建后同样回到首项（无状态可丢）。
                shrinkWrap: true,
                scrollDirection: Axis.horizontal,
                itemCount: chatMsg!.attachments.length,
                itemBuilder: (ctx, i) {
                  final att = chatMsg.attachments[i];
                  return _buildMessageAttachmentPreview(att);
                },
              ),
            ),
          ),
        if (hasText)
          LayoutBuilder(
              builder: (context, box) => ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * .82),
                    child: hasSearchMatch
                        ? Container(
                            padding: inset,
                            decoration: BoxDecoration(
                                color: background, borderRadius: radius),
                            child:
                                _buildHighlightedText(message.text, message.id))
                        : SimpleTextMessage(
                            message: message,
                            index: index,
                            showTime: false,
                            padding: inset,
                            borderRadius: radius,
                            sentBackgroundColor: background,
                            sentTextStyle: theme.textTheme.bodyLarge
                                ?.copyWith(color: theme.colorScheme.onSurface)),
                  )),
      ],
    );
  }
}
