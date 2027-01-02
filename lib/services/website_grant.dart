import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'llm_oauth_flow.dart';

class WebsiteGrant {
  final String access;
  final String stored;
  const WebsiteGrant(this.access, this.stored);
}

class WebsiteReauthorization implements Exception {
  const WebsiteReauthorization();
}

Future<({int status, Map data})> exchangeWebsiteGrant(
    http.Client client, http.Request request) async {
  request.followRedirects = false;
  const timeout = Duration(seconds: 30);
  final response = await client.send(request).timeout(timeout);
  final bytes = BytesBuilder();
  await for (final part in response.stream.timeout(timeout)) {
    if (bytes.length + part.length > 65536) throw const LlmOAuthFlowException();
    bytes.add(part);
  }
  if (response.headers['content-type']?.split(';').first.trim().toLowerCase() !=
      'application/json') throw const LlmOAuthFlowException();
  final data = jsonDecode(utf8.decode(bytes.takeBytes()));
  if (data is! Map) throw const LlmOAuthFlowException();
  return (status: response.statusCode, data: data);
}

// An expiry hint never establishes the identity or permissions of a token.
Map? websiteJwtClaims(String token) {
  final parts = token.split('.');
  if (parts.length != 3 || parts[1].length > 32768) return null;
  try {
    final data = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
    return data is Map ? data : null;
  } on FormatException {
    return null;
  }
}

bool websiteJwtExpired(String token, {int skew = 0}) {
  final exp = websiteJwtClaims(token)?['exp'];
  return exp is num &&
      exp <= DateTime.now().millisecondsSinceEpoch ~/ 1000 + skew;
}
