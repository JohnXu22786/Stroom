import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/llm_oauth_flow.dart';
import 'package:stroom/services/m365_graph_auth.dart';

void main() {
  const tenant = '11111111-1111-4111-8111-111111111111';
  const client = '22222222-2222-4222-8222-222222222222';
  final redirect = Uri.parse('http://127.0.0.1:51234/auth/callback');
  LlmOAuthAuthorizationAttempt start({
    String directory = tenant,
    String app = client,
    Uri? target,
  }) => startGraphChatAuthorization(
    tenantId: directory,
    clientId: app,
    redirectUri: target ?? redirect,
  );
  test('Graph uses scoped native PKCE and consumes a callback once', () {
    final attempt = start();
    final uri = attempt.authorizationUri;
    expect(uri.origin, 'https://login.microsoftonline.com');
    expect(uri.path, '/$tenant/oauth2/v2.0/authorize');
    final query = uri.queryParameters;
    expect(query['client_id'], client);
    expect(query['redirect_uri'], redirect.toString());
    expect(query['response_type'], 'code');
    expect(query['code_challenge_method'], 'S256');
    expect(
      query['code_challenge'],
      isNot(start().authorizationUri.queryParameters['code_challenge']),
    );
    expect(
      query['scope']!.split(' '),
      unorderedEquals(
        [
          'Sites.Read.All',
          'Mail.Read',
          'People.Read.All',
          'OnlineMeetingTranscript.Read.All',
          'Chat.Read',
          'ChannelMessage.Read.All',
          'ExternalItem.Read.All',
        ].map((s) => 'https://graph.microsoft.com/$s'),
      ),
    );
    final callback = redirect.replace(
      queryParameters: {'state': query['state']!, 'code': 'mock'},
    );
    expect(attempt.consumeCallback(callback).code, 'mock');
    expect(
      () => attempt.consumeCallback(callback),
      throwsA(isA<LlmOAuthFlowException>()),
    );
  });
  test('rejects wrong state, remote callbacks and invalid registrations', () {
    final error = throwsA(isA<LlmOAuthFlowException>());
    expect(
      () => start().consumeCallback(
        redirect.replace(query: 'state=wrong&code=mock'),
      ),
      error,
    );
    expect(() => start(target: redirect.replace(host: 'example.com')), error);
    expect(() => start(app: 'bad'), error);
    for (final id in [
      'common',
      'consumers',
      'organizations',
      '../',
      '9188040D-6C67-4C5B-B112-36A304B66DAD',
    ]) {
      expect(() => start(directory: id), error);
    }
  });
}
