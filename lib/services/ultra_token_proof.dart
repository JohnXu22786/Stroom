import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:jose/jose.dart';
import 'package:uuid/uuid.dart';

import 'google_desktop_clients.dart';
import 'llm_connector_service.dart';

/// OmniRoute 375b0752 googleAiUltraAuth.ts. One proof key per login.
class UltraTokenProof {
  UltraTokenProof(Map? previous)
      : key = previous == null
            ? JsonWebKey.generate('ES256')
            : JsonWebKey.fromJson(
                Map<String, dynamic>.from(previous['key'] as Map)),
        nonce = previous?['nonce'] as String?;

  final JsonWebKey key;
  String? nonce;
  static final endpoint = Uri.https('oauth2.googleapis.com', '/token');

  Map<String, dynamic> get stored => {
        'key': key.toJson(),
        if (nonce != null) 'nonce': nonce,
      };

  String sign({String? authorizationCode}) {
    String encode(List<int> bytes) =>
        base64Url.encode(bytes).replaceAll('=', '');
    String part(Map value) => encode(utf8.encode(jsonEncode(value)));
    final jwk = key.toPublicJson();
    final header = part({
      'typ': 'dpop+jwt',
      'alg': 'ES256',
      'jwk': {
        for (final name in ['kty', 'crv', 'x', 'y']) name: jwk[name]
      },
    });
    final claims = part({
      'jti': authorizationCode == null
          ? const Uuid().v4()
          : encode(sha256.convert(utf8.encode(authorizationCode)).bytes),
      'htm': 'POST',
      'htu': endpoint.toString(),
      'iat': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      if (nonce != null) 'nonce': nonce,
    });
    final input = '$header.$claims';
    final signature = key.sign(ascii.encode(input), algorithm: 'ES256');
    if (signature.length != 64) throw const LlmAccountConnectorException();
    return '$input.${encode(signature)}';
  }

  // Only called for the built-in Hermes registration. No account or token
  // information is sent to the portal, even during refresh.
  static Future<String> registration(Dio http) async {
    final response = await http.getUri<ResponseBody>(
      Uri.https(
          'portal.nousresearch.com', '/api/oauth/gemini-auth/desktop-config'),
      options: Options(
          followRedirects: false,
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 5)),
    );
    final bytes = <int>[];
    if (response.statusCode != 200 || response.data == null)
      throw const LlmAccountConnectorException();
    await for (final chunk in response.data!.stream) {
      if (bytes.length + chunk.length > 8192)
        throw const LlmAccountConnectorException();
      bytes.addAll(chunk);
    }
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map || value['client_id'] != GoogleDesktopClients.ultraId) {
      throw const LlmAccountConnectorException();
    }
    final secret = value['client_secret'];
    if (secret is! String ||
        !RegExp(r'^GOCSPX-[A-Za-z0-9_-]{20,64}$').hasMatch(secret)) {
      throw const LlmAccountConnectorException();
    }
    return secret;
  }
}
