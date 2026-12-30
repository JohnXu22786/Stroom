import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/conversation_provider.dart';

import 'chat_shell_test.dart' as chat_shell;

Future<void> openAssistantNames(WidgetTester tester) async {
  await tester.pumpWidget(chat_shell.shell(disableAnimations: true));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.menu));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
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
