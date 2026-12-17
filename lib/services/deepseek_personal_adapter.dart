import 'package:dio/dio.dart';

import 'deepseek_chat_request.dart';
import 'llm_connector_service.dart';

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
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    final modes = deepSeekModesFor(credential);
    if (!modes.containsKey(model)) {
      throw StateError('DeepSeek model unavailable');
    }
    final client = openDeepSeekClient(credential, cancelToken);
    try {
      yield* DeepSeekChatRequest.granted(
        authorizedClient: client,
        body: body,
        model: model,
        eligibleModes: modes,
        cancelToken: cancelToken,
      );
    } finally {
      client.close(force: true);
    }
  }
}
