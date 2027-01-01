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
        final namesLayer = find.byKey(const ValueKey('sidebar-names-layer'));
        final namesSlide = t.widget<SlideTransition>(
          find.descendant(
            of: namesLayer,
            matching: find.byType(SlideTransition),
          ),
        );
        expect(namesSlide.position.value.dx, greaterThan(-1));
        expect(namesSlide.position.value.dx, lessThan(0));
        final topicsLayer = find.byKey(const ValueKey('sidebar-topics-layer'));
        final topicsSlide = t.widget<SlideTransition>(
          find.descendant(
            of: topicsLayer,
            matching: find.byType(SlideTransition),
          ),
        );
        expect(topicsSlide.position.value.dx, greaterThan(0));
        expect(topicsSlide.position.value.dx, lessThan(.18));
        final topicsFade = t.widget<FadeTransition>(
          find.descendant(
            of: topicsLayer,
            matching: find.byType(FadeTransition),
          ),
        );
        expect(topicsFade.opacity.value, greaterThan(.75));
        expect(topicsFade.opacity.value, lessThan(1));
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
    void expectWritingFilter(Finder namesList) {
      final assistantSearch = find.byKey(const ValueKey(true));
      expect(assistantSearch, findsOneWidget);
      expect(t.widget<TextField>(assistantSearch).controller!.text, 'Writing');
      final assistantRows = find.descendant(
        of: namesList,
        matching: find.byType(ListTile),
      );
      expect(assistantRows, findsOneWidget);
      expect(
        find.descendant(of: assistantRows, matching: find.text('Writing')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: namesList, matching: find.text('Research')),
        findsNothing,
      );
      expect(find.text('Old notes'), findsNothing);
    }

    expectWritingFilter(names);

    // The header back action returns to topics and preserves the assistant
    // query so reopening names restores both the field and filtered results.
    await t.tap(find.byIcon(Icons.arrow_back_rounded));
    await t.pumpAndSettle();
    expect(find.text('Old notes'), findsOneWidget);
    await t.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await t.pumpAndSettle();
    final reopenedNames = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    expectWritingFilter(reopenedNames);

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

  testWidgets(
      'resizing names drawer back compact reinstalls one-step dismissal',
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
    expect(names, findsOneWidget);
    final namesLayer = find.byKey(const ValueKey('sidebar-names-layer'));
    final namesSlide = t.widget<SlideTransition>(
      find.descendant(
        of: namesLayer,
        matching: find.byType(SlideTransition),
      ),
    );
    expect(namesSlide.position.value, Offset.zero);
    final namesRect = t.getRect(names);
    final layerRect = t.getRect(namesLayer);
    expect(namesRect.left, greaterThanOrEqualTo(layerRect.left));
    expect(namesRect.right, lessThanOrEqualTo(layerRect.right));
    expect(
      find.byKey(const PageStorageKey<String>('chat-sidebar-topics')),
      findsNothing,
    );
    expect(find.text('Writing'), findsWidgets);
    expect(find.text('Old notes'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
