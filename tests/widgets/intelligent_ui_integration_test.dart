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
