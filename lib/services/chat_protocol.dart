import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:mime/mime.dart';

import '../models/chat_message.dart';
import '../models/tool_call.dart';
import '../utils/audio_utils.dart' show detectAudioFormat;
import '../utils/image_send_compressor.dart';
import 'anthropic_protocol.dart';
import 'attachment_storage.dart';
import 'context_manager.dart'
    show
        kCompactedToolResultPlaceholder,
        kInterruptedToolResultPlaceholder,
        kToolOutputMaxChars,
        kToolOutputTruncatedSuffix,
        truncateByChars;
import 'openai_protocol.dart';
import 'provider_file_reference_cache.dart';
import 'responses_protocol.dart';

export 'anthropic_protocol.dart' show AnthropicProtocol;
export 'openai_protocol.dart' show OpenAIProtocol;
export 'responses_protocol.dart' show ResponsesProtocol;

// ============================================================================
// ChatProtocol — 聊天协议抽象层
// ============================================================================
//
// 对话数据（ChatMessage / ToolCallData / MessageBlock）是协议中立的，
// 每次请求都从"中立历史"经协议重建为具体的 API 格式（OpenAI 兼容 /
// Anthropic Messages）。这保证了用户中途切换端点类型（甚至切换供应商）
// 后，下一条请求自动使用新格式，无需迁移历史数据。
//
// 协议实现必须是纯函数、无状态的（除单轮内的 thinking 签名透传）：
// 绝不持久化 API 原始格式的消息。
// ============================================================================

/// 一次协议构建请求的结果。
///
/// [messages] 是 API 格式的 message 列表；[system] 是 Anthropic 风格
/// 的顶层 system 字段（OpenAI 协议返回 null，system 提示词以
/// role=system 消息的形式包含在 [messages] 中）。
class ProtocolRequest {
  final List<Map<String, dynamic>> messages;
  final String? system;

  const ProtocolRequest({required this.messages, this.system});
}

/// 协议中立的工具调用表示，供工具循环使用。
///
/// 无论底层是 OpenAI 的 tool_calls 还是 Anthropic 的 tool_use 块，
/// 统一转换为 (id, name, argumentsJson)。argumentsJson 保持 JSON 字符串
/// 形态，与 OpenAI 流的 arguments 一致，便于解析与重放。
class NeutralToolCall {
  final String id;
  final String name;
  final String argumentsJson;

  const NeutralToolCall({
    required this.id,
    required this.name,
    required this.argumentsJson,
  });
}

/// 一次工具执行的结果（协议中立）。
class ToolCallResult {
  final String toolCallId;
  final String result;

  const ToolCallResult({required this.toolCallId, required this.result});
}

/// Returns the text and attachment segments in their persisted source order.
/// Messages without explicit ordering retain Chat's existing text-first order.
List<ChatMessagePart> orderedMessageParts(
  ChatMessage message, {
  required String messageContent,
}) {
  final storedParts = message.orderedParts;
  if (storedParts == null || messageContent != message.content) {
    return [
      if (messageContent.isNotEmpty) ChatMessagePart.text(messageContent),
      for (final attachment in message.attachments)
        ChatMessagePart.attachment(
          attachmentId: attachment.id,
          attachmentName: attachment.fileName,
        ),
    ];
  }
  final parts = List<ChatMessagePart>.of(storedParts);
  final included = storedParts
      .where((part) => part.attachmentId != null)
      .map((part) => part.attachmentId)
      .toSet();
  for (final attachment in message.attachments) {
    if (!included.contains(attachment.id)) {
      parts.add(
        ChatMessagePart.attachment(
          attachmentId: attachment.id,
          attachmentName: attachment.fileName,
        ),
      );
    }
  }
  return parts;
}

Attachment? attachmentForMessagePart(
  ChatMessage message,
  ChatMessagePart part,
) {
  for (final attachment in message.attachments) {
    if (attachment.id == part.attachmentId) return attachment;
  }
  return null;
}

int latestUserMessageIndex(List<ChatMessage> history) {
  for (var index = history.length - 1; index >= 0; index--) {
    if (history[index].role == 'user') return index;
  }
  return -1;
}

({String id, int size})? providerFileReference(
  Attachment attachment,
  Map<String, String> references,
) {
  if (references is PreparedFileReferences) {
    return references.uploads[(attachment.id, attachment.storagePath)];
  }
  final id = references[attachment.id];
  if (attachment.missingOriginal || id == null) return null;
  return (id: id, size: attachment.fileSize);
}

int providerFileReferenceBytes(
  List<ChatMessage> history,
  Map<String, String> providerFileReferences,
) {
  var bytes = 0;
  for (final message in history) {
    for (final attachment in message.attachments) {
      bytes +=
          providerFileReference(attachment, providerFileReferences)?.size ?? 0;
    }
  }
  return bytes;
}

String unavailableAttachmentPlaceholder(String fileName) =>
    '[附件不可用: $fileName]';

/// 将 provider 事件里的工具调用（OpenAI 形状或 Anthropic 形状）
/// 归一化为 [NeutralToolCall]。
NeutralToolCall normalizeToolCall(Map<String, dynamic> tc) {
  final fn = tc['function'] as Map<String, dynamic>?;
  if (fn != null) {
    // OpenAI 形状: {id, type, function: {name, arguments}}
    return NeutralToolCall(
      id: tc['id'] as String? ?? '',
      name: fn['name'] as String? ?? 'unknown',
      argumentsJson: fn['arguments'] as String? ?? '{}',
    );
  }
  // Anthropic 形状: {id, name, input}
  final input = tc['input'];
  return NeutralToolCall(
    id: tc['id'] as String? ?? '',
    name: tc['name'] as String? ?? 'unknown',
    argumentsJson:
        input is Map ? jsonEncode(input) : (input?.toString() ?? '{}'),
  );
}

/// 附件读取结果状态。
enum AttachmentReadStatus { ok, tooLarge, unreadable }

/// 附件 base64 读取结果。
class AttachmentReadOutcome {
  final AttachmentReadStatus status;
  final String? base64;

  /// 实际载荷的 MIME 类型。
  ///
  /// 图片超限自动压缩可能改变格式（PNG→JPEG）。非 null 时协议层必须
  /// 用它覆盖 [Attachment] 的 mimeType 声明，否则 API 会收到
  /// "宣称 PNG 实为 JPEG" 的不一致载荷。null 表示格式未变。
  final String? mimeType;

  const AttachmentReadOutcome(this.status, this.base64, {this.mimeType});
}

/// Bounds attachment materialization while a protocol builds a request.
/// The source cap is a client-side memory safeguard even when provider limits
/// are known; the default body budget applies only when no provider cap is known.
const int maxUnconfiguredRequestBodyBytes = 80 * 1000 * 1000;
const int maxAttachmentSourceBytes = 50 * 1000 * 1000;

/// Caps base64 and text attachment content materialized in one request on
/// mobile clients, independently of the larger body limits of some providers.
const int maxInlineAttachmentRequestBodyBytes = 10 * 1024 * 1024;
const int maxUnconfiguredAttachmentBytes = maxAttachmentSourceBytes;
const int maxUnconfiguredFileInputBytes = maxAttachmentSourceBytes;

int inlineAttachmentRequestBodyLimit(int? providerLimit) => minNonNull(
      providerLimit ?? maxUnconfiguredRequestBodyBytes,
      maxInlineAttachmentRequestBodyBytes,
    )!;

class RequestAttachmentBudget {
  RequestAttachmentBudget(int? maxBytes)
      : _maxBytes = maxBytes ?? maxUnconfiguredRequestBodyBytes,
        _remainingBytes = maxBytes ?? maxUnconfiguredRequestBodyBytes;

  final int _maxBytes;
  int? _remainingBytes;
  int _reservedCurrentBytes = 0;
  int _reservedCurrentPayloadBytes = 0;

  void reserveCurrentBytes(int bytes, {int currentPayloadBytes = 0}) {
    final remaining = _remainingBytes!;
    _reservedCurrentBytes = bytes.clamp(0, remaining).toInt();
    _reservedCurrentPayloadBytes =
        currentPayloadBytes.clamp(0, _reservedCurrentBytes).toInt();
    _remainingBytes = remaining - _reservedCurrentBytes;
  }

  void allowCurrentBytes() {
    _remainingBytes = (_remainingBytes! + _reservedCurrentPayloadBytes)
        .clamp(0, _maxBytes)
        .toInt();
    _reservedCurrentBytes = 0;
    _reservedCurrentPayloadBytes = 0;
  }

  /// Maximum raw bytes whose base64 representation fits in the remaining
  /// budget, before small JSON structure overhead is checked on the full body.
  int? get maxRawBytes =>
      _remainingBytes == null ? null : (_remainingBytes! * 3 ~/ 4);

  int? maxBase64SourceBytes({int overheadBytes = 64}) {
    final remaining = _remainingBytes;
    if (remaining == null) return null;
    final base64Bytes = remaining - overheadBytes - 2;
    if (base64Bytes <= 0) return 0;
    return (base64Bytes ~/ 4) * 3;
  }

  /// Text content is sent as JSON text, without base64 expansion.
  int? get maxTextBytes => _remainingBytes;

  // Reserve the encoded string plus a small allowance for its JSON part
  // envelope so historical media cannot crowd out later fixed request text.
  bool reserveBase64(String payload, {String? fileName}) =>
      reserveAttachmentString(payload, fileName: fileName);

  bool reserveAttachmentString(String payload, {String? fileName}) =>
      reserveJsonString(
        payload,
        overheadBytes:
            64 + (fileName == null ? 0 : _jsonStringUtf8Length(fileName)),
      );

  bool reserveJsonString(String value, {int overheadBytes = 0}) {
    final remaining = _remainingBytes;
    if (remaining == null) return true;
    final length = _jsonStringUtf8Length(value) + overheadBytes;
    if (length > remaining) return false;
    _remainingBytes = remaining - length;
    return true;
  }
}

int? minNonNull(int? a, int? b) => a == null
    ? b
    : b == null
        ? a
        : (a < b ? a : b);

/// Bounds compatibility/custom-endpoint reads even when the generic body
/// budget is larger than the local per-attachment safety cap.
/// Keep one non-image source materialization bounded independently of any
/// larger provider request-body allowance.
int? localAttachmentReadLimit(int? maxRawBytes) =>
    minNonNull(maxRawBytes, maxAttachmentSourceBytes);

int _jsonStringUtf8Length(String value) {
  var length = 2; // JSON quotes
  for (final rune in value.runes) {
    if (rune == 0x22 || rune == 0x5c) {
      length += 2;
    } else if (rune == 0x08 ||
        rune == 0x09 ||
        rune == 0x0a ||
        rune == 0x0c ||
        rune == 0x0d) {
      length += 2;
    } else if (rune < 0x20) {
      length += 6;
    } else if (rune <= 0x7f) {
      length++;
    } else if (rune <= 0x7ff) {
      length += 2;
    } else if (rune <= 0xffff) {
      length += 3;
    } else {
      length += 4;
    }
  }
  return length;
}

/// Anthropic's first-party documented maximum base64 image payload is 10 MB.
/// Account for base64's 4:3 expansion when checking the source bytes.
const int maxAnthropicImageBase64Bytes = 10 * 1000 * 1000;
const int maxAnthropicImageBytes = (maxAnthropicImageBase64Bytes ~/ 4) * 3;

/// Anthropic's first-party Messages API request-body limit.
const int maxAnthropicRequestBodyBytes = 128 * 1000 * 1000;

/// Returns a documented Anthropic limit only for a recognized endpoint host.
/// Unknown compatibility endpoints may have their own limits.
int? anthropicImageInputBytesForEndpoint(String? endpoint) {
  final host = _endpointHost(endpoint);
  if (host == null) return null;
  final encodedLimit = _isBedrockRuntimeHost(host) || _isBedrockMantleHost(host)
      ? 5 * 1000 * 1000
      : _isAnthropicHost(host) || _isVertexHost(host)
          ? maxAnthropicImageBase64Bytes
          : null;
  return encodedLimit == null ? null : (encodedLimit ~/ 4) * 3;
}

int? anthropicRequestBodyBytesForEndpoint(String? endpoint) {
  final host = _endpointHost(endpoint);
  if (host == null) return null;
  if (_isBedrockRuntimeHost(host) || _isBedrockMantleHost(host)) {
    return 20 * 1000 * 1000;
  }
  if (_isVertexHost(host)) return 30 * 1000 * 1000;
  if (host == 'api.anthropic.com') return maxAnthropicRequestBodyBytes;
  if (host == 'claude.googleapis.com' ||
      (host.startsWith('aws-external-anthropic.') &&
          host.endsWith('.api.aws')) ||
      _isFoundryHost(host)) {
    return 32 * 1000 * 1000;
  }
  return null;
}

/// OpenAI's first-party Images & Vision guide documents a 512 MB total
/// request payload limit. Compatibility endpoints may impose different caps.
int requestBodyLimitBytes(int? documentedLimitBytes) =>
    documentedLimitBytes ?? maxUnconfiguredRequestBodyBytes;

int? openAiRequestBodyBytesForEndpoint(String? endpoint) {
  final host = _endpointHost(endpoint);
  return host == 'api.openai.com' ? 512 * 1000 * 1000 : null;
}

/// OpenAI documents a 50 MB aggregate limit for file inputs in one request.
int? openAiFileInputBytesForEndpoint(String? endpoint) {
  final host = _endpointHost(endpoint);
  return host == 'api.openai.com' ? 50 * 1000 * 1000 : null;
}

/// The first-party Responses schema caps `ResponseInputImage.image_url` at
/// 20,971,520 characters. This applies to its encoded data URL string.
int? openAiResponsesImageUrlMaxLengthForEndpoint(String? endpoint) {
  final host = _endpointHost(endpoint);
  return host == 'api.openai.com' ? 20971520 : null;
}

bool _isAnthropicHost(String host) =>
    host == 'anthropic.com' ||
    host.endsWith('.anthropic.com') ||
    host == 'claude.googleapis.com';

bool _isVertexHost(String host) =>
    host == 'aiplatform.googleapis.com' ||
    host.endsWith('-aiplatform.googleapis.com') ||
    host.endsWith('.aiplatform.googleapis.com');

bool _isFoundryHost(String host) =>
    host.endsWith('.services.ai.azure.com') ||
    host.endsWith('.cognitiveservices.azure.com');

bool _isBedrockRuntimeHost(String host) =>
    (host.startsWith('bedrock-runtime.') ||
        host.startsWith('bedrock-runtime-fips.')) &&
    (host.endsWith('.amazonaws.com') || host.endsWith('.amazonaws.com.cn'));

bool _isBedrockMantleHost(String host) =>
    host.startsWith('bedrock-mantle.') && host.endsWith('.api.aws');

String? _endpointHost(String? endpoint) {
  if (endpoint == null || endpoint.trim().isEmpty) return null;
  final value = endpoint.contains('://') ? endpoint : 'https://$endpoint';
  final host = Uri.tryParse(value)?.host.toLowerCase();
  return host == null || host.isEmpty ? null : host;
}

/// Legacy callers may still use this name as a byte-size fixture. Protocols
/// intentionally do not apply it as a generic attachment limit.
@Deprecated('Use provider-specific limits such as maxAnthropicImageBytes')
const int maxAttachmentBytes = maxAnthropicImageBytes;

/// 图片发送压缩的**通用阈值**（2 MB，原始字节）。
///
/// 所有超过该值的图片在发送前都会尝试压缩；实际输入上限由已识别的
/// provider endpoint 决定。Anthropic Messages body limits vary by platform
/// (first-party 128 MB, AWS/Google Anthropic-managed and Microsoft Foundry
/// 32 MB, Bedrock 20 MB, Google-managed 30 MB).
/// base64 还会让载荷膨胀约 33%，且多轮对话每轮都会重发历史图片，
/// 所以单图目标压缩到 2MB 以内（base64 ≈ 2.7MB）：
/// 12MP 照片 ≈ q60（约 1.9MB，模型侧本来就会内部缩放），
/// 每轮可重发多张历史图片，因此 endpoint-specific request checks run
/// separately where the provider documents a request-body limit.
const int imageCompressThresholdBytes = 2 * 1024 * 1024;

/// Drafts keep the original. Compression runs against current bytes on send.
Future<bool> preCompressImageForPendingAttachment(
  Attachment att,
  Uint8List rawBytes, {
  required int maxBytes,
  String? conversationId,
  bool Function()? isStillRelevant,
}) async {
  // Directory attachments may change in another application. Compress
  // the actual bytes read at send time, never a persisted draft payload.
  return false;
}

/// Directory-backed attachments always read their current file when sent.
bool attachmentHasReadyPayload(Attachment att, {required int maxBytes}) {
  return false;
}

String? _directoryMediaType(Attachment att, Uint8List bytes) {
  if (att.fileType == 'audio') {
    try {
      // The shared detector also accepts MPEG Layer I/II sync words.
      // MP3 requires Layer III, a defined version, bitrate and sample rate.
      if (bytes.first == 0xff &&
          (bytes.length < 4 ||
              bytes[1] & 0x06 != 0x02 ||
              bytes[1] & 0x18 == 0x08 ||
              bytes[2] & 0xf0 == 0xf0 ||
              bytes[2] & 0x0c == 0x0c)) {
        return null;
      }
      return switch (detectAudioFormat(bytes)) {
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/wav',
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
  final type = lookupMimeType('', headerBytes: bytes);
  if (att.fileType != 'video') return type;
  if (type == 'audio/weba') {
    // EBML shares a signature. Inspect the DocType element in the header.
    final header = String.fromCharCodes(bytes, 0, bytes.length.clamp(0, 4096));
    if (header.contains('\x42\x82\x84webm')) return 'video/webm';
    if (header.contains('\x42\x82\x88matroska')) return 'video/x-matroska';
  } else if (type != null) {
    return type;
  }
  // Trust picker metadata for unrecognized video containers only if the
  // original integrity check still passes. Never use it to locate a file.
  return _matchesOriginal(att, bytes) ? att.mimeType : null;
}

bool _matchesOriginal(Attachment att, Uint8List bytes) =>
    att.fileSize == bytes.length &&
    att.hash.isNotEmpty &&
    AttachmentStorage.computeHash(bytes) == att.hash;

bool _matchesDocumentType(Attachment att, Uint8List bytes) {
  if (ProviderFileReferenceCache.isPdf(att)) {
    return ProviderFileReferenceCache.hasPdfHeader(bytes);
  }
  if (att.fileType != 'document' && att.fileType != 'file') return true;
  final detected = lookupMimeType('', headerBytes: bytes);
  return detected == null ||
      detected == att.mimeType.split(';').first.trim().toLowerCase() ||
      _matchesOriginal(att, bytes);
}

/// Reads the current attachment file and encodes its bytes for a provider.
///
/// **所有图片都会尽量压缩到 [maxBytes]（默认通用阈值 2MB）以内**：
/// 用户已选择的图片必须发送，base64 膨胀 33%，且多轮对话会重发历史图片，
/// 因此超过阈值的图片
/// 会在发送前自动压缩（无损优先、JPEG 渐进降级，见
/// [compressImageForSend]）。未超过阈值的图片字节原样保留（真正无损、
/// 零开销）。Compressed bytes stay request-local so later sends reread the
/// current file.
///
/// 图片载荷的实际格式（PNG/JPEG）总是通过 [AttachmentReadOutcome.mimeType]
/// 告知协议层，避免 API 收到
/// "宣称 PNG 实为 JPEG" 的不一致载荷（Anthropic 会整条 400）。
/// 无法解码或压缩无收益的图片按原字节发送；只有调用方传入实际 endpoint
/// limit 时才会返回 [AttachmentReadStatus.tooLarge]。
///
/// 读取失败返回 [AttachmentReadStatus.unreadable]。
Future<AttachmentReadOutcome> readAttachmentBase64(
  Attachment att, {
  int maxBytes = imageCompressThresholdBytes,
  int? maxAllowedBytes,
  int? maxSourceBytes,
  Uint8List? sourceBytes,
}) async {
  Uint8List? loadedBytes;
  if (att.fileType == 'image') {
    // Compression needs the full source image; cap its materialization even
    // when provider limits are larger or undocumented.
    final imageSource = await readRawAttachmentBytesBounded(
      att,
      maxBytes: minNonNull(maxSourceBytes, maxAttachmentSourceBytes),
    );
    if (imageSource.status != AttachmentReadStatus.ok) {
      return AttachmentReadOutcome(imageSource.status, null);
    }
    loadedBytes = imageSource.bytes;
  } else {
    // Non-images have no compression path. Use the provider/request limit when
    // one applies, or the local attachment-source safety limit otherwise.
    if (sourceBytes != null) {
      if (sourceBytes.isEmpty) {
        return const AttachmentReadOutcome(
          AttachmentReadStatus.unreadable,
          null,
        );
      }
      if (sourceBytes.length > maxAttachmentSourceBytes ||
          (maxAllowedBytes != null && sourceBytes.length > maxAllowedBytes)) {
        return const AttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
      }
      loadedBytes = sourceBytes;
    } else {
      final outcome = await readRawAttachmentBytesBounded(
        att,
        maxBytes: localAttachmentReadLimit(maxAllowedBytes),
      );
      if (outcome.status == AttachmentReadStatus.tooLarge) {
        return const AttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
      }
      if (outcome.status != AttachmentReadStatus.ok ||
          outcome.bytes == null ||
          outcome.bytes!.isEmpty) {
        return const AttachmentReadOutcome(
          AttachmentReadStatus.unreadable,
          null,
        );
      }
      loadedBytes = outcome.bytes;
    }
  }
  if (loadedBytes == null || loadedBytes.isEmpty) {
    return const AttachmentReadOutcome(AttachmentReadStatus.unreadable, null);
  }
  var bytes = loadedBytes;

  // 图片超过通用阈值 → 自动压缩（替代旧行为的"跳过"）
  String? mimeTypeOverride;
  if (const {'image', 'audio', 'video'}.contains(att.fileType)) {
    mimeTypeOverride = _directoryMediaType(att, bytes);
    if (mimeTypeOverride == null ||
        !mimeTypeOverride.startsWith('${att.fileType}/')) {
      return const AttachmentReadOutcome(AttachmentReadStatus.unreadable, null);
    }
  }
  if (att.fileType == 'image' && bytes.length > maxBytes) {
    final compression = await compressImageForSend(bytes, maxBytes: maxBytes);
    if (compression.decodable && compression.compressed != null) {
      bytes = compression.compressed!.bytes;
      mimeTypeOverride = compression.compressed!.mimeType;
    }
    // Respect only a limit documented by the selected provider endpoint.
    if (maxAllowedBytes != null && bytes.length > maxAllowedBytes) {
      return const AttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
    }
  } else if (maxAllowedBytes != null && bytes.length > maxAllowedBytes) {
    return const AttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
  }

  // 图片载荷的真实格式：压缩器没有产出格式的路径（缓存复用上一轮的
  // 压缩结果、无压缩收益、磁盘直读的旧数据）按魔数检测——否则 JPEG
  // 载荷会被声明成 att.mimeType（PNG），Anthropic 会整条 400。
  if (att.fileType == 'image') {
    // Never spend the request budget on unsupported replacement bytes.
    if (mimeTypeOverride == null ||
        !isSupportedImageAttachmentMimeType(mimeTypeOverride)) {
      return const AttachmentReadOutcome(AttachmentReadStatus.unreadable, null);
    }
  }

  final b64 = base64Encode(bytes);

  return AttachmentReadOutcome(
    AttachmentReadStatus.ok,
    b64,
    mimeType: mimeTypeOverride,
  );
}

/// 按魔数检测图片载荷的真实格式（PNG/JPEG）。
/// 未知格式（GIF/WebP/BMP 等）返回 null，调用方保持 [Attachment.mimeType]
/// 声明。
Future<AttachmentReadOutcome> readPreloadedAttachmentBase64(
  CurrentMessageFileInputs fileInputs,
  Attachment attachment, {
  int? maxAllowedBytes,
}) async {
  final preloaded = fileInputs.rawAttachmentOutcomes[attachment];
  if (preloaded == null) {
    return readAttachmentBase64(attachment, maxAllowedBytes: maxAllowedBytes);
  }
  fileInputs.rawAttachmentOutcomes.remove(attachment);
  if (preloaded.status != AttachmentReadStatus.ok || preloaded.bytes == null) {
    return AttachmentReadOutcome(preloaded.status, null);
  }
  return readAttachmentBase64(
    attachment,
    maxAllowedBytes: maxAllowedBytes,
    sourceBytes: preloaded.bytes,
  );
}

// Allow compression to shrink the original into the final payload budget.
// The cap still applies to each read, including historical directory files.
int _imageSourceLimit(int limit) => minNonNull(
      maxAttachmentSourceBytes,
      limit + 2 * imageCompressThresholdBytes,
    )!;

Future<AttachmentReadOutcome> readInlineImageAttachmentBase64(
  Attachment attachment,
  RequestAttachmentBudget budget, {
  int? maxImageInputBytes,
}) async {
  final maxAllowedBytes = minNonNull(
    maxImageInputBytes,
    budget.maxBase64SourceBytes(overheadBytes: 128),
  );
  if (maxAllowedBytes == 0) {
    return const AttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
  }
  return readAttachmentBase64(
    attachment,
    maxBytes: minNonNull(imageCompressThresholdBytes, maxAllowedBytes)!,
    maxAllowedBytes: maxAllowedBytes,
    maxSourceBytes: maxAllowedBytes != null
        ? _imageSourceLimit(maxAllowedBytes)
        : maxAllowedBytes,
  );
}

/// 文本类附件的扩展名列表（可从文件中读取 UTF-8 文本）。
const List<String> textAttachmentExtensions = [
  // Documentation & markup
  'txt',
  'md',
  'tex',
  'rst',
  'asciidoc',
  // Data & config
  'json',
  'csv',
  'log',
  'yaml',
  'yml',
  'xml',
  'toml',
  'ini',
  'cfg',
  'conf',
  'env',
  'properties',
  'plist',
  // Web
  'html',
  'htm',
  'css',
  'scss',
  'less',
  'svg',
  // Shell & scripts
  'sh',
  'bash',
  'zsh',
  'ps1',
  'bat',
  'cmd',
  'py',
  'js',
  'ts',
  'jsx',
  'tsx',
  'dart',
  'java',
  'cpp',
  'c',
  'h',
  'hpp',
  'rs',
  'go',
  'rb',
  'php',
  'swift',
  'kt',
  'scala',
  'r',
  'lua',
  'pl',
  'sql',
  // Git & project
  'gitignore',
  'editorconfig',
  'makefile',
  'dockerfile',
];

/// 读取文本类附件的内容，**完整返回、不截断**。
///
/// 内容要么完整发送、要么报告读取失败，绝不静默截断。 The provider
/// request path is responsible for honoring actual endpoint limits.
/// 失败返回 null。
Future<String?> readTextAttachmentContent(
  String fileName,
  String storagePath,
  int fileSize, {
  int? maxBytes,
}) async {
  try {
    final bytes = await AttachmentStorage.readFile(
      storagePath,
      maxBytes: maxBytes,
    );
    if (bytes == null || bytes.isEmpty) return null;
    return utf8.decode(bytes);
  } on AttachmentTooLargeException {
    rethrow;
  } catch (_) {
    return null;
  }
}

class TextAttachmentReadOutcome {
  const TextAttachmentReadOutcome(this.status, this.content);

  final AttachmentReadStatus status;
  final String? content;
}

/// 附件是否为文本类型（可读取内容）。
bool isTextAttachment(Attachment att) {
  final ext = att.fileName.split('.').last.toLowerCase();
  return textAttachmentExtensions.contains(ext);
}

// Directory files can change format. Validate the detected type after the
// bounded read instead of excluding them based on the old message metadata.
bool canReadImageAttachment(String mimeType) => true;

bool isSupportedImageAttachmentMimeType(String mimeType) => const {
      'image/png',
      'image/jpeg',
      'image/gif',
      'image/webp',
    }.contains(mimeType.split(';').first.trim().toLowerCase());

/// 非文本附件原始字节读取结果。
class RawAttachmentReadOutcome {
  final AttachmentReadStatus status;
  final Uint8List? bytes;

  const RawAttachmentReadOutcome(this.status, this.bytes);
}

class CurrentMessageFileInputs {
  const CurrentMessageFileInputs({
    required this.reservedBytes,
    required this.reservedBodyBytes,
    required this.reservedCurrentAttachmentBodyBytes,
    this.imageOutcomes = const {},
    this.rawAttachmentOutcomes = const {},
    this.textAttachmentOutcomes = const {},
  });

  final int reservedBytes;
  final int reservedBodyBytes;
  final int reservedCurrentAttachmentBodyBytes;
  final Map<Attachment, AttachmentReadOutcome> imageOutcomes;
  final Map<Attachment, RawAttachmentReadOutcome> rawAttachmentOutcomes;
  final Map<Attachment, TextAttachmentReadOutcome> textAttachmentOutcomes;

  TextAttachmentReadOutcome? takeTextAttachmentOutcome(Attachment attachment) {
    final outcome = textAttachmentOutcomes[attachment];
    if (outcome != null) textAttachmentOutcomes.remove(attachment);
    return outcome;
  }

  RawAttachmentReadOutcome? takeRawAttachmentOutcome(Attachment attachment) {
    final outcome = rawAttachmentOutcomes[attachment];
    if (outcome != null) rawAttachmentOutcomes.remove(attachment);
    return outcome;
  }
}

Future<TextAttachmentReadOutcome> readPreloadedTextAttachmentContent(
  CurrentMessageFileInputs fileInputs,
  Attachment attachment, {
  int? maxBytes,
}) async {
  final preloaded = fileInputs.takeTextAttachmentOutcome(attachment);
  if (preloaded != null) return preloaded;
  try {
    final content = await readTextAttachmentContent(
      attachment.fileName,
      attachment.storagePath,
      attachment.fileSize,
      maxBytes: maxBytes,
    );
    return TextAttachmentReadOutcome(
      content == null
          ? AttachmentReadStatus.unreadable
          : AttachmentReadStatus.ok,
      content,
    );
  } on AttachmentTooLargeException {
    return const TextAttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
  }
}

/// Reserves non-attachment text and small message wrappers before historical
/// media is considered, so old files cannot push fixed request content over
/// the endpoint body limit.
int fixedRequestTextBodyReserve(
  List<ChatMessage> history, {
  int currentUserMessageIndex = -1,
  String? assistantPrompt,
  String? contextSummary,
  int? toolOutputMaxChars,
  int additionalBodyBytes = 0,
  RequestContentCache? contentCache,
}) {
  // Includes a conservative per-message allowance for the serialized role,
  // content envelope, and separators; attachment/tool payloads are reserved
  // separately below.
  var bytes = 64 + (history.length * 48);
  for (var messageIndex = 0; messageIndex < history.length; messageIndex++) {
    final message = history[messageIndex];
    bytes += _jsonStringUtf8Length(
      contentCache?.contentFor(message) ?? message.content,
    );
    final reasoning = message.reasoningContent;
    if (reasoning != null) bytes += _jsonStringUtf8Length(reasoning);
    for (final section in message.reasoningSections ?? const <String>[]) {
      bytes += _jsonStringUtf8Length(section);
    }
    for (final section in message.textSections ?? const <String>[]) {
      bytes += _jsonStringUtf8Length(section);
    }
    // Text attachment content is reserved when it is read. Also reserve its
    // content-part keys and separators up front so many small text attachments
    // cannot exceed the body cap after assembly. Binary parts reserve their
    // own envelope through reserveAttachmentString.
    if (messageIndex != currentUserMessageIndex) {
      for (final attachment in message.attachments) {
        if (isTextAttachment(attachment)) {
          bytes += 128 + _jsonStringUtf8Length(attachment.fileName);
        }
      }
    }
    for (final call in message.toolCalls ?? const []) {
      // Tool calls are expanded into provider-specific JSON objects. Reserve
      // each persisted string and arguments map plus ample per-call structure
      // so an older attachment cannot crowd out a tool result on a later turn.
      bytes += 256 +
          _jsonStringUtf8Length(call.id) +
          _jsonStringUtf8Length(call.name) +
          _jsonStringUtf8Length(jsonEncode(call.arguments));
      bytes += _jsonStringUtf8Length(
        rebuildToolResultText(call, maxChars: toolOutputMaxChars),
      );
    }
  }
  if (assistantPrompt != null && assistantPrompt.trim().isNotEmpty) {
    bytes += _jsonStringUtf8Length(assistantPrompt);
  }
  if (contextSummary != null && contextSummary.trim().isNotEmpty) {
    bytes += _jsonStringUtf8Length(contextSummary) + 64;
  }
  bytes += additionalBodyBytes;
  return bytes;
}

/// Measures current-turn attachment payloads before walking history so old
/// attachments cannot consume request or file capacity needed by the latest
/// turn. Reads are bounded, and current image payloads are reused by request
/// assembly so large byte/base64 buffers are not materialized twice.
Future<CurrentMessageFileInputs> preloadCurrentMessageFileInputs(
  List<ChatMessage> history,
  int currentUserMessageIndex,
  int? maxFileInputBytes,
  int? maxRequestBodyBytes, {
  String? currentMessageText,
  int? reservedFixedBodyBytes,
  int? maxImageInputBytes,
  bool Function(Attachment)? includeAttachment,
}) async {
  if (currentUserMessageIndex < 0) {
    return const CurrentMessageFileInputs(
      reservedBytes: 0,
      reservedBodyBytes: 0,
      reservedCurrentAttachmentBodyBytes: 0,
    );
  }

  var remainingFileBytes = maxFileInputBytes ?? maxUnconfiguredFileInputBytes;
  final maxBodyBytes = maxRequestBodyBytes ?? maxUnconfiguredRequestBodyBytes;
  final currentMessageReserve = reservedFixedBodyBytes ??
      (currentMessageText == null
          ? 0
          : _jsonStringUtf8Length(currentMessageText) + 64);
  var remainingBodyBytes = currentMessageReserve >= maxBodyBytes
      ? 0
      : maxBodyBytes - currentMessageReserve;
  var reservedFileInputBytes = 0;
  var reservedCurrentAttachmentBodyBytes = 0;
  final imageOutcomes = <Attachment, AttachmentReadOutcome>{};
  final rawAttachmentOutcomes = <Attachment, RawAttachmentReadOutcome>{};
  final textAttachmentOutcomes = <Attachment, TextAttachmentReadOutcome>{};
  for (final attachment in history[currentUserMessageIndex].attachments) {
    if (includeAttachment != null && !includeAttachment(attachment)) {
      continue;
    }
    if (isTextAttachment(attachment)) {
      String? text;
      try {
        text = await readTextAttachmentContent(
          attachment.fileName,
          attachment.storagePath,
          attachment.fileSize,
          maxBytes: minNonNull(maxAttachmentSourceBytes, remainingBodyBytes),
        );
      } on AttachmentTooLargeException {
        textAttachmentOutcomes[attachment] = const TextAttachmentReadOutcome(
          AttachmentReadStatus.tooLarge,
          null,
        );
        remainingBodyBytes = 0;
        continue;
      }
      textAttachmentOutcomes[attachment] = TextAttachmentReadOutcome(
        text == null
            ? AttachmentReadStatus.unreadable
            : AttachmentReadStatus.ok,
        text,
      );
      if (text != null) {
        final renderedText = '以下为文件 ${attachment.fileName} 的内容:\n$text';
        // Protect the rendered text and its JSON content-part envelope as one
        // current-turn payload so history cannot consume either portion.
        final bodyBytes = _jsonStringUtf8Length(renderedText) + 128;
        reservedCurrentAttachmentBodyBytes +=
            bodyBytes.clamp(0, remainingBodyBytes).toInt();
        remainingBodyBytes = bodyBytes >= remainingBodyBytes
            ? 0
            : remainingBodyBytes - bodyBytes;
      }
      continue;
    }
    if (attachment.fileType == 'image') {
      final imageBodyCapacity =
          remainingBodyBytes <= 192 ? 0 : ((remainingBodyBytes - 192) * 3) ~/ 4;
      final imageLimit = minNonNull(maxImageInputBytes, imageBodyCapacity);
      if (imageLimit == 0) {
        imageOutcomes[attachment] = const AttachmentReadOutcome(
          AttachmentReadStatus.tooLarge,
          null,
        );
        remainingBodyBytes = 0;
        continue;
      }
      final outcome = await readAttachmentBase64(
        attachment,
        maxBytes: minNonNull(imageCompressThresholdBytes, imageLimit)!,
        maxAllowedBytes: imageLimit,
        maxSourceBytes: _imageSourceLimit(imageLimit!),
      );
      imageOutcomes[attachment] = outcome;
      if (outcome.status == AttachmentReadStatus.ok && outcome.base64 != null) {
        final bodyBytes = outcome.base64!.length +
            192 +
            _jsonStringUtf8Length(outcome.mimeType ?? attachment.mimeType);
        reservedCurrentAttachmentBodyBytes +=
            bodyBytes.clamp(0, remainingBodyBytes).toInt();
        remainingBodyBytes = bodyBytes >= remainingBodyBytes
            ? 0
            : remainingBodyBytes - bodyBytes;
      } else if (outcome.status == AttachmentReadStatus.tooLarge) {
        remainingBodyBytes = 0;
      }
      continue;
    }
    final isFileInput = attachment.fileType != 'image' &&
        attachment.fileType != 'audio' &&
        attachment.fileType != 'video';
    final maxSourceBytes = minNonNull(
      maxAttachmentSourceBytes,
      minNonNull(
        (remainingBodyBytes * 3) ~/ 4,
        isFileInput ? remainingFileBytes : null,
      ),
    );
    final outcome = await readRawAttachmentBytesBounded(
      attachment,
      maxBytes: maxSourceBytes,
    );
    rawAttachmentOutcomes[attachment] = outcome;
    final bytes = outcome.bytes;
    if (outcome.status == AttachmentReadStatus.ok &&
        bytes != null &&
        bytes.isNotEmpty) {
      final encodedLength = ((bytes.length + 2) ~/ 3) * 4;
      final bodyBytes = encodedLength +
          192 + // data URI and JSON structure.
          _jsonStringUtf8Length(attachment.fileName) +
          _jsonStringUtf8Length(attachment.mimeType);
      reservedCurrentAttachmentBodyBytes +=
          bodyBytes.clamp(0, remainingBodyBytes).toInt();
      if (isFileInput) reservedFileInputBytes += bytes.length;
      remainingBodyBytes =
          bodyBytes >= remainingBodyBytes ? 0 : remainingBodyBytes - bodyBytes;
      if (isFileInput) {
        remainingFileBytes = bytes.length >= remainingFileBytes
            ? 0
            : remainingFileBytes - bytes.length;
      }
    } else if (outcome.status == AttachmentReadStatus.tooLarge) {
      // The current attachment may still be compressible, but older payloads
      // should not consume any space while it is retried during serialization.
      remainingBodyBytes = 0;
      if (isFileInput) remainingFileBytes = 0;
    }
  }
  return CurrentMessageFileInputs(
    reservedBytes: reservedFileInputBytes,
    reservedBodyBytes: maxBodyBytes - remainingBodyBytes,
    reservedCurrentAttachmentBodyBytes: reservedCurrentAttachmentBodyBytes,
    imageOutcomes: imageOutcomes,
    rawAttachmentOutcomes: rawAttachmentOutcomes,
    textAttachmentOutcomes: textAttachmentOutcomes,
  );
}

Future<RawAttachmentReadOutcome> readRawAttachmentBytesBounded(
  Attachment att, {
  int? maxBytes,
}) async {
  try {
    final attachmentOverride =
        AttachmentStorage.readAttachmentBytesOverrideForTesting;
    if (attachmentOverride != null &&
        att.base64Data != null &&
        !att.missingOriginal) {
      final bytes = await attachmentOverride(att, maxBytes: maxBytes);
      if (bytes != null) {
        if (maxBytes != null && bytes.length > maxBytes) {
          throw AttachmentTooLargeException(maxBytes);
        }
        return RawAttachmentReadOutcome(AttachmentReadStatus.ok, bytes);
      }
    }
    final bytes = await AttachmentStorage.readFile(
      att.storagePath,
      maxBytes: maxBytes,
    );
    if (bytes == null ||
        (!AttachmentStorage.hasReadOverrideForTesting &&
            !_matchesDocumentType(att, bytes))) {
      return const RawAttachmentReadOutcome(
        AttachmentReadStatus.unreadable,
        null,
      );
    }
    return RawAttachmentReadOutcome(AttachmentReadStatus.ok, bytes);
  } on AttachmentTooLargeException {
    return const RawAttachmentReadOutcome(AttachmentReadStatus.tooLarge, null);
  } catch (e) {
    // 瞬时 IO 异常（权限、磁盘满等）：走占位降级，
    // 不让整次发送失败。
    debugPrint('[ChatProtocol] 附件原始字节读取失败: ${att.fileName}: $e');
    return const RawAttachmentReadOutcome(
      AttachmentReadStatus.unreadable,
      null,
    );
  }
}

/// 读取非文本附件的原始字节（用于其他 provider 的文档处理）。
/// 返回 null 表示无法读取。
Future<Uint8List?> readRawAttachmentBytes(Attachment att) async {
  final outcome = await readRawAttachmentBytesBounded(att);
  return outcome.bytes;
}

// ============================================================================
// 中立工具调用 / 结果辅助（历史重建用）
// ============================================================================

/// 渲染截断工具结果（发送给模型用）。
///
/// 工具结果保留完整，只在**发送给模型时**按设置截断。
///
/// [maxChars] 为**字符数**上限（用户配置的单位是字符，非 token/字节；
/// 对齐 [AssistantSettings.maxToolOutputChars] 的语义）。
/// - null / 缺省 = 使用默认上限 [kToolOutputMaxChars]（5000 字符）；
/// - <= 0 = 不截断（助手关闭了截断开关，完整发送存储结果）。
///
/// 截断实现（[truncateByChars]）位于 context_manager（估算侧与发送侧
/// 共用，见其注释——token 估算与真实发送文本必须一致）。
String truncateToolOutput(String text, {int? maxChars}) {
  final limit = maxChars ?? kToolOutputMaxChars;
  if (limit <= 0) return text;
  // 按字符截断（非字节），并回退到完整字符边界（不劈代理对）。
  return text.runes.length > limit
      ? '${truncateByChars(text, limit)}$kToolOutputTruncatedSuffix'
      : text;
}

/// 解析历史中单个工具结果的重建文本。
///
/// - 已压缩（compactedAt）：占位符（压缩结果占位语义，
///   数据仍保留，仅发送时替换）
/// - 完成且有结果：原文（渲染截断，[maxChars] 语义同 [truncateToolOutput]）
/// - 未完成/失败/结果缺失：中断占位（OpenAI/Anthropic 都要求
///   每个工具调用有配对结果，否则下一轮请求报错）
String rebuildToolResultText(ToolCallData tc, {int? maxChars}) {
  if (tc.compactedAt != null) {
    return kCompactedToolResultPlaceholder;
  }
  if (tc.status == ToolCallStatus.completed && tc.result != null) {
    return truncateToolOutput(tc.result!, maxChars: maxChars);
  }
  return kInterruptedToolResultPlaceholder;
}

// ============================================================================
// 抽象协议
// ============================================================================

abstract class ChatProtocol {
  /// 协议名称：'openai' | 'anthropic' | 'responses'
  String get name;

  /// 将中立历史构建为 API 请求消息。
  ///
  /// [assistantPrompt] 为对话助手的系统提示词（OpenAI 协议会将其作为
  /// system 消息前置；Anthropic 协议放入 [ProtocolRequest.system]）。
  ///
  /// [contextSummary] 为上下文压缩产生的锚定摘要（对话被压缩过时传入），
  /// 以 system 级内容注入（OpenAI：附加 system 消息；Anthropic：system 拼接）。
  ///
  /// [toolOutputMaxChars] 为历史重建时工具结果的渲染截断上限（字符数）：
  /// null = 默认上限（[kToolOutputMaxChars]），<= 0 = 不截断。
  /// 由 ChatService 按助手设置计算后传入，保证重建与实时工具循环一致。
  Future<ProtocolRequest> buildRequest({
    required List<ChatMessage> history,
    String? assistantPrompt,
    String? contextSummary,
    int? toolOutputMaxChars,
    int? maxImageInputBytes,
    int? maxImageUrlLength,
    int? maxRequestBodyBytes,
    int? maxFileInputBytes,
    int reservedAdditionalBodyBytes = 0,
    RequestContentCache? contentCache,
    Map<String, String> providerFileReferences = const {},
  });

  /// 将工具定义转换为协议要求的 JSON 数组。
  List<Map<String, dynamic>> toolDefsToJson(List<ToolDefinition> tools);

  /// 构建携带工具调用（及可选推理内容）的助手消息，用于工具循环链。
  ///
  /// [content] 当前轮累计的可见文本；[roundReasoning] 当前轮推理文本；
  /// [thinkingSignature] Anthropic extended thinking 签名（仅 anthropic 使用）。
  List<Map<String, dynamic>> buildAssistantChainMessage({
    required String content,
    required List<NeutralToolCall> toolCalls,
    String? roundReasoning,
    String? thinkingSignature,
  });

  /// 构建工具结果消息，紧跟在助手消息之后。
  ///
  /// [toolOutputMaxChars] 语义同 [buildRequest]（截断上限，字符数）。
  List<Map<String, dynamic>> buildToolResultMessages(
    List<ToolCallResult> results, {
    int? toolOutputMaxChars,
  });
}

/// 根据端点类型创建协议实例。
///
/// [endpointType] 取值 'anthropic'、'responses' 或 'openai'（默认）。
ChatProtocol createChatProtocol(String endpointType) {
  if (endpointType == 'anthropic') return const AnthropicProtocol();
  if (endpointType == 'responses') return const ResponsesProtocol();
  return const OpenAIProtocol();
}

/// 计算有效端点类型：模型覆盖 > 供应商 > 'openai'。
///
/// 旧配置（没有 endpointType 字段）天然落到 'openai'，即数据迁移的默认路径。
String effectiveEndpointType(
  String? modelEndpointType,
  String? providerEndpointType,
) {
  if (modelEndpointType != null && modelEndpointType.isNotEmpty) {
    return modelEndpointType;
  }
  if (providerEndpointType != null && providerEndpointType.isNotEmpty) {
    return providerEndpointType;
  }
  return 'openai';
}
