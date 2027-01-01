import 'dart:convert';

import 'package:dio/dio.dart';

import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';
import 'llm_output_modalities.dart';

final class DeepSeekRateLimited extends StateError {
  DeepSeekRateLimited() : super('DeepSeek rate limited');
}

/// Request fields observed in OmniRoute d1ba822, deepseek-web.ts.
/// Only the grant adapter can resolve the selected model into a permitted mode.
enum DeepSeekChatMode { standard, expert }

/// Text-only completion for a fresh, provider-issued session. Callers supply
/// the full conversation. Authorization remains the transport's responsibility.
abstract final class DeepSeekChatRequest {
  /// Resolve only IDs returned by this account's current grant. Recheck on
  /// subscription so removal before the first request prevents session creation.
  static Stream<List<int>> granted({
    required Dio authorizedClient,
    required String model,
    required Map<String, DeepSeekChatMode> eligibleModes,
    required Object? body,
    required CancelToken? cancelToken,
  }) async* {
    final mode = eligibleModes[model];
    if (mode == null || model.trim().isEmpty) {
      throw StateError('DeepSeek model unavailable');
    }
    yield* temporary(
      authorizedClient: authorizedClient,
      body: body,
      mode: mode,
      cancelToken: cancelToken,
    );
  }

  /// Lazily owns one new session. Never deletes a caller-supplied session.
  static Stream<List<int>> temporary({
    required Dio authorizedClient,
    required Object? body,
    required DeepSeekChatMode mode,
    required CancelToken? cancelToken,
  }) async* {
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    final payload = _payload(body, mode);
    // Let an in-flight create return its owned ID even if the user cancels.
    // Sharing the turn token here can discard the response before cleanup.
    final creation = CancelToken();
    final String id;
    try {
      id = await _createSession(authorizedClient, creation).timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          creation.cancel();
          throw StateError('DeepSeek session creation timed out');
        },
      );
    } catch (_) {
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      rethrow;
    }
    try {
      yield* await _submit(authorizedClient, payload, id, cancelToken);
    } finally {
      final cleanup = CancelToken();
      try {
        await authorizedClient
            .post<Object?>(
              'https://chat.deepseek.com/api/v0/chat_session/delete',
              data: {'chat_session_id': id},
              cancelToken: cleanup,
              options: Options(followRedirects: false),
            )
            .then<void>((_) {})
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () => cleanup.cancel(),
            );
      } on Exception {
        // Best effort. Preserve the original stream or submission failure.
      }
    }
  }

  /// The caller owns the account-scoped client and session. Never follow a
  /// redirect with an authorized request or replay a partial completion.
  static Future<Stream<List<int>>> send({
    required Dio authorizedClient,
    required Object? body,
    String? sessionId,
    required DeepSeekChatMode mode,
    required CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    final payload = _payload(body, mode);
    final id = sessionId ?? await _createSession(authorizedClient, cancelToken);
    return _submit(authorizedClient, payload, id, cancelToken);
  }

  static Future<Stream<List<int>>> _submit(
    Dio authorizedClient,
    Map<String, dynamic> payload,
    String id,
    CancelToken? cancelToken,
  ) async {
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    if (id.trim().isEmpty) throw const FormatException('Missing session');
    final response = await authorizedClient.post<ResponseBody>(
      'https://chat.deepseek.com/api/v0/chat/completion',
      data: {...payload, 'chat_session_id': id},
      cancelToken: cancelToken,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(minutes: 2),
        headers: const {'Accept': 'text/event-stream'},
        // A streamed 403 can carry a temporary token rejection in JSON.
        validateStatus: (status) => status == 200 || status == 403,
      ),
    );
    final stream = response.data?.stream;
    final type = response.headers.value('content-type')?.split(';').first;
    final json = type?.trim().toLowerCase() == 'application/json';
    if (response.statusCode != 200 && !(response.statusCode == 403 && json)) {
      await stream?.listen(null).cancel();
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
      );
    }
    if (stream != null && json) {
      final bytes = <int>[];
      await for (final chunk in cancellableResponse(
        stream.timeout(const Duration(seconds: 5)),
        cancelToken,
      )) {
        if (bytes.length + chunk.length > 65536) {
          throw const FormatException('Oversized DeepSeek error');
        }
        bytes.addAll(chunk);
      }
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      try {
        final payload = jsonDecode(utf8.decode(bytes));
        _checkResponseCode(payload);
      } on FormatException {
        // Decoder exceptions can contain upstream text.
      }
      if (response.statusCode == 403) {
        throw DioException.badResponse(
          statusCode: 403,
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      throw const FormatException('Unexpected DeepSeek JSON');
    }
    if (stream == null || type?.trim().toLowerCase() != 'text/event-stream') {
      await stream?.listen(null).cancel();
      throw const FormatException('Expected a DeepSeek event stream');
    }
    return cancellableResponse(
      stream.cast<List<int>>().timeout(const Duration(minutes: 2)),
      cancelToken,
    );
  }

  static Map<String, dynamic> build({
    required Object? body,
    required String sessionId,
    required DeepSeekChatMode mode,
  }) {
    if (sessionId.trim().isEmpty) {
      throw const FormatException('Missing session');
    }
    return {..._payload(body, mode), 'chat_session_id': sessionId};
  }

  static void _checkResponseCode(Object? payload) {
    if (payload is! Map) return;
    if (payload['code'] == 40003) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (payload['code'] == 40002) throw DeepSeekRateLimited();
  }

  static Future<String> _createSession(Dio client, CancelToken? token) async {
    final response = await client.post<Object?>(
      'https://chat.deepseek.com/api/v0/chat_session/create',
      data: const <String, dynamic>{},
      cancelToken: token,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.json,
        validateStatus: (status) => status == 200,
      ),
    );
    // Interceptors can resolve responses without running validateStatus.
    if (response.statusCode != 200) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
      );
    }
    final root = response.data;
    _checkResponseCode(root);
    bool successful(Map envelope, [String? key]) =>
        (key == null || !envelope.containsKey(key) || envelope[key] == 0) &&
        switch (envelope['error']) {
          null || false || 0 || '' => true,
          _ => false,
        };
    if (root is Map && successful(root, 'code')) {
      final data = root.containsKey('data') ? root['data'] : root;
      if (data is Map && successful(data, 'biz_code')) {
        final business = data['biz_data'];
        if (business is Map && successful(business)) {
          final session = business['chat_session'];
          if (session is Map && successful(session)) {
            final id = session['id'];
            if (id is String && id.trim().isNotEmpty) return id;
          }
        }
      }
    }
    throw const FormatException('Invalid DeepSeek session response');
  }

  static bool _thinkingEnabled(Map body) {
    final enabled = body['thinking_enabled'];
    if (enabled != null) return enabled == true;
    final thinking = body['thinking'];
    if (thinking is Map) return thinking['type'] == 'enabled';
    if (thinking != null) return thinking == true;
    final reasoning = body['reasoning'];
    final effort = reasoning is Map ? reasoning['effort'] : null;
    return const {
      'minimal',
      'low',
      'medium',
      'high',
      'xhigh',
      'max',
    }.contains(effort ?? body['reasoning_effort']);
  }

  static Map<String, dynamic> _payload(Object? body, DeepSeekChatMode mode) {
    if (body is! Map || body['messages'] is! List) {
      throw const FormatException('Missing DeepSeek session or messages');
    }
    void checkTextOnly(Map fields) {
      for (final key in const [
        'tools',
        'functions',
        'ref_file_ids',
        'attachments',
        'files',
      ]) {
        final value = fields[key];
        if (value != null && (value is! List || value.isNotEmpty)) {
          throw const FormatException('Expected a text-only conversation');
        }
      }
    }

    checkTextOnly(body);
    requireTextOutput(body);
    final system = <String>[];
    final turns = <String>[];
    String? lastUser;
    for (final message in body['messages'] as List) {
      if (message is! Map ||
          message['content'] is! String ||
          message['tool_calls'] != null ||
          message['function_call'] != null) {
        throw const FormatException('Unsupported DeepSeek message');
      }
      checkTextOnly(message);
      final text = message['content'] as String;
      switch (message['role']) {
        case 'system' when turns.isEmpty:
          system.add(text);
        case 'user':
          lastUser = text;
          turns.add('User: $text');
        case 'assistant' when turns.isNotEmpty:
          lastUser = null;
          turns.add('Assistant: $text');
        default:
          throw const FormatException('Unsupported DeepSeek role');
      }
    }
    if (lastUser == null || lastUser.trim().isEmpty) {
      throw const FormatException('Missing final user message');
    }
    return {
      'parent_message_id': null,
      'model_type': mode == DeepSeekChatMode.expert ? 'expert' : 'default',
      'prompt': [
        ...system,
        if (turns.length == 1) lastUser else ...turns,
      ].join('\n\n'),
      'ref_file_ids': const <String>[],
      'thinking_enabled': _thinkingEnabled(body),
      'search_enabled':
          (body['search_enabled'] ?? body['search'] ?? body['web_search']) ==
              true,
    };
  }
}
