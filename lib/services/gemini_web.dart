import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_stream_event.dart';
import '../providers/gemini_web_snapshot.dart';

const geminiWebBase = 'https://gemini.google.com';
const geminiWebModel = 'gemini-web-default';
bool geminiCookie(String value) {
  final seen = <String>{};
  for (final part in value.split(';')) {
    final match =
        RegExp(r'^(__Secure-1PSID(?:TS)?)=([^;\s]+)$').firstMatch(part.trim());
    if (match == null || !seen.add(match[1]!)) return false;
  }
  return seen.contains('__Secure-1PSID');
}

const _generatePath =
    '/_/BardChatUi/data/assistant.lamda.BardFrontendService/StreamGenerate';

// Run last so an inherited Dio interceptor cannot redirect the session.
Interceptor geminiRequestGuard({required bool maintenance}) =>
    InterceptorsWrapper(onRequest: (options, handler) {
      final uri = options.uri;
      final cookie = options.headers['Cookie'];
      final page =
          options.method == 'GET' && uri.path == '/app' && !uri.hasQuery;
      final chat =
          !maintenance && options.method == 'POST' && uri.path == _generatePath;
      if (uri.scheme != 'https' ||
          uri.origin != geminiWebBase ||
          uri.userInfo.isNotEmpty ||
          uri.hasFragment ||
          options.followRedirects ||
          (!page && !chat) ||
          options.headers.keys.any((key) => key.toLowerCase() == 'host') ||
          cookie is! String ||
          !geminiCookie(cookie)) {
        handler.reject(DioException(requestOptions: options));
        return;
      }
      handler.next(options);
    });

Stream<AIStreamEvent> sendGeminiWeb({
  required Dio client,
  required Future<Map<String, String>> Function() headers,
  required String prompt,
  required String model,
  required CancelToken token,
}) async* {
  final cookie = (await headers())['Cookie']!;
  if (!geminiCookie(cookie) || model != geminiWebModel) {
    throw const FormatException();
  }
  final http = client.clone(
    options: BaseOptions(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(minutes: 1),
      headers: {
        'Cookie': cookie,
        'Origin': geminiWebBase,
        'Referer': '$geminiWebBase/app',
      },
    ),
  );
  http.interceptors.add(geminiRequestGuard(maintenance: false));
  final page = await http.get<ResponseBody>(
    '$geminiWebBase/app',
    options: Options(responseType: ResponseType.stream),
    cancelToken: token,
  );
  final html = await geminiWebBody(page.data!.stream);
  String field(String key) {
    final value = RegExp('"$key":\\s*"([^"\\s]+)"').firstMatch(html)?[1];
    // An incomplete page can be a temporary challenge or a markup change.
    if (value == null) throw const FormatException();
    return value;
  }

  final params = {
    'bl': field('cfb2h'),
    'f.sid': field('FdrFJe'),
    'hl': 'en',
    'rt': 'c',
    '_reqid':
        (DateTime.now().millisecondsSinceEpoch % 90000 + 10000).toString(),
  };
  final input = List<Object?>.filled(81, null);
  <int, Object>{
    0: [prompt, 0, null, null, null, null, 0],
    1: ['en'],
    2: ['', '', '', null, null, null, null, null, null, ''],
    6: [1],
    7: 1,
    10: 1,
    11: 0,
    17: [
      [0],
    ],
    18: 0,
    27: 1,
    30: [4],
    41: [1],
    45: 1,
    53: 0,
    59: const Uuid().v4().toUpperCase(),
    61: [],
    68: 1,
    79: 1,
    80: 1,
  }.forEach((i, v) => input[i] = v);
  if ((await headers())['Cookie'] != cookie) {
    throw StateError('Gemini session changed during page load');
  }
  final reply = await http.post<ResponseBody>(
    '$geminiWebBase$_generatePath',
    queryParameters: params,
    data: {
      'at': field('SNlM0e'),
      'f.req': jsonEncode([null, jsonEncode(input)]),
    },
    options: Options(
      contentType: Headers.formUrlEncodedContentType,
      responseType: ResponseType.stream,
    ),
    cancelToken: token,
  );
  final raw = await geminiWebBody(reply.data!.stream);
  yield AIStreamEvent(geminiWebSnapshot(raw, requireComplete: true));
}
