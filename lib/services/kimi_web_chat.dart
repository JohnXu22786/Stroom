import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../models/ai_stream_event.dart';
import '../providers/kimi_web_stream.dart';

const kimiWebModelIds = {'k3', 'k2d6'};

/// Text-only Connect transport. The caller supplies an account-scoped client
/// and checks entitlement before selecting one of the supported aliases.
abstract final class KimiWebChat {
  static const _url =
      'https://www.kimi.ai/apiv2/kimi.gateway.chat.v1.ChatService/Chat';
  static const _mime = 'application/connect+json';

  static Stream<AIStreamEvent> send({
    required Dio authorizedClient,
    required Map<String, dynamic> body,
    required CancelToken cancelToken,
    String? session,
  }) async* {
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    final response = await authorizedClient.post<ResponseBody>(
      _url,
      data: _encode(body),
      cancelToken: cancelToken,
      options: Options(
        contentType: _mime,
        headers: {
          'Connect-Protocol-Version': '1',
          'Accept': _mime,
          if (session != null) 'Authorization': 'Bearer $session',
        },
        receiveTimeout: const Duration(minutes: 2),
        followRedirects: false,
        responseType: ResponseType.stream,
      ),
    );
    final media = response.headers
        .value('content-type')
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    final stream = response.data?.stream;
    if (response.statusCode != 200 || media != _mime || stream == null) {
      await stream?.listen(null).cancel();
      if (response.statusCode == 401) throw const KimiUnauthenticated();
      throw StateError('Expected Kimi Connect response');
    }
    yield* decodeKimiWeb(stream.cast<List<int>>());
  }

  static Uint8List _encode(Map<String, dynamic> body) {
    final messages = body['messages'];
    final tools = body['tools'];
    final effort = body['reasoning_effort'] ?? 'none';
    if (!kimiWebModelIds.contains(body['model']) ||
        messages is! List ||
        (tools != null && (tools is! List || tools.isNotEmpty)) ||
        body['tool_choice'] != null ||
        body['functions'] != null ||
        body['context_length'] != null ||
        !const {'none', 'low'}.contains(effort)) {
      throw const FormatException('Unsupported Kimi request');
    }
    final system = <String>[];
    final turns = <String>[];
    var hasUser = false;
    for (final message in messages) {
      if (message is! Map ||
          message['tool_calls'] != null ||
          message['function_call'] != null ||
          message['attachments'] != null) {
        throw const FormatException('Unsupported Kimi message');
      }
      final content = message['content'];
      final text = switch (content) {
        String s => s,
        List parts =>
          parts
              .map((part) {
                if (part is Map &&
                    const {'text', 'input_text'}.contains(part['type']) &&
                    part['text'] is String) {
                  return part['text'] as String;
                }
                throw const FormatException('Expected Kimi text');
              })
              .join('\n'),
        _ => throw const FormatException('Expected Kimi text'),
      };
      if (text.trim().isEmpty) {
        throw const FormatException('Empty Kimi message');
      }
      switch (message['role']) {
        case 'developer' || 'system':
          system.add(text);
        case 'user':
          hasUser = true;
          turns.add(turns.isEmpty ? text : 'User: $text');
        case 'assistant':
          turns.add('Assistant: $text');
        default:
          throw const FormatException('Unsupported Kimi role');
      }
    }
    if (!hasUser) throw const FormatException('Missing Kimi user message');
    const scenario = 'SCENARIO_K2D5';
    final payload = utf8.encode(
      jsonEncode({
        'chat_id': '',
        'project_id': '',
        'scenario': scenario,
        'tools': [],
        'message': {
          'id': '',
          'parent_id': '',
          'children_message_ids': [],
          'role': 'user',
          'blocks': [
            {
              'id': '',
              'message_id': '',
              'text': {'content': turns.join('\n\n')},
            },
          ],
          'scenario': scenario,
          'labels': [],
          'references': [],
          'is_goal': false,
        },
        'options': {
          'thinking': true,
          'enable_plugin': false,
          if (system.isNotEmpty) 'system_prompt': system.join('\n\n'),
          'reasoning_effort': effort == 'low'
              ? 'REASONING_EFFORT_LOW'
              : 'REASONING_EFFORT_NONE',
        },
      }),
    );
    if (payload.length > 8 * 1024 * 1024) {
      throw const FormatException('Kimi message too large');
    }
    final frame = Uint8List(payload.length + 5);
    ByteData.sublistView(frame).setUint32(1, payload.length);
    frame.setAll(5, payload);
    return frame;
  }
}
