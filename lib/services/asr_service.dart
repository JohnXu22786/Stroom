import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import '../l10n/app_localizations.dart';
import '../providers/chat_api_provider.dart';
import '../providers/provider_config.dart';
import '../utils/audio_codecs.dart';
import '../utils/audio_chunker.dart';
import '../utils/cancellable_compute.dart';
import '../utils/audio_utils.dart';
import '../utils/format_file_size.dart';
import '../utils/http_timeout.dart';
import 'provider_credential_resolution.dart';
import 'app_log_service.dart';
import 'operation_log.dart';

// Formati supportati dal Whisper API (OpenAI-compatible).
const _asrSupportedFormats = {
  'flac',
  'mp3',
  'mp4',
  'mpeg',
  'mpga',
  'm4a',
  'ogg',
  'opus',
  'wav',
  'webm',
};

void _throwIfAsrCancelled(CancelToken? cancelToken) {
  final cancelError = cancelToken?.cancelError;
  if (cancelError != null) throw cancelError;
}

class _AsrCompressionRequest {
  final IsolateTransferableBytes wavBytes;
  final String compression;

  const _AsrCompressionRequest(this.wavBytes, this.compression);
}

(Uint8List, String) _encodeWavCompressionInBackground(
  _AsrCompressionRequest request,
) {
  final wavBytes = request.wavBytes.materialize();
  final info = parseWavHeader(wavBytes);
  var samples = readPcmSamplesFloat(wavBytes, info);
  if (info.numChannels > 1) {
    final mono = Float64List(samples.length ~/ info.numChannels);
    for (var index = 0; index < mono.length; index++) {
      var sum = 0.0;
      for (var channel = 0; channel < info.numChannels; channel++) {
        sum += samples[index * info.numChannels + channel];
      }
      mono[index] = sum / info.numChannels;
    }
    samples = mono;
  }
  final pcm = Int16List(samples.length);
  for (var index = 0; index < samples.length; index++) {
    pcm[index] = (samples[index] * 32767).round().clamp(-32768, 32767);
  }
  if (request.compression == 'adpcm') {
    return (
      adpcmToWav(
        encodeAdpcm(pcm, AdpcmConfig()),
        sampleRate: info.sampleRate,
        sampleCount: pcm.length,
      ),
      'wav',
    );
  }
  return (encodeFlac(pcm, sampleRate: info.sampleRate), 'flac');
}

/// Stable identity for a complete chunk layout, shared with retry scheduling
/// when a legacy checkpoint is migrated to this plan.
String fingerprintAsrChunkPlan(
  List<({double startSeconds, double endSeconds})> chunks,
) {
  final encodedPlan = jsonEncode([
    for (var index = 0; index < chunks.length; index++)
      [index, chunks[index].startSeconds, chunks[index].endSeconds],
  ]);
  return sha256.convert(utf8.encode(encodedPlan)).toString();
}

bool _matchesCompleteLegacyChunkPlan(
  Iterable<AsrChunkResult> priorChunks,
  List<({double startSeconds, double endSeconds})> expectedPlan,
) {
  final chunks = priorChunks.toList();
  if (chunks.length != expectedPlan.length) return false;
  final byIndex = <int, AsrChunkResult>{};
  for (final chunk in chunks) {
    if (chunk.planFingerprint != null ||
        chunk.totalChunks != expectedPlan.length ||
        chunk.index < 0 ||
        chunk.index >= expectedPlan.length ||
        byIndex.containsKey(chunk.index)) {
      return false;
    }
    byIndex[chunk.index] = chunk;
  }
  for (var index = 0; index < expectedPlan.length; index++) {
    final chunk = byIndex[index];
    final expected = expectedPlan[index];
    if (chunk == null ||
        chunk.startSeconds != expected.startSeconds ||
        chunk.endSeconds != expected.endSeconds) {
      return false;
    }
  }
  return true;
}

// ============================================================================
// Audio Upload Method
// ============================================================================

/// How the audio data is sent to the transcription API.
///
/// Different OpenAI-compatible providers support different upload methods:
/// - [multipart]: Standard `multipart/form-data` with binary file field.
///   Works with all providers. Limited by each provider's file size cap.
/// - [base64Json]: Base64-encode the audio and send as JSON body.
///   Bypasses multipart size limits on some providers (e.g., OpenRouter).
/// - [url]: Pass a public HTTPS URL instead of file bytes. The provider
///   downloads the audio server-side. Supports the largest files (e.g.,
///   Together AI up to 1 GB, Groq up to 100 MB).
enum AudioUploadMethod {
  /// Standard multipart/form-data upload (most compatible).
  multipart,

  /// Base64-encoded audio in JSON body.
  base64Json,

  /// Pass a public URL for the provider to download.
  url,
}

// ============================================================================
// ASR Config
// ============================================================================

/// Configuration for an OpenAI-compatible Automatic Speech Recognition (ASR)
/// service using the Whisper API.
///
/// The user provides the full endpoint URL (e.g. https://api.openai.com/v1/audio/transcriptions),
/// which is used directly without appending any path.
///
/// [uploadMethod] selects the HTTP format used to send audio.
/// [maxFileSizeBytes] is the source-file fallback threshold and maximum full
/// request-body size for file-based upload methods (multipart, base64Json).
/// The final body includes multipart fields/boundaries or Base64 JSON overhead.
/// It does NOT apply to URL.
class AsrConfig {
  final String model;
  final String apiKey;
  final String host;
  final String? credentialRef;
  final String? credentialOrigin;
  final String? credentialConnector;
  final String? credentialOwnerType;
  final String? language;

  /// Type-specific config (language, responseFormat, temperature, etc.)
  final Map<String, dynamic> typeConfig;

  /// Custom parameters that the user defined
  final List<CustomParam> customParams;

  /// How to send the audio file to the API.
  final AudioUploadMethod uploadMethod;

  /// Source-file fallback threshold and maximum request-body size in bytes.
  ///
  /// The final multipart or Base64 JSON body must fit this limit. Defaults to
  /// 25 MB (26,214,400 bytes), matching OpenAI's audio API limit.
  /// Set to a higher value for providers that support larger files.
  /// Does NOT apply to [AudioUploadMethod.url].
  final int maxFileSizeBytes;

  /// Preprocessing method: 'none' or 'resampleMono'.
  /// 'resampleMono' resamples to 16kHz and mixes to mono for size reduction.
  final String preprocessing;

  /// Chunking method: 'none', 'silence', 'fixedDuration', or 'fixedSize'.
  final String chunking;

  /// Compression codec: 'none', 'adpcm' (wrapped in a WAV container),
  /// or 'flac'. 'opus'/'mp3' are not supported (experimental encoders
  /// produce undecodable output).
  final String compression;

  /// Fallback strategy when file exceeds [maxFileSizeBytes]:
  /// - 'none': reject immediately
  /// - 'specific': try base64 JSON (bypasses multipart size caps on some
  ///   providers; URL needs a public link, multipart doesn't help an
  ///   over-limit file)
  /// - 'generic': apply preprocessing → compression → chunking → re-upload
  /// - 'all': try specific first, then generic
  final String fallbackMethod;

  /// Default max file size for OpenAI-compatible audio APIs.
  static const int defaultMaxAudioFileSizeBytes = 25 * 1024 * 1024;

  const AsrConfig({
    this.model = 'whisper-1',
    required this.apiKey,
    required this.host,
    this.credentialRef,
    this.credentialOrigin,
    this.credentialConnector,
    this.credentialOwnerType,
    this.language,
    this.typeConfig = const {},
    this.customParams = const [],
    this.uploadMethod = AudioUploadMethod.multipart,
    this.maxFileSizeBytes = defaultMaxAudioFileSizeBytes,
    this.preprocessing = 'none',
    this.chunking = 'none',
    this.compression = 'none',
    this.fallbackMethod = 'none',
  });

  /// Returns the host without a trailing slash.
  String get normalizedHost {
    var h = host.trim();
    while (h.endsWith('/')) {
      h = h.substring(0, h.length - 1);
    }
    return h;
  }

  /// The full transcription endpoint URL.
  String get transcribeUrl => normalizedHost;

  /// Get the effective language from typeConfig, falling back to the
  /// legacy `language` field for backward compatibility.
  String? get effectiveLanguage {
    if (typeConfig['enableLanguage'] == true &&
        typeConfig.containsKey('language')) {
      final lang = typeConfig['language'] as String?;
      if (lang != null && lang.isNotEmpty) return lang;
    }
    return language;
  }

  AsrConfig copyWith({
    String? model,
    String? apiKey,
    String? host,
    String? credentialRef,
    String? credentialOrigin,
    String? credentialConnector,
    String? credentialOwnerType,
    String? language,
    Map<String, dynamic>? typeConfig,
    List<CustomParam>? customParams,
    AudioUploadMethod? uploadMethod,
    int? maxFileSizeBytes,
    String? preprocessing,
    String? chunking,
    String? compression,
    String? fallbackMethod,
  }) =>
      AsrConfig(
        model: model ?? this.model,
        apiKey: apiKey ?? this.apiKey,
        host: host ?? this.host,
        credentialRef: credentialRef ?? this.credentialRef,
        credentialOrigin: credentialOrigin ?? this.credentialOrigin,
        credentialConnector: credentialConnector ?? this.credentialConnector,
        credentialOwnerType: credentialOwnerType ?? this.credentialOwnerType,
        language: language ?? this.language,
        typeConfig: typeConfig ?? this.typeConfig,
        customParams: customParams ?? this.customParams,
        uploadMethod: uploadMethod ?? this.uploadMethod,
        maxFileSizeBytes: maxFileSizeBytes ?? this.maxFileSizeBytes,
        preprocessing: preprocessing ?? this.preprocessing,
        chunking: chunking ?? this.chunking,
        compression: compression ?? this.compression,
        fallbackMethod: fallbackMethod ?? this.fallbackMethod,
      );
}

// ============================================================================
// ASR Result
// ============================================================================

/// The result of an ASR transcription operation.
class AsrTranscriptSegment {
  /// Segment start time in seconds, when supplied by the API.
  final double? startSeconds;

  /// Segment end time in seconds, when supplied by the API.
  final double? endSeconds;

  final String text;

  const AsrTranscriptSegment({
    this.startSeconds,
    this.endSeconds,
    required this.text,
  });

  Map<String, dynamic> toMap() => {
        if (startSeconds != null) 'startSeconds': startSeconds,
        if (endSeconds != null) 'endSeconds': endSeconds,
        'text': text,
      };

  factory AsrTranscriptSegment.fromMap(Map<String, dynamic> map) =>
      AsrTranscriptSegment(
        startSeconds: (map['startSeconds'] as num?)?.toDouble(),
        endSeconds: (map['endSeconds'] as num?)?.toDouble(),
        text: map['text'] as String? ?? '',
      );
}

class AsrResult {
  final String text;
  final int processingTimeMs;
  final String? subtitle;
  final String outputFormat;
  final List<AsrTranscriptSegment>? segments;
  final List<AsrTranscriptSegment>? words;
  final List<AsrChunkResult>? chunks;

  const AsrResult({
    required this.text,
    this.processingTimeMs = 0,
    this.subtitle,
    this.outputFormat = 'txt',
    this.segments,
    this.words,
    this.chunks,
  });
}

enum AsrRequestPhase {
  uploading,
  waiting,
  receiving,
  responseReceived,
  chunkCompleted,
}

/// A request event tied to bytes actually sent, bytes actually received, or
/// a chunk/response that the service has finished processing.
class AsrRequestProgress {
  final AsrRequestPhase phase;
  final int chunkIndex;
  final int chunkCount;
  final int sentBytes;
  final int totalSendBytes;
  final int receivedBytes;
  final int totalReceiveBytes;
  final int elapsedMs;
  final int phaseElapsedMs;
  final int completedRequestCount;
  final int completedChunkCount;

  const AsrRequestProgress({
    required this.phase,
    this.chunkIndex = 1,
    this.chunkCount = 1,
    this.sentBytes = 0,
    this.totalSendBytes = 0,
    this.receivedBytes = 0,
    this.totalReceiveBytes = 0,
    this.elapsedMs = 0,
    this.phaseElapsedMs = 0,
    this.completedRequestCount = 0,
    this.completedChunkCount = 0,
  });
}

dynamic _sanitizeAsrDiagnosticValue(dynamic value, String apiKey) {
  bool isSensitiveField(String? field) {
    if (field == null) return false;
    final normalized = field.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return const {
          'authorization',
          'setcookie',
          'cookie',
          'token',
          'secret',
          'credential',
          'apikey',
          'audio',
          'audiodata',
          'base64',
          'payload',
          'data',
          'raw',
        }.contains(normalized) ||
        normalized.endsWith('apikey') ||
        normalized.endsWith('token') ||
        normalized.endsWith('secret') ||
        normalized.endsWith('credential') ||
        normalized.endsWith('base64') ||
        normalized.endsWith('payload') ||
        normalized.startsWith('audio');
  }

  dynamic sanitize(dynamic item, {String? field}) {
    if (field?.toLowerCase() == 'file') {
      if (item is String) {
        final value = item.trim();
        final isPublicFileReference =
            value.startsWith('http://') || value.startsWith('https://');
        final isFileMetadata = RegExp(
          r'^audio\.(?:wav|mp3|m4a|ogg|webm|flac|aac|opus|mp4|mpeg|mpga)(?: \([0-9]+ (?:encoded )?bytes(?:, (?:base64|[a-z0-9.+-]+/[a-z0-9.+-]+))?\))?$',
          caseSensitive: false,
        ).hasMatch(value);
        if (isPublicFileReference || isFileMetadata) {
          return isPublicFileReference
              ? sanitizeAsrDiagnostic(value, apiKey: apiKey)
              : value;
        }
      }
      return '[PAYLOAD REDACTED]';
    }
    if (isSensitiveField(field)) return '[PAYLOAD REDACTED]';
    if (item is String) {
      return sanitizeAsrDiagnostic(item, apiKey: apiKey);
    }
    if (item is Map) {
      return {
        for (final entry in item.entries)
          entry.key.toString(): sanitize(
            entry.value,
            field: entry.key.toString(),
          ),
      };
    }
    if (item is List) {
      return item.map((value) => sanitize(value, field: field)).toList();
    }
    return item;
  }

  return sanitize(value);
}

Map<String, List<String>> _sanitizeAsrDiagnosticHeaders(
  Map<String, List<String>> headers,
  String apiKey,
) {
  final safeHeaders = <String, List<String>>{};
  for (final entry in headers.entries) {
    final sanitizedMap =
        _sanitizeAsrDiagnosticValue({entry.key: entry.value}, apiKey) as Map;
    final value = sanitizedMap[entry.key];
    safeHeaders[entry.key] = value is List
        ? value.map((item) => item.toString()).toList()
        : [value?.toString() ?? ''];
  }
  return safeHeaders;
}

String _sanitizeAsrDiagnosticText(String value, {String? apiKey}) {
  try {
    final decoded = jsonDecode(value);
    if (decoded is List) return '[PAYLOAD REDACTED]';
    if (decoded is Map) {
      return jsonEncode(_sanitizeAsrDiagnosticValue(decoded, apiKey ?? ''));
    }
  } on FormatException {
    // Non-JSON provider bodies are scrubbed as ordinary text below.
  }
  return sanitizeAsrDiagnostic(value, apiKey: apiKey);
}

typedef AsrProgressCallback = void Function(AsrRequestProgress progress);
typedef AsrChunkResultCallback = Future<void> Function(AsrChunkResult result);

enum AsrFailureCategory {
  authentication,
  rateLimit,
  sizeLimit,
  network,
  responseParsing,
  localProcessing,
  provider,
  unknown,
}

enum AsrFailureStage {
  preprocessing,
  encoding,
  validation,
  request,
  uploading,
  waiting,
  receiving,
  response,
  parsing,
  storage,
}

/// Safe, actionable failure details for task and log diagnostics.
class AsrFailureDiagnostic implements Exception {
  final AsrFailureCategory category;
  final AsrFailureStage stage;
  final int? chunkIndex;
  final int? chunkCount;
  final String message;
  final bool hasNetworkFailurePrefix;

  const AsrFailureDiagnostic({
    required this.category,
    required this.stage,
    required this.message,
    this.chunkIndex,
    this.chunkCount,
    this.hasNetworkFailurePrefix = false,
  });

  factory AsrFailureDiagnostic.fromError(
    Object error, {
    required AsrFailureStage stage,
    int? chunkIndex,
    int? chunkCount,
    int? statusCode,
    String? apiKey,
  }) {
    if (error is AsrFailureDiagnostic) {
      return AsrFailureDiagnostic(
        category: error.category,
        stage: error.stage,
        chunkIndex: chunkIndex ?? error.chunkIndex,
        chunkCount: chunkCount ?? error.chunkCount,
        message: error.message,
        hasNetworkFailurePrefix: error.hasNetworkFailurePrefix,
      );
    }
    final dioError = error is DioException ? error : null;
    final status = statusCode ?? dioError?.response?.statusCode;
    final responseData = dioError?.response?.data;
    final rawMessage = responseData == null
        ? error.toString()
        : responseData is String
            ? _sanitizeAsrDiagnosticText(responseData, apiKey: apiKey)
            : responseData is List
                ? '[PAYLOAD REDACTED]'
                : _sanitizeAsrDiagnosticValue(responseData, apiKey ?? '')
                    .toString();
    final messageLower = rawMessage.toLowerCase();
    final category = switch (status) {
      401 || 403 => AsrFailureCategory.authentication,
      413 => AsrFailureCategory.sizeLimit,
      429 => AsrFailureCategory.rateLimit,
      _ when error is _AsrUploadSizeLimitException =>
        AsrFailureCategory.sizeLimit,
      _ when error is _AsrPreDispatchException =>
        AsrFailureCategory.localProcessing,
      _ when dioError != null && _isNetworkFailure(dioError) =>
        AsrFailureCategory.network,
      _
          when dioError != null &&
              _isInvalidHttpClientEndpointArgumentError(dioError) =>
        AsrFailureCategory.localProcessing,
      _
          when messageLower.contains('invalid api key') ||
              messageLower.contains('authentication') ||
              messageLower.contains('unauthorized') =>
        AsrFailureCategory.authentication,
      _
          when messageLower.contains('rate limit') ||
              messageLower.contains('too many requests') ||
              messageLower.contains('rate_limit') =>
        AsrFailureCategory.rateLimit,
      _
          when messageLower.contains('too large') ||
              messageLower.contains('file size') ||
              messageLower.contains('payload too large') =>
        AsrFailureCategory.sizeLimit,
      _ when error is _AsrProviderErrorResponseException =>
        AsrFailureCategory.provider,
      _ when stage == AsrFailureStage.parsing =>
        AsrFailureCategory.responseParsing,
      _
          when stage == AsrFailureStage.preprocessing ||
              stage == AsrFailureStage.encoding ||
              stage == AsrFailureStage.validation ||
              stage == AsrFailureStage.storage =>
        AsrFailureCategory.localProcessing,
      _ when status != null && status >= 400 => AsrFailureCategory.provider,
      _ when dioError == null && stage == AsrFailureStage.request =>
        AsrFailureCategory.localProcessing,
      _ => AsrFailureCategory.unknown,
    };
    final safeMessage = status == null
        ? dioError != null && _isNetworkFailure(dioError)
            ? '请求失败: $rawMessage'
            : rawMessage
        : 'HTTP $status: $rawMessage';
    return AsrFailureDiagnostic(
      category: category,
      stage: stage,
      chunkIndex: chunkIndex,
      chunkCount: chunkCount,
      message: sanitizeAsrDiagnostic(safeMessage, apiKey: apiKey),
      hasNetworkFailurePrefix:
          status == null && dioError != null && _isNetworkFailure(dioError),
    );
  }

  @override
  String toString() {
    final chunk = chunkIndex == null
        ? ''
        : ' chunk $chunkIndex${chunkCount == null ? '' : '/$chunkCount'}';
    return 'ASR ${category.name} at ${stage.name}$chunk: $message';
  }

  String localizedString(AppLocalizations strings) {
    final localizedCategory = switch (category) {
      AsrFailureCategory.authentication =>
        strings.asrFailureCategoryAuthentication,
      AsrFailureCategory.rateLimit => strings.asrFailureCategoryRateLimit,
      AsrFailureCategory.sizeLimit => strings.asrFailureCategorySizeLimit,
      AsrFailureCategory.network => strings.asrFailureCategoryNetwork,
      AsrFailureCategory.responseParsing =>
        strings.asrFailureCategoryResponseParsing,
      AsrFailureCategory.localProcessing =>
        strings.asrFailureCategoryLocalProcessing,
      AsrFailureCategory.provider => strings.asrFailureCategoryProvider,
      AsrFailureCategory.unknown => strings.asrFailureCategoryUnknown,
    };
    final localizedStage = switch (stage) {
      AsrFailureStage.preprocessing => strings.asrFailureStagePreprocessing,
      AsrFailureStage.encoding => strings.asrFailureStageEncoding,
      AsrFailureStage.validation => strings.asrFailureStageValidation,
      AsrFailureStage.request => strings.asrFailureStageRequest,
      AsrFailureStage.uploading => strings.asrFailureStageUploading,
      AsrFailureStage.waiting => strings.asrFailureStageWaiting,
      AsrFailureStage.receiving => strings.asrFailureStageReceiving,
      AsrFailureStage.response => strings.asrFailureStageResponse,
      AsrFailureStage.parsing => strings.asrFailureStageParsing,
      AsrFailureStage.storage => strings.asrFailureStageStorage,
    };
    final chunk = chunkIndex == null
        ? ''
        : chunkCount == null
            ? strings.asrFailureChunkIndex(chunkIndex!)
            : strings.asrFailureChunkPosition(chunkIndex!, chunkCount!);
    const networkPrefix = '请求失败: ';
    final localizedMessage =
        hasNetworkFailurePrefix && message.startsWith(networkPrefix)
            ? strings.asrFailureRequestFailed(
                message.substring(networkPrefix.length),
              )
            : message;
    return strings.asrFailureDiagnosticFormat(
      localizedCategory,
      localizedStage,
      chunk,
      localizedMessage,
    );
  }
}

bool _isNetworkFailure(DioException error) => switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError ||
      DioExceptionType.badCertificate =>
        true,
      DioExceptionType.unknown => _isWrappedNetworkFailure(error.error),
      _ => false,
    };

bool _isWrappedNetworkFailure(Object? cause) {
  if (cause == null) return false;
  final description = '$cause'.toLowerCase();
  return cause.runtimeType.toString() == 'SocketException' ||
      description.contains('socketexception') ||
      description.contains('handshakeexception') ||
      description.contains('connection reset') ||
      description.contains('connection refused') ||
      description.contains('network is unreachable') ||
      description.contains('no route to host') ||
      description.contains('failed host lookup');
}

/// Removes credentials, signed links, and long encoded payloads before an
/// error can enter a log, task error, or persisted diagnostic.
String sanitizeAsrDiagnostic(String value, {String? apiKey}) {
  var safe = value;
  if (apiKey != null && apiKey.isNotEmpty) {
    final apiKeyPattern = apiKey.length >= 4
        ? RegExp.escape(apiKey)
        : '(?<![A-Za-z0-9_-])${RegExp.escape(apiKey)}(?![A-Za-z0-9_-])';
    safe = safe.replaceAll(
      RegExp(apiKeyPattern),
      '[REDACTED]',
    );
  }
  safe = safe.replaceAll(
    RegExp(r'Bearer\s+[^\s,;]+', caseSensitive: false),
    'Bearer [REDACTED]',
  );
  safe = safe.replaceAllMapped(
    RegExp(
      r'((?:x-)?(?:api[_-]?key|authorization|access[_-]?token|token|'
      r'client[_-]?secret|secret|credential|password)\s*[:=]\s*)'
      r'[^\s,;]+',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)}[REDACTED]',
  );
  safe = safe.replaceAllMapped(
    RegExp(
      r'(/[A-Za-z0-9._~-]+/(?:api[_-]?key|token|secret|credential)/)[^/\s]+',
      caseSensitive: false,
    ),
    (match) => '${match.group(1)}[REDACTED]',
  );
  final safeCredentialPaths = <String>[];
  safe = safe.replaceAllMapped(
    RegExp(
      r'(?<!\S)(/[A-Za-z0-9._~-]+/(?:api[_-]?key|token|secret|credential))(?=/|\s|$)',
      caseSensitive: false,
    ),
    (match) {
      final marker = '\u0001${safeCredentialPaths.length}\u0001';
      safeCredentialPaths.add(match.group(1)!);
      return marker;
    },
  );
  final urls = <String>[];
  safe = safe.replaceAllMapped(RegExp(r"""https?://[^\s<>"']+"""), (match) {
    final uri = Uri.tryParse(match.group(0)!);
    if (uri == null) return '[URL REDACTED]';
    const azureSasParameters = {
      'sig',
      'se',
      'sp',
      'sv',
      'sr',
      'st',
      'spr',
      'si',
      'skoid',
      'sktid',
      'skt',
      'ske',
      'sks',
      'skv',
    };
    final signed = uri.userInfo.isNotEmpty ||
        uri.queryParameters.keys.any(
          (key) =>
              RegExp(
                r'token|signature|credential|secret|key|auth|expires',
                caseSensitive: false,
              ).hasMatch(key) ||
              azureSasParameters.contains(key.toLowerCase()),
        );
    final sanitizedUrl = signed
        ? '${uri.scheme}://${uri.host}${uri.path}'
            '${uri.hasQuery ? '?[SIGNED URL REDACTED]' : ''}'
        : match.group(0)!;
    final marker = '\u0000${urls.length}\u0000';
    urls.add(sanitizedUrl);
    return marker;
  });
  safe = safe.replaceAll(
    RegExp(
      r'([?&](?:token|signature|credential|secret|key|auth|x-amz-[^=]+)=)[^&\s]+',
      caseSensitive: false,
    ),
    r'$1[REDACTED]',
  );
  safe = safe.replaceAll(
    RegExp(r'(?<![A-Za-z0-9])[A-Za-z0-9+/_-]{4,}={1,2}(?![A-Za-z0-9])'),
    '[PAYLOAD REDACTED]',
  );
  safe = safe.replaceAll(
    RegExp(
      r'(?<![A-Za-z0-9])(?=[A-Za-z0-9+/]{4,}(?![A-Za-z0-9]))'
      r'(?=[A-Za-z0-9+/]*[0-9+/])[A-Za-z0-9+/]{4,}(?![A-Za-z0-9])',
    ),
    '[PAYLOAD REDACTED]',
  );
  safe = safe.replaceAll(
    RegExp(r'(?<![A-Za-z0-9])(?=[A-Z]{2,}[a-z])[A-Za-z]{4,}(?![A-Za-z0-9])'),
    '[PAYLOAD REDACTED]',
  );
  safe = safe.replaceAllMapped(
    RegExp(r'(?<![A-Za-z0-9])[A-Z]{4,}(?![A-Za-z0-9])'),
    (match) => const {
      'HTTP',
      'HTTPS',
      'JSON',
      'URL',
      'ASR',
      'WAV',
      'PCM',
      'UTF8',
      'GET',
      'POST',
      'MIME',
    }.contains(match.group(0))
        ? match.group(0)!
        : '[PAYLOAD REDACTED]',
  );
  safe = safe.replaceAll(
    RegExp(r'(?<![A-Za-z0-9])[A-Za-z0-9+/=_-]{32,}'),
    '[PAYLOAD REDACTED]',
  );
  for (var index = 0; index < urls.length; index++) {
    safe = safe.replaceAll('\u0000$index\u0000', urls[index]);
  }
  for (var index = 0; index < safeCredentialPaths.length; index++) {
    safe = safe.replaceAll(
      '\u0001$index\u0001',
      safeCredentialPaths[index],
    );
  }
  if (safe.length > 500) safe = '${safe.substring(0, 500)}…';
  return safe;
}

typedef _AsrRequestFailureCallback = Future<void> Function(
  AsrChunkStatus status,
  Object error,
);

class _AsrChunkCallbackException implements Exception {
  _AsrChunkCallbackException(Object cause, String apiKey)
      : safeMessage = sanitizeAsrDiagnostic('$cause', apiKey: apiKey);

  final String safeMessage;

  @override
  String toString() => safeMessage;
}

bool _isInvalidHttpClientEndpointArgumentError(DioException error) {
  // IOHttpClientAdapter wraps HttpClient.openUrl failures for invalid
  // endpoints as unknown Dio errors before an HTTP request can be dispatched.
  if (error.type != DioExceptionType.unknown ||
      error.response != null ||
      error.error is! ArgumentError) {
    return false;
  }

  final uri = error.requestOptions.uri;
  return (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty ||
      (uri.hasPort && (uri.port < 1 || uri.port > 65535));
}

bool _isUncertainHttpStatus(int? statusCode) =>
    statusCode == 408 || (statusCode != null && statusCode >= 500);

void _throwIfResponseOutcomeUncertain(Response<dynamic> response) {
  final statusCode = response.statusCode;
  if (!_isUncertainHttpStatus(statusCode)) return;

  throw DioException(
    requestOptions: response.requestOptions,
    response: response,
    type: DioExceptionType.badResponse,
    message: 'HTTP $statusCode response leaves transcription outcome uncertain',
  );
}

bool _isOutcomeUncertain(DioException error) {
  final statusCode = error.response?.statusCode;
  if (statusCode != null) {
    if ((statusCode >= 200 && statusCode < 300) ||
        _isUncertainHttpStatus(statusCode)) {
      // A successful response whose body failed during transport/decoding, or
      // a timeout/server error, can follow provider acceptance of the POST.
      return true;
    }
  }
  final cause = error.error;
  final causeDescription = cause?.toString().toLowerCase() ?? '';
  final isSocketConnectionError =
      error.type == DioExceptionType.connectionError &&
          causeDescription.contains('socketexception');
  final connectionCouldNotReachProvider = isSocketConnectionError &&
      [
        'connection refused',
        'failed host lookup',
        'no address associated with hostname',
        'network is unreachable',
        'no route to host',
      ].any(causeDescription.contains);
  return error.response == null &&
      error.type != DioExceptionType.connectionTimeout &&
      error.type != DioExceptionType.badCertificate &&
      !connectionCouldNotReachProvider &&
      !_isInvalidHttpClientEndpointArgumentError(error) &&
      error.error is! FormatException;
}

enum AsrChunkStatus { succeeded, failed, uncertain }

/// The outcome for one non-overlapping audio chunk.
class AsrChunkResult {
  final int index;
  final double startSeconds;
  final double endSeconds;
  final int? totalChunks;
  final String? planFingerprint;
  final AsrChunkStatus status;
  final String? text;
  final String? subtitle;
  final String? error;

  /// In-memory diagnostic used to localize app-authored framing. It is
  /// intentionally excluded from retry persistence.
  final AsrFailureDiagnostic? diagnostic;
  final List<AsrTranscriptSegment>? segments;
  final List<AsrTranscriptSegment>? words;

  const AsrChunkResult({
    required this.index,
    required this.startSeconds,
    required this.endSeconds,
    required this.status,
    this.totalChunks,
    this.planFingerprint,
    this.text,
    this.subtitle,
    this.error,
    this.diagnostic,
    this.segments,
    this.words,
  });

  factory AsrChunkResult.withDiagnostic({
    required int index,
    required double startSeconds,
    required double endSeconds,
    required AsrChunkStatus status,
    required AsrFailureDiagnostic diagnostic,
    int? totalChunks,
    String? planFingerprint,
  }) =>
      AsrChunkResult(
        index: index,
        startSeconds: startSeconds,
        endSeconds: endSeconds,
        totalChunks: totalChunks,
        planFingerprint: planFingerprint,
        status: status,
        error: diagnostic.toString(),
        diagnostic: diagnostic,
      );

  /// Retry persistence omits provider error text, which may contain request
  /// data, while retaining successful transcript text and timing offsets.
  Map<String, dynamic> toMap() => {
        'index': index,
        'startSeconds': startSeconds,
        'endSeconds': endSeconds,
        if (totalChunks != null) 'totalChunks': totalChunks,
        if (planFingerprint != null) 'planFingerprint': planFingerprint,
        'status': status.name,
        if (text != null) 'text': text,
        if (subtitle != null) 'subtitle': subtitle,
        if (segments != null)
          'segments': segments!.map((segment) => segment.toMap()).toList(),
        if (words != null) 'words': words!.map((word) => word.toMap()).toList(),
      };

  factory AsrChunkResult.fromMap(Map<String, dynamic> map) {
    final status = AsrChunkStatus.values.firstWhere(
      (value) => value.name == map['status'],
      // An unknown persisted status may encode a provider outcome that must
      // not be replayed. Treat it as unresolved until a newer reader knows
      // how to interpret it.
      orElse: () => AsrChunkStatus.uncertain,
    );
    final text = map['text'];
    List<AsrTranscriptSegment>? readSegments(String key) {
      final values = map[key];
      if (values is! List) return null;
      return [
        for (final value in values)
          if (value is Map)
            AsrTranscriptSegment.fromMap(Map<String, dynamic>.from(value)),
      ];
    }

    return AsrChunkResult(
      index: (map['index'] as num?)?.toInt() ?? -1,
      startSeconds: (map['startSeconds'] as num?)?.toDouble() ?? 0,
      endSeconds: (map['endSeconds'] as num?)?.toDouble() ?? 0,
      totalChunks: (map['totalChunks'] as num?)?.toInt(),
      planFingerprint: map['planFingerprint'] is String
          ? map['planFingerprint'] as String
          : null,
      status: status,
      text: text is String ? text : null,
      subtitle: map['subtitle'] is String ? map['subtitle'] as String : null,
      error: map['error'] as String?,
      segments: readSegments('segments'),
      words: readSegments('words'),
    );
  }
}

/// A chunked transcription that could not produce a complete transcript.
class AsrChunkedTranscriptionException implements Exception {
  final List<AsrChunkResult> chunks;
  final List<AsrChunkResult> recoveryChunks;
  final Object? cause;

  AsrChunkedTranscriptionException(
    Iterable<AsrChunkResult> chunks, {
    Iterable<AsrChunkResult>? recoveryChunks,
    this.cause,
  })  : chunks = List.unmodifiable(chunks),
        recoveryChunks = List.unmodifiable(recoveryChunks ?? chunks);

  bool get isPartial =>
      recoveryChunks.any((chunk) => chunk.status == AsrChunkStatus.succeeded);

  String get partialText => recoveryChunks
      .where((chunk) => chunk.status == AsrChunkStatus.succeeded)
      .map((chunk) => chunk.text ?? '')
      .where((text) => text.isNotEmpty)
      .join(' ');

  @override
  String toString() {
    var totalChunkCount = recoveryChunks.length;
    for (final chunk in recoveryChunks) {
      final plannedCount = chunk.totalChunks;
      if (plannedCount != null) {
        totalChunkCount = plannedCount;
        break;
      }
    }
    final succeededCount = recoveryChunks
        .where((chunk) => chunk.status == AsrChunkStatus.succeeded)
        .length;
    final details = recoveryChunks.map((chunk) {
      final state = switch (chunk.status) {
        AsrChunkStatus.succeeded => '成功: ${chunk.text ?? ''}',
        AsrChunkStatus.failed => '失败: ${chunk.error}',
        AsrChunkStatus.uncertain => '结果不确定: ${chunk.error}',
      };
      return '片段 ${chunk.index + 1} (${chunk.startSeconds.toStringAsFixed(3)}–${chunk.endSeconds.toStringAsFixed(3)}s) $state';
    }).join('; ');
    final summary = succeededCount == 0
        ? '切块转写全部失败（$totalChunkCount 个片段均未成功）'
        : '切块转写不完整（$succeededCount/$totalChunkCount 个片段成功）';
    final checkpointFailure =
        cause == null ? '' : '; 保存切块状态失败: ${sanitizeAsrDiagnostic('$cause')}';
    final uncertainOutcome = recoveryChunks.any(
      (chunk) => chunk.status == AsrChunkStatus.uncertain,
    );
    final recoveryGuidance =
        uncertainOutcome ? '; 请求结果不确定，已停止重试以避免重复提交。请重新选择音频后新建任务。' : '';
    return '$summary: $details$checkpointFailure$recoveryGuidance';
  }

  String localizedString(AppLocalizations strings) {
    var totalChunkCount = recoveryChunks.length;
    for (final chunk in recoveryChunks) {
      final plannedCount = chunk.totalChunks;
      if (plannedCount != null) {
        totalChunkCount = plannedCount;
        break;
      }
    }
    final succeededCount = recoveryChunks
        .where((chunk) => chunk.status == AsrChunkStatus.succeeded)
        .length;
    final details = recoveryChunks.map((chunk) {
      final chunkError =
          chunk.diagnostic?.localizedString(strings) ?? chunk.error.toString();
      final status = switch (chunk.status) {
        AsrChunkStatus.succeeded => strings.asrChunkSucceeded(chunk.text ?? ''),
        AsrChunkStatus.failed => strings.asrChunkFailed(chunkError),
        AsrChunkStatus.uncertain => strings.asrChunkUncertain(chunkError),
      };
      return strings.asrChunkDetails(
        chunk.index + 1,
        chunk.startSeconds.toStringAsFixed(3),
        chunk.endSeconds.toStringAsFixed(3),
        status,
      );
    }).join(strings.asrChunkDetailsSeparator);
    final summary = succeededCount == 0
        ? strings.asrChunkAllFailed(totalChunkCount)
        : strings.asrChunkIncomplete(succeededCount, totalChunkCount);
    final checkpointDetail = switch (cause) {
      AsrFailureDiagnostic diagnostic =>
        strings.asrChunkCheckpointFailure(diagnostic.localizedString(strings)),
      null => null,
      _ => strings.asrChunkCheckpointFailure(sanitizeAsrDiagnostic('$cause')),
    };
    final checkpointFailure = checkpointDetail == null
        ? ''
        : '${strings.asrChunkDetailsSeparator}$checkpointDetail';
    final uncertainOutcome = recoveryChunks.any(
      (chunk) => chunk.status == AsrChunkStatus.uncertain,
    );
    final recoveryGuidance = uncertainOutcome
        ? '${strings.asrChunkDetailsSeparator}${strings.asrChunkUncertainGuidance}'
        : '';
    return '$summary: $details$checkpointFailure$recoveryGuidance';
  }
}

/// Formats app-authored ASR failure framing for user-facing task feedback.
/// Provider diagnostics, transcripts, and other dynamic details remain intact.
abstract interface class AsrRetryAudioFailure {
  String get audioName;
  bool get corrupt;
}

String formatAsrTaskFailure(
  Object error,
  AppLocalizations strings,
) =>
    switch (error) {
      AsrRetryAudioFailure exception => exception.corrupt
          ? strings.asrRetryAudioCorrupt(exception.audioName)
          : strings.asrRetryAudioLost(exception.audioName),
      AsrFailureDiagnostic diagnostic => diagnostic.localizedString(strings),
      AsrChunkedTranscriptionException exception =>
        exception.localizedString(strings),
      _ => error.toString(),
    };

class _AsrProviderErrorResponseException implements Exception {
  const _AsrProviderErrorResponseException(this.message);

  final String message;

  @override
  String toString() => message;
}

class _AsrPreDispatchException implements Exception {
  const _AsrPreDispatchException(this.message);

  final String message;

  @override
  String toString() => 'ASR localProcessing at request: $message';
}

class _AsrUploadSizeLimitException extends AsrFailureDiagnostic {
  const _AsrUploadSizeLimitException(
    String message, {
    AsrFailureStage stage = AsrFailureStage.request,
  }) : super(
          category: AsrFailureCategory.sizeLimit,
          stage: stage,
          message: message,
        );
}

// ============================================================================
// ASR Service
// ============================================================================

/// An ASR service that uses an OpenAI-compatible audio/transcriptions API
/// to transcribe audio into text.
///
/// The API is called with a multipart/form-data POST request (standard OpenAI
/// STT convention) containing:
/// - `file`: the audio file data
/// - `model`: the Whisper model ID (default: whisper-1)
/// - `language` (optional): ISO language code
/// - `response_format`: json (default)
///
/// The response follows the standard OpenAI transcription format:
/// `{ "text": "transcribed text" }`.
class AsrService {
  final AsrConfig config;
  final bool _ownsDio;
  final Dio _dio;
  Stopwatch? _activeRequestStopwatch;
  AsrRequestPhase? _lastProgressPhase;
  int _lastProgressPhaseStartedMs = 0;
  int _completedRequestCount = 0;
  int _completedChunkCount = 0;
  final void Function(Uint8List workingBytes)? _beforeCompressionForTesting;
  final void Function()? _beforeCompressionRequestForTesting;

  // ── Diagnostic capture (mirrors chat_api_provider pattern) ───────────
  /// The last request body sent to the API.
  Map<String, dynamic>? lastRequestBody;

  /// The last response data received from the API (or null on error).
  Map<String, dynamic>? lastResponseData;

  /// The last request headers sent.
  Map<String, String>? lastRequestHeaders;

  /// The last response headers received.
  Map<String, List<String>>? lastResponseHeaders;

  /// The last request URL.
  String? lastRequestUrl;

  /// The last HTTP response status code.
  int? lastResponseStatusCode;

  AsrService({required AsrConfig config, Dio? dio})
      : this._(
          config: config,
          dio: dio,
          beforeCompressionForTesting: null,
          beforeCompressionRequestForTesting: null,
        );

  @visibleForTesting
  AsrService.forTesting({
    required AsrConfig config,
    Dio? dio,
    required void Function(Uint8List workingBytes) beforeCompression,
    void Function()? beforeCompressionRequest,
  }) : this._(
          config: config,
          dio: dio,
          beforeCompressionForTesting: beforeCompression,
          beforeCompressionRequestForTesting: beforeCompressionRequest,
        );

  AsrService._({
    required this.config,
    Dio? dio,
    required void Function(Uint8List workingBytes)? beforeCompressionForTesting,
    required void Function()? beforeCompressionRequestForTesting,
  })  : _beforeCompressionForTesting = beforeCompressionForTesting,
        _beforeCompressionRequestForTesting =
            beforeCompressionRequestForTesting,
        _ownsDio = dio == null,
        _dio = dio ??
            Dio(
              BaseOptions(
                headers: {
                  if (config.apiKey.isNotEmpty)
                    'Authorization': 'Bearer ${config.apiKey}',
                  ...openRouterAppHeaders,
                },
                connectTimeout: connectTimeoutDefault,
                receiveTimeout: receiveTimeoutFallback,
              ),
            ) {
    _dio.options.connectTimeout ??= connectTimeoutDefault;
    _dio.options.receiveTimeout ??= receiveTimeoutFallback;
  }

  Future<void> _resolveCredentialForRequest() async {
    final reference = config.credentialRef;
    if (reference == null) return;
    final connector = config.credentialConnector;
    final ownerType = config.credentialOwnerType;
    final approvedOrigin = config.credentialOrigin;
    if (connector == null || ownerType == null || approvedOrigin == null) {
      throw StateError('Credential is not approved for this destination.');
    }
    final secret = await resolveProviderCredential(
      reference: reference,
      host: config.host,
      approvedOrigin: approvedOrigin,
      connectorType: connector,
      ownerType: ownerType,
    );
    _dio.options.headers['Authorization'] = 'Bearer $secret';
  }

  /// Dio default headers, exposed for testing.
  Map<String, dynamic> get defaultHeaders => _dio.options.headers;

  /// The HTTP client, exposed so tests can verify owned-client cleanup.
  @visibleForTesting
  Dio get dioForTesting => _dio;

  /// Close the HTTP client when this service created it.
  ///
  /// An injected [Dio] remains owned by its caller.
  void close({bool force = false}) {
    if (_ownsDio) _dio.close(force: force);
  }

  /// Dio send timeout, exposed for diagnostic and testing.
  Duration? get sendTimeout => _dio.options.sendTimeout;

  /// Dio connect timeout, exposed for diagnostic and testing.
  Duration? get connectTimeout => _dio.options.connectTimeout;

  /// Dio receive timeout, exposed for diagnostic and testing.
  Duration? get receiveTimeout => _dio.options.receiveTimeout;

  String _diagnosticError(
    Object error, {
    required AsrFailureStage stage,
    int? chunkIndex,
    int? chunkCount,
  }) =>
      _diagnostic(
        error,
        stage: stage,
        chunkIndex: chunkIndex,
        chunkCount: chunkCount,
      ).toString();

  AsrFailureDiagnostic _diagnostic(
    Object error, {
    required AsrFailureStage stage,
    int? chunkIndex,
    int? chunkCount,
  }) =>
      AsrFailureDiagnostic.fromError(
        error,
        stage: stage,
        chunkIndex: chunkIndex,
        chunkCount: chunkCount,
        statusCode: error is! DioException &&
                (stage == AsrFailureStage.response ||
                    stage == AsrFailureStage.parsing)
            ? lastResponseStatusCode
            : null,
        apiKey: config.apiKey,
      );

  Never _throwLocalValidation(String message) {
    throw AsrFailureDiagnostic.fromError(
      Exception(message),
      stage: AsrFailureStage.validation,
      apiKey: config.apiKey,
    );
  }

  void _startRequestTimer() {
    _activeRequestStopwatch = Stopwatch()..start();
    _lastProgressPhase = AsrRequestPhase.uploading;
    _lastProgressPhaseStartedMs = 0;
  }

  int _phaseElapsedMs(AsrRequestPhase phase) {
    final elapsed = _activeRequestStopwatch?.elapsedMilliseconds ?? 0;
    if (_lastProgressPhase != phase) {
      _lastProgressPhase = phase;
      _lastProgressPhaseStartedMs = elapsed;
    }
    return elapsed - _lastProgressPhaseStartedMs;
  }

  AsrFailureStage _requestFailureStage(DioException error) {
    if (error.response != null) return AsrFailureStage.response;
    return switch (_lastProgressPhase) {
      AsrRequestPhase.uploading => AsrFailureStage.uploading,
      AsrRequestPhase.waiting => AsrFailureStage.waiting,
      AsrRequestPhase.receiving => AsrFailureStage.receiving,
      AsrRequestPhase.responseReceived => AsrFailureStage.response,
      AsrRequestPhase.chunkCompleted || null => AsrFailureStage.request,
    };
  }

  void _failClosedOnUncertainPriorChunks(List<AsrChunkResult> priorChunks) {
    final uncertain = priorChunks
        .where((chunk) => chunk.status == AsrChunkStatus.uncertain)
        .toList();
    if (uncertain.isNotEmpty) {
      throw AsrChunkedTranscriptionException(priorChunks);
    }
  }

  /// Transcribe audio bytes into text.
  ///
  /// Supports [AudioUploadMethod.multipart] (default) and [AudioUploadMethod.base64Json].
  /// For [AudioUploadMethod.url], use [transcribeFromUrl] instead.
  ///
  /// [audioBytes] - The raw audio data (e.g., WAV, MP3, M4A, etc.).
  /// [audioFormat] - The audio file extension/format (e.g., 'wav', 'mp3', 'm4a').
  Future<AsrResult> transcribe({
    required Uint8List audioBytes,
    String audioFormat = 'wav',
    CancelToken? cancelToken,
    AsrProgressCallback? onProgress,
    List<AsrChunkResult> priorChunks = const [],
    AsrChunkResultCallback? onChunkResult,
    AsrChunkResultCallback? onChunkAttempt,
  }) async {
    await _resolveCredentialForRequest();
    _completedRequestCount = 0;
    _completedChunkCount = 0;
    await AppLogService.info(
      'AsrService',
      '开始转写: 格式=$audioFormat, 方式=${config.uploadMethod.name}, 大小=${audioBytes.length} 字节',
    );
    if (config.host.isEmpty) {
      _throwLocalValidation('API 地址未配置');
    }
    if (audioBytes.isEmpty) {
      _throwLocalValidation('音频数据为空');
    }
    _failClosedOnUncertainPriorChunks(priorChunks);

    final detectedFormat = detectAudioFormat(audioBytes);
    final fmt = normalizeAsrUploadFormat(
      normalizeAudioFormat(
        detectedFormat == 'pcm' ? audioFormat : detectedFormat,
      ),
    );
    if (!_asrSupportedFormats.contains(fmt)) {
      _throwLocalValidation(
        '不支持的音频格式: $fmt。'
        'Whisper API 支持的格式: ${_asrSupportedFormats.join(", ")}。'
        '请将音频转换为 WAV/MP3 格式后重试。',
      );
    }

    void validateDetectedWav(Uint8List bytes) {
      try {
        validateWavContainer(bytes);
      } on FormatException catch (error) {
        // Keep explicit endian/container rejection visible even for oversized
        // inputs; malformed RIFF/WAVE inputs retain the friendly size error
        // used by the existing chunking fallback path.
        if (error.message.toString().contains('RIFX')) {
          throw AsrFailureDiagnostic.fromError(
            error,
            stage: AsrFailureStage.validation,
            apiKey: config.apiKey,
          );
        }
        if (bytes.length > config.maxFileSizeBytes &&
            config.uploadMethod != AudioUploadMethod.url) {
          throw AsrFailureDiagnostic(
            category: AsrFailureCategory.sizeLimit,
            stage: AsrFailureStage.validation,
            message: sanitizeAsrDiagnostic(
              '文件大小超过限制: '
              '${formatFileSize(bytes.length)} > '
              '${formatFileSize(config.maxFileSizeBytes)}。'
              '音频 WAV 容器无效，已拒绝上传。',
              apiKey: config.apiKey,
            ),
          );
        }
        rethrow;
      }
    }

    // Validate recognized WAVE content before preprocessing or any size
    // fallback can send it through a less-structured upload path. Unknown raw
    // bytes keep their existing caller-selected format fallback behavior.
    if (detectedFormat == 'wav') validateDetectedWav(audioBytes);

    final sourceAudioBytesLength = audioBytes.length;
    var workingBytes = audioBytes;

    // ── Preprocessing (always applied if configured) ────────────────
    if (config.preprocessing == 'resampleMono' && fmt == 'wav') {
      final preprocessingOperation = OperationLog.start(
        OperationLogModule.asr,
        OperationLogAction.process,
      );
      try {
        final preprocessor = WavPreprocessor();
        workingBytes = await preprocessor.processAsync(
          workingBytes,
          checkCancelled: () => _throwIfAsrCancelled(cancelToken),
          cancellationSignal: cancelToken?.whenCancel,
        );
        await AppLogService.info(
          'AsrService',
          '预处理完成: ${audioBytes.length} → ${workingBytes.length} 字节',
        );
        preprocessingOperation.success();
      } catch (e) {
        try {
          _throwIfAsrCancelled(cancelToken);
        } catch (_) {
          preprocessingOperation.cancel();
          rethrow;
        }
        preprocessingOperation.warn(OperationLogStage.fallback, error: e);
        preprocessingOperation.fail(e);
        await AppLogService.warning(
          'AsrService',
          '预处理失败: ${_diagnosticError(e, stage: AsrFailureStage.preprocessing)}',
        );
      }
    }
    // Once preprocessing has produced its output, stop retaining the source
    // snapshot for the remainder of this task.
    audioBytes = workingBytes;

    // Preprocessing is allowed to replace the working bytes, so validate its
    // output before deciding whether to upload, compress, or fall back.
    if (detectedFormat == 'wav') validateDetectedWav(workingBytes);

    final processedAudioBytes = workingBytes;
    final rawSourceExceedsLimit =
        sourceAudioBytesLength > config.maxFileSizeBytes &&
            config.uploadMethod != AudioUploadMethod.url;
    final fallback = config.fallbackMethod;
    var encodedAudioBytes = processedAudioBytes;
    var encodedAudioBytesLength = processedAudioBytes.length;
    var encodedFormat = fmt;
    var encodedAudioPrepared = false;
    var requestBodyBytes = 0;
    var compression = config.compression;
    if (compression == 'auto') {
      final directBody = _measureUploadRequestBodyBytes(
          processedAudioBytes, fmt, config.uploadMethod);
      if (_fitsUploadBudget(processedAudioBytes, directBody)) {
        return _transcribeSingleRequest(
            processedAudioBytes, fmt, config.uploadMethod,
            sourceAudioBytes: processedAudioBytes,
            sourceAudioFormat: fmt,
            sourceAudioBytesLength: sourceAudioBytesLength,
            processedAudioBytesLength: processedAudioBytes.length,
            cancelToken: cancelToken,
            onProgress: onProgress,
            priorChunks: priorChunks,
            onChunkResult: onChunkResult,
            onChunkAttempt: onChunkAttempt);
      }
      compression = 'flac';
    }

    // Keep the original PCM available for a later split. Compression is
    // applied to the whole file first when the source itself fits, and to the
    // whole file in the generic fallback before deciding whether to chunk.
    if (!rawSourceExceedsLimit ||
        (config.compression == 'auto' &&
            compression == 'flac' &&
            fmt == 'wav')) {
      if (compression != 'none' && fmt == 'wav') {
        final compressed = await _applyCompression(
          processedAudioBytes,
          fmt,
          cancelToken: cancelToken,
          compression: compression,
        );
        encodedAudioBytes = compressed.$1;
        encodedAudioBytesLength = encodedAudioBytes.length;
        encodedFormat = compressed.$2;
      }
      encodedAudioPrepared = true;
      requestBodyBytes = _measureUploadRequestBodyBytes(
        encodedAudioBytes,
        encodedFormat,
        config.uploadMethod,
      );
      if (_fitsUploadBudget(encodedAudioBytes, requestBodyBytes)) {
        return _transcribeSingleRequest(
          encodedAudioBytes,
          encodedFormat,
          config.uploadMethod,
          sourceAudioBytes: processedAudioBytes,
          sourceAudioFormat: fmt,
          sourceAudioBytesLength: sourceAudioBytesLength,
          processedAudioBytesLength: processedAudioBytes.length,
          cancelToken: cancelToken,
          onProgress: onProgress,
          priorChunks: priorChunks,
          onChunkResult: onChunkResult,
          onChunkAttempt: onChunkAttempt,
        );
      }
    } else {
      requestBodyBytes = _measureUploadRequestBodyBytes(
        processedAudioBytes,
        fmt,
        config.uploadMethod,
      );
    }

    // ── Source or serialized request exceeds the configured budget ──
    await AppLogService.info(
      'AsrService',
      '音频超出上传预算: 原始音频 $sourceAudioBytesLength 字节，'
          '处理后音频 ${processedAudioBytes.length} 字节，请求体 $requestBodyBytes 字节，'
          '限制 ${config.maxFileSizeBytes} 字节；尝试兜底策略: $fallback',
    );

    // Step 1: Try specific fallback (base64) if configured
    Object? specificFallbackFailure;
    var specificFallbackUnavailable = false;
    if (fallback == 'specific' || fallback == 'all') {
      final fallbackOperation = OperationLog.start(
        OperationLogModule.asr,
        OperationLogAction.transcribe,
      );
      final specificMethod = _getSpecificFallback(config.uploadMethod);
      if (specificMethod == null) {
        specificFallbackUnavailable = true;
        fallbackOperation.fail(StateError('specific fallback unavailable'));
        await AppLogService.info(
          'AsrService',
          '当前上传方式 (${config.uploadMethod.name}) 没有可用的特定兜底'
              '（URL 需要公网链接，multipart 不缓解超限）',
        );
      } else if (specificMethod == AudioUploadMethod.base64Json) {
        if (!encodedAudioPrepared) {
          if (compression != 'none' && fmt == 'wav') {
            final compressed = await _applyCompression(
              processedAudioBytes,
              fmt,
              cancelToken: cancelToken,
              compression: compression,
            );
            encodedAudioBytes = compressed.$1;
            encodedAudioBytesLength = encodedAudioBytes.length;
            encodedFormat = compressed.$2;
          }
          encodedAudioPrepared = true;
        }
        final specificRequestBodyBytes = _measureUploadRequestBodyBytes(
          encodedAudioBytes,
          encodedFormat,
          specificMethod,
        );
        if (!_fitsUploadBudget(encodedAudioBytes, specificRequestBodyBytes)) {
          final nonWavExplanation =
              fmt != 'wav' ? '非 WAV 音频不能安全切分；压缩与切块兜底仅支持 PCM WAV。' : '';
          specificFallbackFailure = _uploadSizeLimitException(
            sourceAudioBytesLength: sourceAudioBytesLength,
            processedAudioBytesLength: processedAudioBytes.length,
            encodedAudioBytesLength: encodedAudioBytesLength,
            requestBodyBytes: specificRequestBodyBytes,
            explanation: 'Base64 与 JSON 字段开销计入请求体预算。'
                '$nonWavExplanation',
          );
          fallbackOperation.fail(specificFallbackFailure);
          await AppLogService.warning(
            'AsrService',
            '特定兜底 (${specificMethod.name}) 失败: '
                '${sanitizeAsrDiagnostic('$specificFallbackFailure', apiKey: config.apiKey)}',
          );
        } else {
          try {
            // NOTE: must await, not `return` — a bare `return future` would
            // deliver the error to the caller without entering this catch,
            // aborting the whole fallback chain.
            final result = await _transcribeSingleRequest(
              encodedAudioBytes,
              encodedFormat,
              specificMethod,
              sourceAudioBytes: processedAudioBytes,
              sourceAudioFormat: fmt,
              sourceAudioBytesLength: sourceAudioBytesLength,
              processedAudioBytesLength: processedAudioBytes.length,
              cancelToken: cancelToken,
              onProgress: onProgress,
              priorChunks: priorChunks,
              onChunkResult: onChunkResult,
              onChunkAttempt: onChunkAttempt,
            );
            fallbackOperation.success();
            return result;
          } catch (e) {
            if (e is DioException && CancelToken.isCancel(e)) {
              fallbackOperation.cancel();
              rethrow;
            }
            if (e is AsrChunkedTranscriptionException &&
                (e.cause is _AsrChunkCallbackException ||
                    e.recoveryChunks.any(
                      (chunk) => chunk.status != AsrChunkStatus.failed,
                    ))) {
              fallbackOperation.fail(e);
              rethrow;
            }
            specificFallbackFailure = e;
            fallbackOperation.fail(e);
            await AppLogService.warning(
              'AsrService',
              '特定兜底 (${specificMethod.name}) 失败: '
                  '${sanitizeAsrDiagnostic('$e', apiKey: config.apiKey)}',
            );
          }
        }
      }
      if (specificFallbackFailure == null && !specificFallbackUnavailable) {
        fallbackOperation.success();
      }
    }

    // With only the specific fallback configured, surface its actual failure
    // (including a Base64 body-size error) instead of reporting the earlier
    // primary upload measurement as if generic fallback had also run.
    if (fallback == 'specific' && specificFallbackFailure != null) {
      throw specificFallbackFailure;
    }

    // Step 2: Try generic fallback (whole-file compression → PCM chunking).
    Object? genericFallbackFailure;
    if (fallback == 'generic' || fallback == 'all') {
      try {
        if (!encodedAudioPrepared) {
          if (compression != 'none' && fmt == 'wav') {
            final compressed = await _applyCompression(
              processedAudioBytes,
              fmt,
              cancelToken: cancelToken,
              compression: compression,
            );
            encodedAudioBytes = compressed.$1;
            encodedAudioBytesLength = encodedAudioBytes.length;
            encodedFormat = compressed.$2;
          }
          encodedAudioPrepared = true;
        }
        requestBodyBytes = _measureUploadRequestBodyBytes(
          encodedAudioBytes,
          encodedFormat,
          config.uploadMethod,
        );

        // Try the complete encoded file first. If it remains too large, split
        // the preserved PCM WAV and encode each PCM chunk independently.
        if (_fitsUploadBudget(encodedAudioBytes, requestBodyBytes)) {
          return await _transcribeSingleRequest(
            encodedAudioBytes,
            encodedFormat,
            config.uploadMethod,
            sourceAudioBytes: processedAudioBytes,
            sourceAudioFormat: fmt,
            sourceAudioBytesLength: sourceAudioBytesLength,
            processedAudioBytesLength: processedAudioBytes.length,
            cancelToken: cancelToken,
            onProgress: onProgress,
            priorChunks: priorChunks,
            onChunkResult: onChunkResult,
            onChunkAttempt: onChunkAttempt,
          );
        }

        if (config.chunking != 'none' &&
            fmt == 'wav' &&
            config.uploadMethod != AudioUploadMethod.url) {
          if (!identical(encodedAudioBytes, processedAudioBytes)) {
            encodedAudioBytes = Uint8List(0);
          }
          try {
            // await required: a bare `return future` would deliver the error to
            // the caller without entering this catch.
            return await _transcribeChunked(
              processedAudioBytes,
              fmt,
              sourceAudioBytesLength: sourceAudioBytesLength,
              compression: compression,
              cancelToken: cancelToken,
              onProgress: onProgress,
              priorChunks: priorChunks,
              onChunkResult: onChunkResult,
              onChunkAttempt: onChunkAttempt,
            );
          } on FormatException catch (e) {
            // Malformed/unparseable WAV — fall through to the rejection below.
            genericFallbackFailure = e;
            unawaited(
              AppLogService.warning(
                'AsrService',
                '切块失败: ${sanitizeAsrDiagnostic('$e', apiKey: config.apiKey)}',
              ),
            );
          }
        }
      } on _AsrUploadSizeLimitException catch (e) {
        if (fallback != 'all') rethrow;
        genericFallbackFailure = e;
        unawaited(
          AppLogService.warning(
            'AsrService',
            '通用兜底失败: ${sanitizeAsrDiagnostic('$e', apiKey: config.apiKey)}',
          ),
        );
      } on AsrChunkedTranscriptionException catch (e) {
        final cause = e.cause;
        if (fallback != 'all' || cause is! _AsrUploadSizeLimitException) {
          rethrow;
        }
        genericFallbackFailure = cause;
        unawaited(
          AppLogService.warning(
            'AsrService',
            '通用兜底失败: ${sanitizeAsrDiagnostic('$cause', apiKey: config.apiKey)}',
          ),
        );
      }
    }

    // ── All fallbacks exhausted — reject ────────────────────────────
    final isOverBudgetNonWav = fmt != 'wav' &&
        (processedAudioBytes.length > config.maxFileSizeBytes ||
            requestBodyBytes > config.maxFileSizeBytes);
    const nonWavExplanation = '非 WAV 音频不能安全切分；压缩与切块兜底仅支持 PCM WAV。';
    final fallbackExplanation = isOverBudgetNonWav
        ? nonWavExplanation
        : switch (fallback) {
            'none' => '当前兜底策略为“无”，超预算音频已拒绝。',
            'specific' => '当前上传方式没有可用的特定兜底。',
            'generic' => '通用兜底未能将完整请求体降到上传上限内。',
            'all' =>
              specificFallbackFailure == null && !specificFallbackUnavailable
                  ? '特定与通用兜底均未能将完整请求体降到上传上限内。'
                  : '通用兜底未能将完整请求体降到上传上限内。',
            _ => '当前兜底策略无法将完整请求体降到上传上限内。',
          };
    final specificFallbackExplanation =
        fallback == 'all' && specificFallbackFailure != null
            ? '特定兜底失败: $specificFallbackFailure。'
            : fallback == 'all' && specificFallbackUnavailable
                ? '当前上传方式没有可用的特定兜底。'
                : '';
    final genericFallbackFailureExplanation =
        fallback == 'all' && genericFallbackFailure != null
            ? '通用兜底失败: $genericFallbackFailure。'
            : '';
    final explanation =
        '$specificFallbackExplanation$genericFallbackFailureExplanation'
        '$fallbackExplanation';
    throw _uploadSizeLimitException(
      sourceAudioBytesLength: sourceAudioBytesLength,
      processedAudioBytesLength: processedAudioBytes.length,
      encodedAudioBytesLength: encodedAudioBytesLength,
      requestBodyBytes: requestBodyBytes,
      explanation: explanation,
    );
  }

  /// Apply compression to working bytes. Returns compressed bytes and the
  /// new audio format string (e.g., 'flac' instead of 'wav').
  ///
  /// Only codecs that produce a standalone decodable container are used:
  /// - 'adpcm': wrapped in a WAV container (WAVE_FORMAT_IMA_ADPCM).
  /// - 'flac': standalone FLAC file.
  /// 'opus'/'mp3' are experimental pure-Dart encoders whose output cannot
  /// be decoded by providers — they are skipped instead of uploading garbage.
  Future<(Uint8List, String)> _applyCompression(
    Uint8List workingBytes,
    String fmt, {
    CancelToken? cancelToken,
    String? compression,
  }) async {
    final codec = compression ?? config.compression;
    _throwIfAsrCancelled(cancelToken);
    if (codec == 'none' || fmt != 'wav') {
      return (workingBytes, fmt);
    }
    if (codec != 'adpcm' && codec != 'flac') {
      unawaited(
        AppLogService.warning(
          'AsrService',
          '不支持的压缩方式: $codec，跳过压缩',
        ),
      );
      return (workingBytes, fmt);
    }
    try {
      _beforeCompressionForTesting?.call(workingBytes);
      if (kIsWeb) {
        return await _applyCompressionWithEventLoopYield(
          workingBytes,
          compression: codec,
          checkCancelled: () => _throwIfAsrCancelled(cancelToken),
        );
      }
      final compressed = await computeCancellableWithRequestFactory(
        _encodeWavCompressionInBackground,
        () {
          _beforeCompressionRequestForTesting?.call();
          return _AsrCompressionRequest(
            IsolateTransferableBytes(workingBytes),
            codec,
          );
        },
        debugLabel: 'asr-audio-compression',
        cancellationSignal: cancelToken?.whenCancel,
      );
      _throwIfAsrCancelled(cancelToken);
      return compressed;
    } on Object catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
      unawaited(
        AppLogService.warning(
          'AsrService',
          '压缩失败: ${sanitizeAsrDiagnostic('$e', apiKey: config.apiKey)}',
        ),
      );
    }
    return (workingBytes, fmt);
  }

  Future<(Uint8List, String)> _applyCompressionWithEventLoopYield(
    Uint8List workingBytes, {
    required String compression,
    void Function()? onYield,
    void Function()? checkCancelled,
  }) async {
    final info = parseWavHeader(workingBytes);
    if (info.bitsPerSample != 16 ||
        info.numChannels <= 0 ||
        info.sampleRate <= 0 ||
        info.blockAlign != info.bytesPerFrame ||
        info.byteRate != info.sampleRate * info.blockAlign ||
        info.dataSize <= 0 ||
        info.dataSize % info.blockAlign != 0 ||
        info.dataOffset < 0 ||
        info.dataOffset > workingBytes.length ||
        info.dataSize > workingBytes.length - info.dataOffset) {
      throw const FormatException('Invalid PCM WAV data range or metadata');
    }
    final rawSampleCount = info.dataSize ~/ info.bytesPerSample;
    final outputSampleCount = rawSampleCount ~/ info.numChannels;
    final source = workingBytes.buffer.asByteData(
      workingBytes.offsetInBytes + info.dataOffset,
      info.dataSize,
    );
    final pcm = Int16List(outputSampleCount);
    const batchSize = 65536;
    for (var start = 0; start < outputSampleCount; start += batchSize) {
      checkCancelled?.call();
      final end = (start + batchSize).clamp(0, outputSampleCount);
      for (var sample = start; sample < end; sample++) {
        var value = 0.0;
        for (var channel = 0; channel < info.numChannels; channel++) {
          value += source.getInt16(
                (sample * info.numChannels + channel) * 2,
                Endian.little,
              ) /
              32768.0;
        }
        value /= info.numChannels;
        pcm[sample] = (value * 32767).round().clamp(-32768, 32767);
      }
      if (end < outputSampleCount) {
        onYield?.call();
        await Future<void>.delayed(Duration.zero);
        checkCancelled?.call();
      }
    }
    if (compression == 'adpcm') {
      final adpcm = await encodeAdpcmWithEventLoopYield(
        pcm,
        AdpcmConfig(),
        onYield: onYield,
        checkCancelled: checkCancelled,
      );
      return (
        adpcmToWav(
          adpcm,
          sampleRate: info.sampleRate,
          sampleCount: pcm.length,
        ),
        'wav',
      );
    }
    return (
      await encodeFlacWithEventLoopYield(
        pcm,
        sampleRate: info.sampleRate,
        onYield: onYield,
        checkCancelled: checkCancelled,
      ),
      'flac',
    );
  }

  /// Get the specific fallback method that differs from primary.
  ///
  /// Only base64 is usable as a specific fallback:
  /// - URL upload requires a public URL, which a local file does not have
  ///   (use [transcribeFromUrl] instead).
  /// - Multipart does not help an over-limit file (same size limit).
  AudioUploadMethod? _getSpecificFallback(AudioUploadMethod primary) {
    switch (primary) {
      case AudioUploadMethod.multipart:
        // base64 bypasses multipart size caps on some providers (e.g. OpenRouter).
        return AudioUploadMethod.base64Json;
      case AudioUploadMethod.base64Json:
        return null;
      case AudioUploadMethod.url:
        return null;
    }
  }

  bool _fitsUploadBudget(Uint8List encodedAudioBytes, int requestBodyBytes) {
    return config.uploadMethod == AudioUploadMethod.url ||
        (encodedAudioBytes.length <= config.maxFileSizeBytes &&
            requestBodyBytes <= config.maxFileSizeBytes);
  }

  int _measureUploadRequestBodyBytes(
    Uint8List audioBytes,
    String fmt,
    AudioUploadMethod method, {
    Map<String, dynamic>? sharedParams,
    Set<String>? jsonCustomParamNames,
  }) {
    if (method == AudioUploadMethod.url) return 0;

    final customParamNames = jsonCustomParamNames ?? <String>{};
    final params = sharedParams ??
        _buildSharedParams(jsonCustomParamNames: customParamNames);
    final mimeTypeString = getMimeType(fmt);
    final mimeType = mimeTypeString.contains('/')
        ? DioMediaType.parse(mimeTypeString)
        : null;
    final fileName = 'audio.$fmt';

    switch (method) {
      case AudioUploadMethod.multipart:
        return _buildMultipartFormData(
          sharedParams: params,
          audioBytes: audioBytes,
          fileName: fileName,
          mimeType: mimeType,
          jsonCustomParamNames: customParamNames,
        ).length;
      case AudioUploadMethod.base64Json:
        return _measureBase64JsonBodyBytes(params, audioBytes);
      case AudioUploadMethod.url:
        return 0;
    }
  }

  int _measureBase64JsonBodyBytes(
    Map<String, dynamic> sharedParams,
    Uint8List audioBytes,
  ) {
    final paramsWithEmptyFile = Map<String, dynamic>.from(sharedParams)
      ..['file'] = '';
    // Base64 uses only unescaped ASCII characters, so replacing its value with
    // an empty string preserves every other JSON byte exactly.
    final jsonOverhead = utf8.encode(jsonEncode(paramsWithEmptyFile)).length;
    final base64Length = ((audioBytes.length + 2) ~/ 3) * 4;
    return jsonOverhead + base64Length;
  }

  FormData _buildMultipartFormData({
    required Map<String, dynamic> sharedParams,
    required Uint8List audioBytes,
    required String fileName,
    required DioMediaType? mimeType,
    required Set<String> jsonCustomParamNames,
  }) {
    final multipartParams = Map<String, dynamic>.from(sharedParams);
    final timestampGranularities = multipartParams.remove(
      'timestamp_granularities',
    );
    if (timestampGranularities is List) {
      multipartParams['timestamp_granularities[]'] = timestampGranularities;
    }
    for (final name in jsonCustomParamNames) {
      if (multipartParams.containsKey(name)) {
        multipartParams[name] = jsonEncode(multipartParams[name]);
      }
    }
    return FormData.fromMap({
      ...multipartParams,
      'file': MultipartFile.fromBytes(
        audioBytes,
        filename: fileName,
        contentType: mimeType,
      ),
    });
  }

  _AsrUploadSizeLimitException _uploadSizeLimitException({
    required int sourceAudioBytesLength,
    required int processedAudioBytesLength,
    required int encodedAudioBytesLength,
    required int requestBodyBytes,
    required String explanation,
    AsrFailureStage stage = AsrFailureStage.request,
  }) {
    final limit = config.maxFileSizeBytes;
    final exceededMeasurements = [
      if (sourceAudioBytesLength > limit) '原始音频 $sourceAudioBytesLength 字节',
      if (processedAudioBytesLength > limit)
        '处理后音频 $processedAudioBytesLength 字节',
      if (encodedAudioBytesLength > limit) '编码文件 $encodedAudioBytesLength 字节',
      if (requestBodyBytes > limit) '请求体 $requestBodyBytes 字节',
    ];
    final exceededSummary = exceededMeasurements.isEmpty
        ? '没有单项尺寸超过上限'
        : '超限项: ${exceededMeasurements.map((size) => '$size > $limit 字节').join('，')}';
    return _AsrUploadSizeLimitException(
      '文件大小超过限制: 原始音频 $sourceAudioBytesLength 字节，'
      '处理后音频 $processedAudioBytesLength 字节，'
      '编码文件 $encodedAudioBytesLength 字节，'
      '请求体 $requestBodyBytes 字节；$exceededSummary。$explanation',
      stage: stage,
    );
  }

  Future<AsrResult> _transcribeSingleRequest(
    Uint8List bytes,
    String fmt,
    AudioUploadMethod method, {
    required Uint8List sourceAudioBytes,
    required String sourceAudioFormat,
    required int sourceAudioBytesLength,
    required int processedAudioBytesLength,
    CancelToken? cancelToken,
    AsrProgressCallback? onProgress,
    List<AsrChunkResult> priorChunks = const [],
    AsrChunkResultCallback? onChunkResult,
    AsrChunkResultCallback? onChunkAttempt,
  }) async {
    var durationSeconds = 0.0;
    if (normalizeAudioFormat(sourceAudioFormat) == 'wav') {
      try {
        durationSeconds = parseWavHeader(sourceAudioBytes).durationSeconds;
      } on Object {
        // Non-WAV caller data may still be labeled WAV by legacy callers.
      }
    }
    final planFingerprint = fingerprintAsrChunkPlan([
      (startSeconds: 0, endSeconds: durationSeconds),
    ]);

    final matchingPrior = priorChunks.where(
      (chunk) =>
          (chunk.planFingerprint == planFingerprint ||
              (chunk.planFingerprint == null && priorChunks.length == 1)) &&
          chunk.index == 0 &&
          chunk.totalChunks == 1 &&
          chunk.startSeconds == 0 &&
          chunk.endSeconds == durationSeconds,
    );
    if (matchingPrior.length == 1) {
      final cached = matchingPrior.single;
      if (cached.status == AsrChunkStatus.uncertain) {
        throw AsrChunkedTranscriptionException([cached]);
      }
      if (cached.status == AsrChunkStatus.succeeded && cached.text != null) {
        final isSubtitleFormat =
            _responseFormat == 'srt' || _responseFormat == 'vtt';
        final cachedSubtitle = isSubtitleFormat ? cached.subtitle : null;
        final cachedOutputFormat = isSubtitleFormat && cachedSubtitle != null
            ? _responseFormat
            : 'txt';
        onProgress?.call(
          AsrRequestProgress(
            phase: AsrRequestPhase.chunkCompleted,
            chunkIndex: 1,
            chunkCount: 1,
            completedChunkCount: ++_completedChunkCount,
          ),
        );
        return AsrResult(
          text: cached.text!,
          subtitle: cachedSubtitle,
          outputFormat: cachedOutputFormat,
          segments: cached.segments,
          words: cached.words,
          chunks: [cached],
        );
      }
    }

    AsrChunkResult createChunk(
      AsrChunkStatus status, {
      Object? error,
      AsrFailureStage stage = AsrFailureStage.request,
    }) {
      final diagnostic = _diagnostic(
        error ?? Exception('未知错误'),
        stage: stage,
        chunkIndex: 1,
        chunkCount: 1,
      );
      return AsrChunkResult.withDiagnostic(
        index: 0,
        startSeconds: 0,
        endSeconds: durationSeconds,
        totalChunks: 1,
        planFingerprint: planFingerprint,
        status: status,
        diagnostic: diagnostic,
      );
    }

    List<AsrChunkResult> planWith(AsrChunkResult chunk) => [
          for (final prior in priorChunks)
            if (prior.index != chunk.index &&
                prior.planFingerprint == planFingerprint &&
                prior.totalChunks == 1)
              prior,
          chunk,
        ]..sort((left, right) => left.index.compareTo(right.index));

    Future<void> reportChunk(AsrChunkResult chunk) async {
      try {
        await onChunkResult?.call(chunk);
      } catch (error) {
        final recovered = planWith(chunk);
        throw AsrChunkedTranscriptionException(
          recovered,
          recoveryChunks: recovered,
          cause: _AsrChunkCallbackException(error, config.apiKey),
        );
      }
    }

    final attempt = createChunk(AsrChunkStatus.uncertain);
    try {
      await onChunkAttempt?.call(attempt);
    } catch (error) {
      throw AsrChunkedTranscriptionException(
        priorChunks,
        cause: _AsrChunkCallbackException(error, config.apiKey),
      );
    }

    AsrChunkResult? reportedFailure;
    Future<void> reportFailure(AsrChunkStatus status, Object error) async {
      final failure = createChunk(status, error: error);
      reportedFailure = failure;
      await reportChunk(failure);
    }

    late final AsrResult result;
    try {
      result = await _sendViaMethod(
        bytes,
        fmt,
        method,
        sourceAudioBytesLength: sourceAudioBytesLength,
        processedAudioBytesLength: processedAudioBytesLength,
        cancelToken: cancelToken,
        onProgress: onProgress,
        onRequestFailure: reportFailure,
      );
    } on AsrChunkedTranscriptionException {
      rethrow;
    } on Object catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) rethrow;
      final failure = reportedFailure;
      if (failure == null) {
        await reportFailure(AsrChunkStatus.failed, error);
      }
      final recovered = planWith(reportedFailure!);
      throw AsrChunkedTranscriptionException(
        recovered,
        recoveryChunks: recovered,
        cause: error,
      );
    }

    final completed = AsrChunkResult(
      index: 0,
      startSeconds: 0,
      endSeconds: durationSeconds,
      totalChunks: 1,
      planFingerprint: planFingerprint,
      status: AsrChunkStatus.succeeded,
      text: result.text,
      subtitle: result.subtitle,
      segments: result.segments,
      words: result.words,
    );
    await reportChunk(completed);
    onProgress?.call(
      AsrRequestProgress(
        phase: AsrRequestPhase.chunkCompleted,
        chunkIndex: 1,
        chunkCount: 1,
        completedChunkCount: ++_completedChunkCount,
      ),
    );
    return AsrResult(
      text: result.text,
      processingTimeMs: result.processingTimeMs,
      subtitle: result.subtitle,
      outputFormat: result.outputFormat,
      segments: result.segments,
      words: result.words,
      chunks: [completed],
    );
  }

  /// Send audio via the specified upload method.
  Future<AsrResult> _sendViaMethod(
    Uint8List bytes,
    String fmt,
    AudioUploadMethod method, {
    int? sourceAudioBytesLength,
    int? processedAudioBytesLength,
    CancelToken? cancelToken,
    AsrProgressCallback? onProgress,
    _AsrRequestFailureCallback? onRequestFailure,
  }) async {
    final stopwatch = Stopwatch()..start();
    final mimeTypeString = getMimeType(fmt);
    final mimeType = mimeTypeString.contains('/')
        ? DioMediaType.parse(mimeTypeString)
        : null;
    final fileName = 'audio.$fmt';
    final jsonCustomParamNames = <String>{};
    final sharedParams = _buildSharedParams(
      jsonCustomParamNames: jsonCustomParamNames,
    );

    Response? response;
    try {
      response = await _sendTranscriptionRequest(
        sharedParams: sharedParams,
        audioBytes: bytes,
        fileName: fileName,
        mimeType: mimeType,
        jsonCustomParamNames: jsonCustomParamNames,
        method: method,
        sourceAudioBytesLength: sourceAudioBytesLength ?? bytes.length,
        processedAudioBytesLength: processedAudioBytesLength ?? bytes.length,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );

      stopwatch.stop();
      _captureResponseDiagnostics(response);
      _throwIfResponseOutcomeUncertain(response);
      final parsed = _parseResponse(response.data);

      await AppLogService.info(
        'AsrService',
        '转写完成: ${stopwatch.elapsedMilliseconds}ms, 文本长度=${parsed.text.length}',
      );
      return AsrResult(
        text: parsed.text,
        processingTimeMs: stopwatch.elapsedMilliseconds,
        subtitle: parsed.subtitle,
        outputFormat: parsed.outputFormat,
        segments: parsed.segments,
        words: parsed.words,
      );
    } on DioException catch (e) {
      _captureDioExceptionDiagnostics(e);
      if (CancelToken.isCancel(e)) rethrow;
      if (e.response != null) {
        _reportResponseReceived(onProgress);
      }
      final stage = _requestFailureStage(e);
      final diagnostic = AsrFailureDiagnostic.fromError(
        e,
        stage: stage,
        apiKey: config.apiKey,
      );
      await onRequestFailure?.call(
        _isOutcomeUncertain(e)
            ? AsrChunkStatus.uncertain
            : AsrChunkStatus.failed,
        diagnostic,
      );
      throw diagnostic;
    } on Exception catch (e) {
      final stage = response == null
          ? AsrFailureStage.request
          : e is _AsrProviderErrorResponseException
              ? AsrFailureStage.response
              : AsrFailureStage.parsing;
      final diagnostic = AsrFailureDiagnostic.fromError(
        e,
        stage: stage,
        statusCode: lastResponseStatusCode,
        apiKey: config.apiKey,
      );
      await onRequestFailure?.call(
        e is _AsrPreDispatchException || response != null
            ? AsrChunkStatus.failed
            : AsrChunkStatus.uncertain,
        diagnostic,
      );
      throw diagnostic;
    } on Object catch (e) {
      await onRequestFailure?.call(AsrChunkStatus.uncertain, e);
      rethrow;
    }
  }

  /// Transcribe audio from a public URL (supports [AudioUploadMethod.url]).
  ///
  /// The provider downloads the audio server-side, avoiding client-side
  /// file size limits entirely. Supported by Together AI (up to 1 GB),
  /// Groq (up to 100 MB), xAI (up to 500 MB), etc.
  Future<AsrResult> transcribeFromUrl(
    String audioUrl, {
    CancelToken? cancelToken,
    AsrProgressCallback? onProgress,
    List<AsrChunkResult> priorChunks = const [],
    AsrChunkResultCallback? onChunkAttempt,
    AsrChunkResultCallback? onChunkResult,
  }) async {
    await _resolveCredentialForRequest();
    _completedRequestCount = 0;
    _completedChunkCount = 0;
    if (config.host.isEmpty) {
      _throwLocalValidation('API 地址未配置');
    }
    final trimmed = audioUrl.trim();
    if (trimmed.isEmpty) {
      _throwLocalValidation('音频链接为空');
    }
    final uri = Uri.tryParse(trimmed);
    final scheme = uri?.scheme.toLowerCase();
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (scheme != 'http' && scheme != 'https')) {
      _throwLocalValidation('无效的音频链接，必须以 http:// 或 https:// 开头');
    }
    _failClosedOnUncertainPriorChunks(priorChunks);

    AsrChunkResult createChunk(
      AsrChunkStatus status, {
      Object? error,
      AsrFailureStage stage = AsrFailureStage.request,
    }) {
      final diagnostic = _diagnostic(
        error ?? Exception('未知错误'),
        stage: stage,
        chunkIndex: 1,
        chunkCount: 1,
      );
      return AsrChunkResult.withDiagnostic(
        index: 0,
        startSeconds: 0,
        endSeconds: 0,
        totalChunks: 1,
        status: status,
        diagnostic: diagnostic,
      );
    }

    List<AsrChunkResult> planWith(AsrChunkResult chunk) => [
          for (final prior in priorChunks)
            if (prior.index != chunk.index) prior,
          chunk,
        ]..sort((left, right) => left.index.compareTo(right.index));

    Future<void> reportChunk(AsrChunkResult chunk) async {
      try {
        await onChunkResult?.call(chunk);
      } catch (error) {
        final recovered = planWith(chunk);
        throw AsrChunkedTranscriptionException(
          recovered,
          recoveryChunks: recovered,
          cause: _AsrChunkCallbackException(error, config.apiKey),
        );
      }
    }

    final matchingPrior = priorChunks.where(
      (chunk) =>
          chunk.index == 0 &&
          chunk.totalChunks == 1 &&
          chunk.startSeconds.abs() < 0.001 &&
          chunk.endSeconds.abs() < 0.001 &&
          chunk.planFingerprint == null,
    );
    if (matchingPrior.length == 1) {
      final cached = matchingPrior.single;
      if (cached.status == AsrChunkStatus.uncertain) {
        throw AsrChunkedTranscriptionException([cached]);
      }
      if (cached.status == AsrChunkStatus.succeeded && cached.text != null) {
        final isSubtitleFormat =
            _responseFormat == 'srt' || _responseFormat == 'vtt';
        final cachedSubtitle = isSubtitleFormat ? cached.subtitle : null;
        final cachedOutputFormat = isSubtitleFormat && cachedSubtitle != null
            ? _responseFormat
            : 'txt';
        onProgress?.call(
          AsrRequestProgress(
            phase: AsrRequestPhase.chunkCompleted,
            chunkIndex: 1,
            chunkCount: 1,
            completedChunkCount: ++_completedChunkCount,
          ),
        );
        return AsrResult(
          text: cached.text!,
          subtitle: cachedSubtitle,
          outputFormat: cachedOutputFormat,
          segments: cached.segments,
          words: cached.words,
          chunks: [cached],
        );
      }
    }

    await AppLogService.info(
      'AsrService',
      '开始转写 (URL): ${sanitizeAsrDiagnostic(audioUrl, apiKey: config.apiKey)}',
    );

    final stopwatch = Stopwatch()..start();
    final sharedParams = _buildSharedParams();
    sharedParams['file'] = trimmed;
    final requestBody = jsonEncode(sharedParams);

    // Capture diagnostics
    lastRequestBody = Map<String, dynamic>.from(
      _sanitizeAsrDiagnosticValue(sharedParams, config.apiKey) as Map,
    );
    lastRequestUrl = sanitizeAsrDiagnostic(
      config.transcribeUrl,
      apiKey: config.apiKey,
    );
    lastRequestHeaders = {
      if (config.apiKey.isNotEmpty) 'Authorization': 'Bearer [REDACTED]',
    };
    lastResponseData = null;
    lastResponseStatusCode = null;
    lastResponseHeaders = null;

    final attempt = createChunk(AsrChunkStatus.uncertain);
    try {
      await onChunkAttempt?.call(attempt);
    } catch (error) {
      throw AsrChunkedTranscriptionException(
        priorChunks,
        cause: _AsrChunkCallbackException(error, config.apiKey),
      );
    }

    late final Response<dynamic> response;
    try {
      _startRequestTimer();
      response = await _dio.post(
        config.transcribeUrl,
        data: requestBody,
        options: Options(
          headers: {'Content-Type': 'application/json'},
          followRedirects: false,
          sendTimeout: sendTimeoutForBytes(utf8.encode(requestBody).length),
          receiveTimeout: _dio.options.receiveTimeout ?? receiveTimeoutFallback,
        ),
        cancelToken: cancelToken,
        onSendProgress: (sent, total) =>
            _reportSendProgress(onProgress, sent, total),
        onReceiveProgress: (received, total) =>
            _reportReceiveProgress(onProgress, received, total),
      );
    } on DioException catch (e) {
      _captureDioExceptionDiagnostics(e);
      if (CancelToken.isCancel(e)) rethrow;
      if (e.response != null) {
        _reportResponseReceived(onProgress);
      }
      final failure = createChunk(
        _isOutcomeUncertain(e)
            ? AsrChunkStatus.uncertain
            : AsrChunkStatus.failed,
        error: e,
        stage: _requestFailureStage(e),
      );
      await reportChunk(failure);
      if (failure.status == AsrChunkStatus.uncertain) {
        throw AsrChunkedTranscriptionException([failure]);
      }
      throw _diagnostic(e, stage: _requestFailureStage(e));
    } on Object catch (e) {
      final failure = createChunk(AsrChunkStatus.uncertain, error: e);
      await reportChunk(failure);
      throw AsrChunkedTranscriptionException([failure]);
    }

    stopwatch.stop();
    _activeRequestStopwatch?.stop();
    _completedRequestCount++;
    onProgress?.call(
      AsrRequestProgress(
        phase: AsrRequestPhase.responseReceived,
        elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
        phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.responseReceived),
        completedRequestCount: _completedRequestCount,
      ),
    );
    _captureResponseDiagnostics(response);

    late final AsrResult parsed;
    try {
      _throwIfResponseOutcomeUncertain(response);
      parsed = _parseResponse(response.data);
    } on Object catch (e) {
      final failure = createChunk(
        e is _AsrProviderErrorResponseException
            ? AsrChunkStatus.failed
            : AsrChunkStatus.uncertain,
        error: e,
        stage: e is _AsrProviderErrorResponseException
            ? AsrFailureStage.response
            : AsrFailureStage.parsing,
      );
      await reportChunk(failure);
      if (failure.status == AsrChunkStatus.uncertain) {
        throw AsrChunkedTranscriptionException([failure]);
      }
      rethrow;
    }

    await AppLogService.info(
      'AsrService',
      '转写完成 (URL): ${stopwatch.elapsedMilliseconds}ms, 文本长度=${parsed.text.length}',
    );
    final completed = AsrChunkResult(
      index: 0,
      startSeconds: 0,
      endSeconds: 0,
      totalChunks: 1,
      status: AsrChunkStatus.succeeded,
      text: parsed.text,
      subtitle: parsed.subtitle,
      segments: parsed.segments,
      words: parsed.words,
    );
    await reportChunk(completed);
    onProgress?.call(
      AsrRequestProgress(
        phase: AsrRequestPhase.chunkCompleted,
        chunkIndex: 1,
        chunkCount: 1,
        completedChunkCount: ++_completedChunkCount,
      ),
    );
    return AsrResult(
      text: parsed.text,
      processingTimeMs: stopwatch.elapsedMilliseconds,
      subtitle: parsed.subtitle,
      outputFormat: parsed.outputFormat,
      segments: parsed.segments,
      words: parsed.words,
      chunks: [completed],
    );
  }

  // ── Internal ─────────────────────────────────────────────────────

  String get _responseFormat {
    final typeConfig = config.typeConfig;
    if (typeConfig['enableResponseFormat'] == true &&
        typeConfig['responseFormat'] is String) {
      return typeConfig['responseFormat'] as String;
    }
    return 'json';
  }

  /// Build the shared request parameters (model, language, response_format,
  /// temperature, etc.) as a JSON-compatible map.
  Map<String, dynamic> _buildSharedParams({Set<String>? jsonCustomParamNames}) {
    final params = <String, dynamic>{'model': config.model};

    final tc = config.typeConfig;

    // response_format
    params['response_format'] = _responseFormat;

    // language
    final effectiveLang = config.effectiveLanguage;
    if (effectiveLang != null && effectiveLang.isNotEmpty) {
      params['language'] = effectiveLang;
    }

    // temperature
    if (tc['enableTemperature'] == true && tc.containsKey('temperature')) {
      params['temperature'] = (tc['temperature'] as num).toDouble();
    }

    // timestamp_granularities is an array and only applies to verbose_json.
    if (_responseFormat == 'verbose_json' &&
        tc['enableTimestampGranularities'] == true &&
        tc.containsKey('timestampGranularities')) {
      final rawGranularities = tc['timestampGranularities'];
      final granularities = rawGranularities is List
          ? rawGranularities.whereType<String>().toList()
          : rawGranularities is String && rawGranularities.isNotEmpty
              ? [rawGranularities]
              : <String>[];
      if (granularities.isNotEmpty) {
        params['timestamp_granularities'] = granularities;
      }
    }

    // prompt
    if (tc['enablePrompt'] == true && tc.containsKey('prompt')) {
      final prompt = tc['prompt'] as String;
      if (prompt.trim().isNotEmpty) {
        params['prompt'] = prompt;
      }
    }

    // Custom parameters extend configured fields but cannot replace required
    // transport fields or the explicitly configured response format.
    const reservedParams = {
      'file',
      'model',
      'response_format',
      'timestamp_granularities',
      'timestamp_granularities[]',
    };
    for (final param in config.customParams) {
      final name = param.paramName.trim();
      if (name.isEmpty ||
          reservedParams.contains(name) ||
          params.containsKey(name)) {
        continue;
      }
      final value = param.defaultValue.trim();
      if (value.isEmpty) continue;
      params[name] = _parseParamValue(value, param.type);
      if (param.type == 'json') jsonCustomParamNames?.add(name);
    }

    return params;
  }

  /// Transcribe a large WAV file by chunking, transcribing each chunk,
  /// and concatenating results.
  Future<AsrResult> _transcribeChunked(
    Uint8List wavBytes,
    String audioFormat, {
    required int sourceAudioBytesLength,
    required String compression,
    CancelToken? cancelToken,
    AsrProgressCallback? onProgress,
    List<AsrChunkResult> priorChunks = const [],
    AsrChunkResultCallback? onChunkResult,
    AsrChunkResultCallback? onChunkAttempt,
  }) async {
    // Map chunking config string to enum
    final chunkMethod = switch (config.chunking) {
      'silence' => AudioChunkMethod.silence,
      'fixedDuration' => AudioChunkMethod.fixedDuration,
      'fixedSize' => AudioChunkMethod.fixedSize,
      _ => throw Exception('未知的切块方式: ${config.chunking}'),
    };

    final wavInfo = parseWavHeader(wavBytes);
    final singlePcmFrame = wavInfo.totalSamples > 1
        ? materializeFirstWavFrame(wavBytes)
        : canonicalizePcmWav(wavBytes);
    final encodedSingleFrame = compression == 'none'
        ? (singlePcmFrame, audioFormat)
        : await _applyCompression(
            singlePcmFrame,
            audioFormat,
            cancelToken: cancelToken,
            compression: compression,
          );
    final singleFrameBodyBytes = _measureUploadRequestBodyBytes(
      encodedSingleFrame.$1,
      encodedSingleFrame.$2,
      config.uploadMethod,
    );
    if (!_fitsUploadBudget(encodedSingleFrame.$1, singleFrameBodyBytes)) {
      throw _uploadSizeLimitException(
        sourceAudioBytesLength: sourceAudioBytesLength,
        processedAudioBytesLength: singlePcmFrame.length,
        encodedAudioBytesLength: encodedSingleFrame.$1.length,
        requestBodyBytes: singleFrameBodyBytes,
        explanation: '当前预算无法容纳单个 PCM 帧的编码文件及协议开销。',
      );
    }

    const maxAdaptiveSplitDepth = 32;
    const maxPreparedChunks = 10000;
    var maxChunkBytes = wavInfo.dataSize;
    if (chunkMethod == AudioChunkMethod.fixedSize) {
      // Seed fixed-size chunking with a conservative PCM WAV payload budget.
      // Compression can change the size in either direction, so every result
      // is measured and adaptively split below using its exact request body.
      final emptyWavBodyBytes = _measureUploadRequestBodyBytes(
        Uint8List(0),
        'wav',
        config.uploadMethod,
      );
      final encodedPayloadBudget = config.maxFileSizeBytes - emptyWavBodyBytes;
      final wavFileBudget = config.uploadMethod == AudioUploadMethod.base64Json
          ? (encodedPayloadBudget ~/ 4) * 3
          : encodedPayloadBudget;
      final suggestedChunkBytes = wavFileBudget - 44;
      maxChunkBytes = suggestedChunkBytes > wavInfo.bytesPerFrame
          ? suggestedChunkBytes
          : wavInfo.bytesPerFrame;
      if (maxChunkBytes > wavInfo.dataSize) {
        maxChunkBytes = wavInfo.dataSize;
      }

      // Do not allocate an unbounded initial chunk list for very small caps.
      // Larger seeds are still refined against the exact encoded request size.
      final maxChunkFrames = maxChunkBytes ~/ wavInfo.bytesPerFrame;
      final minimumFramesPerChunk =
          (wavInfo.totalSamples + maxPreparedChunks - 1) ~/ maxPreparedChunks;
      if (maxChunkFrames < minimumFramesPerChunk) {
        maxChunkBytes = minimumFramesPerChunk * wavInfo.bytesPerFrame;
        if (maxChunkBytes > wavInfo.dataSize) {
          maxChunkBytes = wavInfo.dataSize;
        }
      }
    }
    final chunker = AudioChunker(
      config: AudioChunkConfig(maxChunkBytes: maxChunkBytes),
    );
    final initialChunks = await chunker.planAsync(
      wavBytes,
      chunkMethod,
      maxChunks: maxPreparedChunks,
      cancellationSignal: cancelToken?.whenCancel,
      checkCancelled: () => _throwIfAsrCancelled(cancelToken),
    );
    _throwIfAsrCancelled(cancelToken);
    final preparedChunks = <AudioChunk>[];

    Future<
        ({
          bool fits,
          int sourceBytes,
          int encodedBytes,
          int bodyBytes,
          int frameCount,
        })> measureRange(AudioChunk range) async {
      _throwIfAsrCancelled(cancelToken);
      final sourcePcm = chunker.materializeChunk(wavBytes, range);
      final encoded = compression == 'none'
          ? (sourcePcm, audioFormat)
          : await _applyCompression(
              sourcePcm,
              audioFormat,
              cancelToken: cancelToken,
              compression: compression,
            );
      _throwIfAsrCancelled(cancelToken);
      final bodyBytes = _measureUploadRequestBodyBytes(
        encoded.$1,
        encoded.$2,
        config.uploadMethod,
      );
      return (
        fits: _fitsUploadBudget(encoded.$1, bodyBytes),
        sourceBytes: sourcePcm.length,
        encodedBytes: encoded.$1.length,
        bodyBytes: bodyBytes,
        frameCount: (range.endByte - range.startByte) ~/ wavInfo.bytesPerFrame,
      );
    }

    Future<void> prepareWithinBudget(AudioChunk range, int depth) async {
      _throwIfAsrCancelled(cancelToken);
      final measured = await measureRange(range);
      _throwIfAsrCancelled(cancelToken);
      if (measured.fits) {
        if (preparedChunks.length >= maxPreparedChunks) {
          throw Exception('切块数量超过安全上限 $maxPreparedChunks，已停止上传。');
        }
        preparedChunks.add(range);
        return;
      }

      final frameCount = measured.frameCount;
      if (frameCount <= 1) {
        throw _uploadSizeLimitException(
          sourceAudioBytesLength: sourceAudioBytesLength,
          processedAudioBytesLength: measured.sourceBytes,
          encodedAudioBytesLength: measured.encodedBytes,
          requestBodyBytes: measured.bodyBytes,
          explanation: '当前预算无法容纳单个 PCM 帧的编码文件及协议开销。',
        );
      }
      if (depth >= maxAdaptiveSplitDepth) {
        throw _uploadSizeLimitException(
          sourceAudioBytesLength: sourceAudioBytesLength,
          processedAudioBytesLength: measured.sourceBytes,
          encodedAudioBytesLength: measured.encodedBytes,
          requestBodyBytes: measured.bodyBytes,
          explanation: '达到 PCM 细分次数上限，已停止上传。',
        );
      }

      final leftFrames = frameCount ~/ 2;
      final splitByte = range.startByte + leftFrames * wavInfo.bytesPerFrame;
      final splitSecond = range.startSecond + leftFrames / wavInfo.sampleRate;
      await prepareWithinBudget(
        AudioChunk(
          startByte: range.startByte,
          endByte: splitByte,
          startSecond: range.startSecond,
          endSecond: splitSecond,
        ),
        depth + 1,
      );
      await prepareWithinBudget(
        AudioChunk(
          startByte: splitByte,
          endByte: range.endByte,
          startSecond: splitSecond,
          endSecond: range.endSecond,
        ),
        depth + 1,
      );
    }

    for (final range in initialChunks) {
      _throwIfAsrCancelled(cancelToken);
      await prepareWithinBudget(range, 0);
    }

    final planBounds = <({double startSeconds, double endSeconds})>[];
    var plannedOffsetSeconds = 0.0;
    for (final range in preparedChunks) {
      final durationSeconds = (range.endByte - range.startByte) /
          wavInfo.bytesPerFrame /
          wavInfo.sampleRate;
      final endSeconds = plannedOffsetSeconds + durationSeconds;
      planBounds.add((
        startSeconds: plannedOffsetSeconds,
        endSeconds: endSeconds,
      ));
      plannedOffsetSeconds = endSeconds;
    }
    final planFingerprint = fingerprintAsrChunkPlan(planBounds);
    final completeLegacyPlanMatches = _matchesCompleteLegacyChunkPlan(
      priorChunks,
      planBounds,
    );

    await AppLogService.info(
      'AsrService',
      '切块完成: ${preparedChunks.length} 个片段 '
          '(PCM 源文件 ${wavBytes.length} 字节)',
    );

    final chunkResults = <AsrChunkResult>[];

    Future<void> reportChunk(AsrChunkResult chunk) async {
      try {
        await onChunkResult?.call(chunk);
      } catch (error) {
        throw AsrChunkedTranscriptionException(chunkResults, cause: error);
      }
    }

    final texts = <String>[];
    var previousChunkText = '';
    final segments = <AsrTranscriptSegment>[];
    final words = <AsrTranscriptSegment>[];
    final jsonCustomParamNames = <String>{};
    final sharedParams = _buildSharedParams(
      jsonCustomParamNames: jsonCustomParamNames,
    );

    void appendChunkOutput(AsrChunkResult result, double chunkOffset) {
      final text = result.text ?? '';
      if (text.isNotEmpty) texts.add(text);
      for (final segment in result.segments ?? const []) {
        segments.add(
          AsrTranscriptSegment(
            startSeconds: segment.startSeconds == null
                ? null
                : segment.startSeconds! + chunkOffset,
            endSeconds: segment.endSeconds == null
                ? null
                : segment.endSeconds! + chunkOffset,
            text: segment.text,
          ),
        );
      }
      for (final word in result.words ?? const []) {
        words.add(
          AsrTranscriptSegment(
            startSeconds: word.startSeconds == null
                ? null
                : word.startSeconds! + chunkOffset,
            endSeconds:
                word.endSeconds == null ? null : word.endSeconds! + chunkOffset,
            text: word.text,
          ),
        );
      }
    }

    for (int i = 0; i < preparedChunks.length; i++) {
      final range = preparedChunks[i];
      final chunkOffset = planBounds[i].startSeconds;
      final chunkEndSeconds = planBounds[i].endSeconds;

      final uncertain = priorChunks.where(
        (candidate) =>
            (candidate.planFingerprint == planFingerprint ||
                (candidate.planFingerprint == null &&
                    completeLegacyPlanMatches)) &&
            candidate.index == i &&
            candidate.status == AsrChunkStatus.uncertain &&
            candidate.totalChunks == preparedChunks.length &&
            (candidate.startSeconds - chunkOffset).abs() < 0.001 &&
            (candidate.endSeconds - chunkEndSeconds).abs() < 0.001,
      );
      if (uncertain.isNotEmpty) {
        throw AsrChunkedTranscriptionException([...chunkResults, ...uncertain]);
      }

      final previous = priorChunks.where(
        (candidate) =>
            (candidate.planFingerprint == planFingerprint ||
                (candidate.planFingerprint == null &&
                    completeLegacyPlanMatches)) &&
            candidate.index == i &&
            candidate.status == AsrChunkStatus.succeeded &&
            candidate.text != null &&
            candidate.totalChunks == preparedChunks.length &&
            (candidate.startSeconds - chunkOffset).abs() < 0.001 &&
            (candidate.endSeconds - chunkEndSeconds).abs() < 0.001,
      );
      if (previous.length == 1) {
        final cached = previous.single;
        chunkResults.add(cached);
        previousChunkText = cached.text ?? '';
        appendChunkOutput(cached, chunkOffset);
        onProgress?.call(
          AsrRequestProgress(
            phase: AsrRequestPhase.chunkCompleted,
            chunkIndex: i + 1,
            chunkCount: preparedChunks.length,
            completedChunkCount: ++_completedChunkCount,
          ),
        );
        continue;
      }

      // Materialize and encode only the next upload. Cached successful chunks
      // above skip this allocation entirely.
      late final Uint8List sourceChunk;
      try {
        sourceChunk = chunker.materializeChunk(wavBytes, range);
      } on Object catch (error) {
        if (error is DioException && CancelToken.isCancel(error)) rethrow;
        _throwIfAsrCancelled(cancelToken);
        final diagnostic = _diagnostic(
          error,
          stage: AsrFailureStage.preprocessing,
          chunkIndex: i + 1,
          chunkCount: preparedChunks.length,
        );
        final failure = AsrChunkResult.withDiagnostic(
          index: i,
          startSeconds: chunkOffset,
          endSeconds: chunkEndSeconds,
          totalChunks: preparedChunks.length,
          planFingerprint: planFingerprint,
          status: AsrChunkStatus.failed,
          diagnostic: diagnostic,
        );
        chunkResults.add(failure);
        await reportChunk(failure);
        throw AsrChunkedTranscriptionException(chunkResults);
      }
      late final (Uint8List, String) encodedChunk;
      try {
        encodedChunk = compression == 'none'
            ? (sourceChunk, audioFormat)
            : await _applyCompression(
                sourceChunk,
                audioFormat,
                cancelToken: cancelToken,
                compression: compression,
              );
      } on Object catch (error) {
        if (error is DioException && CancelToken.isCancel(error)) rethrow;
        _throwIfAsrCancelled(cancelToken);
        final diagnostic = _diagnostic(
          error,
          stage: AsrFailureStage.encoding,
          chunkIndex: i + 1,
          chunkCount: preparedChunks.length,
        );
        final failure = AsrChunkResult.withDiagnostic(
          index: i,
          startSeconds: chunkOffset,
          endSeconds: chunkEndSeconds,
          totalChunks: preparedChunks.length,
          planFingerprint: planFingerprint,
          status: AsrChunkStatus.failed,
          diagnostic: diagnostic,
        );
        chunkResults.add(failure);
        await reportChunk(failure);
        throw AsrChunkedTranscriptionException(chunkResults);
      }

      // ── Prompt carrying: pass previous chunk's text as prompt ──
      var chunkParams = Map<String, dynamic>.from(sharedParams);
      var chunkCustomParamNames = Set<String>.from(jsonCustomParamNames);
      if (i > 0 && previousChunkText.isNotEmpty) {
        final previousText = previousChunkText;
        final previousRunes = previousText.runes.toList();
        final promptSuffix = String.fromCharCodes(
          previousRunes.skip(
            previousRunes.length > 100 ? previousRunes.length - 100 : 0,
          ),
        );
        final configuredPromptValue = sharedParams['prompt'];
        final configuredPrompt = configuredPromptValue is String
            ? configuredPromptValue
            : configuredPromptValue == null
                ? null
                : jsonEncode(configuredPromptValue);
        chunkParams['prompt'] =
            configuredPrompt == null || configuredPrompt.isEmpty
                ? promptSuffix
                : '$configuredPrompt\n$promptSuffix';
        chunkCustomParamNames.remove('prompt');
        final promptBodyBytes = _measureUploadRequestBodyBytes(
          encodedChunk.$1,
          encodedChunk.$2,
          config.uploadMethod,
          sharedParams: chunkParams,
          jsonCustomParamNames: chunkCustomParamNames,
        );
        if (promptBodyBytes > config.maxFileSizeBytes) {
          // Prompt carrying is best effort. Keep the chunk if its audio and
          // configured fields fit without the prior transcript suffix.
          chunkParams = Map<String, dynamic>.from(sharedParams);
          chunkCustomParamNames = Set<String>.from(jsonCustomParamNames);
        }
      }

      final encodedChunkBodyBytes = _measureUploadRequestBodyBytes(
        encodedChunk.$1,
        encodedChunk.$2,
        config.uploadMethod,
        sharedParams: chunkParams,
        jsonCustomParamNames: chunkCustomParamNames,
      );
      if (!_fitsUploadBudget(encodedChunk.$1, encodedChunkBodyBytes)) {
        final sizeLimit = _uploadSizeLimitException(
          sourceAudioBytesLength: sourceAudioBytesLength,
          processedAudioBytesLength: sourceChunk.length,
          encodedAudioBytesLength: encodedChunk.$1.length,
          requestBodyBytes: encodedChunkBodyBytes,
          explanation: '重新编码后的片段超过上传预算，已在记录请求尝试前停止上传。',
          stage: AsrFailureStage.encoding,
        );
        final diagnostic = _diagnostic(
          sizeLimit,
          stage: AsrFailureStage.encoding,
          chunkIndex: i + 1,
          chunkCount: preparedChunks.length,
        );
        final failure = AsrChunkResult.withDiagnostic(
          index: i,
          startSeconds: chunkOffset,
          endSeconds: chunkEndSeconds,
          totalChunks: preparedChunks.length,
          planFingerprint: planFingerprint,
          status: AsrChunkStatus.failed,
          diagnostic: diagnostic,
        );
        chunkResults.add(failure);
        await reportChunk(failure);
        throw AsrChunkedTranscriptionException(chunkResults, cause: sizeLimit);
      }

      final mimeTypeString = getMimeType(encodedChunk.$2);
      final mimeType = mimeTypeString.contains('/')
          ? DioMediaType.parse(mimeTypeString)
          : null;
      final attempt = AsrChunkResult(
        index: i,
        startSeconds: chunkOffset,
        endSeconds: chunkEndSeconds,
        totalChunks: preparedChunks.length,
        planFingerprint: planFingerprint,
        status: AsrChunkStatus.uncertain,
      );
      try {
        await onChunkAttempt?.call(attempt);
      } catch (error) {
        throw AsrChunkedTranscriptionException(chunkResults, cause: error);
      }
      AsrChunkResult? completedChunk;
      var responseReceived = false;
      try {
        final response = await _sendTranscriptionRequest(
          sharedParams: chunkParams,
          audioBytes: encodedChunk.$1,
          fileName: 'audio.${encodedChunk.$2}',
          sourceAudioBytesLength: sourceAudioBytesLength,
          processedAudioBytesLength: sourceChunk.length,
          mimeType: mimeType,
          jsonCustomParamNames: chunkCustomParamNames,
          cancelToken: cancelToken,
          onProgress: onProgress,
          chunkIndex: i + 1,
          chunkCount: preparedChunks.length,
        );
        responseReceived = true;
        _captureResponseDiagnostics(response);
        _throwIfResponseOutcomeUncertain(response);
        final result = _parseResponse(response.data, allowEmptyText: true);
        final chunkText = result.text.trim().isEmpty ? '' : result.text;
        previousChunkText = chunkText;
        completedChunk = AsrChunkResult(
          index: i,
          startSeconds: chunkOffset,
          endSeconds: chunkEndSeconds,
          totalChunks: preparedChunks.length,
          planFingerprint: planFingerprint,
          status: AsrChunkStatus.succeeded,
          text: chunkText,
          segments: result.segments,
          words: result.words,
        );
        chunkResults.add(completedChunk);
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        previousChunkText = '';
        _captureDioExceptionDiagnostics(e);
        if (e.response != null) {
          _reportResponseReceived(
            onProgress,
            chunkIndex: i + 1,
            chunkCount: preparedChunks.length,
          );
        }
        await AppLogService.warning(
          'AsrService',
          '切块 ${i + 1}/${preparedChunks.length} 转写失败: ${_diagnosticError(e, stage: _requestFailureStage(e), chunkIndex: i + 1, chunkCount: preparedChunks.length)}',
        );
        final diagnostic = _diagnostic(
          e,
          stage: _requestFailureStage(e),
          chunkIndex: i + 1,
          chunkCount: preparedChunks.length,
        );
        final failedChunk = AsrChunkResult.withDiagnostic(
          index: i,
          startSeconds: chunkOffset,
          endSeconds: chunkEndSeconds,
          totalChunks: preparedChunks.length,
          planFingerprint: planFingerprint,
          status: _isOutcomeUncertain(e)
              ? AsrChunkStatus.uncertain
              : AsrChunkStatus.failed,
          diagnostic: diagnostic,
        );
        chunkResults.add(failedChunk);
        await reportChunk(failedChunk);
        if (failedChunk.status == AsrChunkStatus.uncertain) {
          throw AsrChunkedTranscriptionException(chunkResults);
        }
      } on Exception catch (e) {
        previousChunkText = '';
        final failureStage = e is _AsrProviderErrorResponseException
            ? AsrFailureStage.response
            : responseReceived
                ? AsrFailureStage.parsing
                : AsrFailureStage.request;
        await AppLogService.warning(
          'AsrService',
          '切块 ${i + 1}/${preparedChunks.length} 转写失败: ${_diagnosticError(e, stage: failureStage, chunkIndex: i + 1, chunkCount: preparedChunks.length)}',
        );
        final publicStatus =
            responseReceived ? AsrChunkStatus.failed : AsrChunkStatus.uncertain;
        final recoveryStatus =
            responseReceived && e is! _AsrProviderErrorResponseException
                ? AsrChunkStatus.uncertain
                : publicStatus;
        final diagnostic = _diagnostic(
          e,
          stage: failureStage,
          chunkIndex: i + 1,
          chunkCount: preparedChunks.length,
        );
        final failedChunk = AsrChunkResult.withDiagnostic(
          index: i,
          startSeconds: chunkOffset,
          endSeconds: chunkEndSeconds,
          totalChunks: preparedChunks.length,
          planFingerprint: planFingerprint,
          status: publicStatus,
          diagnostic: diagnostic,
        );
        chunkResults.add(failedChunk);
        final recoveryChunk = recoveryStatus == publicStatus
            ? failedChunk
            : AsrChunkResult.withDiagnostic(
                index: i,
                startSeconds: chunkOffset,
                endSeconds: chunkEndSeconds,
                totalChunks: preparedChunks.length,
                planFingerprint: planFingerprint,
                status: recoveryStatus,
                diagnostic: diagnostic,
              );
        await reportChunk(recoveryChunk);
        if (recoveryStatus == AsrChunkStatus.uncertain) {
          throw AsrChunkedTranscriptionException(
            chunkResults,
            recoveryChunks: [
              for (final chunk in chunkResults)
                if (chunk.index == i) recoveryChunk else chunk,
            ],
          );
        }
      }
      if (completedChunk != null) {
        await reportChunk(completedChunk);
        onProgress?.call(
          AsrRequestProgress(
            phase: AsrRequestPhase.chunkCompleted,
            chunkIndex: i + 1,
            chunkCount: preparedChunks.length,
            completedChunkCount: ++_completedChunkCount,
          ),
        );
        appendChunkOutput(completedChunk, chunkOffset);
        await AppLogService.info(
          'AsrService',
          '切块 $i/${preparedChunks.length} 转写完成',
        );
      }
    }

    // Chunks are strictly non-overlapping (see AudioChunker), so results
    // are concatenated directly. Overlap dedup would be wrong here: for
    // non-overlapping audio it can remove legitimate repeated text at
    // chunk boundaries.
    if (chunkResults.any((chunk) => chunk.status != AsrChunkStatus.succeeded)) {
      throw AsrChunkedTranscriptionException(chunkResults);
    }

    final isSubtitleFormat =
        _responseFormat == 'srt' || _responseFormat == 'vtt';
    final subtitle = isSubtitleFormat
        ? _formatSubtitle(segments, _responseFormat) ??
            (_responseFormat == 'vtt' ? 'WEBVTT' : '')
        : null;
    return AsrResult(
      text: texts.join(' '),
      processingTimeMs: 0,
      subtitle: subtitle,
      outputFormat: isSubtitleFormat ? _responseFormat : 'txt',
      segments: segments.isEmpty ? null : List.unmodifiable(segments),
      words: words.isEmpty ? null : List.unmodifiable(words),
      chunks: List.unmodifiable(chunkResults),
    );
  }

  /// Send the transcription request using the specified [method].
  Future<Response<dynamic>> _sendTranscriptionRequest({
    required Map<String, dynamic> sharedParams,
    required Uint8List audioBytes,
    required String fileName,
    required int sourceAudioBytesLength,
    required int processedAudioBytesLength,
    required DioMediaType? mimeType,
    required Set<String> jsonCustomParamNames,
    AudioUploadMethod? method,
    CancelToken? cancelToken,
    AsrProgressCallback? onProgress,
    int chunkIndex = 1,
    int chunkCount = 1,
  }) async {
    final effectiveMethod = method ?? config.uploadMethod;
    final diagnosticFields = Map<String, dynamic>.from(sharedParams);

    switch (effectiveMethod) {
      case AudioUploadMethod.multipart:
        final formData = _buildMultipartFormData(
          sharedParams: sharedParams,
          audioBytes: audioBytes,
          fileName: fileName,
          mimeType: mimeType,
          jsonCustomParamNames: jsonCustomParamNames,
        );
        final requestBodyBytes = formData.length;
        diagnosticFields['file'] =
            '$fileName (${audioBytes.length} encoded bytes, '
            '${mimeType?.mimeType ?? 'unknown'})';
        diagnosticFields['uploadSizeDiagnostics'] = {
          'sourceAudioBytes': sourceAudioBytesLength,
          'processedAudioBytes': processedAudioBytesLength,
          'encodedAudioBytes': audioBytes.length,
          'requestBodyBytes': requestBodyBytes,
        };

        _captureDiagnostics(diagnosticFields);
        if (requestBodyBytes > config.maxFileSizeBytes) {
          throw _uploadSizeLimitException(
            sourceAudioBytesLength: sourceAudioBytesLength,
            processedAudioBytesLength: processedAudioBytesLength,
            encodedAudioBytesLength: audioBytes.length,
            requestBodyBytes: requestBodyBytes,
            explanation: 'Multipart 请求体包含文件、字段和边界开销。',
          );
        }

        _startRequestTimer();
        final response = await _dio.post(
          config.transcribeUrl,
          data: formData,
          options: Options(
            followRedirects: false,
            sendTimeout: sendTimeoutForBytes(formData.length),
            receiveTimeout:
                _dio.options.receiveTimeout ?? receiveTimeoutFallback,
          ),
          cancelToken: cancelToken,
          onSendProgress: (sent, total) => _reportSendProgress(
            onProgress,
            sent,
            total,
            chunkIndex: chunkIndex,
            chunkCount: chunkCount,
          ),
          onReceiveProgress: (received, total) => _reportReceiveProgress(
            onProgress,
            received,
            total,
            chunkIndex: chunkIndex,
            chunkCount: chunkCount,
          ),
        );
        _reportResponseReceived(
          onProgress,
          chunkIndex: chunkIndex,
          chunkCount: chunkCount,
        );
        return response;

      case AudioUploadMethod.base64Json:
        final requestBodyBytes = _measureBase64JsonBodyBytes(
          sharedParams,
          audioBytes,
        );
        diagnosticFields['file'] =
            '$fileName (${audioBytes.length} encoded bytes, base64)';
        diagnosticFields['uploadSizeDiagnostics'] = {
          'sourceAudioBytes': sourceAudioBytesLength,
          'processedAudioBytes': processedAudioBytesLength,
          'encodedAudioBytes': audioBytes.length,
          'requestBodyBytes': requestBodyBytes,
        };

        _captureDiagnostics(diagnosticFields);
        if (requestBodyBytes > config.maxFileSizeBytes) {
          throw _uploadSizeLimitException(
            sourceAudioBytesLength: sourceAudioBytesLength,
            processedAudioBytesLength: processedAudioBytesLength,
            encodedAudioBytesLength: audioBytes.length,
            requestBodyBytes: requestBodyBytes,
            explanation: 'Base64 与 JSON 字段开销计入请求体预算。',
          );
        }

        final requestParams = Map<String, dynamic>.from(sharedParams)
          ..['file'] = base64Encode(audioBytes);
        final requestBody = jsonEncode(requestParams);
        final actualRequestBodyBytes = utf8.encode(requestBody).length;
        if (actualRequestBodyBytes > config.maxFileSizeBytes) {
          throw _uploadSizeLimitException(
            sourceAudioBytesLength: sourceAudioBytesLength,
            processedAudioBytesLength: processedAudioBytesLength,
            encodedAudioBytesLength: audioBytes.length,
            requestBodyBytes: actualRequestBodyBytes,
            explanation: 'Base64 与 JSON 字段开销计入请求体预算。',
          );
        }
        _startRequestTimer();
        final response = await _dio.post(
          config.transcribeUrl,
          data: requestBody,
          options: Options(
            headers: {'Content-Type': 'application/json'},
            followRedirects: false,
            sendTimeout: sendTimeoutForBytes(actualRequestBodyBytes),
            receiveTimeout:
                _dio.options.receiveTimeout ?? receiveTimeoutFallback,
          ),
          cancelToken: cancelToken,
          onSendProgress: (sent, total) => _reportSendProgress(
            onProgress,
            sent,
            total,
            chunkIndex: chunkIndex,
            chunkCount: chunkCount,
          ),
          onReceiveProgress: (received, total) => _reportReceiveProgress(
            onProgress,
            received,
            total,
            chunkIndex: chunkIndex,
            chunkCount: chunkCount,
          ),
        );
        _reportResponseReceived(
          onProgress,
          chunkIndex: chunkIndex,
          chunkCount: chunkCount,
        );
        return response;

      case AudioUploadMethod.url:
        // Should not be reached — use transcribeFromUrl for URL method.
        throw const _AsrPreDispatchException(
          'URL 上传方式请使用 transcribeFromUrl() 方法，而不是 transcribe()',
        );
    }
  }

  void _reportSendProgress(
    AsrProgressCallback? onProgress,
    int sent,
    int total, {
    int chunkIndex = 1,
    int chunkCount = 1,
  }) {
    onProgress?.call(
      AsrRequestProgress(
        phase: AsrRequestPhase.uploading,
        chunkIndex: chunkIndex,
        chunkCount: chunkCount,
        sentBytes: sent,
        totalSendBytes: total,
        elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
        phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.uploading),
        completedRequestCount: _completedRequestCount,
      ),
    );
    if (total > 0 && sent >= total) {
      onProgress?.call(
        AsrRequestProgress(
          phase: AsrRequestPhase.waiting,
          chunkIndex: chunkIndex,
          chunkCount: chunkCount,
          sentBytes: sent,
          totalSendBytes: total,
          elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
          phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.waiting),
          completedRequestCount: _completedRequestCount,
        ),
      );
    }
  }

  void _reportReceiveProgress(
    AsrProgressCallback? onProgress,
    int received,
    int total, {
    int chunkIndex = 1,
    int chunkCount = 1,
  }) {
    if (_lastProgressPhase == AsrRequestPhase.waiting) {
      onProgress?.call(
        AsrRequestProgress(
          phase: AsrRequestPhase.waiting,
          chunkIndex: chunkIndex,
          chunkCount: chunkCount,
          elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
          phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.waiting),
          completedRequestCount: _completedRequestCount,
        ),
      );
    }
    onProgress?.call(
      AsrRequestProgress(
        phase: AsrRequestPhase.receiving,
        chunkIndex: chunkIndex,
        chunkCount: chunkCount,
        receivedBytes: received,
        totalReceiveBytes: total,
        elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
        phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.receiving),
        completedRequestCount: _completedRequestCount,
      ),
    );
  }

  void _reportResponseReceived(
    AsrProgressCallback? onProgress, {
    int chunkIndex = 1,
    int chunkCount = 1,
  }) {
    if (_lastProgressPhase == AsrRequestPhase.waiting) {
      onProgress?.call(
        AsrRequestProgress(
          phase: AsrRequestPhase.waiting,
          chunkIndex: chunkIndex,
          chunkCount: chunkCount,
          elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
          phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.waiting),
          completedRequestCount: _completedRequestCount,
        ),
      );
    }
    _activeRequestStopwatch?.stop();
    _completedRequestCount++;
    onProgress?.call(
      AsrRequestProgress(
        phase: AsrRequestPhase.responseReceived,
        chunkIndex: chunkIndex,
        chunkCount: chunkCount,
        elapsedMs: _activeRequestStopwatch?.elapsedMilliseconds ?? 0,
        phaseElapsedMs: _phaseElapsedMs(AsrRequestPhase.responseReceived),
        completedRequestCount: _completedRequestCount,
      ),
    );
  }

  void _captureDiagnostics(Map<String, dynamic> diagnosticFields) {
    lastRequestBody = Map<String, dynamic>.from(
      _sanitizeAsrDiagnosticValue(diagnosticFields, config.apiKey) as Map,
    );
    lastRequestUrl = sanitizeAsrDiagnostic(
      config.transcribeUrl,
      apiKey: config.apiKey,
    );
    lastRequestHeaders = {
      if (config.apiKey.isNotEmpty) 'Authorization': 'Bearer [REDACTED]',
    };
    lastResponseData = null;
    lastResponseStatusCode = null;
    lastResponseHeaders = null;
  }

  void _captureResponseDiagnostics(Response<dynamic> response) {
    lastResponseStatusCode = response.statusCode;
    lastResponseData = response.data is Map
        ? Map<String, dynamic>.from(
            _sanitizeAsrDiagnosticValue(response.data as Map, config.apiKey)
                as Map,
          )
        : <String, dynamic>{
            'raw': response.data is String
                ? _sanitizeAsrDiagnosticText(
                    response.data as String,
                    apiKey: config.apiKey,
                  )
                : '[PAYLOAD REDACTED]',
          };
    lastResponseHeaders = _sanitizeAsrDiagnosticHeaders(
      response.headers.map,
      config.apiKey,
    );
  }

  /// Capture response-level diagnostic fields from a [DioException].
  void _captureDioExceptionDiagnostics(DioException e) {
    if (e.response?.data is Map) {
      lastResponseData = Map<String, dynamic>.from(
        _sanitizeAsrDiagnosticValue(e.response!.data as Map, config.apiKey)
            as Map,
      );
    } else if (e.response?.data is String) {
      lastResponseData = <String, dynamic>{
        'raw': _sanitizeAsrDiagnosticText(
          e.response!.data as String,
          apiKey: config.apiKey,
        ),
      };
    } else {
      lastResponseData = null;
    }
    lastResponseStatusCode = e.response?.statusCode;
    lastResponseHeaders = e.response == null
        ? null
        : _sanitizeAsrDiagnosticHeaders(e.response!.headers.map, config.apiKey);
  }

  /// Parse a parameter value string into its proper type.
  static dynamic _parseParamValue(String value, String type) {
    switch (type) {
      case 'number':
        final numVal = num.tryParse(value);
        return numVal ?? value;
      case 'boolean':
        if (value.toLowerCase() == 'true') return true;
        if (value.toLowerCase() == 'false') return false;
        return value;
      case 'json':
        try {
          return jsonDecode(value);
        } catch (_) {
          return value;
        }
      case 'string':
      default:
        return value;
    }
  }

  /// Parse the response shapes supported by the OpenAI transcription API.
  AsrResult _parseResponse(
    dynamic responseData, {
    bool allowEmptyText = false,
  }) {
    final format = _responseFormat;

    if (format == 'text' && responseData is String) {
      if (!allowEmptyText) _requireText(responseData);
      return AsrResult(text: responseData);
    }

    if ((format == 'srt' || format == 'vtt') && responseData is String) {
      final subtitle = responseData;
      if (subtitle.trim().isEmpty) {
        if (allowEmptyText) {
          return AsrResult(
            text: '',
            subtitle: subtitle,
            outputFormat: format,
            segments: const [],
          );
        }
        throw Exception('音频转写返回了空的文本');
      }
      final segments = _parseSubtitleSegments(subtitle);
      if (segments.isEmpty) {
        if (allowEmptyText &&
            format == 'vtt' &&
            _isHeaderOnlyWebVtt(subtitle)) {
          return AsrResult(
            text: '',
            subtitle: subtitle,
            outputFormat: format,
            segments: const [],
          );
        }
        throw Exception('解析音频转写结果失败: 字幕格式异常');
      }
      return AsrResult(
        text: segments.map((segment) => segment.text).join(' '),
        subtitle: subtitle,
        outputFormat: format,
        segments: List.unmodifiable(segments),
      );
    }

    dynamic decoded = responseData;
    if (decoded is String) {
      try {
        decoded = jsonDecode(decoded);
      } on FormatException {
        throw FormatException('解析音频转写结果失败: JSON 格式异常');
      }
    }
    if (decoded is! Map) {
      throw Exception('解析音频转写结果失败: API 返回格式异常');
    }

    final response = Map<String, dynamic>.from(decoded);
    if (response['error'] != null) {
      final error = response['error'];
      final detail = error is Map
          ? error['message'] ??
              _sanitizeAsrDiagnosticValue(error, config.apiKey)
          : error;
      throw _AsrProviderErrorResponseException(
        '音频转写 API 返回错误: ${sanitizeAsrDiagnostic('$detail', apiKey: config.apiKey)}',
      );
    }

    final text = response['text'];
    if (allowEmptyText) {
      if (text is! String) {
        throw Exception('音频转写返回了无效的文本');
      }
    } else {
      _requireText(text);
    }
    final segments = _parseTimedSegments(response['segments']);
    final words = _parseTimedSegments(response['words']);
    return AsrResult(
      text: text as String,
      segments: segments.isEmpty ? null : List.unmodifiable(segments),
      words: words.isEmpty ? null : List.unmodifiable(words),
    );
  }

  void _requireText(dynamic text) {
    if (text is! String || text.trim().isEmpty) {
      throw Exception('音频转写返回了空的文本');
    }
  }

  List<AsrTranscriptSegment> _parseTimedSegments(dynamic rawSegments) {
    if (rawSegments is! List) return const [];
    final segments = <AsrTranscriptSegment>[];
    for (final raw in rawSegments) {
      if (raw is! Map) continue;
      final segment = Map<String, dynamic>.from(raw);
      final text = segment['text'] ?? segment['word'];
      if (text is! String || text.trim().isEmpty) continue;
      final start = segment['start'];
      final end = segment['end'];
      segments.add(
        AsrTranscriptSegment(
          startSeconds: start is num ? start.toDouble() : null,
          endSeconds: end is num ? end.toDouble() : null,
          text: text,
        ),
      );
    }
    return segments;
  }

  List<AsrTranscriptSegment> _parseSubtitleSegments(String subtitle) {
    final normalized = subtitle.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final segments = <AsrTranscriptSegment>[];
    final timecode = RegExp(
      r'^\s*((?:\d+:)?\d{2}:\d{2}[,.]\d{1,3})\s+-->\s+'
      r'((?:\d+:)?\d{2}:\d{2}[,.]\d{1,3})(?:\s+.*)?\s*$',
    );

    for (final block in blocks) {
      final lines = block.split('\n');
      final timecodeIndex = lines.indexWhere((line) => timecode.hasMatch(line));
      if (timecodeIndex < 0) continue;
      final match = timecode.firstMatch(lines[timecodeIndex])!;
      final text = lines
          .skip(timecodeIndex + 1)
          .join(' ')
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .trim();
      if (text.isEmpty) continue;
      segments.add(
        AsrTranscriptSegment(
          startSeconds: _parseSubtitleTime(match.group(1)!),
          endSeconds: _parseSubtitleTime(match.group(2)!),
          text: text,
        ),
      );
    }
    return segments;
  }

  double _parseSubtitleTime(String value) {
    final parts = value.replaceAll(',', '.').split(':');
    final seconds = double.parse(parts.last);
    final minutes = int.parse(parts[parts.length - 2]);
    final hours = parts.length == 3 ? int.parse(parts.first) : 0;
    return hours * 3600 + minutes * 60 + seconds;
  }

  String? _formatSubtitle(List<AsrTranscriptSegment> segments, String format) {
    final timedSegments = segments
        .where(
          (segment) =>
              segment.startSeconds != null && segment.endSeconds != null,
        )
        .toList();
    if (timedSegments.isEmpty) return null;

    final lines = <String>[];
    if (format == 'vtt') {
      lines.addAll(['WEBVTT', '']);
    }
    var cueNumber = 1;
    for (final segment in timedSegments) {
      if (format == 'srt') lines.add('$cueNumber');
      final startSeconds = segment.startSeconds!;
      final endSeconds = segment.endSeconds!;
      final startMilliseconds = (startSeconds * 1000).round();
      final roundedEndMilliseconds = (endSeconds * 1000).round();
      final endMilliseconds = endSeconds > startSeconds &&
              roundedEndMilliseconds <= startMilliseconds
          ? startMilliseconds + 1
          : roundedEndMilliseconds;
      lines.add(
        '${_formatSubtitleTime(startMilliseconds, format)} --> '
        '${_formatSubtitleTime(endMilliseconds, format)}',
      );
      lines.add(segment.text);
      lines.add('');
      cueNumber++;
    }
    return lines.join('\n').trimRight();
  }

  bool _isHeaderOnlyWebVtt(String subtitle) {
    var normalized = subtitle.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (normalized.startsWith('\uFEFF')) {
      normalized = normalized.substring(1);
    }
    final lines = normalized.trim().split('\n');
    if (lines.isEmpty ||
        !RegExp(r'^WEBVTT(?:[ \t]+[^\r\n]*)?$').hasMatch(lines.first)) {
      return false;
    }
    return lines.skip(1).every(_isVttHeaderMetadataLine);
  }

  bool _isVttHeaderMetadataLine(String line) {
    if (RegExp(r'^[A-Za-z][A-Za-z0-9_-]*:[ \t]*[^\r\n]*$').hasMatch(line)) {
      return true;
    }
    final timestampMap = RegExp(
      r'^X-TIMESTAMP-MAP=LOCAL:(\d{2,}:\d{2}:\d{2}\.\d{3}|'
      r'\d{2,}:\d{2}\.\d{3}),MPEGTS:(\d+)$',
    ).firstMatch(line);
    if (timestampMap == null) return false;

    final localParts = timestampMap.group(1)!.split(':');
    final hasHours = localParts.length == 3;
    final minute = int.parse(localParts[hasHours ? 1 : 0]);
    final second = int.parse(localParts[hasHours ? 2 : 1].split('.').first);
    if (minute > 59 || second > 59) return false;

    final mpegts = BigInt.parse(timestampMap.group(2)!);
    return mpegts <= BigInt.from(8589934591);
  }

  String _formatSubtitleTime(int totalMilliseconds, String format) {
    final hours = totalMilliseconds ~/ 3600000;
    final minutes = (totalMilliseconds ~/ 60000) % 60;
    final wholeSeconds = (totalMilliseconds ~/ 1000) % 60;
    final milliseconds = totalMilliseconds % 1000;
    final separator = format == 'srt' ? ',' : '.';
    return '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${wholeSeconds.toString().padLeft(2, '0')}'
        '$separator${milliseconds.toString().padLeft(3, '0')}';
  }
}

// ============================================================================
// Factory Functions
// ============================================================================

/// Resolve the provider-level upload mode used by standalone and task-flow ASR.
AudioUploadMethod asrUploadMethodFromProviderTypeConfig(
  Map<String, dynamic> providerTypeConfig,
) {
  final value = providerTypeConfig['uploadMethod'];
  return AudioUploadMethod.values.firstWhere(
    (method) => method.name == value,
    orElse: () => AudioUploadMethod.multipart,
  );
}

/// Build the ASR service config from the selected model and its provider.
///
/// Request options belong to the model, while upload and audio processing
/// options belong to the provider. Both the standalone ASR page and task-flow
/// use this mapping so identical selections produce identical requests.
AsrConfig createAsrConfigFromProviderModel({
  required String host,
  required String apiKey,
  required ModelConfig model,
  required Map<String, dynamic> providerTypeConfig,
  String? credentialRef,
}) {
  final maxFileSizeMb = providerTypeConfig['maxFileSizeMb'];
  return AsrConfig(
    host: host,
    apiKey: apiKey,
    credentialRef:
        credentialRef ?? providerTypeConfig['credentialRef'] as String?,
    credentialOrigin: providerTypeConfig['credentialOrigin'] as String?,
    credentialConnector:
        providerTypeConfig['credentialConnector'] as String?,
    credentialOwnerType:
        providerTypeConfig['credentialOwnerType'] as String?,
    model: model.modelId,
    typeConfig: Map<String, dynamic>.from(model.typeConfig),
    customParams: model.customParams.map((param) => param.copy()).toList(),
    uploadMethod: asrUploadMethodFromProviderTypeConfig(providerTypeConfig),
    maxFileSizeBytes: maxFileSizeMb is num
        ? (maxFileSizeMb * 1024 * 1024).toInt()
        : AsrConfig.defaultMaxAudioFileSizeBytes,
    preprocessing: providerTypeConfig['preprocessing'] as String? ?? 'none',
    compression: providerTypeConfig['compression'] as String? ?? 'auto',
    chunking: providerTypeConfig['chunking'] as String? ?? 'silence',
    fallbackMethod: providerTypeConfig['fallbackMethod'] as String? ?? 'all',
  );
}

/// Create an [AsrService] from provider configuration fields.
AsrService createAsrServiceFromConfig({
  required String host,
  required String apiKey,
  String model = 'whisper-1',
  String? language,
  Map<String, dynamic> typeConfig = const {},
  List<CustomParam> customParams = const [],
  AudioUploadMethod uploadMethod = AudioUploadMethod.multipart,
  int maxFileSizeBytes = AsrConfig.defaultMaxAudioFileSizeBytes,
}) {
  return AsrService(
    config: AsrConfig(
      host: host,
      apiKey: apiKey,
      model: model,
      language: language,
      typeConfig: typeConfig,
      customParams: customParams,
      uploadMethod: uploadMethod,
      maxFileSizeBytes: maxFileSizeBytes,
    ),
  );
}
