import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/site_login_page.dart';

void main() {
  testWidgets('Android login requires profile and cookie info support', (tester) async {
    const channel = MethodChannel('stroom/site-login');
    final messenger = tester.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final supported in [true, false]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'supported');
        return supported;
      });
      expect(await supportsAndroidSiteLogin(), supported);
    }
    messenger.setMockMethodCallHandler(channel, null);
    expect(await supportsAndroidSiteLogin(), isFalse);
  });

  const org = '00000000-0000-4000-8000-000000000001';
  const fields = {'sessionKey': 'mock', 'lastActiveOrg': org};
  test('only a complete Claude login can populate the draft', () {
    expect(siteLoginCookie('claude.ai', fields), 'sessionKey=mock; lastActiveOrg=$org');
    expect(siteLoginCookie('claude.ai', null), isNull);
    expect(siteLoginCookie('claude.ai', {'sessionKey': 'mock'}), isNull);
    expect(siteLoginCookie('claude.ai', {...fields, 'extra': 'x'}), isNull);
    expect(siteLoginCookie('claude.ai', {...fields, 'sessionKey': 'mock; other=value'}), isNull);
    expect(siteLoginCookie('claude.ai', {...fields, 'lastActiveOrg': 'unknown'}), isNull);
  });

  test('private sign-in accepts only the selected site format', () {
    for (final entry in const {
      'conol.ai': '__Secure-better-auth.session_token',
      'grok.com': 'sso', 'arena.ai': 'arena-auth-prod-v1', 'www.poe.com': 'p-b',
      'www.perplexity.ai': '__Secure-next-auth.session-token', 'zenmux.ai': 'ctoken',
    }.entries) {
      final input = {entry.value: 'mock'};
      expect(siteLoginCookie(entry.key, input), '${entry.value}=mock');
      expect(siteLoginCookie('claude.ai', input), isNull);
      expect(siteLoginCookie(entry.key, fields), isNull);
      expect(siteLoginCookie(entry.key, {...input, 'unexpected': 'value'}), isNull);
    }
    const yuanbao = {'hy_token': 'mock', 'hy_user': 'user'};
    expect(siteLoginCookie('yuanbao.tencent.com', yuanbao),
        'hy_source=web; hy_user=user; hy_token=mock');
    expect(siteLoginCookie('yuanbao.tencent.com', {'hy_token': 'mock'}), isNull);
    for (final name in ['next-auth.session-token', '__Secure-next-auth.session-token']) {
      final session = siteLoginCookie('app.blackbox.ai', {name: 'mock'});
      expect(session, '$name=mock');
      expect(blackboxLoginDraft(session!, 'value'), '$name=mock; validated=value');
      expect(blackboxLoginDraft(session, ''), isNull);
      expect(blackboxLoginDraft(session, 'a; extra=b'), isNull);
    }
    expect(siteLoginCookie('app.blackbox.ai', {
      'next-auth.session-token': 'a', '__Secure-next-auth.session-token': 'b',
    }), isNull);
    const notrack = {'uid': 'a', 'si_usr_id': 'b', 'si_ses_id': 'c'};
    expect(siteLoginCookie('notrack.ai', notrack), 'uid=a; si_usr_id=b; si_ses_id=c');
    expect(siteLoginCookie('notrack.ai', {...notrack, 'other': 'x'}), isNull);
    expect(siteLoginCookie('notrack.ai', yuanbao), isNull);
    const key = '__Secure-next-auth.session-token';
    expect(siteLoginCookie('www.perplexity.ai', {'$key.0': 'a', '$key.2': 'b'}), isNull);
    expect(siteLoginCookie('www.perplexity.ai', {'$key.0': 'a', '$key.1': 'b'}), isNotNull);
  });

  for (final (cancel, reconnect) in [(true, true), (false, true), (true, false), (false, false)]) {
    testWidgets('import requires a live login page (cancel=$cancel, reconnect=$reconnect)', (tester) async {
      const channel = MethodChannel('stroom/site-login/claude.ai/42');
      final messenger = tester.binding.defaultBinaryMessenger;
      final reply = Completer<Map<String, Object>>();
      final deadlines = {'sessionKey': DateTime.now().millisecondsSinceEpoch + 60000};
      final calls = <String>[];
      final imports = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'observe') return {'host': 'claude.ai', 'ready': true};
        calls.add(call.method);
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      late ValueChanged<int> created;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
          TextButton(onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => SiteLoginPage(host: 'claude.ai',
              reconnectName: reconnect ? 'Work account' : null,
              onImport: (cookie, expiry) {
                expect(expiry, deadlines);
                imports.add(cookie);
              },
              testView: (ready) {
                created = ready;
                return const SizedBox();
              },
            )),
          ), child: const Text('Open')))));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      created(42);
      await tester.pump();
      expect(find.textContaining('Work account'), reconnect ? findsOneWidget : findsNothing);
      expect(calls, isEmpty);
      await tester.tap(find.byIcon(Icons.login));
      await tester.pump();
      expect(calls, ['import']);
      if (cancel) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      reply.complete({'fields': fields, 'deadlines': deadlines});
      await tester.pumpAndSettle();
      expect(imports, [if (!cancel) 'sessionKey=mock; lastActiveOrg=$org']);
    });
  }
}
