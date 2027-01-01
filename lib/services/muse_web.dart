import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../ai_gateway/realtime_channel_unsupported.dart'
    if (dart.library.io) '../ai_gateway/realtime_channel_io.dart';
import '../models/ai_stream_event.dart';
import '../providers/muse_spark_turn.dart';
import '../providers/muse_spark_frames.dart';

import 'dart:typed_data';

import 'llm_connector_http_client.dart';

const museBase = 'https://gateway.meta.ai';
const museModel = 'muse-spark';
({String cookie, String auth})? museSession(String raw) {
  final fields = raw.split(';').map((s) => s.trim()).toList();
  if (fields.length != 2) return null;
  final cookie = fields
      .where((s) => RegExp(r'^ecto_1_sess=[!-~]+$').hasMatch(s))
      .firstOrNull;
  final auth = fields
      .where((s) => RegExp(r'^Authorization=[!-~]+$').hasMatch(s))
      .firstOrNull;
  if (cookie == null || auth == null) return null;
  return (cookie: cookie, auth: auth.substring('Authorization='.length));
}

List<int> _varint(int n) {
  final bytes = <int>[];
  while (n >= 128) {
    bytes.add((n & 127) | 128);
    n = n ~/ 128;
  }
  return [...bytes, n];
}

List<int> _message(Map<int, Object> fields) {
  final bytes = <int>[];
  fields.forEach((key, v) {
    if (v is int) {
      bytes.addAll([..._varint(key * 8), ..._varint(v)]);
      return;
    }
    final payload = v is String
        ? utf8.encode(v)
        : _message(v as Map<int, Object>);
    bytes.addAll([
      ..._varint(key * 8 + 2),
      ..._varint(payload.length),
      ...payload,
    ]);
  });
  return bytes;
}

Uint8List _frame(int type, Map<String, String> data) {
  final bytes = [
    if (type == 13) ...[0, 128],
    ...utf8.encode(jsonEncode(data)),
  ];
  final n = bytes.length;
  if (n > 0xffffff) throw const FormatException();
  return Uint8List.fromList([type, 0, 0, n, n >> 8, n >> 16, ...bytes]);
}

// Minimal single-turn fields from OmniRoute 84240a1b ws-frame.ts.
// Each turn owns all identifiers and carries no captured client state.
Uint8List _prompt(String text, String conversation, String request) {
  const uuid = Uuid();
  final now = DateTime.now().millisecondsSinceEpoch;
  final payload = _message({
    1: {
      1: {
        1: 'KADABRA__HOME__UNIFIED_INPUT_BAR',
        5: {
          5: {1: conversation},
        },
        6: 5,
        7: 'HUMAN_AGENT',
        10: 'ECTO1',
        12: {
          3: {1: 1001, 2: 'mode_thinking'},
          4: {1: 1},
        },
      },
      3: {4: 1},
      5: {1: now + 1, 3: now},
      6: request,
      7: {12: 1, 13: 1},
      10: {1: uuid.v4(), 3: uuid.v4(), 4: conversation},
      26: 0,
    },
    2: {
      1: {
        1: uuid.v4(),
        2: {1: conversation, 2: now, 3: DateTime.now().microsecondsSinceEpoch},
        5: 1,
      },
      2: text,
    },
  });
  return _frame(13, {'req-id': request, 'payload': base64Encode(payload)});
}

Stream<AIStreamEvent> sendMuseWeb({
  required String session,
  required String prompt,
  required Future<String> Function() credential,
  required CancelToken token,
  required Future<RealtimeChannelConnection> Function(
    Uri,
    Map<String, String>,
    Duration, {
    bool followRedirects,
  })
  connect,
}) async* {
  const uuid = Uuid();
  final credentials = museSession(session);
  if (credentials == null) throw const LlmConnectorAuthenticationRequired();
  final conversation = uuid.v4(), request = uuid.v4();
  final uri = Uri(
    scheme: 'wss',
    host: 'gateway.meta.ai',
    path: '/ws/clippy',
    queryParameters: {
      'x-dgw-appid': '1522763855472543',
      'x-dgw-appversion': '1.0.0',
      'x-dgw-authtype': '15:0',
      'x-dgw-version': '5',
      'x-dgw-uuid': '0',
      'x-dgw-tier': 'prod',
      'Authorization': credentials.auth,
      'x-dgw-app-origin': 'meta.ai',
      'x-dgw-app-clippy-request-id': request,
      'x-dgw-app-clippy-async': 'true',
    },
  );
  Future<void> check() async {
    if (await credential() != session) {
      throw const LlmConnectorAuthenticationRequired();
    }
    if (token.isCancelled) throw const LlmConnectorRequestCancelled();
  }

  await check();
  final connection = await connect(
    uri,
    {'Origin': 'https://www.meta.ai', 'Cookie': credentials.cookie},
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
    await check();
    channel.sink.add(
      _frame(15, {
        'x-dgw-app-x-ecto-conversation-id': conversation,
        'x-dgw-app-client-payload-type': 'PROTO_INSIDE_JSON',
      }),
    );
    channel.sink.add(_prompt(prompt, conversation, request));
    final answer = await decodeMuseSparkTurn(
      museSparkFrames(channel.stream.timeout(const Duration(seconds: 30))),
      closeCode: () => channel.closeCode,
    );
    await check();
    yield AIStreamEvent(answer);
  } finally {
    await close();
  }
}
