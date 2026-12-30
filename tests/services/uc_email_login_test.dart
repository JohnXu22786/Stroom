import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/uc_email_login.dart';
import 'package:stroom/services/website_grant.dart';

void main() {
  test('UC uses the confirmed session and checks token identity', () async {
    const uid = '12345678-1234-4567-8123-123456789012';
    final http = Dio();
    final login = UcEmailLogin(http);
    var changed = false;
    http.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      expect(request.uri.host, 'clerk.uncensored.com');
      expect(request.followRedirects, isFalse);
      final headers = Headers();
      final step = request.uri.pathSegments.last;
      if (step == 'attempt_first_factor') headers.add('set-cookie', '__client=durable; Secure');
      if (step == 'tokens') expect(request.headers['Cookie'], '__client=durable');
      final claims = jsonEncode({'uid': changed ? uid.replaceFirst('1', '2') : uid, 'exp': 4102444800});
      final data = switch (step) {
        'sign_ins' => {'response': {'id': 'sia_1', 'supported_first_factors': [
          {'strategy': 'email_code', 'email_address_id': 'email_1'},
        ]}},
        'prepare_first_factor' => <String, dynamic>{},
        'attempt_first_factor' => {
          'response': {'status': 'complete', 'created_session_id': 'sess_1'},
          'client': {'sessions': [{'id': 'sess_1', 'user': {'id': uid}}]},
        },
        'tokens' => {'jwt': 'a.${base64Url.encode(utf8.encode(claims)).replaceAll('=', '')}.b'},
        _ => throw StateError(step),
      };
      handler.resolve(Response(requestOptions: request, data: data, headers: headers, statusCode: 200));
    }));
    await login.send('person@example.org');
    final stored = await login.verify('989898');
    expect(jsonDecode(stored), {'uid': uid, 'sid': 'sess_1', 'client': 'durable'});
    expect((await login.renew(stored)).stored, stored);
    changed = true;
    await expectLater(login.renew(stored), throwsA(isA<WebsiteReauthorization>()));
  });
}
