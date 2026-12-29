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

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  testWidgets('FilesPage keeps the unified browser mounted on re-entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          home: FilesPage(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UnifiedFilesBrowserPage)),
    );
    final browser = find.byType(UnifiedFilesBrowserPage);
    expect(browser, findsOneWidget);

    container.read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();

    expect(browser, findsOneWidget);
    expect(find.byTooltip('新建'), findsOneWidget);
  });
}
