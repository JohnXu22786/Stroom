import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';

import 'chat_shell_test.dart' as chat_shell;

Future<void> openAssistantNames(WidgetTester tester) async {
  await tester.pumpWidget(chat_shell.shell(disableAnimations: true));
  await tester.pumpAndSettle();
  if (find.byIcon(CupertinoIcons.sidebar_left).evaluate().isEmpty) {
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
  await tester.pump();
  // Reduced motion must remove the old layer on the very first frame.
  expect(
    find.byKey(const PageStorageKey<String>('chat-sidebar-topics')),
    findsNothing,
  );
  expect(
    find.byKey(const PageStorageKey<String>('chat-sidebar-assistant-names')),
    findsOneWidget,
  );
  await tester.pumpAndSettle();
}

void main() {
  // The analyzer does not recognize the repository’s plural tests/ directory.
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('wide emoji rail opens assistant names from its top toggle', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openAssistantNames(tester);

    expect(
      find.byKey(const PageStorageKey<String>('chat-sidebar-assistant-names')),
      findsOneWidget,
    );
    expect(find.text('Writing'), findsOneWidget);
  });

  testWidgets('assistant rail hold pins animated label until next tap', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(chat_shell.shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final rail = find.byKey(const ValueKey('rail-b'));
    final gesture = await tester.startGesture(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 449));
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('assistant-hold-label-opacity')),
          )
          .opacity,
      0,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester
          .widget<Opacity>(
            find.byKey(const ValueKey('assistant-hold-label-opacity')),
          )
          .opacity,
      greaterThan(0),
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsOneWidget,
    );
    final previewAvatar = find.byKey(
      const ValueKey('assistant-hold-preview-avatar'),
    );
    expect(
      (tester.getCenter(previewAvatar) - tester.getCenter(rail)).distance,
      lessThan(1),
    );
    expect(scope.read(activeConversationIdProvider), 'current');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    expect(scope.read(activeConversationIdProvider), 'current');

    final pinnedGesture = await tester.startGesture(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 360));
    await pinnedGesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    expect(scope.read(activeConversationIdProvider), 'current');

    final earlyHold = await tester.startGesture(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 100));
    await earlyHold.moveBy(const Offset(28, 0));
    await tester.pumpAndSettle();
    await earlyHold.up();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 500));
    await mouse.moveTo(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    await mouse.down(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 500));
    await mouse.up();
    await mouse.moveTo(const Offset(900, 500));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(900, 600));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    await mouse.moveTo(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    await mouse.moveTo(const Offset(900, 500));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    await mouse.removePointer();

    final departingMouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await departingMouse.addPointer(location: const Offset(900, 500));
    await departingMouse.moveTo(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 200));
    await departingMouse.moveTo(const Offset(900, 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    await departingMouse.removePointer();
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing compact drawer removes pinned assistant preview', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(chat_shell.shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu).first);
    await tester.pumpAndSettle();

    final rail = find.byKey(const ValueKey('rail-b'));
    final gesture = await tester.startGesture(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 360));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('assistant-hold-label-opacity')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide sidebar width transition reverses at 768 and 1280 dp', (
    tester,
  ) async {
    for (final width in [768.0, 1280.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(chat_shell.shell());
      await tester.pumpAndSettle();
      final sidebar = find.byKey(const ValueKey('chat-sidebar-width-motion'));
      final fullWidth = tester.getSize(sidebar).width;
      expect(fullWidth, greaterThan(280));

      await tester.tap(find.byTooltip('Close').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      final closingWidth = tester.getSize(sidebar).width;
      expect(closingWidth, inExclusiveRange(0, fullWidth));

      await tester.tap(find.byIcon(Icons.menu).first);
      await tester.pump();
      expect(tester.getSize(sidebar).width, closeTo(closingWidth, 2));
      await tester.pump(const Duration(milliseconds: 125));
      expect(tester.getSize(sidebar).width, greaterThan(closingWidth));
      expect(find.byTooltip('Assistant names').hitTestable(), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.getSize(sidebar).width, closeTo(fullWidth, 1));
      expect(tester.takeException(), isNull);
    }
    addTearDown(() => tester.binding.setSurfaceSize(null));
  });

  testWidgets(
    'assistant panel enters from the reading start in both directions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final locale in [const Locale('en'), const Locale('ar')]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(chat_shell.shell(locale: locale));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
        await tester.pump();
        final list = find.byKey(
          const PageStorageKey<String>('chat-sidebar-assistant-names'),
        );
        final topics = find.byKey(
          const PageStorageKey<String>('chat-sidebar-topics'),
          skipOffstage: false,
        );
        final start = tester.getTopLeft(list).dx;
        final topicStart = tester.getTopLeft(topics).dx;
        await tester.pump(const Duration(milliseconds: 83));
        final middle = tester.getTopLeft(list).dx;
        final topicMiddle = tester.getTopLeft(topics).dx;
        if (locale.languageCode == 'en') {
          expect(start, lessThan(0));
          expect(middle, greaterThan(start));
          expect(middle, lessThan(0));
          expect(topicMiddle, greaterThan(topicStart));
        } else {
          expect(start, greaterThan(390));
          expect(middle, lessThan(start));
          expect(middle, greaterThan(0));
          expect(topicMiddle, lessThan(topicStart));
        }
        await tester.pumpAndSettle();

        expect(find.text('Writing'), findsWidgets);
        expect(find.text('Old notes'), findsNothing);
        final closeNames = find.byIcon(Icons.arrow_back_rounded).hitTestable();
        expect(closeNames, findsOneWidget);
        await tester.tap(closeNames);
        await tester.pump();
        final exitStart = tester.getTopLeft(list).dx;
        final topicExitStart = tester.getTopLeft(topics).dx;
        await tester.pump(const Duration(milliseconds: 83));
        final exitMiddle = tester.getTopLeft(list).dx;
        final topicExitMiddle = tester.getTopLeft(topics).dx;
        if (locale.languageCode == 'en') {
          expect(exitMiddle, lessThan(exitStart));
          expect(topicExitMiddle, lessThan(topicExitStart));
        } else {
          expect(exitMiddle, greaterThan(exitStart));
          expect(topicExitMiddle, greaterThan(topicExitStart));
        }
        await tester.pumpAndSettle();
        expect(find.text('Old notes'), findsOneWidget);
        expect(find.text('Writing'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('assistant panel transition reverses from its current position', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(chat_shell.shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pump();
    final list = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    final start = tester.getTopLeft(list).dx;
    await tester.pump(const Duration(milliseconds: 83));
    final middle = tester.getTopLeft(list).dx;
    expect(middle, inExclusiveRange(start, 0));
    final closeNames = find
        .ancestor(
          of: find.byIcon(Icons.arrow_back_rounded),
          matching: find.byType(IconButton),
        )
        .first;
    tester.widget<IconButton>(closeNames).onPressed!();
    await tester.pump();
    expect(tester.getTopLeft(list).dx, closeTo(middle, 0.1));
    await tester.pump(const Duration(milliseconds: 32));
    expect(tester.getTopLeft(list).dx, lessThan(middle));
    await tester.pumpAndSettle();

    expect(find.text('Old notes'), findsOneWidget);
    expect(find.text('Writing'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone prepares names offstage only while the drawer is open', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(chat_shell.shell());
    await tester.pumpAndSettle();
    const key = PageStorageKey<String>('chat-sidebar-assistant-names');
    final allNames = find.byKey(key, skipOffstage: false);
    expect(allNames, findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(key), findsNothing);
    final prepared = tester.element(allNames);
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    expect(tester.element(find.byKey(key)), same(prepared));
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(prepared.mounted, isTrue);
    await tester.tapAt(const Offset(380, 320));
    await tester.pumpAndSettle();
    expect(prepared.mounted, isFalse);
  });

  testWidgets('long visits reuse the list until memory pressure', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(chat_shell.shell());
    await tester.pumpAndSettle();
    const topics = PageStorageKey<String>('chat-sidebar-topics');
    final original = tester.element(find.byKey(topics));
    const names = PageStorageKey<String>('chat-sidebar-assistant-names');
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(names, skipOffstage: false), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(900, 500));
    await mouse.moveTo(
      tester.getCenter(find.byIcon(CupertinoIcons.sidebar_left).first),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(names, skipOffstage: false), findsOneWidget);
    expect(find.byKey(names), findsNothing);
    await mouse.removePointer();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    expect(find.byKey(topics), findsNothing);
    expect(original.mounted, isTrue);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(tester.element(find.byKey(topics)), same(original));
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(original.mounted, isTrue);
    tester.binding.handleMemoryPressure();
    await tester.pump();
    expect(original.mounted, isFalse);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Old notes'), findsOneWidget);
  });

  testWidgets('new topic action is shown below search at touch size', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(chat_shell.shell(disableAnimations: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    final search = find.text('Search');
    final newTopic = find.byKey(const ValueKey('chat-sidebar-new-topic'));
    expect(newTopic, findsOneWidget);
    expect(
      tester.getTopLeft(newTopic).dy,
      greaterThan(tester.getTopLeft(search).dy),
    );
    expect(tester.getSize(newTopic).height, greaterThanOrEqualTo(44));
  });

  testWidgets('long pressing assistant names opens edit without switching', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openAssistantNames(tester);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final row = find.ancestor(
      of: find.text('Writing'),
      matching: find.byType(ListTile),
    );

    await tester.longPress(row);
    await tester.pumpAndSettle();
    expect(find.text('Edit assistant'), findsOneWidget);
    expect(scope.read(activeConversationIdProvider), 'current');

    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'current');
  });

  testWidgets('assistant header opens details and long press edits directly', (
    tester,
  ) async {
    const longDescription =
        'A detailed assistant description that explains how this assistant '
        'helps with a task, what it can do, and the kind of guidance it gives '
        'over several lines in the small details popup.';
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      chat_shell.shell(
        assistants: [
          Assistant(
            id: 'a',
            name: 'Research',
            prompt: 'Research',
            description: longDescription,
            remoteFileUrl: 'https://example.com/research.json',
            remoteAssistantId: 'research',
            previousPrompt: 'Previous research prompt',
            remoteUpdatePolicy: 'off',
          ),
          Assistant(
            id: 'b',
            name: 'Writing',
            prompt: 'Write',
            description: longDescription,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();

    final details = find.ancestor(
      of: find.byIcon(Icons.chevron_right),
      matching: find.byType(TextButton),
    );
    expect(details, findsOneWidget);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.text('Edit assistant'), findsOneWidget);
    expect(find.text('Subscribe to assistant updates'), findsOneWidget);
    expect(find.text('Check for updates'), findsOneWidget);
    expect(find.text('Restore previous version'), findsOneWidget);
    expect(find.text('Default model'), findsNothing);
    final fullDescription = find.text(longDescription);
    expect(fullDescription, findsWidgets);
    expect(
      tester
          .widgetList<Text>(fullDescription)
          .every((text) => text.maxLines == null),
      isTrue,
    );
    await tester.tapAt(const Offset(380, 300));
    await tester.pumpAndSettle();
    await tester.longPress(details);
    await tester.pumpAndSettle();
    expect(find.text('Edit assistant'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('assistant update subscription can be toggled in details', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      chat_shell.shell(
        assistants: [
          Assistant(
            id: 'a',
            name: 'Research',
            prompt: 'Research',
            remoteFileUrl: 'https://example.com/research.json',
            remoteAssistantId: 'research',
            remoteUpdatePolicy: 'off',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final details = find.ancestor(
      of: find.byIcon(Icons.chevron_right),
      matching: find.byType(TextButton),
    );
    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    expect(scope.read(assistantProvider).first.remoteUpdatePolicy, 'notify');
    expect(tester.takeException(), isNull);
  });

  testWidgets('secondary click on assistant row opens its action menu', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openAssistantNames(tester);
    final row = find.ancestor(
      of: find.text('Writing'),
      matching: find.byType(ListTile),
    );

    await tester.tapAt(
      tester.getCenter(row),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('assistant action sheet keeps the mobile edge insets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.reset);
    await openAssistantNames(tester);
    final row = find.ancestor(
      of: find.text('Writing'),
      matching: find.byType(ListTile),
    );
    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit'), findsOneWidget);
    final actionSurfaces = find.byWidgetPredicate(
      (widget) =>
          widget is Material &&
          widget.borderRadius == BorderRadius.circular(28) &&
          widget.color != Colors.transparent,
    );
    final insetRects = actionSurfaces
        .evaluate()
        .map((element) => tester.getRect(find.byWidget(element.widget)))
        .where((rect) => (rect.width - 358).abs() < 1)
        .toList();
    expect(insetRects, hasLength(1));
    final rect = insetRects.single;
    expect(rect.left, closeTo(16, 1));
    expect(rect.right, closeTo(374, 1));
    expect(rect.bottom, closeTo(784, 1));
  });
}
