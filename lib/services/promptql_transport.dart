import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;

import 'promptql_chat.dart';

class _Transport extends http.BaseClient {
  _Transport(this.client, this.token, this.check);
  final Dio client;
  final CancelToken token;
  final Future<void> Function() check;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    const endpoint =
        'https://data.prompt.ql.app/promptql/playground-v2-hge/v1/graphql';
    if (request is! http.Request ||
        request.url.toString() != endpoint ||
        request.method != 'POST')
      throw StateError('Invalid PromptQL request');
    await check();
    final response = await client.post<ResponseBody>(
      endpoint,
      data: request.body,
      cancelToken: token,
      options: Options(
        headers: {'Authorization': request.headers['authorization']},
        contentType: 'application/json',
        followRedirects: false,
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(seconds: 30),
        validateStatus: (_) => true,
      ),
    );
    final stream = response.data!.stream;
    if (response.statusCode != 200) {
      await stream.listen(null).cancel();
      return http.StreamedResponse(
        const Stream.empty(),
        response.statusCode ?? 500,
      );
    }
    var bytes = 0;
    return http.StreamedResponse(
      stream.map((chunk) {
        bytes += chunk.length;
        if (bytes > 8388608) throw StateError('PromptQL response too large');
        return chunk;
      }),
      200,
    );
  }
}

Future<Map<String, String>> promptQlCatalog(
  Dio client,
  String session,
  Future<void> Function() check,
) async {
  final api = PromptQlChat.playground(
    _Transport(client, CancelToken(), check),
    session,
  );
  final models = await api.models();
  await check();
  return {for (final model in models) model.routeId: model.label};
}

Future<String> sendPromptQl(
  Dio client,
  String session,
  CancelToken token,
  Future<void> Function() check,
  String route,
  String prompt,
) async {
  final api = PromptQlChat.playground(
    _Transport(client, token, check),
    session,
  );
  final model = (await api.models()).where((m) => m.routeId == route).single;
  final result = await api.complete(
    model,
    prompt,
    cancelled: () => token.isCancelled,
  );
  await check();
  return result;
}
