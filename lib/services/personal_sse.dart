import 'package:dio/dio.dart';

import 'llm_connector_http_client.dart';
import 'llm_connector_service.dart';

final class PersonalRateLimited implements Exception {
  const PersonalRateLimited();
}

/// The grant implementation resolves an approved inference endpoint per model.
mixin PersonalSseAdapter on PersonalInferenceAdapter {
  Uri personalEndpoint(String credential, String model);
  Dio openPersonalClient(String credential);

  @override
  Future<Object> submit(
    String credential,
    String model,
    Object? body, {
    required bool stream,
    required CancelToken? cancelToken,
  }) async {
    if (!stream ||
        !const {'claude', 'gemini'}.contains(provider) ||
        body is! Map<String, dynamic> ||
        model.trim().isEmpty ||
        (body.containsKey('model') && body['model'] != model)) {
      throw const InvalidPersonalRequest();
    }
    return _turn(credential, model, {
      ...body,
      if (provider == 'claude') 'model': model,
    }, cancelToken);
  }

  Stream<List<int>> _turn(
    String credential,
    String model,
    Map<String, dynamic> body,
    CancelToken? token,
  ) async* {
    if (token?.isCancelled == true) throw const LlmConnectorRequestCancelled();
    final Uri endpoint;
    try {
      endpoint = personalEndpoint(credential, model);
    } catch (_) {
      throw StateError('Personal endpoint unavailable');
    }
    yield* personalSse(
      endpoint: endpoint,
      openClient: () => openPersonalClient(credential),
      body: body,
      cancelToken: token,
    );
  }
}

/// The verified grant supplies a model-specific inference URI and a new
/// account-scoped client. There is no default developer API endpoint.
Stream<List<int>> personalSse({
  required Uri endpoint,
  required Dio Function() openClient,
  required Object? body,
  required CancelToken? cancelToken,
}) async* {
  if (endpoint.scheme != 'https' ||
      endpoint.host.isEmpty ||
      endpoint.userInfo.isNotEmpty ||
      endpoint.hasFragment) {
    throw StateError('Invalid personal endpoint');
  }
  if (cancelToken?.isCancelled == true) {
    throw const LlmConnectorRequestCancelled();
  }
  Dio? client;
  try {
    client = openClient();
    final response = await client.postUri<ResponseBody>(
      endpoint,
      data: body,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(minutes: 2),
        followRedirects: false,
        validateStatus: (_) => true,
        headers: {'Accept': 'text/event-stream'},
      ),
    );
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    if (response.statusCode == 429) throw const PersonalRateLimited();
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const LlmConnectorAuthenticationRequired();
    }
    final mime = response.headers
        .value('content-type')
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    if (response.statusCode != 200 ||
        mime != 'text/event-stream' ||
        response.data == null) {
      throw StateError('Invalid personal inference response');
    }
    await for (final chunk in cancellableResponse(
      response.data!.stream,
      cancelToken,
    )) {
      yield chunk;
    }
  } on PersonalRateLimited {
    rethrow;
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } on DioException catch (error) {
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    final status = error.response?.statusCode;
    if (status == 429) throw const PersonalRateLimited();
    if (status == 401 || status == 403) {
      throw const LlmConnectorAuthenticationRequired();
    }
    throw StateError('Personal transport failed: ${error.type.name}');
  } catch (_) {
    if (cancelToken?.isCancelled == true) {
      throw const LlmConnectorRequestCancelled();
    }
    throw StateError('Personal stream failed');
  } finally {
    client?.close(force: true);
  }
}
