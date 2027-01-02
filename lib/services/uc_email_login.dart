import 'dart:convert';

import 'package:dio/dio.dart';

import 'uc_session.dart';
import 'website_grant.dart';

/// OmniRoute 375b0752, executors/uc/{emailLogin,clerkAuth}.ts.
class UcEmailLogin {
  final Dio http;
  UcEmailLogin(this.http);
  final _cookies = <String, String>{};
  bool _receivedClient = false;
  String? _attempt;
  static final _id = RegExp(r'^[a-zA-Z0-9_-]+$');
  static const _path = '/v1/client/sign_ins';

  Future<Map> _post(String path, Map<String, String> fields) async {
    final response = await http.postUri<Object?>(
      Uri.https('clerk.uncensored.com', path, {
        '_clerk_js_version': '5.128.3',
        if (path.startsWith(_path)) '__clerk_api_version': '2025-11-10',
      }),
      data: Uri(queryParameters: fields).query,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        receiveTimeout: const Duration(seconds: 12),
        followRedirects: false,
        validateStatus: (status) => status == 200 || status == 401,
        headers: {
          'Origin': 'https://uncensored.com',
          'Referer': 'https://uncensored.com/',
          if (_cookies.isNotEmpty)
            'Cookie':
                _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
        },
      ),
    );
    if (response.statusCode == 401) throw const WebsiteReauthorization();
    if (response.statusCode != 200 || response.data is! Map)
      throw const FormatException();
    for (final header in response.headers['set-cookie'] ?? const <String>[]) {
      final pair = header.split(';').first;
      final split = pair.indexOf('=');
      if (split < 1) continue;
      final key = pair.substring(0, split);
      final value = pair.substring(split + 1);
      if (_id.hasMatch(key) && !value.contains(RegExp(r'[\s;,]'))) {
        if (key == '__client') _receivedClient = true;
        _cookies[key] = value;
      }
    }
    return response.data as Map;
  }

  Future<void> send(String email) async {
    _attempt = null;
    _cookies.clear();
    final body =
        await _post(_path, {'locale': 'en-CA', 'identifier': email.trim()});
    final data = body['response'] ?? body;
    final id = data['id'];
    final factors = data['supported_first_factors'];
    if (id is! String || !_id.hasMatch(id) || factors is! List)
      throw const FormatException();
    final factor = factors
        .whereType<Map>()
        .firstWhere((f) => f['strategy'] == 'email_code');
    final address = factor['email_address_id'];
    if (address is! String || address.isEmpty) throw const FormatException();
    await _post('$_path/$id/prepare_first_factor', {
      'email_address_id': address,
      'strategy': 'email_code',
    });
    _attempt = id;
  }

  Future<String> verify(String code) async {
    final id = _attempt;
    if (id == null || code.trim().isEmpty) throw const FormatException();
    _receivedClient = false;
    final body = await _post('$_path/$id/attempt_first_factor', {
      'strategy': 'email_code',
      'code': code.trim(),
    });
    final data = body['response'] ?? body;
    final sid = data['created_session_id'];
    final sessions = body['client']?['sessions'];
    final cookie = _cookies['__client'];
    if (data['status'] != 'complete' ||
        sid is! String ||
        !_id.hasMatch(sid) ||
        cookie == null ||
        !_receivedClient ||
        cookie.isEmpty ||
        sessions is! List) throw const FormatException();
    final uid = sessions
        .whereType<Map>()
        .firstWhere((s) => s['id'] == sid)['user']?['id'];
    if (uid is! String || uid.isEmpty) throw const FormatException();
    _attempt = null;
    return jsonEncode({'sid': sid, 'uid': uid, 'client': cookie});
  }

  Future<WebsiteGrant> renew(String stored) async {
    final data = jsonDecode(stored);
    final sid = data['sid'];
    final cookie = data['client'];
    if (sid is! String ||
        !_id.hasMatch(sid) ||
        cookie is! String ||
        !RegExp(r'^[a-zA-Z0-9_.~-]+$').hasMatch(cookie))
      throw const FormatException();
    _cookies.clear();
    _cookies['__client'] = cookie;
    final result = await _post('/v1/client/sessions/$sid/tokens', const {});
    final jwt = result['jwt'];
    if (jwt is! String || ucSessionUid(jwt) != data['uid'])
      throw const WebsiteReauthorization();
    return WebsiteGrant(jwt, stored);
  }
}
