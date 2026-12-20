import 'dart:io';
import 'package:stroom/services/foreground_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/pages/visible_chat_page.dart';
import 'package:stroom/services/visible_chat.dart';

void main() {
  test('profile cleanup preserves sibling accounts, sites and links', () async {
    final root = await Directory.systemTemp.createTemp('stroom-profile-test-');
    addTearDown(() => root.delete(recursive: true));
    final target = Directory(foregroundProfilePath(root.path, 'maxai', '../one'));
    final other = Directory(foregroundProfilePath(root.path, 'maxai', 'two'));
    final site = Directory(foregroundProfilePath(root.path, 'tinycms-web', '../one'));
    for (final folder in [target, other, site]) {
      await folder.create(recursive: true);
      await File.fromUri(folder.uri.resolve('marker')).writeAsString('mock');
    }
    await deleteProfileDirectory(root.path, 'maxai', '../one');
    await deleteProfileDirectory(root.path, 'maxai', '../one');
    expect(await target.exists(), isFalse);
    if (!Platform.isWindows) {
      await Link(target.path).create(other.path);
      await deleteProfileDirectory(root.path, 'maxai', '../one');
      expect(await Link(target.path).exists(), isTrue);
    }
    for (final folder in [other, site]) {
      expect(await File.fromUri(folder.uri.resolve('marker')).readAsString(), 'mock');
    }
  });
  test('Windows profile keys separate accounts and sites', () {
    final key = foregroundProfileKey('maxai', '../account');
    expect(key, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(key, foregroundProfileKey('maxai', '../account'));
    expect(key, isNot(foregroundProfileKey('maxai', 'account')));
    expect(key, isNot(foregroundProfileKey('tinycms-web', '../account')));
  });

  testWidgets('Windows environment failure keeps shared browser closed', (tester) async {
    await tester.pumpWidget(MaterialApp(home: VisibleChatPage(
      accountId: 'work', accountName: 'Work',
      turn: VisibleTurn('question', 'id', site: 'maxai'),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open the account browser'), findsOneWidget);
    expect(find.text('Fill draft'), findsNothing);
    await tester.tap(find.byTooltip('Use external browser'));
    await tester.pumpAndSettle();
    expect(find.text('Open website'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  for (final dark in [false, true]) {
    for (final fallback in [false, true])
      testWidgets(
        'manual handoff fallback=$fallback dark=$dark',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(360, 740));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final key = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: key,
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  viewInsets: const EdgeInsets.only(bottom: 310),
                  textScaler: const TextScaler.linear(1.5),
                ),
                child: child!,
              ),
              home: const Scaffold(),
            ),
          );
          final reply = key.currentState!.push(
            MaterialPageRoute<String>(
              builder: (_) => VisibleChatPage(accountId: 'local', accountName: 'Work',
                turn: VisibleTurn('question', 'id', site: 'deepseek-browser'),
                evaluate: fallback ? (_) async => false : null,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.textContaining('Stroom account: Work'), findsOneWidget);
          if (fallback) {
            for (final label in [if (dark) 'Fill draft']) {
              await tester.ensureVisible(find.text(label));
              await tester.pumpAndSettle();
              await tester.tap(find.text(label));
              await tester.pumpAndSettle();
            }
          }
          if (fallback) {
            await tester.tap(find.byTooltip('Use external browser'));
            await tester.pumpAndSettle();
          }
          expect(find.byType(SelectableText), findsOneWidget);
          expect(find.text('Open website'), findsOneWidget);
          await tester.drag(find.byType(ListView), const Offset(0, -260));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'answer');
          await tester.pumpAndSettle();
          await tester.drag(find.byType(ListView), const Offset(0, -400));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Import answer'));
          await tester.pumpAndSettle();
          expect(find.byType(VisibleChatPage), findsNothing);
          expect(await reply, 'answer');
        },
        variant: TargetPlatformVariant.only(
          fallback ? TargetPlatform.android : TargetPlatform.linux,
        ),
      );
  }
  for (final accepted in [true, false]) {
    testWidgets('confirm foreground draft accepted=$accepted', (tester) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const Scaffold()));
      final turn = VisibleTurn('question', 'turn', site: 'deepseek-browser');
      final calls = <String>[];
      final result = key.currentState!.push<String>(MaterialPageRoute(
        builder: (_) => VisibleChatPage(accountId: 'local', accountName: 'Work',turn: turn, evaluate: (script) async {
          calls.add(script);
          if (script == turn.fill) return true;
          if (script == turn.sendDraft) return accepted;
          return 'answer';
        }),
      ));
      await tester.pumpAndSettle();
      for (final label in ['Fill draft', 'Confirm and send']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(find.text('Confirm and send'), findsNothing);
      if (accepted) {
        await tester.pump(const Duration(seconds: 1));
      } else {
        await tester.tap(find.text('Import answer'));
      }
      await tester.pumpAndSettle();
      expect(calls, [turn.fill, turn.sendDraft, turn.answerScript(allowSelection: !accepted)]);
      expect(await result, 'answer');
    });
  }
  for (final site in visibleSites.keys)
    for (final dark in [true, false]) {
      testWidgets('$site foreground import dark=$dark', (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final manual = VisibleTurn.manualSites.containsKey(site);
        var count = 0;
        final key = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: key,
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                viewInsets: const EdgeInsets.only(bottom: 310),
                textScaler: const TextScaler.linear(1.5),
              ),
              child: child!,
            ),
            home: const Scaffold(),
          ),
        );
        Future<String?> open() => key.currentState!.push(
          MaterialPageRoute<String>(
            builder: (_) => VisibleChatPage(accountId: 'local', accountName: 'Work',
              turn: VisibleTurn('question', 'id', site: site),
              evaluate: (source) async {
                if (count++ == 0) {
                  expect(source, contains('question'));
                  if (site == 'chatgpt-web-codex')
                    expect(source, contains('aria-valuenow'));
                  return true;
                }
                if (manual) {
                  expect(source, contains(VisibleTurn.manualSites[site]!));
                  return count == 2 ? null : 'answer';
                }
                expect(
                  source,
                  contains(
                    site == 'doubao-web'
                        ? 'https://www.doubao.com'
                        : site == 'zai-web'
                        ? 'https://chat.z.ai'
                        : 'https://chatgpt.com',
                  ),
                );
                return count == 2 ? null : ['id', 'question', 'answer'];
              },
            ),
          ),
        );
        final result = open();
        await tester.pumpAndSettle();
        expect(
          find.byTooltip('Use external browser'),
          site == 'chatgpt-web-codex' ? findsNothing : findsOneWidget,
        );
        for (final label in [
          manual ? 'Fill draft' : 'Confirm and send',
          if (manual || !dark) 'Import answer',
          if (manual || !dark) 'Import answer',
        ]) {
          await tester.ensureVisible(find.text(label));
          await tester.pump();
          await tester.tap(find.text(label));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 80));
          expect(find.byTooltip('Use external browser'), findsNothing);
          if (count == 2 &&
              find.byType(VisibleChatPage).evaluate().isNotEmpty &&
              find.text('Paste answer').evaluate().isNotEmpty &&
              manual &&
              dark &&
              find.text('pasted').evaluate().isEmpty) {
            expect(find.textContaining('mismatch'), findsOneWidget);
            await tester.enterText(find.byType(TextField), 'pasted');
            await tester.pumpAndSettle();
          }
        }
        if (dark && !manual) {
          await tester.pump(const Duration(seconds: 1));
          await tester.pump(const Duration(seconds: 1));
          await tester.pumpAndSettle();
        }
        await tester.pumpAndSettle();
        expect(count, manual && dark ? 2 : 3);
        expect(find.byType(VisibleChatPage), findsNothing);
        expect(await result, manual && dark ? 'pasted' : 'answer');
        final dismissed = open();
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(await dismissed, isNull);
      });
    }
}
