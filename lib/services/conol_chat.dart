import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/conol_stream.dart';

/// A single text turn in a fresh Conol session. No cross-account bindings.
Stream<AIStreamEvent> sendConol({
  required Dio authorizedClient,
  required String prompt,
  required CancelToken cancelToken,
  String timezone = 'UTC',
}) async* {
  if (prompt.trim().isEmpty) throw const FormatException('Empty Conol prompt');
  const root = 'https://conol.ai/api/sessions';
  Future<Response<Object?>> post(String url, Map<String, Object> body) async {
    final response = await authorizedClient.post<Object?>(
      url,
      data: body,
      cancelToken: cancelToken,
      options: Options(followRedirects: false),
    );
    if ((response.statusCode ?? 0) ~/ 100 != 2) {
      throw StateError('Conol submission failed');
    }
    return response;
  }

  final created = await post(root, {
    'source': {'type': 'home'},
    'messages': [],
    'timezone': timezone,
  });
  final data = created.data;
  final id = data is Map ? data['sessionId'] : null;
  if (id is! String || !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
    throw StateError('Invalid Conol session');
  }
  final url = '$root/$id/messages';
  await post(url, {
    'messages': [
      {'type': 'text', 'content': prompt},
    ],
    'timezone': timezone,
  });
  final response = await authorizedClient.get<ResponseBody>(
    '$url?logDeltas=1',
    cancelToken: cancelToken,
    options: Options(
      followRedirects: false,
      responseType: ResponseType.stream,
      headers: const {'Accept': 'text/event-stream, application/x-ndjson'},
    ),
  );
  final media = response.headers
      .value('content-type')
      ?.split(';')
      .first
      .trim()
      .toLowerCase();
  final stream = response.data?.stream;
  if (response.statusCode != 200 ||
      stream == null ||
      !const {'text/event-stream', 'application/x-ndjson'}.contains(media)) {
    await stream?.listen(null).cancel();
    throw StateError('Expected Conol response stream');
  }
  yield* decodeConol(stream.cast<List<int>>());
}
