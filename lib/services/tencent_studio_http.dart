import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';
import 'tencent_studio_turn.dart';

/// Raw transport only. Receiving bytes does not confirm a completed answer.
Future<Uint8List> sendTencentStudioTurn(
  Dio client, {
  required String cookie,
  required String model,
  required Set<String> grantedModels,
  required List<Map<String, String>> messages,
  required CancelToken token,
}) async {
  if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  if (!grantedModels.contains(model))
    throw StateError('Unavailable Studio model');
  final turn = tencentStudioTurn(model: model, messages: messages);
  final names = <String>{};
  if (cookie.length > 8192 ||
      cookie.contains(RegExp(r'[^ -~]')) ||
      cookie.split(';').any((part) {
        final pair = part.trim();
        final index = pair.indexOf('=');
        return index <= 0 ||
            index == pair.length - 1 ||
            !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(pair.substring(0, index)) ||
            !names.add(pair.substring(0, index));
      }))
    throw const LlmConnectorAuthenticationRequired();
  try {
    final response = await client.postUri<ResponseBody>(
      turn.endpoint,
      data: turn.body,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        validateStatus: (_) => true,
        receiveTimeout: const Duration(minutes: 2),
        headers: {
          'Cookie': cookie,
          'Origin': turn.endpoint.origin,
          'Referer': '${turn.endpoint.origin}/',
        },
      ),
    );
    if (response.statusCode != 200 || token.isCancelled) {
      await response.data?.stream.listen(null).cancel();
      if (token.isCancelled) throw const LlmConnectorRequestCancelled();
      if (response.statusCode == 401)
        throw const LlmConnectorAuthenticationRequired();
      throw StateError('Studio request failed');
    }
    final result = BytesBuilder(copy: false);
    await for (final chunk in response.data!.stream.timeout(
      const Duration(minutes: 2),
    )) {
      if (token.isCancelled) throw const LlmConnectorRequestCancelled();
      if (result.length + chunk.length > 8 * 1024 * 1024)
        throw StateError('Studio response too large');
      result.add(chunk);
    }
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
    if (result.isEmpty) throw StateError('Empty Studio response');
    return result.takeBytes();
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (_) {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
    throw StateError('Studio request failed');
  }
}
