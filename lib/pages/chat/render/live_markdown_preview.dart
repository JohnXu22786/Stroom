/// Bounded raw-source fallback used by active Markdown segments in chat and search. Search highlighting uses the full renderer only within the
/// same update/size budget as incremental Markdown streaming.
class LiveMarkdownPreview {
  static const int _maxFragments = 32;
  static const int _maxUpdates = 64;
  static const int maxLength = 16 * 1024;
  static const int previewHalfLength = maxLength ~/ 2;
  static const String _omissionMarker = '\n…\n';

  final List<String> fragments = [];
  int length = 0;
  int updates = 0;
  int? lastSequence;
  String? _beginning;
  String? _tail;

  LiveMarkdownPreview(
    String initialText, {
    int initialUpdates = 0,
    this.lastSequence,
  }) : updates = initialUpdates {
    _append(initialText, countUpdate: false);
  }

  factory LiveMarkdownPreview.fromExcerpt(
    String beginning,
    String tail, {
    required int sourceLength,
    int initialUpdates = 0,
    int? lastSequence,
  }) {
    return LiveMarkdownPreview(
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

  // The new Markdown engine caches settled blocks between appends.
  // Use the update-count fallback only for a single growing paragraph.
  bool get exceedsBudget =>
      length > maxLength ||
      (updates > _maxUpdates && !fragments.any((s) => s.contains('\n')));

  Iterable<String> get displayFragments {
    final beginning = _beginning;
    final tail = _tail;
    if (beginning == null || tail == null) return fragments;
    return [beginning, _omissionMarker, tail];
  }

  /// Only complete line starts in the current excerpt are safe for engine
  /// hints. Neither the omission marker nor the cut edges are source text.
  String get streamingFenceTail {
    final tail = _tail;
    if (tail == null) return fragments.join();
    final newline = tail.indexOf('\n');
    return newline < 0 ? '' : tail.substring(newline + 1);
  }

  /// Freeze the full version only if a reader starts selecting an excerpt.
  /// The visual separator has no corresponding characters in the source.
  String Function(int, int)? selectionSource(String Function() read) {
    final first = _beginning?.length;
    final last = _tail?.length;
    if (first == null || last == null) return null;
    final split = first + _omissionMarker.length;
    final size = length;
    String? snapshot;
    return (start, end) {
      final source = snapshot ??= read();
      final limit = size.clamp(0, source.length);
      if (start >= first && end <= split) return '';
      final begin =
          start < first ? start : limit - last + (start - split).clamp(0, last);
      final stop =
          end > split ? limit - last + end - split : end.clamp(0, first);
      return source.substring(begin.clamp(0, limit), stop.clamp(0, limit));
    };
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
    if (_beginning == null && length > maxLength) {
      var remaining = previewHalfLength;
      final beginning = StringBuffer();
      for (final fragment in fragments) {
        if (remaining == 0) break;
        final take = fragment.length < remaining ? fragment.length : remaining;
        final prefix = _prefixCharacters(fragment, take);
        beginning.write(prefix);
        if (prefix.length < take) break;
        remaining -= prefix.length;
      }
      _beginning = beginning.toString();
      _tail = text.length >= previewHalfLength
          ? _lastCharactersFromNewFragment(text, previewHalfLength)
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
    _tail = _lastCharactersAfterAppend(tail, text, previewHalfLength);
  }

  String _tailFromFragments(String text) {
    var remaining = previewHalfLength - text.length;
    final suffixes = <String>[];
    for (var index = fragments.length - 2;
        index >= 0 && remaining > 0;
        index--) {
      final fragment = fragments[index];
      final take = fragment.length < remaining ? fragment.length : remaining;
      final suffix = _lastCharacters(fragment, take);
      suffixes.add(suffix);
      if (suffix.length < take) break;
      remaining -= suffix.length;
    }
    return _lastCharacters(
      '${suffixes.reversed.join()}$text',
      previewHalfLength,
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
