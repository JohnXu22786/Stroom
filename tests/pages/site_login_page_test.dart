import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/site_login_page.dart';

import 'package:stroom/services/blackbox_web.dart';

void main() {
  test('Blackbox accepts a single session and resolves validation per request', () {
    final session = blackboxSession('next-auth.session-token=mock')!;
    expect(session.validation, isEmpty);
    expect(blackboxSession('next-auth.session-token=mock; other=x'), isNull);
    expect(blackboxValidation('saved', configured: ' configured '), 'configured');
    expect(blackboxValidation('saved', configured: ''), 'saved');
    final first = blackboxValidation('', configured: '');
    expect(first, hasLength(36));
    expect(blackboxValidation('', configured: ''), isNot(first));
  });
  test('native draft requires valid deadlines and a matching site', () {
    const host = 'www.poe.com';
    final expiry = DateTime.now().millisecondsSinceEpoch + 60000;
    final dates = {'p-b': expiry};
    final response = {'fields': {'p-b': 'mock'}, 'deadlines': dates};
    expect(parseSiteDraft(host, null), isNull);
    expect(parseSiteDraft('claude.ai', response), isNull);
    final draft = parseSiteDraft(host, response)!;
    expect(draft.cookie, 'p-b=mock');
    dates['p-b'] = 0;
    expect(draft.deadlines['p-b'], expiry);
    expect(parseSiteDraft(host, response), isNull);
    dates['p-b'] = expiry;
    dates['other'] = expiry;
    expect(parseSiteDraft(host, response), isNull);
  });

  test('Gemini accepts only the scoped field pair', () {
    const host = 'gemini.google.com';
    const fields = {'__Secure-1PSID': 'mock'};
    expect(siteLoginCookie(host, fields), '__Secure-1PSID=mock');
    expect(siteLoginCookie(host, {...fields, 'unrelated': 'x'}), isNull);
    expect(siteLoginCookie('accounts.google.com', fields), isNull);
  });

  testWidgets('cancel Gemini scope confirmation before reading the session', (tester) async {
    const channel = MethodChannel('stroom/site-login/gemini.google.com/7');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return {'host': 'gemini.google.com', 'ready': true};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late ValueChanged<int> created;
    await tester.pumpWidget(MaterialApp(home: SiteLoginPage(
      host: 'gemini.google.com',
      onImport: (_, __) => fail('unexpected import'),
      testView: (ready) { created = ready; return const SizedBox(); },
    )));
    created(7);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('gemini.google.com Cookie'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, ['observe']);
  });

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
      'v0.dev': '__vercel_session',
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
      expect(parseSiteDraft('app.blackbox.ai', {
        'fields': {name: 'mock'}, 'deadlines': <String, int>{},
      })?.cookie, '$name=mock');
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
