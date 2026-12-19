import 'package:dio/dio.dart';

import '../providers/notion_web_stream.dart';
import 'notion_web_turn.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

/// One workspace-visible thread. No retries after an uncertain submission.
Future<String> sendFreshNotionThread({
  required Dio client,
  required String cookie,
  required String spaceId,
  required String userId,
  required String model,
  required Set<String> grantedModels,
  required String text,
  required CancelToken token,
}) async {
  if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  if (cookie.length > 8192 ||
      !RegExp(r'^token_v2=[!#-+\--:<-\[\]-~]+$').hasMatch(cookie)) {
    throw const LlmConnectorAuthenticationRequired();
  }
  final body = notionWebTurn(
    spaceId: spaceId,
    userId: userId,
    model: model,
    grantedModels: grantedModels,
    text: text,
  );
  try {
    final reply = await client.post<ResponseBody>(
      'https://app.notion.com/api/v3/runInferenceTranscript',
      data: body,
      cancelToken: token,
      options: Options(
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(minutes: 2),
        headers: {
          'Cookie': cookie,
          'x-notion-space-id': spaceId,
          'x-notion-active-user-header': userId,
        },
      ),
    );
    if (reply.statusCode != 200 || token.isCancelled) {
      await reply.data?.stream.listen(null).cancel();
      if (reply.statusCode == 401 && !token.isCancelled) {
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('Notion request failed');
    }
    final event = await decodeFreshNotionThread(reply.data!.stream).single;
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
    return event.text;
  } on LlmConnectorAuthenticationRequired {
    rethrow;
  } catch (_) {
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
    throw StateError('Notion request failed');
  }
}
