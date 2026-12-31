import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';
import 'hyperagent_thread.dart';
import 'hyperagent_turn.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

const hyperAgentBase = 'https://hyperagent.com/api';

Stream<AIStreamEvent> sendHyperAgent({
  required Dio client,
  required CancelToken token,
  required Future<Map<String, String>> Function() headers,
  required String prompt,
  required String model,
  required Set<String> selectedModels,
}) async* {
  final body = hyperAgentTextTurn(
    text: prompt,
    model: model,
    grantedModels: selectedModels,
  );
  final initial = (await headers())['Cookie']!;
  Future<String> cookie() async {
    if ((await headers())['Cookie'] != initial) {
      throw const LlmConnectorAuthenticationRequired();
    }
    return initial;
  }

  final id = await prepareHyperAgentThread(
    client: client,
    token: token,
    cookie: cookie,
    model: model,
  );
  final response = await client.post<ResponseBody>(
    '$hyperAgentBase/threads/$id/chat',
    data: body,
    cancelToken: token,
    options: Options(
      headers: {
        'Cookie': await cookie(),
        'Accept': 'text/event-stream',
        'x-request-id': const Uuid().v4(),
      },
      followRedirects: false,
      validateStatus: (code) => code == 200,
      responseType: ResponseType.stream,
    ),
  );
  if (response.headers
          .value('content-type')
          ?.split(';')
          .first
          .trim()
          .toLowerCase() !=
      'text/event-stream') {
    await response.data?.stream.listen(null).cancel();
    throw StateError('Invalid HyperAgent response');
  }
  yield* AccountSse.hyperAgent.decode(
    cancellableResponse(response.data!.stream, token),
  );
}
