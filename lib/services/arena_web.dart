import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import '../providers/website_event_stream.dart';

const arenaBase = 'https://arena.ai/nextjs-api';

bool arenaModel(String id) => RegExp(
  r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  caseSensitive: false,
).hasMatch(id);
bool arenaCookie(String value) =>
    RegExp(r'^arena-auth-prod-v1=[^;\s]+$').hasMatch(value);

Stream<AIStreamEvent> sendArena({
  required Dio client,
  required String cookie,
  required String model,
  required String prompt,
  required CancelToken token,
}) async* {
  if (!arenaCookie(cookie) || !arenaModel(model)) {
    throw const FormatException();
  }
  const uuid = Uuid();
  final response = await client
      .clone(options: BaseOptions())
      .post<ResponseBody>(
        '$arenaBase/stream/create-evaluation',
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (s) => s == 200,
          headers: {
            'Cookie': cookie,
            'Origin': 'https://arena.ai',
            'Referer': 'https://arena.ai/',
          },
        ),
        data: {
          'id': uuid.v7(),
          'mode': 'direct-battle',
          'modelAId': model,
          'userMessageId': uuid.v7(),
          'modelAMessageId': uuid.v7(),
          'userMessage': {
            'content': prompt,
            'experimental_attachments': [],
            'metadata': <String, dynamic>{},
          },
          'modality': 'chat',
          'recaptchaV3Token': null,
        },
      );
  final bytes = response.data!.stream;
  final type = response.headers
      .value('content-type')
      ?.split(';')
      .first
      .trim()
      .toLowerCase();
  if (response.statusCode != 200 ||
      !const {'text/plain', 'text/event-stream'}.contains(type)) {
    await bytes.listen(null).cancel();
    throw const FormatException('Invalid Arena stream');
  }
  yield* WebsiteEventStream.arenaA.decode(
    bytes.timeout(const Duration(minutes: 1)),
  );
}
