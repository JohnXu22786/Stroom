import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import '../providers/anthropic_chat_provider.dart';
import 'sse_data_line.dart';

const claudeWebBase = 'https://claude.ai/api';

({String cookie, String organization})? claudeWebSession(String secret) {
  final parts = secret.split(';').map((p) => p.trim()).toList();
  if (parts.length != 2) return null;
  final keys = parts.where((p) => RegExp(r'^sessionKey=[^;\s]+$').hasMatch(p));
  final organizations = parts.where(
    (p) => RegExp(
      r'^lastActiveOrg=[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$',
    ).hasMatch(p),
  );
  if (keys.length != 1 || organizations.length != 1) return null;
  return (
    cookie: parts.join('; '),
    organization: organizations.single.split('=').last,
  );
}

bool claudeWebModel(String id) => RegExp(r'^claude-[a-z0-9-]+$').hasMatch(id);

Stream<AIStreamEvent> sendClaudeWeb({
  required Dio client,
  required String cookie,
  required String model,
  required String prompt,
  required CancelToken token,
}) async* {
  final session = claudeWebSession(cookie);
  if (session == null || !claudeWebModel(model)) {
    throw const FormatException();
  }
  const uuid = Uuid();
  final path =
      '$claudeWebBase/organizations/${session.organization}/chat_conversations/${uuid.v4()}/completion';
  final response = await client
      .clone(options: BaseOptions())
      .post<ResponseBody>(
        path,
        cancelToken: token,
        options: Options(
          followRedirects: false,
          responseType: ResponseType.stream,
          headers: {
            'Cookie': session.cookie,
            'Origin': 'https://claude.ai',
            'Accept': 'text/event-stream',
          },
        ),
        data: {
          'prompt': prompt,
          'model': model,
          'timezone': 'UTC',
          'locale': 'en-US',
          'thinking_mode': 'off',
          'turn_message_uuids': {
            'human_message_uuid': uuid.v4(),
            'assistant_message_uuid': uuid.v4(),
          },
          'attachments': [],
          'files': [],
          'sync_sources': [],
          'completion_request_id': uuid.v4(),
          'rendering_mode': 'messages',
          'tools': [],
          'create_conversation_params': {
            'name': '',
            'model': model,
            'include_conversation_preferences': true,
            'paprika_mode': null,
            'compass_mode': null,
            'tool_search_mode': 'auto',
            'is_temporary': true,
            'enabled_imagine': true,
          },
        },
      );
  final stream = response.data!.stream;
  if (response.statusCode != 200 ||
      response.headers.value('content-type')?.split(';').first.trim() !=
          'text/event-stream') {
    await stream.listen(null).cancel();
    throw const FormatException();
  }
  final acc = AnthropicStreamAccumulator();
  var answered = false;
  var remaining = 16 * 1024 * 1024;
  await for (final line
      in stream
          .timeout(const Duration(minutes: 1))
          .map<List<int>>((chunk) {
            remaining -= chunk.length;
            if (remaining < 0) {
              throw const FormatException();
            }
            return chunk;
          })
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    final data = sseDataLineValue(line);
    if (data == null || data.isEmpty) continue;
    final frame = jsonDecode(data);
    if (frame is! Map<String, dynamic> ||
        frame['error'] != null ||
        frame['type'] == 'error')
      break;
    if (frame['type'] == 'message_stop') {
      if (answered) return;
      break;
    }
    for (final event in processAnthropicStreamData(frame, acc)) {
      if (!event.isReasoning && event.text.isNotEmpty) answered = true;
      yield event;
    }
  }
  throw const FormatException('Incomplete Claude website reply');
}
