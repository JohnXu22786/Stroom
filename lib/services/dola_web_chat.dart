import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import 'dola_turn.dart';
import 'llm_connector_authentication.dart';
import 'llm_connector_cancellation.dart';

const dolaBase = 'https://www.dola.com/chat';
const dolaModels = {'dola-speed', 'dola-deep-think'};
({String cookie, String deviceId})? dolaSession(String secret) {
  final pairs = secret.split(RegExp(r'; ?'));
  final ids = pairs.where((pair) => pair.startsWith('device_id=')).toList();
  if (ids.length != 1) {
    return null;
  }
  final id = ids.single.substring('device_id='.length);
  pairs.remove(ids.single);
  final cookie = pairs.join('; ');
  if (!RegExp(r'^[0-9]{1,32}$').hasMatch(id) ||
      dolaFingerprint(cookie) == null) {
    return null;
  }
  return (cookie: cookie, deviceId: id);
}

String? dolaFingerprint(String session) {
  if (session.length > 8192) {
    return null;
  }
  final values = <String, String>{};
  for (final pair in session.split(RegExp(r'; ?'))) {
    final match = RegExp(
      r'^(sessionid|sessionid_ss|ttwid|s_v_web_id)=([a-zA-Z0-9._~%=-]+)$',
    ).firstMatch(pair);
    if (match == null || values.containsKey(match[1])) {
      return null;
    }
    values[match[1]!] = match[2]!;
  }
  if (!values.containsKey('sessionid') || !values.containsKey('ttwid')) {
    return null;
  }
  return values['s_v_web_id'];
}

Stream<AIStreamEvent> sendDolaWeb({
  required Dio client,
  required CancelToken token,
  required Future<String> Function() cookie,
  required String model,
  required String deviceId,
  required String query,
  void Function()? onUnauthorized,
}) {
  final mode = DolaMode.select(model);
  if (!RegExp(r'^[0-9]{1,32}$').hasMatch(deviceId) || query.trim().isEmpty) {
    throw const FormatException();
  }
  void check() {
    if (token.isCancelled) {
      throw const LlmConnectorRequestCancelled();
    }
  }

  Stream<AIStreamEvent> events() async* {
    check();
    try {
      final session = await cookie();
      check();
      final fp = dolaFingerprint(session);
      if (fp == null) {
        throw const LlmConnectorAuthenticationRequired();
      }
      const origin = 'https://www.dola.com';
      final response = await client.post<ResponseBody>(
        '$dolaBase/completion',
        queryParameters: {
          'aid': '495671',
          'real_aid': '495671',
          'device_platform': 'web',
          'device_id': deviceId,
          'web_id': deviceId,
          'tea_uuid': deviceId,
          'web_tab_id': const Uuid().v4(),
          'pc_version': '3.25.3',
          'pkg_type': 'release_version',
          'version_code': '20800',
          'samantha_web': '1',
          'web_platform': 'browser',
          'use-olympus-account': '1',
          'fp': fp,
        },
        data: mode.createTurn(prompt: query, fingerprint: fp),
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          contentType: 'application/json',
          headers: {
            'Cookie': session,
            'Origin': origin,
            'Referer': '$dolaBase/',
            'Accept': 'text/event-stream',
          },
        ),
      );
      final stream = response.data?.stream;
      final type = response.headers['content-type'];
      if (token.isCancelled ||
          response.statusCode != 200 ||
          type == null ||
          type.length != 1 ||
          type.single.split(';').first.trim().toLowerCase() !=
              'text/event-stream') {
        await stream?.listen(null).cancel();
        check();
        if (response.statusCode == 401) {
          onUnauthorized?.call();
          throw const LlmConnectorAuthenticationRequired();
        }
        throw const FormatException();
      }
      await for (final event in mode.decoder.decode(stream!)) {
        check();
        yield event;
      }
      check();
    } on LlmConnectorAuthenticationRequired {
      rethrow;
    } catch (e) {
      check();
      if (e is DioException && e.response?.statusCode == 401) {
        onUnauthorized?.call();
        throw const LlmConnectorAuthenticationRequired();
      }
      throw StateError('Dola query failed');
    }
  }

  return events();
}
