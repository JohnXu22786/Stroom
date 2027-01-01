import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../providers/notion_web_stream.dart';
import 'notion_web_turn.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

const notionBase = 'https://app.notion.com/api/v3';

({String space, String user, String route})? notionSession(String cookie) {
  if (cookie.length > 8192 || cookie.contains(RegExp(r'[^ -~]'))) return null;
  final fields = cookie.split(';').map((s) => s.trim()).toList();
  if (fields.length != 3) return null;
  final uuid = RegExp(
    r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
  );
  String? field(String name) => fields
      .where((s) => s.startsWith('$name='))
      .firstOrNull
      ?.substring(name.length + 1);
  final space = field('space_id');
  final user = field('notion_user_id');
  if (space == null ||
      user == null ||
      !uuid.hasMatch(space) ||
      !uuid.hasMatch(user) ||
      !fields.any(RegExp(r'^token_v2=[!#-+\--:<-\[\]-~]+$').hasMatch)) {
    return null;
  }
  return (
    space: space,
    user: user,
    route: notionRouteId(space, user, 'notion-ai'),
  );
}

String notionRouteId(String spaceId, String userId, String model) =>
    'notion-${sha256.convert(utf8.encode(jsonEncode([
          spaceId,
          userId,
          model
        ])))}';

/// One workspace-visible thread. No retries after an uncertain submission.
Future<String> sendFreshNotionThread({
  required Dio client,
  required String cookie,
  required String spaceId,
  required String userId,
  required String routeId,
  required Set<String> grantedModels,
  required String text,
  required CancelToken token,
}) async {
  if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  if (cookie.length > 8192 || cookie.contains(RegExp(r'[^ -~]'))) {
    throw const LlmConnectorAuthenticationRequired();
  }
  final fields = cookie.split(';').map((s) => s.trim()).toList();
  if (fields.length != 3 ||
      !fields.remove('space_id=$spaceId') ||
      !fields.remove('notion_user_id=$userId') ||
      !RegExp(r'^token_v2=[!#-+\--:<-\[\]-~]+$').hasMatch(fields.single)) {
    throw const LlmConnectorAuthenticationRequired();
  }
  final model = grantedModels.singleWhere(
    (id) => notionRouteId(spaceId, userId, id) == routeId,
    orElse: () => throw StateError('Unavailable Notion route'),
  );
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
          'Cookie': fields.single,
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
