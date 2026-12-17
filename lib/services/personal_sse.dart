import 'package:dio/dio.dart';

import 'llm_connector_http_client.dart';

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
  if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
  final client = openClient();
  try {
    final response = await client.postUri<ResponseBody>(
      endpoint,
      data: body,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: false,
        validateStatus: (_) => true,
        headers: {'Accept': 'text/event-stream'},
      ),
    );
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
    await for (final chunk in response.data!.stream) {
      yield chunk;
    }
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } on DioException catch (error) {
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    throw StateError('Personal transport failed: ${error.type.name}');
  } catch (_) {
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    throw StateError('Personal stream failed');
  } finally {
    client.close(force: true);
  }
}
