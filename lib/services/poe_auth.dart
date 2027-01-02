import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'llm_oauth_loopback.dart';

class PoeGrant {
  final String key;
  final DateTime? expiresAt;
  const PoeGrant(this.key, this.expiresAt);
}

/// Creates a Poe API key using Poe's documented Sign in with Poe flow.
/// The returned key belongs in OS secure storage.
class PoeAuth {
  final Uri _callback;
  final String _state;
  String? _verifier = _randomValue();
  late final Uri authorizationUri;

  PoeAuth(int port, String clientId)
      : this._(
          Uri(
            scheme: 'http',
            host: 'localhost',
            port: port,
            path: '/callback/${_randomValue()}',
          ),
          clientId,
        );

  PoeAuth._(this._callback, String clientId) : _state = _randomValue() {
    if (clientId.trim().isEmpty) {
      throw ArgumentError.value(clientId, 'clientId');
    }
    authorizationUri = Uri.https('poe.com', '/oauth/authorize', {
      'client_id': clientId.trim(),
      'redirect_uri': _callback.toString(),
      'response_type': 'code',
      'scope': 'apikey:create',
      'code_challenge_method': 'S256',
      'code_challenge': _challenge(_verifier!),
      'state': _state,
    });
  }

  static Future<PoeGrant?> authorize(
    String clientId,
    Future<Uri?> Function(Uri url, Future<Uri> callback) open, {
    Duration timeout = const Duration(minutes: 5),
  }) async {
    final path = '/callback/${_randomValue()}';
    final listener = await LlmOAuthLoopback.bind(path, host: 'localhost');
    http.Client? client;
    try {
      final attempt = PoeAuth._(listener.redirectUri, clientId);
      final callback = listener.nextCallback();
      callback.ignore();
      final result = await open(
        attempt.authorizationUri,
        callback,
      ).timeout(timeout);
      if (result == null) return null;
      client = http.Client();
      final key = await attempt.exchangeGrant(result, client);
      await listener.respond(accepted: true);
      return key;
    } catch (_) {
      await listener.respond(accepted: false);
      rethrow;
    } finally {
      client?.close();
      await listener.close();
    }
  }

  Future<String> exchange(Uri callback, http.Client client) async =>
      (await exchangeGrant(callback, client)).key;

  Future<PoeGrant> exchangeGrant(Uri callback, http.Client client) async {
    final verifier = _verifier;
    final params = callback.queryParametersAll;
    if (verifier == null) throw StateError('Authorization already used');
    if (callback.toString().split('?').first != _callback.toString() ||
        callback.hasFragment ||
        params.length != 2 ||
        params['code']?.length != 1 ||
        params['state']?.length != 1 ||
        params['code']!.single.trim().isEmpty ||
        params['state']!.single != _state) {
      throw const FormatException('Invalid Poe callback');
    }
    _verifier = null;
    final request = http.Request('POST', Uri.https('api.poe.com', '/token'))
      ..followRedirects = false
      ..bodyFields = {
        'grant_type': 'authorization_code',
        'client_id': authorizationUri.queryParameters['client_id']!,
        'code': params['code']!.single,
        'redirect_uri': _callback.toString(),
        'code_verifier': verifier,
      };
    final started = DateTime.now().toUtc();
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == 200) {
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['api_key'] is String) {
          final key = (data['api_key'] as String).trim();
          final lifetime = data['api_key_expires_in'];
          if (key.isNotEmpty &&
              !key.contains(RegExp(r'\s')) &&
              (lifetime == null ||
                  (lifetime is num &&
                      lifetime >= 1 &&
                      lifetime <= 253402300799))) {
            final expiry = lifetime == null
                ? null
                : started.add(Duration(seconds: (lifetime as num).floor()));
            if (expiry == null || expiry.isAfter(DateTime.now())) {
              return PoeGrant(key, expiry);
            }
          }
        }
      } on FormatException {
        // Keep the response body out of the public error.
      }
    }
    throw StateError('Poe key exchange failed');
  }

  static String _challenge(String verifier) => base64Url
      .encode(sha256.convert(utf8.encode(verifier)).bytes)
      .replaceAll('=', '');
  static String _randomValue() {
    final random = Random.secure();
    return base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }
}
