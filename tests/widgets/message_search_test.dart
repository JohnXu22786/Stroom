import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/pages/message_search_page.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/stroom_conversation.dart';
import 'package:stroom/services/conversation_record_adapter.dart';
import 'package:stroom/services/conversation_repository.dart';
import 'package:stroom/services/conversation_repository_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ToggleFailingSearchRepository extends MemoryConversationRepository {
  bool failMessageReads = false;

  @override
  Future<List<StroomMessage>> getMessages(
    String conversationId, {
    int offset = 0,
    int limit = 50,
  }) {
    if (failMessageReads) throw StateError('simulated message read failure');
    return super.getMessages(conversationId, offset: offset, limit: limit);
  }
}

/// Helper: create test conversations with messages for search testing.
List<Conversation> _createTestConversations() {
  final conv1 = Conversation(
    id: 'conv-1',
    title: 'Flutter讨论',
    messages: [
      ChatMessage(
        id: 'msg-1',
        role: 'user',
        content: 'Flutter是什么框架？',
        createdAt: DateTime(2025, 1, 1),
      ),
      ChatMessage(
        id: 'msg-2',
        role: 'assistant',
        content: 'Flutter是Google开发的跨平台UI框架',
        createdAt: DateTime(2025, 1, 1),
      ),
    ],
  );

  final conv2 = Conversation(
    id: 'conv-2',
    title: '天气咨询',
    messages: [
      ChatMessage(
        id: 'msg-3',
        role: 'user',
        content: '今天天气怎么样？',
        createdAt: DateTime(2025, 1, 2),
      ),
      ChatMessage(
        id: 'msg-4',
        role: 'assistant',
        content: '今天天气晴朗，适合外出运动。',
        createdAt: DateTime(2025, 1, 2),
      ),
    ],
  );

  final conv3 = Conversation(
    id: 'conv-3',
    title: '编程学习',
    messages: [
      ChatMessage(
        id: 'msg-5',
        role: 'user',
        content: '如何学习Flutter？',
        createdAt: DateTime(2025, 1, 3),
      ),
      ChatMessage(
        id: 'msg-6',
        role: 'assistant',
        content: '推荐从Dart语言开始学习',
        createdAt: DateTime(2025, 1, 3),
      ),
      ChatMessage(
        id: 'msg-7',
        role: 'user',
        content: 'Flutter和React Native哪个好？',
        createdAt: DateTime(2025, 1, 3),
      ),
    ],
  );

  return [conv1, conv2, conv3];
}

/// Helper: create test app wrapped in ProviderScope with seeded conversations.
Widget createMessageSearchTestApp({
  List<Conversation>? conversations,
  Locale locale = const Locale('zh', 'CN'),
  double textScale = 1,
}) {
  SharedPreferences.setMockInitialValues({});
  final convs = conversations ?? _createTestConversations();
  return ProviderScope(
    overrides: [
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        // Manually set state to seeded conversations
        notifier.state = convs;
        return notifier;
      }),
      providerEntriesProvider.overrideWith((ref) {
        return ProviderEntriesNotifier();
      }),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: const MessageSearchPage(),
    ),
  );
}

void main() {
  group('MessageSearchPage - Unit: search logic', () {
    test('searchMessageContents finds matches across conversations', () {
      final convs = _createTestConversations();
      final query = 'Flutter';

      final results = MessageSearchPage.searchMessageContents(convs, query);

      // Flutter appears in conv1 (msg-1, msg-2) and conv3 (msg-5, msg-7)
      expect(results.length, 2);

      // Both have 2 matches; sorted by title: "Flutter讨论" < "编程学习"
      expect(results[0].conversation.id, 'conv-1');
      expect(results[1].conversation.id, 'conv-3');

      // Check matches
      expect(results[0].matches.length, 2);
      expect(results[1].matches.length, 2);
    });

    test('searchMessageContents is case-insensitive', () {
      final convs = _createTestConversations();
      final query = 'flutter';

      final results = MessageSearchPage.searchMessageContents(convs, query);

      expect(results.length, 2);
      expect(results[0].matches.length, 2);
    });

    test('searchMessageContents returns empty for no matches', () {
      final convs = _createTestConversations();
      final query = 'nonexistent';

      final results = MessageSearchPage.searchMessageContents(convs, query);

      expect(results, isEmpty);
    });

    test('searchMessageContents returns empty for empty query', () {
      final convs = _createTestConversations();
      final query = '';

      final results = MessageSearchPage.searchMessageContents(convs, query);

      expect(results, isEmpty);
    });

    test('searchMessageContents finds single match', () {
      final convs = _createTestConversations();
      final query = '天气';

      final results = MessageSearchPage.searchMessageContents(convs, query);

      expect(results.length, 1);
      expect(results[0].conversation.id, 'conv-2');
      expect(results[0].matches.length, 2); // msg-3: "天气", msg-4: "天气"
    });

    test('searchMessageContents matchStart and matchEnd are correct', () {
      final convs = _createTestConversations();
      final query = 'Flutter';

      final results = MessageSearchPage.searchMessageContents(convs, query);

      // conv1, msg-1: "Flutter是什么框架？" -> match at start=0, end=7
      final conv1Result = results.firstWhere(
        (r) => r.conversation.id == 'conv-1',
      );
      final msg1Match = conv1Result.matches.firstWhere(
        (m) => m.message.id == 'msg-1',
      );
      expect(msg1Match.matchStart, 0);
      expect(msg1Match.matchEnd, 7);
    });

    test('searchMessageContents handles multiple matches in same message', () {
      final conv = Conversation(
        id: 'conv-multi',
        title: '重复测试',
        messages: [
          ChatMessage(id: 'msg-multi', role: 'user', content: 'test test test'),
        ],
      );

      final results = MessageSearchPage.searchMessageContents([conv], 'test');
      expect(results.length, 1);
      expect(results[0].matches.length, 3);
    });

    test('searchMessageContents orders results by match count descending', () {
      final conv1 = Conversation(
        id: 'conv-a',
        title: 'A对话',
        messages: [
          ChatMessage(id: 'a1', role: 'user', content: 'apple banana'),
          ChatMessage(id: 'a2', role: 'user', content: 'apple pie'),
        ],
      );
      final conv2 = Conversation(
        id: 'conv-b',
        title: 'B对话',
        messages: [ChatMessage(id: 'b1', role: 'user', content: 'apple')],
      );

      final results = MessageSearchPage.searchMessageContents([
        conv1,
        conv2,
      ], 'apple');
      expect(results.length, 2);
      // conv-a has 2 matches (a1, a2), conv-b has 1 match (b1)
      expect(results[0].conversation.id, 'conv-a');
      expect(results[1].conversation.id, 'conv-b');
    });
  });

  group('MessageSearchPage - Widget', () {
    testWidgets('retries a failed repository search with the active query', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final repository = _ToggleFailingSearchRepository();
      await repository.initialize();
      await repository.importConversation(
        ConversationRecordAdapter.fromLegacyMap({
          'id': 'retry-search',
          'title': 'Retry Search',
          'messages': [
            ChatMessage(
              id: 'retry-message',
              role: 'user',
              content: 'retry-token appears after recovery',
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
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const MessageSearchPage(),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      repository.failMessageReads = true;
      await tester.enterText(find.byType(TextField), 'retry-token');
      await tester.pump(const Duration(milliseconds: 300));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('搜索失败，请稍后重试'), findsOneWidget);
      expect(find.text('重试搜索'), findsOneWidget);

      repository.failMessageReads = false;
      await tester.tap(find.text('重试搜索'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('搜索失败，请稍后重试'), findsNothing);
      expect(find.text('Retry Search'), findsOneWidget);
      expect(
        find.textContaining('retry-token appears after recovery'),
        findsOneWidget,
      );
    });

    testWidgets('localizes search chrome and preserves conversation content', (
      tester,
    ) async {
      await tester.pumpWidget(createMessageSearchTestApp());
      await tester.pumpAndSettle();

      final searchField = tester.widget<TextField>(find.byType(TextField));
      expect(searchField.statesController, isNotNull);
      expect(searchField.decoration!.hint, isA<ExcludeSemantics>());
      expect(
        (searchField.decoration!.hint! as ExcludeSemantics).child,
        isA<ConstrainedInputHint>(),
      );

      expect(find.text('全局消息搜索'), findsOneWidget);
      expect(find.text('输入关键词搜索所有对话中的消息'), findsOneWidget);

      await tester.pumpWidget(
        createMessageSearchTestApp(locale: const Locale('en', 'US')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Search Messages'), findsOneWidget);
      expect(
        find.text('Type a keyword to search messages in all conversations'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField), 'Flutter');
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Flutter',
      );

      expect(find.text('2 matches'), findsNWidgets(2));
      expect(find.text('Flutter讨论'), findsOneWidget);
      final snippets = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((richText) => richText.text.toPlainText());
      expect(
        snippets.any((snippet) => snippet.contains('Flutter是什么框架？')),
        isTrue,
      );
    });

    testWidgets(
      'maps Unicode-expanded search offsets to the highlighted text',
      (tester) async {
        final conversation = Conversation(
          id: 'unicode-search',
          title: 'Unicode search',
          messages: [
            ChatMessage(
              id: 'unicode-message',
              role: 'user',
              content: '\u0130x foo',
              createdAt: DateTime(2025, 1, 1),
            ),
          ],
        );
        await tester.pumpWidget(
          createMessageSearchTestApp(conversations: [conversation]),
        );
        await tester.enterText(find.byType(TextField), 'x');
        await tester.pumpAndSettle();

        final results = MessageSearchPage.searchMessageContents([
          conversation,
        ], 'x');
        final match = results.single.matches.single;
        expect((match.matchStart, match.matchEnd), (1, 2));
        expect(
          match.message.content.substring(match.matchStart, match.matchEnd),
          'x',
        );

        final snippet = tester
            .widgetList<ConstrainedText>(find.byType(ConstrainedText))
            .singleWhere((text) => text.data == '\u0130x foo');
        expect(snippet.data, '\u0130x foo');
        final spans = snippet.highlightedText!.children!;
        final highlighted = spans.where(
          (span) => span.style?.backgroundColor == Colors.yellow,
        );
        expect(highlighted, hasLength(1));
        expect(highlighted.single.toPlainText(), 'x');
      },
    );

    testWidgets('shows no results state when no matches', (tester) async {
      await tester.pumpWidget(createMessageSearchTestApp());
      await tester.pump();

      // Enter non-matching query
      await tester.enterText(find.byType(TextField), 'zzzznotfound');
      await tester.pumpAndSettle();

      // Should show empty state
      expect(find.text('未找到匹配的消息'), findsOneWidget);
    });

    testWidgets('shows initial state for whitespace-only query', (
      tester,
    ) async {
      await tester.pumpWidget(createMessageSearchTestApp());
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pumpAndSettle();

      expect(find.text('输入关键词搜索所有对话中的消息'), findsOneWidget);
      expect(find.text('未找到匹配的消息'), findsNothing);
    });

    testWidgets('tapping search result returns data via Navigator.pop', (
      tester,
    ) async {
      // Use a navigator observer to check the result
      Map<String, dynamic>? poppedResult;

      SharedPreferences.setMockInitialValues({});
      final convs = _createTestConversations();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            conversationsProvider.overrideWith((ref) {
              final notifier = ConversationsNotifier(ref);
              notifier.state = convs;
              return notifier;
            }),
            providerEntriesProvider.overrideWith((ref) {
              return ProviderEntriesNotifier();
            }),
          ],
          child: MaterialApp(
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  final result = await Navigator.push<Map<String, dynamic>>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const MessageSearchPage(),
                    ),
                  );
                  poppedResult = result;
                },
                child: const Text('Open Search'),
              ),
            ),
          ),
        ),
      );

      // Tap button to open search page
      await tester.tap(find.text('Open Search'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Enter search query
      await tester.enterText(find.byType(TextField), 'Flutter');
      await tester.pumpAndSettle();

      // Tap the first result item
      await tester.tap(find.text('编程学习').first);
      await tester.pumpAndSettle();

      // Verify result was returned
      expect(poppedResult, isNotNull);
      expect(poppedResult!['query'], 'Flutter');
      expect(poppedResult!['conversationId'], 'conv-3');
    });

    testWidgets('search updates as user types', (tester) async {
      await tester.pumpWidget(createMessageSearchTestApp());
      await tester.pump();

      // Type partial query
      await tester.enterText(find.byType(TextField), 'F');
      await tester.pumpAndSettle();

      // Should show results for "F" (matches "Flutter" and "框架")
      expect(find.text('Flutter讨论'), findsOneWidget);

      // Clear and type different query
      await tester.enterText(find.byType(TextField), '天气');
      await tester.pumpAndSettle();

      // Should show weather conversation only
      expect(find.text('天气咨询'), findsOneWidget);
      expect(find.text('Flutter讨论'), findsNothing);
    });
  });

  group('Conversation search unit tests', () {
    test('SearchResultMatch has correct match positions', () {
      final convs = _createTestConversations();
      final results = MessageSearchPage.searchMessageContents(convs, 'Flutter');

      for (final result in results) {
        for (final match in result.matches) {
          expect(match.matchStart, greaterThanOrEqualTo(0));
          expect(match.matchEnd, greaterThan(match.matchStart));
          expect(
            match.matchEnd,
            lessThanOrEqualTo(match.message.content.length),
          );
        }
      }
    });

    test('getSnippet returns correct text around match', () {
      final convs = _createTestConversations();
      final results = MessageSearchPage.searchMessageContents(convs, 'Flutter');

      for (final result in results) {
        for (final match in result.matches) {
          final snippet = MessageSearchPage.getSnippet(
            match.message.content,
            match.matchStart,
            match.matchEnd,
          );
          expect(snippet, contains('Flutter'));
          expect(snippet.length, greaterThan(0));
        }
      }
    });

    test('getSnippet truncates long text', () {
      final longText = '${'A' * 50}Flutter${'B' * 50}';
      final snippet = MessageSearchPage.getSnippet(longText, 50, 57);
      expect(snippet, contains('Flutter'));
      // Should be truncated (total context 40+40+7=87 chars max)
      expect(snippet.length, lessThanOrEqualTo(90));
    });

    test('getSnippet handles text near start', () {
      final text = 'Flutter is great';
      final snippet = MessageSearchPage.getSnippet(text, 0, 7);
      expect(snippet, 'Flutter is great');
    });

    test('getSnippet handles text near end', () {
      final text = 'I love Flutter';
      final snippet = MessageSearchPage.getSnippet(text, 7, 14);
      expect(snippet, 'I love Flutter');
    });
  });

  group('In-conversation search offset tests', () {
    test('matches sigma query in Greek word ending with capital sigma', () {
      expect(caseInsensitiveMatchOffsets('ΟΣ', 'σ'), [(1, 2)]);
    });

    test('matches final sigma query against capital sigma', () {
      expect(caseInsensitiveMatchOffsets('Σ', 'ς'), [(0, 1)]);
    });

    test(
      'sigma matches preserve UTF-16 offsets after supplementary characters',
      () {
        expect(caseInsensitiveMatchOffsets('😀ΟΣ', 'σ'), [(3, 4)]);
      },
    );

    test('case-insensitive offsets map expanded lowercase to source text', () {
      final text = '\u0130x foo';
      String lowercaseWithExpansion(String value) =>
          value.replaceAll('\u0130', 'i\u0307').toLowerCase();

      final foldedText = lowercaseWithExpansion(text);
      final oldStart = foldedText.indexOf('x');
      expect(text.substring(oldStart, oldStart + 1), ' ');

      final matches = caseInsensitiveMatchOffsetsForTesting(
        text,
        'x',
        lowercase: lowercaseWithExpansion,
      );
      expect(matches, [(1, 2)]);
      expect(text.substring(matches.single.$1, matches.single.$2), 'x');

      final ordinaryMatches = caseInsensitiveMatchOffsets('Hi hi', 'HI');
      expect(ordinaryMatches, [(0, 2), (3, 5)]);

      final repeatedText = List.filled(2000, '\u0130x').join();
      final repeatedMatches = caseInsensitiveMatchOffsets(repeatedText, 'x');
      expect(repeatedMatches, hasLength(2000));
      expect(repeatedMatches.first, (1, 2));
      expect(repeatedMatches.last, (3999, 4000));
    });
  });
}
