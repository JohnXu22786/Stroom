// Regression test for: "model thinks then calls a tool directly (no text
// output first) — a pile of '思考' buttons stacks up and the tool call
// is not displayed until the first text token arrives".
//
// Root cause: while the streaming message is still a TextStreamMessage
// (before the first TextEvent converts it to a text message),
// _buildTextStreamMessage rendered ONLY the full reasoning-sections list as
// a group of buttons — including the empty '' placeholders appended by
// each ReasoningSectionEndEvent — and never rendered the live segments
// (which carry the tool call cards).
import 'package:stroom/pages/chat/widgets/message_action_row.dart'
    show MessageActionRow, UserMessageMenu;
import 'dart:async';
import 'package:stroom/pages/chat/render/chat_markdown.dart';
import 'package:stroom/widgets/science/scientific_diagram.dart';
import 'package:stroom/pages/chat/render/markdown_math.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' hide ChatMessage;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/tool_call.dart'
    show ToolCallData, ToolCallStatus, ToolDefinition;
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/chat/chat_types.dart' show isStreamingProvider;
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/services/chat_stream_manager.dart'
    show ChatStreamManager, StreamResult;
import 'package:stroom/widgets/llm/tool_call_card.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// A [ChatStreamManager] whose [startStreaming] never completes: the
/// streaming placeholder message stays in textStream state forever, so the
/// test can drive the segment providers manually and inspect the
/// textStream-phase rendering (the exact phase where the bug occurred).
class _HangingStreamManager extends ChatStreamManager {
  final pending = <Completer<StreamResult>>[];
  List<String> liveReasoning = [];
  List<String> chunks = [];
  @override
  List<String> textChunksFor(String convId) => chunks;
  @override
  String fullReplyFor(String convId) => chunks.join();
  @override
  List<String> reasoningSectionsFor(String convId) => liveReasoning;

  _HangingStreamManager() : super(null);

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
    final completer = Completer<StreamResult>();
    pending.add(completer);
    return completer.future;
  }
}

Widget _buildTestApp(
  _HangingStreamManager manager, {
  List<ChatMessage> history = const [],
  DateTime? temporaryExpiresAt,
  int? temporaryDurationMinutes,
}) {
  SharedPreferences.setMockInitialValues(temporaryDurationMinutes == null
      ? {}
      : {'temporary_conversation_duration_minutes': temporaryDurationMinutes});
  return ProviderScope(
    overrides: [
      chatStreamManagerProvider.overrideWith((ref) => manager),
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        notifier.state = [
          Conversation(
            id: 'test-conv',
            title: 'Test Conversation',
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 1),
            messages: history,
            isTemporary: temporaryExpiresAt != null,
            temporaryExpiresAt: temporaryExpiresAt,
          ),
        ];
        return notifier;
      }),
      activeConversationIdProvider.overrideWith((ref) => 'test-conv'),
      providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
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
        home: ChatPage()),
  );
}

/// Enters text into the composer and taps the (enabled) send button.
Future<void> _sendMessage(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
  final sendButtons = tester
      .widgetList<IconButton>(
        find.widgetWithIcon(IconButton, Icons.arrow_upward_rounded),
      )
      .where((b) => b.onPressed != null)
      .toList();
  expect(sendButtons, isNotEmpty, reason: '发送按钮应在输入文本后可用');
  await tester.tap(find.byWidget(sendButtons.first));
  await tester.pump();
  // Let _onMessageSend insert the user message and the textStream
  // placeholder (async controller insertions).
  for (int i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Flushes flutter_chat_ui's internal one-shot timers (insert-animation
/// delay, scroll-to-bottom show/hide delays) so test teardown does not
/// fail with "A Timer is still pending".
Future<void> _flushPendingTimers(WidgetTester tester) async {
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  setUp(() {
    // Disable visibility_detector's 500ms debounce timer in tests,
    // otherwise it leaves a pending timer that fails test teardown.
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval =
        const Duration(milliseconds: 500);
  });

  group('textStream phase: think → tool call without text', () {
    testWidgets('third completed tool keeps an open result visible',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      c.read(isStreamingProvider('test-conv').notifier).state = true;
      final tools = c.read(streamingToolCallsProvider('test-conv').notifier);
      final calls = [
        for (var i = 0; i < 3; i++)
          ToolCallData(
            id: 'tc-$i',
            name: 'tool-$i',
            arguments: {'query': 'q$i'},
            status: ToolCallStatus.completed,
          ),
      ];
      tools.state = calls.take(2).toList();
      await tester.pump();
      await tester.tap(find.text('tool-0'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('query: q0'), findsOneWidget);

      tools.state = calls;
      await tester.pump();
      expect(find.text('query: q0'), findsOneWidget);
      expect(find.text('tool-2'), findsOneWidget);
      await _flushPendingTimers(tester);
    });
    testWidgets('opening live thinking includes the full seed and new deltas',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      c.read(isStreamingProvider('test-conv').notifier).state = true;
      manager.liveReasoning = ['heading\n\nfirst line'];
      final append =
          c.read(streamingReasoningAppendProvider('test-conv').notifier);
      append.state = StreamingReasoningAppend(
          sequence: 0, sectionIndex: 0, text: manager.liveReasoning.single);
      await tester.pump();
      expect(find.text('heading'), findsOneWidget);
      append.state = const StreamingReasoningAppend(
          sequence: 1, sectionIndex: 0, text: '\n');
      manager.liveReasoning = ['heading\n\nfirst line\n'];
      await tester.pump();
      expect(find.text('first line'), findsOneWidget);
      await tester.tap(find.text('思考中'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('heading', findRichText: true), findsWidgets);
      append.state = const StreamingReasoningAppend(
          sequence: 2, sectionIndex: 0, text: '\nsecond line');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.textContaining('second line', findRichText: true), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
    for (final (restored, stop) in [
      (false, false),
      (true, false),
      (true, true)
    ]) {
      testWidgets(
          'live answer preserves full reasoning, restored=$restored stop=$stop',
          (tester) async {
        final manager = _HangingStreamManager();
        await tester.pumpWidget(_buildTestApp(manager));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await _sendMessage(tester, 'question');
        final c =
            ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
        c.read(isStreamingProvider('test-conv').notifier).state = true;
        if (stop)
          c.read(streamingConversationsProvider.notifier).state = {'test-conv'};
        if (restored) {
          manager.liveReasoning = ['heading\n'];
          c
              .read(streamingReasoningSectionsProvider('test-conv').notifier)
              .state = manager.liveReasoning;
          await tester.pump();
        }
        manager.liveReasoning = ['heading\n\nfull reasoning'];
        c.read(streamingReasoningAppendProvider('test-conv').notifier).state =
            StreamingReasoningAppend(
                sequence: 0,
                sectionIndex: 0,
                text: restored ? '\nfull reasoning' : 'heading\n\n');
        await tester.pump();
        if (stop) {
          await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        } else {
          c.read(streamingTextAppendProvider('test-conv').notifier).state =
              const StreamingTextAppend(
                  sequence: 0,
                  chunkIndex: 0,
                  text: 'reply',
                  hasMarkdownSyntax: false);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        if (!restored) {
          // Finalization drains the throttled tail after the first answer
          // token but before persistence completes.
          c.read(streamingReasoningAppendProvider('test-conv').notifier).state =
              const StreamingReasoningAppend(
                  sequence: 1, sectionIndex: 0, text: 'full reasoning');
          await tester.pump();
          expect(find.text('思考中'), findsNothing);
        }
        expect(find.text('heading'), findsOneWidget);
        await tester.tap(find.text('思考'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('full reasoning', findRichText: true),
            findsWidgets);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });
    }
    testWidgets('historical thought never subscribes to the next answer',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager, history: [
        ChatMessage(
            id: 'old',
            role: 'assistant',
            content: 'old answer',
            blocks: const [
              ReasoningBlock(text: 'old thought'),
              TextBlock(text: 'old answer')
            ])
      ]));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'new question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      manager.liveReasoning = ['new thought\n'];
      c.read(streamingReasoningAppendProvider('test-conv').notifier).state =
          StreamingReasoningAppend(
              sequence: 0, sectionIndex: 0, text: manager.liveReasoning.single);
      await tester.pump();
      expect(find.text('old thought'), findsOneWidget);
      expect(find.text('new thought'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
    for (final rendered in [true, false]) {
      testWidgets(
          'stopping before a plain-text flush keeps pending text, rendered=$rendered',
          (tester) async {
        final manager = _HangingStreamManager();
        await tester.pumpWidget(_buildTestApp(manager));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await _sendMessage(tester, 'question');
        final c =
            ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
        const id = 'test-conv';
        c.read(isStreamingProvider(id).notifier).state = true;
        c.read(streamingConversationsProvider.notifier).state = {id};
        c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
        c.read(streamingTextSectionsProvider(id).notifier).state = [
          'first',
          ''
        ];
        c.read(streamingToolCallRoundStartsProvider(id).notifier).state = [0];
        c.read(streamingToolCallsProvider(id).notifier).state = const [
          ToolCallData(
              id: 'query',
              name: 'search',
              arguments: {},
              status: ToolCallStatus.completed)
        ];
        await tester.pump();
        if (rendered)
          c.read(streamingTextAppendProvider(id).notifier).state =
              const StreamingTextAppend(
                  sequence: 1,
                  chunkIndex: 1,
                  text: 'hel',
                  hasMarkdownSyntax: false);
        await tester.pump();
        manager.chunks = ['first', 'hello'];
        await tester.tap(find.byIcon(Icons.stop_circle_outlined));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.descendant(
            of: find.byType(MessageActionRow),
            matching: find.byIcon(Icons.more_horiz)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('first\nhello'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('first token preserves the selected thought formula',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';

      manager.liveReasoning = [r'first $x$'];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingReasoningAppendProvider(id).notifier).state =
          StreamingReasoningAppend(
              sequence: 0, sectionIndex: 0, text: manager.liveReasoning.single);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('思考中'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.longPress(find.byType(MathFormula).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final markdown = tester.state(find.byType(ChatMarkdown).first);
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 0,
              chunkIndex: 0,
              text: 'answer',
              hasMarkdownSyntax: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.state(find.byType(ChatMarkdown).first), same(markdown));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('first streamed diagram owns an active session',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      const raw = '~~~smiles\nCCO';
      manager.chunks = [raw];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 0, chunkIndex: 0, text: raw, hasMarkdownSyntax: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final element = tester.element(find.byType(ScientificDiagram).last);
      final session = element.getInheritedWidgetOfExactType<ScienceSession>()!;
      expect(session.conversation, id);
      expect(session.active, isTrue);
    });
    testWidgets('finishing a stream keeps a live formula selected',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      const raw = r'first $x+y$';
      manager.chunks = [raw];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 0, chunkIndex: 0, text: raw, hasMarkdownSyntax: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.longPress(find.byType(MathFormula).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final markdown = tester.state(find.byType(ChatMarkdown).last);
      final chat = tester.widget<Chat>(find.byType(Chat)).chatController;
      final user = chat.messages
          .whereType<TextMessage>()
          .firstWhere((m) => m.text == 'question');
      final answer = ChatMessage(
          role: 'assistant', content: raw, id: chat.messages.last.id);
      manager.pending.single.complete(StreamResult(
          history: [
            ChatMessage(role: 'user', content: 'question', id: user.id),
            answer
          ],
          assistantMessage: answer,
          textSections: [raw],
          fullReply: raw));
      c.read(isStreamingProvider(id).notifier).state = false;
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.state(find.byType(ChatMarkdown).last), same(markdown));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('finishing a tool turn keeps the intermediate formula selected',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      const raw = r'first $x+y$';
      manager.chunks = [raw];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 0, chunkIndex: 0, text: raw, hasMarkdownSyntax: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.longPress(find.byType(MathFormula).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final markdown = tester.state(find.byType(ChatMarkdown).last);
      final chat = tester.widget<Chat>(find.byType(Chat)).chatController;
      final user = chat.messages
          .whereType<TextMessage>()
          .firstWhere((m) => m.text == 'question');
      final answer = ChatMessage(
          role: 'assistant',
          content: raw + 'final answer',
          blocks: const [
            TextBlock(text: raw),
            ToolCallBlock(
                id: 'query', name: 'search', status: ToolCallStatus.completed),
            TextBlock(text: 'final answer')
          ],
          id: chat.messages.last.id);
      manager.pending.single.complete(StreamResult(
          history: [
            ChatMessage(role: 'user', content: 'question', id: user.id),
            answer
          ],
          assistantMessage: answer,
          textSections: [raw, 'final answer'],
          toolCalls: const [
            ToolCallData(
                id: 'query',
                name: 'search',
                arguments: {},
                status: ToolCallStatus.completed)
          ],
          toolCallRoundStarts: const [0],
          fullReply: raw + 'final answer'));
      c.read(isStreamingProvider(id).notifier).state = false;
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('final answer', findRichText: true),
          findsWidgets);
      expect(find.byType(ToolCallCard), findsOneWidget);
      expect(tester.state(find.byType(ChatMarkdown).first), same(markdown));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets(
        'code selection holds the stream and pauses follow until dismissal',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      final raw = 'long reply\n' * 60 + '```dart\nfinal x = 1;\n```';
      manager.chunks = [raw];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      c.read(streamingTextAppendProvider(id).notifier).state =
          StreamingTextAppend(
              sequence: 0, chunkIndex: 0, text: raw, hasMarkdownSyntax: true);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      ChatAnimatedList list() =>
          tester.widget<ChatAnimatedList>(find.byType(ChatAnimatedList));
      final scroll = list().scrollController!;
      expect(scroll.position.maxScrollExtent, greaterThan(4));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      final code = find.byWidgetPredicate(
          (w) => w is SelectableText && (w.data?.contains('final x') ?? false));
      await tester.longPress(code);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          tester
              .widget<EditableText>(find.descendant(
                  of: code, matching: find.byType(EditableText)))
              .controller
              .selection
              .isCollapsed,
          isFalse);
      expect(list().shouldScrollToEndWhenAtBottom, isFalse);
      final next = '\n\n' + 'later text\n' * 25;
      manager.chunks = [raw + next];
      c.read(streamingTextAppendProvider(id).notifier).state =
          StreamingTextAppend(
              sequence: 1, chunkIndex: 0, text: next, hasMarkdownSyntax: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(code.hitTestable(), findsOneWidget);
      expect(
          find.textContaining('later text', findRichText: true), findsNothing);
      FocusManager.instance.primaryFocus?.unfocus();
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
          find.textContaining('later text', findRichText: true), findsWidgets);
    });
    testWidgets(
        'selection prevents scroll follow near the bottom until cleared',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      final raw = 'long reply\n' * 60 + 'end here';
      manager.chunks = [raw];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      c.read(streamingTextAppendProvider(id).notifier).state =
          StreamingTextAppend(
              sequence: 0, chunkIndex: 0, text: raw, hasMarkdownSyntax: false);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      ChatAnimatedList list() =>
          tester.widget<ChatAnimatedList>(find.byType(ChatAnimatedList));
      final scroll = list().scrollController!;
      expect(scroll.position.maxScrollExtent, greaterThan(4));
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      final selection = tester.widget<SelectionArea>(find
          .descendant(
              of: find.byType(ChatMarkdown).last,
              matching: find.byType(SelectionArea))
          .last);
      selection.onSelectionChanged!(const SelectedContent(plainText: 'end'));
      await tester.pump();
      scroll.jumpTo(scroll.position.maxScrollExtent - 2);
      await tester.pump();
      expect(list().shouldScrollToEndWhenAtBottom, isFalse);
      selection.onSelectionChanged!(null);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      expect(list().shouldScrollToEndWhenAtBottom, isTrue);
    });
    testWidgets('plain selection survives first Markdown and finalization',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      const raw = 'first answer';
      manager.chunks = [raw];
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 0, chunkIndex: 0, text: raw, hasMarkdownSyntax: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.longPress(
          find.textContaining('first answer', findRichText: true).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final markdown = tester.state(find.byType(ChatMarkdown).last);
      manager.chunks = [raw + r' $x$'];
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 1,
              chunkIndex: 0,
              text: r' $x$',
              hasMarkdownSyntax: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      final chat = tester.widget<Chat>(find.byType(Chat)).chatController;
      final user = chat.messages
          .whereType<TextMessage>()
          .firstWhere((m) => m.text == 'question');
      final answer = ChatMessage(
          role: 'assistant',
          content: manager.chunks.single,
          id: chat.messages.last.id);
      manager.pending.single.complete(StreamResult(
          history: [
            ChatMessage(role: 'user', content: 'question', id: user.id),
            answer
          ],
          assistantMessage: answer,
          textSections: manager.chunks,
          fullReply: manager.chunks.single));
      c.read(isStreamingProvider(id).notifier).state = false;
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.state(find.byType(ChatMarkdown).last), same(markdown));
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });

    for (final legacy in [false, true]) {
      testWidgets('reply commands follow nonblank deltas legacy=$legacy',
          (tester) async {
        final manager = _HangingStreamManager();
        await tester.pumpWidget(_buildTestApp(manager));
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await _sendMessage(tester, 'question');
        final c =
            ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
        const id = 'test-conv';
        c.read(isStreamingProvider(id).notifier).state = true;
        c.read(streamingConversationsProvider.notifier).state = {id};
        c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
        var sequence = 0;
        var snapshot = '';
        Future<void> publish(String delta, bool available) async {
          if (legacy) {
            snapshot = delta.isEmpty ? '' : snapshot + delta;
            c.read(streamingFullReplyProvider(id).notifier).state = snapshot;
          } else {
            c.read(streamingTextAppendProvider(id).notifier).state =
                StreamingTextAppend(
                    sequence: sequence++,
                    chunkIndex: 0,
                    text: delta,
                    hasMarkdownSyntax: false);
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          for (final icon in [Icons.copy, Icons.more_horiz]) {
            expect(
                find.descendant(
                    of: find.byType(MessageActionRow),
                    matching: find.byIcon(icon)),
                available ? findsOneWidget : findsNothing);
          }
        }

        await publish('   ', false);
        if (!legacy) {
          await tester.longPress(find.byType(ChatMarkdown).last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(BottomSheet), findsNothing);
        }
        await publish('answer', true);
        final actionRow = tester.widget<MessageActionRow>(
          find.byType(MessageActionRow).last,
        );
        await publish('  ', true);
        expect(
          tester.widget<MessageActionRow>(find.byType(MessageActionRow).last),
          same(actionRow),
          reason: 'streaming updates should reuse the stable action row',
        );
        final copiedTexts = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedTexts.add((call.arguments as Map)['text'] as String);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );
        await tester.tap(find.byIcon(Icons.copy).last);
        await tester.pump();
        expect(copiedTexts.single, endsWith('answer  '));
        if (legacy) await publish('', false);
        c.read(streamingConversationsProvider.notifier).state = {};
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      });
    }
    testWidgets('second thought stays live after an earlier reply and tool',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await _sendMessage(tester, 'question');
      final c =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      const id = 'test-conv';
      c.read(isStreamingProvider(id).notifier).state = true;
      c.read(streamingHasFirstTokenProvider(id).notifier).state = true;
      // activateConversation republishes reasoning before text and tools.
      // The prior round's answer cannot seal the new thought on re-entry.
      manager.liveReasoning = ['first', 'second\n'];
      c.read(streamingReasoningSectionsProvider(id).notifier).state =
          manager.liveReasoning;
      c.read(streamingTextSectionsProvider(id).notifier).state = ['intro', ''];
      c.read(streamingToolCallRoundStartsProvider(id).notifier).state = [0];
      c.read(streamingToolCallsProvider(id).notifier).state = const [
        ToolCallData(
            id: 'tool',
            name: 'read',
            arguments: {},
            status: ToolCallStatus.completed),
      ];
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('思考中'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final inline = find.byWidgetPredicate((w) =>
          w is ChatMarkdown &&
          w.key.toString().contains('reasoning-markdown:'));
      expect(tester.widget<ChatMarkdown>(inline).incremental, isTrue);
      await tester.tap(find.byIcon(Icons.open_in_full));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.descendant(of: find.byType(Dialog), matching: find.text('思考中')),
          findsOneWidget);
      c.read(streamingTextAppendProvider(id).notifier).state =
          const StreamingTextAppend(
              sequence: 2,
              chunkIndex: 1,
              text: 'final',
              hasMarkdownSyntax: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
          find.descendant(of: find.byType(Dialog), matching: find.text('思考')),
          findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
    testWidgets('keeps the assistant placeholder on the chat canvas',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await _sendMessage(tester, 'Hello');

      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget);
      final bubbleContainers = find.ancestor(
        of: spinner,
        matching: find.byType(Container),
      );
      expect(
        bubbleContainers.evaluate().any((element) {
          final decoration = (element.widget as Container).decoration;
          return decoration is BoxDecoration &&
              decoration.color == Colors.grey[100];
        }),
        isFalse,
        reason:
            'the assistant uses the chat surface even before the first token',
      );

      await _flushPendingTimers(tester);
    });

    testWidgets('edit resend restores the old tail after a failed attempt',
        (tester) async {
      final manager = _HangingStreamManager();
      final history = [
        ChatMessage(role: 'user', content: 'Original question', id: 'u-old'),
        ChatMessage(role: 'assistant', content: 'Old answer', id: 'a-old'),
        ChatMessage(role: 'user', content: 'Later question', id: 'u-tail'),
        ChatMessage(role: 'assistant', content: 'Later answer', id: 'a-tail'),
      ];
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(_buildTestApp(manager, history: history));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.descendant(
          of: find.byType(UserMessageMenu).first,
          matching: find.byIcon(Icons.more_horiz)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pump();
      await tester.pump();
      await _sendMessage(tester, 'Edited question');

      expect(find.text('Old answer'), findsNothing);
      expect(find.text('Later question'), findsNothing);
      expect(find.text('Later answer'), findsNothing);
      expect(manager.pending, hasLength(1));

      final chat = tester.widget<Chat>(find.byType(Chat));
      final attemptUser = chat.chatController.messages
          .whereType<TextMessage>()
          .lastWhere((item) => item.text == 'Edited question');
      final failed = ChatMessage(
        role: 'assistant',
        content: 'Replacement failed',
        id: 'a-failed-edit',
        isError: true,
      );
      manager.pending.single.complete(
        StreamResult(
          history: [
            ...history,
            ChatMessage(
              role: 'user',
              content: 'Edited question',
              id: attemptUser.id,
            ),
            failed,
          ],
          assistantMessage: failed,
          fullReply: failed.content,
        ),
      );
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Later question'), findsOneWidget);
      expect(find.text('Later answer'), findsOneWidget);
      await _flushPendingTimers(tester);
    });

    testWidgets('retry restores the old tail after the attempt is stopped',
        (tester) async {
      final manager = _HangingStreamManager();
      final originalExpiry = DateTime.now().add(const Duration(minutes: 40));
      final history = [
        ChatMessage(role: 'user', content: 'Question', id: 'u-retry'),
        ChatMessage(role: 'assistant', content: 'Old answer', id: 'a-retry'),
        ChatMessage(role: 'user', content: 'Later question', id: 'u-tail'),
        ChatMessage(role: 'assistant', content: 'Later answer', id: 'a-tail'),
      ];
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      await tester.pumpWidget(
        _buildTestApp(
          manager,
          history: history,
          temporaryExpiresAt: originalExpiry,
          temporaryDurationMinutes: 15,
        ),
      );
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.descendant(
          of: find.byType(MessageActionRow).first,
          matching: find.byIcon(Icons.more_horiz)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.tap(find.text('确定'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Old answer'), findsNothing);
      expect(find.text('Later question'), findsNothing);
      expect(find.text('Later answer'), findsNothing);
      expect(manager.pending, hasLength(1));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      expect(
        container.read(conversationsProvider).single.temporaryExpiresAt,
        isNull,
        reason:
            'the countdown stays paused while the temporary chat is visible',
      );

      final stopped = ChatMessage(
        role: 'assistant',
        content: 'Retry stopped',
        id: 'a-stopped-retry',
        isError: true,
      );
      manager.pending.single.complete(
        StreamResult(
          history: [...history, stopped],
          assistantMessage: stopped,
          fullReply: stopped.content,
          cancelled: true,
        ),
      );
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Old answer'), findsOneWidget);
      expect(find.text('Later question'), findsOneWidget);
      expect(find.text('Later answer'), findsOneWidget);
      final restoredConversation = container.read(conversationsProvider).single;
      expect(restoredConversation.temporaryExpiresAt, isNull);
      await container
          .read(conversationsProvider.notifier)
          .setTemporaryConversationVisible('test-conv', false);
      final departedConversation = container.read(conversationsProvider).single;
      expect(departedConversation.temporaryExpiresAt, isNotNull);
      final remaining =
          departedConversation.temporaryExpiresAt!.difference(DateTime.now());
      expect(remaining.inMinutes, greaterThanOrEqualTo(14));
      expect(remaining.inMinutes, lessThanOrEqualTo(15));
      await tester.pumpWidget(const SizedBox());
      await _flushPendingTimers(tester);
    });

    testWidgets('long error without raw data still opens readable details',
        (tester) async {
      const errorText =
          '错误: simulated interruption with a long explanation that remains available in the details view when raw request and response data are not present. The connection closed before the assistant could finish, and the message can be retried after checking the provider settings.';
      final error = ChatMessage(
        id: 'a-error-long',
        role: 'assistant',
        content: errorText,
        isError: true,
      );
      final manager = _HangingStreamManager();

      await tester.pumpWidget(_buildTestApp(manager, history: [error]));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('发送失败'), findsNothing);
      expect(find.textContaining('The connection closed before the assistant'),
          findsOneWidget);
      expect(find.text('查看详细错误'), findsOneWidget);
      await tester.tap(find.text('查看详细错误'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('raw request and response data'), findsOneWidget);
      expect(find.textContaining('provider settings.'), findsOneWidget);
      Navigator.of(tester.element(find.byType(Dialog))).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await _flushPendingTimers(tester);
    });

    testWidgets('empty error retains localized fallback text', (tester) async {
      final error = ChatMessage(
        id: 'a-error-empty',
        role: 'assistant',
        content: '错误: ',
        isError: true,
      );
      final manager = _HangingStreamManager();

      await tester.pumpWidget(_buildTestApp(manager, history: [error]));
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('发送失败'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _flushPendingTimers(tester);
    });

    testWidgets(
        'shows the tool call card and a single reasoning button (no '
        'phantom "思考" pile, no hidden tool call)', (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      // Wait for _initialize → _loadConversationMessages to complete.
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await _sendMessage(tester, '查一下天气');

      // Precondition: the streaming placeholder is still a
      // TextStreamMessage — i.e. no text token has arrived yet. This is
      // exactly the phase that used to hide tool calls.
      final chat = tester.widget<Chat>(find.byType(Chat));
      final placeholder =
          chat.chatController.messages.whereType<TextStreamMessage>().toList();
      expect(placeholder, hasLength(1), reason: '发送后应有一个 textStream 占位消息');

      // Simulate the provider state after: think → ReasoningSectionEnd →
      // ToolCallStart (no text events at all).
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      container
          .read(streamingReasoningSectionsProvider('test-conv').notifier)
          .state = ['模型思考内容', ''];
      container
          .read(streamingTextSectionsProvider('test-conv').notifier)
          .state = ['', ''];
      container
          .read(streamingToolCallRoundStartsProvider('test-conv').notifier)
          .state = [0];
      container.read(streamingToolCallsProvider('test-conv').notifier).state = [
        ToolCallData(
          id: 'tc-1',
          name: 'web_search',
          arguments: const {'query': '天气'},
          status: ToolCallStatus.running,
        ),
      ];
      await tester.pump();

      // The tool call card must be visible DURING the textStream phase,
      // not only after the first text token converts the message type.
      expect(find.byType(ToolCallCard), findsOneWidget,
          reason: 'textStream 阶段也应显示工具调用卡片');

      // Exactly ONE reasoning button for the real section — the trailing
      // '' placeholder must not add a phantom "思考" button.
      expect(find.text('思考'), findsOneWidget, reason: '空占位段落不应叠加出多余的"思考"按钮');
      expect(find.textContaining('思考 2'), findsNothing);
      expect(find.text('思考中'), findsNothing);

      await _flushPendingTimers(tester);
    });

    testWidgets(
        'first reasoning section shows "思考中" immediately — no stale '
        '"思考" flash at stream start', (tester) async {
      // Regression for: "对话页面还没开始思考就先显示思考大约1秒，然后才
      // 恢复思考中状态" and the dead chevron animation.
      //
      // Root cause: ChatStreamManager.startStreaming → _pushStateToProviders
      // re-pushes streamingTextSectionsProvider as a fresh [''], whose
      // listener marks reasoning as completed for the new message id. When
      // the first reasoning push then arrives, the reasoningSections
      // listener rebuilt the live segments BEFORE resetting that flag, so
      // the button rendered "思考" until the next (throttled) push —
      // and the button created in the sealed state never started its
      // chevron timer, leaving a single static "›".
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await _sendMessage(tester, '请思考这个问题');

      // Simulate the stream-start provider push: textSections re-pushed as
      // a fresh [''] list (the page's listener marks reasoning completed).
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      container
          .read(streamingTextSectionsProvider('test-conv').notifier)
          .state = [''];
      await tester.pump();

      // The first reasoning content arrives (throttled push). The button
      // must render as "思考中" right away, never "思考".
      container
          .read(streamingReasoningSectionsProvider('test-conv').notifier)
          .state = ['模型思考内容'];
      await tester.pump();

      expect(find.text('思考中'), findsOneWidget,
          reason: '首个推理段落应立即显示"思考中"，而不是闪烁"思考"');
      expect(find.text('思考'), findsNothing, reason: '推理仍在进行时不应显示"思考"');

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets(
        'a round-end placeholder append keeps the sealed section at '
        '"思考"', (tester) async {
      // Regression for the counterpart of the flash bug: the
      // reasoningSections flag reset must be scoped to content updates.
      // A ReasoningSectionEndEvent appends a trailing '' placeholder —
      // the round ENDED, so the sealed section must keep "思考".
      // Resetting the flag here would flip it to "思考中" (with running
      // chevrons) until the next round's first reasoning push.
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await _sendMessage(tester, '分两步完成');

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );

      // Round 1 text has flowed → the textSections listener marked the
      // reasoning as completed for this message.
      container
          .read(streamingTextSectionsProvider('test-conv').notifier)
          .state = ['第一轮回答'];
      await tester.pump();

      // Round 1's reasoning section ends (ReasoningSectionEndEvent appends
      // the '' placeholder for the next round). The sealed button must stay
      // "思考" — it must not flip to "思考中".
      container
          .read(streamingReasoningSectionsProvider('test-conv').notifier)
          .state = ['模型思考内容', ''];
      await tester.pump();

      expect(find.text('思考'), findsOneWidget, reason: '已结束的推理段落应保持"思考"');
      expect(find.text('思考中'), findsNothing, reason: '推理段已结束（占位追加）时不应翻转回"思考中"');

      await _flushPendingTimers(tester);
    });

    testWidgets(
        'two tool rounds each render their tool card and reasoning button',
        (tester) async {
      final manager = _HangingStreamManager();
      await tester.pumpWidget(_buildTestApp(manager));
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await _sendMessage(tester, '先搜索再读文件');

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      // Round 1: think → tool1; Round 2: think → tool2; third section is
      // the empty placeholder for a round that has not started yet.
      container
          .read(streamingReasoningSectionsProvider('test-conv').notifier)
          .state = ['第一轮思考', '第二轮思考', ''];
      container
          .read(streamingTextSectionsProvider('test-conv').notifier)
          .state = ['', '', ''];
      container
          .read(streamingToolCallRoundStartsProvider('test-conv').notifier)
          .state = [0, 1];
      container.read(streamingToolCallsProvider('test-conv').notifier).state = [
        ToolCallData(
          id: 'tc-1',
          name: 'web_search',
          arguments: const {'query': '天气'},
          status: ToolCallStatus.running,
        ),
        ToolCallData(
          id: 'tc-2',
          name: 'read_file',
          arguments: const {'path': '/tmp/a.txt'},
          status: ToolCallStatus.running,
        ),
      ];
      await tester.pump();

      // Both tool calls visible, both real reasoning sections get a
      // button (inline segments render single-section buttons without
      // the numbered prefix), no phantom third button.
      expect(find.byType(ToolCallCard), findsNWidgets(2));
      expect(find.text('思考'), findsNWidgets(2), reason: '两个真实推理段落各一个按钮，空占位不渲染');
      expect(find.textContaining('思考 3'), findsNothing);

      await _flushPendingTimers(tester);
    });
  });

  group('reload of roundStarts-era messages repairs misaligned blocks', () {
    testWidgets('partial reasoning keeps one trailing red error after reload',
        (tester) async {
      const errorText = '错误: simulated interruption';
      final partialError = ChatMessage(
        id: 'a-error',
        role: 'assistant',
        content: errorText,
        isError: true,
        reasoningSections: ['partial reasoning'],
        toolCallRoundStarts: [0],
        blocks: const [
          ReasoningBlock(text: 'partial reasoning', isComplete: true),
          ErrorBlock(message: errorText),
        ],
      );

      SharedPreferences.setMockInitialValues({});
      final conversation = Conversation(
        id: 'test-conv',
        title: 'Test Conversation',
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 1),
        messages: [
          ChatMessage(
            id: 'u1',
            role: 'user',
            content: 'hello',
            createdAt: DateTime(2025, 1, 1),
          ),
          partialError,
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith((ref) {
              final notifier = ConversationsNotifier(ref);
              notifier.state = [conversation];
              return notifier;
            }),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv'),
            providerEntriesProvider
                .overrideWith((ref) => ProviderEntriesNotifier()),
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
              home: ChatPage()),
        ),
      );
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('思考'), findsOneWidget);
      expect(find.text(errorText), findsOneWidget);
      expect(find.text('发送失败'), findsNothing);

      // Nested error text is not part of the assistant response body.
      // A long press there must start selection rather than the reply menu.
      await tester.longPress(find.text(errorText));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BottomSheet), findsNothing);
      final errorField = tester.widget<EditableText>(find.descendant(
          of: find.byType(SelectableText),
          matching: find.byType(EditableText)));
      expect(errorField.controller.selection.isCollapsed, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());

      await _flushPendingTimers(tester);
    });

    testWidgets(
        'interior-empty reasoning sections render their buttons after '
        'reload', (tester) async {
      // A message persisted BEFORE the empty-section fix: its blocks were
      // built by the empty-skipping legacyToBlocks, so their ordinal
      // ReasoningSegment indices misalign with the raw reasoningSections
      // indices (think3 sits at raw index 2 but block-ordinal 1). The
      // load path must rebuild such blocks so think3's button survives.
      final staleMsg = ChatMessage(
        id: 'a1',
        role: 'assistant',
        content: 'final answer',
        reasoningSections: ['think1', '', 'think3', ''],
        textSections: ['', '', '', 'final answer'],
        toolCalls: [
          ToolCallData(
            id: '1',
            name: 'A',
            arguments: const {},
            status: ToolCallStatus.completed,
            result: 'r1',
          ),
          ToolCallData(
            id: '2',
            name: 'B',
            arguments: const {},
            status: ToolCallStatus.completed,
            result: 'r2',
          ),
          ToolCallData(
            id: '3',
            name: 'C',
            arguments: const {},
            status: ToolCallStatus.completed,
            result: 'r3',
          ),
        ],
        toolCallRoundStarts: [0, 1, 2],
        blocks: [
          ReasoningBlock(text: 'think1', isComplete: true),
          ToolCallBlock(
            id: '1',
            name: 'A',
            status: ToolCallStatus.completed,
            result: 'r1',
          ),
          ToolCallBlock(
            id: '2',
            name: 'B',
            status: ToolCallStatus.completed,
            result: 'r2',
          ),
          ReasoningBlock(text: 'think3', isComplete: true),
          ToolCallBlock(
            id: '3',
            name: 'C',
            status: ToolCallStatus.completed,
            result: 'r3',
          ),
          TextBlock(text: 'final answer'),
        ],
      );

      SharedPreferences.setMockInitialValues({});
      final conversation = Conversation(
        id: 'test-conv',
        title: 'Test Conversation',
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 1),
        messages: [
          ChatMessage(
            id: 'u1',
            role: 'user',
            content: 'hello',
            createdAt: DateTime(2025, 1, 1),
          ),
          staleMsg,
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith((ref) {
              final notifier = ConversationsNotifier(ref);
              notifier.state = [conversation];
              return notifier;
            }),
            activeConversationIdProvider.overrideWith((ref) => 'test-conv'),
            providerEntriesProvider
                .overrideWith((ref) => ProviderEntriesNotifier()),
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
              home: ChatPage()),
        ),
      );
      // Let _initialize + _loadConversationMessages (and the initial
      // scroll positioning pass) complete.
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      await tester.tap(find.textContaining('已完成 · '));
      await tester.pumpAndSettle();
      // BOTH real reasoning sections render their button after reload —
      // with the stale (misaligned) blocks trusted, think3's button
      // would be missing entirely.
      expect(find.text('思考'), findsNWidgets(2),
          reason: 'think1 与 think3 的按钮都应在重载后渲染（旧 blocks 需重建）');
      expect(find.byType(ToolCallCard), findsNWidgets(3));
      expect(find.textContaining('思考 2'), findsNothing,
          reason: '空占位段不应产生带序号的按钮');

      await _flushPendingTimers(tester);
    });
  });
}
