import 'dart:convert';

import 'llm_connector_authentication.dart';

/// Routing metadata only. The UC backend authenticates the supplied token.
String ucSessionUid(String token, {DateTime? now}) {
  try {
    final parts = token.split('.');
    if (parts.length == 3 &&
        parts.every((part) => RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(part))) {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is Map) {
        final uid = payload['uid'];
        final exp = payload['exp'];
        if (uid is String &&
            RegExp(
              r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
            ).hasMatch(uid) &&
            exp is int &&
            exp > (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000) {
          return uid;
        }
      }
    }
  } on FormatException {
    // The decoder error can include parts of the session.
  }
  throw const LlmConnectorAuthenticationRequired();
}
