import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/claude_login_page.dart';

void main() {
  const org = '00000000-0000-4000-8000-000000000001';
  const fields = {'sessionKey': 'mock', 'lastActiveOrg': org};
  test('only a complete Claude login can populate the draft', () {
    expect(claudeLoginCookie(fields), 'sessionKey=mock; lastActiveOrg=$org');
    expect(claudeLoginCookie(null), isNull);
    expect(claudeLoginCookie({'sessionKey': 'mock'}), isNull);
    expect(claudeLoginCookie({...fields, 'extra': 'x'}), isNull);
    expect(claudeLoginCookie({...fields, 'sessionKey': 'mock; other=value'}), isNull);
    expect(claudeLoginCookie({...fields, 'lastActiveOrg': 'unknown'}), isNull);
  });

  for (final cancel in [true, false]) {
    testWidgets('import requires a live login page (cancel=$cancel)', (tester) async {
      const channel = MethodChannel('stroom/claude-login/42');
      final messenger = tester.binding.defaultBinaryMessenger;
      final reply = Completer<Map<String, String>>();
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
            MaterialPageRoute<void>(builder: (_) => ClaudeLoginPage(
              onImport: imports.add,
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
      expect(calls, isEmpty);
      await tester.tap(find.byIcon(Icons.login));
      await tester.pump();
      expect(calls, ['import']);
      if (cancel) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      reply.complete(fields);
      await tester.pumpAndSettle();
      expect(imports, [if (!cancel) 'sessionKey=mock; lastActiveOrg=$org']);
    });
  }
}
