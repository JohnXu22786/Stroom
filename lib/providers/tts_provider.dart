import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:dio/dio.dart';

import 'provider_config.dart';
import 'chat_api_provider.dart';
import 'locale_provider.dart';

import '../utils/audio_utils.dart';
import '../utils/audio_chunker.dart';
import '../utils/http_timeout.dart';
import '../services/provider_credential_resolution.dart';

/// 合成异常 — 携带原始请求体和原始响应体
class SynthesisException implements Exception {
  final String message;
  final String? requestBody;
  final String? responseBody;

  SynthesisException(this.message, {this.requestBody, this.responseBody});

  @override
  String toString() => message;
}

({bool complete, bool supported, int dataOffset, int dataSize})
    _scanPcmWavHeader(List<int> bytes) {
  final view = Uint8List.fromList(bytes);
  if (view.length < 12) {
    return (complete: false, supported: false, dataOffset: 0, dataSize: 0);
  }
  if (String.fromCharCodes(view.sublist(0, 4)) != 'RIFF' ||
      String.fromCharCodes(view.sublist(8, 12)) != 'WAVE') {
    return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
  }

  final riffEnd = 8 + ByteData.sublistView(view).getUint32(4, Endian.little);
  var offset = 12;
  var pcm16 = false;
  var blockAlign = 0;
  while (offset < riffEnd) {
    if (view.length - offset < 8) {
      return (complete: false, supported: false, dataOffset: 0, dataSize: 0);
    }
    final tag = String.fromCharCodes(view.sublist(offset, offset + 4));
    final size =
        ByteData.sublistView(view).getUint32(offset + 4, Endian.little);
    final contentOffset = offset + 8;
    final nextOffset = contentOffset + size + (size.isOdd ? 1 : 0);
    if (nextOffset > riffEnd) {
      return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
    }
    if (tag == 'fmt ') {
      if (size < 16) {
        return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
      }
      if (view.length - contentOffset < 16) {
        return (complete: false, supported: false, dataOffset: 0, dataSize: 0);
      }
      final fmt = ByteData.sublistView(view);
      final encoding = fmt.getUint16(contentOffset, Endian.little);
      final channels = fmt.getUint16(contentOffset + 2, Endian.little);
      blockAlign = fmt.getUint16(contentOffset + 12, Endian.little);
      final bitsPerSample = fmt.getUint16(contentOffset + 14, Endian.little);
      var isPcm = encoding == 1;
      if (encoding == 0xfffe) {
        if (size < 40) {
          return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
        }
        if (view.length - contentOffset < 40) {
          return (
            complete: false,
            supported: false,
            dataOffset: 0,
            dataSize: 0,
          );
        }
        final extensionSize = fmt.getUint16(contentOffset + 16, Endian.little);
        final validBits = fmt.getUint16(contentOffset + 18, Endian.little);
        final subtype = fmt.getUint16(contentOffset + 24, Endian.little);
        final subtypeHigh = fmt.getUint16(contentOffset + 26, Endian.little);
        const pcmGuidSuffix = [
          0x00, 0x00, // Data2
          0x10, 0x00, // Data3
          0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71, // Data4
        ];
        var supportedGuid = true;
        for (var index = 0; index < pcmGuidSuffix.length; index++) {
          if (view[contentOffset + 28 + index] != pcmGuidSuffix[index]) {
            supportedGuid = false;
            break;
          }
        }
        isPcm = extensionSize >= 22 &&
            validBits > 0 &&
            validBits <= bitsPerSample &&
            subtype == 1 &&
            subtypeHigh == 0 &&
            supportedGuid;
      }
      pcm16 = isPcm &&
          channels > 0 &&
          bitsPerSample == 16 &&
          blockAlign == channels * 2;
      if (!pcm16) {
        return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
      }
    } else if (tag == 'data') {
      if (!pcm16 || blockAlign == 0) {
        return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
      }
      final dataSize = size == 0 && riffEnd <= contentOffset ? -1 : size;
      return (
        complete: view.length >= contentOffset,
        supported: true,
        dataOffset: contentOffset,
        dataSize: dataSize,
      );
    }
    if (view.length < nextOffset) {
      return (complete: false, supported: false, dataOffset: 0, dataSize: 0);
    }
    offset = nextOffset;
  }
  return (complete: true, supported: false, dataOffset: 0, dataSize: 0);
}

Stream<Uint8List> _applyVolumeToPcmStream(
  Stream<Uint8List> source,
  double volume,
  String requestedFormat,
) async* {
  if (!volume.isFinite || volume < 0 || volume == 1.0) {
    yield* source;
    return;
  }

  var mode = 'detect';
  final rawPcmWasRequested = requestedFormat.toLowerCase() == 'pcm';
  final pending = <int>[];
  int? carryByte;
  var wavDataRemaining = 0;

  Uint8List scaleSamples(Uint8List bytes, {bool flush = false}) {
    final input =
        carryByte == null ? bytes : Uint8List.fromList([carryByte!, ...bytes]);
    carryByte = null;
    final completeLength = input.length & ~1;
    final output = Uint8List.fromList(input);
    final samples = ByteData.sublistView(output, 0, completeLength);
    for (var offset = 0; offset < completeLength; offset += 2) {
      final sample = samples.getInt16(offset, Endian.little);
      samples.setInt16(
        offset,
        (sample * volume).round().clamp(-32768, 32767),
        Endian.little,
      );
    }
    if (completeLength < input.length && !flush) {
      carryByte = input.last;
      return Uint8List.sublistView(output, 0, completeLength);
    }
    return output;
  }

  await for (final chunk in source) {
    if (chunk.isEmpty) continue;
    if (mode == 'passthrough') {
      yield chunk;
      continue;
    }
    if (mode == 'raw') {
      yield scaleSamples(chunk);
      continue;
    }
    if (mode == 'wav') {
      final count = wavDataRemaining < 0 || chunk.length < wavDataRemaining
          ? chunk.length
          : wavDataRemaining;
      if (count > 0) {
        if (wavDataRemaining >= 0) wavDataRemaining -= count;
        yield scaleSamples(
          Uint8List.sublistView(chunk, 0, count),
          flush: wavDataRemaining == 0,
        );
      }
      if (count < chunk.length) yield Uint8List.sublistView(chunk, count);
      continue;
    }

    pending.addAll(chunk);
    if (pending.length < 12) continue;
    final isWave = String.fromCharCodes(pending.take(4)) == 'RIFF' &&
        String.fromCharCodes(pending.skip(8).take(4)) == 'WAVE';
    if (isWave) {
      final scan = _scanPcmWavHeader(pending);
      if (!scan.complete) continue;
      if (!scan.supported) {
        mode = 'passthrough';
        yield Uint8List.fromList(pending);
      } else {
        mode = 'wav';
        wavDataRemaining = scan.dataSize;
        yield Uint8List.fromList(pending.take(scan.dataOffset).toList());
        final payload = pending.skip(scan.dataOffset).toList();
        final count = wavDataRemaining < 0 || payload.length < wavDataRemaining
            ? payload.length
            : wavDataRemaining;
        if (count > 0) {
          if (wavDataRemaining >= 0) wavDataRemaining -= count;
          yield scaleSamples(
            Uint8List.fromList(payload.take(count).toList()),
            flush: wavDataRemaining == 0,
          );
        }
        if (count < payload.length) {
          yield Uint8List.fromList(payload.skip(count).toList());
        }
      }
      pending.clear();
      continue;
    }

    final prefix = Uint8List.fromList(pending);
    var detectedFormat = 'pcm';
    try {
      detectedFormat = detectAudioFormat(prefix);
    } on FormatException {
      detectedFormat = 'unknown';
    }
    if (detectedFormat == 'pcm' &&
        rawPcmWasRequested &&
        !_hasWebmSignature(prefix)) {
      mode = 'raw';
      yield scaleSamples(prefix);
    } else {
      mode = 'passthrough';
      yield prefix;
    }
    pending.clear();
  }

  if (mode == 'detect' && pending.isNotEmpty) {
    final tail = Uint8List.fromList(pending);
    var detectedFormat = 'pcm';
    try {
      detectedFormat = detectAudioFormat(tail);
    } on FormatException {
      detectedFormat = 'unknown';
    }
    if (detectedFormat == 'pcm' &&
        rawPcmWasRequested &&
        !_hasWebmSignature(tail)) {
      yield scaleSamples(tail);
    } else {
      yield tail;
    }
  }
  if (carryByte != null) yield Uint8List.fromList([carryByte!]);
}

bool _hasWebmSignature(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x1a &&
    bytes[1] == 0x45 &&
    bytes[2] == 0xdf &&
    bytes[3] == 0xa3;

/// TTS供应商抽象基类
/// 采用策略模式，为不同的语音合成服务提供统一的调用接口
abstract class BaseTTSProvider {
  /// 供应商名称
  String get name;

  /// 支持的模型列表
  List<String> get supportedModels;

  /// 合成语音，返回完整的音频数据
  /// [text] 要合成的文本
  /// [params] 合成参数（语音、速度、音量、格式等）
  /// [cancelToken] 可选的取消令牌
  Future<Uint8List> synthesize(
    String text, {
    Map<String, dynamic>? params,
    CancelToken? cancelToken,
  });

  /// 流式合成语音，返回音频数据流
  /// [text] 要合成的文本
  /// [params] 合成参数
  Stream<Uint8List> streamSynthesize(
    String text, {
    Map<String, dynamic>? params,
  });

  /// 验证并合并参数
  /// [userParams] 用户提供的参数
  /// 返回验证后的完整参数集
  Map<String, dynamic> validateParams(Map<String, dynamic> userParams);

  /// 获取默认参数配置
  Map<String, dynamic> get defaultParams;

  @override
  String toString() {
    return '$runtimeType(name: "$name", models: $supportedModels)';
  }
}

/// 根据 ProviderConfigItem 创建 TTS provider 实例
///
/// 所有供应商统一走 CustomTTSProvider，不依赖字符串猜测类型。
BaseTTSProvider createProviderFromConfig(
  ProviderConfigItem config, {
  Locale? locale,
}) {
  return CustomTTSProvider(
    baseUrl: config.host,
    apiKey: config.key,
    name: config.providerName,
    locale: locale,
    credentialRef: config.credentialRef,
    credentialOrigin: config.typeConfig['credentialOrigin'] as String?,
    credentialConnector: config.typeConfig['credentialConnector'] as String?,
    credentialOwnerType: config.typeConfig['credentialOwnerType'] as String?,
  );
}

/// 自定义 TTS 供应商 — 通用 HTTP 壳子
///
/// POST 到配置的 baseUrl，自动构建请求体，
/// 并将完整 HTTP 响应体作为原始音频数据返回。
class CustomTTSProvider extends BaseTTSProvider {
  final String _apiKey;
  final String _baseUrl;
  final String _name;
  final Locale? _locale;
  final String? _credentialRef;
  final String? _credentialOrigin;
  final String? _credentialConnector;
  final String? _credentialOwnerType;
  final Dio _dio;

  CustomTTSProvider({
    required String baseUrl,
    String apiKey = '',
    String name = 'custom',
    Locale? locale,
    String? credentialRef,
    String? credentialOrigin,
    String? credentialConnector,
    String? credentialOwnerType,
    @visibleForTesting Dio? dio,
  })  : _baseUrl = baseUrl,
        _apiKey = apiKey,
        _name = name,
        _locale = locale,
        _credentialRef = credentialRef,
        _credentialOrigin = credentialOrigin,
        _credentialConnector = credentialConnector,
        _credentialOwnerType = credentialOwnerType,
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: '',
                headers: {
                  'Content-Type': 'application/json',
                  if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
                  ...openRouterAppHeaders,
                },
                // Layered timeouts: fast-fail on connect/upload issues; the
                // response bound is deliberately long (60 min) — a slow-but-
                // healthy TTS server computing a long utterance must not be
                // dropped (the old 30s receive timeout killed them).
                connectTimeout: const Duration(seconds: 10),
                sendTimeout: const Duration(minutes: 2),
                receiveTimeout: receiveTimeoutFallback,
              ),
            );

  @override
  String get name => _name;

  /// Dio default headers, exposed for testing.
  Map<String, dynamic> get defaultHeaders => _dio.options.headers;

  @override
  List<String> get supportedModels => [];

  Future<String> _resolvedApiKey() async {
    final reference = _credentialRef;
    if (reference == null) return _apiKey;
    final connector = _credentialConnector;
    final ownerType = _credentialOwnerType;
    final approvedOrigin = _credentialOrigin;
    if (connector == null || ownerType == null || approvedOrigin == null) {
      throw StateError('Credential is not approved for this destination.');
    }
    return resolveProviderCredential(
      reference: reference,
      host: _baseUrl,
      approvedOrigin: approvedOrigin,
      connectorType: connector,
      ownerType: ownerType,
    );
  }

  /// 内部参数名列表（这些不会发送到 API）
  static const _internalParamKeys = {
    'format',
    'response_format',
    'sample_rate',
    'stream',
    'volume',
  };

  Map<String, dynamic> _buildBody(String input, Map<String, dynamic> params) {
    final body = <String, dynamic>{};
    // 始终包含 input
    body['input'] = input;
    // 将 params 中所有非内部参数传递给 API
    for (final entry in params.entries) {
      if (!_internalParamKeys.contains(entry.key)) {
        body[entry.key] = entry.value;
      }
    }
    return body;
  }

  double _streamVolume(dynamic rawVolume) {
    if (rawVolume is num) return rawVolume.toDouble();
    if (rawVolume is String) return double.tryParse(rawVolume) ?? 1.0;
    return 1.0;
  }

  Uint8List _applyPcmWavVolume(Uint8List audio, dynamic rawVolume) {
    final volume = rawVolume is num ? rawVolume.toDouble() : 1.0;
    if (!volume.isFinite || volume < 0 || volume == 1.0) return audio;

    // The generic provider has no standard volume request parameter. Apply
    // gain locally when the returned audio is PCM WAV; leave compressed or
    // unsupported WAV encodings byte-for-byte intact.
    late final WavInfo info;
    try {
      info = parseWavHeader(audio);
    } on FormatException {
      return audio;
    }
    if (info.bitsPerSample != 16 || info.blockAlign != info.numChannels * 2) {
      return audio;
    }

    final adjusted = Uint8List.fromList(audio);
    final samples = ByteData.sublistView(
      adjusted,
      info.dataOffset,
      info.dataOffset + info.dataSize,
    );
    for (var offset = 0; offset + 1 < samples.lengthInBytes; offset += 2) {
      final sample = samples.getInt16(offset, Endian.little);
      samples.setInt16(
        offset,
        (sample * volume).round().clamp(-32768, 32767),
        Endian.little,
      );
    }
    return adjusted;
  }

  @override
  Map<String, dynamic> get defaultParams => {
        'voice': 'alloy',
        'speed': 1.0,
        'volume': 1.0,
        'format': 'wav',
        'sample_rate': 24000,
        'response_format': 'wav',
      };

  @override
  Map<String, dynamic> validateParams(Map<String, dynamic> userParams) {
    final params = Map<String, dynamic>.from(defaultParams);
    params.addAll(userParams);
    // 语速/音量范围由模型配置管理，此处不做 provider 级校验
    return params;
  }

  @override
  Future<Uint8List> synthesize(
    String text, {
    Map<String, dynamic>? params,
    CancelToken? cancelToken,
  }) async {
    final apiKey = await _resolvedApiKey();
    if (apiKey.isEmpty) throw Exception('API 密钥未配置');
    final validated = validateParams(params ?? {});
    final body = _buildBody(text, validated);
    final requestBodyStr = jsonEncode(body);

    debugPrint('CustomTTSProvider: POST $_baseUrl - 文本长度: ${text.length}');
    try {
      final response = await _dio.post(
        _baseUrl,
        options: Options(
          headers: {'Authorization': 'Bearer $apiKey'},
          responseType: ResponseType.bytes,
          followRedirects: false,
        ),
        cancelToken: cancelToken,
        data: body,
      );
      var data = Uint8List.fromList(response.data);
      if (data.isEmpty) throw Exception('供应商返回了空的音频数据');
      // 将 API 返回的 PCM 转为 WAV
      if (data.isNotEmpty) {
        final fixed = ensureValidAudioFormat(
          data,
          requestedFormat: 'wav',
          sampleRate: (validated['sample_rate'] as num?)?.toInt() ?? 24000,
        );
        data = _applyPcmWavVolume(fixed.$1, validated['volume']);
      }
      return data;
    } on DioException catch (e) {
      String responseBodyStr = '';
      if (e.response?.data != null) {
        final d = e.response!.data;
        if (d is List<int>) {
          try {
            responseBodyStr = utf8.decode(d);
          } catch (_) {
            responseBodyStr = d.toString();
          }
        } else {
          responseBodyStr = d.toString();
        }
      }
      throw SynthesisException(
        appLocalizationsForLocale(_locale)
            .ttsErrorSynthesisFailed(_parseDioError(e)),
        requestBody: requestBodyStr,
        responseBody: responseBodyStr,
      );
    }
  }

  @override
  Stream<Uint8List> streamSynthesize(
    String text, {
    Map<String, dynamic>? params,
  }) async* {
    final apiKey = await _resolvedApiKey();
    if (apiKey.isEmpty) throw Exception('API 密钥未配置');
    final validated = validateParams(params ?? {});
    final body = _buildBody(text, validated);
    body['stream'] = true;

    var emittedData = false;
    try {
      final response = await _dio.post(
        _baseUrl,
        options: Options(
          headers: {'Authorization': 'Bearer $apiKey'},
          responseType: ResponseType.stream,
          followRedirects: false,
        ),
        data: body,
      );
      final stream = _applyVolumeToPcmStream(
        response.data.stream as Stream<Uint8List>,
        _streamVolume(validated['volume']),
        (validated['format'] ?? 'wav').toString(),
      );
      await for (final chunk in stream) {
        if (chunk.isNotEmpty) {
          emittedData = true;
          yield chunk;
        }
      }
    } on DioException catch (e) {
      if (emittedData) rethrow;
      debugPrint(
        'CustomTTSProvider: 流式失败，回退到非流式: ${e.message ?? e.toString()}',
      );
      // 移除 stream 参数，避免非流式请求中包含 stream: true
      final sanitizedParams = params != null
          ? Map<String, dynamic>.from(params)
          : <String, dynamic>{};
      sanitizedParams.remove('stream');
      yield await synthesize(text, params: sanitizedParams);
    }
  }

  String _parseDioError(DioException e) {
    final strings = appLocalizationsForLocale(_locale);
    final String origMsg = e.type == DioExceptionType.cancel
        ? e.error?.toString() ?? e.message ?? ''
        : e.message ?? e.error?.toString() ?? '';
    final String extra =
        origMsg.isNotEmpty ? strings.ttsErrorOriginalError(origMsg) : '';
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
        return strings.ttsErrorConnectTimeout(extra);
      case DioExceptionType.receiveTimeout:
        return strings.ttsErrorReceiveTimeout(extra);
      case DioExceptionType.badResponse:
        final statusCode = e.response?.statusCode;
        final body = e.response?.data;
        String bodyStr;
        if (body is List<int>) {
          try {
            bodyStr = utf8.decode(body);
          } catch (_) {
            bodyStr = body.toString();
          }
        } else {
          bodyStr = body?.toString() ?? strings.ttsErrorNoResponseBody;
        }
        if (statusCode == 401 || statusCode == 403) {
          return strings.ttsErrorInvalidApiKey(
            bodyStr,
            extra,
            statusCode?.toString() ?? 'null',
          );
        }
        if (statusCode == 429) {
          return strings.ttsErrorTooManyRequests(
            extra,
            statusCode?.toString() ?? 'null',
          );
        }
        if (statusCode == 404) {
          return strings.ttsErrorEndpointNotFound(
            bodyStr,
            extra,
            statusCode?.toString() ?? 'null',
          );
        }
        if (statusCode == 500) {
          return strings.ttsErrorServerInternal(
            bodyStr,
            extra,
            statusCode?.toString() ?? 'null',
          );
        }
        return strings.ttsErrorServerResponse(
          bodyStr,
          extra,
          statusCode?.toString() ?? 'null',
        );
      case DioExceptionType.cancel:
        return strings.ttsErrorRequestCancelled(extra);
      default:
        if (e.type == DioExceptionType.connectionError && kIsWeb) {
          return strings.ttsErrorWebNetworkGuidance(extra);
        }
        return strings.ttsErrorNetwork(e.message ?? e.error?.toString() ?? '');
    }
  }
}
