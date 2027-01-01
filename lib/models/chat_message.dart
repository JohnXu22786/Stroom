import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:uuid/uuid.dart';

import '../utils/data_sanitizer.dart';
import 'message_block.dart';
import 'tool_call.dart';

/// 简化的聊天消息模型，仅用于持久化到 SharedPreferences
/// UI 层使用 flutter_chat_ui 的 Message 类型
class Attachment {
  final String id;
  final String fileName;
  final String mimeType;
  final String fileType;
  final String hash;
  final String storagePath;
  final int fileSize;
  final DateTime createdAt;
  final String? thumbnailPath;
  final bool missingOriginal;
  final Map<String, dynamic> extraFields;

  /// 缓存的文件 base64 数据（非持久化）。
  /// 文件上传时立即转换并缓存，发送时无需等待重复转换。
  /// 该字段不会被序列化到 toMap/fromMap，生命周期跟随内存中的 Conversation。
  String? base64Data;

  /// 附件所属对话 ID（持久化）。
  ///
  /// 用于定位该图片的发送压缩缓存（磁盘目录
  /// `attachments/temp_compressed/<conversationId>/<hash>`）：压缩产物按
  /// （对话, 原字节哈希）隔离存储，删除对话时整目录清理，绝不覆盖原
  /// 附件文件。旧数据（功能上线前）为 null：磁盘缓存不可用，回退到
  /// 发送时压缩（与旧行为一致；Conversation.fromMap 会在加载时回填
  /// 该字段）。发送前由 chat_page 登记（选中时对话可能尚未创建）。
  String? conversationId;

  /// 压缩缓存是否已持久化到磁盘（非持久化内存标记）。
  /// 避免同一会话内重复写盘（每次发送都会经过读取路径）。
  bool compressedCachePersisted = false;

  Attachment({
    String? id,
    required this.fileName,
    required this.mimeType,
    required this.fileType,
    required this.hash,
    required this.storagePath,
    required this.fileSize,
    DateTime? createdAt,
    this.thumbnailPath,
    this.missingOriginal = false,
    this.extraFields = const {},
    this.base64Data,
    this.conversationId,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toMap({bool includeBase64Data = false}) => {
        'id': id,
        'fileName': fileName,
        'mimeType': mimeType,
        'fileType': fileType,
        'hash': hash,
        'storagePath': storagePath,
        if (missingOriginal) 'missingOriginal': true,
        'fileSize': fileSize,
        'createdAt': createdAt.toIso8601String(),
        ...extraFields,
        if (thumbnailPath != null) 'thumbnailPath': thumbnailPath,
        if (conversationId != null) 'conversationId': conversationId,
        // NOTE: base64Data 默认不序列化——历史消息的附件若带内存缓存
        // 会让对话 JSON 膨胀到不可用。仅在显式请求时携带（对话草稿
        // 附件：图片的预压缩 base64 随草稿持久化，恢复后发送零等待）。
        if (includeBase64Data && base64Data != null) 'base64Data': base64Data,
      };

  factory Attachment.fromMap(Map<String, dynamic> map) {
    // Defensive DateTime parsing
    DateTime? createdAt;
    final createdAtRaw = map['createdAt'];
    if (createdAtRaw != null && createdAtRaw is String) {
      try {
        createdAt = DateTime.parse(createdAtRaw);
      } catch (_) {
        createdAt = DateTime.now();
      }
    }

    return Attachment(
      id: map['id'] as String?,
      fileName: (map['fileName'] as String?) ?? '',
      mimeType: (map['mimeType'] as String?) ?? '',
      fileType: (map['fileType'] as String?) ?? '',
      hash: (map['hash'] as String?) ?? '',
      storagePath: (map['storagePath'] as String?) ?? '',
      fileSize: (map['fileSize'] as int?) ?? 0,
      createdAt: createdAt,
      thumbnailPath: map['thumbnailPath'] as String?,
      missingOriginal: map['missingOriginal'] == true,
      extraFields: Map<String, dynamic>.fromEntries(
        map.entries.where((entry) => !const {
              'id',
              'fileName',
              'mimeType',
              'fileType',
              'hash',
              'storagePath',
              'missingOriginal',
              'fileSize',
              'createdAt',
              'thumbnailPath',
              'conversationId',
              'base64Data',
            }.contains(entry.key)),
      ),
      conversationId: map['conversationId'] as String?,
      // 仅对话草稿附件会序列化 base64Data（预压缩产物）；
      // 历史消息附件没有该字段，保持 null。
      base64Data: map['base64Data'] as String?,
    );
  }

  Attachment copyWith({
    String? id,
    String? fileName,
    String? mimeType,
    String? fileType,
    String? hash,
    String? storagePath,
    int? fileSize,
    DateTime? createdAt,
    String? thumbnailPath,
    bool? missingOriginal,
    String? base64Data,
    String? conversationId,
    bool? compressedCachePersisted,
    Map<String, dynamic>? extraFields,
  }) =>
      Attachment(
        id: id ?? this.id,
        fileName: fileName ?? this.fileName,
        mimeType: mimeType ?? this.mimeType,
        fileType: fileType ?? this.fileType,
        hash: hash ?? this.hash,
        storagePath: storagePath ?? this.storagePath,
        fileSize: fileSize ?? this.fileSize,
        createdAt: createdAt ?? this.createdAt,
        thumbnailPath: thumbnailPath ?? this.thumbnailPath,
        missingOriginal: missingOriginal ?? this.missingOriginal,
        extraFields: extraFields ?? this.extraFields,
        base64Data: base64Data ?? this.base64Data,
        conversationId: conversationId ?? this.conversationId,
      )..compressedCachePersisted =
          compressedCachePersisted ?? this.compressedCachePersisted;

  @override
  String toString() =>
      'Attachment(id: $id, fileName: $fileName, fileType: $fileType)';
}

/// One text or attachment segment in a message whose source order matters.
/// Most messages use [ChatMessage.content] followed by attachments; Task Flow
/// collections can persist an explicit sequence when those parts interleave.
class ChatMessagePart {
  final String? text;
  final String? attachmentId;
  final String? attachmentName;

  const ChatMessagePart.text(this.text)
      : attachmentId = null,
        attachmentName = null;

  const ChatMessagePart.attachment({
    required this.attachmentId,
    required this.attachmentName,
  }) : text = null;

  bool get isText => text != null;

  Map<String, dynamic> toMap() => isText
      ? {'type': 'text', 'text': text}
      : {
          'type': 'attachment',
          'attachmentId': attachmentId,
          'attachmentName': attachmentName,
        };

  factory ChatMessagePart.fromMap(Map<String, dynamic> map) {
    if (map['type'] == 'text' && map['text'] is String) {
      return ChatMessagePart.text(map['text'] as String);
    }
    if (map['type'] == 'attachment' && map['attachmentId'] is String) {
      return ChatMessagePart.attachment(
        attachmentId: map['attachmentId'] as String,
        attachmentName: map['attachmentName'] as String?,
      );
    }
    throw const FormatException('Invalid chat message part');
  }
}

class InlineMessageReference {
  final String id;
  final String name;
  final bool skill;
  final int start;
  final int end;

  /// Plain text representation used by persistence, requests and clipboard.
  /// The composer renders the matching occurrence as an atomic icon chip.
  String get displayText => '@$name';

  const InlineMessageReference({
    required this.id,
    required this.name,
    required this.skill,
    required this.start,
    required this.end,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'skill': skill,
        'start': start,
        'end': end,
      };

  static InlineMessageReference? fromMap(dynamic raw) {
    if (raw is! Map ||
        raw['id'] is! String ||
        raw['name'] is! String ||
        raw['skill'] is! bool ||
        raw['start'] is! int ||
        raw['end'] is! int) {
      return null;
    }
    final start = raw['start'] as int;
    final end = raw['end'] as int;
    if (start < 0 || end <= start) return null;
    return InlineMessageReference(
      id: raw['id'] as String,
      name: raw['name'] as String,
      skill: raw['skill'] as bool,
      start: start,
      end: end,
    );
  }
}

class ChatMessage {
  final String id;
  final String role; // 'user' | 'assistant'
  final String? originalRole;
  final int schemaVersion;
  final Map<String, dynamic> legacyFields;
  final String? inputTranscript;
  final String? _content;

  /// The full text, materialized from [textSections] when needed.
  String get content => _content ?? textSections?.join() ?? '';
  final DateTime createdAt;
  final List<Attachment> attachments;
  final List<ChatMessagePart>? orderedParts;
  final bool isStreaming;
  final bool isError;

  /// Legacy single-string reasoning, derived from sections when not stored.
  final String? _reasoningContent;
  String? get reasoningContent =>
      _reasoningContent ?? reasoningSections?.join('\n');
  final Map<String, dynamic>? rawRequest;
  final Map<String, dynamic>? rawResponse;

  /// List of tool calls associated with this assistant message.
  /// Each entry captures the tool name, arguments, execution status, and result.
  /// Persisted alongside the message so tool call cards survive page reloads.
  final List<ToolCallData>? toolCalls;

  /// Skill IDs activated while producing this response. Skill bodies are kept
  /// separately as request snapshots so the visible result stays redacted.
  final List<String> loadedSkillIds;

  /// Explicit skill and tool references attached to this user message.
  /// These are hints for this request only and never filter tool availability.
  final List<String> referencedSkillIds;
  final Map<String, String> referencedSkillNames;
  final List<String> referencedToolNames;
  final List<InlineMessageReference> inlineReferences;

  /// Escaped skill payloads captured when this user message was sent, keyed by
  /// stable skill ID. Visible message text remains clean; request construction
  /// reattaches each snapshot to this exact turn.
  final Map<String, String> manualSkillContentSnapshots;

  /// List of reasoning/thinking section texts, one per reasoning round.
  /// When tool calls create multiple reasoning rounds (multi-step chains),
  /// each round gets its own entry. The UI displays each as a separate
  /// clickable reasoning button.
  ///
  /// Supersedes the older single-string [reasoningContent] field. When both
  /// are present, consumers should prefer [reasoningSections] for rendering
  /// and fall back to [reasoningContent] for backward compatibility.
  final List<String>? reasoningSections;

  /// Per-round text chunks that mirror the Agent chain structure.
  /// Each entry is the assistant's spoken text belonging to one reasoning
  /// / tool call round, allowing the UI to interleave speech between
  /// thinking and tool call blocks instead of showing all text at the end.
  /// When null or empty, fall back to [content] as a single block.
  final List<String>? textSections;

  /// Indices into [toolCalls] where each new tool-call round begins.
  /// Round 0 always starts at index 0 (when [toolCalls] is non-empty).
  /// Each subsequent entry is the index of the first tool call in that
  /// round (sealed by the previous round's ReasoningSectionEndEvent, or
  /// by non-empty text before the round's first tool call).
  ///
  /// Persisted so that reloaded messages render multi-tool rounds
  /// correctly via [buildAgentChainSegments]'s round-based algorithm.
  /// When null (old data), the legacy 1:1 pairing algorithm is used.
  final List<int>? toolCallRoundStarts;

  final List<MessageBlock>? blocks;

  ChatMessage({
    String? id,
    required this.role,
    this.originalRole,
    this.schemaVersion = 1,
    Map<String, dynamic> legacyFields = const {},
    this.inputTranscript,
    required String content,
    DateTime? createdAt,
    List<Attachment>? attachments,
    this.orderedParts,
    this.isStreaming = false,
    this.isError = false,
    String? reasoningContent,
    this.rawRequest,
    this.rawResponse,
    this.toolCalls,
    List<String> loadedSkillIds = const [],
    List<String> referencedSkillIds = const [],
    Map<String, String> referencedSkillNames = const {},
    List<String> referencedToolNames = const [],
    List<InlineMessageReference> inlineReferences = const [],
    Map<String, String> manualSkillContentSnapshots = const {},
    this.reasoningSections,
    this.textSections,
    this.toolCallRoundStarts,
    this.blocks,
    bool contentFromTextSections = false,
  })  : id = id ?? const Uuid().v4(),
        _content = contentFromTextSections ? null : content,
        legacyFields = Map.unmodifiable(legacyFields),
        _reasoningContent = reasoningContent,
        createdAt = createdAt ?? DateTime.now(),
        attachments = attachments ?? [],
        loadedSkillIds = loadedSkillIds.toSet().toList(),
        referencedSkillIds = referencedSkillIds.toSet().toList(),
        referencedSkillNames = Map.unmodifiable(referencedSkillNames),
        referencedToolNames = referencedToolNames.toSet().toList(),
        inlineReferences = List.unmodifiable(inlineReferences),
        manualSkillContentSnapshots = Map.unmodifiable(
          manualSkillContentSnapshots,
        );

  /// Sanitize a raw data map for JSON serialization.
  ///
  /// Recursively ensures all values are JSON-serializable (Map, List, String,
  /// num, bool, Null). Strips any keys/values that would cause [jsonEncode] to
  /// throw. This prevents `rawRequest` / `rawResponse` from containing
  /// non-serializable types (e.g. Dio ResponseBody, custom objects, DateTime)
  /// that would silently break conversation persistence.
  ///
  /// **Also strips large base64 attachment data** (data URIs and plain base64
  /// payloads) via [DataSanitizer.sanitizeForDisplay]. Without this, sending a
  /// single video/image/audio/PDF could bloat the on-disk JSON to multiple MB,
  /// causing SharedPreferences write failures, UI freezes, and silent data
  /// corruption (the "flash crash + half-broken history" bug).
  ///
  static Map<String, dynamic>? _sanitizeRawMap(
    Map<String, dynamic>? raw, {
    bool compactRequest = false,
  }) {
    if (raw == null) return null;
    try {
      final result = <String, dynamic>{};
      final serializableRaw = compactRequest ? compactRawRequest(raw) : raw;
      for (final entry in serializableRaw.entries) {
        // First make the value JSON-serializable (strip non-encodable types).
        final typed = _sanitizeJsonValue(entry.value);
        // Then strip large base64 content so the on-disk payload stays small.
        // This is safe because:
        //   1. The original raw data is preserved in memory for the "view raw
        //      data" dialog, which already sanitizes for display.
        //   2. Restoring the conversation does not need the full base64 —
        //      attachments live on disk (AttachmentStorage) and are loaded
        //      separately when needed.
        //   3. The first 100 chars of every base64 string is preserved as
        //      context, so users can still see what was sent.
        final value = (typed is String || typed is Map || typed is List)
            ? DataSanitizer.sanitizeForDisplay(typed)
            : typed;
        // Only include the entry if it's JSON-serializable
        if (value != null || entry.value == null) {
          result[entry.key] = value;
        }
      }
      return result;
    } catch (_) {
      // If ANY error occurs during sanitization, skip the entire raw map
      // rather than letting a partial/serialization-error corrupt the save.
      return null;
    }
  }

  /// Compact historical chat content in a captured request before retaining it
  /// with a message. Raw requests are diagnostics only; chat history is restored
  /// from the protocol-neutral message list, so older request messages can be
  /// represented by a marker while the current user input remains inspectable.
  static Map<String, dynamic> compactRawRequest(
    Map<String, dynamic> raw, {
    bool compactText = true,
  }) {
    if (!compactText) {
      final serializable = _sanitizeJsonValue(raw);
      final sanitized = DataSanitizer.sanitizeForDisplay(serializable);
      return sanitized is Map
          ? Map<String, dynamic>.from(sanitized)
          : <String, dynamic>{};
    }

    final body = raw['body'];
    if (body is! Map) return Map<String, dynamic>.from(raw);
    final messages = body['messages'];
    if (messages is! List) return Map<String, dynamic>.from(raw);

    // Tool loops append protocol messages after the original conversation.
    // The newest user message without tool-result blocks is the current input
    // (Anthropic encodes tool results as user messages too).
    var currentUserMessage = -1;
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      if (message is Map &&
          message['role'] == 'user' &&
          !_hasToolResult(message)) {
        currentUserMessage = i;
      }
    }
    if (currentUserMessage < 0) return Map<String, dynamic>.from(raw);

    final compactMessages = <dynamic>[];
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      if (message is! Map || message['role'] == 'system') {
        compactMessages.add(message);
        continue;
      }

      if (i > currentUserMessage) {
        compactMessages.add(_compactGeneratedRawMessage(message));
        continue;
      }
      if (i == currentUserMessage) {
        compactMessages.add(_compactCurrentRawUserMessage(message));
        continue;
      }
      if (message['content'] == null && message['reasoning_content'] == null) {
        compactMessages.add(message);
        continue;
      }

      final compactMessage = Map<String, dynamic>.from(message);
      if (message['content'] != null) {
        compactMessage['content'] = '[previous message content omitted]';
      }
      if (message['reasoning_content'] != null) {
        compactMessage['reasoning_content'] =
            '[previous message reasoning omitted]';
      }
      compactMessages.add(compactMessage);
    }

    return <String, dynamic>{
      ...raw,
      'body': <String, dynamic>{
        ...Map<String, dynamic>.from(body),
        'messages': compactMessages,
      },
    };
  }

  /// Keep the newest user text and attachment metadata in raw diagnostics while
  /// dropping encoded attachment bytes from the in-memory copy retained on the
  /// assistant message. The provider request body and canonical attachments are
  /// separate objects and remain untouched.
  static Map _compactCurrentRawUserMessage(Map message) {
    final content = message['content'];
    if (content is! List) return message;

    final compactContent = content.map((part) {
      if (part is! Map) return part;
      switch (part['type']) {
        case 'image_url':
          return _compactRawPayloadInPart(part, 'image_url', 'url');
        case 'video_url':
          return _compactRawPayloadInPart(part, 'video_url', 'url');
        case 'input_audio':
          return _compactRawPayloadInPart(part, 'input_audio', 'data');
        case 'image':
        case 'document':
          final source = part['source'];
          if (source is! Map || source['type'] != 'base64') return part;
          return _compactRawPayloadInPart(part, 'source', 'data');
        case 'file':
          return _compactRawPayloadInPart(part, 'file', 'file_data');
        default:
          return part;
      }
    }).toList();
    return <dynamic, dynamic>{...message, 'content': compactContent};
  }

  static Map _compactRawPayloadInPart(
    Map part,
    String containerKey,
    String payloadKey,
  ) {
    final container = part[containerKey];
    if (container is! Map) return part;
    final payload = container[payloadKey];
    if (payload is! String) return part;
    // compactRawRequest also runs during serialization and deserialization.
    // Keep the original size in the marker instead of counting that marker as
    // a new data URI payload on each pass.
    if (payload.contains('[base64 data:')) return part;
    final compactContainer = <dynamic, dynamic>{
      ...container,
      payloadKey: DataSanitizer.sanitizeBase64String(payload),
    };
    return <dynamic, dynamic>{...part, containerKey: compactContainer};
  }

  /// Keep protocol metadata from tool-loop messages while dropping their
  /// generated payloads. These messages are diagnostics only; the rendered
  /// assistant response and tool-call data are persisted separately.
  static Map _compactGeneratedRawMessage(Map message) {
    final role = message['role'];
    if (role == 'assistant') {
      final compactMessage = Map.from(message);
      final content = message['content'];
      if (content is String) {
        compactMessage['content'] = '[generated assistant content omitted]';
      } else if (content is List) {
        compactMessage['content'] = content.map((part) {
          if (part is! Map ||
              (part['type'] != 'text' &&
                  part['type'] != 'thinking' &&
                  part['type'] != 'reasoning')) {
            return part;
          }
          final textKey = part.containsKey('text')
              ? 'text'
              : part.containsKey('thinking')
                  ? 'thinking'
                  : 'reasoning';
          if (part[textKey] == null) return part;
          return <dynamic, dynamic>{
            ...part,
            textKey: '[generated assistant content omitted]',
          };
        }).toList();
      }
      if (message['reasoning_content'] != null) {
        compactMessage['reasoning_content'] =
            '[generated assistant reasoning omitted]';
      }
      return compactMessage;
    }

    if (role == 'tool' || role == 'function') {
      return _compactToolResultMessage(message);
    }
    if (role == 'user' && _hasToolResult(message)) {
      final compactMessage = Map.from(message);
      final content = message['content'] as List;
      compactMessage['content'] = content.map((part) {
        if (part is! Map || part['type'] != 'tool_result') return part;
        return _compactToolResultBlock(part);
      }).toList();
      return compactMessage;
    }
    return message;
  }

  static Map _compactToolResultMessage(Map message) {
    if (message['content'] == null) return message;
    return <dynamic, dynamic>{
      ...message,
      'content': '[tool result content omitted]',
    };
  }

  static Map _compactToolResultBlock(Map block) {
    if (block['content'] == null) return block;
    return <dynamic, dynamic>{
      ...block,
      'content': '[tool result content omitted]',
    };
  }

  static bool _hasToolResult(Map message) {
    final content = message['content'];
    return content is List &&
        content.any((part) => part is Map && part['type'] == 'tool_result');
  }

  /// Recursively sanitize a single value for JSON serialization.
  /// Returns the sanitized value, or null if it can't be sanitized.
  static dynamic _sanitizeJsonValue(dynamic value) {
    if (value == null) return null;
    if (value is String || value is num || value is bool) return value;
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        final key = entry.key?.toString();
        if (key == null) continue;
        result[key] = _sanitizeJsonValue(entry.value);
      }
      return result;
    }
    if (value is List) {
      return value.map(_sanitizeJsonValue).toList();
    }
    // Non-serializable type (DateTime, Uri, custom object, etc.) — skip
    return null;
  }

  /// Safely cast a dynamic value to [Map<String, dynamic>?].
  ///
  /// Returns the map if the value is a valid [Map], or `null` otherwise.
  /// This prevents the `as Map<String, dynamic>?` cast from throwing a runtime
  /// [TypeError] when the stored data is a non-Map type (String, List, int,
  /// etc.), which would cause the entire message to be skipped during loading.
  ///
  /// Such corruption can happen when a streaming API error stores non-Map
  /// diagnostic data in `rawResponse` or when in-flight request data is
  /// captured in an unexpected format.
  @visibleForTesting
  static Map<String, dynamic>? safeCastToMap(dynamic value) {
    if (value is Map) {
      try {
        return Map<String, dynamic>.from(value);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  static bool _matchesJoinedSections(
    List<String>? sections,
    String value, {
    String separator = '',
    bool skipEmptySections = false,
  }) {
    if (sections == null) return false;
    var expectedLength = 0;
    var sectionCount = 0;
    for (final section in sections) {
      if (skipEmptySections && section.isEmpty) continue;
      expectedLength += section.length;
      sectionCount++;
    }
    if (sectionCount == 0) return false;
    if (sectionCount > 1) {
      expectedLength += separator.length * (sectionCount - 1);
    }
    if (expectedLength != value.length) return false;

    var offset = 0;
    var emittedSections = 0;
    for (final section in sections) {
      if (skipEmptySections && section.isEmpty) continue;
      if (emittedSections > 0) {
        if (!value.startsWith(separator, offset)) return false;
        offset += separator.length;
      }
      if (!value.startsWith(section, offset)) return false;
      offset += section.length;
      emittedSections++;
    }
    return true;
  }

  Map<String, dynamic> toMap({bool includeSkillContentSnapshots = false}) {
    final hasCanonicalSections = (toolCallRoundStarts?.isNotEmpty ?? false) ||
        ((toolCalls == null || toolCalls!.isEmpty) &&
            !(blocks?.any((block) => block is ToolCallBlock) ?? false) &&
            ((reasoningSections?.isNotEmpty ?? false) ||
                (textSections?.isNotEmpty ?? false)));
    final errorBlocks = hasCanonicalSections
        ? blocks?.whereType<ErrorBlock>().toList()
        : blocks;
    final savedReasoningContent = _reasoningContent;
    return {
      ...legacyFields,
      'id': id,
      'role': role,
      if (originalRole != null) 'originalRole': originalRole,
      if (schemaVersion != 1) 'schemaVersion': schemaVersion,
      if (inputTranscript != null) 'inputTranscript': inputTranscript,
      if (_content != null &&
          !(_content.isEmpty && (textSections?.isNotEmpty ?? false)) &&
          !_matchesJoinedSections(
            textSections,
            _content,
            skipEmptySections:
                toolCallRoundStarts == null || toolCallRoundStarts!.isEmpty,
          ))
        'content': content,
      'createdAt': createdAt.toIso8601String(),
      'attachments': attachments.map((a) => a.toMap()).toList(),
      if (orderedParts != null)
        'orderedParts': orderedParts!.map((part) => part.toMap()).toList(),
      if (isStreaming) 'isStreaming': true,
      if (isError) 'isError': true,
      if (savedReasoningContent != null &&
          !_matchesJoinedSections(
            reasoningSections,
            savedReasoningContent,
            separator: '\n',
            skipEmptySections:
                toolCallRoundStarts == null || toolCallRoundStarts!.isEmpty,
          ))
        'reasoningContent': savedReasoningContent,
      // Sanitize raw maps to ensure JSON-serializable output.
      // This prevents non-serializable types (Dio ResponseBody, DateTime,
      // custom objects, etc.) from silently breaking conversation persistence.
      if (rawRequest != null)
        'rawRequest': _sanitizeRawMap(rawRequest, compactRequest: true),
      if (rawResponse != null) 'rawResponse': _sanitizeRawMap(rawResponse),
      // Persist tool calls if present and non-empty.
      if (toolCalls != null && toolCalls!.isNotEmpty)
        'toolCalls': toolCalls!
            .map(
              (tc) => tc.toMap(
                includeSkillContentSnapshot: includeSkillContentSnapshots,
              ),
            )
            .toList(),
      if (loadedSkillIds.isNotEmpty)
        'loadedSkillIds': loadedSkillIds.toSet().toList(),
      if (referencedSkillIds.isNotEmpty)
        'referencedSkillIds': referencedSkillIds.toSet().toList(),
      if (referencedSkillNames.isNotEmpty)
        'referencedSkillNames': referencedSkillNames,
      if (referencedToolNames.isNotEmpty)
        'referencedToolNames': referencedToolNames.toSet().toList(),
      if (inlineReferences.isNotEmpty)
        'inlineReferences':
            inlineReferences.map((reference) => reference.toMap()).toList(),
      if (includeSkillContentSnapshots &&
          manualSkillContentSnapshots.isNotEmpty)
        'manualSkillContentSnapshots': manualSkillContentSnapshots,
      // Persist reasoning sections if present and non-empty.
      if (reasoningSections != null && reasoningSections!.isNotEmpty)
        'reasoningSections': reasoningSections!.toList(),
      // Persist per-round text sections if present and non-empty.
      if (textSections != null && textSections!.isNotEmpty)
        'textSections': textSections!.toList(),
      // Persist round boundary indices for multi-tool grouping.
      if (toolCallRoundStarts != null && toolCallRoundStarts!.isNotEmpty)
        'toolCallRoundStarts': toolCallRoundStarts!.toList(),
      if (errorBlocks != null && errorBlocks.isNotEmpty)
        'blocks': errorBlocks.map((b) => b.toMap()).toList(),
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    final roleRaw = map['role'];
    var roleStr = roleRaw is String ? roleRaw : '';
    if (roleStr != 'user' && roleStr != 'assistant') {
      roleStr = 'user';
    }

    // Defensive DateTime parsing: invalid/null dates fall back to now
    DateTime? createdAt;
    final createdAtRaw = map['createdAt'];
    if (createdAtRaw != null && createdAtRaw is String) {
      try {
        createdAt = DateTime.parse(createdAtRaw);
      } catch (_) {
        // Invalid date format — fall back to current time
        createdAt = DateTime.now();
      }
    }

    // Defensive attachment parsing: skip invalid entries so a single corrupt
    // attachment does not prevent loading the entire message.
    List<Attachment> attachments = [];
    final attachmentsRaw = map['attachments'];
    if (attachmentsRaw is List) {
      for (final e in attachmentsRaw) {
        if (e is Map) {
          try {
            attachments.add(Attachment.fromMap(Map<String, dynamic>.from(e)));
          } catch (_) {
            // Skip corrupt attachment entry
          }
        }
      }
    }

    List<ChatMessagePart>? orderedParts;
    final orderedPartsRaw = map['orderedParts'];
    if (orderedPartsRaw is List) {
      orderedParts = [];
      for (final part in orderedPartsRaw) {
        if (part is! Map) continue;
        try {
          orderedParts.add(
            ChatMessagePart.fromMap(Map<String, dynamic>.from(part)),
          );
        } catch (_) {
          // Skip malformed segments while retaining the rest of the message.
        }
      }
      if (orderedParts.isEmpty) orderedParts = null;
    }

    // Defensive toolCalls parsing: skip non-List entries so a single corrupt
    // toolCalls field doesn't skip the entire message.
    List<ToolCallData>? toolCalls;
    final toolCallsRaw = map['toolCalls'];
    if (toolCallsRaw is List) {
      toolCalls = [];
      for (final e in toolCallsRaw) {
        if (e is Map) {
          try {
            toolCalls.add(ToolCallData.fromMap(Map<String, dynamic>.from(e)));
          } catch (_) {
            // Skip corrupt tool call entry
          }
        }
      }
      if (toolCalls.isEmpty) toolCalls = null;
    }

    // Defensive reasoningSections parsing. When toolCallRoundStarts is
    // present (new format), empty entries are preserved so indices align
    // with round boundaries. When absent (old data), empty entries are
    // filtered to match the old behavior (backward compatibility).
    List<int>? toolCallRoundStarts;
    final roundStartsRaw = map['toolCallRoundStarts'];
    if (roundStartsRaw is List) {
      // web 端 JSON 大整数可能以 double 形式反序列化：用 num 兼容
      // （whereType<int> 会过滤掉 double，导致多工具轮次分组退化）
      toolCallRoundStarts =
          roundStartsRaw.whereType<num>().map((e) => e.toInt()).toList();
      if (toolCallRoundStarts.isEmpty) toolCallRoundStarts = null;
    }
    final keepEmptySections = toolCallRoundStarts != null;

    List<String>? reasoningSections;
    final sectionsRaw = map['reasoningSections'];
    if (sectionsRaw is List) {
      reasoningSections = sectionsRaw.whereType<String>().toList();
      if (!keepEmptySections) {
        reasoningSections =
            reasoningSections.where((s) => s.isNotEmpty).toList();
      }
      if (reasoningSections.isEmpty) reasoningSections = null;
    }

    // Defensive textSections parsing: same conditional logic as above.
    List<String>? textSections;
    final textSectionsRaw = map['textSections'];
    if (textSectionsRaw is List) {
      textSections = textSectionsRaw.whereType<String>().toList();
      if (!keepEmptySections) {
        textSections = textSections.where((s) => s.isNotEmpty).toList();
      }
      if (textSections.isEmpty) textSections = null;
    }

    final rawContent = map['content'];
    final content = rawContent is String ? rawContent : '';
    final contentFromTextSections = rawContent is String
        ? _matchesJoinedSections(textSections, content)
        : textSections != null;

    return ChatMessage(
      id: map['id'] is String ? map['id'] as String : null,
      role: roleStr,
      originalRole: map['originalRole'] as String?,
      schemaVersion: map['schemaVersion'] as int? ?? 1,
      inputTranscript: map['inputTranscript'] as String?,
      legacyFields: map['legacyFields'] is Map
          ? Map<String, dynamic>.from(map['legacyFields'] as Map)
          : const {},
      // 防御：content 非 String（损坏数据）时回退空串，
      // 不抛 TypeError 丢弃整条消息（与其他字段防御风格一致）
      content: content,
      contentFromTextSections: contentFromTextSections,
      createdAt: createdAt,
      attachments: attachments,
      orderedParts: orderedParts,
      isStreaming: map['isStreaming'] is bool ? map['isStreaming'] : false,
      isError: map['isError'] is bool ? map['isError'] : false,
      // A wrong-typed optional field should not make Conversation.fromMap
      // discard the entire message while recovering the rest of the history.
      reasoningContent: map['reasoningContent'] is String &&
              !_matchesJoinedSections(
                reasoningSections,
                map['reasoningContent'] as String,
                separator: '\n',
                skipEmptySections: !keepEmptySections,
              )
          ? map['reasoningContent'] as String
          : null,
      // Use safe casting so non-Map rawRequest/rawResponse values don't throw
      // a TypeError, which would skip the ENTIRE message in Conversation.fromMap.
      rawRequest: safeCastToMap(map['rawRequest']),
      rawResponse: safeCastToMap(map['rawResponse']),
      toolCalls: toolCalls,
      loadedSkillIds: (map['loadedSkillIds'] is List
              ? (map['loadedSkillIds'] as List).whereType<String>()
              : const <String>[])
          .toSet()
          .toList(),
      referencedSkillIds: (map['referencedSkillIds'] is List
              ? (map['referencedSkillIds'] as List).whereType<String>()
              : const <String>[])
          .toSet()
          .toList(),
      referencedSkillNames: map['referencedSkillNames'] is Map
          ? (map['referencedSkillNames'] as Map).map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      referencedToolNames: (map['referencedToolNames'] is List
              ? (map['referencedToolNames'] as List).whereType<String>()
              : const <String>[])
          .toSet()
          .toList(),
      inlineReferences: (map['inlineReferences'] is List
          ? (map['inlineReferences'] as List)
              .map(InlineMessageReference.fromMap)
              .whereType<InlineMessageReference>()
              .toList()
          : const <InlineMessageReference>[]),
      manualSkillContentSnapshots: map['manualSkillContentSnapshots'] is Map
          ? (map['manualSkillContentSnapshots'] as Map).map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      reasoningSections: reasoningSections,
      textSections: textSections,
      toolCallRoundStarts: toolCallRoundStarts,
      blocks: _parseBlocks(map['blocks']),
    );
  }

  static List<MessageBlock>? _parseBlocks(dynamic raw) {
    if (raw is! List || raw.isEmpty) return null;
    try {
      final list = MessageBlock.fromJsonList(raw);
      return list.isNotEmpty ? list : null;
    } catch (_) {
      return null;
    }
  }

  ChatMessage withRecoveredAttachments(List<Attachment> updated) {
    final remaining = updated.map((file) => file.id).toSet();
    final removed =
        attachments.map((file) => file.id).toSet().difference(remaining);
    return copyWith(
      attachments: updated,
      orderedParts: orderedParts
          ?.where((part) => !removed.contains(part.attachmentId))
          .toList(),
    );
  }

  /// 创建消息副本，允许替换任意字段。
  /// 主要用于上下文管理（prune）时重建带压缩标记的消息。
  ChatMessage copyWith({
    String? role,
    String? originalRole,
    int? schemaVersion,
    Map<String, dynamic>? legacyFields,
    String? inputTranscript,
    String? content,
    DateTime? createdAt,
    List<Attachment>? attachments,
    List<ChatMessagePart>? orderedParts,
    bool? isStreaming,
    bool? isError,
    bool stripRawData = false,
    String? reasoningContent,
    Map<String, dynamic>? rawRequest,
    Map<String, dynamic>? rawResponse,
    List<ToolCallData>? toolCalls,
    List<String>? loadedSkillIds,
    List<String>? referencedSkillIds,
    Map<String, String>? referencedSkillNames,
    List<String>? referencedToolNames,
    List<InlineMessageReference>? inlineReferences,
    Map<String, String>? manualSkillContentSnapshots,
    List<String>? reasoningSections,
    List<String>? textSections,
    List<int>? toolCallRoundStarts,
    List<MessageBlock>? blocks,
  }) =>
      ChatMessage(
        id: id,
        role: role ?? this.role,
        originalRole: originalRole ?? this.originalRole,
        schemaVersion: schemaVersion ?? this.schemaVersion,
        inputTranscript: inputTranscript ?? this.inputTranscript,
        legacyFields: legacyFields ?? this.legacyFields,
        content: content ?? (_content == null ? '' : this.content),
        contentFromTextSections: _content == null && content == null,
        createdAt: createdAt ?? this.createdAt,
        attachments: attachments ?? this.attachments,
        orderedParts: orderedParts ?? this.orderedParts,
        isStreaming: isStreaming ?? this.isStreaming,
        isError: isError ?? this.isError,
        reasoningContent: reasoningContent ?? _reasoningContent,
        rawRequest: stripRawData ? null : rawRequest ?? this.rawRequest,
        rawResponse: stripRawData ? null : rawResponse ?? this.rawResponse,
        toolCalls: toolCalls ?? this.toolCalls,
        loadedSkillIds: loadedSkillIds ?? this.loadedSkillIds,
        referencedSkillIds: referencedSkillIds ?? this.referencedSkillIds,
        referencedSkillNames: referencedSkillNames ?? this.referencedSkillNames,
        referencedToolNames: referencedToolNames ?? this.referencedToolNames,
        inlineReferences: inlineReferences ?? this.inlineReferences,
        manualSkillContentSnapshots:
            manualSkillContentSnapshots ?? this.manualSkillContentSnapshots,
        reasoningSections: reasoningSections ?? this.reasoningSections,
        textSections: textSections ?? this.textSections,
        toolCallRoundStarts: toolCallRoundStarts ?? this.toolCallRoundStarts,
        blocks: blocks ?? this.blocks,
      );

  ChatMessage withInputTranscript(String input) {
    final transcript = input.trim();
    if (transcript.isEmpty || transcript == inputTranscript) return this;
    return copyWith(inputTranscript: transcript);
  }

  @override
  String toString() => 'ChatMessage(id: $id, role: $role)';
}

/// Reuses section-backed message text while one API request is being prepared.
///
/// The cache is deliberately owned by the caller and cleared after request
/// construction so finalized messages do not retain a second full-text copy.
class RequestContentCache {
  final Map<ChatMessage, String> _contentByMessage = {};

  String contentFor(ChatMessage message) =>
      _contentByMessage.putIfAbsent(message, () => message.content);

  void retainOnly(Iterable<ChatMessage> messages) {
    final retained = messages.toSet();
    _contentByMessage.removeWhere((message, _) => !retained.contains(message));
  }

  void clear() => _contentByMessage.clear();
}
