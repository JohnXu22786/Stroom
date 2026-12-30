// Tests for the edit data-loss warning on ChatPage:
// editing a user message deletes every message below it once sent, so
// entering edit mode shows a warning ("重新编辑发送后下面所有的消息将丢失")
// immediately — no keyboard/fallback wait — in the composer, centered in
// the edit capsule's row, replacing the capsule while visible. Fades in on
// entry, auto-dismisses after 2 seconds or via close; both fade the pill
// out before the edit capsule fades back in.
import 'package:stroom/pages/chat/widgets/message_action_row.dart'
    show UserMessageMenu;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// The exact warning text shown when editing a user message.
const _warningText = '重新编辑发送后下面所有的消息将丢失';

/// Key of the warning's close button (distinguishes it from the edit
/// capsule's own close button in the composer).
const _closeButtonKey = Key('editWarningCloseButton');

/// Key of the warning pill itself (for centering assertions).
const _pillKey = Key('editWarningPill');

/// Text of the composer's edit capsule.
const _capsuleText = '编辑消息';

/// How long dismissal takes before the edit capsule is back in the row:
/// the pill's 200ms fade-out plus its 50ms removal margin. Tests pump past
/// it to see the capsule return.
const _fadeDuration = Duration(milliseconds: 250);

/// Creates a ChatPage app with a conversation pre-populated with [messages].
///
/// Seeds [conversationsProvider] state directly (the async `_load()` is
/// library-private and skipped by provider overrides) — this is the
/// established pattern used by other conversation-seeded tests.
Widget createChatTestAppWithMessages(
  List<ChatMessage> messages, {
  Locale locale = const Locale('zh', 'CN'),
  double textScaleFactor = 1,
  bool configuredProvider = false,
}) {
  SharedPreferences.setMockInitialValues({});
  final conversation = Conversation(
    id: 'test-conv-id',
    title: 'Test Conversation',
    createdAt: DateTime(2025, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
    messages: messages,
  );
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [conversation];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'test-conv-id'),
      providerEntriesProvider.overrideWith((ref) {
        final notifier = ProviderEntriesNotifier();
        if (!configuredProvider) return notifier;
        notifier.state = ProviderEntriesState(
          entries: [
            ProviderEntry(
              id: 'fixture_llm',
              type: 'llm',
              name: 'Fixture provider',
              configs: [
                ProviderConfigItem(
                  providerName: 'Fixture',
                  host: 'https://example.invalid/v1',
                  key: 'fixture-key',
                  models: [
                    ModelConfig(
                        name: 'Fixture model', modelId: 'fixture-model'),
                  ],
                ),
              ],
            ),
          ],
        );
        return notifier;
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScaleFactor)),
        child: child!,
      ),
      home: const Scaffold(body: ChatPage()),
    ),
  );
}

/// Alternating user/assistant messages: user_0, assistant_1, user_2, ...
List<ChatMessage> _alternatingMessages(int count) {
  return List.generate(count, (i) {
    return ChatMessage(
      id: i.isEven ? 'user_$i' : 'assistant_$i',
      role: i.isEven ? 'user' : 'assistant',
      content: 'Message $i content',
      createdAt: DateTime(2025, 1, 1).add(Duration(hours: i)),
    );
  });
}

/// Pumps until messages are loaded (same cadence as the existing tests).
Future<void> _pumpLoadedChatPage(
  WidgetTester tester,
  List<ChatMessage> messages,
) async {
  tester.view.physicalSize = const Size(1200, 2000);
  tester.view.devicePixelRatio = 1;
  tester.view.viewInsets = FakeViewPadding.zero;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(createChatTestAppWithMessages(messages));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  // Consume any pre-existing framework exceptions from flutter_chat_ui.
  tester.takeException();
}

Future<void> _edit(WidgetTester tester, {required bool last}) async {
  final messages = find.byType(UserMessageMenu);
  final bubble = last ? messages.last : messages.first;
  await tester.ensureVisible(bubble);
  await tester.pump();
  await tester.tap(
      find.descendant(of: bubble, matching: find.byIcon(Icons.more_horiz)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byIcon(Icons.edit_outlined));
  // MenuItemButton restores focus before dispatching its action post-frame.
  await tester.pump();
}

/// The close (X) button of the composer's edit capsule (only present when
/// the capsule — not the warning pill — is shown).
Finder _editCapsuleCloseButton() {
  return find.byKey(const Key('editModeCancelButton'));
}

void main() {
  setUp(() {
    // Disable visibility_detector's 500ms debounce timer in tests,
    // otherwise it leaves a pending timer that fails test teardown
    // (same pattern as chat_reentry_test.dart).
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval =
        const Duration(milliseconds: 500);
  });

  group('ChatPage edit data-loss warning', () {
    testWidgets(
      'editing a user message with newer messages below reveals the '
      'warning appears above an edit row with an accessible cancel action',
      (tester) async {
        // user_0 has assistant_1 and user_2 below it.
        await _pumpLoadedChatPage(tester, _alternatingMessages(3));

        await _edit(tester, last: false);
        await tester.pump();

        // Revealed immediately — no keyboard/fallback wait.
        expect(find.text(_warningText), findsOneWidget);
        expect(find.byKey(_closeButtonKey), findsOneWidget);
        expect(find.text(_capsuleText), findsOneWidget);
        expect(_editCapsuleCloseButton(), findsOneWidget);
        // It sits in the composer (not the message display area)…
        expect(
          find.ancestor(
            of: find.text(_warningText),
            matching: find.byType(ChatComposerWidget),
          ),
          findsOneWidget,
        );
        // …centered in the composer.
        final composerCenter = tester.getCenter(
          find.byType(ChatComposerWidget),
        );
        final pillCenter = tester.getCenter(find.byKey(_pillKey));
        expect((pillCenter.dx - composerCenter.dx).abs(), lessThan(1.0));

        // Dismiss the safety note while keeping the edit controls available.
        expect(
          tester.widget<IconButton>(find.byKey(_closeButtonKey)).onPressed,
          isNotNull,
        );
        tester.widget<IconButton>(find.byKey(_closeButtonKey)).onPressed!();
        await tester.pump();
        expect(find.text(_warningText), findsOneWidget);
        expect(find.text(_capsuleText), findsOneWidget);
        await tester.pump(_fadeDuration);
        expect(find.text(_warningText), findsNothing);
        expect(find.text(_capsuleText), findsOneWidget);
      },
    );

    testWidgets('short search and edit keep the editor reachable',
        (tester) async {
      await _pumpLoadedChatPage(tester, _alternatingMessages(3));
      await tester.tap(find.byKey(const ValueKey('chat-more')));
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
      await tester.tap(find.text(l10n.chatSearchMessages).last);
      await tester.pumpAndSettle();
      await _edit(tester, last: false);
      await tester.pump();
      tester.view.physicalSize = const Size(350, 360);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.takeException(), isNull);
      expect(find.byKey(_closeButtonKey).hitTestable(), findsOneWidget);
      final editor = find.descendant(
          of: find.byType(ChatComposerWidget),
          matching: find.byType(TextField));
      await tester.ensureVisible(editor);
      await tester.pump();
      expect(editor.hitTestable(), findsOneWidget);
    });

    testWidgets(
      'short keyboard viewport keeps the localized warning and editor reachable',
      (tester) async {
        tester.view.physicalSize = const Size(360, 700);
        tester.view.devicePixelRatio = 1;
        tester.view.viewInsets = FakeViewPadding.zero;
        addTearDown(() {
          tester.view.viewInsets = FakeViewPadding.zero;
        });
        await tester.pumpWidget(
          createChatTestAppWithMessages(
            _alternatingMessages(3),
            locale: const Locale('fr', 'FR'),
            textScaleFactor: 1.5,
            configuredProvider: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        for (var frame = 0; frame < 12; frame++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.tap(find.byType(TextField).first);
        await tester.pumpAndSettle();
        expect(find.text('Fixture model'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _edit(tester, last: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final warning = AppLocalizations.of(
          tester.element(find.byType(ChatComposerWidget)),
        )!
            .chatEditWarning;
        expect(find.text(warning), findsOneWidget);

        // Resize the production page to a short phone viewport and open the
        // software keyboard while edit mode is active.
        tester.view.viewInsets = FakeViewPadding(
          bottom: 260 * tester.view.devicePixelRatio,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(tester.takeException(), isNull);
        expect(find.text(warning), findsOneWidget);
        final viewport = find.byKey(const Key('editWarningTextScrollView'));
        final visible = tester.getRect(viewport);
        expect(visible.bottom, lessThanOrEqualTo(440));
        expect(visible.height, greaterThan(0));
        expect(
            tester.getTopLeft(find.text(warning)).dy, closeTo(visible.top, 1));
        await expectLater(
          find.byType(ChatPage),
          matchesGoldenFile(
            'goldens/chat_page_edit_warning_fr_360x440_keyboard.png',
          ),
        );

        // The full warning can be taller than its pinned scroll viewport.
        final closeButton = find.byKey(_closeButtonKey);
        expect(tester.getRect(closeButton).bottom, lessThanOrEqualTo(440));
        expect(tester.widget<IconButton>(closeButton).onPressed, isNotNull);
        tester.widget<IconButton>(closeButton).onPressed!();
        await tester.pump(_fadeDuration);
        expect(find.text(warning), findsNothing);

        final editor = find.byType(TextField).first;
        await tester.ensureVisible(editor);
        expect(tester.getRect(editor).bottom, lessThanOrEqualTo(440));
        await tester.tap(editor);
        await tester.enterText(editor, 'modified text');
        await tester.pump();
        expect(tester.widget<TextField>(editor).focusNode!.hasFocus, isTrue);
        expect(tester.takeException(), isNull);

        // Hiding the keyboard restores the full conversation list while the
        // edit session and composer draft remain available.
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.view.physicalSize = const Size(360, 700);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Message 1 content'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('warning auto-dismisses after 2 seconds', (tester) async {
      await _pumpLoadedChatPage(tester, _alternatingMessages(3));

      await _edit(tester, last: false);
      await tester.pump();
      expect(find.text(_warningText), findsOneWidget);
      expect(find.text(_capsuleText), findsOneWidget);

      // The countdown starts after the fade-in completes (300ms fade-in +
      // 2s hold = 2.3s): at 2s the pill is still fully visible…
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(_warningText), findsOneWidget);
      // …then the countdown fires and the pill fades out.
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text(_warningText), findsNothing);
      expect(find.text(_capsuleText), findsOneWidget);
    });

    testWidgets('close button dismisses the warning immediately', (
      tester,
    ) async {
      await _pumpLoadedChatPage(tester, _alternatingMessages(3));

      await _edit(tester, last: false);
      await tester.pump();
      expect(find.text(_warningText), findsOneWidget);

      tester.widget<IconButton>(find.byKey(_closeButtonKey)).onPressed!();
      await tester.pump(_fadeDuration);
      expect(find.text(_warningText), findsNothing);
      expect(find.text(_capsuleText), findsOneWidget);

      // Nothing reappears when the would-be 2s window elapses.
      await tester.pump(const Duration(seconds: 2));
      expect(find.text(_warningText), findsNothing);
    });

    testWidgets(
      'editing the last user message (no newer messages) shows no warning',
      (tester) async {
        // user_4 is the last message — nothing below it can be lost.
        await _pumpLoadedChatPage(tester, _alternatingMessages(5));

        expect(find.text(_warningText), findsNothing);

        await _edit(tester, last: true);
        await tester.pump();

        expect(find.text(_warningText), findsNothing);
        expect(find.byKey(_closeButtonKey), findsNothing);
        expect(find.text(_capsuleText), findsOneWidget);
      },
    );

    testWidgets(
      'canceling edit mode after the warning auto-hides shows no warning',
      (tester) async {
        await _pumpLoadedChatPage(tester, _alternatingMessages(3));

        await _edit(tester, last: false);
        await tester.pump();
        expect(find.text(_warningText), findsOneWidget);

        // Let the warning auto-hide, then cancel via the edit row.
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text(_capsuleText), findsOneWidget);

        await tester.tap(_editCapsuleCloseButton());
        await tester.pump();
        expect(find.text(_capsuleText), findsNothing);
        expect(find.text(_warningText), findsNothing);

        // Nothing reappears when the would-be 2s window elapses.
        await tester.pump(const Duration(seconds: 2));
        expect(find.text(_warningText), findsNothing);
      },
    );

    testWidgets('no warning before any edit interaction', (tester) async {
      await _pumpLoadedChatPage(tester, _alternatingMessages(3));

      expect(find.text(_warningText), findsNothing);
      expect(find.byKey(_closeButtonKey), findsNothing);
    });
  });
}
