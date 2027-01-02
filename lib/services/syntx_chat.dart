import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

const _base = 'https://api.syntx.ai/api/v1';

/// Caller owns the account-scoped client. Never cache a grant across accounts.
Future<Map<String, ({String label, String aiName})>> listSyntxModels(
  Dio dio,
  CancelToken token,
  Future<String> Function() credential,
) async {
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  try {
    check();
    final secret = await credential();
    check();
    if (secret.isEmpty || secret.contains(RegExp(r'\s'))) {
      throw const LlmConnectorAuthenticationRequired();
    }
    final catalog = await dio.get<Object?>(
      '$_base/llm/models?enabled_only=true&lang=en',
      cancelToken: token,
      options: Options(
        followRedirects: false,
        headers: {'Authorization': 'Bearer $secret'},
        validateStatus: (_) => true,
      ),
    );
    check();
    if (catalog.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (catalog.statusCode != 200) {
      throw const FormatException();
    }
    final data = catalog.data;
    final rows = data is Map ? data['models'] : data;
    if (rows is! List) {
      throw const FormatException();
    }

    if (await credential() != secret) {
      throw const LlmConnectorAuthenticationRequired();
    }
    check();
    final seen = <String>{};
    final result = <String, ({String label, String aiName})>{};
    for (final row in rows.whereType<Map>()) {
      final id = row['id'], family = row['ai_name'], label = row['label'];
      if (id is! String || id.isEmpty || id.trim() != id) {
        continue;
      }
      if (!seen.add(id)) {
        result.remove(id);
        continue;
      }
      if ((row.containsKey('enabled') && row['enabled'] != true) ||
          family is! String ||
          family.trim().isEmpty) {
        continue;
      }
      result[id] = (
        label: label is String && label.trim().isNotEmpty ? label.trim() : id,
        aiName: family.trim(),
      );
    }
    if (result.isEmpty) {
      throw const FormatException();
    }
    return Map.unmodifiable(result);
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (error) {
    check();
    if (error is DioException &&
        error.response?.statusCode == 401 &&
        error.requestOptions.uri.origin == 'https://api.syntx.ai') {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('Syntx catalog unavailable');
  }
}

/// OmniRoute d1ba822 syntxExecute. Caller supplies a fresh, unauthenticated
/// transport per turn and verifies the grant before each request.
Stream<AIStreamEvent> sendSyntx({
  required Dio Function() openClient,
  HttpClientAdapter Function()? openStreamTransport,
  required Future<String> Function() credential,
  required CancelToken token,
  required String model,
  required String prompt,
}) async* {
  if (prompt.trim().isEmpty || prompt.length > 200000 || model.trim().isEmpty) {
    throw const FormatException('Invalid Syntx turn');
  }

  Dio? client;
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  try {
    check();
    final secret = await credential();
    if (secret.isEmpty || secret.contains(RegExp(r'\s'))) {
      throw const LlmConnectorAuthenticationRequired();
    }
    check();
    final dio = client = openClient();
    Future<void> active() async {
      check();
      if (await credential() != secret) {
        throw const LlmConnectorAuthenticationRequired();
      }
      check();
    }

    Future<Map> post(String path, Map<String, Object> data) async {
      await active();
      final response = await dio.post<Object?>(
        '$_base/$path',
        data: data,
        cancelToken: token,
        options: Options(
          followRedirects: false,
          headers: {'Authorization': 'Bearer $secret'},
          validateStatus: (_) => true,
        ),
      );
      check();
      if (response.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw const FormatException();
      }
      return response.data as Map;
    }

    final models = await listSyntxModels(dio, token, () async {
      await active();
      return secret;
    });
    final aiName = models[model]?.aiName;
    if (aiName == null) {
      throw const FormatException();
    }
    final chat = await post('chats', {'title': 'Stroom', 'scope': 'text'});
    final id = chat['uuid'];
    if (id is! String || id.trim().isEmpty) throw const FormatException();
    final job = await post(
      'llm/generate?ai_name=${Uri.encodeQueryComponent(aiName)}',
      {
        'chat_uuid': id,
        'text': prompt,
        'model': model,
        'thinking': false,
        'plan': false,
        'deep_research': false,
        'tools': <String>[],
      },
    );
    final raw = job['stream_url'] as String;
    final uri = Uri.parse(raw);
    if (!raw.startsWith('https://sse.syntx.ai/stream/') ||
        uri.origin != 'https://sse.syntx.ai' ||
        uri.hasFragment ||
        !uri.path.startsWith('/stream/') ||
        uri.path.length <= 8) {
      throw const FormatException();
    }
    await active();
    dio.close(force: true);
    // Keep API interceptors and default query parameters off the SSE host.
    final reader = client = Dio();
    if (openStreamTransport != null) {
      reader.httpClientAdapter = openStreamTransport();
    }
    final response = await reader.getUri<ResponseBody>(
      uri,
      cancelToken: token,
      options: Options(
        followRedirects: false,
        responseType: ResponseType.stream,
        validateStatus: (s) => s == 200,
        headers: {'Accept': 'text/event-stream', 'Cache-Control': 'no-cache'},
      ),
    );
    check();
    if (response.statusCode != 200 ||
        response.headers
                .value('content-type')
                ?.split(';')
                .first
                .trim()
                .toLowerCase() !=
            'text/event-stream') {
      throw const FormatException();
    }
    await for (final event in AccountSse.syntx.decode(response.data!.stream)) {
      check();
      yield event;
    }
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (error) {
    check();
    if (error is DioException &&
        error.response?.statusCode == 401 &&
        error.requestOptions.uri.origin == 'https://api.syntx.ai') {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('Syntx turn failed');
  } finally {
    client?.close(force: true);
  }
}
