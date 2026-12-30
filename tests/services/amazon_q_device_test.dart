import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/amazon_q_device.dart';

void main() {
  late Dio dio;
  late List<RequestOptions> calls;
  late String login;
  late bool hasProfiles;
  setUp(() {
    login = 'https://view.awsapps.com/start/#/device';
    calls = [];
    hasProfiles = true;
    dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add(request);
      final data = switch (request.uri.path) {
        '/oauth/device/authorization' => {
          'deviceCode': 'social', 'verificationUriComplete': login,
          'expiresInMilliseconds': 300000, 'intervalInMilliseconds': 1000,
        },
        '/oauth/device/poll' => calls.length == 2
            ? {'status': 'authorization_pending'}
            : {'accessToken': 'access', 'refreshToken': 'refresh',
               'profileArn': 'arn:aws:codewhisperer:eu-central-1:123456789012:profile/EU'},
        '/client/register' => {'clientId': 'id', 'clientSecret': 'secret'},
        '/device_authorization' => {
          'deviceCode': 'device', 'userCode': 'ABCD',
          'verificationUri': login, 'interval': 1, 'expiresIn': 600,
        },
        '/token' => {'accessToken': 'access', 'refreshToken': 'refresh', 'expiresIn': 900},
        '/' => {'profiles': !hasProfiles ? [] : [
          {'arn': 'arn:aws:codewhisperer:us-east-1:123456789012:profile/US'},
          {'arn': 'arn:aws:codewhisperer:eu-central-1:123456789012:profile/EU'},
        ]},
        '/ListAvailableModels' => {'models': [{'modelId': 'allowed'}]},
        _ => throw StateError('Unexpected request'),
      };
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    }));
  });

  for (final provider in ['google', 'github']) {
    test('Kiro $provider waits for approval and uses the granted profile', () async {
      login = 'https://kiro.dev/device?user_code=ABCD';
      final grant = await AmazonQDeviceGrant.begin(dio, 'us-east-1', socialProvider: provider);
      expect(grant.login.toString(), login);
      expect(grant.userCode, isEmpty);
      final result = await grant.complete(CancelToken());
      expect(calls.first.data, {
        'clientId': 'kiro-cli', 'loginProvider': provider == 'google' ? 'Google' : 'Github',
      });
      expect(calls.take(3).every((r) => !r.followRedirects &&
          r.uri.host == 'prod.us-east-1.auth.desktop.kiro.dev'), isTrue);
      expect(calls[2].data, {'clientId': 'kiro-cli', 'deviceCode': 'social'});
      expect(calls.last.uri.host, 'q.eu-central-1.amazonaws.com');
      expect(result.bundle['authMethod'], 'imported');
      expect(result.bundle['refresh_token'], 'refresh');
      expect(result.bundle.containsKey('deviceCode'), isFalse);
      expect(result.bundle.containsKey('clientSecret'), isFalse);
    });
  }

  test('Kiro rejects mixed login methods and unrelated verification sites', () async {
    await expectLater(AmazonQDeviceGrant.begin(dio, 'us-east-1', socialProvider: 'google',
        startUrl: 'https://org.awsapps.com/start'), throwsFormatException);
    expect(calls, isEmpty);
    login = 'https://kiro.dev.example.org/device';
    await expectLater(AmazonQDeviceGrant.begin(dio, 'us-east-1', socialProvider: 'github'),
        throwsFormatException);
    expect(calls, hasLength(1));
  });

  test('rejects a custom IdC origin before registration', () async {
    await expectLater(AmazonQDeviceGrant.begin(dio, 'us-east-1',
      startUrl: 'https://org.awsapps.com.example.org/start'), throwsFormatException);
    expect(calls, isEmpty);
  });

  test('IdC uses the organization region independently of runtime', () async {
    login = 'https://device.sso.us-west-2.amazonaws.com/';
    const start = 'https://org.awsapps.com/start';
    final grant = await AmazonQDeviceGrant.begin(dio, 'eu-central-1',
      startUrl: start, oidcRegion: 'us-west-2');
    final result = await grant.complete(CancelToken());
    expect(calls.take(3).every((r) => r.uri.host == 'oidc.us-west-2.amazonaws.com'), isTrue);
    expect(calls[1].data['startUrl'], start);
    expect(result.bundle['authMethod'], 'idc');
    expect(result.bundle['oidcRegion'], 'us-west-2');
    expect(calls.last.uri.host, 'q.eu-central-1.amazonaws.com');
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

  test('Builder ID can discover models without a named profile', () async {
    hasProfiles = false;
    final grant = await AmazonQDeviceGrant.begin(dio, 'us-east-1');
    final result = await grant.complete(CancelToken());
    expect(result.bundle.containsKey('profileArn'), isFalse);
    expect(calls.last.uri.queryParameters.containsKey('profileArn'), isFalse);
    expect(result.models.single.upstreamModelId, 'allowed');
  });

  test('keeps OIDC independent of the Q profile region', () async {
    final grant = await AmazonQDeviceGrant.begin(dio, 'eu-central-1');
    expect(grant.userCode, 'ABCD');
    final result = await grant.complete(CancelToken());
    expect(calls.take(3).every((r) => r.uri.host == 'oidc.us-east-1.amazonaws.com'), isTrue);
    expect(calls[3].headers['x-amz-target'], 'AmazonCodeWhispererService.ListAvailableProfiles');
    expect(calls[3].followRedirects, isFalse);
    expect(result.bundle['profileArn'], endsWith('/EU'));
    expect(calls.last.uri.queryParameters['profileArn'], result.bundle['profileArn']);
    expect(calls.last.uri.host, 'q.eu-central-1.amazonaws.com');
    expect(calls.last.headers['Authorization'], 'Bearer access');
    expect(result.models.single.upstreamModelId, 'allowed');
    expect(result.bundle['refresh_token'], 'refresh');
    expect(result.bundle['oidcRegion'], 'us-east-1');
    expect(result.bundle.containsKey('deviceCode'), isFalse);
  });
}
