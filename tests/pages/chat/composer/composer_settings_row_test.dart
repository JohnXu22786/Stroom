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

    testWidgets('composer keeps equal action insets across focus changes',
        (tester) async {
      await tester.pumpWidget(createChatTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final field = find.byType(TextField).first;
      final add = find.byKey(const ValueKey('chat-add'));
      final send = find.byKey(const ValueKey('chat-send'));
      final circle = find.descendant(of: send, matching: find.byType(Material));
      final disabled =
          Theme.of(tester.element(send)).colorScheme.surfaceContainerHighest;
      for (final focused in [false, true, false]) {
        if (focused) {
          await tester.tap(field);
        } else {
          tester.widget<TextField>(field).focusNode!.unfocus();
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final surface = tester.getRect(find
            .descendant(
              of: find.byKey(const ValueKey('chat-composer-surface')),
              matching: find.byType(DecoratedBox),
            )
            .first);
        final text = tester.getRect(find.byType(EditableText).first);
        expect(surface.height, focused ? 88 : 56);
        expect(tester.getSize(add), const Size.square(48));
        expect(tester.getSize(send), const Size.square(48));
        expect(tester.getSize(circle), const Size.square(40));
        expect(tester.widget<Material>(circle).color, disabled);
        expect(tester.getCenter(add).dx - surface.left, 28);
        expect(surface.right - tester.getCenter(send).dx, 28);
        expect(surface.bottom - tester.getCenter(send).dy, 28);
        expect(text.left - surface.left, focused ? 16 : 56);
        expect(surface.right - text.right, focused ? 44 : 56);
        if (focused) {
          expect(text.top - surface.top, 8);
          expect(tester.getRect(circle).top - text.bottom, 8);
        }
      }
    });

    testWidgets('scaled multiline input keeps fullscreen beside the first line',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(createChatTestApp(theme: ThemeData.dark()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final field = find.byType(TextField).first;
      await tester.enterText(field, 'a\nb\nc\nd\ne');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final editable = find.byType(EditableText).first;
      final text = tester.getRect(editable);
      final fullscreen = find.byIcon(Icons.fullscreen);
      expect(text.height, 192);
      expect(tester.getCenter(fullscreen).dy, text.top + 24);
      expect(tester.getCenter(fullscreen).dx,
          tester.getCenter(find.byKey(const ValueKey('chat-send'))).dx);
      await tester.tapAt(text.topRight + const Offset(-1, 24));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(fullscreen);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
          find.descendant(
              of: find.byType(Dialog), matching: find.text('a\nb\nc\nd\ne')),
          findsOneWidget);
    });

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

      // Built-ins remain editable even without provider-specific fields.
      expect(find.textContaining('temperature'), findsWidgets);
      expect(find.textContaining('当前模型未配置自定义参数'), findsNothing);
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
