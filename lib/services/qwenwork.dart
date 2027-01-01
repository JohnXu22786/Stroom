import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:pointycastle/export.dart';
import 'package:uuid/uuid.dart';

const qwenWorkTypes = {'qwenwork', 'qwenwork-enterprise'};
const _uuid = Uuid();

String qwenWorkHost(String provider, Object? base) {
  if (provider == 'qwenwork') return 'gateway.qwenwork.cn';
  if (provider != 'qwenwork-enterprise' || base is! String)
    throw const FormatException();
  final uri = Uri.parse(base.contains('://') ? base : 'https://$base');
  if (uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !{'', '/'}.contains(uri.path) ||
      !RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$')
          .hasMatch(uri.host) ||
      {'local', 'localhost', 'internal'}.contains(uri.host.split('.').last)) {
    throw const FormatException();
  }
  return uri.host;
}

class QwenWorkGrant {
  final String _host;
  final String _nonce = _uuid.v4();
  final String _machine = _uuid.v4();
  final String _verifier;
  final bool _enterprise;
  final expiresAt = DateTime.now().add(const Duration(minutes: 10));

  QwenWorkGrant(String provider, Object? base)
      : _host = qwenWorkHost(provider, base),
        _enterprise = provider == 'qwenwork-enterprise',
        _verifier = _randomVerifier();

  static String _randomVerifier() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  Uri get login => Uri.https(_host, '/device/selectAccounts', {
        'nonce': _nonce,
        'machine_id': _machine,
        'client_id': const String.fromEnvironment('STROOM_QWENWORK_CLIENT_ID',
            defaultValue: 'e883ade2-e6e3-4d6d-adf7-f92ceff5fdcb'),
        'challenge': base64Url
            .encode(sha256.convert(ascii.encode(_verifier)).bytes)
            .replaceAll('=', ''),
        'challenge_method': 'S256',
        if (!_enterprise) 'redirect_uri': 'qwenwork-cn://',
      });

  Future<Map<String, dynamic>?> poll(Dio dio, CancelToken cancel) async {
    if (DateTime.now().isAfter(expiresAt)) throw const FormatException();
    final response = await dio.getUri<Object?>(
        Uri.https(_host, '/api/v1/deviceToken/poll', {
          'nonce': _nonce,
          'verifier': _verifier,
          'challenge_method': 'S256',
        }),
        options: Options(
            followRedirects: false,
            responseType: ResponseType.json,
            validateStatus: (s) => s == 200 || s == 202 || s == 404),
        cancelToken: cancel);
    if (response.statusCode != 200) return null;
    final data = response.data as Map;
    final token = data['token'] ?? data['device_token'];
    if (token is! String || token.isEmpty) throw const FormatException();
    var uid = data['user_id'];
    if (uid == null || uid == '') {
      final profile = await dio.getUri<Object?>(
          Uri.https(_host, '/api/v1/adapter/user/account-context',
              {'include': 'user,plan,quota'}),
          cancelToken: cancel,
          options: Options(
              followRedirects: false,
              headers: {'Authorization': 'Bearer $token'}));
      uid = (profile.data as Map)['user']['id'];
    }
    if (uid == null ||
        uid == '' ||
        cancel.isCancelled ||
        DateTime.now().isAfter(expiresAt)) {
      throw const FormatException();
    }
    final bundle = <String, dynamic>{
      'access_token': token,
      'machine_id': _machine,
      'user_id': uid.toString(),
      'account_host': _host,
      if (data['refresh_token'] is String)
        'refresh_token': data['refresh_token'],
      if (data['expires_at'] != null) 'expires_at': data['expires_at'],
    };
    final uri = Uri.https(_host, '/algo/api/v2/model/list');
    final catalog = await dio.getUri<Object?>(uri,
        cancelToken: cancel,
        options:
            Options(followRedirects: false, headers: _signed(uri, '', bundle)));
    final models = <String, dynamic>{};
    for (final row in (catalog.data as Map)['qwork'] as List) {
      if (row is! Map) continue;
      final key = row['key'];
      final source = row['source'] ?? 'system';
      if (key is! String ||
          source is! String ||
          {'auto', 'default'}.contains(key) ||
          !RegExp(r'^[a-zA-Z0-9_./:-]{1,160}$').hasMatch(key) ||
          !RegExp(r'^[a-zA-Z0-9_.-]{1,80}$').hasMatch(source)) continue;
      models[key] = {
        'key': key,
        'source': source,
        'is_reasoning': row['is_reasoning'] == true,
        if (row['max_output_tokens'] is int)
          'max_output_tokens': row['max_output_tokens']
      };
    }
    if (models.isEmpty) throw const FormatException();
    return bundle..['qwork'] = models;
  }
}

// Public service encryption key from OmniRoute b677395d, qwenworkCatalog.ts.
final _publicKey = RSAPublicKey(
    BigInt.parse(
        'c0f22307e5cd362e296bb04470f6de8fbf935ce24e8fcf511a0e2701329769c4'
        'a76e499bb938036a52af1eaf818cf79a2600620e3ce87e371d2ca6d85803606a'
        '1b3fa5e874643c9ed2db7e85673ef7227fca56e2e7c08f0927609bb896a9f24b'
        'e1782099a66016a5bfdc3f1ff756bfc9e88d7b5dc5be30bf45a0223a00ebcecf',
        radix: 16),
    BigInt.from(65537));

Map<String, String> _signed(Uri uri, String wire, Map bundle) {
  final uid = bundle['user_id'] as String;
  final machine = bundle['machine_id'] as String;
  if (uri.host != bundle['account_host'] || uid.contains(RegExp(r'[\r\n]'))) {
    throw const FormatException();
  }
  final key = Uint8List.fromList(ascii.encode(_uuid.v4().substring(0, 16)));
  final cipher = PaddedBlockCipher('AES/CBC/PKCS7')
    ..init(
        true,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
            ParametersWithIV<KeyParameter>(KeyParameter(key), key), null));
  final info = cipher.process(utf8.encode(jsonEncode({
    'uid': uid,
    'security_oauth_token': bundle['access_token'],
    'name': '',
    'aid': '',
    'email': '',
  })));
  final rsa = PKCS1Encoding(RSAEngine())
    ..init(true, PublicKeyParameter<RSAPublicKey>(_publicKey));
  final wrapped = base64Encode(rsa.process(key));
  final payload = base64Encode(utf8.encode(jsonEncode({
    'version': 'v1',
    'requestId': _uuid.v4(),
    'info': base64Encode(info),
    'cosyVersion': '1.1.75',
    'ideVersion': '',
  })));
  final time = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final path = uri.path.substring('/algo'.length);
  final digest =
      md5.convert(utf8.encode('$payload\n$wrapped\n$time\n$wire\n$path'));
  final bytes = utf8.encode(wire);
  return {
    'Authorization': 'Bearer COSY.$payload.$digest',
    'Cosy-Key': wrapped,
    'Cosy-User': uid,
    'Cosy-Date': '$time',
    'Cosy-Version': '1.1.75',
    'Cosy-Machineid': machine,
    'Cosy-Machinetoken': machine,
    'Cosy-Machinetype': '5',
    'Cosy-Clienttype': '6',
    'Cosy-Clientip': '127.0.0.1',
    'Cosy-Bodyhash': md5.convert(bytes).toString(),
    'Cosy-Bodylength': bytes.length.toString(),
    'Cosy-Sigpath': path,
    'Cosy-Data-Policy': 'disagree',
    'Cosy-Scene': 'qwork',
    'Cosy-Business-Product': 'qoder_work',
    'Cosy-Business-Type': 'agent',
    'Cosy-Organization-Id': '',
    'Cosy-Organization-Tags': '',
    'Login-Version': 'v2',
    'X-Request-Id': _uuid.v4(),
  };
}

({Uri uri, Map<String, String> headers, String body}) qwenWorkChat(
    String host, Map bundle, String model, Map input, String? conversationId) {
  final config = bundle['qwork'][model] as Map;
  final uri = Uri.https(
      host,
      '/algo/api/v2/service/pro/sse/agent_chat_generation',
      {'FetchKeys': 'llm_model_result', 'AgentId': 'agent_common'});
  final messages = <Map>[];
  final systems = <String>[];
  var text = '';
  for (final entry in input['messages'] as List) {
    final message = Map<String, dynamic>.from(entry as Map);
    final content = message['content'];
    if (content is List) {
      message['content'] =
          content.map((part) => part['text'] as String).join('\n');
    }
    if (const {'system', 'developer'}.contains(message['role'])) {
      systems.add(message['content'] as String);
    } else {
      if (message['role'] == 'user') text = message['content'] as String;
      messages.add(message);
    }
  }
  final id = _uuid.v4();
  final session = sha256.convert(utf8
      .encode(jsonEncode([bundle['user_id'], model, conversationId ?? id])));
  final limit = config['max_output_tokens'] as int? ?? 32768;
  final requested =
      input['max_completion_tokens'] ?? input['max_tokens'] ?? limit;
  final wire = jsonEncode({
    'request_id': id,
    'request_set_id': id,
    'chat_record_id': id,
    'session_id': session.toString().substring(0, 32),
    'stream': true,
    'chat_task': 'FREE_INPUT',
    'is_reply': true,
    'is_retry': false,
    'source': 1,
    'version': '3',
    'session_type': 'qodercli',
    'agent_id': 'agent_common',
    'task_id': 'common',
    'system': systems.join('\n\n'),
    'messages': messages,
    'tools': input['tools'] ?? [],
    'parameters': {'max_tokens': min(requested as int, limit)},
    'chat_context': {
      'chatPrompt': '',
      'imageUrls': null,
      'text': text,
      'features': [],
      'extra': {
        'context': [],
        'modelConfig': {'key': model, 'is_reasoning': config['is_reasoning']},
        'originalContent': text
      }
    },
    'model_config': config,
    'business': {
      'product': 'cli',
      'version': '1.0.0',
      'type': 'agent',
      'stage': 'start',
      'id': id,
      'name': String.fromCharCodes(text.runes.take(30)),
      'begin_at': DateTime.now().millisecondsSinceEpoch
    },
  });
  return (
    uri: uri,
    body: wire,
    headers: {
      ..._signed(uri, wire, bundle),
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      'X-Model-Key': model,
      'X-Model-Source': config['source'] as String,
    }
  );
}

Stream<List<int>> qwenWorkEvents(Stream<List<int>> source) async* {
  await for (final line
      in source.transform(utf8.decoder).transform(const LineSplitter())) {
    if (!line.startsWith('data:')) continue;
    final value = line.substring(5).trim();
    if (value.isEmpty) continue;
    final outer = value == '[DONE]' ? {'done': true} : jsonDecode(value) as Map;
    if ((outer['statusCodeValue'] ?? 200).toString() != '200')
      throw const FormatException();
    final body = outer['body'] ?? outer;
    if (outer['done'] == true || body == '[DONE]') {
      yield utf8.encode('data: [DONE]\n\n');
      return;
    }
    final chunk = body is String ? jsonDecode(body) as Map : body as Map;
    if (chunk['choices'] is! List) throw const FormatException();
    for (final choice in chunk['choices']) {
      final delta = choice['delta'];
      if (delta is Map && delta['finish_reason'] != null) {
        choice['finish_reason'] ??= delta.remove('finish_reason');
      }
    }
    final json = jsonEncode(chunk);
    yield utf8.encode('data: $json\n\n');
  }
}
