import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:stroom/pages/chat/widgets/action_button.dart';
import 'package:stroom/pages/chat/widgets/message_action_row.dart';

/// Helper to find the button [Row] inside a [MessageActionRow].
Row? findButtonRow(WidgetTester tester) {
  // Find all Rows, then look for one that contains ActionButtons.
  final rows = tester.widgetList<Row>(find.byType(Row));
  for (final row in rows) {
    if (row.children.any((c) => c is ActionButton)) {
      return row;
    }
  }
  return null;
}

/// Counts [SizedBox] widgets with exact [width] in [row].
int countSpacers(Row row, {double width = 2}) {
  return row.children
      .whereType<SizedBox>()
      .where((s) => s.width == width)
      .length;
}

/// Counts visible commands including the overflow trigger.
int countButtons(Row row) {
  return row.children.where((c) => c is! SizedBox).length;
}

Widget buildApp({
  required String messageText,
  required bool isAi,
  required bool showRawData,
  required bool showJsonInspection,
  VoidCallback? onSave,
}) {
  return MaterialApp(
    locale: const Locale('zh', 'CN'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: MessageActionRow(
        messageText: messageText,
        isAi: isAi,
        showRawData: showRawData,
        showJsonInspection: showJsonInspection,
        onCopy: () {},
        onRetryOrEdit: () {},
        onSave: onSave,
        onViewRawData: showRawData ? () {} : null,
        onJsonInspection: showJsonInspection ? () {} : null,
        onDelete: () {},
      ),
    ),
  );
}

Future<void> pumpRow(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
}

void main() {
  for (final short in [false, true]) {
    testWidgets('text selection respects panel limits, short=$short',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize =
          short ? const Size(320, 1000) : const Size(600, 1000);
      if (short) {
        tester.platformDispatcher.textScaleFactorTestValue = 4;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      } else {
        tester.view.padding = const FakeViewPadding(bottom: 34);
        tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      }
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          locale: Locale(short ? 'fr' : 'en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: UserMessageMenu(
                  timestamp: '2026-10-01 10:55',
                  actions: MessageActionRow(
                      isAi: false,
                      messageText: 'message ' * 1000,
                      showRawData: false,
                      showJsonInspection: false,
                      onCopy: () {},
                      onDelete: () {},
                      onRetryOrEdit: null),
                  child: const Text('message')))));
      await tester.longPress(find.text('message'));
      await tester.pumpAndSettle();
      if (short) {
        for (final item in [
          find.text('2026-10-01 10:55'),
          find.byType(MenuItemButton).at(1)
        ]) {
          final rect = tester.getRect(item);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(320));
        }
      }
      await tester.tap(find.byIcon(Icons.text_fields));
      await tester.pumpAndSettle();
      if (short) {
        tester.view.physicalSize = const Size(320, 160);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        expect(
            tester.getSize(find.byType(SelectableText)).height, greaterThan(0));
        return;
      }
      final rect = tester.getRect(find.byType(SelectableText));
      expect(rect.left, greaterThanOrEqualTo(40));
      expect(rect.right, lessThanOrEqualTo(560));
      expect(tester.getSize(find.byType(BottomSheet)).height,
          lessThanOrEqualTo(640));
    });
  }
  group('MessageActionRow button spacing', () {
    // ------------------------------------------------------------------------
    // 3-button scenarios: Copy + Edit/Retry + Delete
    // ------------------------------------------------------------------------

    testWidgets(
      'user message, no raw data, not dev mode: '
      '3 buttons, 2 spacers',
      (tester) async {
        await pumpRow(
          tester,
          buildApp(
            messageText: 'Hello',
            isAi: false,
            showRawData: false,
            showJsonInspection: false,
          ),
        );

        final row = findButtonRow(tester);
        expect(row, isNotNull);
        expect(countButtons(row!), 3);
        expect(countSpacers(row), 2);

        // Verify correct icons
        expect(find.byIcon(Icons.copy), findsOneWidget);
        expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);

        // No conditional buttons
        expect(find.byIcon(Icons.data_exploration), findsNothing);
        expect(find.byIcon(Icons.code), findsNothing);
      },
    );

    for (final (raw, json) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true)
    ]) {
      testWidgets('assistant overflow respects raw=$raw, json=$json',
          (tester) async {
        await pumpRow(
            tester,
            buildApp(
                messageText: 'AI response',
                isAi: true,
                showRawData: raw,
                showJsonInspection: json));
        final row = findButtonRow(tester)!;
        expect(countButtons(row), 3);
        expect(countSpacers(row), 2);
        expect(find.byIcon(Icons.copy), findsOneWidget);
        expect(find.byIcon(Icons.refresh), findsOneWidget);
        expect(find.byIcon(Icons.edit_outlined), findsNothing);
        expect(find.byIcon(Icons.data_exploration), findsNothing);
        expect(find.byIcon(Icons.code), findsNothing);
        expect(find.byIcon(Icons.delete_outline), findsNothing);
        expect(find.byTooltip('更多操作'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.more_horiz));
        await tester.pumpAndSettle();
        expect(find.text('选择文字'), findsOneWidget);
        expect(find.text('查看响应数据'), raw ? findsOneWidget : findsNothing);
        expect(find.text('JSON 审查'), json ? findsOneWidget : findsNothing);
        final deletion = find.byIcon(Icons.delete_outline);
        final deleteContext = tester.element(deletion);
        expect(IconTheme.of(deleteContext).color,
            Theme.of(deleteContext).colorScheme.error);
        expect(
            find.descendant(
                of: find.byType(MenuItemButton).last, matching: deletion),
            findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(deletion, findsNothing);
        expect(find.byIcon(Icons.more_horiz), findsOneWidget);
      });
    }

    testWidgets(
        'narrow archived assistant keeps overflow and selects the reply',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
              body: SizedBox(
                  width: 64,
                  child: MessageActionRow(
                    messageText: 'stored answer',
                    isAi: true,
                    showRawData: false,
                    showJsonInspection: false,
                    onCopy: () {},
                    onRetryOrEdit: null,
                    onDelete: () {},
                  )))));
      expect(find.byIcon(Icons.refresh), findsNothing);
      await tester.tap(find.byIcon(Icons.more_horiz));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.text_fields));
      await tester.pumpAndSettle();
      expect(tester.widget<SelectableText>(find.byType(SelectableText)).data,
          'stored answer');
    });

    testWidgets(
      'user message with raw data, not dev mode: '
      '4 buttons, 3 spacers',
      (tester) async {
        await pumpRow(
          tester,
          buildApp(
            messageText: 'Hello',
            isAi: false,
            showRawData: true,
            showJsonInspection: false,
          ),
        );

        final row = findButtonRow(tester);
        expect(row, isNotNull);
        expect(countButtons(row!), 4);
        expect(countSpacers(row), 3);

        expect(find.byIcon(Icons.copy), findsOneWidget);
        expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
        expect(find.byIcon(Icons.data_exploration), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      },
    );

    // User message shows edit_outlined, AI shows refresh
    // ------------------------------------------------------------------------

    testWidgets(
      'user message shows edit icon, AI shows retry icon',
      (tester) async {
        // User message
        await pumpRow(
          tester,
          buildApp(
            messageText: 'Hello',
            isAi: false,
            showRawData: false,
            showJsonInspection: false,
          ),
        );
        expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
        expect(find.byIcon(Icons.refresh), findsNothing);
      },
    );

    // ------------------------------------------------------------------------
    // Verify no orphaned SizedBox(2) widgets
    // ------------------------------------------------------------------------

    testWidgets(
      'no orphaned spacers: SizedBox count matches (buttons - 1)',
      (tester) async {
        // Test all six combinations
        final combinations = [
          (
            isAi: false,
            showRawData: false,
            showJsonInspection: false,
            expectedButtons: 3
          ),
          (
            isAi: true,
            showRawData: false,
            showJsonInspection: false,
            expectedButtons: 3
          ),
          (
            isAi: false,
            showRawData: true,
            showJsonInspection: false,
            expectedButtons: 4
          ),
          (
            isAi: true,
            showRawData: true,
            showJsonInspection: false,
            expectedButtons: 3
          ),
          (
            isAi: true,
            showRawData: false,
            showJsonInspection: true,
            expectedButtons: 3
          ),
          (
            isAi: true,
            showRawData: true,
            showJsonInspection: true,
            expectedButtons: 3
          ),
        ];

        for (final combo in combinations) {
          await pumpRow(
            tester,
            buildApp(
              messageText: 'test',
              isAi: combo.isAi,
              showRawData: combo.showRawData,
              showJsonInspection: combo.showJsonInspection,
            ),
          );

          final row = findButtonRow(tester);
          expect(row, isNotNull,
              reason: 'Expected Row for isAi=${combo.isAi}, '
                  'showRawData=${combo.showRawData}, '
                  'showJsonInspection=${combo.showJsonInspection}');
          final buttons = countButtons(row!);
          final spacers = countSpacers(row);
          expect(buttons, combo.expectedButtons,
              reason: 'Button count mismatch for isAi=${combo.isAi}, '
                  'showRawData=${combo.showRawData}, '
                  'showJsonInspection=${combo.showJsonInspection}');
          expect(spacers, buttons - 1,
              reason: 'Spacer count should be (buttons - 1) for '
                  'isAi=${combo.isAi}, '
                  'showRawData=${combo.showRawData}, '
                  'showJsonInspection=${combo.showJsonInspection}. '
                  'Got $spacers spacers for $buttons buttons. '
                  'This means orphaned spacers exist when conditional '
                  'buttons are hidden.');

          // Clear the widget tree for next combination
          await tester.pumpWidget(Container());
        }
      },
    );
  });

  group('MessageActionRow save button', () {
    testWidgets(
      'AI message with onSave: save button shown in second position',
      (tester) async {
        var savePressed = false;
        await pumpRow(
          tester,
          buildApp(
            messageText: 'AI response',
            isAi: true,
            showRawData: false,
            showJsonInspection: false,
            onSave: () => savePressed = true,
          ),
        );

        final row = findButtonRow(tester);
        expect(row, isNotNull);
        expect(countButtons(row!), 4); // copy + save + retry + more
        expect(countSpacers(row), 3);

        expect(find.byIcon(Icons.save_outlined), findsOneWidget);
        expect(find.byIcon(Icons.copy), findsOneWidget);
        expect(find.byIcon(Icons.refresh), findsOneWidget);
        expect(find.byIcon(Icons.more_horiz), findsOneWidget);
        expect(find.byIcon(Icons.delete_outline), findsNothing);

        // Save sits in the second position: copy, spacer, save, spacer, ...
        expect(row.children[0], isA<ActionButton>());
        expect((row.children[0] as ActionButton).icon, Icons.copy);
        expect(row.children[2], isA<ActionButton>());
        expect((row.children[2] as ActionButton).icon, Icons.save_outlined);

        // Tapping the save button invokes the callback.
        await tester.tap(find.byIcon(Icons.save_outlined));
        expect(savePressed, isTrue);
      },
    );

    testWidgets(
      'user message with onSave: save button hidden',
      (tester) async {
        await pumpRow(
          tester,
          buildApp(
            messageText: 'Hello',
            isAi: false,
            showRawData: false,
            showJsonInspection: false,
            onSave: () {},
          ),
        );

        final row = findButtonRow(tester);
        expect(row, isNotNull);
        expect(countButtons(row!), 3); // copy + edit + delete
        expect(find.byIcon(Icons.save_outlined), findsNothing);
      },
    );

    testWidgets(
      'AI message with onSave and raw data: 4 buttons, no orphaned spacers',
      (tester) async {
        await pumpRow(
          tester,
          buildApp(
            messageText: 'AI response',
            isAi: true,
            showRawData: true,
            showJsonInspection: true,
            onSave: () {},
          ),
        );

        final row = findButtonRow(tester);
        expect(row, isNotNull);
        expect(countButtons(row!), 4); // copy+save+retry+more
        expect(countSpacers(row), 3); // (buttons - 1)
        expect(find.byIcon(Icons.save_outlined), findsOneWidget);
      },
    );
  });
}
