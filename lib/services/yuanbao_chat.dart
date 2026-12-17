import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/account_sse.dart';
import 'llm_connector_cancellation.dart';

const yuanbaoBase = 'https://yuanbao.tencent.com/api';
const _agent = 'naQivTmsDa';
const _models = {
  'deepseek-v3': 'deep_seek_v3',
  'deepseek-r1': 'deep_seek',
  'hunyuan': 'hunyuan_gpt_175B_0404',
  'hunyuan-t1': 'hunyuan_t1',
};

final yuanbaoModelIds = Set<String>.unmodifiable({
  ..._models.keys,
  for (final id in _models.keys) '$id-search',
});

bool supportsYuanbao(String model) => yuanbaoModelIds.contains(model);

/// Text-only session protocol from OmniRoute d1ba822. Never default the model.
Stream<AIStreamEvent> sendYuanbao({
  required Dio client,
  required Future<Map<String, String>> Function() headers,
  required String model,
  required String prompt,
  required CancelToken token,
}) async* {
  if (!supportsYuanbao(model) || prompt.trim().isEmpty) {
    throw const FormatException('Invalid Yuanbao turn');
  }
  final search = model.endsWith('-search');
  final wire = _models[search ? model.substring(0, model.length - 7) : model]!;
  Future<Options> options(bool stream) async {
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
    final auth = await headers();
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
    return Options(
      headers: {
        ...auth,
        'Accept': stream ? 'text/event-stream' : 'application/json',
      },
      followRedirects: false,
      responseType: stream ? ResponseType.stream : ResponseType.json,
      validateStatus: (code) => code == 200,
    );
  }

  final created = await client.post<Object?>(
    '$yuanbaoBase/user/agent/conversation/create',
    data: {'agentId': _agent},
    options: await options(false),
    cancelToken: token,
  );
  final data = created.data;
  final id = data is Map ? data['id'] : null;
  if (id is! String || !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(id)) {
    throw StateError('Invalid Yuanbao conversation');
  }
  final reply = await client.post<ResponseBody>(
    '$yuanbaoBase/chat/$id',
    options: await options(true),
    cancelToken: token,
    data: {
      'agentId': _agent,
      'model': 'gpt_175B_0404',
      'chatModelId': wire,
      'prompt': prompt,
      'displayPrompt': prompt,
      'displayPromptType': 1,
      'plugin': 'Adaptive',
      'supportHint': 1,
      'version': 'v2',
      'multimedia': [],
      'options': {
        'imageIntention': {
          'needIntentionModel': true,
          'backendUpdateFlag': 2,
          'intentionStatus': true,
        },
      },
      if (search) 'supportFunctions': ['supportInternetSearch'],
    },
  );
  if (reply.headers
          .value('content-type')
          ?.split(';')
          .first
          .trim()
          .toLowerCase() !=
      'text/event-stream') {
    await reply.data?.stream.listen(null).cancel();
    throw StateError('Invalid Yuanbao response');
  }
  yield* AccountSse.yuanbao.decode(reply.data!.stream);
}
