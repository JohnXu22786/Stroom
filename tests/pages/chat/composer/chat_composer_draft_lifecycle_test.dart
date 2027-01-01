import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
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

class _DelayedReadyConversationsNotifier extends ConversationsNotifier {
  _DelayedReadyConversationsNotifier(
    Ref ref,
    this.readyGate, {
    Future<void> Function()? beforePersist,
  }) : super(ref, beforeConversationPersistForTesting: beforePersist);

  final Future<void> readyGate;

  @override
  Future<void> get ready async {
    await readyGate;
    await super.ready;
  }
}

Widget _composerApp({
  required Brightness brightness,
  String initialText = '',
  Future<void> Function()? beforeConversationPersistForTesting,
  ValueListenable<bool>? showComposer,
}) =>
    ProviderScope(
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
        providerEntriesProvider
            .overrideWith((ref) => ProviderEntriesNotifier()),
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
            child: _ComposerVisibility(
              showComposer: showComposer,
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
      ),
    );

class _ComposerVisibility extends StatelessWidget {
  const _ComposerVisibility({required this.showComposer, required this.child});

  final ValueListenable<bool>? showComposer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final visible = showComposer;
    if (visible == null) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (context, show, _) => show ? child : const SizedBox.shrink(),
    );
  }
}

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

  testWidgets('continuous typing persists every three seconds for 30 seconds', (
    tester,
  ) async {
    await seedConversation();
    var writes = 0;
    await tester.pumpWidget(
      _composerApp(
        brightness: Brightness.light,
        initialText: 'old',
        beforeConversationPersistForTesting: () async => writes++,
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());
    writes = 0;
    Future<void> step(int milliseconds) async {
      await tester.pump(Duration(milliseconds: milliseconds));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }

    final field = find.byType(TextField).first;
    await tester.enterText(field, 'start');
    for (var edit = 1; edit <= 100; edit++) {
      await step(300);
      if (edit % 10 == 0) {
        expect(writes, edit ~/ 10);
        expect(await savedDraft(), '${edit - 1}');
      }
      await tester.enterText(field, '$edit');
    }
    await step(500);
    expect(writes, 11);
    expect(await savedDraft(), '100');
    final writesAtIdle = writes;
    await step(12000);
    expect(writes, writesAtIdle);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('composition cancels pending autosave until commit', (
    tester,
  ) async {
    await seedConversation();
    var writes = 0;
    await tester.pumpWidget(
      _composerApp(
        brightness: Brightness.light,
        initialText: 'old',
        beforeConversationPersistForTesting: () async => writes++,
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());
    writes = 0;

    await tester.enterText(find.byType(TextField).first, 'a');
    await tester.pump(const Duration(milliseconds: 300));
    void updateComposition(TextRange range) {
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'an',
          selection: const TextSelection.collapsed(offset: 2),
          composing: range,
        ),
      );
    }

    updateComposition(const TextRange(start: 1, end: 2));
    // A commit followed by another composition must not reset the ceiling.
    await tester.pump(const Duration(milliseconds: 1200));
    updateComposition(TextRange.empty);
    await tester.pump(const Duration(milliseconds: 200));
    updateComposition(const TextRange(start: 1, end: 2));
    await tester.pump(const Duration(milliseconds: 1400));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    expect(await savedDraft(), isNot('an'));

    // The maximum elapsed during composition. Commit is due right away.
    updateComposition(TextRange.empty);
    await tester.pump(Duration.zero);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());
    expect(await savedDraft(), 'an');
    expect(writes, 1);
  });

  for (final exitPath in ['background', 'teardown']) {
    testWidgets('composer $exitPath captures the active composition', (
      tester,
    ) async {
      await seedConversation();
      final showComposer = ValueNotifier(true);
      await tester.pumpWidget(
        _composerApp(
          brightness: Brightness.light,
          initialText: 'old',
          showComposer: showComposer,
        ),
      );
      await tester.pumpAndSettle();
      final notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatComposerWidget)),
        listen: false,
      ).read(conversationsProvider.notifier);
      await tester.runAsync(() => notifier.loadForTesting());

      await tester.enterText(find.byType(TextField).first, 'typed prefix');
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'typed prefix',
          selection: TextSelection.collapsed(offset: 12),
          composing: TextRange(start: 6, end: 12),
        ),
      );
      await tester.pump();
      if (exitPath == 'background') {
        tester
            .state<ChatComposerWidgetState>(find.byType(ChatComposerWidget))
            .didChangeAppLifecycleState(AppLifecycleState.paused);
      } else {
        showComposer.value = false;
        await tester.pump();
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
      await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());

      expect(await savedDraft(), 'typed prefix');
      showComposer.dispose();
    });
  }

  testWidgets('a ready wait cannot flush an edit canceled by edit mode', (
    tester,
  ) async {
    await seedConversation();
    final releaseReady = Completer<void>();
    var writes = 0;
    final editing = ValueNotifier(false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          streamingConversationsProvider.overrideWith((ref) => const {}),
          conversationsProvider.overrideWith(
            (ref) => _DelayedReadyConversationsNotifier(
              ref,
              releaseReady.future,
              beforePersist: () async => writes++,
            ),
          ),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: editing,
              builder: (context, isEditing, _) => ChatComposerWidget(
                conversationId: conversationId,
                assistantId: 'assistant-test',
                editingMessageId: isEditing ? 'message-1' : null,
                editingMessageText: isEditing ? 'sent text' : null,
                skillIds: const [],
                initialDraftText: 'old',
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
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);

    await tester.enterText(find.byType(TextField).first, 'cancel me');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    editing.value = true;
    await tester.pump();
    editing.value = false;
    await tester.pump();
    releaseReady.complete();
    await tester.runAsync(() => notifier.ready);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());

    expect(writes, 0);
    expect(await savedDraft(), 'old');
    editing.dispose();
  });

  testWidgets('a slow scheduled write is followed by the newest edit', (
    tester,
  ) async {
    await seedConversation();
    final writeStarted = Completer<void>();
    final releaseWrite = Completer<void>();
    var holdNextWrite = false;
    var writes = 0;
    await tester.pumpWidget(
      _composerApp(
        brightness: Brightness.light,
        initialText: 'old',
        beforeConversationPersistForTesting: () async {
          writes++;
          if (!holdNextWrite) return;
          holdNextWrite = false;
          writeStarted.complete();
          await releaseWrite.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());
    holdNextWrite = true;
    writes = 0;

    final field = find.byType(TextField).first;
    await tester.enterText(field, 'first edit');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(writeStarted.isCompleted, isTrue);
    await tester.enterText(field, 'latest edit');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    releaseWrite.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());
    expect(await savedDraft(), 'latest edit');
    expect(writes, 2);
  });

  testWidgets('a failed scheduled write gets one bounded retry', (
    tester,
  ) async {
    await seedConversation();
    var writes = 0;
    var failNextWrite = false;
    await tester.pumpWidget(
      _composerApp(
        brightness: Brightness.light,
        initialText: 'old',
        beforeConversationPersistForTesting: () async {
          writes++;
          if (failNextWrite) {
            failNextWrite = false;
            throw StateError('temporary write failure');
          }
        },
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());
    writes = 0;
    failNextWrite = true;

    await tester.enterText(find.byType(TextField).first, 'retry me');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());

    expect(writes, 2);
    expect(await savedDraft(), 'retry me');
  });

  testWidgets('a switch flushes a new conversation after the old write', (
    tester,
  ) async {
    const nextConversationId = 'next-conversation';
    SharedPreferences.setMockInitialValues({
      'conversations': jsonEncode([
        Conversation(
          id: conversationId,
          title: 'first',
          messages: const [],
          draftText: 'old',
        ).toMap(),
        Conversation(
          id: nextConversationId,
          title: 'second',
          messages: const [],
          draftText: '',
        ).toMap(),
      ]),
    });
    final writeStarted = Completer<void>();
    final releaseWrite = Completer<void>();
    var holdNextWrite = false;
    final selectedConversation = ValueNotifier(conversationId);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          streamingConversationsProvider.overrideWith((ref) => const {}),
          conversationsProvider.overrideWith(
            (ref) => ConversationsNotifier(
              ref,
              beforeConversationPersistForTesting: () async {
                if (!holdNextWrite) return;
                holdNextWrite = false;
                writeStarted.complete();
                await releaseWrite.future;
              },
            ),
          ),
          activeConversationIdProvider.overrideWith((ref) => conversationId),
          providerEntriesProvider.overrideWith(
            (ref) => ProviderEntriesNotifier(),
          ),
        ],
        child: MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: ValueListenableBuilder<String>(
              valueListenable: selectedConversation,
              builder: (context, conversationId, _) => ChatComposerWidget(
                conversationId: conversationId,
                assistantId: 'assistant-test',
                skillIds: const [],
                initialDraftText:
                    conversationId == nextConversationId ? '' : 'old',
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
      ),
    );
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(ChatComposerWidget)),
      listen: false,
    ).read(conversationsProvider.notifier);
    await tester.runAsync(() => notifier.loadForTesting());
    holdNextWrite = true;
    await tester.enterText(find.byType(TextField).first, 'first draft');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(writeStarted.isCompleted, isTrue);

    selectedConversation.value = nextConversationId;
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'second draft');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(
      notifier.currentConversations
          .singleWhere((conversation) => conversation.id == nextConversationId)
          .draftText,
      'second draft',
      reason: 'the new conversation save should be submitted while A is slow',
    );
    releaseWrite.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());

    final prefs = await SharedPreferences.getInstance();
    final conversations = jsonDecode(prefs.getString('conversations')!) as List;
    final second = conversations.cast<Map>().singleWhere(
          (conversation) => conversation['id'] == nextConversationId,
        );
    expect(second['draftText'], 'second draft');
    selectedConversation.dispose();
  });

  testWidgets(
    'a superseding provider clear wins over a pending composer save',
    (tester) async {
      await seedConversation();
      final writeStarted = Completer<void>();
      final releaseWrite = Completer<void>();
      var holdNextWrite = false;
      await tester.pumpWidget(
        _composerApp(
          brightness: Brightness.light,
          initialText: 'old',
          beforeConversationPersistForTesting: () async {
            if (!holdNextWrite) return;
            holdNextWrite = false;
            writeStarted.complete();
            await releaseWrite.future;
          },
        ),
      );
      await tester.pumpAndSettle();
      final notifier = ProviderScope.containerOf(
        tester.element(find.byType(ChatComposerWidget)),
        listen: false,
      ).read(conversationsProvider.notifier);
      await tester.runAsync(() => notifier.loadForTesting());
      holdNextWrite = true;

      final field = find.byType(TextField).first;
      await tester.enterText(field, 'first edit');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      expect(writeStarted.isCompleted, isTrue);

      await tester.enterText(field, 'stale composer edit');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      notifier.saveDraft(conversationId, '');
      releaseWrite.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      await tester.runAsync(() => notifier.waitForPersistenceQueueForTesting());

      expect(await savedDraft(), '');
    },
  );

  testWidgets('whole scope teardown persists typing before the debounce', (
    tester,
  ) async {
    await seedConversation();
    final app = (_composerApp(
      brightness: Brightness.light,
      initialText: 'old',
    ) as ProviderScope)
        .child;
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
    ) as ProviderScope)
        .child;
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
    ) as ProviderScope)
        .child;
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
    ) as ProviderScope)
        .child;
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
      ) as ProviderScope)
          .child;
      final showComposer = ValueNotifier(true);
      AttachmentStorage.saveFileOverrideForTesting =
          (fileName, bytes) async => 'attachments/$fileName';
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
        ) as ProviderScope)
            .child;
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
