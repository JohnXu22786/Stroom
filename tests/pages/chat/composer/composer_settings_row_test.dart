import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
Widget createChatTestApp({String? activeConversationId, ThemeData? theme}) {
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
      theme: theme,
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

    testWidgets('compact input hint is centered with the action icons', (
      tester,
    ) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      Future<void> expectCentered({
        required Size viewport,
        required ThemeData theme,
        required double textScale,
      }) async {
        await tester.binding.setSurfaceSize(viewport);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        await tester.pumpWidget(createChatTestApp(theme: theme));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final field = find.byType(TextField).first;
        final hintText = tester.widget<TextField>(field).decoration!.hintText!;
        final hint = find.text(hintText);
        final hintParagraph = tester.renderObject<RenderParagraph>(hint);
        final hintCenter = tester.getCenter(hint);
        final addCenter = tester.getCenter(
          find.descendant(
            of: find.byKey(const ValueKey('chat-add')),
            matching: find.byIcon(Icons.add),
          ),
        );
        final sendCenter = tester.getCenter(
          find.byKey(const ValueKey('chat-send')),
        );
        final hitTarget = find.byKey(const ValueKey('chat-input-hit-target'));
        final minimumTargetHeight = 48 * textScale;

        expect(hintParagraph.size.height, greaterThan(0));
        expect((hintCenter.dy - addCenter.dy).abs(), lessThanOrEqualTo(1));
        expect((hintCenter.dy - sendCenter.dy).abs(), lessThanOrEqualTo(1));
        expect(
          tester.getSize(hitTarget).height,
          greaterThanOrEqualTo(minimumTargetHeight),
        );
        expect(tester.takeException(), isNull);
      }

      const phone = Size(390, 844);
      const wide = Size(1200, 2000);
      final cases = <({Size viewport, ThemeData theme, double textScale})>[
        (
          viewport: phone,
          theme: ThemeData.light(useMaterial3: true),
          textScale: 1,
        ),
        (
          viewport: phone,
          theme: ThemeData.dark(useMaterial3: true),
          textScale: 1,
        ),
        (
          viewport: wide,
          theme: ThemeData.light(useMaterial3: true),
          textScale: 1,
        ),
        (
          viewport: wide,
          theme: ThemeData.dark(useMaterial3: true),
          textScale: 1,
        ),
        (
          viewport: phone,
          theme: ThemeData.light(useMaterial3: true),
          textScale: 2,
        ),
        (
          viewport: wide,
          theme: ThemeData.dark(useMaterial3: true),
          textScale: 2,
        ),
      ];
      for (final testCase in cases) {
        await expectCentered(
          viewport: testCase.viewport,
          theme: testCase.theme,
          textScale: testCase.textScale,
        );
      }
    });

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
      final hitTarget = find.byKey(const ValueKey('chat-input-hit-target'));
      final hitTargetRect = tester.getRect(hitTarget);
      final fieldRect = tester.getRect(find.byType(TextField).first);
      final blankTargetTap = Offset(
        hitTargetRect.center.dx,
        hitTargetRect.top + 1,
      );
      expect(hitTargetRect.height, greaterThanOrEqualTo(48));
      expect(fieldRect.contains(blankTargetTap), isFalse);
      await tester.tapAt(blankTargetTap);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .focusNode!
            .hasFocus,
        isTrue,
      );
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);

      // Focus exposes the complete toolbar and its existing controls.
      expect(find.text('模型'), findsOneWidget);

      expect(find.byKey(const ValueKey('chat-reasoning-chip')), findsOneWidget);
      tester
          .widget<TextField>(find.byType(TextField).first)
          .focusNode!
          .unfocus();
      await tester.pump();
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

    testWidgets('soft-wrapped draft grows above the toolbar without overlap', (
      tester,
    ) async {
      await setupSurface(tester);
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();

      final field = find.byType(TextField).first;
      await tester.enterText(field, 'wrapped words for composer layout ' * 24);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final editable = tester.getRect(find.byType(EditableText).first);
      final send = tester.getRect(find.byKey(const ValueKey('chat-send')));
      expect(editable.height, greaterThan(48));
      expect(editable.bottom, lessThanOrEqualTo(send.top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('compact input tap target scales with accessibility text', (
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
      final hitTarget = find.byKey(const ValueKey('chat-input-hit-target'));
      expect(tester.getSize(hitTarget).height, greaterThanOrEqualTo(96));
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
      await tester.pump();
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
