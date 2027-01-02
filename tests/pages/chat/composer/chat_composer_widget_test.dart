import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/chat_attachment_panel.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/models/tool_call.dart';

/// Helper that creates a MaterialApp wrapped in ProviderScope with
/// all providers needed to render ChatPage.
Widget createChatTestApp({
  String? activeConversationId,
  Locale locale = const Locale('zh', 'CN'),
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        return ConversationsNotifier(ref);
      }),
      activeConversationIdProvider.overrideWith(
        (ref) => activeConversationId ?? 'test-conv-id',
      ),
      providerEntriesProvider.overrideWith((ref) {
        return ProviderEntriesNotifier();
      }),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const ChatPage(),
    ),
  );
}

void main() {
  testWidgets('compact send semantics report whether submission is enabled', (
    tester,
  ) async {
    await tester.pumpWidget(createChatTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final send = find.byKey(const ValueKey('chat-send'));
    final semantics = tester.getSemantics(send);
    expect(semantics.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
    expect(semantics.hasFlag(SemanticsFlag.isEnabled), isFalse);
  });

  testWidgets('empty model panel scrolls and closes at large text sizes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 340));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('fr'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ChatComposerWidget(
              onSend: (text, attachments) {},
              onStop: () {},
              onModelSelected: (_) {},
              onEnabledToolsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('chat-model'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    // The panel heading animates continuously at this text scale.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    expect(find.text('Aucun modèle disponible'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('composer-panel-surface')), findsNothing);
  });

  testWidgets('floating panel grows from its anchored bottom edge', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: false),
            child: child!,
          ),
          home: Scaffold(
            body: ChatComposerWidget(
              onSend: (text, attachments) {},
              onStop: () {},
              onModelSelected: (_) {},
              onEnabledToolsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pump();
    final panel = find.byKey(const ValueKey('composer-panel-surface'));
    final panelRoute = ModalRoute.of(tester.element(panel))! as DialogRoute;
    final frameStep = panelRoute.transitionDuration ~/ 4;
    final bottom = tester.getRect(panel).bottom;
    final heights = <double>[];
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(frameStep);
      final rect = tester.getRect(panel);
      heights.add(rect.height);
      expect(rect.bottom, closeTo(bottom, 1));
    }
    await tester.pump(frameStep);
    final fullHeight = tester.getRect(panel).height;
    expect(heights.first, greaterThan(0));
    expect(heights.first, lessThan(fullHeight / 2));
    expect(heights.first, lessThan(heights[1]));
    expect(heights[1], lessThan(heights[2]));
    expect(heights[2], lessThanOrEqualTo(fullHeight));
    expect(
      find.byKey(const ValueKey('composer-panel-surface')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final reversingHeight = tester.getRect(panel).height;
    expect(reversingHeight, greaterThan(0));
    expect(reversingHeight, lessThan(fullHeight));

    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('composer-panel-surface')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final interruptedHeight = tester.getRect(panel).height;
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final reversedHeight = tester.getRect(panel).height;
    expect(reversedHeight, greaterThan(0));
    expect(reversedHeight, lessThan(interruptedHeight));
    await tester.pumpAndSettle();
  });

  testWidgets('floating panel honors reduced motion', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: ChatComposerWidget(
              onSend: (text, attachments) {},
              onStop: () {},
              onModelSelected: (_) {},
              onEnabledToolsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('composer-panel-surface')),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const ValueKey('composer-panel-surface')), findsNothing);
  });

  testWidgets('filtered reference rows move by stable typed identity', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposerWidget(
                mcpTools: const [
                  ToolDefinition(
                    name: 'Alpha tool',
                    description: 'first',
                    parameters: {},
                  ),
                  ToolDefinition(
                    name: 'Beta tool',
                    description: 'second',
                    parameters: {},
                  ),
                ],
                onSend: (text, attachments) {},
                onStop: () {},
                onModelSelected: (_) {},
                onEnabledToolsChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final composerInput = find.byType(TextField).first;
    await tester.tap(composerInput);
    await tester.enterText(composerInput, '@');
    await tester.pumpAndSettle();
    final beta = find.byKey(
      const ValueKey('chat-reference-option-tool-Beta tool'),
    );
    final referencePanel = find.byKey(const ValueKey('chat-reference-panel'));
    final startY =
        tester.getTopLeft(beta).dy - tester.getTopLeft(referencePanel).dy;
    await tester.enterText(composerInput, '@Beta');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final middleY =
        tester.getTopLeft(beta).dy - tester.getTopLeft(referencePanel).dy;
    await tester.pumpAndSettle();
    final endY =
        tester.getTopLeft(beta).dy - tester.getTopLeft(referencePanel).dy;
    expect(endY, lessThan(startY));
    expect(middleY, lessThan(startY));
    expect(middleY, greaterThan(endY));
    expect(
      find.byKey(const ValueKey('chat-reference-option-tool-Alpha tool')),
      findsNothing,
    );
  });

  testWidgets('reference picker bounds and scrolls long lists above keyboard', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view.viewInsets = const FakeViewPadding(bottom: 140);
    addTearDown(() => tester.view.resetViewInsets());
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposerWidget(
                mcpTools: List.generate(
                  30,
                  (index) => ToolDefinition(
                    name: 'Tool $index',
                    description: 'Tool description $index',
                    parameters: const {},
                  ),
                ),
                onSend: (text, attachments) {},
                onStop: () {},
                onModelSelected: (_) {},
                onEnabledToolsChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-tools-open')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('chat-reference-route-panel')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-reference-option-tool-Tool 29')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    final list = find.descendant(
      of: find.byKey(const ValueKey('chat-reference-route-panel')),
      matching: find.byType(SingleChildScrollView),
    );
    expect(list, findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('chat-reference-option-tool-Tool 29')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('add menu skill chooser closes with Escape without input focus', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: false),
            child: child!,
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ChatComposerWidget(
                skillIds: const ['example-skill'],
                onSend: (text, attachments) {},
                onStop: () {},
                onModelSelected: (_) {},
                onEnabledToolsChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    final parentHeight = tester
        .getRect(find.byKey(const ValueKey('composer-panel-surface')))
        .height;
    await tester.tap(find.text('技能').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final routePanel = find.byKey(const ValueKey('chat-reference-route-panel'));
    final switchingHeight = tester
        .getRect(find.byKey(const ValueKey('composer-panel-surface')))
        .height;
    expect(switchingHeight, greaterThan(0));
    await tester.pumpAndSettle();
    expect(routePanel, findsOneWidget);
    final fullHeight = tester.getRect(routePanel).height;
    expect(
      switchingHeight,
      inInclusiveRange(
        fullHeight < parentHeight ? fullHeight : parentHeight,
        fullHeight > parentHeight ? fullHeight : parentHeight,
      ),
    );
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .hasFocus,
      isFalse,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      find.byKey(const ValueKey('chat-custom-parameters-open')),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, '@');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('chat-reference-panel')), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-reference-panel')), findsNothing);
  });

  testWidgets('Escape follows the floating panel back action', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: false),
            child: child!,
          ),
          home: Scaffold(
            body: ChatComposerWidget(
              customParams: const [],
              onSend: (text, attachments) {},
              onStop: () {},
              onModelSelected: (_) {},
              onEnabledToolsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    final panelSurface = find.byKey(const ValueKey('composer-panel-surface'));
    final parentBounds = tester.getRect(panelSurface);
    await tester.tap(find.byKey(const ValueKey('chat-custom-parameters-open')));
    await tester.pump();
    final transitionHeights = <double>[tester.getRect(panelSurface).height];
    for (var frame = 0; frame < 2; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      transitionHeights.add(tester.getRect(panelSurface).height);
    }
    final drillingBounds = tester.getRect(panelSurface);
    expect(drillingBounds.bottom, closeTo(parentBounds.bottom, 1));
    final visibleScrimCount = tester
        .widgetList<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier))
        .where((barrier) => (barrier.color.value?.a ?? 0) > 0)
        .length;
    expect(visibleScrimCount, 1);
    await tester.pumpAndSettle();
    final childHeight = tester.getRect(panelSurface).height;
    final minimumHeight =
        childHeight < parentBounds.height ? childHeight : parentBounds.height;
    final maximumHeight =
        childHeight > parentBounds.height ? childHeight : parentBounds.height;
    expect(
      transitionHeights.every(
        (height) => height >= minimumHeight - 1 && height <= maximumHeight + 1,
      ),
      isTrue,
      reason: 'drill heights $transitionHeights should stay in '
          '[$minimumHeight, $maximumHeight]',
    );
    expect(
      drillingBounds.height,
      inInclusiveRange(
        childHeight < parentBounds.height ? childHeight : parentBounds.height,
        childHeight > parentBounds.height ? childHeight : parentBounds.height,
      ),
    );
    expect(
      find.byKey(const ValueKey('chat-custom-parameters-open')),
      findsNothing,
    );

    final openScrimOpacity = tester
        .widgetList<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier))
        .map((barrier) => barrier.color.value?.a ?? 0)
        .reduce((a, b) => a > b ? a : b);
    await tester.tapAt(const Offset(1, 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final exitingScrimOpacity = tester
        .widgetList<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier))
        .map((barrier) => barrier.color.value?.a ?? 0)
        .fold<double>(0, (a, b) => a > b ? a : b);
    expect(exitingScrimOpacity, lessThan(openScrimOpacity));
    expect(exitingScrimOpacity, greaterThan(0));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    final returnStartBounds = tester.getRect(panelSurface);
    await tester.tap(find.byKey(const ValueKey('chat-custom-parameters-open')));
    await tester.pumpAndSettle();
    final childBackHeight = tester.getRect(panelSurface).height;

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    final returnHeights = <double>[childBackHeight];
    for (var frame = 0; frame < 2; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
      returnHeights.add(tester.getRect(panelSurface).height);
    }
    final returningBounds = tester.getRect(panelSurface);
    expect(returningBounds.bottom, closeTo(returnStartBounds.bottom, 1));
    final returningScrimCount = tester
        .widgetList<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier))
        .where((barrier) => (barrier.color.value?.a ?? 0) > 0)
        .length;
    expect(returningScrimCount, 1);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('chat-custom-parameters-open')),
      findsOneWidget,
    );
    final returnedHeight = tester.getRect(panelSurface).height;
    final returnMinimum =
        returnedHeight < childBackHeight ? returnedHeight : childBackHeight;
    final returnMaximum =
        returnedHeight > childBackHeight ? returnedHeight : childBackHeight;
    expect(
      returnHeights.every(
        (height) => height >= returnMinimum - 1 && height <= returnMaximum + 1,
      ),
      isTrue,
      reason: 'return heights $returnHeights should stay in '
          '[$returnMinimum, $returnMaximum]',
    );
    final parentScrimOpacity = tester
        .widgetList<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier))
        .map((barrier) => barrier.color.value?.a ?? 0)
        .reduce((a, b) => a > b ? a : b);
    await tester.tapAt(const Offset(1, 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final parentExitingScrimOpacity = tester
        .widgetList<AnimatedModalBarrier>(find.byType(AnimatedModalBarrier))
        .map((barrier) => barrier.color.value?.a ?? 0)
        .fold<double>(0, (a, b) => a > b ? a : b);
    expect(parentExitingScrimOpacity, lessThan(parentScrimOpacity));
    expect(parentExitingScrimOpacity, greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('floating composer panels preserve IME focus and draft', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ChatComposerWidget(
              onSend: (text, attachments) {},
              onStop: () {},
              onModelSelected: (_) {},
              onEnabledToolsChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.byType(TextField).first;
    await tester.tap(input);
    await tester.enterText(input, 'draft text');
    await tester.pumpAndSettle();
    final editable = tester.widget<EditableText>(
      find.byType(EditableText).first,
    );
    final focusNode = editable.focusNode;
    editable.controller.selection = const TextSelection(
      baseOffset: 1,
      extentOffset: 5,
    );
    expect(focusNode.hasFocus, isTrue);
    expect(tester.view.viewInsets.bottom, 280);

    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('composer-panel-surface')),
      findsOneWidget,
    );
    expect(focusNode.hasFocus, isTrue);
    expect(tester.view.viewInsets.bottom, 280);
    expect(find.text('draft text'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .selection,
      const TextSelection(baseOffset: 1, extentOffset: 5),
    );

    await tester.tapAt(const Offset(400, 80));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('composer-panel-surface')), findsNothing);
    expect(focusNode.hasFocus, isTrue);
    expect(tester.view.viewInsets.bottom, 280);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .text,
      'draft text',
    );
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .controller
          .selection,
      const TextSelection(baseOffset: 1, extentOffset: 5),
    );

    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('composer-panel-surface')),
      findsOneWidget,
    );
    expect(focusNode.hasFocus, isTrue);
    expect(tester.view.viewInsets.bottom, 280);
    expect(find.text('draft text'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('composer-panel-surface')), findsNothing);
    expect(focusNode.hasFocus, isTrue);

    focusNode.unfocus();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('composer-panel-surface')),
      findsOneWidget,
    );
    expect(focusNode.hasFocus, isFalse);
    expect(tester.view.viewInsets.bottom, 0);
  });

  test('edited-image failure localization preserves exception detail', () {
    const details = 'disk write detail';
    final english = lookupAppLocalizations(const Locale('en', 'US'));
    final chinese = lookupAppLocalizations(const Locale('zh', 'CN'));

    expect(english.chatAttachmentCameraFailed(details), contains(details));
    expect(chinese.chatAttachmentCameraFailed(details), contains(details));
    expect(
      english.chatAttachmentEditedImageSaveFailed(details),
      contains(details),
    );
    expect(
      chinese.chatAttachmentEditedImageSaveFailed(details),
      contains(details),
    );
  });

  testWidgets('chat attachment panel uses localized labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        locale: const Locale('en', 'US'),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showChatAttachmentPanel(
              context: context,
              onPickFromCamera: () {},
              onPickFromGallery: () {},
              onPickFromFilePicker: () {},
              onPickFromAppFiles: () {},
            ),
            child: const Text('Open attachments'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open attachments'));
    await tester.pumpAndSettle();
    expect(find.text('Attach file'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
  });

  // ═══════════════════════════════════════════════════════════
  // ChatComposer Settings Row Tests
  // ═══════════════════════════════════════════════════════════
  group('Settings row above composer input', () {
    // Use a wider surface to accommodate the full chat page layout
    Future<void> setupSurface(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
    }

    testWidgets('effort selection persists without sending and restores off/on',
        (tester) async {
      await setupSurface(tester);
      SharedPreferences.setMockInitialValues({});
      var sent = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith(
              (ref) => ConversationsNotifier(ref),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'effort-test'),
            reasoningEnabledProvider.overrideWith((ref) => true),
            reasoningEffortEnabledProvider.overrideWith((ref) => true),
            reasoningParamValuesProvider.overrideWith(
              (ref) => {'reasoning_effort': 'low'},
            ),
            reasoningEffortProvider.overrideWith((ref) => 'low'),
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifier(),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: ChatComposerWidget(
                onSend: (_, __) => sent = true,
                onStop: () {},
                onEnabledToolsChanged: (_) {},
                onModelSelected: (_) {},
                reasoningParams: [
                  ReasoningParam(
                    paramName: 'reasoning_effort',
                    options: ['low', 'max', 'xhigh'],
                    isEffortParam: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final sliderFinder = find.byType(Slider);
      expect(sliderFinder, findsOneWidget);
      tester.widget<Slider>(sliderFinder).onChanged!(1);
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('global_reasoning_effort'), 'max');
      expect(sent, isFalse);

      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(prefs.getString('global_reasoning_effort'), 'max');
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatComposerWidget)),
      );
      expect(container.read(reasoningParamValuesProvider)['reasoning_effort'],
          'max');
      expect(container.read(reasoningEffortProvider), 'max');
      expect(sent, isFalse);
    });

    testWidgets('clicking effort chip opens the reasoning panel', (
      tester,
    ) async {
      await setupSurface(tester);
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.byKey(const ValueKey('chat-reasoning-chip')), findsOneWidget);

      // The chip opens the panel
      // even when no reasoning params are configured.
      await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      // Reasoning panel should open even without params
      expect(find.text('推理设置'), findsOneWidget);

      // The disable hint should appear
      expect(find.textContaining('当前模型未配置推理参数'), findsOneWidget);
    });

    testWidgets(
      'opening reasoning panel with unusable effort param heals stale '
      'state (prunes value + resets effort flag)',
      (tester) async {
        await setupSurface(tester);
        SharedPreferences.setMockInitialValues({});
        final container = ProviderContainer(
          overrides: [
            reasoningEnabledProvider.overrideWith((ref) => true),
            reasoningEffortEnabledProvider.overrideWith((ref) => true),
            reasoningParamValuesProvider.overrideWith(
              (ref) => {'reasoning_effort': 'high'},
            ),
            conversationsProvider.overrideWith((ref) {
              return ConversationsNotifier(ref);
            }),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Scaffold(
                body: ChatComposerWidget(
                  onSend: (text, attachments) {},
                  onStop: () {},
                  modelNames: ['test-model'],
                  selectedModelIndex: 0,
                  onModelSelected: (idx) {},
                  onEnabledToolsChanged: (tools) {},
                  // 力度参数仅声明参数名（无选项值、非布尔）：不可用
                  reasoningParams: [
                    ReasoningParam(
                      paramName: 'reasoning_effort',
                      isEffortParam: true,
                      options: [],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        tester.takeException();
        await tester.tap(find.byType(TextField).first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // Open the reasoning panel
        await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 100));

        // The effort switch (second switch) is disabled AND off
        final effortSwitch = tester.widget<Switch>(find.byType(Switch).at(1));
        expect(effortSwitch.onChanged, isNull);
        expect(effortSwitch.value, isFalse);

        // Self-heal: stale value pruned + effort flag reset in the providers
        expect(container.read(reasoningParamValuesProvider), isEmpty);
        expect(container.read(reasoningEffortEnabledProvider), isFalse);
        // No usable params → reasoning flag also reset
        expect(container.read(reasoningEnabledProvider), isFalse);
      },
    );
  });

  // ═══════════════════════════════════════════════════════════
  // ChatPage Integration Smoke Tests
  // ═══════════════════════════════════════════════════════════
  // (renders with default title — removed: pure existence check)

  // ═══════════════════════════════════════════════════════════
  // Req: File button works during streaming
  // ═══════════════════════════════════════════════════════════
  group('File button works during streaming', () {
    testWidgets('file button is tappable during streaming state', (
      tester,
    ) async {
      // Set streaming to true
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            streamingConversationsProvider.overrideWith(
              (ref) => {'test-conv-id'},
            ),
            conversationsProvider.overrideWith(
              (ref) => ConversationsNotifier(ref),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifier(),
            ),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: ChatPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // The file button should be visible and enabled during streaming
      final fileButton = find.byKey(const ValueKey('chat-add'));
      expect(fileButton, findsOneWidget);

      // Tap the file button - should open the attachment panel
      await tester.tap(fileButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // The attachment panel should be open (showing file options)
      // even though streaming is in progress
      expect(find.text('附件与设置'), findsOneWidget);
    });

    testWidgets('stop button shows during streaming, not send button', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            streamingConversationsProvider.overrideWith(
              (ref) => {'test-conv-id'},
            ),
            conversationsProvider.overrideWith(
              (ref) => ConversationsNotifier(ref),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifier(),
            ),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: ChatPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      // A focused empty input expands the toolbar while generation is active.
      await tester.tap(find.byType(TextField).first);
      await tester.pump(const Duration(milliseconds: 250));
      // During streaming, stop button should be visible
      final stop = find.byKey(const ValueKey('chat-stop'));
      expect(stop, findsOneWidget);
      expect(tester.getSize(stop), const Size(48, 48));
      final stopSemantics = tester.getSemantics(stop);
      expect(stopSemantics.hasFlag(SemanticsFlag.isEnabled), isTrue);
      final circle = find.descendant(of: stop, matching: find.byType(Material));
      expect(tester.getSize(circle), const Size.square(40));
      expect(
        tester.widget<Material>(circle).color,
        Theme.of(tester.element(stop)).colorScheme.primary,
      );
      final square =
          find.descendant(of: stop, matching: find.byType(Container));
      expect(tester.getSize(square), const Size(13, 13));
      expect(tester.takeException(), isNull);

      // Send button should NOT be visible during streaming
      expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
    });
  });

  // ═══════════════════════════════════════════════════════════
  // Req: Gallery picker uses updated attachment panel
  // ═══════════════════════════════════════════════════════════
  // (gallery picker 4-action-button panel — removed: pure existence checks)

  // ═══════════════════════════════════════════════════════════
  // Req: File-only panel on attach file button
  // ═══════════════════════════════════════════════════════════
  // (attach file button opens file-only panel — removed: pure existence checks)

  // ═══════════════════════════════════════════════════════════
  // Per-conversation streaming button isolation
  // ═══════════════════════════════════════════════════════════
  group('Per-conversation streaming state', () {
    testWidgets(
      'shows send button when a different conversation is streaming',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              // Conversation "other-conv" is streaming, not "test-conv-id"
              streamingConversationsProvider.overrideWith(
                (ref) => {'other-conv'},
              ),
              conversationsProvider.overrideWith(
                (ref) => ConversationsNotifier(ref),
              ),
              activeConversationIdProvider.overrideWith(
                (ref) => 'test-conv-id',
              ),
              providerEntriesProvider.overrideWith(
                (ref) => ProviderEntriesNotifier(),
              ),
            ],
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: ChatPage(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        // The page must render without exceptions; otherwise the
        // send/stop button assertions below would be meaningless.
        expect(tester.takeException(), isNull);

        // The current conversation is NOT streaming — should show send button
        expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
        // Should NOT show stop button
        expect(find.byKey(const ValueKey('chat-stop')), findsNothing);
      },
    );
  });
}
