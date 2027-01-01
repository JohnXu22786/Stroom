import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;

import '../l10n/app_localizations.dart';
import '../models/ai_stream_event.dart';
import '../services/sse_client.dart';
import 'chat_api_shared.dart';
import 'locale_provider.dart';

part 'anthropic_stream_parser.dart';

// ============================================================================
// Anthropic Messages API 实现（官方格式）
// ============================================================================

/// 官方 Anthropic Messages API 版本头。
const String kAnthropicApiVersion = '2023-06-01';

/// Anthropic 兼容聊天供应商。
///
/// 遵循官方 Messages API：
/// - 请求头：`x-api-key` + `anthropic-version`（非 Bearer）
/// - 消息：内容块数组（text / thinking / tool_use / tool_result / image / document）
/// - 流式：SSE 事件按 `data.type` 判别
///   （message_start / content_block_start / content_block_delta /
///    content_block_stop / message_delta / message_stop / error）
/// - 工具调用：`stop_reason == "tool_use"` 时在流末尾产出
///
/// 支持 OpenRouter 等 Anthropic 兼容端点（附加 OpenRouter 应用标识头无害）。
class AnthropicChatProvider extends BaseChatProvider {
  final String _apiKey;
  final String _baseUrl;
  final String _name;
  final Dio _dio;
  final Locale? Function()? _localeOverride;
  Map<String, dynamic>? _lastRequestBody;
  Map<String, dynamic>? _lastResponseData;
  Map<String, String>? _lastRequestHeaders;
  Map<String, List<String>>? _lastResponseHeaders;
  String? _lastRequestUrl;
  int? _lastResponseStatusCode;
  Map<String, dynamic>? _lastUsage;

  AnthropicChatProvider({
    required String baseUrl,
    required String apiKey,
    String name = 'Anthropic',
    Locale? Function()? localeOverride,
    Dio? dio,
  })  : _baseUrl = baseUrl,
        _apiKey = apiKey,
        _name = name,
        _localeOverride = localeOverride,
        _dio = dio ??
            Dio(BaseOptions(
              baseUrl: '',
              headers: {
                'Content-Type': 'application/json',
                'anthropic-version': kAnthropicApiVersion,
                if (apiKey.isNotEmpty) 'x-api-key': apiKey,
                ...openRouterAppHeaders,
              },
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 60),
            ));

  @override
  String get name => _name;

  @override
  String get fileUploadCacheNamespace =>
      'anthropic:${Uri.tryParse(_baseUrl)?.host.toLowerCase()}:${md5.convert(utf8.encode(_apiKey))}';

  @override
  Future<String?> uploadPdfFile(String path, String fileName,
      {CancelToken? cancelToken}) async {
    if (Uri.tryParse(_baseUrl)?.host.toLowerCase() != 'api.anthropic.com') {
      return null;
    }
    final file = File(path);
    final form = FormData.fromMap({
      'expires_in_seconds': '604800',
      'file': MultipartFile.fromStream(
        () => file.openRead(),
        await file.length(),
        filename: fileName,
        contentType: DioMediaType('application', 'pdf'),
      ),
    });
    final response = await _dio.post<Map<String, dynamic>>(
      'https://api.anthropic.com/v1/files',
      data: form,
      cancelToken: cancelToken,
      options: Options(contentType: 'multipart/form-data'),
    );
    final id = response.data?['id'];
    return id is String && id.startsWith('file_') ? id : null;
  }

  @override
  Map<String, dynamic>? get lastRequestBody => _lastRequestBody;

  @override
  Map<String, dynamic>? get lastResponseData => _lastResponseData;

  @override
  Map<String, String>? get lastRequestHeaders => _lastRequestHeaders;

  @override
  String? get lastRequestUrl => _lastRequestUrl;

  @override
  int? get lastResponseStatusCode => _lastResponseStatusCode;

  @override
  Map<String, List<String>>? get lastResponseHeaders => _lastResponseHeaders;

  /// 最近一次请求的实际 token 计量（Anthropic usage 字段）。
  /// 标准化为 {inputTokens, outputTokens}。
  @override
  Map<String, dynamic>? get lastUsage => _lastUsage;

  /// 合并 Anthropic 一次 usage 事件（message_start / message_delta /
  /// 非流式响应体）到 [localUsage]。
  ///
  /// - 输入 = input_tokens + cache_read + cache_creation（缓存 token
  ///   同样占用上下文）；仅当 > 0 时写入（message_delta 无输入字段）。
  /// - 输出 = output_tokens。
  /// - cost：兼容 num 与数字字符串（部分网关）；重复上报时以后到的
  ///   usage 快照为准，绝不把同一请求的多次 total_cost 相加。
  @visibleForTesting
  static void mergeAnthropicUsage(Map<String, dynamic> localUsage, Map usage) {
    final input = usageNumberToDouble(usage['input_tokens'])?.toInt() ?? 0;
    final cacheRead =
        usageNumberToDouble(usage['cache_read_input_tokens'])?.toInt() ?? 0;
    final cacheCreation =
        usageNumberToDouble(usage['cache_creation_input_tokens'])?.toInt() ?? 0;
    final inputTotal = input + cacheRead + cacheCreation;
    if (inputTotal > 0) localUsage['inputTokens'] = inputTotal;
    final output = usageNumberToDouble(usage['output_tokens'])?.toInt();
    if (output != null) localUsage['outputTokens'] = output;
    final cost = usageNumberToDouble(usage['total_cost']) ??
        usageNumberToDouble(usage['cost']);
    if (cost != null) localUsage['cost'] = cost;
  }

  // TODO: 可从 CustomParam 中提取模型列表，目前暂无可信数据源，留空。
  @override
  List<String> get supportedModelIds => [];

  @override
  Map<String, dynamic> get defaultHeaders => _dio.options.headers;

  /// 判断 extraParams 是否启用了 extended thinking。
  ///
  /// Anthropic 官方限制：extended thinking 开启时 temperature 必须为 1。
  /// 识别 thinking.type 为 enabled/adaptive 等开头的值。
  static bool _hasExtendedThinking(Map<String, dynamic>? extraParams) {
    final thinking = extraParams?['thinking'];
    if (thinking is Map) {
      final type = thinking['type'];
      if (type is String) {
        final t = type.toLowerCase();
        return t == 'enabled' || t == 'adaptive' || t == 'on';
      }
    }
    return false;
  }

  /// Build the request body map（Anthropic 官方格式）。
  ///
  /// [messages] 已由协议层构建为 Anthropic 格式
  /// （content 字符串或内容块数组，system 走 [system] 参数）。
  Map<String, dynamic> _buildBody(
    List<Map<String, dynamic>> messages, {
    String? system,
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = '',
    bool stream = false,
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
  }) {
    final thinking = _hasExtendedThinking(extraParams);
    final sendsTemperature = !thinking &&
        (temperature != null || extraParams?['temperature'] != null);
    final body = <String, dynamic>{
      'model': model ?? defaultParams['model'],
      // Anthropic 官方要求 max_tokens 必填
      'max_tokens': maxTokens ?? 65536,
      'messages': messages,
      if (system != null && system.isNotEmpty) 'system': system,
      // Extended thinking 要求 temperature = 1（官方限制），省略则默认 1
      if (temperature != null && !thinking) 'temperature': temperature,
      'stream': stream,
      if (tools != null && tools.isNotEmpty) 'tools': tools,
      if (reasoning && reasoningEffort.isNotEmpty)
        'output_config': {'effort': reasoningEffort},
    };
    if (extraParams != null) {
      for (final entry in extraParams.entries) {
        if ((!thinking || entry.key != 'temperature') &&
            !(thinking && entry.key == 'top_p') &&
            !(thinking && entry.key == 'top_k') &&
            !(sendsTemperature && entry.key == 'top_p')) {
          if (entry.key == 'output_config' &&
              entry.value is Map &&
              body['output_config'] is Map) {
            body['output_config'] = {
              ...(body['output_config'] as Map),
              ...Map<String, dynamic>.from(entry.value as Map),
            };
          } else {
            body[entry.key] = entry.value;
          }
        }
      }
    }
    return body;
  }

  /// Public wrapper around [_buildBody] for direct testing.
  @visibleForTesting
  Map<String, dynamic> buildBody(
    List<Map<String, dynamic>> messages, {
    String? system,
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = '',
    bool stream = false,
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
  }) {
    return _buildBody(messages,
        system: system,
        model: model,
        maxTokens: maxTokens,
        temperature: temperature,
        reasoning: reasoning,
        reasoningEffort: reasoningEffort,
        stream: stream,
        tools: tools,
        extraParams: extraParams);
  }

  @override
  Map<String, dynamic> get defaultParams => {
        // 仅作模型 ID 缺省兜底；当前默认模型建议改为
        // claude-sonnet-4-* 系列（claude-3-5-sonnet 已下线）。
        'model': 'claude-3-5-sonnet',
        'max_tokens': 65536,
        'temperature': 1.0,
      };

  // ── 非流式对话 ──────────────────────────────────────────────────

  @override
  Future<String> chat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = '',
    CancelToken? cancelToken,
    Map<String, dynamic>? extraParams,
    String? system,
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception(
        appLocalizationsForLocale(_localeOverride?.call())
            .chatApiKeyNotConfigured,
      );
    }

    final body = _buildBody(messages,
        model: model,
        maxTokens: maxTokens,
        temperature: temperature,
        reasoning: reasoning,
        reasoningEffort: reasoningEffort,
        system: system,
        extraParams: extraParams);

    debugPrint(
        'AnthropicChatProvider: POST $_baseUrl - 消息数: ${messages.length}');

    try {
      _lastRequestBody = body;
      _lastRequestUrl = _baseUrl;
      _lastRequestHeaders = {
        'Content-Type': 'application/json',
        'anthropic-version': kAnthropicApiVersion,
        if (_apiKey.isNotEmpty) 'x-api-key': _apiKey,
        ...openRouterAppHeaders,
      };
      _lastResponseStatusCode = null;
      _lastResponseData = null;
      _lastResponseHeaders = null;
      _lastUsage = null;
      final response = await _dio.post(
        _baseUrl,
        cancelToken: cancelToken,
        data: body,
      );

      _lastResponseData = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{'raw': '$response.data'};
      _lastResponseStatusCode = response.statusCode;
      _lastResponseHeaders = response.headers.map;
      // 收集实际 token 计量（非流式响应体 usage 字段）
      final usage =
          response.data is Map ? (response.data as Map)['usage'] : null;
      if (usage is Map) {
        _lastUsage = {};
        mergeAnthropicUsage(_lastUsage!, usage);
        // 无任何可用计量（端点只回空 usage）时置 null，
        // 与流式路径语义一致（空 map 会让诊断槽出现假值）
        if (_lastUsage!.isEmpty) _lastUsage = null;
      }

      final contentBlocks = response.data['content'] as List?;
      if (contentBlocks == null || contentBlocks.isEmpty) {
        throw Exception(
          appLocalizationsForLocale(_localeOverride?.call())
              .chatContentBlocksMissing,
        );
      }
      final parts = <String>[];
      for (final block in contentBlocks) {
        if (block is Map && block['type'] == 'text') {
          final text = block['text'] as String?;
          if (text != null) parts.add(text);
        }
      }
      if (parts.isEmpty) {
        throw Exception(
          appLocalizationsForLocale(_localeOverride?.call())
              .chatResponseContentEmpty,
        );
      }
      return parts.join('');
    } on DioException catch (e) {
      _lastResponseStatusCode = e.response?.statusCode;
      _lastResponseHeaders = e.response?.headers.map;
      if (e.response?.data is Map) {
        _lastResponseData = Map<String, dynamic>.from(e.response!.data as Map);
      } else if (e.response?.data is String) {
        _lastResponseData = <String, dynamic>{
          'raw': e.response!.data as String
        };
      }
      final statusCode = e.response?.statusCode ?? 0;
      String detail;
      final body = e.response?.data;
      if (body is Map) {
        final err = body['error'];
        detail = err is Map ? '${err['message'] ?? body}' : '$body';
      } else if (body is String) {
        detail = body;
      } else {
        detail = '$body';
      }
      throw Exception(
        appLocalizationsForLocale(_localeOverride?.call())
            .chatHttpRequestFailed(statusCode, detail),
      );
    } catch (e) {
      throw Exception(
        appLocalizationsForLocale(_localeOverride?.call()).chatRequestFailed(
          '$e',
        ),
      );
    }
  }

  // ── 流式对话 ────────────────────────────────────────────────────

  @override
  Stream<AIStreamEvent> chatStream(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = '',
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
    CancelToken? cancelToken,
    String? system,
  }) async* {
    if (_apiKey.isEmpty) {
      throw Exception(
        appLocalizationsForLocale(_localeOverride?.call())
            .chatApiKeyNotConfigured,
      );
    }

    final body = _buildBody(messages,
        model: model,
        maxTokens: maxTokens,
        temperature: temperature,
        reasoning: reasoning,
        reasoningEffort: reasoningEffort,
        stream: true,
        system: system,
        tools: tools,
        extraParams: extraParams);

    _lastRequestBody = body;
    _lastRequestUrl = _baseUrl;
    _lastRequestHeaders = {
      'Content-Type': 'application/json',
      'anthropic-version': kAnthropicApiVersion,
      if (_apiKey.isNotEmpty) 'x-api-key': _apiKey,
      'Accept': 'text/event-stream',
      ...openRouterAppHeaders,
    };
    _lastResponseStatusCode = null;
    _lastResponseData = null;
    _lastResponseHeaders = null;
    _lastUsage = null;

    debugPrint(
        'AnthropicChatProvider: 流式 POST $_baseUrl - 消息数: ${messages.length}');

    final acc = AnthropicStreamAccumulator();
    // 本次请求的 usage（局部收集，per-request 隔离）
    Map<String, dynamic>? localUsage;
    var usageEmitted = false;
    var emittedCost = 0.0;

    AIStreamEvent usageUpdate() {
      final snapshot = Map<String, dynamic>.from(localUsage!);
      final totalCost =
          snapshot['cost'] is num ? (snapshot['cost'] as num).toDouble() : null;
      final costIncrement = totalCost == null ? null : totalCost - emittedCost;
      if (totalCost != null) emittedCost = totalCost;
      usageEmitted = true;
      return AIStreamEvent(
        '',
        usage: snapshot,
        usageCostIncrement: costIncrement,
      );
    }

    try {
      _lastResponseStatusCode = 200;
      await for (final frame in sseEventStream(
        _baseUrl,
        {
          'Content-Type': 'application/json',
          'anthropic-version': kAnthropicApiVersion,
          if (_apiKey.isNotEmpty) 'x-api-key': _apiKey,
          'Accept': 'text/event-stream',
          ...openRouterAppHeaders,
        },
        jsonEncode(body),
        cancelToken: cancelToken,
        locale: _localeOverride?.call(),
        onResponseHeaders: (headers) {
          _lastResponseHeaders = headers;
        },
      )) {
        final dataStr = frame.data.trim();
        if (dataStr.isEmpty) continue;
        // 兼容代理式终止符（部分网关在流末尾发送 [DONE]）
        if (dataStr == '[DONE]') break;

        try {
          final data = jsonDecode(dataStr) as Map<String, dynamic>;
          _lastResponseData = data;

          // 收集实际 token 计量（合并到 [mergeAnthropicUsage]）：
          // - message_start 的 usage.input_tokens（+ cache_read/cache_creation
          //   计入上下文占用）
          // - message_delta 的 usage.output_tokens
          // - API 返回的 cost（OpenRouter anthropic 兼容端点可能带 total_cost）
          if (data['type'] == 'message_start') {
            final msg = data['message'] as Map<String, dynamic>?;
            final usage = msg?['usage'];
            if (usage is Map) {
              localUsage ??= {};
              mergeAnthropicUsage(localUsage, usage);
              yield usageUpdate();
            }
          } else if (data['type'] == 'message_delta') {
            final usage = data['usage'];
            if (usage is Map) {
              localUsage ??= {};
              mergeAnthropicUsage(localUsage, usage);
              yield usageUpdate();
            }
          }

          final events = processAnthropicStreamData(
            data,
            acc,
            localizations: () => appLocalizationsForLocale(
              _localeOverride?.call(),
            ),
          );
          for (final e in events) {
            yield e;
          }
        } catch (e) {
          // 网络/协议层异常（DioException）与 API 错误事件
          // （processAnthropicStreamData 对 error 类型抛出的 Exception）
          // 必须上抛，否则真实 API 错误会被当成正常截断回复。
          // 仅解析/形状错误（FormatException 与 TypeError——
          // 如代理式多余行 data: [] / data: "keepalive"）跳过继续。
          if (e is! FormatException && e is! TypeError) rethrow;
          debugPrint('AnthropicChatProvider: failed to parse SSE chunk: $e');
        }
      }
    } catch (e) {
      if (e is DioException) {
        // Clear stale streaming data from successful SSE events first.
        _lastResponseData = null;

        if (e.response?.data is Map) {
          _lastResponseData =
              Map<String, dynamic>.from(e.response!.data as Map);
        } else if (e.response?.data is String) {
          _lastResponseData = <String, dynamic>{
            'raw': e.response!.data as String
          };
        } else {
          final streamBody = await parseStreamErrorBody(e);
          if (streamBody != null) {
            _lastResponseData = streamBody;
          }
        }
        _lastResponseStatusCode = e.response?.statusCode;
        _lastResponseHeaders = e.response?.headers.map;
      } else {
        _lastResponseStatusCode = null;
        // 若 _lastResponseData 已是 API 错误帧（error 事件在抛出前
        // 写入，见上方 `_lastResponseData = data`），保留它用于诊断，
        // 否则清空陈旧的成功流数据。错误帧判断用 type 字段（网关
        // 变体可能缺 error 字段，如 {"type":"error"}）。
        final isErrorFrame = _lastResponseData?['error'] != null ||
            _lastResponseData?['type'] == 'error';
        if (!isErrorFrame) {
          _lastResponseData = null;
        }
        _lastResponseHeaders = null;
      }
      // 错误轮也可能已产生计费 usage：先产出计量事件再上抛
      if (localUsage != null && localUsage.isNotEmpty) {
        _lastUsage = localUsage;
      }
      if (localUsage != null && localUsage.isNotEmpty && !usageEmitted) {
        yield AIStreamEvent('', usage: localUsage);
      }
      rethrow;
    } finally {
      // The service keeps its per-conversation copy until the manager
      // snapshots rawRequest. Do not retain this shared provider copy after
      // the stream, and do not clear a newer concurrent request's slot.
      if (identical(_lastRequestBody, body)) _lastRequestBody = null;
    }

    // 流结束后：产出 usage 计量（per-request 隔离），
    // 同时填充诊断槽（与 lastResponseData 同语义）
    if (localUsage != null && localUsage.isNotEmpty && !usageEmitted) {
      _lastUsage = localUsage;
      yield AIStreamEvent('', usage: localUsage);
    }
    if (localUsage != null && localUsage.isNotEmpty) _lastUsage = localUsage;

    // 流结束后：产出 thinking 签名（供下一轮链重建续接 extended thinking）
    // 防御规则（避免下一轮 400）：
    // - 只允许**单一完整** thinking 块产出签名：多块时链重建把整轮
    //   文本拼成一个 thinking 块，签名却是最后一块的——签名与文本
    //   不匹配，Anthropic 会拒绝续接请求；
    // - 中断流（块开始后 signature_delta 未到齐 → 空签名槽）同样不产出，
    //   宁可下一轮不带 thinking（模型退化）也不要发送无效签名。
    if (acc.thinkingSignatures.length == 1 &&
        acc.thinkingSignatures.first.isNotEmpty) {
      yield AIStreamEvent('', thinkingSignature: acc.thinkingSignatures.first);
    }

    // 流结束后：仅在 stop_reason 为 tool_use 时产出工具调用
    final toolEvent = buildToolCallEvent(acc);
    if (toolEvent != null) {
      yield toolEvent;
    }
  }
}
