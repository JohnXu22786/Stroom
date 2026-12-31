import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

/// OmniRoute d1ba822 hyperagentModels.ts. These keys describe the wire
/// protocol only. Callers must separately establish account eligibility.
const hyperAgentFamilies = {
  'fable-latest': 'fable',
  'claude-fable-5': 'fable',
  'opus-latest': 'opus',
  'claude-opus-4-8': 'opus',
  'sonnet-latest': 'sonnet',
  'claude-sonnet-5': 'sonnet',
};

Future<String> prepareHyperAgentThread({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() cookie,
  required String model,
}) async {
  const base = 'https://hyperagent.com/api/threads';
  void check() {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  check();
  final family = hyperAgentFamilies[model];
  if (family == null) throw const FormatException('Unknown HyperAgent model');
  try {
    final initial = await cookie();
    check();
    if (initial.trim().isEmpty || initial.contains(RegExp(r'[\r\n]'))) {
      throw const LlmConnectorAuthenticationRequired();
    }
    Future<Object?> request(
      String method,
      String url,
      Map<String, String> data,
    ) async {
      check();
      final response = await client.request<Object?>(
        url,
        data: data,
        cancelToken: token,
        options: Options(
          method: method,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {'Cookie': initial, 'x-request-id': const Uuid().v4()},
        ),
      );
      check();
      final current = await cookie();
      check();
      if (current != initial || response.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      if (response.statusCode != 200 &&
          response.statusCode != (method == 'POST' ? 201 : 204)) {
        throw const FormatException();
      }
      final payload = response.data;
      if (payload is Map && payload['error'] != null) {
        throw const FormatException();
      }
      return payload;
    }

    final created = await request('POST', base, {});
    final id = (created as Map)['id'];
    if (id is! String || !RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(id)) {
      throw const FormatException();
    }
    final config = {
      'modelId': model,
      'defaultSubagentModel': family,
      'runtimeId': 'claude-agents-sdk',
    };
    final result = await request('PATCH', '$base/$id', config);
    if (result is Map) {
      for (final field in {'id': id, ...config}.entries) {
        if (result.containsKey(field.key) && result[field.key] != field.value) {
          throw const FormatException();
        }
      }
    } else if (result != null && result != '') {
      throw const FormatException();
    }
    return id;
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (error) {
    check();
    if (error is DioException && error.response?.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('HyperAgent thread setup failed');
  }
}
