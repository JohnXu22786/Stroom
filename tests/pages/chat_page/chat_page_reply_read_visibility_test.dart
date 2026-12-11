import 'dart:async';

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
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_stream_manager.dart'
    show ChatStreamManager, StreamResult;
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
    bool reasoning = false,
    String reasoningEffort = 'medium',
    Map<String, String> reasoningParamValues = const {},
    String? streamingMsgId,
    Assistant? assistant,
    Map<String, String>? customParamValues,
    ProviderEntriesState? entriesStateOverride,
    String? selectedAccountId,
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

  Future<void> finish(
      {bool cancelled = false, bool includeReply = true}) async {
    final convId = _conversationId!;
    final message = includeReply
        ? ChatMessage(
            id: _messageId!,
            role: 'assistant',
            content: 'Reply',
          )
        : null;
    completedMessageId = message?.id;
    final history = message == null ? _history : [..._history, message];
    await ref!
        .read(conversationsProvider.notifier)
        .updateMessages(convId, history);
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
        find.widgetWithIcon(IconButton, Icons.send_rounded),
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
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval = const Duration(
      milliseconds: 500,
    );
  });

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
    await _startReply(tester);

    Navigator.of(tester.element(find.byType(ChatPage))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsNothing);

    await manager.finish();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    final selector = tester.element(find.byKey(const ValueKey('open-chat')));
    final container = ProviderScope.containerOf(selector);
    final conversation = container.read(conversationsProvider).single;
    expect(conversation.lastReadMessageId, 'a-old');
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
