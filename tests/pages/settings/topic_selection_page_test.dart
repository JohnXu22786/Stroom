// Merged from: topic_selection_drag_sort_test.dart, topic_selection_merged_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/local_skill.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/topic_selection_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/temporary_countdown_capsule.dart';
import 'package:stroom/widgets/search_panel.dart';

/// Creates a test app simulating the topic selection page.
Widget createTestApp({
  List<Assistant>? assistants,
  String? selectedAssistantId,
  List<Conversation>? conversations,
  String? activeConversationId,
  Locale locale = const Locale('zh', 'CN'),
  double textScaleFactor = 1,
  bool disableAnimations = false,
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      if (assistants != null)
        assistantProvider.overrideWith((ref) {
          final notifier = AssistantsNotifier();
          notifier.state = assistants;
          return notifier;
        }),
      if (selectedAssistantId != null)
        selectedAssistantIdProvider.overrideWith((ref) => selectedAssistantId),
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        if (conversations != null) {
          notifier.state = conversations;
        }
        return notifier;
      }),
      if (activeConversationId != null)
        activeConversationIdProvider.overrideWith(
          (ref) => activeConversationId,
        ),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScaleFactor),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: TopicSelectionPage(),
    ),
  );
}

/// Creates a test app simulating the chat tab's nested Navigator structure,
/// starting at the (merged) TopicSelectionPage with pre-selected assistant.
Widget createMergedTopicTestApp({
  List<Assistant>? assistants,
  String? selectedAssistantId,
  List<Conversation>? conversations,
  String? activeConversationId,
  Locale locale = const Locale('zh', 'CN'),
}) {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      if (assistants != null)
        assistantProvider.overrideWith((ref) {
          final notifier = AssistantsNotifier();
          notifier.state = assistants;
          return notifier;
        }),
      if (selectedAssistantId != null)
        selectedAssistantIdProvider.overrideWith((ref) => selectedAssistantId),
      conversationsProvider.overrideWith((ref) {
        final notifier = ConversationsNotifier(ref);
        if (conversations != null) {
          notifier.state = conversations;
        }
        return notifier;
      }),
      if (activeConversationId != null)
        activeConversationIdProvider.overrideWith(
          (ref) => activeConversationId,
        ),
    ],
    child: MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Navigator(
        initialRoute: '/topic-selection',
        onGenerateRoute: (settings) {
          switch (settings.name) {
            case '/topic-selection':
              return MaterialPageRoute(
                builder: (_) => const TopicSelectionPage(),
                settings: settings,
              );
            case '/chat':
              return MaterialPageRoute(
                builder: (_) =>
                    const Scaffold(body: Center(child: Text('Chat Page Mock'))),
                settings: settings,
              );
            default:
              return MaterialPageRoute(
                builder: (_) =>
                    const Scaffold(body: Center(child: Text('Unknown'))),
                settings: settings,
              );
          }
        },
      ),
    ),
  );
}

void main() {
  test(
    'assistant update check error is localized and retains its details',
    () async {
      const error = 'network unavailable';
      final english = await AppLocalizations.delegate.load(
        const Locale('en', 'US'),
      );
      final chinese = await AppLocalizations.delegate.load(
        const Locale('zh', 'CN'),
      );

      expect(
        english.topicAssistantUpdateCheckFailed(error),
        'Assistant update check failed: $error',
      );
      expect(
        chinese.topicAssistantUpdateCheckFailed(error),
        '检查助手更新失败：$error',
      );
    },
  );

  testWidgets('pending official update exposes required safety review', (
    tester,
  ) async {
    await tester.pumpWidget(createTestApp(
      locale: const Locale('en', 'US'),
      assistants: [
        Assistant(
          id: 'reviewed-official',
          name: 'Reviewed official assistant',
          prompt: 'Current prompt',
          official: true,
          officialCatalogId: 'official-reviewed',
          remoteSecurityReview: true,
          skills: [
            const LocalSkill(
              id: 'assistant-review',
              name: 'Research',
              description: 'Current research',
              body: 'Use current sources.',
            ),
          ],
          pendingOfficialPrompt: 'Updated prompt',
          pendingOfficialVersion: '2.0.0',
          pendingOfficialSha256: 'catalog-metadata-only',
          pendingOfficialSkills: [
            const LocalSkill(
              id: 'assistant-review',
              name: 'Research',
              description: 'Updated research',
              body: 'Use primary sources.',
            ),
          ],
        ),
      ],
      selectedAssistantId: 'reviewed-official',
    ));
    await tester.pumpAndSettle();

    expect(find.text('Official assistant update'), findsOneWidget);
    expect(find.textContaining('requires a safety review'), findsOneWidget);
    expect(find.textContaining('Current prompt'), findsOneWidget);
    expect(find.textContaining('Updated prompt'), findsOneWidget);
    expect(find.textContaining('Assistant skills changed'), findsOneWidget);
    expect(find.textContaining('Use primary sources.'), findsOneWidget);
  });

  testWidgets('unsubscribed official assistant hides pending update on entry', (
    tester,
  ) async {
    await tester.pumpWidget(createTestApp(
      locale: const Locale('en', 'US'),
      assistants: [
        Assistant(
          id: 'unsubscribed-official',
          name: 'Official assistant',
          prompt: 'Current prompt',
          official: true,
          remoteUpdatePolicy: 'off',
          pendingOfficialPrompt: 'Updated prompt',
          pendingOfficialVersion: '2.0.0',
        ),
      ],
      selectedAssistantId: 'unsubscribed-official',
    ));
    await tester.pumpAndSettle();

    expect(find.text('Official assistant update'), findsNothing);
  });

  testWidgets('a pending update cannot overwrite an edit made during review',
      (tester) async {
    await tester.pumpWidget(createTestApp(
      locale: const Locale('en', 'US'),
      assistants: [
        Assistant(
            id: 'edited',
            name: 'Assistant',
            prompt: 'Original',
            official: true,
            pendingOfficialPrompt: 'Replacement',
            pendingOfficialVersion: '2.0.0')
      ],
      selectedAssistantId: 'edited',
    ));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
        tester.element(find.byType(TopicSelectionPage)));
    scope
        .read(assistantProvider.notifier)
        .updateAssistant(id: 'edited', prompt: 'New local edit');
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(scope.read(assistantProvider).single.prompt, 'New local edit');
  });

  group('Topic selection localization', () {
    for (final locale in [const Locale('en', 'US'), const Locale('zh', 'CN')]) {
      testWidgets('localizes selection controls and empty state for $locale', (
        tester,
      ) async {
        await tester.pumpWidget(createTestApp(
          locale: locale,
          assistants: [
            Assistant(
              id: 'localized-assistant',
              name: 'Assistant',
              prompt: 'Keep this prompt unchanged',
              emoji: '🤖',
            ),
          ],
          selectedAssistantId: 'localized-assistant',
        ));
        await tester.pump();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(TopicSelectionPage)),
        )!;
        expect(find.text(l10n.conversationSelectTitle), findsOneWidget);
        expect(find.byTooltip(l10n.conversationSearch), findsOneWidget);
        expect(find.text(l10n.topicSelectionEmptyTitle), findsOneWidget);
        expect(find.text(l10n.topicSelectionEmptyMessage), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, l10n.topicSelectionNewTopic),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip(l10n.conversationSearch));
        await tester.pumpAndSettle();
        expect(find.text(l10n.searchPanelHint), findsOneWidget);
      });
    }
  });

  testWidgets('search panel uses localized labels', (tester) async {
    await tester.pumpWidget(MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      locale: const Locale('en', 'US'),
      home: Scaffold(
        body: SearchPanel(
          conversations: const [],
          onConversationSelected: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Search conversations'), findsOneWidget);
    expect(find.text('Enter a keyword...'), findsOneWidget);
  });

  testWidgets('search panel treats whitespace-only input as an empty query', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SearchPanel(
            conversations: [Conversation(title: 'Conversation')],
            onConversationSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    final l10n = AppLocalizations.of(tester.element(find.byType(SearchPanel)))!;
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();

    expect(find.text(l10n.searchPanelPrompt), findsOneWidget);
    expect(find.text(l10n.searchPanelNoResults), findsNothing);
    expect(find.text(l10n.searchPanelResults(0)), findsNothing);
  });

  testWidgets('search panel counts matches for padded content queries', (
    tester,
  ) async {
    final conversation = Conversation(
      title: 'Conversation',
      messages: [ChatMessage(role: 'user', content: 'needle needle')],
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SearchPanel(
            conversations: [conversation],
            onConversationSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    final l10n = AppLocalizations.of(tester.element(find.byType(SearchPanel)))!;
    await tester.tap(find.byType(FilterChip).at(1));
    await tester.pump();
    await tester.enterText(find.byType(TextField), ' needle ');
    await tester.pump();

    expect(find.text(l10n.searchPanelResults(1)), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('search panel heading handles long text at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('de', 'DE'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(1.25),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: SearchPanel(
          conversations: const [],
          onConversationSelected: (_) {},
        ),
      ),
    ));
    await tester.pump();

    final l10n = AppLocalizations.of(tester.element(find.byType(SearchPanel)))!;
    final title = find.byWidgetPredicate(
      (widget) =>
          widget is ConstrainedText && widget.data == l10n.searchPanelTitle,
    );
    expect(title, findsOneWidget);
    final header = find.ancestor(of: title, matching: find.byType(Row)).first;
    expect(
      tester.getRect(title).right,
      lessThanOrEqualTo(tester.getRect(header).right + 0.01),
    );
    expect(
      tester.takeException()?.toString() ?? '',
      isNot(contains('search_panel.dart:84')),
    );
  });

  testWidgets('search result metadata fits a narrow enlarged-text row', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final conversation = Conversation(
      id: 'search-result',
      title: 'Matching conversation',
      updatedAt: DateTime(2026, 11, 22, 12, 34),
      messages: [
        ChatMessage(role: 'user', content: 'needle'),
        ChatMessage(role: 'assistant', content: 'reply'),
      ],
    );
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(brightness),
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
          darkTheme: ThemeData(
            colorSchemeSeed: Colors.blue,
            brightness: Brightness.dark,
            useMaterial3: true,
          ),
          themeMode:
              brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.8)),
            child: child!,
          ),
          home: Scaffold(
            body: SearchPanel(
              conversations: [conversation],
              onConversationSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Matching');
      await tester.pump();

      expect(find.text('Matching conversation'), findsOneWidget);
      expect(find.byIcon(Icons.message_outlined), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      final date = find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedText && widget.data == '2026-11-22 12:34',
      );
      expect(date, findsOneWidget);
      expect(
        tester.getRect(find.byIcon(Icons.message_outlined)).top,
        greaterThanOrEqualTo(tester.getRect(date).bottom),
      );
      final exception = tester.takeException();
      expect(exception, isNull,
          reason: '$brightness: ${exception?.toString()}');
    }
  });

  testWidgets(
    'search panel bounds long German filters and result count at narrow width',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('de', 'DE'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.25)),
            child: child!,
          ),
          home: Scaffold(
            body: SearchPanel(
              conversations: const [],
              onConversationSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(SearchPanel)),
      )!;
      final chips =
          tester.widgetList<FilterChip>(find.byType(FilterChip)).toList();
      expect(chips, hasLength(2));
      final firstChip = find.byType(FilterChip).first;
      final initialFirstChipLeft = tester.getRect(firstChip).left;
      final rowException = tester.takeException();
      expect(rowException, isNull, reason: rowException?.toString());

      final contentChip = find.byType(FilterChip).at(1);
      await tester.tap(contentChip);
      await tester.pump();
      expect(tester.widget<FilterChip>(contentChip).selected, isTrue);

      await tester.enterText(find.byType(TextField), 'needle');
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(l10n.searchPanelResults(0)), findsOneWidget);
      expect(tester.getRect(firstChip).left, initialFirstChipLeft);
      final chipRects = [
        tester.getRect(find.byType(FilterChip).at(0)),
        tester.getRect(find.byType(FilterChip).at(1)),
      ];
      expect(chipRects[1].left, greaterThanOrEqualTo(chipRects[0].right));
      final resultsLabel = find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedText &&
            widget.data == l10n.searchPanelResults(0),
      );
      expect(resultsLabel, findsOneWidget);
      expect(tester.getRect(resultsLabel).right, lessThanOrEqualTo(304.01));
      expect(tester.takeException(), isNull);
      final filterLabels = find.byWidgetPredicate(
        (widget) =>
            widget is ConstrainedText &&
            (widget.data == l10n.searchPanelByTitle ||
                widget.data == l10n.searchPanelByContent),
      );
      expect(filterLabels, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final label = filterLabels.at(i);
        expect(tester.getRect(label).width.isFinite, isTrue);
        expect(tester.getRect(label).right, lessThanOrEqualTo(304.01));
      }
    },
  );

  testWidgets('search panel fitting Spanish filters remain stationary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('es', 'ES'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SearchPanel(
            conversations: const [],
            onConversationSelected: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    final l10n = AppLocalizations.of(tester.element(find.byType(SearchPanel)))!;
    final titleLabel = find.byWidgetPredicate(
      (widget) =>
          widget is ConstrainedText && widget.data == l10n.searchPanelByTitle,
    );
    final contentLabel = find.byWidgetPredicate(
      (widget) =>
          widget is ConstrainedText && widget.data == l10n.searchPanelByContent,
    );
    expect(titleLabel, findsOneWidget);
    expect(contentLabel, findsOneWidget);
    final titleText = find.descendant(
      of: titleLabel,
      matching: find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == l10n.searchPanelByTitle,
      ),
    );
    final contentText = find.descendant(
      of: contentLabel,
      matching: find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == l10n.searchPanelByContent,
      ),
    );
    final initialTitlePosition = tester.getTopLeft(titleText);
    final initialContentPosition = tester.getTopLeft(contentText);

    await tester.pump(const Duration(seconds: 5));

    expect(tester.getTopLeft(titleText), initialTitlePosition);
    expect(tester.getTopLeft(contentText), initialContentPosition);
    expect(tester.getRect(titleLabel).right, lessThanOrEqualTo(304.01));
    expect(tester.getRect(contentLabel).right, lessThanOrEqualTo(304.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('temporary conversation shows countdown before its title',
      (tester) async {
    final temporaryTopic = Conversation(
      id: 'temp-topic',
      title: '临时标题',
      assistantId: 'test-asst',
      isTemporary: true,
      temporaryExpiresAt: DateTime.now().add(kTemporaryConversationDuration),
    );

    await tester.pumpWidget(createTestApp(
      assistants: [
        Assistant(
          id: 'test-asst',
          name: '助手',
          prompt: 'P',
          emoji: '🤖',
          description: '助手',
        ),
      ],
      selectedAssistantId: 'test-asst',
      conversations: [temporaryTopic],
    ));
    await tester.pump();

    final countdown = find.byType(TemporaryCountdownCapsule);
    expect(countdown, findsOneWidget);
    expect(find.text('60:00'), findsOneWidget);
    expect(
      tester.getTopLeft(countdown).dx,
      lessThan(tester.getTopLeft(find.text('临时标题')).dx),
    );
  });

  group('TopicSelectionPage - Long-press drag sort', () {
    testWidgets(
        'items are NOT wrapped in ReorderableDelayedDragStartListener when in selection mode',
        (tester) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话A',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-asst',
      );

      await tester.pumpWidget(createTestApp(
        assistants: [
          Assistant(
              id: 'test-asst',
              name: '助手',
              prompt: 'P',
              emoji: '🤖',
              description: '助手'),
        ],
        selectedAssistantId: 'test-asst',
        conversations: [conv1],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Enter selection mode via the checklist button
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // In selection mode, there should be NO ReorderableDelayedDragStartListener
      expect(find.byType(ReorderableDelayedDragStartListener), findsNothing);
    });

    testWidgets(
        'checklist button still enters selection mode (long press removed for drag)',
        (tester) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话A',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-asst',
      );

      await tester.pumpWidget(createTestApp(
        assistants: [
          Assistant(
              id: 'test-asst',
              name: '助手',
              prompt: 'P',
              emoji: '🤖',
              description: '助手'),
        ],
        selectedAssistantId: 'test-asst',
        conversations: [conv1],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the checklist button to enter selection mode
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should now show close icon (indicating selection mode is active)
      expect(find.byIcon(Icons.close), findsOneWidget);

      // Should show delete button (since no items are selected, it should be disabled)
      expect(find.byIcon(Icons.delete), findsOneWidget);
    });

    testWidgets('selection mode allows tapping items to select them',
        (tester) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话A',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-asst',
      );
      final conv2 = Conversation(
        id: 'conv-2',
        title: '对话B',
        updatedAt: DateTime(2026, 6, 2),
        assistantId: 'test-asst',
      );

      await tester.pumpWidget(createTestApp(
        assistants: [
          Assistant(
              id: 'test-asst',
              name: '助手',
              prompt: 'P',
              emoji: '🤖',
              description: '助手'),
        ],
        selectedAssistantId: 'test-asst',
        conversations: [conv1, conv2],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Enter selection mode via checklist button
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show checkboxes now
      expect(find.byType(Checkbox), findsNWidgets(2));

      // Tap the first conversation title to select it
      await tester.tap(find.text('对话A'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // AppBar title should show "已选 1 个"
      expect(find.text('已选 1 个'), findsOneWidget);
    });

    testWidgets('pin toggle still works', (tester) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话A',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-asst',
      );

      await tester.pumpWidget(createTestApp(
        assistants: [
          Assistant(
              id: 'test-asst',
              name: '助手',
              prompt: 'P',
              emoji: '🤖',
              description: '助手'),
        ],
        selectedAssistantId: 'test-asst',
        conversations: [conv1],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Initially not pinned - should show push_pin_outlined
      expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);

      // Tap the pin button
      await tester.tap(find.byIcon(Icons.push_pin_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // After pinning, should show push_pin (filled)
      // There should be at least one push_pin icon (could be multiple in the UI)
      expect(find.byIcon(Icons.push_pin), findsWidgets);
    });

    testWidgets('popup menu (more_vert) still works', (tester) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话A',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-asst',
      );

      await tester.pumpWidget(createTestApp(
        assistants: [
          Assistant(
              id: 'test-asst',
              name: '助手',
              prompt: 'P',
              emoji: '🤖',
              description: '助手'),
        ],
        selectedAssistantId: 'test-asst',
        conversations: [conv1],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the more_vert button
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Popup menu items should appear
      expect(find.text('重命名'), findsOneWidget);
      expect(find.text('置顶'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
    });
  });

  group('TopicSelectionPage - Reorder logic', () {
    testWidgets('exiting selection mode returns to drag mode', (tester) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话A',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-reorder',
      );

      await tester.pumpWidget(createTestApp(
        assistants: [
          Assistant(
              id: 'test-reorder',
              name: '助手',
              prompt: 'P',
              emoji: '🤖',
              description: '助手'),
        ],
        selectedAssistantId: 'test-reorder',
        conversations: [conv1],
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Initially in drag mode - ReorderableDelayedDragStartListener present
      expect(find.byType(ReorderableDelayedDragStartListener), findsOneWidget);

      // Enter selection mode
      await tester.tap(find.byIcon(Icons.checklist));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Drag listener gone, checkbox present
      expect(find.byType(ReorderableDelayedDragStartListener), findsNothing);
      expect(find.byType(Checkbox), findsOneWidget);

      // Exit selection mode
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Drag listener back, checkbox gone
      expect(find.byType(ReorderableDelayedDragStartListener), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
    });
  });

  testWidgets('rename dialog reveals the full hint on its editable field', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final conversation = Conversation(
      id: 'rename-hint-conv',
      title: '',
      updatedAt: DateTime(2026, 6, 1),
      assistantId: 'rename-hint-assistant',
    );
    await tester.pumpWidget(createTestApp(
      assistants: [
        Assistant(
          id: 'rename-hint-assistant',
          name: 'Assistant',
          prompt: 'P',
          emoji: '🤖',
          description: 'Assistant',
        ),
      ],
      selectedAssistantId: 'rename-hint-assistant',
      conversations: [conversation],
      locale: const Locale('de', 'DE'),
      textScaleFactor: 1.8,
      disableAnimations: true,
    ));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(TopicSelectionPage)),
    )!;

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.actionRename));
    await tester.pumpAndSettle();

    final field = find.byType(TextField).last;
    final editable = find.descendant(
      of: field,
      matching: find.byType(EditableText),
    );
    final semantics = tester.ensureSemantics();
    final hint = l10n.conversationRenameHint;
    final hintWidget = tester.widget<ConstrainedText>(find.byWidgetPredicate(
      (widget) => widget is ConstrainedText && widget.data == hint,
    ));
    final hintSlot = tester.getSize(find.byType(ConstrainedInputHint));
    final measuredHint = TextPainter(
      text: TextSpan(text: hint, style: hintWidget.style),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(1.8),
      maxLines: hintWidget.maxLines,
    )..layout(maxWidth: hintSlot.width);
    expect(measuredHint.didExceedMaxLines, isTrue);
    debugPrint(
      'topic rename hint=$hint slot=$hintSlot exceeded=${measuredHint.didExceedMaxLines}',
    );
    final fieldData = tester.getSemantics(editable).getSemanticsData();
    final fieldHint = fieldData.hint;
    expect(fieldHint, hint);
    expect(hint.allMatches(fieldHint).length, 1);
    expect(fieldData.hasAction(SemanticsAction.tap), isTrue);
    expect(fieldData.hasAction(SemanticsAction.setText), isTrue);
    expect(fieldData.hasAction(SemanticsAction.setSelection), isTrue);
    await tester.enterText(field, 'Neuer Name');
    await tester.pump();
    expect(tester.getSemantics(editable).getSemanticsData().hint, hint);
    expect(tester.widget<EditableText>(editable).controller.text, 'Neuer Name');
    semantics.dispose();
    await tester.tap(find.text(l10n.actionConfirm).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.takeException(), isNull);
  });

  group('Merged SelectConversationPage - Features', () {
    testWidgets('tapping bottom new topic button navigates to chat', (
      tester,
    ) async {
      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-id-9',
              name: '助手I',
              prompt: 'P9',
              emoji: '🤖',
              description: 'II',
            ),
          ],
          selectedAssistantId: 'test-id-9',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      tester.takeException();

      // Tap the LAST "新话题" FilledButton (the bottom one)
      final newTopicButtons = find.widgetWithText(FilledButton, '新话题');
      expect(newTopicButtons, findsAtLeast(1));
      await tester.tap(newTopicButtons.last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      tester.takeException();

      // Should navigate to chat page
      expect(find.text('Chat Page Mock'), findsOneWidget);
    });

    testWidgets('tapping a conversation card navigates to chat page', (
      tester,
    ) async {
      final conv1 = Conversation(
        id: 'conv-1',
        title: '对话1',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-id-6',
      );

      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-id-6',
              name: '助手F',
              prompt: 'P6',
              emoji: '🤖',
              description: 'FF',
            ),
          ],
          selectedAssistantId: 'test-id-6',
          conversations: [conv1],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the conversation card (normal mode — the else branch of the
      // selection-mode conditional tap handler)
      await tester.tap(find.text('对话1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should navigate to chat page
      expect(find.text('Chat Page Mock'), findsOneWidget);
    });

    testWidgets(
      'search panel filters conversations by title when "搜标题" is selected',
      (tester) async {
        final conv1 = Conversation(
          id: 'conv-s1',
          title: '机器学习基础',
          updatedAt: DateTime(2026, 6, 1),
          assistantId: 'test-search-filter',
        );
        final conv2 = Conversation(
          id: 'conv-s2',
          title: '深度学习',
          updatedAt: DateTime(2026, 6, 2),
          assistantId: 'test-search-filter',
        );

        await tester.pumpWidget(
          createMergedTopicTestApp(
            assistants: [
              Assistant(
                id: 'test-search-filter',
                name: '助手筛选',
                prompt: 'P',
                emoji: '🔍',
                description: '筛选',
              ),
            ],
            selectedAssistantId: 'test-search-filter',
            conversations: [conv1, conv2],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Open search panel
        await tester.tap(find.byIcon(Icons.search));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // "搜标题" should be selected by default
        // Type search query
        await tester.enterText(find.byType(TextField), '机器');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Scope to the bottom sheet's DraggableScrollableSheet
        final sheet = find.byType(DraggableScrollableSheet);
        // Should show matching conversation "机器学习基础" in the search panel
        expect(
          find.descendant(of: sheet, matching: find.text('机器学习基础')),
          findsOneWidget,
        );
        // The matching card also appears on the main page behind the sheet
        // so total is 2, but within the sheet it's 1
        // Should NOT show non-matching "深度学习" in the search panel
        expect(
          find.descendant(of: sheet, matching: find.text('深度学习')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'search panel filters conversations by content when "搜内容" is selected',
      (tester) async {
        final conv1 = Conversation(
          id: 'conv-c1',
          title: '天气讨论',
          updatedAt: DateTime(2026, 6, 1),
          assistantId: 'test-content-search',
          messages: [
            ChatMessage(id: 'm1', role: 'user', content: '今天天气真好'),
            ChatMessage(id: 'm2', role: 'assistant', content: '是的，适合外出'),
          ],
        );
        final conv2 = Conversation(
          id: 'conv-c2',
          title: '编程问题',
          updatedAt: DateTime(2026, 6, 2),
          assistantId: 'test-content-search',
          messages: [
            ChatMessage(id: 'm3', role: 'user', content: 'Flutter怎么用'),
          ],
        );

        await tester.pumpWidget(
          createMergedTopicTestApp(
            assistants: [
              Assistant(
                id: 'test-content-search',
                name: '助手内容',
                prompt: 'P',
                emoji: '📝',
                description: '内容搜索',
              ),
            ],
            selectedAssistantId: 'test-content-search',
            conversations: [conv1, conv2],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Open search panel
        await tester.tap(find.byIcon(Icons.search));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Switch to "搜内容"
        await tester.tap(find.text('搜内容'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Type search query - should match content "今天天气真好"
        await tester.enterText(find.byType(TextField), '天气');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Scope to the bottom sheet's DraggableScrollableSheet
        final sheet = find.byType(DraggableScrollableSheet);
        // Should show conversation with matching content in the panel
        expect(
          find.descendant(of: sheet, matching: find.text('天气讨论')),
          findsOneWidget,
        );
        // Should NOT show non-matching in the panel
        expect(
          find.descendant(of: sheet, matching: find.text('编程问题')),
          findsNothing,
        );
      },
    );

    testWidgets('tapping a card in the search panel navigates to chat', (
      tester,
    ) async {
      final conv1 = Conversation(
        id: 'conv-nav',
        title: '搜索结果导航',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-nav-search',
      );

      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-nav-search',
              name: '助手导航',
              prompt: 'P',
              emoji: '🧭',
              description: '导航',
            ),
          ],
          selectedAssistantId: 'test-nav-search',
          conversations: [conv1],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Open search panel
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Enter a query to match the conversation title
      await tester.enterText(find.byType(TextField), '搜索');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the conversation card in the panel (scope to DraggableScrollableSheet)
      final sheet = find.byType(DraggableScrollableSheet);
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('搜索结果导航')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should navigate to chat page (panel closed, now on chat)
      expect(find.text('Chat Page Mock'), findsOneWidget);
    });

    testWidgets('search panel shows "没有找到匹配的对话" when no results', (
      tester,
    ) async {
      final conv1 = Conversation(
        id: 'conv-empty',
        title: '唯一对话',
        updatedAt: DateTime(2026, 6, 1),
        assistantId: 'test-empty-search',
      );

      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-empty-search',
              name: '助手空',
              prompt: 'P',
              emoji: '🔍',
              description: '空结果',
            ),
          ],
          selectedAssistantId: 'test-empty-search',
          conversations: [conv1],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Open search panel
      await tester.tap(find.byIcon(Icons.search));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Enter a query that matches nothing
      await tester.enterText(find.byType(TextField), 'ZZZZ_NO_MATCH');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show the no-results empty state
      expect(find.text('没有找到匹配的对话'), findsOneWidget);
    });

    testWidgets('assistant info bar tune button opens combined edit dialog', (
      tester,
    ) async {
      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-id-10',
              name: '助手J',
              prompt: 'P10',
              emoji: '🤖',
              description: 'JJ',
            ),
          ],
          selectedAssistantId: 'test-id-10',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tune button should exist
      expect(find.byIcon(Icons.tune), findsOneWidget);

      // Tap the tune button
      await tester.tap(find.byIcon(Icons.tune));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // The editor is a single form now; parameter settings are expanded on
      // demand instead of being in a separate tab.
      expect(find.text('编辑助手'), findsOneWidget);
      expect(find.text('助手名称'), findsOneWidget);
      expect(find.text('参数设置'), findsOneWidget);
      // Parameter fields remain hidden until their section is expanded.
      expect(find.text('温度 (Temperature)'), findsNothing);

      // Expanding 参数设置 exposes the parameter editor.
      await tester.ensureVisible(find.text('参数设置'));
      await tester.tap(find.text('参数设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('温度 (Temperature)'), findsOneWidget);

      expect(find.text('保存'), findsOneWidget);

      // The name remains editable in the same dialog while parameter
      // settings are open.
      final nameField = find.byType(TextField).first;
      await tester.enterText(nameField, '助手J 更新');
      await tester.pump();
      expect(
        tester.widget<TextField>(nameField).controller!.text,
        '助手J 更新',
      );
    });
  });

  group('Merged SelectConversationPage - Drag sort hint', () {
    testWidgets('hint is NOT shown when no assistant selected', (tester) async {
      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-hint-none',
              name: '助手无',
              prompt: 'P',
              emoji: '🤖',
              description: '无助手测试',
            ),
          ],
          selectedAssistantId: null,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Hint text should NOT be visible
      expect(find.text('长按拖拽即可调整对话顺序'), findsNothing);
    });

    testWidgets(
      'hint is positioned fixed below assistant card, not inside scrollable list',
      (tester) async {
        await tester.pumpWidget(
          createMergedTopicTestApp(
            assistants: [
              Assistant(
                id: 'test-hint-pos',
                name: '助手位置',
                prompt: 'P',
                emoji: '🤖',
                description: '位置测试',
              ),
            ],
            selectedAssistantId: 'test-hint-pos',
            conversations: [
              Conversation(
                id: 'c1',
                title: '对话1',
                updatedAt: DateTime(2026, 6, 1),
                assistantId: 'test-hint-pos',
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The hint text should be outside the ReorderableListView
        final reorderableList = find.byType(ReorderableListView);
        final hintInList = find.descendant(
          of: reorderableList,
          matching: find.text('长按拖拽即可调整对话顺序'),
        );
        expect(hintInList, findsNothing);

        // The hint should still be found on the page
        expect(find.text('长按拖拽即可调整对话顺序'), findsOneWidget);
      },
    );
  });

  group('Merged SelectConversationPage - Empty state', () {
    testWidgets('shows empty state when no conversations', (tester) async {
      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-id-11',
              name: '助手K',
              prompt: 'P11',
              emoji: '🤖',
              description: 'KK',
            ),
          ],
          selectedAssistantId: 'test-id-11',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show empty state text
      expect(find.text('暂无对话'), findsOneWidget);
      expect(find.text('创建一个新对话开始对话'), findsOneWidget);
    });
  });

  group('No assistant selected state', () {
    testWidgets('shows error state when no assistant is selected', (
      tester,
    ) async {
      await tester.pumpWidget(
        createMergedTopicTestApp(
          assistants: [
            Assistant(
              id: 'test-id-12',
              name: '助手L',
              prompt: 'P12',
              emoji: '🤖',
              description: 'LL',
            ),
          ],
          selectedAssistantId: null,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show error state
      expect(find.text('未选择助手'), findsOneWidget);
      expect(find.text('返回选择助手'), findsOneWidget);
    });
  });

  group(
    'Merged SelectConversationPage - Pinned topic preserves original time',
    () {
      testWidgets(
        'pinned topic shows original updatedAt date, not modified time',
        (tester) async {
          final originalTime = DateTime(2026, 5, 15, 10, 30, 0);
          final conv = Conversation(
            id: 'pinned-conv',
            title: '置顶对话',
            createdAt: DateTime(2026, 1, 1),
            updatedAt: originalTime,
            isPinned: true,
            assistantId: 'test-pin-time',
          );

          await tester.pumpWidget(
            createMergedTopicTestApp(
              assistants: [
                Assistant(
                  id: 'test-pin-time',
                  name: '时间助手',
                  prompt: 'P',
                  emoji: '⏰',
                  description: '测试',
                ),
              ],
              selectedAssistantId: 'test-pin-time',
              conversations: [conv],
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));

          // Should show the original date: 2026-05-15 10:30
          expect(find.textContaining('2026-05-15'), findsOneWidget);
          expect(find.textContaining('10:30'), findsOneWidget);
          // Pinned icon should be visible
          expect(find.byIcon(Icons.push_pin), findsAtLeast(1));
        },
      );

      testWidgets('non-pinned topic shows its own updatedAt date', (
        tester,
      ) async {
        final conv = Conversation(
          id: 'normal-conv',
          title: '普通对话',
          createdAt: DateTime(2026, 2, 1),
          updatedAt: DateTime(2026, 3, 20, 14, 45),
          isPinned: false,
          assistantId: 'test-non-pin-time',
        );

        await tester.pumpWidget(
          createMergedTopicTestApp(
            assistants: [
              Assistant(
                id: 'test-non-pin-time',
                name: '普通助手',
                prompt: 'P',
                emoji: '📋',
                description: '测试',
              ),
            ],
            selectedAssistantId: 'test-non-pin-time',
            conversations: [conv],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Should show the original date: 2026-03-20 14:45
        expect(find.textContaining('2026-03-20'), findsOneWidget);
        expect(find.textContaining('14:45'), findsOneWidget);
        expect(find.text('普通对话'), findsOneWidget);
      });
    },
  );
}
