import 'package:dio/dio.dart';

import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

/// OmniRoute d1ba822 twinmindModels.ts. Only query the primary catalog host.
Future<Map<String, String>> listTwinMindModels(
  Dio client,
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
    final response = await client.get<Object?>(
      'https://api.twinmind.com/api/v3/chat/models',
      cancelToken: token,
      options: Options(
        followRedirects: false,
        validateStatus: (_) => true,
        headers: {'Authorization': 'Bearer $secret'},
      ),
    );
    check();
    final current = await credential();
    check();
    if (current != secret) throw const FormatException();
    if (response.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (response.statusCode != 200) throw const FormatException();
    final root = response.data as Map;
    final result = <String, String>{};
    final disabled = <String>{};
    void add(Object? item) {
      if (item is! Map) return;
      final id = item['name'] ?? item['id'];
      if (id is! String ||
          id.trim() != id ||
          id.isEmpty ||
          const {'auto', 'default'}.contains(id) ||
          disabled.contains(id)) {
        return;
      }
      if (item.containsKey('enabled') && item['enabled'] != true) {
        disabled.add(id);
        result.remove(id);
        return;
      }
      final label = item['display_name'];
      result.putIfAbsent(
        id,
        () => label is String && label.trim().isNotEmpty ? label.trim() : id,
      );
    }

    if (root['providers'] case final List providers) {
      for (final group in providers) {
        if (group case {'models': final List models}) {
          for (final item in models) {
            add(item);
          }
        }
      }
    }
    add(root['default_model']);
    if (result.isEmpty) throw const FormatException();
    return Map.unmodifiable(result);
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (error) {
    check();
    if (error is DioException && error.response?.statusCode == 401) {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('TwinMind catalog unavailable');
  }
}
