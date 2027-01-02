// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/assistant_selection_page.dart'
    show rootRouteObserver;
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

Widget _navigationFixture() {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      selectedPageProvider.overrideWith((ref) => AppPage.chat),
      assistantProvider.overrideWith(
        (ref) => AssistantsNotifier()
          ..state = [
            Assistant(id: 'a', name: 'Research', prompt: 'Research'),
            Assistant(id: 'b', name: 'Writing', prompt: 'Writing'),
          ],
      ),
      selectedAssistantIdProvider.overrideWith((ref) => 'a'),
      conversationsProvider.overrideWith(
        (ref) => ConversationsNotifier(ref)
          ..state = [
            Conversation(
              id: 'conversation-a',
              assistantId: 'a',
              title: 'Current',
            ),
            Conversation(
              id: 'conversation-b',
              assistantId: 'b',
              title: 'Other',
            ),
          ],
      ),
      activeConversationIdProvider.overrideWith((ref) => 'conversation-a'),
      providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
    ],
    child: MaterialApp(
      navigatorObservers: [rootRouteObserver],
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const HomePage(),
    ),
  );
}

Future<void> _pumpHome(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_navigationFixture());
  await _pumpHomeTransitions(tester);
}

Future<void> _pumpHomeTransitions(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('removed assistant selection route resolves through HomePage', (
    tester,
  ) async {
    await _pumpHome(tester);
    expect(find.byType(ChatPage), findsOneWidget);

    final navigator = Navigator.of(tester.element(find.byType(ChatPage)));
    unawaited(navigator.pushNamed<void>('/assistant-selection'));
    await _pumpHomeTransitions(tester);

    final activeChat = find.byType(ChatPage);
    expect(activeChat, findsOneWidget);
    expect(
      ModalRoute.of(tester.element(activeChat))!.settings.name,
      '/assistant-selection',
    );
    expect(find.byIcon(Icons.menu), findsOneWidget);
  });

  testWidgets('conversation switches show the loader while loading', (
    tester,
  ) async {
    await _pumpHome(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);

    container.read(activeConversationIdProvider.notifier).state =
        'conversation-b';
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('assistant selection stays in the production chat flow', (
    tester,
  ) async {
    await _pumpHome(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );

    await tester.tap(find.byIcon(Icons.menu));
    await _pumpHomeTransitions(tester);
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await _pumpHomeTransitions(tester);
    await tester.tap(find.text('Writing'));
    await _pumpHomeTransitions(tester);

    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
    expect(container.read(selectedAssistantIdProvider), 'b');
    expect(
      container
          .read(conversationsProvider)
          .singleWhere(
            (c) => c.id == container.read(activeConversationIdProvider),
          )
          .assistantId,
      'b',
    );
  });

  testWidgets(
    'creating a topic from the sidebar activates it for the assistant',
    (tester) async {
      await _pumpHome(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      final previous = container.read(activeConversationIdProvider);
      final strings = AppLocalizations.of(
        tester.element(find.byType(ChatPage)),
      )!;

      await tester.tap(find.byIcon(Icons.menu));
      await _pumpHomeTransitions(tester);
      await tester.tap(find.text(strings.topicSelectionNewTopic));
      await _pumpHomeTransitions(tester);

      final current = container.read(activeConversationIdProvider);
      expect(current, isNot(previous));
      expect(
        container
            .read(conversationsProvider)
            .singleWhere((c) => c.id == current)
            .assistantId,
        'a',
      );
      expect(find.byType(ChatPage), findsOneWidget);
      expect(find.byType(Drawer), findsNothing);
    },
  );
}
