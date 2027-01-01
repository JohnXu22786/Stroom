import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) '../ai_gateway/realtime_channel_io.dart';
import '../models/ai_stream_event.dart';
import '../providers/m365_turn.dart';
import 'llm_connector_http_client.dart';

// Local routing hints only. The substrate service authenticates the token.
String? m365Route(String token) {
  try {
    final parts = token.split('.');
    if (parts.length != 3 ||
        parts.any((p) => !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(p))) {
      return null;
    }
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    if (claims is! Map ||
        !const {
          'https://substrate.office.com',
          'https://substrate.office.com/',
        }.contains(claims['aud']) ||
        claims['exp'] is! int ||
        claims['exp'] * 1000 <= DateTime.now().millisecondsSinceEpoch ||
        claims['scp'] is! String) {
      return null;
    }
    final scopes = (claims['scp'] as String).split(' ').toSet();
    if (!scopes.containsAll({'M365Chat.Read', 'sydney.readwrite'})) return null;
    final guid = RegExp(
      r'^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$',
      caseSensitive: false,
    );
    if (!guid.hasMatch('${claims['oid']}') ||
        !guid.hasMatch('${claims['tid']}')) {
      return null;
    }
    return '${claims['oid']}@${claims['tid']}';
  } on FormatException {
    return null;
  }
}

Stream<AIStreamEvent> sendM365Web({
  required String session,
  required String prompt,
  required Future<String> Function() credential,
  required CancelToken token,
  required Future<RealtimeChannelConnection> Function(
    Uri,
    Map<String, String>,
    Duration, {
    bool followRedirects,
  }) connect,
}) async* {
  const uuid = Uuid();
  final route = m365Route(session);
  if (route == null) throw const LlmConnectorAuthenticationRequired();
  final key = uuid.v4().replaceAll('-', ''),
      conversation = uuid.v4(),
      client = uuid.v4();
  final uri = Uri(
    scheme: 'wss',
    host: 'substrate.office.com',
    path: '/m365Copilot/Chathub/$route',
    queryParameters: {
      'chatsessionid': key,
      'XRoutingParameterSessionKey': key,
      'clientrequestid': key,
      'X-SessionId': client,
      'ConversationId': conversation,
      'access_token': session,
      'source': 'officeweb',
      'product': 'Office',
      'agentHost': 'Bizchat.FullScreen',
      'agent': 'web',
    },
  );
  Future<void> check() async {
    if (await credential() != session) throw const LlmConnectorHttpException();
    if (m365Route(session) == null) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  await check();
  final connection = await connect(
    uri,
    {'Origin': 'https://m365.cloud.microsoft'},
    const Duration(seconds: 15),
    followRedirects: false,
  );
  final channel = connection.channel;
  var closed = false;
  Future<void> close() async {
    if (closed) return;
    closed = true;
    try {
      await connection.abort();
    } catch (_) {}
  }

  unawaited(token.whenCancel.then((_) => close()));
  try {
    try {
      await channel.ready.timeout(const Duration(seconds: 15));
    } catch (error) {
      if (token.isCancelled) throw const LlmConnectorRequestCancelled();
      if (connection.handshakeStatusCode(error) == 401) {
        throw const LlmConnectorAuthenticationRequired();
      }
      throw const LlmConnectorHttpException();
    }
    final frames = channel.stream.cast<String>().asyncMap((frame) async {
      await check();
      return frame;
    });
    yield* startM365Turn(
      incoming: frames,
      send: channel.sink.add,
      invoke: () {
        if (token.isCancelled) throw const LlmConnectorRequestCancelled();
        channel.sink.add(
          '${jsonEncode({
                'type': 4,
                'target': 'chat',
                'invocationId': '0',
                'arguments': [
                  {
                    'conversationId': conversation,
                    'sessionId': client,
                    'traceId': key,
                    'clientCorrelationId': key,
                    'isStartOfSession': true,
                    'source': 'officeweb',
                    'productThreadType': 'Office',
                    'tone': 'Magic',
                    'allowedMessageTypes': ['Chat'],
                    'plugins': [],
                    'message': {
                      'author': 'user',
                      'messageType': 'Chat',
                      'requestId': uuid.v4(),
                      'text': prompt,
                      'locale': 'en-us',
                      'inputMethod': 'Keyboard'
                    },
                  },
                ],
              })}\x1e',
        );
      },
    );
  } finally {
    await close();
  }
}
