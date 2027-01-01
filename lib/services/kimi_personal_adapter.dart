import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/kimi_web_stream.dart';
import 'kimi_web_chat.dart';
import 'llm_connector_http_client.dart';
import 'llm_connector_service.dart';

/// The grant supplies a new credential-scoped client for each subscribed turn.
mixin KimiPersonalAdapter on PersonalInferenceAdapter {
  Dio openKimiClient(String credential);

  @override
  Future<Object> submit(
    String credential,
    String model,
    Object? body, {
    required bool stream,
    required CancelToken? cancelToken,
  }) async {
    if (provider != 'moonshot' ||
        !stream ||
        body is! Map<String, dynamic> ||
        !const {'k3', 'k2d6'}.contains(model) ||
        (body.containsKey('model') && body['model'] != model)) {
      throw const InvalidPersonalRequest();
    }
    return _turn(
        credential,
        {
          ...body,
          'model': model,
        },
        cancelToken ?? CancelToken());
  }

  Stream<AIStreamEvent> _turn(
    String credential,
    Map<String, dynamic> body,
    CancelToken token,
  ) async* {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
    Dio? client;
    try {
      client = openKimiClient(credential);
      await for (final event in KimiWebChat.send(
        authorizedClient: client,
        body: body,
        cancelToken: token,
      )) {
        yield event;
      }
    } on KimiUnauthenticated {
      throw const LlmConnectorAuthenticationRequired();
    } on DioException catch (error) {
      if (token.isCancelled || CancelToken.isCancel(error)) {
        throw const LlmConnectorRequestCancelled();
      }
      if (error.response?.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('Kimi transport failed');
    } catch (_) {
      if (token.isCancelled) throw const LlmConnectorRequestCancelled();
      throw StateError('Kimi response failed');
    } finally {
      client?.close(force: true);
    }
  }
}
