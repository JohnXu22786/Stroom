import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/amazon_q_device.dart';

void main() {
  late Dio dio;
  late List<RequestOptions> calls;
  late String login;
  setUp(() {
    login = 'https://view.awsapps.com/start/#/device';
    calls = [];
    dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add(request);
      final data = switch (request.uri.path) {
        '/client/register' => {'clientId': 'id', 'clientSecret': 'secret'},
        '/device_authorization' => {
          'deviceCode': 'device', 'userCode': 'ABCD',
          'verificationUri': login, 'interval': 1, 'expiresIn': 600,
        },
        '/token' => {'accessToken': 'access', 'refreshToken': 'refresh', 'expiresIn': 900},
        '/ListAvailableModels' => {'models': [{'modelId': 'allowed'}]},
        _ => throw StateError('Unexpected request'),
      };
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    }));
  });

  test('rejects untrusted verification origins', () async {
    login = 'https://example.org/start/#/device';
    await expectLater(AmazonQDeviceGrant.begin(dio, 'us-east-1'), throwsFormatException);
    expect(calls, hasLength(2));
  });

  test('cancellation prevents token exchange', () async {
    final grant = await AmazonQDeviceGrant.begin(dio, 'us-east-1');
    await expectLater(grant.complete(CancelToken()..cancel()), throwsFormatException);
    expect(calls, hasLength(2));
  });

  test('keeps OIDC independent of the Q profile region', () async {
    final grant = await AmazonQDeviceGrant.begin(dio, 'eu-central-1');
    expect(grant.userCode, 'ABCD');
    final result = await grant.complete(CancelToken());
    expect(calls.take(3).every((r) => r.uri.host == 'oidc.us-east-1.amazonaws.com'), isTrue);
    expect(calls.last.uri.host, 'q.eu-central-1.amazonaws.com');
    expect(calls.last.headers['Authorization'], 'Bearer access');
    expect(result.models.single.upstreamModelId, 'allowed');
    expect(result.bundle['refresh_token'], 'refresh');
    expect(result.bundle['oidcRegion'], 'us-east-1');
    expect(result.bundle.containsKey('deviceCode'), isFalse);
  });
}
