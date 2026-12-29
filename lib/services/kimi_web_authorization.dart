import 'dart:convert';

import 'package:http/http.dart' as http;

import 'website_grant.dart';

// Kimi Web only. Kimi Code uses an independent device grant.
String _token(Object? value) {
  if (value is! String || value.length > 16384 ||
      !RegExp(r'^[A-Za-z0-9._~-]+$').hasMatch(value)) {
    throw const FormatException();
  }
  return value;
}

String? _subject(String access) {
  final claims = websiteJwtClaims(access);
  final id = claims?['sub'] ?? claims?['user_id'];
  return id is String && id.isNotEmpty ? id : null;
}

bool sameKimiUser(String previous, WebsiteGrant grant) {
  final id = previous.startsWith('{') ? jsonDecode(previous)['subject'] : _subject(previous);
  return id != null && id == _subject(grant.access);
}

Future<WebsiteGrant> renewKimiWeb(http.Client client, String previous,
    {bool importing = false}) async {
  final data = jsonDecode(previous);
  if (data is! Map) throw const FormatException();
  final refresh = _token(data['refresh_token']);
  const origin = 'https://www.kimi.ai';
  final request = http.Request('GET', Uri.parse('$origin/api/auth/token/refresh'));
  request.headers.addAll({
    'Authorization': 'Bearer $refresh',
    'Accept': 'application/json',
    'Origin': origin,
    'Referer': '$origin/',
  });
  final response = await exchangeWebsiteGrant(client, request);
  if (response.status == 401 || response.data['error'] == 'invalid_grant') {
    throw const WebsiteReauthorization();
  }
  if (response.status != 200) throw const FormatException();
  final access = _token(response.data['access_token']);
  final subject = _subject(access);
  if (subject == null || (!importing && data['subject'] != subject) ||
      websiteJwtClaims(access)?['exp'] is! num || websiteJwtExpired(access, skew: 30)) {
    throw const FormatException();
  }
  return WebsiteGrant(access, jsonEncode({
    'subject': subject,
    'refresh_token': _token(response.data['refresh_token'] ?? refresh),
  }));
}
