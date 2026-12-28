import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/services/site_refresh.dart';
import 'package:stroom/services/website_cookie_turn.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('stroom/site-window');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const origin = 'https://claude.ai';
  final now = DateTime.now().millisecondsSinceEpoch;
  final previous = {'sessionKey': now + 60000};
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('only send fields for the target site', () {
    expect(refreshFields('claude.ai', 'sessionKey=mock; sessionKey=duplicate'), isNull);
    expect(refreshFields('claude.ai', 'p-b=mock'), isNull);
    expect(refreshFields('google.com', '__Secure-1PSID=mock'), isNull);
    expect(refreshFields('gemini.google.com', '__Secure-1PSIDTS=mock'), isNull);
    expect(refreshFields('gemini.google.com', '__Secure-1PSID=mock'), {'__Secure-1PSID': 'mock'});
  });

  test('missing plugin leaves the HTTP fallback available', () async {
    final turn = WebsiteCookieTurn(origin, 'sessionKey=mock');
    expect(await refreshInSiteWindow(turn, turn.initial, previous), isFalse);
    expect(turn.touched, isFalse);
  });

  test('temporary or shorter results cannot displace a persistent login', () {
    for (final expiry in [null, now - 1000, now + 30000, now + 60000]) {
      final turn = WebsiteCookieTurn(origin, 'sessionKey=mock');
      expect(applyBrowserRefresh(turn, {'sessionKey': 'mock'}, {
        'fields': {'sessionKey': 'other'},
        'deadlines': {if (expiry != null) 'sessionKey': expiry},
      }, previous), isFalse);
      expect(turn.touched, isFalse);
    }
  });

  test('two private refreshes return only their own session', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'refresh');
      final args = call.arguments as Map;
      expect(args['host'], 'claude.ai');
      final value = (args['fields'] as Map)['sessionKey'];
      return {
        'fields': {'sessionKey': '$value-new'},
        'deadlines': {'sessionKey': now + 3600000},
      };
    });
    for (final value in ['first', 'second']) {
      final turn = WebsiteCookieTurn(origin, 'sessionKey=$value');
      expect(await refreshInSiteWindow(turn, turn.initial, previous), isTrue);
      expect(turn.current, 'sessionKey=$value-new');
      expect(turn.deadlines['sessionKey'], greaterThan(previous['sessionKey']!));
    }
  });
}
