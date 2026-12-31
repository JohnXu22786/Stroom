import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/pages/chat/widgets/message_action_row.dart';
import 'package:stroom/pages/assistant_selection_page.dart'
    show rootRouteObserver;
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/widgets/contextual_action_menu.dart';
import 'package:stroom/widgets/message_attachment_preview.dart';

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
              messages: [
                ChatMessage(
                  id: 'user-message',
                  role: 'user',
                  content: 'Please review this note.',
                  attachments: [
                    Attachment(
                      fileName: 'note.txt',
                      mimeType: 'text/plain',
                      fileType: 'text',
                      hash: 'note-hash',
                      storagePath: 'note.txt',
                      fileSize: 4,
                    ),
                  ],
                ),
                ChatMessage(
                  id: 'assistant-message',
                  role: 'assistant',
                  content: 'A readable response for selection testing.',
                ),
              ],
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

Future<void> _pumpHomeTransitions(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final panel in [
    'attachments',
    'model',
    'model order',
    'reasoning',
    'custom parameters',
  ]) {
    testWidgets('composer $panel panel blocks Home navigation', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_homeFixture());
      await tester.pumpAndSettle();

      final input = find
          .descendant(
            of: find.byKey(const ValueKey('chat-composer-surface')),
            matching: find.byType(TextField),
          )
          .first;
      await tester.tap(input);
      await tester.pumpAndSettle();

      if (panel == 'reasoning') {
        await tester.tap(find.byIcon(Icons.expand_more).last);
      } else if (panel == 'attachments' || panel == 'custom parameters') {
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();
        if (panel == 'custom parameters') {
          await tester.tap(
            find.byKey(const ValueKey('chat-custom-parameters-open')),
          );
        }
      } else {
        await tester.tap(find.byKey(const ValueKey('chat-model')));
        await tester.pumpAndSettle();
        if (panel == 'model order' &&
            find.byIcon(Icons.sort).hitTestable().evaluate().isNotEmpty) {
          await tester.tap(find.byIcon(Icons.sort).hitTestable().first);
        }
      }
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('home-bottom-navigation')),
              matching: find.byType(InkResponse),
            )
            .hitTestable(),
        findsNothing,
      );
      final bar = tester.getRect(
        find.byKey(const ValueKey('home-bottom-navigation')),
      );
      await tester.tapAt(Offset(bar.center.dx, bar.center.dy));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('home-bottom-navigation')),
              matching: find.byType(InkResponse),
            )
            .hitTestable(),
        findsNWidgets(4),
      );
    });
  }

  testWidgets('message selection sheet blocks Home navigation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_homeFixture());
    await tester.pumpAndSettle();

    final row = find.byType(MessageActionRow).last;
    tester.widget<MessageActionRow>(row).openMenu(tester.element(row));
    await tester.pumpAndSettle();
    expect(
      find.text(AppLocalizations.of(tester.element(row))!.chatSelectText),
      findsOneWidget,
    );
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('home-bottom-navigation')),
            matching: find.byType(InkResponse),
          )
          .hitTestable(),
      findsNothing,
    );

    await tester.tap(
      find.text(AppLocalizations.of(tester.element(row))!.chatSelectText),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('home-bottom-navigation')),
            matching: find.byType(InkResponse),
          )
          .hitTestable(),
      findsNothing,
    );
  });

  testWidgets('attachment action sheet blocks Home navigation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_homeFixture());
    await tester.pumpAndSettle();

    final attachment = tester.widget<MessageAttachmentPreview>(
      find.byType(MessageAttachmentPreview).first,
    );
    attachment.onMore!();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('home-bottom-navigation')),
            matching: find.byType(InkResponse),
          )
          .hitTestable(),
      findsNothing,
    );
  });

  testWidgets('chat jump panel blocks Home navigation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_homeFixture());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('home-bottom-navigation')),
            matching: find.byType(InkResponse),
          )
          .hitTestable(),
      findsNothing,
    );
  });

  testWidgets('topic search sheet blocks Home navigation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_homeFixture());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(HomePage)))!;
    await tester.tap(find.text(l10n.conversationsTitle).last);
    await _pumpHomeTransitions(tester);
    await tester.tap(find.byIcon(Icons.search).first);
    await _pumpHomeTransitions(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byKey(const ValueKey('home-bottom-navigation')),
            matching: find.byType(InkResponse),
          )
          .hitTestable(),
      findsNothing,
    );
  });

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
        tester
            .widget<ModalBarrier>(
              find.byKey(const ValueKey('home-navigation-blocker')),
            )
            .color,
        Colors.black54,
      );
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

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      final bar = tester.getRect(
        find.byKey(const ValueKey('home-bottom-navigation')),
      );
      await tester.dragFrom(
        Offset(bar.center.dx + 48, bar.center.dy),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
    },
  );

  testWidgets(
    'reference chooser blocks only the Home bar and keeps the draft on dismiss',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_homeFixture());
      await tester.pumpAndSettle();

      final input = find
          .descendant(
            of: find.byKey(const ValueKey('chat-composer-surface')),
            matching: find.byType(TextField),
          )
          .first;
      await tester.tap(input);
      await tester.enterText(input, '@');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('chat-reference-panel')),
        findsOneWidget,
      );
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('home-bottom-navigation')),
              matching: find.byType(InkResponse),
            )
            .hitTestable(),
        findsNothing,
      );

      final bar = tester.getRect(
        find.byKey(const ValueKey('home-bottom-navigation')),
      );
      await tester.tapAt(Offset(bar.center.dx, bar.center.dy));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-reference-panel')), findsNothing);
      expect(tester.widget<TextField>(input).controller!.text, '@');
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('home-bottom-navigation')),
              matching: find.byType(InkResponse),
            )
            .hitTestable(),
        findsNWidgets(4),
      );
    },
  );

  testWidgets(
    'rotating from the drawer to the permanent rail clears the scoped barrier',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_homeFixture());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 720);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(
        find.byKey(const ValueKey('home-bottom-navigation')),
        findsNothing,
      );

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('home-bottom-navigation')),
        findsOneWidget,
      );
      expect(
        find
            .descendant(
              of: find.byKey(const ValueKey('home-bottom-navigation')),
              matching: find.byType(InkResponse),
            )
            .hitTestable(),
        findsNWidgets(4),
      );
    },
  );

  testWidgets(
    'landscape reference candidates remain tappable without a bottom bar',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_homeFixture());
      await tester.pumpAndSettle();

      final input = find
          .descendant(
            of: find.byKey(const ValueKey('chat-composer-surface')),
            matching: find.byType(TextField),
          )
          .first;
      await tester.tap(input);
      await tester.enterText(input, '@');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('home-bottom-navigation')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('chat-reference-panel')),
        findsOneWidget,
      );
      expect(input.hitTestable(), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-reference-panel')).hitTestable(),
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
