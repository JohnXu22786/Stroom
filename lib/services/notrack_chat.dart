import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';

const notrackBase = 'https://notrack.ai/api';
const notrackModel = 'notrack-c';

/// Text dispatch from OmniRoute d1ba822, with fresh history per request.
Stream<AIStreamEvent> sendNotrack({
  required Dio client,
  required Future<Map<String, String>> Function() headers,
  required CancelToken token,
  required String prompt,
}) async* {
  final response = await client.post<ResponseBody>(
    '$notrackBase/dispatch',
    cancelToken: token,
    options: Options(
      headers: {...await headers(), 'Accept': 'text/event-stream'},
      followRedirects: false,
      validateStatus: (code) => code == 200,
      responseType: ResponseType.stream,
    ),
    data: {
      'user_input': prompt,
      'mode': 'usual',
      'model': 'C',
      'persona': 'normal',
      'max_turns': 6,
      'chat_id': null,
      'attachments': [],
      'regenerate': false,
      'edit': false,
      'edit_mid': null,
    },
  );
  if (response.headers
          .value('content-type')
          ?.split(';')
          .first
          .trim()
          .toLowerCase() !=
      'text/event-stream') {
    await response.data?.stream.listen(null).cancel();
    throw StateError('Invalid Notrack response');
  }
  yield* AccountSse.notrack.decode(response.data!.stream);
}
