import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/files_page_shared.dart';
import 'package:stroom/pages/home_page.dart';
import 'package:stroom/pages/ocr_page.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';

/// A GlobalKey for the outer [Navigator] so tests can trigger [Navigator.maybePop]
/// to simulate the Android system back button, which is intercepted by [PopScope]
/// in [HomePage].
final _navigatorKey = GlobalKey<NavigatorState>();

/// Build a test app that wraps [HomePage] inside a [Navigator] route, so that
/// the system back button (simulated via [_navigatorKey]) triggers [PopScope].
/// When [assistants] is given, [assistantProvider] is overridden with those
/// assistants so the chat tab's chat shell has an active assistant.
Widget _buildTestApp({Size? screenSize, List<Assistant>? assistants}) {
  final app = ProviderScope(
    overrides: [
      if (assistants != null)
        assistantProvider.overrideWith((ref) {
          final notifier = AssistantsNotifier();
          for (final a in assistants) {
            notifier.createAssistant(
              name: a.name,
              prompt: a.prompt,
              emoji: a.emoji,
              description: a.description,
            );
          }
          return notifier;
        }),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'CN'),
      home: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (settings) {
          return MaterialPageRoute(
            builder: (_) => const HomePage(),
            settings: settings,
          );
        },
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
  if (screenSize != null) {
    return MediaQuery(
      data: MediaQueryData(size: screenSize),
      child: app,
    );
  }
  return app;
}

Future<void> _openHistory(WidgetTester tester) async {
  if (find.text('对话历史').evaluate().isEmpty) {
    await tester.tap(find.byIcon(Icons.menu));
    await _pumpPageAnimations(tester);
  }
  await tester.tap(find.text('对话历史'));
  await _pumpPageAnimations(tester);
}

/// Helper: simulate the system back button by calling [Navigator.maybePop].
Future<void> _simulateBackButton(WidgetTester tester) async {
  await _navigatorKey.currentState?.maybePop();
  await _pumpPageAnimations(tester);
}

/// Advances page and route transitions without waiting for the home's
/// intentionally continuous overflow marquee to stop ticking.
Future<void> _pumpPageAnimations(WidgetTester tester) async {
  await tester.pump();
  for (var frame = 0; frame < 10; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Find an app navigation destination by its accessible label.
Finder _navTab(String label) {
  return find.descendant(
    of: _bottomNavigationBar,
    matching: find.bySemanticsLabel(label),
  );
}

Finder _mainNavDestination(String label) =>
    _bottomNavigationBar.evaluate().isNotEmpty
        ? _navTab(label)
        : find.text(label);

Finder get _bottomNavigationBar =>
    find.byKey(const ValueKey('home-bottom-navigation'));

Future<void> _expectSamePageFilesTapResetsFolder(
  WidgetTester tester, {
  required Size screenSize,
}) async {
  await TextManifest.addRecord(
    TextRecord(
      name: 'nested_note',
      hash: 'nested-note-hash',
      createdAt: DateTime(2026, 1, 1),
      size: 10,
      folder: 'subfolder',
    ),
  );

  await tester.pumpWidget(_buildTestApp(screenSize: screenSize));
  await _pumpPageAnimations(tester);

  final filesDestination =
      screenSize.height > screenSize.width ? _navTab('文件') : find.text('文件');
  await tester.tap(filesDestination);
  await _pumpPageAnimations(tester);
  expect(find.byKey(const Key('files_page')), findsOneWidget);

  final container = ProviderScope.containerOf(
    tester.element(find.byKey(const Key('files_page'))),
  );
  await tester.tap(find.text('subfolder'));
  await _pumpPageAnimations(tester);
  expect(container.read(filesPageCurrentFolderProvider), 'subfolder');
  expect(find.text('nested_note.txt'), findsOneWidget);

  await tester.tap(filesDestination);
  await _pumpPageAnimations(tester);

  expect(
    container.read(filesPageCurrentFolderProvider),
    isEmpty,
    reason: 'selecting Files again should return its active tab to root',
  );
  expect(find.text('subfolder'), findsOneWidget);
  expect(find.text('nested_note.txt'), findsNothing);
  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    TextManifest.invalidateCache();
  });

  group('Main page navigation (4 buttons, state preservation)', () {
    testWidgets(
        'renders four nav destinations on portrait screens, no plus button',
        (tester) async {
      // Use a portrait size (height > width) so the bottom nav bar is shown
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Bottom nav bar should contain exactly the 4 main destinations
      expect(_navTab('主页'), findsOneWidget);
      expect(_navTab('对话'), findsOneWidget);
      expect(_navTab('文件'), findsOneWidget);
      expect(_navTab('设置'), findsOneWidget);

      // No plus button should exist
      expect(find.byIcon(Icons.add), findsNothing);

      // Home page content should be visible by default
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('tapping nav bar items switches pages', (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Default: home page
      expect(find.text('Stroom'), findsOneWidget);

      // Tap "文件" in nav bar to go to Files page
      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);

      // Should see Files page content
      expect(_mainNavDestination('文件'), findsOneWidget);

      // Tap "设置" in nav bar to go to Settings page
      await tester.tap(_mainNavDestination('设置'));
      await _pumpPageAnimations(tester);

      // Should see Settings page content
      expect(_mainNavDestination('设置'), findsOneWidget);

      // Tap "主页" in nav bar to go back to Home
      await tester.tap(_mainNavDestination('主页'));
      await _pumpPageAnimations(tester);

      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('horizontal swipe does NOT change main page', (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Verify we start on home page
      expect(find.text('Stroom'), findsOneWidget);

      // Attempt to swipe left (which would normally go to Chat page with PageView)
      await tester.drag(
        find.byType(HomePage),
        const Offset(-300, 0),
      );
      await _pumpPageAnimations(tester);

      // Should still be on home page — swipe had no effect
      expect(find.text('Stroom'), findsOneWidget);

      // Try a fast fling left
      await tester.fling(
        find.byType(HomePage),
        const Offset(-500, 0),
        1000,
      );
      await _pumpPageAnimations(tester);

      // Should still be on home page
      expect(find.text('Stroom'), findsOneWidget);

      // Try swiping right too
      await tester.fling(
        find.byType(HomePage),
        const Offset(500, 0),
        1000,
      );
      await _pumpPageAnimations(tester);

      // Should still be on home page
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('back from Files page returns to Home', (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Navigate to Files via nav bar
      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);

      // Verify on Files page
      expect(_mainNavDestination('文件'), findsOneWidget);

      // Simulate system back
      await _simulateBackButton(tester);

      // Should return to Home
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('back from Settings page returns to Home', (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Navigate to Settings via nav bar
      await tester.tap(_mainNavDestination('设置'));
      await _pumpPageAnimations(tester);

      // Simulate system back
      await _simulateBackButton(tester);

      // Should return to Home
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('back from Home page does not pop the app (stays on Home)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // We're on home page with empty history
      expect(find.text('Stroom'), findsOneWidget);

      // Simulate system back — should NOT pop the route
      await _simulateBackButton(tester);

      // Should still be on home page (not popped)
      expect(find.text('Stroom'), findsOneWidget);

      // HomePage should still be displayed (the outer navigator did not pop it)
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('hierarchical back: Home→Chat→Files→Back→Home, not Chat',
        (tester) async {
      // The back button should navigate to the parent page (Home),
      // not the previously visited tab (Chat).
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Start on Home
      expect(find.text('Stroom'), findsOneWidget);

      // Go to Chat
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);

      // Go to Files
      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);
      expect(_mainNavDestination('文件'), findsOneWidget);

      // Press back — should go to Home (parent), NOT Chat (previous step)
      await _simulateBackButton(tester);
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('hierarchical back: Home→Chat→Files→Settings→Back→Home',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Go through multiple tabs
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);

      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);

      await tester.tap(_mainNavDestination('设置'));
      await _pumpPageAnimations(tester);
      expect(_mainNavDestination('设置'), findsOneWidget);

      // Press back — should go to Home (parent), not Files (previous step)
      await _simulateBackButton(tester);
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('reselecting Chat closes the drawer before Back goes Home',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_buildTestApp(
          screenSize: const Size(390, 844),
          assistants: [Assistant(name: 'Test', prompt: 'Test', emoji: '🤖')]));
      await _pumpPageAnimations(tester);
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      await tester.tap(find.byIcon(Icons.menu));
      await _pumpPageAnimations(tester);
      expect(find.byType(Drawer), findsOneWidget);
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(Drawer), findsNothing);
      await _simulateBackButton(tester);
      expect(find.text('Stroom'), findsOneWidget);
    });

    testWidgets('double-tap Chat tab stays on chat shell (already at home)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // First tap: go to Chat
      expect(find.byType(ChatPage, skipOffstage: false), findsNothing);
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);

      // Second tap on same Chat tab: stay at chat shell (already at home)
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);
    });

    testWidgets(
        'back from chat shell root returns to Home (no phantom '
        'pop, no duplicate chat shell route)', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        screenSize: const Size(390, 844),
        assistants: [
          Assistant(
            name: '助手根',
            prompt: 'P1',
            emoji: '🤖',
            description: '根路由助手',
          ),
        ],
      ));
      await _pumpPageAnimations(tester);

      // The chat shell is the nested navigator's only root.
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);

      // System back at the chat tab root must leave the chat tab and
      // return to Home — not replay a pop animation on the assistant
      // selection page.
      await _simulateBackButton(tester);
      expect(find.text('Stroom'), findsOneWidget);
      expect(find.byType(ChatPage), findsNothing);
    });

    testWidgets(
        'back at the chat shell after returning from history '
        'goes Home, not a second chat shell pop', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        screenSize: const Size(390, 844),
        assistants: [
          Assistant(
            name: '助手深',
            prompt: 'P1',
            emoji: '🤖',
            description: '深流程助手',
          ),
        ],
      ));
      await _pumpPageAnimations(tester);

      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);
      await _openHistory(tester);
      expect(find.text('选择对话'), findsOneWidget);

      await _simulateBackButton(tester);
      expect(find.text('选择对话'), findsNothing);
      expect(find.byType(ChatPage), findsOneWidget);

      // Back from chat shell root → Home page
      await _simulateBackButton(tester);
      expect(find.text('Stroom'), findsOneWidget);
      expect(find.byType(ChatPage), findsNothing);
    });

    testWidgets(
        'double-tap chat tab at chat shell root does not leave '
        'a duplicate route behind', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        screenSize: const Size(390, 844),
        assistants: [
          Assistant(
            name: '助手双',
            prompt: 'P1',
            emoji: '🤖',
            description: '双击助手',
          ),
        ],
      ));
      await _pumpPageAnimations(tester);

      // Enter chat tab. The nested navigator must have exactly ONE
      // chat shell route: the framework's default initial-route
      // generation would also push a '/' ancestor route that renders as a
      // phantom duplicate chat shell page (visible offstage).
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage, skipOffstage: false), findsOneWidget,
          reason: 'chat tab must have a single root route — a phantom '
              'duplicate chat shell page would make back '
              'navigation replay a pop animation and stay on the page');

      // Double-tap the chat tab while already at the root: this must be a
      // no-op (reset to root that is already the root), not a pop that
      // reveals a phantom duplicate.
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(find.byType(ChatPage, skipOffstage: false), findsOneWidget,
          reason: 'double-tap at the root must not pop to a phantom '
              'duplicate route');

      // The stack is at the single root: system back leaves for Home.
      await _simulateBackButton(tester);
      expect(find.text('Stroom'), findsOneWidget);
      expect(find.byType(ChatPage), findsNothing);
    });

    testWidgets('chat state preserved when switching away and back',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Enter chat page
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);

      // Switch to files
      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);
      expect(_mainNavDestination('文件'), findsOneWidget);

      // Switch back to chat - should still show chat shell (state preserved)
      await tester.tap(_mainNavDestination('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);
    });

    testWidgets(
        'chat tab keeps topic selection page after switching away and back',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        screenSize: const Size(390, 844),
        assistants: [
          Assistant(
            name: '助手甲',
            prompt: 'P1',
            emoji: '🤖',
            description: '第一个助手',
          ),
        ],
      ));
      await _pumpPageAnimations(tester);

      // Enter chat tab and drill down to topic selection
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);

      await _openHistory(tester);
      expect(find.text('选择对话'), findsOneWidget);

      // Switch to files — the chat navigator stack must stay alive (hidden)
      await tester.tap(_navTab('文件'));
      await _pumpPageAnimations(tester);
      expect(find.byKey(const Key('files_page')), findsOneWidget);
      // The chat navigator stack must stay alive (hidden) — IndexedStack
      // keeps non-selected pages in the tree, so search includes offstage.
      expect(find.text('选择对话', skipOffstage: false), findsOneWidget,
          reason: 'chat navigator stack must not be torn down when '
              'switching to another main page');

      // Switch back — should return to topic selection, not chat shell
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.text('选择对话'), findsOneWidget);
      expect(find.byType(ChatPage), findsNothing);
    });

    testWidgets('double-tap chat tab from topic selection resets to chat shell',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        screenSize: const Size(390, 844),
        assistants: [
          Assistant(
            name: '助手丙',
            prompt: 'P1',
            emoji: '🤖',
            description: '第三个助手',
          ),
        ],
      ));
      await _pumpPageAnimations(tester);

      // Drill down to topic selection
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      await _openHistory(tester);
      expect(find.text('选择对话'), findsOneWidget);

      // Re-tap the chat tab while already on it → reset to chat shell
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);
      // The topic selection route must be gone entirely (popped, not hidden)
      expect(find.text('选择对话', skipOffstage: false), findsNothing);
    });

    testWidgets(
        'chat tab keeps the open chat page after switching away and back',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        screenSize: const Size(390, 844),
        assistants: [
          Assistant(
            name: '助手乙',
            prompt: 'P1',
            emoji: '🤖',
            description: '第二个助手',
          ),
        ],
      ));
      await _pumpPageAnimations(tester);

      // Enter chat tab and drill down to the chat page
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.byType(ChatPage), findsOneWidget);

      await _openHistory(tester);
      expect(find.text('选择对话'), findsOneWidget);

      final newTopicButtons = find.widgetWithText(FilledButton, '新话题');
      await tester.tap(newTopicButtons.first);
      await _pumpPageAnimations(tester);
      // Chat page entry must not throw (bare takeException would mask it).
      expect(tester.takeException(), isNull,
          reason: 'entering the chat page must not throw');
      expect(find.text('新对话'), findsWidgets);

      // Switch to settings — the chat page must stay alive (hidden)
      await tester.tap(_navTab('设置'));
      await _pumpPageAnimations(tester);
      expect(find.text('新对话', skipOffstage: false), findsWidgets,
          reason: 'open chat page must not be torn down when switching '
              'to another main page');

      // Switch back — should still be on the chat page, not chat shell
      await tester.tap(_navTab('对话'));
      await _pumpPageAnimations(tester);
      expect(find.text('新对话'), findsWidgets);
      expect(find.byType(ChatPage), findsOneWidget);
      expect(find.text('选择对话', skipOffstage: false), findsNothing);
    });

    testWidgets('home page module cards still work after navigation changes',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);

      // Verify OCR module card is tappable
      expect(find.text('文字识别'), findsOneWidget);
      await tester.tap(find.text('文字识别'));
      await _pumpPageAnimations(tester);

      // Should navigate to OCR page
      expect(find.byType(OcrPage), findsOneWidget);
    });
  });

  group('Navigation placement by screen aspect ratio', () {
    testWidgets(
        'wide screen (width > height) shows the side NavigationRail, '
        'no bottom NavigationBar', (tester) async {
      // e.g. a phone rotated to landscape or a wide desktop window.
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(844, 390)));
      await _pumpPageAnimations(tester);

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(_bottomNavigationBar, findsNothing);

      // All four destinations are reachable from the rail
      expect(find.text('主页'), findsOneWidget);
      expect(find.text('对话'), findsOneWidget);
      expect(find.text('文件'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
    });

    testWidgets(
        'tall screen (height > width) shows the bottom NavigationBar, '
        'no side NavigationRail', (tester) async {
      // A wide-but-tall window (e.g. a tablet in portrait) must NOT show
      // the side rail even though its width is well above 600 px.
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(800, 1200)));
      await _pumpPageAnimations(tester);

      expect(_bottomNavigationBar, findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets(
        'short wide window (narrow width but wider than tall) shows the '
        'side NavigationRail', (tester) async {
      // Regression: a small landscape window (width < 600) previously got
      // the bottom bar; by aspect ratio it is wider than tall → side rail.
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(500, 300)));
      await _pumpPageAnimations(tester);

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(_bottomNavigationBar, findsNothing);
    });

    testWidgets('square screen shows the side NavigationRail (not taller)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(600, 600)));
      await _pumpPageAnimations(tester);

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(_bottomNavigationBar, findsNothing);
    });

    testWidgets('side rail taps switch pages on wide screens', (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(844, 390)));
      await _pumpPageAnimations(tester);

      // Tap "文件" in the rail to go to the Files page. Its root key proves
      // the Files page actually opened (the "文件" label itself would match
      // the rail even if navigation never happened).
      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);
      expect(find.byKey(const Key('files_page')), findsOneWidget);

      // Tap "设置" in the rail to go to the Settings page. Its "常规设置" section
      // header proves the Settings page actually opened (the "设置" label
      // itself would match the rail even if navigation never happened).
      await tester.tap(_mainNavDestination('设置'));
      await _pumpPageAnimations(tester);
      expect(find.text('常规设置'), findsOneWidget);
    });

    testWidgets(
      'reselecting Files resets its open folder from the bottom nav',
      (tester) async {
        await _expectSamePageFilesTapResetsFolder(
          tester,
          screenSize: const Size(390, 844),
        );
      },
    );

    testWidgets('reselecting Files resets its open folder from the nav rail', (
      tester,
    ) async {
      await _expectSamePageFilesTapResetsFolder(
        tester,
        screenSize: const Size(844, 390),
      );
    });

    testWidgets(
        'resizing from landscape to portrait moves the nav to the bottom',
        (tester) async {
      // Simulate a screen rotation: the same widget tree is re-pumped with a
      // new size and updated in place, so placement must update live (not be
      // decided once at startup) and page state must survive the resize.
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(844, 390)));
      await _pumpPageAnimations(tester);
      expect(find.byType(NavigationRail), findsOneWidget);

      // Navigate to the Files page before rotating, so state survival is
      // verified across the resize
      await tester.tap(_mainNavDestination('文件'));
      await _pumpPageAnimations(tester);
      expect(find.byKey(const Key('files_page')), findsOneWidget);

      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);
      expect(_bottomNavigationBar, findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      // Still on the Files page after the resize
      expect(find.byKey(const Key('files_page')), findsOneWidget);

      // And back to landscape again
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(844, 390)));
      await _pumpPageAnimations(tester);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(_bottomNavigationBar, findsNothing);
      expect(find.byKey(const Key('files_page')), findsOneWidget);
    });

    testWidgets('portrait Settings content clears the floating navigation',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(screenSize: const Size(390, 844)));
      await _pumpPageAnimations(tester);
      await tester.tap(_mainNavDestination('设置'));
      await _pumpPageAnimations(tester);
      await tester.drag(find.byType(ListView).first, const Offset(0, -5000));
      await tester.pump();

      final lastSettingsOption = find.text(
        AppLocalizations.of(tester.element(find.byType(HomePage)))!
            .aboutOpenSourceLicenses,
      );
      await tester.ensureVisible(lastSettingsOption);
      await tester.pump();

      final optionRect = tester.getRect(lastSettingsOption);
      final navigationRect = tester.getRect(_bottomNavigationBar);
      expect(optionRect.bottom, lessThanOrEqualTo(navigationRect.top - 8));
    });
  });
}
