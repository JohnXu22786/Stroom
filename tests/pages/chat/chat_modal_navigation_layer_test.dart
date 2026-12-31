import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/assistant_selection_page.dart'
    show rootRouteObserver;
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/contextual_action_menu.dart';

Widget _homeFixture() {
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

void main() {
  testWidgets(
    'opening the compact chat drawer blocks and consumes the first Home tab tap',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_homeFixture());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('home-bottom-navigation')),
              matching: find.byType(InkResponse),
            )
            .hitTestable(),
        findsNothing,
      );

      final bottomBar = tester.getRect(
        find.byKey(const ValueKey('home-bottom-navigation')),
      );
      await tester.tapAt(Offset(bottomBar.center.dx, bottomBar.center.dy));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(find.byType(HomePage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-composer-surface')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'chat contextual sheet blocks Home navigation and restores it after close',
    (tester) async {
      var selectedPage = 0;
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (chatContext) => Center(
                    child: TextButton(
                      key: const ValueKey('open-chat-actions'),
                      onPressed: () => showContextualActionMenu(
                        context: chatContext,
                        title: 'Message actions',
                        actions: [
                          ContextualAction(
                            icon: Icons.copy,
                            label: 'Copy',
                            onPressed: () {},
                          ),
                        ],
                      ),
                      child: const Text('More'),
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: SizedBox(
                key: const ValueKey('home-bottom-navigation'),
                height: 56,
                child: TextButton(
                  key: const ValueKey('home-navigation-destination'),
                  onPressed: () => setState(() => selectedPage++),
                  child: const Text('Home'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open-chat-actions')));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-navigation-destination')).hitTestable(),
        findsNothing,
      );

      await tester.tapAt(const Offset(10, 100));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('home-navigation-destination')),
      );
      expect(selectedPage, 1);
    },
  );

  testWidgets(
    'root popup menu prevents a Home navigation tap from selecting a page',
    (tester) async {
      var selectedPage = 0;
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => Center(
                    child: PopupMenuButton<int>(
                      useRootNavigator: true,
                      key: const ValueKey('chat-popup-menu'),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 1, child: Text('Action')),
                      ],
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: SizedBox(
                height: 56,
                child: TextButton(
                  key: const ValueKey('home-navigation-destination'),
                  onPressed: () => setState(() => selectedPage++),
                  child: const Text('Home'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('chat-popup-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Action'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('home-navigation-destination')).hitTestable(),
        findsNothing,
      );
      await tester.tap(find.text('Action'));
      await tester.pumpAndSettle();
      expect(selectedPage, 0);
    },
  );
}
