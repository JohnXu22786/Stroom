import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_shell_test.dart' show shell;

void main() {
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final back in [true, false]) {
    testWidgets(
      'edge drag and names animation dismiss one layer at a time by ${back ? 'Back' : 'scrim'}',
      (t) async {
        await t.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => t.binding.setSurfaceSize(null));
        await t.pumpWidget(
          shell(brightness: back ? Brightness.dark : Brightness.light),
        );
        await t.pumpAndSettle();
        await t.dragFrom(const Offset(1, 400), const Offset(320, 0));
        await t.pumpAndSettle();
        expect(find.text('Old notes'), findsOneWidget);
        await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
        await t.pump();
        await t.pump(const Duration(milliseconds: 65));
        expect(find.text('Writing'), findsWidgets);
        expect(find.text('Old notes'), findsWidgets);
        final names = find.byKey(
          const PageStorageKey<String>('chat-sidebar-assistant-names'),
        );
        final fade = find.ancestor(
          of: names,
          matching: find.byType(FadeTransition),
        );
        final opacity = t.widget<FadeTransition>(fade.first).opacity.value;
        expect(opacity, greaterThan(0));
        expect(opacity, lessThan(1));
        await t.pumpAndSettle();
        expect(find.text('Old notes'), findsNothing);

        Future<void> dismiss() async {
          if (back) {
            // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
            await t.binding.handlePopRoute();
          } else {
            await t.tapAt(const Offset(350, 300));
          }
          await t.pumpAndSettle();
        }

        await dismiss();
        expect(find.text('Old notes'), findsOneWidget);
        await dismiss();
        expect(find.byType(Drawer), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('assistant search stays visible and does not filter topics', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(shell());
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.search_rounded));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey(true)), 'Writing');
    await t.pumpAndSettle();
    final names = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    expect(
      find.descendant(of: names, matching: find.text('Research')),
      findsNothing,
    );
    expect(find.text('Writing'), findsWidgets);

    // X returns to topics; reopening names must restore the assistant field
    // and its filter instead of applying it invisibly.
    await t.tap(find.byTooltip('Close').last);
    await t.pumpAndSettle();
    expect(find.text('Old notes'), findsOneWidget);
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey(true)), findsOneWidget);
    final reopenedNames = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    expect(
      find.descendant(of: reopenedNames, matching: find.text('Research')),
      findsNothing,
    );
    expect(find.text('Writing'), findsWidgets);

    await t.tapAt(const Offset(375, 300));
    await t.pumpAndSettle();
    expect(find.text('Old notes'), findsOneWidget);
  });

  testWidgets('rotating while names are open cleans up history', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(shell());
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();
    await t.binding.setSurfaceSize(const Size(900, 500));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('resizing names drawer back compact reinstalls one-step dismissal',
      (t) async {
    await t.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(shell());
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();

    await t.binding.setSurfaceSize(const Size(900, 500));
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    await t.binding.setSurfaceSize(const Size(390, 800));
    await t.pumpAndSettle();

    if (find.byType(Drawer).evaluate().isEmpty) {
      await t.tap(find.byIcon(Icons.menu));
      await t.pumpAndSettle();
    }
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Old notes'), findsOneWidget);
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();
    expect(find.text('Writing'), findsWidgets);

    // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Old notes'), findsOneWidget);
    // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('topic query remains visible without regaining focus', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(shell());
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.search_rounded));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey(false)), 'Old');
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();
    await t.tapAt(const Offset(375, 300));
    await t.pumpAndSettle();
    expect(find.text('Old notes'), findsOneWidget);
    final topicField = find.byKey(const ValueKey(false));
    expect(topicField, findsOneWidget);
    expect(find.text('Old'), findsOneWidget);
    expect(
      t
          .widget<EditableText>(
            find.descendant(
              of: topicField,
              matching: find.byType(EditableText),
            ),
          )
          .focusNode
          .hasFocus,
      isFalse,
    );
  });

  testWidgets('names switch immediately with reduced motion', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(shell(disableAnimations: true));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.menu));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pump();
    final names = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    final switcherFinder = find
        .ancestor(of: names, matching: find.byType(AnimatedSwitcher))
        .first;
    final switcher = t.widget<AnimatedSwitcher>(switcherFinder);
    expect(switcher.duration, Duration.zero);
    expect(find.text('Writing'), findsWidgets);
    expect(find.text('Old notes'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
