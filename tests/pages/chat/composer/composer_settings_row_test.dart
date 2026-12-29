import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/pages/chat_page.dart';

/// Helper that creates a MaterialApp wrapped in ProviderScope with
/// all providers needed to render ChatPage.
Widget createChatTestApp({String? activeConversationId}) {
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
      locale: const Locale('zh', 'CN'),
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
  // ═══════════════════════════════════════════════════════════
  // Settings toolbar visibility follows composer focus and draft state.
  // ═══════════════════════════════════════════════════════════
  //
  group('Composer settings row', () {
    Future<void> setupSurface(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
    }

    testWidgets('toolbar expands on focus and hides after an empty blur', (
      tester,
    ) async {
      await setupSurface(tester);
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      expect(find.text('模型'), findsNothing);
      expect(find.byIcon(Icons.fullscreen), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).textAlign,
        TextAlign.start,
      );
      expect(
        tester.getSize(find.byType(TextField).first).height,
        greaterThanOrEqualTo(48),
      );
      await tester.tap(find.byType(TextField).first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);

      // Focus exposes the complete toolbar and its existing controls.
      expect(find.text('模型'), findsOneWidget);

      expect(find.text('推理'), findsOneWidget);
      tester
          .widget<TextField>(find.byType(TextField).first)
          .focusNode!
          .unfocus();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('模型'), findsNothing);

      await tester.tap(find.byType(TextField).first);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('模型'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('工具'), findsOneWidget);
      expect(find.text('自定义参数'), findsOneWidget);
    });

    testWidgets('compact hint field grows with accessibility text scale', (
      tester,
    ) async {
      await setupSurface(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final field = find.byType(TextField).first;
      expect(tester.widget<TextField>(field).decoration?.hintText, isNotEmpty);
      expect(tester.getSize(field).height, greaterThan(48));
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping 自定义参数 opens panel even with no params', (
      tester,
    ) async {
      await setupSurface(tester);
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      tester.takeException();

      await tester.tap(find.byKey(const ValueKey('chat-add')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.ensureVisible(find.text('自定义参数'));
      await tester.tap(find.text('自定义参数'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      // Custom params panel should open even with no params. Title must
      // match the button label — regression: it used to say 自定义推理参数.
      // (Scoped to the sheet: the chip behind it has the same label.)
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('自定义参数')),
        findsOneWidget,
      );

      // The no-params hint should appear
      expect(find.textContaining('当前模型未配置自定义参数'), findsOneWidget);
    });

    testWidgets('keyboard focus on compact plus expands the toolbar', (
      tester,
    ) async {
      await setupSurface(tester);
      await tester.pumpWidget(createChatTestApp());
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('模型'), findsNothing);

      final add = find.byKey(const ValueKey('chat-add'));
      final addFocusNode = tester.widget<IconButton>(add).focusNode!;
      addFocusNode.requestFocus();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('模型'), findsOneWidget);
      final visibleAdd = tester.widget<IconButton>(add);
      expect(visibleAdd.focusNode, same(addFocusNode));
      expect(addFocusNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('工具'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
