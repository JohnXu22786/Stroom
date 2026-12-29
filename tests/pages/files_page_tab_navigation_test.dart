import '../support/directory_fixtures.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/files_page.dart';
import 'package:stroom/pages/files_page_shared.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/widgets/constrained_text.dart';

Widget _buildTestApp() => const ProviderScope(
      child: MaterialApp(
        locale: Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        home: FilesPage(isEmbeddedInHome: true),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    );

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  testWidgets('FilesPage opens directly into the unified browser', (
    tester,
  ) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
    expect(find.byTooltip('新建'), findsOneWidget);
    expect(find.byTooltip('统一文件浏览器'), findsNothing);
    expect(
      find.byType(TabBar),
      findsWidgets,
    ); // Category filters belong to browser.
    await tester.tap(find.byTooltip('新建'));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(
      tester.element(find.byType(UnifiedFilesBrowserPage)),
    )!;
    expect(find.text(strings.fileManagerCreateFolder), findsOneWidget);
    expect(find.text(strings.textStorageCreateNew), findsAtLeastNWidgets(2));
    expect(find.text(strings.ttsCreateTitle), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        '${strings.fileManagerImport} ${strings.filesTabImages}',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        '${strings.fileManagerImport} ${strings.filesTabAudio}',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        '${strings.fileManagerImport} ${strings.filesTabText}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Home file reset signal returns the unified browser to root', (
    tester,
  ) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UnifiedFilesBrowserPage)),
    );
    container.read(filesPageCurrentFolderProvider.notifier).state =
        'legacy/deep';
    await tester.pumpAndSettle();
    expect(container.read(filesPageCurrentFolderProvider), 'legacy/deep');

    container.read(fileTabFolderResetSignalProvider(0).notifier).state++;
    await tester.pumpAndSettle();
    expect(container.read(filesPageCurrentFolderProvider), isEmpty);
  });

  testWidgets('legacy category order migrates into the unified filters', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(fileTabOrderProvider.notifier).state = [3, 2, 0, 1];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          home: FilesPage(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final labels = tester
        .widgetList<ConstrainedText>(
          find.descendant(
            of: find.byType(Tab),
            matching: find.byType(ConstrainedText),
          ),
        )
        .map((label) => label.data)
        .toList();
    expect(labels, ['All', 'Videos', 'Images', 'Text', 'Audio', 'Other']);
  });

  testWidgets('standalone /files route can pop from the browser root', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en', 'US'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: Center(child: Text('Home base'))),
          routes: {'/files': (_) => const FilesPage()},
        ),
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Home base'))).pushNamed('/files');
    await tester.pumpAndSettle();
    expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
    final didPop =
        await Navigator.of(tester.element(find.byType(FilesPage))).maybePop();
    expect(didPop, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Home base'), findsOneWidget);
  });
}
