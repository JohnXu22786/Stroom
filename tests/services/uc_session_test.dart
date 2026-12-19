import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/uc_session.dart';
import 'package:stroom/services/llm_connector_authentication.dart';

void main() {
  const uid = '00000000-0000-4000-8000-000000000001';
  final now = DateTime.fromMillisecondsSinceEpoch(100000);
  String fixture(Object payload) =>
      'mock.${base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', '')}.private';
  test('UC extracts a live routing identifier', () {
    expect(ucSessionUid(fixture({'uid': uid, 'exp': 101}), now: now), uid);
  });
  test(
    'UC rejects malformed or expired metadata without disclosing tokens',
    () {
      for (final token in [
        'mock.private',
        'mock._.private',
        fixture([]),
        fixture({'uid': uid, 'exp': 100}),
        fixture({'uid': uid}),
        fixture({'uid': '../path', 'exp': 101}),
        fixture({'exp': 101}),
        fixture({'uid': uid, 'exp': '101'}),
      ]) {
        expect(
          () => ucSessionUid(token, now: now),
          throwsA(
            isA<LlmConnectorAuthenticationRequired>().having(
              (e) => e.toString(),
              'message',
              isNot(contains('private')),
            ),
          ),
        );
      }
    },
  );
}
