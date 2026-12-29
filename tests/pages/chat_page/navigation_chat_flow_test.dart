// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

Widget _navigationFixture() {
  SharedPreferences.setMockInitialValues({});
  return ProviderScope(
    overrides: [
      assistantProvider.overrideWith((ref) => AssistantsNotifier()
        ..state = [
          Assistant(id: 'a', name: 'Research', prompt: 'Research'),
          Assistant(id: 'b', name: 'Writing', prompt: 'Writing'),
        ]),
      selectedAssistantIdProvider.overrideWith((ref) => 'a'),
      conversationsProvider.overrideWith((ref) => ConversationsNotifier(ref)
        ..state = [
          Conversation(id: 'current', assistantId: 'a', title: 'Current'),
        ]),
      activeConversationIdProvider.overrideWith((ref) => 'current'),
      providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
    ],
    child: MaterialApp(
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Navigator(
        initialRoute: '/assistant-selection',
        onGenerateInitialRoutes: (navigator, routeName) => [
          navigator.widget.onGenerateRoute!(RouteSettings(name: routeName))!,
        ],
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          // The removed route and unknown names both fall back to chat.
          builder: (_) => const ChatPage(),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('removed assistant selection route falls back to chat',
      (tester) async {
    await tester.pumpWidget(_navigationFixture());
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
  });

  testWidgets('assistant selection stays inside the chat navigation flow',
      (tester) async {
    await tester.pumpWidget(_navigationFixture());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Writing'));
    await tester.pumpAndSettle();

    expect(find.byType(ChatPage), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    expect(container.read(selectedAssistantIdProvider), 'b');
  });
}
