import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' hide ChatMessage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/models/stroom_conversation.dart';
import 'package:stroom/models/tool_call.dart'
    show ToolCallData, ToolCallStatus, ToolDefinition;
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/message_search_page.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'chat_test_provider_entries.dart';
import 'package:stroom/services/chat_stream_manager.dart'
    show ChatStreamManager, StreamResult;
import 'package:stroom/services/conversation_repository.dart';
import 'package:stroom/services/conversation_record_adapter.dart';
import 'package:stroom/services/conversation_repository_memory.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/widgets/llm/tool_call_card.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';

import 'chat_page_test.dart' show createChatTestApp;

import 'package:stroom/l10n/app_localizations.dart';

/// Load-more indicator key — the widget must not exist in the tree at all
/// while no pagination load is running (an indeterminate
/// CircularProgressIndicator keeps animating as long as it is mounted).
const loadMoreIndicatorKey = ValueKey('chat-load-more-indicator');

const noMoreMessagesText = '没有更多内容了';

class _PagedEditDocumentsPathProvider extends PathProviderPlatform {
  _PagedEditDocumentsPathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

List<ChatMessage> _msgs(int count) {
  return [
    for (var i = 0; i < count; i++)
      ChatMessage(
        id: 'm$i',
        role: i.isEven ? 'user' : 'assistant',
        content: 'Message $i content',
        createdAt: DateTime(2025, 1, 1).add(Duration(hours: i)),
      ),
  ];
}

/// Pumps the chat page with a conversation of [messageCount] messages and
/// settles the initial positioning pass.
Future<ProviderContainer> pumpConversation(
  WidgetTester tester, {
  required int messageCount,
}) async {
  await tester.pumpWidget(createChatTestApp());
  await tester.pump();

  final ctx = tester.element(find.byType(ChatPage));
  final container = ProviderScope.containerOf(ctx);
  container.read(conversationsProvider.notifier).state = [
    Conversation.fromMap({
      'id': 'test-conv-id',
      'title': 'Test Conversation',
      'createdAt': DateTime(2025, 1, 1).toIso8601String(),
      'updatedAt': DateTime(2025, 1, 1).toIso8601String(),
      'messages': _msgs(messageCount).map((m) => m.toMap()).toList(),
      'isPinned': false,
      'sortOrder': 0,
    }),
  ];
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  return container;
}

/// Drags the chat list far down so it reaches the very top (which triggers
/// the library's onEndReached / load-more path). Two pumps are needed: the
/// library's scroll anchoring awaits a layout pass before it calls
/// onEndReached, so the load (and its indicator) only materialize one frame
/// after the drag.
Future<void> dragToTop(WidgetTester tester) async {
  await tester.drag(find.byType(ChatPage), const Offset(0, 6000));
  await tester.pump();
  await tester.pump();
}

/// Lets the library's post-pagination scroll anchoring converge: it jumps
/// to the anchor message, then corrects the offset over the next few frames
/// as the sliver's extent estimate settles. Without these frames the
/// correction can still be running when the next drag starts.
Future<void> settleAnchor(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

class _CompletingStreamManager extends ChatStreamManager {
  _CompletingStreamManager({
    this.onSuccess,
    this.beforeSuccess,
    this.returnError = false,
  }) : super(null);

  final receivedHistories = <List<ChatMessage>>[];
  final receivedConversationIds = <String>[];
  final Future<void> Function(String, List<ChatMessage>)? onSuccess;
  final Future<void> Function()? beforeSuccess;
  final bool returnError;

  @override
  void activateConversation(String convId) {}

  @override
  Future<StreamResult> startStreaming({
    required String text,
    required String convId,
    required List<ChatMessage> history,
    List<ChatMessage>? requestHistoryOverride,
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    Map<String, String>? customParamValues,
    List<ToolDefinition> tools = const [],
    bool reasoning = false,
    String reasoningEffort = 'medium',
    Map<String, String> reasoningParamValues = const {},
    String? selectedAccountId,
    String? streamingMsgId,
    Assistant? assistant,
    ProviderEntriesState? entriesStateOverride,
  }) async {
    await beforeSuccess?.call();
    receivedConversationIds.add(convId);
    receivedHistories.add(
      List<ChatMessage>.from(requestHistoryOverride ?? history),
    );
    final reply = ChatMessage(
      id: streamingMsgId ?? 'assistant-after-send',
      role: 'assistant',
      content: returnError ? 'Replacement failed' : 'Reply',
      createdAt: DateTime(2026),
      isError: returnError,
    );
    final resultHistory = [...(historyOnSuccess ?? history), reply];
    if (!returnError) await onSuccess?.call(convId, resultHistory);
    return StreamResult(
      history: resultHistory,
      assistantMessage: reply,
      fullReply: reply.content,
    );
  }
}

class _SearchStreamManager extends ChatStreamManager {
  _SearchStreamManager(this._history) : super(null);

  final List<ChatMessage> _history;

  @override
  bool isStreamingFor(String convId) => convId == 'code-search';

  @override
  String? streamingMsgIdFor(String convId) =>
      convId == 'code-search' ? _history.last.id : null;

  @override
  String fullReplyFor(String convId) =>
      convId == 'code-search' ? _history.last.content : '';

  @override
  List<ChatMessage> historyFor(String convId) =>
      convId == 'code-search' ? _history : const [];

  @override
  List<String> reasoningSectionsFor(String convId) => const [];

  @override
  List<String> textChunksFor(String convId) => const [];

  @override
  List<ToolCallData> toolCallsFor(String convId) => const [];

  @override
  List<int> toolCallRoundStartsFor(String convId) => const [];

  @override
  bool hasFirstTokenFor(String convId) => false;

  @override
  String reasoningBufferFor(String convId) => '';

  @override
  void activateConversation(String convId) {}
}

class _ToggleFailingMessageMemoryRepository
    extends MemoryConversationRepository {
  bool failMessageReads = false;
  int messageReadCount = 0;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) {
    messageReadCount++;
    if (failMessageReads) throw StateError('simulated message read failure');
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

class _FailingFullHistoryMemoryRepository extends MemoryConversationRepository {
  bool failFullHistoryReads = false;
  int fullHistoryReadCount = 0;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) {
    if (failFullHistoryReads && limit == 100 && ++fullHistoryReadCount == 1) {
      throw StateError('simulated full-history read failure');
    }
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

class _FailingCompleteSnapshotMemoryRepository
    extends MemoryConversationRepository {
  int completeSnapshotFailuresRemaining = 0;

  @override
  Future<void> applySnapshotChanges({
    required List<ConversationRepositoryChange> changes,
    required List<String> conversationOrder,
    required List<String> deleteConversationIds,
  }) {
    if (completeSnapshotFailuresRemaining > 0 &&
        changes.any((change) => change.deleteMessageIds.isNotEmpty)) {
      completeSnapshotFailuresRemaining--;
      throw StateError('simulated complete replacement persistence failure');
    }
    return super.applySnapshotChanges(
      changes: changes,
      conversationOrder: conversationOrder,
      deleteConversationIds: deleteConversationIds,
    );
  }
}

class _DeferredConversationPageMemoryRepository
    extends MemoryConversationRepository {
  String deferredOldConversationId = 'switch-old';
  bool deferOldConversationPage = false;
  bool deferNewConversationPage = false;
  int deferredOldOffset = 5;
  int deferredOldLimit = 20;
  final oldPageStarted = Completer<void>();
  final pendingOldPage = Completer<List<StroomMessage>>();
  final newPageStarted = Completer<void>();
  final pendingNewPage = Completer<List<StroomMessage>>();

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) {
    if (deferOldConversationPage &&
        conversationId == deferredOldConversationId &&
        offset == deferredOldOffset &&
        limit == deferredOldLimit) {
      if (!oldPageStarted.isCompleted) oldPageStarted.complete();
      return pendingOldPage.future;
    }
    if (deferNewConversationPage && conversationId == 'switch-new') {
      if (!newPageStarted.isCompleted) newPageStarted.complete();
      return pendingNewPage.future;
    }
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

class _DelayedRemoveChatController extends InMemoryChatController {
  final firstRemovalStarted = Completer<void>();
  final finishFirstRemoval = Completer<void>();

  @override
  Future<void> removeMessage(Message message, {bool animated = true}) async {
    if (!firstRemovalStarted.isCompleted) {
      firstRemovalStarted.complete();
      await finishFirstRemoval.future;
    }
    await super.removeMessage(message, animated: animated);
  }
}

Future<bool> removeMessagesWhilePageOwned({
  required dynamic controller,
  required List<Message> messages,
  required bool Function() isPageOwner,
}) async {
  for (final message in messages) {
    if (!isPageOwner()) return false;
    await controller.removeMessage(message);
  }
  return isPageOwner();
}

void main() {
  setUp(() {
    // Markdown rendering wraps blocks in VisibilityDetector; its default
    // 500ms debounce timer would remain pending at test teardown.
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval = const Duration(
      milliseconds: 500,
    );
  });

  group('ChatPage load-more indicator', () {
    test(
      'stream completion stops removing messages after the page changes',
      () async {
        final controller = _DelayedRemoveChatController();
        final messages = [
          Message.text(
            id: 'latest',
            authorId: 'user',
            text: 'Latest',
            createdAt: DateTime(2026),
          ),
        ];
        await controller.setMessages(messages);
        var pageIsCurrent = true;

        final cleanup = removeMessagesWhilePageOwned(
          controller: controller,
          messages: messages,
          isPageOwner: () => pageIsCurrent,
        );
        await controller.firstRemovalStarted.future;
        pageIsCurrent = false;
        controller.finishFirstRemoval.complete();

        expect(await cleanup, isFalse);
        expect(controller.messages, isEmpty);
        controller.dispose();
      },
    );

    testWidgets('current conversation search finds paged-out messages', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'paged-search',
      });
      final repository = _ToggleFailingMessageMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'paged-search',
          'title': 'Paged search',
          'messages': [
            for (var index = 0; index < 240; index++)
              ChatMessage(
                id: 's$index',
                role: index.isEven ? 'user' : 'assistant',
                content: index == 0
                    ? 'needle exists only in earliest page'
                    : 'Message $index content',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      final manager = _CompletingStreamManager();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith((ref) => manager),
            activeConversationIdProvider.overrideWith((ref) => 'paged-search'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'needle');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('1/1'), findsOneWidget);
      final chat = tester.widget<Chat>(find.byType(Chat));
      expect(
        chat.chatController.messages.map((message) => message.id),
        contains('s0'),
      );
      await tester.enterText(find.byType(TextField).last, 'hello');
      await tester.pump();
      final sendButton = tester
          .widgetList<IconButton>(
            find.widgetWithIcon(IconButton, Icons.send_rounded),
          )
          .firstWhere((button) => button.onPressed != null);
      await tester.tap(find.byWidget(sendButton));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final readsAfterSend = repository.messageReadCount;
      await dragToTop(tester);
      expect(find.byKey(loadMoreIndicatorKey), findsNothing);
      expect(repository.messageReadCount, readsAfterSend);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('current search refreshes history after conversation reload', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'search-refresh',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'search-refresh',
          'title': 'Search refresh',
          'messages': [
            for (var index = 0; index < 60; index++)
              ChatMessage(
                id: 'old$index',
                role: index.isEven ? 'user' : 'assistant',
                content: index == 50
                    ? 'needle is in the original history'
                    : 'Original message $index',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith(
              (ref) => 'search-refresh',
            ),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );

      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'needle');
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('1/1'), findsOneWidget);

      await container.read(conversationsProvider.notifier).updateMessages(
        'search-refresh',
        [
          for (var index = 0; index < 61; index++)
            ChatMessage(
              id: 'new$index',
              role: index.isEven ? 'user' : 'assistant',
              content: 'Replacement message $index',
              createdAt: DateTime(2025, 2, 1).add(Duration(hours: index)),
            ),
        ],
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('1/1'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('new query cancels a pending old-match scroll', (tester) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'search-scroll-cancel',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'search-scroll-cancel',
          'title': 'Search scroll cancellation',
          'messages': [
            for (var index = 0; index < 60; index++)
              ChatMessage(
                id: 'cancel$index',
                role: index.isEven ? 'user' : 'assistant',
                content: index == 0
                    ? 'needle is in the oldest message'
                    : 'Message $index',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith(
              (ref) => 'search-scroll-cancel',
            ),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'needle');

      final scrollable = find
          .descendant(of: find.byType(Chat), matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      final initialOffset = position.pixels;
      var oldMatchNavigationStarted = false;
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        final chat = tester.widget<Chat>(find.byType(Chat));
        if (chat.chatController.messages.any(
              (message) => message.id == 'cancel0',
            ) &&
            (position.pixels - initialOffset).abs() > 20) {
          oldMatchNavigationStarted = true;
          break;
        }
      }
      expect(oldMatchNavigationStarted, isTrue);
      expect(
        tester
            .widget<Chat>(find.byType(Chat))
            .chatController
            .messages
            .map((message) => message.id),
        contains('cancel0'),
      );

      await tester.enterText(find.byType(TextField).first, 'not-present');
      await tester.pump();
      final offsetAfterQueryChange = position.pixels;
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(position.pixels, closeTo(offsetAfterQueryChange, 1));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('global search navigates to code-only assistant matches', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'code-search',
      });
      final repository = _ToggleFailingMessageMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'code-search',
          'title': 'Code Search Conversation',
          'messages': [
            for (var index = 0; index < 80; index++)
              ChatMessage(
                id: 'code-search-$index',
                role: index == 60 ? 'assistant' : 'user',
                content: index == 60
                    ? '```dart\nneedle-code-only\n```'
                    : index == 70
                        ? 'Newer plain text needle-code-only match'
                        : 'Ordinary message $index',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith((ref) => 'code-search'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.tap(find.text('所有对话'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('全局消息搜索'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(MessageSearchPage),
          matching: find.byType(TextField),
        ),
        'needle-code-only',
      );
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Code Search Conversation'), findsOneWidget);

      await tester.tap(find.text('Code Search Conversation'));
      final target = find.descendant(
        of: find.byType(Chat),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CodeBlockSourceView &&
              widget.code.contains('needle-code-only'),
        ),
      );
      var targetVisible = tester.any(target);
      for (var attempt = 0; attempt < 120 && !targetVisible; attempt++) {
        await tester.pump(const Duration(milliseconds: 16));
        targetVisible = tester.any(target);
      }

      final chat = tester.widget<Chat>(find.byType(Chat));
      expect(
        chat.chatController.messages.map((message) => message.id),
        contains('code-search-60'),
      );
      expect(
        find.text('1/2'),
        findsOneWidget,
        reason: 'returning from a global result resumes current-chat search',
      );
      expect(target, findsOneWidget);
      expect(
        tester.getRect(target).overlaps(tester.getRect(find.byType(Chat))),
        isTrue,
      );
      final currentSearchField = find.byType(TextField).first;
      await tester.enterText(currentSearchField, '');
      await tester.pump();
      await tester.enterText(currentSearchField, 'needle-code-only');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final chatAfterNextMatch = tester.widget<Chat>(find.byType(Chat));
      expect(
        chatAfterNextMatch.chatController.messages.map((message) => message.id),
        contains('code-search-60'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('retry keeps the selected code-only global search target', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'retry-code-search',
      });
      final repository = _FailingFullHistoryMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'retry-code-search',
          'title': 'Retry Code Search',
          'messages': [
            for (var index = 0; index < 80; index++)
              ChatMessage(
                id: 'retry-code-search-$index',
                role: index == 60 ? 'assistant' : 'user',
                content: index == 60
                    ? '```dart\nretry-code-target\n```'
                    : 'Ordinary message $index',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith(
              (ref) => 'retry-code-search',
            ),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.tap(find.text('所有对话'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.enterText(
        find.descendant(
          of: find.byType(MessageSearchPage),
          matching: find.byType(TextField),
        ),
        'retry-code-target',
      );
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Retry Code Search'), findsOneWidget);

      repository.failFullHistoryReads = true;
      final globalSearchField = find.descendant(
        of: find.byType(MessageSearchPage),
        matching: find.byType(TextField),
      );
      await tester.enterText(globalSearchField, '');
      await tester.pump();
      await tester.enterText(globalSearchField, 'retry-code-target');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('搜索失败'), findsOneWidget);

      repository.failFullHistoryReads = false;
      await tester.tap(find.byTooltip('重试搜索'));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Retry Code Search'), findsOneWidget);
      await tester.tap(find.text('Retry Code Search'));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      final chat = tester.widget<Chat>(find.byType(Chat));
      expect(
        chat.chatController.messages.map((message) => message.id),
        contains('retry-code-search-60'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('current conversation search can retry repository failures', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'search-retry',
      });
      final repository = _ToggleFailingMessageMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'search-retry',
          'title': 'Search retry',
          'messages': [
            for (var index = 0; index < 80; index++)
              ChatMessage(
                id: index == 0 ? 'retry-message' : 'retry-message-$index',
                role: 'user',
                content: index == 0
                    ? 'needle after recovery'
                    : 'Ordinary message $index',
                createdAt: DateTime(2025).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith((ref) => 'search-retry'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      repository.failMessageReads = true;
      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'needle');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('1/1'), findsNothing);
      repository.failMessageReads = false;
      final localSearchField = find.byType(TextField).first;
      await tester.enterText(localSearchField, '');
      await tester.pump();
      await tester.enterText(localSearchField, 'needle');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('1/1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('closing global search clears its pending message target', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'stale-search-target',
      });
      final repository = _FailingFullHistoryMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'stale-search-target',
          'title': 'Stale Search Target',
          'messages': [
            for (var index = 0; index < 80; index++)
              ChatMessage(
                id: 'stale-search-$index',
                role: index == 0 ? 'assistant' : 'user',
                content: index == 0
                    ? '```dart\nneedle-code-only\n```'
                    : 'Ordinary message $index',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith(
              (ref) => 'stale-search-target',
            ),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.tap(find.text('所有对话'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.enterText(
        find.descendant(
          of: find.byType(MessageSearchPage),
          matching: find.byType(TextField),
        ),
        'needle-code-only',
      );
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      repository.failFullHistoryReads = true;
      await tester.tap(find.text('Stale Search Target'));
      // Advance frames without advancing the 250 ms local-search debounce.
      for (var i = 0; i < 8; i++) {
        await tester.pump();
      }
      expect(find.byTooltip('关闭搜索'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.search_off));
      await tester.pump();
      repository.failFullHistoryReads = false;
      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, 'needle-code-only');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final staleTarget = find.descendant(
        of: find.byType(Chat),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is SelectableText &&
              (widget.data?.contains('needle-code-only') ?? false),
        ),
      );
      expect(staleTarget, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('closing search cancels pending repository lookup', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'search-close',
      });
      final repository = _ToggleFailingMessageMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'search-close',
          'title': 'Search close',
          'messages': [
            ChatMessage(
              id: 'search-close-message',
              role: 'user',
              content: 'needle',
              createdAt: DateTime(2025),
            ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            activeConversationIdProvider.overrideWith((ref) => 'search-close'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      repository.messageReadCount = 0;

      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'needle');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.search_off));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(repository.messageReadCount, 0);
      expect(find.byTooltip('关闭搜索'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('current conversation search follows a conversation switch', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'search-old',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'search-old',
          'title': 'Old conversation',
          'messages': [
            ChatMessage(
              id: 'old-message',
              role: 'user',
              content: 'needle from old conversation; needle again',
              createdAt: DateTime(2025),
            ).toMap(),
          ],
        }),
      );
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'new-conversation',
          'title': 'New conversation',
          'messages': [
            ChatMessage(
              id: 'new-message',
              role: 'user',
              content: 'needle from new conversation',
              createdAt: DateTime(2025),
            ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          chatStreamManagerProvider.overrideWith((ref) {
            return _CompletingStreamManager();
          }),
          activeConversationIdProvider.overrideWith((ref) => 'search-old'),
          providerEntriesProvider.overrideWith((ref) {
            return ProviderEntriesNotifier();
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).ready;
      await container
          .read(conversationsProvider.notifier)
          .loadMessages('new-conversation');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.byTooltip('搜索消息'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'needle');
      await tester.pump(const Duration(milliseconds: 300));

      container.read(activeConversationIdProvider.notifier).state =
          'new-conversation';
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('搜索失败'), findsNothing);
      expect(find.text('1/1'), findsOneWidget);
      final chat = tester.widget<Chat>(find.byType(Chat));
      expect(
        chat.chatController.messages.map((message) => message.id),
        contains('new-message'),
      );
      expect(
        chat.chatController.messages.map((message) => message.id),
        isNot(contains('old-message')),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('paged edit surfaces a full-history read failure', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'paged-edit-read-failure',
      });
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _FailingFullHistoryMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'paged-edit-read-failure',
          'title': 'Paged edit read failure',
          'messages': [
            for (var index = 0; index < 45; index++)
              ChatMessage(
                id: 'read-failure-$index',
                role: index == 10 ? 'user' : 'assistant',
                content: 'Message $index content',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      final manager = _CompletingStreamManager();
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          chatStreamManagerProvider.overrideWith((ref) => manager),
          activeConversationIdProvider.overrideWith(
            (ref) => 'paged-edit-read-failure',
          ),
          assistantProvider.overrideWith((ref) => AssistantsNotifier()),
          providerEntriesProvider
              .overrideWith((ref) => ChatTestProviderEntries()),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      expect(
        await notifier.loadMessagesAroundMessage(
          'paged-edit-read-failure',
          'read-failure-10',
        ),
        isTrue,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      repository.failFullHistoryReads = true;
      await tester.tap(find.byTooltip('编辑'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'Edited message');
      await tester.pump();
      final sendButton = tester
          .widgetList<IconButton>(
            find.widgetWithIcon(IconButton, Icons.send_rounded),
          )
          .firstWhere((button) => button.onPressed != null);
      await tester.tap(find.byWidget(sendButton));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(repository.fullHistoryReadCount, 1);
      expect(manager.receivedHistories, isEmpty);
      expect(find.text('发送失败'), findsOneWidget);
      final persistedIds = (await repository.getMessages(
        'paged-edit-read-failure',
      ))
          .map((message) => message.id)
          .toSet();
      expect(persistedIds, contains('read-failure-44'));
      final chat = tester.widget<Chat>(find.byType(Chat));
      expect(
        chat.chatController.messages.map((message) => message.id),
        contains('read-failure-10'),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'editing a paged message sends its full prior context',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'paged-edit',
        });
        tester.view.physicalSize = const Size(800, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'paged-edit',
            'title': 'Paged edit',
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 'e$index',
                  role: index == 30 ? 'user' : 'assistant',
                  content: 'Message $index content',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);
        late final ProviderContainer container;
        final manager = _CompletingStreamManager(
          onSuccess: (conversationId, messages) => container
              .read(conversationsProvider.notifier)
              .updateMessages(conversationId, messages),
        );
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith((ref) => manager),
            activeConversationIdProvider.overrideWith((ref) => 'paged-edit'),
            assistantProvider.overrideWith((ref) => AssistantsNotifier()),
            providerEntriesProvider
                .overrideWith((ref) => ChatTestProviderEntries()),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.ready;
        expect(
          await notifier.loadMessagesAroundMessage('paged-edit', 'e30'),
          isTrue,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byTooltip('编辑'));
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Edited message');
        await tester.pump();
        final sendButton = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.send_rounded),
            )
            .firstWhere((button) => button.onPressed != null);
        await tester.tap(find.byWidget(sendButton));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(manager.receivedHistories, hasLength(1));
        expect(manager.receivedHistories.single.first.id, 'e0');
        expect(manager.receivedHistories.single, hasLength(31));
        expect(manager.receivedHistories.single.last.content, 'Edited message');
        final persistedMessages = await repository.getMessages('paged-edit');
        final persistedIds = persistedMessages.map((message) => message.id);
        // The edited turn replaces the original message and truncates later
        // turns from the complete persisted history.
        expect(persistedIds, isNot(contains('e30')));
        expect(persistedIds, isNot(contains('e31')));
        expect(persistedIds, isNot(contains('e44')));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'failed edit of a paged message preserves complete repository history',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'paged-edit-failure',
        });
        tester.view.physicalSize = const Size(800, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'paged-edit-failure',
            'title': 'Paged edit failure',
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 'f$index',
                  role: index == 10 ? 'user' : 'assistant',
                  content: 'Message $index content',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);
        final manager = _CompletingStreamManager(returnError: true);
        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith((ref) => manager),
            activeConversationIdProvider.overrideWith(
              (ref) => 'paged-edit-failure',
            ),
            assistantProvider.overrideWith((ref) => AssistantsNotifier()),
            providerEntriesProvider
                .overrideWith((ref) => ChatTestProviderEntries()),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.ready;
        expect(
          await notifier.loadMessagesAroundMessage('paged-edit-failure', 'f10'),
          isTrue,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byTooltip('编辑'));
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Edited message');
        await tester.pump();
        final sendButton = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.send_rounded),
            )
            .firstWhere((button) => button.onPressed != null);
        await tester.tap(find.byWidget(sendButton));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        final persistedIds = (await repository.getMessages(
          'paged-edit-failure',
        ))
            .map((message) => message.id)
            .toSet();
        expect(persistedIds, contains('f10'));
        expect(persistedIds, contains('f44'));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'failed replacement and rollback writes preserve the old transcript',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'paged-edit-save-failure',
        });
        tester.view.physicalSize = const Size(800, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = _FailingCompleteSnapshotMemoryRepository();
        await repository.initialize();
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'paged-edit-save-failure',
            'title': 'Paged edit persistence failure',
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 's$index',
                  role: index == 10 ? 'user' : 'assistant',
                  content: 'Message $index content',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);
        late final ProviderContainer container;
        final manager = _CompletingStreamManager(
          onSuccess: (conversationId, messages) async {
            await container
                .read(conversationsProvider.notifier)
                .updateMessages(conversationId, messages);
            repository.completeSnapshotFailuresRemaining = 2;
          },
        );
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith((ref) => manager),
            activeConversationIdProvider.overrideWith(
              (ref) => 'paged-edit-save-failure',
            ),
            assistantProvider.overrideWith((ref) => AssistantsNotifier()),
            providerEntriesProvider
                .overrideWith((ref) => ChatTestProviderEntries()),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.ready;
        expect(
          await notifier.loadMessagesAroundMessage(
            'paged-edit-save-failure',
            's10',
          ),
          isTrue,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byTooltip('编辑'));
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Edited message');
        await tester.pump();
        final sendButton = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.send_rounded),
            )
            .firstWhere((button) => button.onPressed != null);
        await tester.tap(find.byWidget(sendButton));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        final persistedMessages = await repository.getMessages(
          'paged-edit-save-failure',
        );
        final persistedIds =
            persistedMessages.map((message) => message.id).toSet();
        expect(
          persistedIds,
          containsAll([for (var index = 0; index < 45; index++) 's$index']),
        );
        expect(
          persistedMessages
              .firstWhere((message) => message.id == 's10')
              .content
              .first
              .data['text'],
          'Message 10 content',
        );
        expect(
          await notifier.loadMessagesAroundMessage(
            'paged-edit-save-failure',
            's30',
          ),
          isTrue,
        );
        expect(
          await notifier.updateMessages(
            'paged-edit-save-failure',
            List<ChatMessage>.from(notifier.state.single.messages),
          ),
          isTrue,
        );
        final idsAfterLaterPageSave = (await repository.getMessages(
          'paged-edit-save-failure',
        ))
            .map((message) => message.id)
            .toSet();
        expect(
          idsAfterLaterPageSave,
          containsAll([for (var index = 0; index < 45; index++) 's$index']),
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'failed edit persistence does not mutate the newly active conversation',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'switch-old',
        });
        tester.view.physicalSize = const Size(800, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = _FailingCompleteSnapshotMemoryRepository();
        await repository.initialize();
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'switch-old',
            'title': 'Old conversation',
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 'switch-old-$index',
                  role: index == 10 ? 'user' : 'assistant',
                  content: 'Old message $index',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
          }),
        );
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'switch-new',
            'title': 'New conversation',
            'messages': [
              ChatMessage(
                id: 'switch-new-message',
                role: 'user',
                content: 'New conversation remains visible',
                createdAt: DateTime(2025, 1, 1),
              ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);
        final streamStarted = Completer<void>();
        final finishStream = Completer<void>();
        late final ProviderContainer container;
        final manager = _CompletingStreamManager(
          beforeSuccess: () async {
            if (!streamStarted.isCompleted) streamStarted.complete();
            await finishStream.future;
          },
          onSuccess: (conversationId, messages) async {
            await container
                .read(conversationsProvider.notifier)
                .updateMessages(conversationId, messages);
            repository.completeSnapshotFailuresRemaining = 2;
          },
        );
        container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith((ref) => manager),
            activeConversationIdProvider.overrideWith((ref) => 'switch-old'),
            assistantProvider.overrideWith((ref) => AssistantsNotifier()),
            providerEntriesProvider
                .overrideWith((ref) => ChatTestProviderEntries()),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.ready;
        expect(
          await notifier.loadMessagesAroundMessage(
            'switch-old',
            'switch-old-10',
          ),
          isTrue,
        );
        await notifier.loadMessages('switch-new');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await tester.tap(find.byTooltip('编辑'));
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'Edited old turn');
        await tester.pump();
        final sendButton = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.send_rounded),
            )
            .firstWhere((button) => button.onPressed != null);
        await tester.tap(find.byWidget(sendButton));
        await tester.pump();
        await streamStarted.future;

        container.read(activeConversationIdProvider.notifier).state =
            'switch-new';
        await tester.pump();
        finishStream.complete();
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final visibleIds = tester
            .widget<Chat>(find.byType(Chat))
            .chatController
            .messages
            .map((message) => message.id)
            .toSet();
        expect(visibleIds, contains('switch-new-message'));
        expect(visibleIds, isNot(contains('switch-old-10')));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'failed edit journal barrier does not poison a later paged save',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'paged-edit-journal-failure',
        });
        final storageDirectory = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('paged_edit_journal_failure_'),
        ))!;
        addTearDown(
          () => tester.runAsync(() => storageDirectory.delete(recursive: true)),
        );
        final originalPathProvider = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _PagedEditDocumentsPathProvider(
          storageDirectory.path,
        );
        AppStorage.resetCache();
        addTearDown(() {
          PathProviderPlatform.instance = originalPathProvider;
          AppStorage.resetCache();
        });
        final repository = MemoryConversationRepository();
        await repository.initialize();
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'paged-edit-journal-failure',
            'title': 'Paged edit journal failure',
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 'j$index',
                  role: index == 10 ? 'user' : 'assistant',
                  content: 'Message $index content',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);
        final journalPath = p.join(
          storageDirectory.path,
          'conversation_stream_checkpoints.jsonl',
        );
        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.ready;
        expect(
          await notifier.loadMessagesAroundMessage(
            'paged-edit-journal-failure',
            'j10',
          ),
          isTrue,
        );
        await tester.runAsync(
          () => notifier.updateMessagesPeriodically(
            'paged-edit-journal-failure',
            checkpoint: {
              'conversationId': 'paged-edit-journal-failure',
              'messageId': 'j11',
              'createdAt': DateTime(2025, 1, 1).toIso8601String(),
              'textDeltas': const [],
              'reasoningDeltas': const [],
              'toolCalls': const [],
              'toolCallRoundStarts': const [],
              'historyMessages': const [],
            },
          ),
        );
        final journalFile = File(journalPath);
        expect(await tester.runAsync(() => journalFile.exists()), isTrue);
        await tester.runAsync(() => journalFile.rename('$journalPath.saved'));
        await tester.runAsync(() => Directory(journalPath).create());
        final completeHistory = await tester.runAsync(
          () =>
              notifier.loadFullMessagesForContext('paged-edit-journal-failure'),
        );
        final journalWriteFailed = await tester.runAsync(() async {
          try {
            await notifier.updateMessagesFromCompleteSnapshot(
              'paged-edit-journal-failure',
              completeHistory!.where((message) => message.id != 'j11').toList(),
            );
            return false;
          } catch (_) {
            return true;
          }
        });
        expect(journalWriteFailed, isTrue);
        final persistedIds = (await repository.getMessages(
          'paged-edit-journal-failure',
        ))
            .map((message) => message.id)
            .toSet();
        expect(
          persistedIds,
          containsAll([for (var index = 0; index < 45; index++) 'j$index']),
        );
        expect(
          notifier.state.single.messages.map((message) => message.id),
          contains('j11'),
        );
        await tester.runAsync(() async {
          await Directory(journalPath).delete();
          await File('$journalPath.saved').rename(journalPath);
        });
        final subsequentSaveSucceeded = await tester.runAsync(
          () => notifier.updateMessages(
            'paged-edit-journal-failure',
            List<ChatMessage>.from(notifier.state.single.messages),
          ),
        );
        expect(subsequentSaveSucceeded, isTrue);
        final messagesAfterSubsequentSave = await repository.getMessages(
          'paged-edit-journal-failure',
        );
        expect(
          messagesAfterSubsequentSave.map((message) => message.id),
          containsAll([for (var index = 0; index < 45; index++) 'j$index']),
        );
      },
    );

    testWidgets(
      'retry after opening a long conversation retains full context',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'paged-retry',
        });
        tester.view.physicalSize = const Size(800, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = MemoryConversationRepository();
        await repository.initialize();
        await repository.importConversation(
          StroomConversation(
            id: 'paged-retry',
            title: 'Paged retry',
            messages: [
              for (var index = 0; index < 45; index++)
                StroomMessage(
                  id: 'r$index',
                  role: index == 25 ? 'assistant' : 'user',
                  sequence: index,
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                  content: [StroomContentPart.text('Message $index content')],
                ),
            ],
          ),
        );
        addTearDown(repository.close);
        final manager = _CompletingStreamManager();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              conversationRepositoryProvider.overrideWithValue(repository),
              chatStreamManagerProvider.overrideWith((ref) => manager),
              activeConversationIdProvider.overrideWith((ref) => 'paged-retry'),
              providerEntriesProvider.overrideWith((ref) {
                return ProviderEntriesNotifier();
              }),
            ],
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ChatPage(),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        final retryButtons = find.byIcon(Icons.refresh);
        expect(retryButtons, findsWidgets);
        await tester.tap(retryButtons.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.text('确定'));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        expect(manager.receivedHistories, hasLength(1));
        expect(manager.receivedHistories.single.first.id, 'r0');
        expect(manager.receivedHistories.single, hasLength(25));
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('retry waits for an in-flight older repository page', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'retry-in-flight-page',
      });
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _DeferredConversationPageMemoryRepository()
        ..deferredOldConversationId = 'retry-in-flight-page'
        ..deferOldConversationPage = true;
      final messages = [
        for (var index = 0; index < 45; index++)
          StroomMessage(
            id: 'r$index',
            role: index == 25 ? 'assistant' : 'user',
            sequence: index,
            createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
            content: [StroomContentPart.text('Message $index content')],
          ),
      ];
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'retry-in-flight-page',
          title: 'Retry with an in-flight page',
          messages: messages,
        ),
      );
      addTearDown(repository.close);
      final manager = _CompletingStreamManager();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith((ref) => manager),
            activeConversationIdProvider.overrideWith(
              (ref) => 'retry-in-flight-page',
            ),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ChatPage(),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await dragToTop(tester);
      await repository.oldPageStarted.future;
      expect(find.byKey(loadMoreIndicatorKey), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('确定'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(manager.receivedHistories, isEmpty);

      repository.deferOldConversationPage = false;
      repository.pendingOldPage.complete(messages.sublist(5, 25));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(manager.receivedHistories, hasLength(1));
      expect(manager.receivedHistories.single.first.id, 'r0');
      expect(manager.receivedHistories.single, hasLength(25));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('retry stops if the active conversation changes during load', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'retry-old',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        StroomConversation(
          id: 'retry-old',
          title: 'Old retry conversation',
          messages: [
            for (var index = 0; index < 45; index++)
              StroomMessage(
                id: 'old-r$index',
                role: index == 44 ? 'assistant' : 'user',
                sequence: index,
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                content: [StroomContentPart.text('Old message $index')],
              ),
          ],
        ),
      );
      await repository.importConversation(
        StroomConversation(
          id: 'retry-new',
          title: 'New retry conversation',
          messages: [
            StroomMessage(
              id: 'new-r0',
              role: 'user',
              sequence: 0,
              createdAt: DateTime(2025),
              content: [StroomContentPart.text('New conversation message')],
            ),
          ],
        ),
      );
      addTearDown(repository.close);
      final managerStarted = Completer<void>();
      final finishManager = Completer<void>();
      final manager = _CompletingStreamManager(
        onSuccess: (_, __) async {
          if (!managerStarted.isCompleted) managerStarted.complete();
          await finishManager.future;
        },
      );
      final container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          chatStreamManagerProvider.overrideWith((ref) => manager),
          activeConversationIdProvider.overrideWith((ref) => 'retry-old'),
          providerEntriesProvider.overrideWith((ref) {
            return ProviderEntriesNotifier();
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).ready;
      await container
          .read(conversationsProvider.notifier)
          .loadMessages('retry-new');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Material(child: ChatPage()),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.byIcon(Icons.refresh).first);
      await tester.pump();
      await tester.tap(find.text('确定'));
      await tester.pump();
      // Drive the fake-async widget test until the retry reaches the stream
      // manager. Never await an unresolved repository future here: no
      // repository read is part of this retry path, and such an await blocks
      // the tester from pumping the work that would resolve it.
      for (var i = 0; i < 10 && !managerStarted.isCompleted; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(managerStarted.isCompleted, isTrue);

      container.read(activeConversationIdProvider.notifier).state = 'retry-new';
      finishManager.complete();
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(manager.receivedConversationIds, ['retry-old']);
      expect(manager.receivedHistories, hasLength(1));
      final chat = tester.widget<Chat>(find.byType(Chat));
      expect(chat.chatController.messages.map((message) => message.id), [
        'new-r0',
      ]);
      expect(await repository.countMessages(conversationId: 'retry-old'), 45);
      expect(await repository.countMessages(conversationId: 'retry-new'), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'older page is discarded when the active conversation changes during delay',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'switch-old',
        });
        final repository = MemoryConversationRepository();
        await repository.initialize();
        addTearDown(repository.close);

        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith(
              (ref) => _CompletingStreamManager(),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'switch-old'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
        );
        addTearDown(container.dispose);
        await container.read(conversationsProvider.notifier).ready;
        container.read(conversationsProvider.notifier).state = [
          for (final conversationId in ['switch-old', 'switch-new'])
            Conversation.fromMap({
              'id': conversationId,
              'title': conversationId == 'switch-old'
                  ? 'Old paged conversation'
                  : 'New conversation',
              'createdAt': DateTime(2025).toIso8601String(),
              'updatedAt': DateTime(2025).toIso8601String(),
              'messages': conversationId == 'switch-old'
                  ? [
                      for (var index = 0; index < 45; index++)
                        ChatMessage(
                          id: 'switch-old-$index',
                          role: 'user',
                          content: index == 10
                              ? 'Old page only marker'
                              : 'Old page message $index',
                          createdAt: DateTime(
                            2025,
                            1,
                            1,
                          ).add(Duration(hours: index)),
                        ).toMap(),
                    ]
                  : [
                      ChatMessage(
                        id: 'switch-new-0',
                        role: 'user',
                        content: 'New conversation marker',
                        createdAt: DateTime(2025),
                      ).toMap(),
                    ],
              'isPinned': false,
              'sortOrder': conversationId == 'switch-old' ? 0 : 1,
            }),
        ];
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Material(child: ChatPage()),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        await dragToTop(tester);
        expect(find.byKey(loadMoreIndicatorKey), findsOneWidget);

        container.read(activeConversationIdProvider.notifier).state =
            'switch-new';
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final chat = tester.widget<Chat>(find.byType(Chat));
        expect(
          chat.chatController.messages.map((message) => message.id),
          isNot(contains('switch-old-10')),
        );
        expect(find.text('New conversation marker'), findsOneWidget);
        expect(find.text('Old page only marker'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'stream completion clears the loading state of a cancelled older page',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_conversation_id': 'stream-page',
        });
        final repository = MemoryConversationRepository();
        await repository.initialize();
        await repository.importConversation(
          ConversationRecordAdapter.fromLegacyMap({
            'id': 'stream-page',
            'title': 'Stream page conversation',
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 'stream-page-$index',
                  role: index.isEven ? 'user' : 'assistant',
                  content: 'Stream page message $index',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
          }),
        );
        addTearDown(repository.close);

        final container = ProviderContainer(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith(
              (ref) => _CompletingStreamManager(),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'stream-page'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
        );
        addTearDown(container.dispose);
        await container.read(conversationsProvider.notifier).ready;
        // The repository-backed provider initially exposes only its latest
        // message window. Seed the page's complete history explicitly so the
        // first drag can load one older batch and the next drag can start a
        // genuinely in-flight older-page load.
        container.read(conversationsProvider.notifier).state = [
          Conversation.fromMap({
            'id': 'stream-page',
            'title': 'Stream page conversation',
            'createdAt': DateTime(2025).toIso8601String(),
            'updatedAt': DateTime(2025).toIso8601String(),
            'messages': [
              for (var index = 0; index < 45; index++)
                ChatMessage(
                  id: 'stream-page-$index',
                  role: index.isEven ? 'user' : 'assistant',
                  content: 'Stream page message $index',
                  createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                ).toMap(),
            ],
            'isPinned': false,
            'sortOrder': 0,
          }),
        ];
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Material(child: ChatPage()),
            ),
          ),
        );
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        final initiallyVisibleIds = tester
            .widget<Chat>(find.byType(Chat))
            .chatController
            .messages
            .map((message) => message.id)
            .toList();
        expect(initiallyVisibleIds, [
          for (var index = 25; index < 45; index++) 'stream-page-$index',
        ]);
        await dragToTop(tester);
        await tester.pump(const Duration(milliseconds: 600));
        await settleAnchor(tester);
        final baselineIds = tester
            .widget<Chat>(find.byType(Chat))
            .chatController
            .messages
            .map((message) => message.id)
            .toList();
        expect(baselineIds, [
          for (var index = 5; index < 45; index++) 'stream-page-$index',
        ]);
        expect(find.byKey(loadMoreIndicatorKey), findsNothing);
        await dragToTop(tester);
        expect(find.byKey(loadMoreIndicatorKey), findsOneWidget);
        // Older pages come from the in-memory history; hold the real load in
        // flight inside its minimum-display delay instead of waiting for a
        // repository read that pagination never performs.
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(loadMoreIndicatorKey), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'hello');
        await tester.pump();
        final sendButton = tester
            .widgetList<IconButton>(
              find.widgetWithIcon(IconButton, Icons.send_rounded),
            )
            .firstWhere((button) => button.onPressed != null);
        await tester.tap(find.byWidget(sendButton));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          if (find.byKey(loadMoreIndicatorKey).evaluate().isEmpty) break;
        }

        expect(find.byKey(loadMoreIndicatorKey), findsNothing);
        final messageIdsAfterStream = tester
            .widget<Chat>(find.byType(Chat))
            .chatController
            .messages
            .map((message) => message.id)
            .toList();
        expect(messageIdsAfterStream, hasLength(baselineIds.length + 2));
        for (var index = 0; index < 5; index++) {
          expect(messageIdsAfterStream, isNot(contains('stream-page-$index')));
        }

        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byKey(loadMoreIndicatorKey), findsNothing);
        expect(
          tester
              .widget<Chat>(find.byType(Chat))
              .chatController
              .messages
              .map((message) => message.id),
          orderedEquals(messageIdsAfterStream),
          reason: 'the cancelled older page must not be inserted later',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('sending after loading an older page does not duplicate it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'paged-send',
      });
      final repository = MemoryConversationRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'paged-send',
          'title': 'Paged send',
          'messages': [
            for (var index = 0; index < 45; index++)
              ChatMessage(
                id: 'm$index',
                role: index == 5 || index == 6
                    ? 'assistant'
                    : index.isEven
                        ? 'user'
                        : 'assistant',
                content: index == 6
                    ? 'Repeated paged text'
                    : 'Message $index content',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
                reasoningSections:
                    index == 5 ? ['Reasoning for paged message'] : null,
                toolCalls: index == 5
                    ? [
                        ToolCallData(
                          id: 'call-$index',
                          name: 'web_search',
                          arguments: const {'query': 'paged history'},
                          status: ToolCallStatus.completed,
                          result: 'Paged result',
                        ),
                      ]
                    : null,
                toolCallRoundStarts: index == 5 ? const [0] : null,
                blocks: index == 6
                    ? const [TextBlock(text: 'Repeated paged text')]
                    : null,
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationRepositoryProvider.overrideWithValue(repository),
            chatStreamManagerProvider.overrideWith(
              (ref) => _CompletingStreamManager(),
            ),
            activeConversationIdProvider.overrideWith((ref) => 'paged-send'),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: const MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ChatPage(),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await dragToTop(tester);
      await tester.pump(const Duration(milliseconds: 600));
      await settleAnchor(tester);
      var chat = tester.widget<Chat>(find.byType(Chat));
      expect(chat.chatController.messages.map((message) => message.id), [
        for (var i = 5; i < 45; i++) 'm$i',
      ]);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      final pagedConversation = container.read(conversationsProvider).single;
      expect(pagedConversation.messages.map((message) => message.id), [
        for (var i = 5; i < 45; i++) 'm$i',
      ]);
      expect(
        container
            .read(conversationsProvider.notifier)
            .hasEarlierRepositoryMessages('paged-send'),
        isTrue,
      );
      final loadedPageMessage = pagedConversation.messages.singleWhere(
        (message) => message.id == 'm5',
      );
      expect(loadedPageMessage.toolCalls?.single.name, 'web_search');
      await dragToTop(tester);
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      expect(find.byType(ToolCallCard), findsOneWidget);
      expect(find.text('Message 5 content'), findsOneWidget);
      expect(
        container
            .read(conversationsProvider.notifier)
            .hasEarlierRepositoryMessages('paged-send'),
        isFalse,
      );

      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();
      final sendButtons = tester
          .widgetList<IconButton>(
            find.widgetWithIcon(IconButton, Icons.send_rounded),
          )
          .where((button) => button.onPressed != null);
      await tester.tap(find.byWidget(sendButtons.first));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      chat = tester.widget<Chat>(find.byType(Chat));
      final latestWindowIds =
          chat.chatController.messages.map((message) => message.id).toList();
      // The loaded page and sent response must not introduce duplicate rows.
      expect(latestWindowIds.toSet(), hasLength(latestWindowIds.length));

      await dragToTop(tester);
      await tester.pump(const Duration(milliseconds: 600));
      chat = tester.widget<Chat>(find.byType(Chat));
      final pagedIds =
          chat.chatController.messages.map((message) => message.id).toList();
      expect(pagedIds.toSet(), hasLength(pagedIds.length));
      expect(pagedIds, contains('m6'));
      expect(pagedIds, contains('m25'));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('sending from the latest page includes the full transcript', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'active_conversation_id': 'paged-send-full-context',
      });
      final repository = _ToggleFailingMessageMemoryRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'paged-send-full-context',
          'title': 'Paged send full context',
          'messages': [
            for (var index = 0; index < 45; index++)
              ChatMessage(
                id: 'm$index',
                role: index.isEven ? 'user' : 'assistant',
                content: 'Message $index content',
                createdAt: DateTime(2025, 1, 1).add(Duration(hours: index)),
              ).toMap(),
          ],
        }),
      );
      addTearDown(repository.close);
      late final ProviderContainer container;
      final manager = _CompletingStreamManager(
        onSuccess: (conversationId, messages) async {
          await container
              .read(conversationsProvider.notifier)
              .updateMessages(conversationId, messages);
        },
      );
      container = ProviderContainer(
        overrides: [
          conversationRepositoryProvider.overrideWithValue(repository),
          chatStreamManagerProvider.overrideWith((ref) => manager),
          activeConversationIdProvider.overrideWith(
            (ref) => 'paged-send-full-context',
          ),
          providerEntriesProvider.overrideWith((ref) {
            return ProviderEntriesNotifier();
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).ready;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ChatPage(),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final initialChat = tester.widget<Chat>(find.byType(Chat));
      expect(initialChat.chatController.messages, hasLength(20));
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pump();
      final sendButton = tester
          .widgetList<IconButton>(
            find.widgetWithIcon(IconButton, Icons.send_rounded),
          )
          .firstWhere((button) => button.onPressed != null);
      await tester.tap(find.byWidget(sendButton));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(manager.receivedHistories, hasLength(1));
      expect(manager.receivedHistories.single, hasLength(46));
      expect(manager.receivedHistories.single.first.id, 'm0');
      expect(manager.receivedHistories.single[44].id, 'm44');
      expect(manager.receivedHistories.single.last.content, 'hello');
      final readsAfterSend = repository.messageReadCount;
      for (var page = 0; page < 2; page++) {
        await dragToTop(tester);
        await tester.pump(const Duration(milliseconds: 600));
        await settleAnchor(tester);
      }
      final pagedIds = tester
          .widget<Chat>(find.byType(Chat))
          .chatController
          .messages
          .map((message) => message.id)
          .toList();
      expect(pagedIds, contains('m0'));
      expect(pagedIds, contains('m44'));
      expect(pagedIds.toSet(), hasLength(pagedIds.length));
      await dragToTop(tester);
      expect(find.byKey(loadMoreIndicatorKey), findsNothing);
      expect(repository.messageReadCount, readsAfterSend);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'spinner exists only while actually loading and is removed from the '
      'tree when the load ends',
      (tester) async {
        await pumpConversation(tester, messageCount: 35);

        // Idle: the indicator must not be in the widget tree at all, so its
        // animation cannot run while it is not displayed.
        expect(
          find.byKey(loadMoreIndicatorKey),
          findsNothing,
          reason: 'no pagination load running -> no spinner in the tree',
        );

        // Scroll to the top: the first page of older messages loads.
        await dragToTop(tester);
        expect(
          find.byKey(loadMoreIndicatorKey),
          findsOneWidget,
          reason: 'spinner must show while the older-messages load runs',
        );

        // The load itself is instantaneous; only the minimum display window
        // keeps the spinner alive. It must still be up 250ms later...
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.byKey(loadMoreIndicatorKey),
          findsOneWidget,
          reason: 'spinner must stay visible at least 500ms after the '
              'load finished',
        );

        // ...and must be gone once the minimum display window has passed.
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.byKey(loadMoreIndicatorKey),
          findsNothing,
          reason: 'spinner is removed from the tree when the load ends',
        );
        final chat = tester.widget<Chat>(find.byType(Chat));
        expect(
          chat.chatController.messages.length,
          35,
          reason: 'the older-messages page was inserted after the '
              'minimum display window',
        );

        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
        'no-more-content hint appears only after reaching the top with '
        'nothing left to load', (tester) async {
      await pumpConversation(tester, messageCount: 35);

      // First pass to the top: a page of older messages is still available,
      // so the hint must not appear.
      await dragToTop(tester);
      await tester.pump(const Duration(milliseconds: 600));
      // Let the library's anchor scroll corrections settle before the next
      // drag (the fake clock skips the 500ms minimum display in one frame,
      // so those frame-based corrections have not run yet).
      await settleAnchor(tester);
      expect(
        find.text(noMoreMessagesText),
        findsNothing,
        reason: 'no hint while older pages remain',
      );

      // Second pass to the top: everything is loaded now, so the hint
      // appears above the first message.
      await dragToTop(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.text(noMoreMessagesText),
        findsOneWidget,
        reason: 'hint appears at the top when there is no more content',
      );

      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
      'no hint while scrolling mid-list in a fully loaded conversation',
      (tester) async {
        // 15 messages < one page: everything is loaded, but the content is
        // tall enough to scroll.
        await pumpConversation(tester, messageCount: 15);

        // A short upward drag that stays mid-list must not arm the hint
        // (the UserScrollNotification path is gated on being near the top).
        await tester.drag(find.byType(ChatPage), const Offset(0, 100));
        await tester.pump();
        await tester.pump();
        expect(
          find.text(noMoreMessagesText),
          findsNothing,
          reason: 'mid-list upward drag must not show the hint',
        );

        // Reaching the actual top does.
        await tester.drag(find.byType(ChatPage), const Offset(0, 6000));
        await tester.pump();
        await tester.pump();
        expect(
          find.text(noMoreMessagesText),
          findsOneWidget,
          reason: 'reaching the top of a fully loaded conversation shows '
              'the hint',
        );

        await tester.pumpWidget(const SizedBox());
      },
    );

    testWidgets(
        'short conversation: no hint on entry; hint appears only after '
        'the user pulls at the top', (tester) async {
      // Fewer messages than one page: everything is loaded from the start,
      // so reaching the top means "no more content" — but only after the
      // user actually reaches it, not on entry.
      await pumpConversation(tester, messageCount: 5);
      expect(
        find.text(noMoreMessagesText),
        findsNothing,
        reason: 'no hint on entry, before any user scroll',
      );

      // The list cannot scroll (all content fits), so the user's pull at
      // the top produces no pixel change — the UserScrollNotification path
      // must surface the hint.
      await tester.drag(find.byType(ChatPage), const Offset(0, 200));
      await tester.pump();
      await tester.pump();
      expect(
        find.text(noMoreMessagesText),
        findsOneWidget,
        reason: 'pull at the top of a fully-loaded conversation shows '
            'the hint',
      );

      await tester.pumpWidget(const SizedBox());
    });
  });
}
