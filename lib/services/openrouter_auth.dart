import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// One OpenRouter key grant. Bind the loopback listener before creating it.
/// Keep the returned API key in secure storage, never in endpoint preferences.
class OpenRouterAuth {
  final Uri _callback;
  String? _verifier = _randomValue();
  late final Uri authorizationUri;

  OpenRouterAuth(int port)
    : _callback = Uri(
        scheme: 'http',
        host: 'localhost',
        port: RangeError.checkValueInInterval(port, 1, 65535),
        path: '/callback/${_randomValue()}',
      ) {
    authorizationUri = Uri.https('openrouter.ai', '/auth', {
      'callback_url': _callback.toString(),
      'code_challenge_method': 'S256',
      'code_challenge': _encode(sha256.convert(utf8.encode(_verifier!)).bytes),
    });
  }

  static String _randomValue() {
    final random = Random.secure();
    return _encode(List.generate(32, (_) => random.nextInt(256)));
  }

  static String _encode(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  Future<String> exchange(Uri callback, http.Client client) async {
    final verifier = _verifier;
    if (verifier == null) throw StateError('Authorization already used');
    final params = callback.queryParametersAll;
    final codes = params['code'];
    if (callback.toString().split('?').first != _callback.toString() ||
        callback.hasFragment ||
        params.length != 1 ||
        codes == null ||
        codes.length != 1 ||
        codes.single.trim().isEmpty) {
      throw const FormatException('Invalid OpenRouter callback');
    }
    _verifier = null;
    final request =
        http.Request('POST', Uri.https('openrouter.ai', '/api/v1/auth/keys'))
          ..followRedirects = false
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode({
            'code': codes.single,
            'code_verifier': verifier,
            'code_challenge_method': 'S256',
          });
    try {
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['key'] is String) {
          final key = (data['key'] as String).trim();
          if (key.isNotEmpty) return key;
        }
      }
    } on Exception {
      // Parser and transport exceptions may contain response data.
    }
    throw StateError('OpenRouter key exchange failed');
  }
}
