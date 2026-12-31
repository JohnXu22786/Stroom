import 'package:dio/dio.dart';

import 'deepseek_chat_request.dart';
import 'llm_connector_service.dart';
import 'llm_connector_http_client.dart';

/// Personal submission only. Registration, exchange and model entitlements
/// belong to the provider grant implementation.
mixin DeepSeekPersonalAdapter on PersonalInferenceAdapter {
  /// Return a new client scoped to this credential and owned by this turn.
  Dio openDeepSeekClient(String credential, CancelToken? cancelToken);
  Map<String, DeepSeekChatMode> deepSeekModesFor(String credential);

  @override
  Future<Object> submit(
    String credential,
    String model,
    Object? body, {
    required bool stream,
    required CancelToken? cancelToken,
  }) async {
    if (provider != 'deepseek' || !stream) {
      throw StateError('Expected DeepSeek stream');
    }
    return _turn(credential, model, body, cancelToken);
  }

  Stream<List<int>> _turn(
    String credential,
    String model,
    Object? body,
    CancelToken? cancelToken,
  ) async* {
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    Dio? client;
    try {
      final modes = deepSeekModesFor(credential);
      if (!modes.containsKey(model)) {
        throw StateError('DeepSeek model unavailable');
      }
      client = openDeepSeekClient(credential, cancelToken);
      await for (final bytes in DeepSeekChatRequest.granted(
        authorizedClient: client,
        body: body,
        model: model,
        eligibleModes: modes,
        cancelToken: cancelToken,
      )) {
        yield bytes;
      }
    } on DeepSeekRateLimited {
      if (cancelToken?.isCancelled == true) {
        throw const LlmConnectorRequestCancelled();
      }
      rethrow;
    } on LlmConnectorAuthenticationRequired {
      if (cancelToken?.isCancelled == true) {
        throw const LlmConnectorRequestCancelled();
      }
      rethrow;
    } on DioException catch (error) {
      if (cancelToken?.isCancelled == true || CancelToken.isCancel(error)) {
        throw const LlmConnectorRequestCancelled();
      }
      if (error.response?.statusCode == 429) throw DeepSeekRateLimited();
      if (error.response?.statusCode == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('DeepSeek transport failed');
    } catch (_) {
      if (cancelToken?.isCancelled == true) {
        throw const LlmConnectorRequestCancelled();
      }
      throw StateError('DeepSeek response failed');
    } finally {
      client?.close(force: true);
    }
  }
}
