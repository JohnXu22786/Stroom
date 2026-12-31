import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

Widget _composerApp({
  required Brightness brightness,
  String initialText = '',
  Future<void> Function()? beforeConversationPersistForTesting,
}) => ProviderScope(
  overrides: [
    streamingConversationsProvider.overrideWith((ref) => const {}),
    conversationsProvider.overrideWith(
      (ref) => ConversationsNotifier(
        ref,
        beforeConversationPersistForTesting:
            beforeConversationPersistForTesting,
      ),
    ),
    activeConversationIdProvider.overrideWith(
      (ref) => 'refs-test-conversation',
    ),
    providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
  ],
  child: MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF6AA8E8),
        brightness: brightness,
      ),
    ),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: ChatComposerWidget(
          conversationId: 'refs-test-conversation',
          assistantId: 'assistant-test',
          skillIds: const [],
          initialDraftText: initialText,
          onSend: (text, attachments) async {},
          onStop: () {},
          onEnabledToolsChanged: (_) {},
          modelNames: const ['model-a'],
          selectedModelIndex: 0,
          onModelSelected: (_) {},
          mcpTools: const [],
        ),
      ),
    ),
  ),
);

void main() {
  const conversationId = 'refs-test-conversation';

  Future<void> seedConversation() async {
    SharedPreferences.setMockInitialValues({
      'conversations': jsonEncode([
        Conversation(
          id: conversationId,
          title: 'trace',
          messages: const [],
          draftText: 'old',
        ).toMap(),
      ]),
    });
  }

  Future<String> savedDraft() async {
    final prefs = await SharedPreferences.getInstance();
    final conversations = jsonDecode(prefs.getString('conversations')!) as List;
    return (conversations.single as Map)['draftText'] as String;
  }

  testWidgets('typing is durable at the 500ms idle deadline', (tester) async {
    await seedConversation();
    await tester.pumpWidget(
      _composerApp(brightness: Brightness.light, initialText: 'old'),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());
    await tester.enterText(find.byType(TextField).first, 'quick draft');
    await tester.pump(const Duration(milliseconds: 499));
    expect(await savedDraft(), 'old');

    await tester.pump(const Duration(milliseconds: 1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());
    expect(await savedDraft(), 'quick draft');
  });

  testWidgets('continuous typing saves at three seconds and then at idle', (
    tester,
  ) async {
    await seedConversation();
    await tester.pumpWidget(
      _composerApp(brightness: Brightness.light, initialText: 'old'),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());

    for (var edit = 1; edit <= 6; edit++) {
      await tester.enterText(find.byType(TextField).first, 'edit $edit');
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());
    expect(await savedDraft(), 'edit 6');

    await tester.enterText(find.byType(TextField).first, 'final edit');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());
    expect(await savedDraft(), 'final edit');
  });

  testWidgets('whole scope teardown persists typing before the debounce', (
    tester,
  ) async {
    await seedConversation();
    final app = (_composerApp(
      brightness: Brightness.light,
      initialText: 'old',
    ) as ProviderScope).child;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          streamingConversationsProvider.overrideWith((ref) => const {}),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: app,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'typing @person');
    await tester.pump(const Duration(milliseconds: 10));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );

    expect(await savedDraft(), 'typing @person');
  });

  testWidgets('background flush bypasses both pending debounce timers', (
    tester,
  ) async {
    await seedConversation();
    final app = (_composerApp(
      brightness: Brightness.light,
      initialText: 'old',
    ) as ProviderScope).child;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          streamingConversationsProvider.overrideWith((ref) => const {}),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: app,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'typing @person');
    await tester.pump(const Duration(milliseconds: 10));
    tester
        .state<ChatComposerWidgetState>(find.byType(ChatComposerWidget))
        .didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );

    expect(await savedDraft(), 'typing @person');
  });

  testWidgets('a delayed lifecycle save does not own later composer input', (
    tester,
  ) async {
    await seedConversation();
    final releaseWrite = Completer<void>();
    var delayNextWrite = false;
    final app = (_composerApp(
      brightness: Brightness.light,
      initialText: 'old',
      beforeConversationPersistForTesting: () async {
        if (!delayNextWrite) return;
        delayNextWrite = false;
        await releaseWrite.future;
      },
    ) as ProviderScope).child;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          streamingConversationsProvider.overrideWith((ref) => const {}),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: app,
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'first text');
    await tester.pump(const Duration(milliseconds: 10));
    final composer = tester.state<ChatComposerWidgetState>(
      find.byType(ChatComposerWidget),
    );
    delayNextWrite = true;
    composer.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();

    await tester.enterText(find.byType(TextField).first, 'latest text');
    await tester.pump(const Duration(milliseconds: 10));
    releaseWrite.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    composer.didChangeAppLifecycleState(AppLifecycleState.resumed);
    composer.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );

    expect(await savedDraft(), 'latest text');
  });

  testWidgets('page-only teardown persists the latest composer snapshot', (
    tester,
  ) async {
    await seedConversation();
    final app = (_composerApp(
      brightness: Brightness.light,
      initialText: 'old',
    ) as ProviderScope).child;
    final showComposer = ValueNotifier(true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          streamingConversationsProvider.overrideWith((ref) => const {}),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: ValueListenableBuilder<bool>(
          valueListenable: showComposer,
          builder: (_, visible, _) => visible ? app : const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'page draft @person');
    await tester.pump(const Duration(milliseconds: 10));

    showComposer.value = false;
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );

    expect(await savedDraft(), 'page draft @person');
    showComposer.dispose();
  });

  for (final teardown in ['page teardown', 'background']) {
    testWidgets('typing after importing an attachment survives $teardown', (
      tester,
    ) async {
      await seedConversation();
      final app = (_composerApp(
        brightness: Brightness.light,
        initialText: 'old',
      ) as ProviderScope).child;
      final showComposer = ValueNotifier(true);
      AttachmentStorage.saveFileOverrideForTesting = (fileName, bytes) async =>
          'attachments/$fileName';
      addTearDown(() {
        showComposer.dispose();
        AttachmentStorage.saveFileOverrideForTesting = null;
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            streamingConversationsProvider.overrideWith((ref) => const {}),
            activeConversationIdProvider.overrideWith((ref) => conversationId),
            providerEntriesProvider.overrideWith(
              (ref) => ProviderEntriesNotifier(),
            ),
          ],
          child: ValueListenableBuilder<bool>(
            valueListenable: showComposer,
            builder: (_, visible, _) => visible ? app : const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final composer = tester.state<ChatComposerWidgetState>(
        find.byType(ChatComposerWidget),
      );
      await composer.addPendingAttachmentForTesting(
        'imported.txt',
        Uint8List.fromList([1, 2, 3]),
      );
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'new text');
      await tester.pump(const Duration(milliseconds: 10));

      if (teardown == 'background') {
        composer.didChangeAppLifecycleState(AppLifecycleState.paused);
      } else {
        showComposer.value = false;
        await tester.pump();
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );

      final prefs = await SharedPreferences.getInstance();
      final saved =
          (jsonDecode(prefs.getString('conversations')!) as List).single as Map;
      expect(saved['draftText'], 'new text');
      expect(
        (saved['draftAttachments'] as List).single['fileName'],
        'imported.txt',
      );
    });
  }

  for (final newerDraft in ['newer provider draft', '']) {
    testWidgets(
      'background preserves newer provider draft ${newerDraft.isEmpty ? 'clear' : 'update'}',
      (tester) async {
        await seedConversation();
        final app = (_composerApp(
          brightness: Brightness.light,
          initialText: 'old',
        ) as ProviderScope).child;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              streamingConversationsProvider.overrideWith((ref) => const {}),
              activeConversationIdProvider.overrideWith(
                (ref) => conversationId,
              ),
              providerEntriesProvider.overrideWith(
                (ref) => ProviderEntriesNotifier(),
              ),
            ],
            child: app,
          ),
        );
        await tester.pumpAndSettle();
        final notifier = ProviderScope.containerOf(
          tester.element(find.byType(ChatComposerWidget)),
          listen: false,
        ).read(conversationsProvider.notifier);
        notifier.saveDraft(conversationId, newerDraft);
        tester
            .state<ChatComposerWidgetState>(find.byType(ChatComposerWidget))
            .didChangeAppLifecycleState(AppLifecycleState.paused);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );

        expect(await savedDraft(), newerDraft);
      },
    );
  }
}
