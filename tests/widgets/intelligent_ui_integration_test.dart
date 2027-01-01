import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/render/chat_markdown.dart';
import 'package:stroom/pages/chat/render/intelligent_ui_scope.dart';
import 'package:stroom/pages/chat/render/intelligent_ui_fences.dart';
import 'package:stroom/widgets/intelligent_ui/intelligent_ui_block.dart';

const program =
    r'''root = Col([Title("Interactive demo"), Slider($count, 1, 10, 1, "People")], 3)
$count = 4''';
const block = '```openui\n$program\n```';

void main() {
  test('OpenUI fences must be literal, top-level answer blocks', () {
    for (final source in [
      '> ```openui\n> root = Col([])\n> ```',
      '    ```openui\n    root = Col([])\n    ```',
      '````markdown\n$block\n````',
      '~~~dart\n$block\n~~~',
      '```openui\n$program',
      'inline ```openui\n$program\n```',
    ]) {
      expect(
        intelligentUiFences(source, streaming: false),
        isEmpty,
        reason: source,
      );
    }
    expect(
      intelligentUiFences('$block\n$block', streaming: false),
      hasLength(2),
    );
    expect(
      intelligentUiFences('```openui\n$program', streaming: true).single.closed,
      isFalse,
    );
  });

  testWidgets('OpenUI adds one gap only between visible blocks', (
    tester,
  ) async {
    Future<void> show(String text, {bool streaming = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: IntelligentUiScope(
                scopeId: 'gap',
                enabled: true,
                onSubmit: (_) {},
                child: ChatMarkdown(data: text, streaming: streaming),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    final cards = find.byType(IntelligentUiBlock);
    final markdown = find.byType(ChatMarkdown);
    await show('Before\n\n$block\n\n### After');
    final card = tester.getRect(cards);
    expect(card.top - tester.getRect(markdown.at(1)).bottom, 16);
    expect(tester.getRect(markdown.last).top - card.bottom, 16);

    await show('$block\n\n$block');
    final first = tester.getRect(cards.first);
    final last = tester.getRect(cards.last);
    expect(last.top - first.bottom, 16);
    expect(tester.getRect(markdown).top, first.top);
    expect(tester.getRect(markdown).bottom, last.bottom);

    await show(block);
    expect(tester.getRect(markdown), tester.getRect(cards));
    await show('Before\n\n```openui\n$program', streaming: true);
    expect(
      tester.getRect(cards).top - tester.getRect(markdown.last).bottom,
      16,
    );
  });

  testWidgets(
    'only activated answers get interactive islands, stable across appended prose',
    (tester) async {
      Widget build(bool active, String text) {
        final body = ChatMarkdown(data: text);
        return MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: active
                  ? IntelligentUiScope(
                      scopeId: 'topic:answer:0',
                      enabled: true,
                      onSubmit: (_) {},
                      child: body,
                    )
                  : body,
            ),
          ),
        );
      }

      await tester.pumpWidget(build(false, block));
      expect(find.byType(IntelligentUiBlock), findsNothing);
      await tester.pumpWidget(build(true, 'Before\n\n$block'));
      await tester.pump();
      final item = find.byType(IntelligentUiBlock);
      expect(item, findsOneWidget);
      final state = tester.state(item);
      await tester.pumpWidget(build(true, 'Before\n\n$block\n\nAfter'));
      expect(tester.state(item), same(state));
      expect(tester.takeException(), isNull);
    },
  );
}
