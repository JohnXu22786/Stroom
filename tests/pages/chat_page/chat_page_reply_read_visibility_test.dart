import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart' show ToolDefinition;
import 'package:stroom/pages/chat/chat_types.dart' show isStreamingProvider;
import 'package:stroom/pages/assistant_selection_page.dart'
    show ChatTabVisibility, RootRouteVisibility, rootRouteObserver;
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/home_page.dart' show AppPage, selectedPageProvider;
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/notification_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_stream_manager.dart'
    show ChatStreamManager, StreamResult;
import 'package:stroom/widgets/chat_conversation_state.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _ControlledStreamManager extends ChatStreamManager {
  Ref? ref;
  Completer<StreamResult>? _pending;
  List<ChatMessage> _history = [];
  String? _conversationId;
  String? _messageId;
  String? completedMessageId;

  _ControlledStreamManager() : super(null);

  void attachRef(Ref ref) => this.ref = ref;

  @override
  bool isStreamingFor(String convId) => _conversationId == convId;

  @override
  String? streamingMsgIdFor(String convId) =>
      _conversationId == convId ? _messageId : null;

  @override
  List<ChatMessage> historyFor(String convId) =>
      _conversationId == convId ? List.unmodifiable(_history) : const [];

  @override
  Future<StreamResult> startStreaming({
    required String text,
    required String convId,
    required List<ChatMessage> history,
    List<ChatMessage>? requestHistoryOverride,
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    List<ToolDefinition> tools = const [],
    List<String> manualSkillIds = const [],
    Map<String, String> manualSkillNames = const {},
    Set<String>? authorizedSkillIds,
    String skillPrompt = '',
    bool reasoning = false,
    String reasoningEffort = 'medium',
    Map<String, String> reasoningParamValues = const {},
    String? streamingMsgId,
    Assistant? assistant,
    Map<String, String>? customParamValues,
    ProviderEntriesState? entriesStateOverride,
    String? selectedAccountId,
    bool userInitiated = false,
  }) {
    _conversationId = convId;
    _messageId = streamingMsgId;
    _history = List<ChatMessage>.from(history);
    _pending = Completer<StreamResult>();
    final streaming = ref!.read(streamingConversationsProvider);
    ref!.read(streamingConversationsProvider.notifier).state = {
      ...streaming,
      convId,
    };
    ref!.read(isStreamingProvider(convId).notifier).state = true;
    ref!.read(streamingMsgIdProvider(convId).notifier).state = streamingMsgId;
    ref!.read(streamingTextSectionsProvider(convId).notifier).state = [''];
    ref!.read(streamingReasoningSectionsProvider(convId).notifier).state = [];
    ref!.read(streamingToolCallsProvider(convId).notifier).state = [];
    ref!.read(streamingToolCallRoundStartsProvider(convId).notifier).state = [];
    return _pending!.future;
  }

  Future<void> finish({
    bool cancelled = false,
    bool includeReply = true,
    Future<void>? cleanup,
    Future<void>? checkpoint,
    Attachment? image,
    bool reasoningOnly = false,
  }) async {
    final convId = _conversationId!;
    final message = includeReply
        ? ChatMessage(
            id: _messageId!,
            role: 'assistant',
            content: image == null && !reasoningOnly ? 'Reply' : '',
            reasoningSections: reasoningOnly ? ['Thinking'] : null,
            attachments: image == null ? const [] : [image],
            isError: cancelled,
          )
        : null;
    completedMessageId = message?.id;
    final history = message == null ? _history : [..._history, message];
    var seen = false;
    if (checkpoint != null) {
      ref!.read(finishingReplyProvider(convId).notifier).state = (
        messageId: message!.id,
        hasText: message.content.isNotEmpty,
        acknowledge: () {
          seen = true;
        },
      );
      await checkpoint;
    }
    await ref!
        .read(conversationsProvider.notifier)
        .updateMessages(convId, history);
    if (cleanup != null) await cleanup;
    if (seen) {
      ref!
          .read(conversationsProvider.notifier)
          .markReplyRead(convId, messageId: message!.id);
    }
    ref!.read(finishingReplyProvider(convId).notifier).state = null;
    _conversationId = null;
    _messageId = null;
    ref!.read(streamingConversationsProvider.notifier).state = {
      ...ref!.read(streamingConversationsProvider),
    }..remove(convId);
    _pending!.complete(
      StreamResult(
        history: history,
        assistantMessage: message,
        fullReply: message?.content,
        textSections: message == null ? const [] : [message.content],
        cancelled: cancelled,
      ),
    );
  }
}

class _TopicSelector extends StatelessWidget {
  const _TopicSelector();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            key: const ValueKey('open-chat'),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ChatPage())),
            child: const Text('Open chat'),
          ),
        ),
      );
}

class _NestedChatHost extends StatelessWidget {
  const _NestedChatHost();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Column(
          children: [
            TextButton(
              key: const ValueKey('open-root-route'),
              onPressed: () => Navigator.of(context, rootNavigator: true).push(
                MaterialPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('Root route')),
                ),
              ),
              child: const Text('Open root route'),
            ),
            const Expanded(
              child: Navigator(
                onGenerateInitialRoutes: _initialChatRoute,
                onGenerateRoute: _chatRoute,
              ),
            ),
          ],
        ),
      );

  static List<Route<void>> _initialChatRoute(
    NavigatorState navigator,
    String initialRoute,
  ) =>
      [MaterialPageRoute<void>(builder: (_) => const ChatPage())];

  static Route<void> _chatRoute(RouteSettings settings) =>
      MaterialPageRoute<void>(builder: (_) => const ChatPage());
}

class _TabVisibilityController extends StatefulWidget {
  const _TabVisibilityController({required this.child});

  final Widget child;

  @override
  State<_TabVisibilityController> createState() =>
      _TabVisibilityControllerState();
}

class _TabVisibilityControllerState extends State<_TabVisibilityController> {
  bool _chatVisible = true;

  void setChatVisible(bool visible) => setState(() => _chatVisible = visible);

  @override
  Widget build(BuildContext context) => ChatTabVisibility(
        isVisible: _chatVisible,
        child: widget.child,
      );
}

const _conversationId = 'visibility-test';
Conversation _conversation({String? lastReadMessageId = 'a-old'}) =>
    Conversation(
      id: _conversationId,
      title: 'Visibility test',
      messages: [
        ChatMessage(id: 'a-old', role: 'assistant', content: 'Old reply')
      ],
      lastReadMessageId: lastReadMessageId,
      isManuallyUnread: true,
    );

Widget _buildTestApp(
  _ControlledStreamManager manager, {
  String? lastReadMessageId = 'a-old',
  Widget home = const _TopicSelector(),
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      chatStreamManagerProvider.overrideWith((ref) {
        manager.attachRef(ref);
        return manager;
      }),
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [
          _conversation(lastReadMessageId: lastReadMessageId),
        ];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => _conversationId),
      selectedPageProvider.overrideWith((ref) => AppPage.chat),
      providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
    ],
    child: _TabVisibilityController(
      child: MaterialApp(
        navigatorObservers: [rootRouteObserver],
        locale: Locale('en', 'US'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    ),
  );
}

Future<void> _startReply(
  WidgetTester tester, {
  bool chatAlreadyOpen = false,
}) async {
  if (!chatAlreadyOpen) {
    await tester.tap(find.byKey(const ValueKey('open-chat')));
  }
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.enterText(find.byType(TextField), 'Question');
  await tester.pump();
  final sendButtons = tester
      .widgetList<IconButton>(
        find.widgetWithIcon(IconButton, Icons.arrow_upward_rounded),
      )
      .where((button) => button.onPressed != null)
      .toList();
  expect(sendButtons, isNotEmpty);
  await tester.tap(find.byWidget(sendButtons.first));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final lifecycleState = binding.lifecycleState;
    if (lifecycleState != AppLifecycleState.resumed) {
      if (lifecycleState == AppLifecycleState.hidden ||
          lifecycleState == AppLifecycleState.paused) {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      }
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval = const Duration(
      milliseconds: 500,
    );
  });

  testWidgets('a blurred reply stays unread until the preview closes',
      (tester) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final rail = find
        .byWidgetPredicate((w) =>
            w is InkWell &&
            w.key is ValueKey<String> &&
            (w.key as ValueKey<String>).value.startsWith('rail-'))
        .first;
    final press = await tester.startGesture(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsOneWidget);
    await manager.finish();
    await tester.pumpAndSettle();
    String? lastRead() =>
        scope.read(conversationsProvider).single.lastReadMessageId;
    expect(lastRead(), isNot(manager.completedMessageId));
    await press.up();
    await tester.pumpAndSettle();
    // Touch previews stay pinned after release until the overlay is dismissed.
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(lastRead(), isNot(manager.completedMessageId));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    expect(lastRead(), manager.completedMessageId);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final switchTopic in [false, true]) {
    testWidgets(
        'a reply behind the drawer stays unread until revealed (switch: $switchTopic)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final manager = _ControlledStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      await _startReply(tester);
      final scope =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(Drawer), findsOneWidget);
      await manager.finish();
      await tester.pumpAndSettle();
      String? lastRead() => scope
          .read(conversationsProvider)
          .singleWhere((c) => c.id == _conversationId)
          .lastReadMessageId;
      expect(lastRead(), isNot(manager.completedMessageId));
      if (switchTopic) {
        await tester.tap(find.descendant(
            of: find.byType(Drawer),
            matching: find.byIcon(CupertinoIcons.square_pencil)));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      if (switchTopic) {
        expect(
            scope.read(activeConversationIdProvider), isNot(_conversationId));
        expect(lastRead(), isNot(manager.completedMessageId));
      } else {
        expect(lastRead(), manager.completedMessageId);
      }
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('marks a completed reply read while the chat route is visible', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);

    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final conversation = container.read(conversationsProvider).single;
    expect(conversation.lastReadMessageId, manager.completedMessageId);
    expect(conversation.isManuallyUnread, isTrue);
  });

  testWidgets('backgrounding clears chat visibility until the route resumes', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await tester.tap(find.byKey(const ValueKey('open-chat')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(
      container.read(visibleChatConversationIdsProvider),
      contains(_conversationId),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

    expect(
      container.read(visibleChatConversationIdsProvider),
      isNot(contains(_conversationId)),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();

    expect(
      container.read(visibleChatConversationIdsProvider),
      contains(_conversationId),
    );
  });

  for (final (reasoningOnly, beforeSave) in [
    (false, false),
    (true, false),
    (false, true)
  ]) {
    testWidgets(
        'returning to topics during ${beforeSave ? "checkpoint" : "cleanup"} keeps a visible ${reasoningOnly ? "reasoning" : "text"} reply read',
        (tester) async {
      final manager = _ControlledStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('open-chat'))),
      );
      container
          .read(conversationsProvider.notifier)
          .selectConversation(_conversationId);
      await _startReply(tester);

      if (reasoningOnly) {
        container
            .read(streamingReasoningSectionsProvider(_conversationId).notifier)
            .state = ['Thinking', ''];
      } else {
        container
            .read(streamingTextSectionsProvider(_conversationId).notifier)
            .state = ['Reply'];
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      if (!reasoningOnly) {
        expect(find.textContaining('Reply', findRichText: true), findsWidgets);
      }
      final cleanup = Completer<void>();
      final finishing = manager.finish(
        checkpoint: beforeSave ? cleanup.future : null,
        cleanup: beforeSave ? null : cleanup.future,
        reasoningOnly: reasoningOnly,
      );
      await tester.pump();
      expect(
          container.read(conversationsProvider).single.messages.last.id,
          beforeSave
              ? isNot(manager.completedMessageId)
              : manager.completedMessageId);
      Navigator.of(tester.element(find.byType(ChatPage))).pop();
      await tester.pumpAndSettle();
      cleanup.complete();
      await finishing;
      await tester.pump();

      final conversation = container.read(conversationsProvider).single;
      expect(conversation.isManuallyUnread, isFalse);
      expect(conversation.isUnread(isRunning: false), isFalse);
      expect(conversation.lastReadMessageId, manager.completedMessageId);
    });
  }

  testWidgets(
      'leaving before a buffered image reaches the bubble keeps it unread',
      (tester) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final cleanup = Completer<void>();
    final finishing = manager.finish(
      cleanup: cleanup.future,
      image: Attachment(
        fileName: 'reply.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'generated-image',
        storagePath: '/tmp/reply.png',
        fileSize: 2048,
      ),
    );
    await tester.pump();
    expect(
        container.read(conversationsProvider).single.messages.last.attachments,
        hasLength(1));
    Navigator.of(tester.element(find.byType(ChatPage))).pop();
    await tester.pumpAndSettle();
    cleanup.complete();
    await finishing;
    await tester.pump();
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');
  });

  testWidgets('partial and cancelled replies never advance the read marker',
      (tester) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final partial = ChatMessage(
      id: manager.streamingMsgIdFor(_conversationId)!,
      role: 'assistant',
      content: 'Partial reply',
      isStreaming: true,
    );
    await container.read(conversationsProvider.notifier).updateMessages(
      _conversationId,
      [...manager.historyFor(_conversationId), partial],
    );
    await tester.pump();
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');

    await manager.finish(cancelled: true);
    await tester.pumpAndSettle();
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');
  });

  testWidgets('keeps a reply unread under a root navigator route', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(
      _buildTestApp(
        manager,
        home: const RootRouteVisibility(child: _NestedChatHost()),
      ),
    );
    await _startReply(tester, chatAlreadyOpen: true);

    await tester.tap(find.byKey(const ValueKey('open-root-route')));
    await tester.pumpAndSettle();
    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage, skipOffstage: false)),
    );
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');
  });

  testWidgets('marks a reply read in a visible nested chat route', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(
      _buildTestApp(
        manager,
        home: const RootRouteVisibility(child: _NestedChatHost()),
      ),
    );
    await _startReply(tester, chatAlreadyOpen: true);

    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        manager.completedMessageId);
  });

  testWidgets('keeps a reply unread when chat is popped before completion', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('open-chat'))),
    );
    container
        .read(conversationsProvider.notifier)
        .selectConversation(_conversationId);
    await _startReply(tester);

    Navigator.of(tester.element(find.byType(ChatPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsNothing);

    await manager.finish();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final conversation = container.read(conversationsProvider).single;
    expect(conversation.lastReadMessageId, 'a-old');
    expect(conversation.isManuallyUnread, isFalse);
    expect(conversation.isUnread(isRunning: false), isTrue);
  });

  testWidgets('keeps a reply unread when the retained chat tab is hidden', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);

    tester
        .state<_TabVisibilityControllerState>(
          find.byType(_TabVisibilityController),
        )
        .setChatVisible(false);
    await tester.pump();
    expect(find.byType(ChatPage), findsOneWidget);

    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');
  });

  testWidgets('marks a hidden-tab reply read when the chat becomes visible', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);

    final visibility = tester.state<_TabVisibilityControllerState>(
      find.byType(_TabVisibilityController),
    );
    visibility.setChatVisible(false);
    await tester.pump();
    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');

    visibility.setChatVisible(true);
    await tester.pump();
    await tester.pump();

    expect(
      container.read(conversationsProvider).single.lastReadMessageId,
      manager.completedMessageId,
    );
    expect(
        container.read(conversationsProvider).single.isManuallyUnread, isTrue);
  });

  testWidgets('retries a pending reply when its conversation becomes active', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    tester
        .state<_TabVisibilityControllerState>(
          find.byType(_TabVisibilityController),
        )
        .setChatVisible(false);
    await tester.pump();
    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    container.read(activeConversationIdProvider.notifier).state = null;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    tester
        .state<_TabVisibilityControllerState>(
          find.byType(_TabVisibilityController),
        )
        .setChatVisible(true);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');

    container.read(activeConversationIdProvider.notifier).state =
        _conversationId;
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      container.read(conversationsProvider).single.lastReadMessageId,
      manager.completedMessageId,
    );
    expect(
        container.read(conversationsProvider).single.isManuallyUnread, isTrue);
  });

  testWidgets('marks a root-covered reply read when the chat is uncovered', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(
      _buildTestApp(
        manager,
        home: const RootRouteVisibility(child: _NestedChatHost()),
      ),
    );
    await _startReply(tester, chatAlreadyOpen: true);

    await tester.tap(find.byKey(const ValueKey('open-root-route')));
    await tester.pumpAndSettle();
    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage, skipOffstage: false)),
    );
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');

    Navigator.of(tester.element(find.text('Root route'))).pop();
    await tester.pumpAndSettle();
    await tester.pump();

    expect(
      container.read(conversationsProvider).single.lastReadMessageId,
      manager.completedMessageId,
    );
    expect(
        container.read(conversationsProvider).single.isManuallyUnread, isTrue);
  });

  testWidgets('marks a reply read when its covering nested route is popped', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(
      _buildTestApp(
        manager,
        home: const RootRouteVisibility(child: _NestedChatHost()),
      ),
    );
    await _startReply(tester, chatAlreadyOpen: true);

    Navigator.of(tester.element(find.byType(ChatPage))).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Nested route')),
      ),
    );
    await tester.pumpAndSettle();
    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage, skipOffstage: false)),
    );
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');

    Navigator.of(tester.element(find.text('Nested route'))).pop();
    await tester.pumpAndSettle();

    expect(
      container.read(conversationsProvider).single.lastReadMessageId,
      manager.completedMessageId,
    );
    expect(
        container.read(conversationsProvider).single.isManuallyUnread, isTrue);
  });

  testWidgets(
      'a reply completed between selection and re-entry waits for the loading overlay',
      (tester) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);
    Navigator.of(tester.element(find.byType(ChatPage))).pop();
    await tester.pumpAndSettle();
    final selector = find.byKey(const ValueKey('open-chat'));
    final container = ProviderScope.containerOf(tester.element(selector));
    container
        .read(conversationsProvider.notifier)
        .selectConversation(_conversationId);
    await tester.tap(selector);
    await manager.finish();
    await tester.pump();
    expect(find.byType(ChatConversationStateView, skipOffstage: false),
        findsWidgets);
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        'a-old');

    await tester.pumpAndSettle();
    expect(find.byType(ChatConversationStateView, skipOffstage: false),
        findsNothing);
    expect(container.read(conversationsProvider).single.lastReadMessageId,
        manager.completedMessageId);
  });

  testWidgets('marks a re-entered visible chat reply read on completion', (
    tester,
  ) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(_buildTestApp(manager));
    await _startReply(tester);

    Navigator.of(tester.element(find.byType(ChatPage))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-chat')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await manager.finish();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(
      container.read(conversationsProvider).single.lastReadMessageId,
      manager.completedMessageId,
    );
  });

  testWidgets(
      'does not mark an earlier reply read after an empty re-entry '
      'completion', (tester) async {
    final manager = _ControlledStreamManager();
    await tester.pumpWidget(
      _buildTestApp(manager, lastReadMessageId: null),
    );
    await _startReply(tester);

    Navigator.of(tester.element(find.byType(ChatPage))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-chat')));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    await manager.finish(cancelled: true, includeReply: false);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(
      container.read(conversationsProvider).single.lastReadMessageId,
      isNull,
    );
  });
}
