import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/message_search_page.dart';
import 'package:stroom/pages/assistant_selection_page.dart'
    show ChatTabVisibility;
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/utils/provider_model_identity.dart';
import 'package:stroom/widgets/constrained_text.dart';

const title = 'Planning an extended field research visit to the mountains';
Widget shell(
        {Brightness brightness = Brightness.light,
        bool fresh = false,
        bool ensureTopic = false,
        bool duplicateModel = false,
        Future<void>? replay,
        Locale locale = const Locale('en')}) =>
    ProviderScope(
      overrides: [
        if (replay != null)
          conversationsInitialLoadProvider.overrideWith((ref) => replay),
        conversationsProvider.overrideWith((ref) => ConversationsNotifier(ref)
          ..state = fresh || replay != null
              ? []
              : [
                  Conversation(
                      id: 'old',
                      assistantId: 'a',
                      title: 'Old notes',
                      messages: []),
                  Conversation(
                      id: 'current',
                      assistantId: 'a',
                      title: title,
                      messages: []),
                ]),
        activeConversationIdProvider
            .overrideWith((ref) => fresh ? null : 'current'),
        assistantProvider.overrideWith((ref) => AssistantsNotifier()
          ..state = [
            Assistant(
                id: 'a', name: 'Research', prompt: 'Research', emoji: '📚'),
            Assistant(id: 'b', name: 'Writing', prompt: 'Write', emoji: '✍️'),
          ]),
        providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()
          ..state = ProviderEntriesState(entries: [
            ProviderEntry(id: 'llm', type: 'llm', name: 'Models', configs: [
              for (final provider in ['OpenAI', 'DeepSeek'])
                ProviderConfigItem(
                    id: provider,
                    providerName: provider,
                    host: 'https://example.invalid',
                    key: 'fixture',
                    models: [
                      for (final name in provider == 'OpenAI'
                          ? ['GPT-5', 'GPT-5 mini']
                          : ['DeepSeek R1'])
                        ModelConfig(
                            name: name,
                            modelId: name,
                            reasoningParams: [
                              ReasoningParam(
                                  paramName: 'effort',
                                  isEffortParam: true,
                                  options: ['low', 'medium', 'high']),
                            ]),
                      if (duplicateModel && provider == 'OpenAI')
                        ModelConfig(name: 'Custom GPT', modelId: 'GPT-5'),
                    ]),
            ]),
          ])),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            brightness: brightness,
            colorSchemeSeed: Colors.blue,
            fontFamilyFallback: const ['NotoColorEmoji']),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: ChatPage(ensureTopic: fresh || ensureTopic)),
      ),
    );
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
      'assistant switch restores last open topic, creating only for an empty assistant',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final rail = find.byKey(const ValueKey('rail-b'));
    final press = await tester.startGesture(tester.getCenter(rail));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Writing'), findsOneWidget);
    expect(tester.getCenter(find.text('Writing')).dy,
        closeTo(tester.getCenter(rail).dy, 8));
    await press.up();
    await tester.pumpAndSettle();
    expect(find.byType(BackdropFilter), findsNothing);
    final first = find.byKey(const ValueKey('rail-a'));
    final firstPress = await tester.startGesture(tester.getCenter(first));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pump();
    expect(tester.getCenter(find.text('Research').last).dy,
        closeTo(tester.getCenter(first).dy, 8));
    await firstPress.up();
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'current');
    await tester.tap(rail);
    await tester.pumpAndSettle();
    final added = scope.read(activeConversationIdProvider);
    expect(
        scope
            .read(conversationsProvider)
            .singleWhere((c) => c.id == added)
            .assistantId,
        'b');
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text('Research'));
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'current');
    expect(scope.read(conversationsProvider), hasLength(3));
    await tester.tap(find.byIcon(Icons.view_sidebar_outlined));
    await tester.pumpAndSettle();
    expect(rail, findsNothing);
    expect(find.text('Old notes'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Old notes'), findsNothing);
    expect(scope.read(activeConversationIdProvider), 'current');
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(rail, findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-toggle-rail')));
    await tester.pumpAndSettle();
    expect(rail, findsOneWidget);
    await tester.tap(rail);
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), added);
    expect(find.text('Old notes'), findsNothing);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
  });
  for (final expired in [false, true]) {
    testWidgets(
        'background history is not opened when the saved topic is ${expired ? "gone" : "absent"}',
        (tester) async {
      if (expired) {
        SharedPreferences.setMockInitialValues({'chat_last_topic_b': 'gone'});
      }
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      scope.read(conversationsProvider.notifier).createConversation(
          id: 'background', assistantId: 'b', activate: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.people_outline));
      await tester.pumpAndSettle();
      expect(find.text('No conversations yet'), findsNothing);
      await tester.tap(find.byIcon(Icons.expand_less));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-b')));
      await tester.pumpAndSettle();
      final selected = scope.read(activeConversationIdProvider);
      expect(selected, isNot('background'));
      expect(
          scope
              .read(conversationsProvider)
              .singleWhere((c) => c.id == selected)
              .assistantId,
          'b');
      expect(scope.read(conversationsProvider).any((c) => c.id == 'background'),
          isTrue);
    });
  }

  testWidgets('expanding a wrapped summary leaves the composer reachable',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final topics = scope.read(conversationsProvider.notifier);
    final summary = List.filled(20, '字' * 50).join('\n');
    topics.state.last.contextSummary = summary;
    topics.state = [...topics.state];
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.compress));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(summary), findsOneWidget);
    expect(
        find.byKey(const ValueKey('chat-add')).hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.compress));
    await tester.pumpAndSettle();
    expect(find.text(summary), findsNothing);
  });

  for (final width in [768.0, 1200.0]) {
    testWidgets('wide toolbar reopens either pane independently at $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final rail = find.byKey(const ValueKey('chat-toggle-rail'));
      final topics = find.byIcon(Icons.menu);
      for (final control in [rail, topics, topics, topics, rail]) {
        await tester.tap(control);
        await tester.pumpAndSettle();
        if (control == topics)
          expect(find.byKey(const ValueKey('rail-a')), findsNothing);
      }
      expect(find.byKey(const ValueKey('rail-a')), findsOneWidget);
      expect(find.text('Old notes'), findsNothing);
      await tester.tap(find.byIcon(Icons.timer_outlined));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.timer), findsOneWidget);
      await tester.tap(find.byIcon(Icons.timer));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    });
  }

  testWidgets('assistant names stay searchable with topics collapsed',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Old notes'), findsNothing);
    for (final select in [false, true]) {
      await tester.tap(find.byIcon(Icons.people_outline));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey(true)), 'Writ');
      await tester.pumpAndSettle();
      expect(find.text('Research'), findsNothing);
      if (select) {
        await tester.tap(find.text('Writing'));
      } else {
        await tester.tap(find.byIcon(Icons.close_rounded).first);
      }
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.people_outline), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsNothing);
    }
  });

  testWidgets('the send arrow points up in RTL too', (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('ar')));
    await tester.pumpAndSettle();
    final send = find.byIcon(Icons.send_rounded);
    expect(Directionality.of(tester.element(send)), TextDirection.rtl);
    expect(tester.widget<Icon>(send).textDirection, TextDirection.ltr);
    expect(
        tester
            .widget<RotatedBox>(
                find.ancestor(of: send, matching: find.byType(RotatedBox)))
            .quarterTurns,
        3);
  });

  testWidgets(
      'the rail and names buttons announce distinct actions and expansion',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Assistant sidebar'), findsOneWidget);
    expect(find.byTooltip('Assistant names'), findsOneWidget);
    bool expanded(Finder icon) => tester
        .widgetList<Semantics>(
            find.ancestor(of: icon, matching: find.byType(Semantics)))
        .any((s) => s.properties.expanded == true);
    expect(expanded(find.byIcon(Icons.view_sidebar_outlined)), isTrue);
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();
    expect(expanded(find.byIcon(Icons.expand_less)), isTrue);
  });

  testWidgets('long title stays still, reveals full text on hover and tap',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(brightness: Brightness.dark));
    await tester.pumpAndSettle();
    final label = find.text(title);
    final center = tester.getCenter(label);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getCenter(label), center);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(center);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byTooltip(title), findsOneWidget);
    expect(label, findsNWidgets(2));
    await mouse.moveTo(const Offset(5, 600));
    await tester.pumpAndSettle();
    await mouse.removePointer();
    await tester.tap(find.byKey(const ValueKey('chat-title')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(Dialog), matching: label),
        findsOneWidget);
  });
  testWidgets(
      'provider browsing, search and persisted star order leave selection untouched',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('chat-model'));
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('All providers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DeepSeek'));
    await tester.pumpAndSettle();
    expect(find.text('DeepSeek R1'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.star_border_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('model-search')));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byType(Dialog),
            matching: find.byType(ConstrainedInputHint)),
        findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'mini');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.star_border_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(0, 1);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text('GPT-5')),
        findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('GPT-5 mini')).dy,
        lessThan(tester.getTopLeft(find.text('DeepSeek R1')).dy));
  });

  testWidgets(
      'separate model configurations sharing an API ID can be starred and selected',
      (tester) async {
    await tester.pumpWidget(shell(duplicateModel: true));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('chat-model'));
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('GPT-5')),
        findsOneWidget);
    final custom = find.ancestor(
        of: find.text('Custom GPT'), matching: find.byType(ListTile));
    await tester.tap(find.descendant(
        of: custom, matching: find.byIcon(Icons.star_border_rounded)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Favorites'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('GPT-5')),
        findsNothing);
    await tester.tap(find.text('Custom GPT'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text('Custom GPT')),
        findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'the composer waits for the journal to restore a topic, assistant and draft',
      (tester) async {
    final replay = Completer<void>();
    await tester.pumpWidget(shell(ensureTopic: true, replay: replay.future));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    expect(scope.read(activeConversationIdProvider), 'current');
    expect(find.byKey(const ValueKey('chat-model')), findsNothing);
    scope.read(conversationsProvider.notifier).state = [
      Conversation(
          id: 'current',
          assistantId: 'b',
          title: 'Restored',
          messages: [],
          draftText: 'journal draft')
    ];
    replay.complete();
    await tester.pumpAndSettle();
    expect(find.text('journal draft'), findsOneWidget);
    expect(scope.read(conversationsProvider).single.assistantId, 'b');
    expect(find.textContaining('Writing'), findsWidgets);
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider).single.assistantId, 'b');
  });

  testWidgets('a tap outside nested settings dismisses the whole panel',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reasoning settings'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('first draft survives a switch even in a short viewport',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final initial = scope.read(conversationsProvider).single;
    expect(initial.assistantId, 'a');
    await tester.enterText(find.byType(TextField).last, 'first draft');
    await tester.binding.setSurfaceSize(const Size(390, 160));
    await tester.pumpAndSettle();
    expect(find.text('first draft'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.edit_square).first);
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider).first.assistantId, 'a');
    expect(
        scope
            .read(conversationsProvider)
            .singleWhere((c) => c.id == initial.id)
            .draftText,
        'first draft');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('picker keeps saved model order and configured provider tabs',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'model_order': [
        'DeepSeek R1 | DeepSeek',
        'GPT-5 mini | OpenAI',
        'GPT-5 | OpenAI'
      ],
      'model_order_identities': [
        providerModelIdentity('DeepSeek', 'DeepSeek R1'),
        providerModelIdentity('OpenAI', 'GPT-5 mini'),
        providerModelIdentity('OpenAI', 'GPT-5'),
      ]
    });
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('OpenAI')).dx,
        lessThan(tester.getTopLeft(find.text('DeepSeek')).dx));
    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5 mini')).dy,
        lessThan(tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5')).dy));
  });

  testWidgets(
      'returning to Chat refreshes configured order without changing selection',
      (tester) async {
    final child = shell();
    Widget tab(bool visible) =>
        ChatTabVisibility(isVisible: visible, child: child);
    await tester.pumpWidget(tab(true));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('chat-model'));
    expect(find.descendant(of: picker, matching: find.text('GPT-5')),
        findsOneWidget);
    await tester.pumpWidget(tab(false));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('model_order_identities', [
      providerModelIdentity('OpenAI', 'GPT-5 mini'),
      providerModelIdentity('OpenAI', 'GPT-5'),
    ]);
    await tester.pumpWidget(tab(true));
    await tester.pumpAndSettle();
    expect(find.descendant(of: picker, matching: find.text('GPT-5')),
        findsOneWidget);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5 mini')).dy,
        lessThan(tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5')).dy));
  });

  testWidgets('switching to an empty topic clears search results',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    await scope.read(conversationsProvider.notifier).updateMessages('current', [
      ChatMessage(
          id: 'msg', role: 'user', content: 'needle', createdAt: DateTime(2025))
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    await tester.tap(find.text('Old notes'));
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'old');
    expect(find.text('1/1'), findsNothing);
  });

  testWidgets('resizing the viewport dismisses the previous composer anchor',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('chat-model'));
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1200, 740));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.getCenter(find.text('GPT-5 mini')).dx, greaterThan(340));
  });

  testWidgets('short model picker scrolls to a selectable row', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 160));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('chat-model'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    final mini = find.text('GPT-5 mini');
    await tester.ensureVisible(mini);
    await tester.pumpAndSettle();
    await tester.tap(mini);
    await tester.pumpAndSettle();
    expect(find.descendant(of: chip, matching: mini), findsOneWidget);
  });

  testWidgets(
      'covered chat waits for history and never rebinds an orphaned transcript',
      (tester) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final context = tester.element(find.byType(ChatPage));
    final scope = ProviderScope.containerOf(context);
    final original = scope.read(activeConversationIdProvider);
    final nav = Navigator.of(context);
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    scope.read(assistantProvider.notifier).deleteAssistant('a');
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), original);
    nav.pop();
    await tester.pumpAndSettle();
    final next = scope.read(activeConversationIdProvider);
    expect(next, isNot(original));
    expect(scope.read(conversationsProvider).first.assistantId, 'b');
    expect(scope.read(conversationsProvider).last.assistantId, 'a');
    nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider), isEmpty);
    nav.pop();
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider).single.assistantId, 'b');
  });

  testWidgets('a hidden chat waits without animation after topic expiry',
      (tester) async {
    final child = shell(ensureTopic: true);
    Widget tab(bool visible) =>
        ChatTabVisibility(isVisible: visible, child: child);
    await tester.pumpWidget(tab(true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    await tester.pumpWidget(tab(false));
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(scope.read(conversationsProvider), isEmpty);
    await tester.pumpWidget(tab(true));
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider), hasLength(1));
  });

  testWidgets('short empty parameters panel supports Back and Close',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 160));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    Future<void> activate(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await activate(find.byKey(const ValueKey('chat-add')));
    await activate(find.text('Reasoning settings'));
    await activate(find.text('Custom parameters'));
    final empty = find.textContaining('No custom parameters');
    await tester.ensureVisible(empty);
    await tester.pumpAndSettle();
    expect(empty, findsOneWidget);
    await activate(find.byIcon(Icons.arrow_back));
    expect(find.text('Reasoning settings'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Attachments and settings'), findsOneWidget);
    await activate(find.byIcon(Icons.close));
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets(
      'an expired global result never applies its query to the source topic',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All conversations'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(MessageSearchPage))).pop({
      'conversationId': 'expired',
      'query': 'missing query',
    });
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'current');
    expect(find.text('missing query'), findsNothing);
  });

  testWidgets(
      'global search opens deleted assistant history without a composer',
      (tester) async {
    await tester.pumpWidget(shell(ensureTopic: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    scope.read(conversationsProvider.notifier).state = [
      ...scope.read(conversationsProvider),
      Conversation(
          id: 'archive',
          assistantId: 'deleted',
          title: 'Archived topic',
          messages: [
            ChatMessage(
                id: 'saved',
                role: 'user',
                content: 'archive text',
                createdAt: DateTime(2025)),
          ]),
    ];
    await tester.tap(find.byIcon(Icons.search));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All conversations'));
    await tester.pumpAndSettle();
    final search = find.byType(MessageSearchPage);
    await tester.enterText(
        find.descendant(of: search, matching: find.byType(TextField)),
        'archive');
    await tester.pumpAndSettle();
    await tester.tap(
        find.descendant(of: search, matching: find.text('Archived topic')));
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'archive');
    expect(find.text('Assistant unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-model')), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    await tester.tap(find.byKey(const ValueKey('rail-a')));
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'current');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('expired fullscreen draft remains available to copy',
      (tester) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    await tester.tap(find.byIcon(Icons.fullscreen));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(Dialog), matching: find.byType(TextField)),
        'still editing');
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.send_rounded), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('still editing'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('still editing'), findsNothing);
    expect(scope.read(conversationsProvider).single.messages, isEmpty);
  });

  testWidgets('model sorting closes when its topic expires', (tester) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableListView), findsOneWidget);
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableListView), findsNothing);
    expect(find.byKey(const ValueKey('chat-model')), findsOneWidget);
  });

  testWidgets('clearing the active topic dismisses its floating settings',
      (tester) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    for (final subpanel in [false, true]) {
      await tester.tap(find.text('low'));
      await tester.pumpAndSettle();
      if (subpanel) {
        await tester.tap(find.text('Reasoning settings'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(Dialog), findsOneWidget);
      scope.read(conversationsProvider.notifier).state = [];
      scope.read(activeConversationIdProvider.notifier).state = null;
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.byKey(const ValueKey('chat-model')), findsOneWidget);
    }
  });

  testWidgets('opening an unbound transcript associates it with one assistant',
      (tester) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    scope.read(conversationsProvider.notifier).state = [
      ...scope.read(conversationsProvider),
      Conversation(id: 'task-flow', title: 'Task flow', messages: []),
    ];
    await tester.pumpAndSettle();
    await tester.tap(find.text('Task flow'));
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider).last.assistantId, 'a');
    await tester.tap(find.byKey(const ValueKey('rail-b')));
    await tester.pumpAndSettle();
    expect(find.text('Task flow'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('rail-a')));
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'task-flow');
  });

  testWidgets('rotating while creating an assistant keeps the form usable',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create assistant'));
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(900, 680));
    await tester.pumpAndSettle();
    await tester.enterText(
        find
            .descendant(
                of: find.byType(Dialog), matching: find.byType(TextField))
            .first,
        'New helper');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(scope.read(assistantProvider).any((a) => a.name == 'New helper'),
        isTrue);
  });
  testWidgets(
      'multiline draft with attachment fits just above the short layout',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    scope.read(conversationsProvider.notifier).state = [
      ...scope.read(conversationsProvider),
      Conversation(
          id: 'draft',
          assistantId: 'a',
          title: 'Attached',
          messages: [],
          draftText: 'one\ntwo\nthree\nfour',
          draftAttachments: [
            Attachment(
                id: 'file',
                fileName: 'note.txt',
                mimeType: 'text/plain',
                fileType: 'document',
                hash: 'hash-file',
                storagePath: 'attachments/file.txt',
                fileSize: 1024,
                conversationId: 'draft')
          ]),
    ];
    scope.read(conversationsProvider.notifier).selectConversation('draft');
    await tester.pumpAndSettle();
    expect(find.text('one\ntwo\nthree\nfour'), findsOneWidget);
    expect(find.text('note.txt'), findsOneWidget);
    final send = find.byIcon(Icons.send_rounded);
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    expect(send.hitTestable(), findsOneWidget);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('seven effort dots select both endpoints at $width',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope =
          ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
      final entries = scope.read(providerEntriesProvider).entries;
      entries.first.configs.first.models.first.reasoningParams.first.options = [
        'low',
        'a',
        'b',
        'c',
        'd',
        'e',
        'max'
      ];
      scope.read(providerEntriesProvider.notifier).state =
          ProviderEntriesState(entries: [...entries]);
      await tester.pumpAndSettle();
      await tester.tap(find.text('low'));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      final rect = tester.getRect(slider);
      final theme = SliderTheme.of(tester.element(slider));
      expect(tester.widget<Slider>(slider).padding, EdgeInsets.zero);
      final inset = theme.trackHeight! / 2;
      await tester.tapAt(rect.centerRight - Offset(inset, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(slider).value, 6);
      await tester.tapAt(rect.centerLeft + Offset(inset, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(slider).value, 0);
      final tick = theme.tickMarkShape!
          .getPreferredSize(sliderTheme: theme, isEnabled: true);
      expect(
          (rect.width - 2 * inset) / 6, greaterThanOrEqualTo(3 * tick.width));
    });
  }

  testWidgets('provider changes dismiss a retained effort slider',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.text('low'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    final entries = scope.read(providerEntriesProvider).entries;
    entries.first.configs.first.models.first.reasoningParams.first.options = [
      'new',
      'values'
    ];
    scope.read(providerEntriesProvider.notifier).state =
        ProviderEntriesState(entries: [...entries]);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('new'), findsOneWidget);
  });

  testWidgets('sidebar query survives scrolling the field out of the cache',
      (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    scope.read(conversationsProvider.notifier).state = [
      ...scope.read(conversationsProvider),
      for (var i = 0; i < 80; i++)
        Conversation(
            id: 'topic-$i',
            assistantId: 'a',
            title: 'Matching $i',
            messages: []),
    ];
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey(false));
    await tester.enterText(field, 'Matching');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final list = tester.state<ScrollableState>(
        find.ancestor(of: field, matching: find.byType(Scrollable)).first);
    list.position.jumpTo(1800);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    list.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Matching'), findsOneWidget);
    expect(find.text('Old notes'), findsNothing);
  });

  testWidgets('French topic sections have standalone date and pinned headings',
      (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('fr')));
    await tester.pumpAndSettle();
    final scope =
        ProviderScope.containerOf(tester.element(find.byType(ChatPage)));
    scope.read(conversationsProvider.notifier).state = [
      Conversation(
          id: 'pinned',
          assistantId: 'a',
          title: 'Pinned',
          isPinned: true,
          messages: []),
      ...scope.read(conversationsProvider),
      Conversation(
          id: 'yesterday',
          assistantId: 'a',
          title: 'Previous',
          updatedAt: DateUtils.addDaysToDate(DateTime.now(), -1),
          messages: []),
    ];
    await tester.pumpAndSettle();
    expect(find.text('Épinglés'), findsOneWidget);
    expect(find.text('Aujourd’hui'), findsOneWidget);
    expect(find.text('Hier'), findsOneWidget);
  });

  testWidgets('assistant search keeps focus when keyboard reduces height',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey(true));
    expect(
        find.descendant(of: field, matching: find.byType(ConstrainedInputHint)),
        findsOneWidget);
    await tester.enterText(field, 'Writ');
    await tester.binding.setSurfaceSize(const Size(390, 295));
    await tester.pumpAndSettle();
    expect(find.text('Writ'), findsOneWidget);
    expect(
        tester
            .widget<EditableText>(
                find.descendant(of: field, matching: find.byType(EditableText)))
            .focusNode
            .hasFocus,
        isTrue);
    expect(find.text('Writing'), findsOneWidget);
  });
  testWidgets('large French custom parameter explanation scrolls',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(locale: const Locale('fr')));
    await tester.pumpAndSettle();
    final labels = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(labels.chatCustomParameters));
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final text = find.text(labels.chatCustomParamsNotConfigured);
    final position = Scrollable.of(tester.element(text)).position;
    expect(position.maxScrollExtent, greaterThan(0));
    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(tester.getBottomLeft(text).dy, lessThanOrEqualTo(640));
  });
}
