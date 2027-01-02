import 'package:flutter_riverpod/legacy.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/models/tool_call.dart';

/// Segments that make up an AI message, rendered in order.
/// Each segment is either text content, a tool call card,
/// or a reasoning section marker.
sealed class MessageSegment {}

class TextSegment extends MessageSegment {
  final String text;

  /// Index of this text section in the live stream, when available.
  /// Completed sections keep this identity across live segment rebuilds.
  final int? chunkIndex;

  /// Immutable deltas used for live plain-text rendering. Keeping the pieces
  /// separate avoids joining and reparsing the entire growing section.
  final List<String>? liveTextFragments;

  /// Latest Markdown append for the active renderer session. The session
  /// retains only its active block and sealed widgets, not an accumulated
  /// copy of the full section.
  final String? liveMarkdownAppend;
  final int? liveMarkdownSequence;

  /// Existing full text supplied once when a stream switches from a snapshot
  /// or plain-text view into incremental Markdown rendering.
  final String? liveMarkdownSeed;

  // Markdown deltas replace their predecessor in the renderer. Keep just
  // this bit for footer actions, even when a later delta is whitespace.
  final bool hadMarkdownText;
  static final _nonBlank = RegExp(r'\S');
  bool get hasVisibleText =>
      hadMarkdownText ||
      _nonBlank.hasMatch(text) ||
      _nonBlank.hasMatch(liveMarkdownAppend ?? '') ||
      (liveTextFragments?.any(_nonBlank.hasMatch) ?? false);

  TextSegment(this.text,
      {this.hadMarkdownText = false,
      this.chunkIndex,
      this.liveTextFragments,
      this.liveMarkdownAppend,
      this.liveMarkdownSequence,
      this.liveMarkdownSeed});
}

class ErrorSegment extends MessageSegment {
  final String message;
  ErrorSegment(this.message);
}

class ToolCallSegment extends MessageSegment {
  final ToolCallData data;
  ToolCallSegment(this.data);
}

/// A reasoning section segment that displays a "思考完成/思考中" button
/// inline in the message flow. Each instance corresponds to one reasoning
/// section at the position where it occurred in the event stream.
///
/// [sectionIndex] refers to the index in the message's reasoning sections
/// list (_reasoningContents[messageId]). The actual reasoning text is stored
/// in that map and updated live during streaming. This segment acts as a
/// positional marker for rendering the reasoning button at the correct
/// place relative to text and tool call segments.
class ReasoningSegment extends MessageSegment {
  final int sectionIndex;
  final bool isStreaming;

  ReasoningSegment({
    required this.sectionIndex,
    this.isStreaming = false,
  });
}

/// Metadata for a search match within a message.
class SearchMatch {
  final String messageId;
  final int matchStart;
  final int matchEnd;

  SearchMatch(this.messageId, this.matchStart, this.matchEnd);
}

/// Finds case-insensitive matches in [text] and returns source UTF-16 ranges.
List<(int, int)> caseInsensitiveMatchOffsets(String text, String query) =>
    _caseInsensitiveMatchOffsets(text, query, _normalizeSearchText);

String _normalizeSearchText(String value) =>
    value.toLowerCase().replaceAll('\u03C2', '\u03C3');

/// Allows tests to model lowercase mappings that expand a Unicode character.
List<(int, int)> caseInsensitiveMatchOffsetsForTesting(
  String text,
  String query, {
  required String Function(String) lowercase,
}) =>
    _caseInsensitiveMatchOffsets(text, query, lowercase);

/// Maps offsets from lowercased text back to the original [text].
List<(int, int)> _caseInsensitiveMatchOffsets(
  String text,
  String query,
  String Function(String) lowercase,
) {
  if (query.isEmpty) return [];

  final lowerText = lowercase(text);
  final lowerQuery = lowercase(query);
  final boundaries = <(int, int)>[(0, 0)];
  var sourceOffset = 0;
  var lowerOffset = 0;
  for (final rune in text.runes) {
    final sourceCharacter = String.fromCharCode(rune);
    sourceOffset += sourceCharacter.length;
    lowerOffset += lowercase(sourceCharacter).length;
    boundaries.add((lowerOffset, sourceOffset));
  }

  int sourceStart(int offset) {
    var low = 0;
    var high = boundaries.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (boundaries[middle].$1 <= offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return boundaries[low - 1].$2;
  }

  int sourceEnd(int offset) {
    var low = 0;
    var high = boundaries.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (boundaries[middle].$1 < offset) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low < boundaries.length ? boundaries[low].$2 : text.length;
  }

  final matches = <(int, int)>[];
  var searchOffset = 0;
  while (true) {
    final index = lowerText.indexOf(lowerQuery, searchOffset);
    if (index == -1) break;
    matches.add((sourceStart(index), sourceEnd(index + lowerQuery.length)));
    searchOffset = index + lowerQuery.length;
  }
  return matches;
}

/// Search mode: within current conversation or across all conversations.
enum SearchMode { current, global }

/// Merges consecutive [TextSegment] entries in a [MessageSegment] list into
/// a single [TextSegment] with concatenated text.
///
/// This avoids visual breaks between arbitrary streaming chunk boundaries
/// when rendering segments. For example, during streaming, text chunks like
/// ["你好", "世界", "!"] that were split by throttle timing are merged into
/// a single ["你好世界!"] text block, so they render in one MarkdownWidget.
///
/// Segments of different types (e.g. [ToolCallSegment]) act as natural
/// boundaries and are never merged with adjacent [TextSegment]s.
List<MessageSegment> mergeConsecutiveTextSegments(
    List<MessageSegment> segments) {
  if (segments.isEmpty) return [];
  final merged = <MessageSegment>[];
  for (final seg in segments) {
    if (seg is TextSegment &&
        seg.liveMarkdownAppend == null &&
        seg.liveTextFragments == null &&
        merged.isNotEmpty &&
        merged.last is TextSegment &&
        (merged.last as TextSegment).liveMarkdownAppend == null &&
        (merged.last as TextSegment).liveTextFragments == null) {
      final last = merged.last as TextSegment;
      merged[merged.length - 1] = TextSegment(
        last.text + seg.text,
        chunkIndex: last.chunkIndex,
      );
    } else {
      merged.add(seg);
    }
  }
  return merged;
}

/// Builds an interleaved list of [MessageSegment]s representing an Agent
/// chain. Each round i consists of:
///   Reasoning[i] → Text[i] → ToolCall[i]
///
/// Empty reasoning sections are skipped but their corresponding text chunks
/// and tool calls are still emitted at the right position.
///
/// [reasoningSections] — may contain empty strings (filtered out).
/// [textChunks] — per-round text; chunks[i] is text before toolCalls[i].
/// [toolCalls] — tool call data for each round.
/// [isLastReasoningStreaming] — marks the last ReasoningSegment as streaming.
List<MessageSegment> buildAgentChainSegments({
  required List<String> reasoningSections,
  required List<String> textChunks,
  required List<ToolCallData> toolCalls,
  bool isLastReasoningStreaming = false,
  List<int>? toolCallRoundStarts,
}) {
  final offset = toolCalls.receiptCount;
  if (offset > 0) {
    return [
      ...toolCalls.take(offset).map(ToolCallSegment.new),
      ...buildAgentChainSegments(
        reasoningSections: reasoningSections,
        textChunks: textChunks,
        toolCalls: toolCalls.sublist(offset),
        isLastReasoningStreaming: isLastReasoningStreaming,
        toolCallRoundStarts: toolCalls.requestRoundStarts(toolCallRoundStarts),
      ),
    ];
  }
  // When round boundaries are known (from live streaming), use the
  // round-based algorithm that correctly groups consecutive tool calls.
  // When not known (historical data), fall back to the legacy 1:1 pairing.
  if (toolCallRoundStarts != null &&
      hasValidToolCallRoundStarts(toolCalls.length, toolCallRoundStarts)) {
    return _buildWithRounds(
      reasoningSections,
      textChunks,
      toolCalls,
      isLastReasoningStreaming,
      toolCallRoundStarts,
    );
  }
  return _buildLegacy(
    reasoningSections,
    textChunks,
    toolCalls,
    isLastReasoningStreaming,
  );
}

bool hasValidToolCallRoundStarts(int toolCount, List<int> roundStarts) {
  if (roundStarts.isEmpty) return false;
  if (toolCount == 0 || roundStarts.first != 0) return false;
  for (var i = 0; i < roundStarts.length; i++) {
    final start = roundStarts[i];
    if (start < 0 || start >= toolCount) return false;
    if (i > 0 && start <= roundStarts[i - 1]) return false;
  }
  return true;
}

/// Round-based interleaving for live streaming data.
///
/// Uses [roundStarts] — indices into [toolCalls] where each assistant
/// "step" begins — to group consecutive tool calls that belong to the
/// same round (e.g. multiple tools called simultaneously).
/// Index of the last non-empty reasoning section. Differs from
/// `sections.length - 1` when a placeholder empty string was appended
/// for the next round (see _buildWithRounds / _buildLegacy).
int _lastNonEmptyIndex(List<String> sections) {
  for (int j = sections.length - 1; j >= 0; j--) {
    if (sections[j].isNotEmpty) return j;
  }
  return -1;
}

List<MessageSegment> _buildWithRounds(
  List<String> reasoningSections,
  List<String> textChunks,
  List<ToolCallData> toolCalls,
  bool isLastReasoningStreaming,
  List<int> roundStarts,
) {
  final segments = <MessageSegment>[];
  final numRounds = roundStarts.length;

  for (int i = 0; i < numRounds; i++) {
    // Reasoning for this round
    if (i < reasoningSections.length && reasoningSections[i].isNotEmpty) {
      segments.add(ReasoningSegment(
        sectionIndex: i,
        isStreaming: isLastReasoningStreaming &&
            i == _lastNonEmptyIndex(reasoningSections),
      ));
    }

    // Text before this round's tool calls
    if (i < textChunks.length && textChunks[i].isNotEmpty) {
      segments.add(TextSegment(textChunks[i], chunkIndex: i));
    }

    // All tool calls in this round (grouped together)
    final start = roundStarts[i];
    final end = i + 1 < numRounds ? roundStarts[i + 1] : toolCalls.length;
    for (int j = start; j < end && j < toolCalls.length; j++) {
      segments.add(ToolCallSegment(toolCalls[j]));
    }
  }

  // Remaining reasoning and text after all tool rounds
  for (int i = numRounds;
      i < reasoningSections.length || i < textChunks.length;
      i++) {
    if (i < reasoningSections.length && reasoningSections[i].isNotEmpty) {
      segments.add(ReasoningSegment(
        sectionIndex: i,
        isStreaming: isLastReasoningStreaming &&
            i == _lastNonEmptyIndex(reasoningSections),
      ));
    }
    if (i < textChunks.length && textChunks[i].isNotEmpty) {
      segments.add(TextSegment(textChunks[i], chunkIndex: i));
    }
  }

  return segments;
}

/// Legacy 1:1 interleaving for historical data (no round boundary info).
///
/// Each tool call is placed at the same round index as its corresponding
/// reasoning section and text chunk. When multiple tool calls exist per
/// round, they may appear in the wrong visual position — this is the
/// known limitation that [toolCallRoundStarts] resolves.
List<MessageSegment> _buildLegacy(
  List<String> reasoningSections,
  List<String> textChunks,
  List<ToolCallData> toolCalls,
  bool isLastReasoningStreaming,
) {
  final segments = <MessageSegment>[];
  final maxRounds = [
    reasoningSections.length,
    textChunks.length,
    toolCalls.length,
  ].fold(0, (a, b) => a > b ? a : b);

  for (var i = 0; i < maxRounds; i++) {
    if (i < reasoningSections.length && reasoningSections[i].isNotEmpty) {
      segments.add(ReasoningSegment(
        sectionIndex: i,
        isStreaming: isLastReasoningStreaming &&
            i == _lastNonEmptyIndex(reasoningSections),
      ));
    }

    if (i < textChunks.length && textChunks[i].isNotEmpty) {
      segments.add(TextSegment(textChunks[i], chunkIndex: i));
    }

    if (i < toolCalls.length) {
      segments.add(ToolCallSegment(toolCalls[i]));
    }
  }

  return segments;
}

/// Shared state provider tracking whether AI is currently streaming a response
/// for a specific conversation.
final isStreamingProvider =
    StateProvider.family<bool, String>((ref, conversationId) => false);

/// Shared state provider tracking whether reasoning is enabled.
final reasoningEnabledProvider = StateProvider<bool>((ref) => false);

/// Shared state provider tracking whether the reasoning effort toggle is enabled.
final reasoningEffortEnabledProvider = StateProvider<bool>((ref) => false);

/// Shared state provider tracking reasoning effort level ('low', 'medium', 'high').
final reasoningEffortProvider = StateProvider<String>((ref) => '');

/// Last explicitly selected effort, retained while the effort toggle is off
/// or the current model does not expose that option.
final reasoningEffortMemoryProvider = StateProvider<String>((ref) => '');

/// Shared state provider tracking selected values for each reasoning parameter.
/// Key is the paramName (e.g. 'reasoning_effort', 'thinking.type'),
/// value is the selected option string (e.g. 'high', 'enabled').
final reasoningParamValuesProvider =
    StateProvider<Map<String, String>>((ref) => {});

/// Runtime selections for configured provider/model custom parameters. `null`
/// means the composer has not customized them yet, preserving configured
/// defaults; a map is the complete enabled/value set after first interaction.
final customParamValuesProvider =
    StateProvider<Map<String, String>?>((ref) => null);

// ── Block converters ─────────────────────────────────────────────────

List<MessageSegment> blocksToSegments(List<MessageBlock> blocks) {
  final segs = <MessageSegment>[];
  for (final b in blocks) {
    switch (b) {
      case TextBlock(:final text):
        segs.add(TextSegment(text));
      case ReasoningBlock(:final isComplete):
        segs.add(ReasoningSegment(
          sectionIndex: segs.whereType<ReasoningSegment>().length,
          isStreaming: !isComplete,
        ));
      case ToolCallBlock(
          :final id,
          :final name,
          :final arguments,
          :final status,
          :final result,
          :final loadedSkillId,
          :final loadedSkillName,
          :final presentationOnly,
          :final compactedAt
        ):
        segs.add(ToolCallSegment(ToolCallData(
          id: id,
          name: name,
          arguments: arguments,
          status: status,
          result: result,
          loadedSkillId: loadedSkillId,
          loadedSkillName: loadedSkillName,
          presentationOnly: presentationOnly,
          compactedAt: compactedAt,
        )));
      case ErrorBlock(:final message):
        segs.add(ErrorSegment(message));
    }
  }
  return segs;
}

List<MessageBlock> legacyToBlocks({
  required List<String> reasoningSections,
  required List<String> textChunks,
  required List<ToolCallData> toolCalls,
  required List<int> toolCallRoundStarts,
}) {
  final offset = toolCalls.receiptCount;
  final blocks = <MessageBlock>[
    for (final call in toolCalls.take(offset))
      ToolCallBlock.fromMap(call.toMap()),
  ];
  if (offset > 0) {
    toolCallRoundStarts = toolCalls.requestRoundStarts(toolCallRoundStarts)!;
    toolCalls = toolCalls.sublist(offset);
  }
  final hasValidRoundStarts =
      hasValidToolCallRoundStarts(toolCalls.length, toolCallRoundStarts);
  final numRounds = hasValidRoundStarts
      ? toolCallRoundStarts.length
      : (toolCalls.isNotEmpty ? 1 : 0);

  for (var i = 0; i < numRounds; i++) {
    // Emit EVERY reasoning section — including empty '' placeholders —
    // so blocksToSegments' ordinal sectionIndex equals the raw section
    // index in the message's reasoningSections list. Skipping empties
    // misaligned ordinals whenever a middle tool round had no reasoning
    // (interior ''), making the wrong section's text render (or none).
    // Empty blocks render nothing (ReasoningSection skips empty texts).
    if (i < reasoningSections.length) {
      blocks.add(ReasoningBlock(text: reasoningSections[i], isComplete: true));
    }
    if (i < textChunks.length && textChunks[i].isNotEmpty) {
      blocks.add(TextBlock(text: textChunks[i]));
    }
    final start = hasValidRoundStarts ? toolCallRoundStarts[i] : i;
    final end = hasValidRoundStarts && i + 1 < toolCallRoundStarts.length
        ? toolCallRoundStarts[i + 1]
        : toolCalls.length;
    for (var j = start; j < end && j < toolCalls.length; j++) {
      final tc = toolCalls[j];
      blocks.add(ToolCallBlock(
        id: tc.id,
        name: tc.name,
        arguments: tc.arguments,
        status: tc.status,
        result: tc.result,
        loadedSkillId: tc.loadedSkillId,
        loadedSkillName: tc.loadedSkillName,
        compactedAt: tc.compactedAt,
      ));
    }
  }
  // Remaining reasoning/text after all tool rounds — interleaved, matching _buildWithRounds
  final maxRemaining = reasoningSections.length > textChunks.length
      ? reasoningSections.length
      : textChunks.length;
  for (var i = numRounds; i < maxRemaining; i++) {
    // Unconditional emission keeps ordinal section indices aligned with
    // the raw reasoningSections indices (see round loop above).
    if (i < reasoningSections.length) {
      blocks.add(ReasoningBlock(text: reasoningSections[i], isComplete: true));
    }
    if (i < textChunks.length && textChunks[i].isNotEmpty) {
      blocks.add(TextBlock(text: textChunks[i]));
    }
  }
  return blocks;
}

/// Shared state provider tracking which tool names are enabled by the user.
/// Applies to both built-in and MCP tools uniformly.
final enabledToolNamesProvider = StateProvider<Set<String>>((ref) => {});

/// Prunes enabled tool names down to the currently selectable set —
/// a DISPLAY-TIME filter (e.g. the composer's tool-chip badge count).
///
/// When the MCP master switch is off, MCP tool names must not be *counted
/// as enabled* in the UI even if an explicit preference saved them earlier.
/// The saved preference itself is never modified by this function: the
/// runtime enabled set is only persisted when it differs from the saved set
/// (send/toggle), and explicit saved sets are only ever replaced by actual
/// user toggles — so hidden tools come back automatically when they become
/// selectable again.
///
/// Pure so the policy is unit-testable.
Set<String> pruneUnselectableToolNames({
  required Set<String> enabledNames,
  required List<ToolDefinition> selectableTools,
}) {
  final selectableNames = selectableTools.map((t) => t.name).toSet();
  return enabledNames.where(selectableNames.contains).toSet();
}

// ============================================================================
// 上下文统计显示格式化（简洁风格）
// ============================================================================

/// 格式化 token 数为可读文本（1.2K / 12.3K / 1.2M）。
String formatTokenCount(int tokens) {
  if (tokens < 1000) return '$tokens';
  if (tokens < 1000000) {
    final k = tokens / 1000;
    return '${k.toStringAsFixed(k >= 100 ? 0 : 1)}K';
  }
  final m = tokens / 1000000;
  return '${m.toStringAsFixed(m >= 10 ? 1 : 2)}M';
}

/// 格式化花费（美元）：常规值 2 位小数；小额 4 位；极小额（API 返回的
/// 真实计费，如 0.0000369）保留 8 位小数并去尾零——4 位小数会把
/// 1e-5 量级的累计显示成 0.0000，让人误以为没计费。
///
/// 显示位数可以少，但对话记录的 [Conversation.totalCost] 始终以完整
/// 精度累计（显示只是格式化，绝不影响后台计费）。
String formatCost(double cost) {
  if (cost <= 0) return '0.00';
  if (cost >= 0.01) return cost.toStringAsFixed(2);
  if (cost >= 0.0001) return cost.toStringAsFixed(4);
  // 极小额：保留 8 位小数并去掉尾零；仍被舍成 0（< 5e-9）时改用
  // 科学计数法，保证"已累计"可见。
  var s = cost.toStringAsFixed(8).replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) return cost.toStringAsPrecision(2);
  return s;
}
