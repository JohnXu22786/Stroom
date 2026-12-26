import '../../support/directory_fixtures.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/mermaid_chart_page.dart';
import 'package:stroom/pages/text_storage_page.dart';
import 'package:stroom/providers/text_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/constrained_text.dart';

import '../../support/mermaid_test_webview.dart';

class _GatedTextRecordsNotifier extends TextRecordsNotifier {
  final returnReloadStarted = Completer<void>();
  final finishReturnReload = Completer<void>();
  var loadCount = 0;

  @override
  Future<void> loadRecords() async {
    loadCount++;
    if (loadCount == 2) {
      returnReloadStarted.complete();
      await finishReturnReload.future;
    }
    await super.loadRecords();
  }
}

bool _hasTextFieldHint(TextField field, String expected) {
  final hint = field.decoration?.hint;
  final visualHint = hint is ExcludeSemantics ? hint.child : hint;
  return visualHint is ConstrainedText && visualHint.data == expected;
}

void main() {
  useTestDirectories(widgets: true);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final previousPlatform = InAppWebViewPlatform.instance;
    InAppWebViewPlatform.instance = MermaidTestWebViewPlatform();
    addTearDown(() {
      InAppWebViewPlatform.instance =
          previousPlatform ?? MermaidTestWebViewPlatform();
    });
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    beforeFolderLoad = null;
  });

  testWidgets(
    'returning from Mermaid save refreshes the newly created storage folder',
    (tester) async {
      const folderName = 'new-chart-folder';
      const originalContent = 'graph TD\n  A-->Before';
      final bytes = Uint8List.fromList(utf8.encode(originalContent));
      final hash = legacyFixtureHash(bytes);
      final chart = TextRecord(
        id: 'existing-mermaid-chart',
        name: 'chart',
        hash: hash,
        format: 'mmd',
        createdAt: DateTime.utc(2024),
        size: bytes.length,
        textLength: originalContent.length,
      );
      await putText(TextManifest.library, chart.storagePath, originalContent);
      await seedFile(TextManifest.library, chart);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TextStoragePage(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(textFolderListProvider), isEmpty);
      await tester.tap(find.byKey(const Key('fm_file_chart.mmd')));
      // TextStoragePage opens Mermaid in split mode; its preview has a loading
      // animation, so advance the route transition without waiting for every
      // scheduled frame to stop.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(
        find.byType(TextField).first,
        'graph TD\n  A-->After',
      );
      await tester.pump();
      await tester.tap(find.byIcon(Icons.save));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.byKey(const Key('folder_picker_start_create_btn')));
      await tester.pump();
      final folderNameField = find.byWidgetPredicate(
        (widget) => widget is TextField && _hasTextFieldHint(widget, '输入文件夹名称'),
      );
      await tester.enterText(folderNameField, folderName);
      await tester.tap(
        find.byKey(const Key('folder_picker_create_confirm_btn')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(folderName), findsOneWidget);
      await tester.tap(find.text('确定'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      final savedChart = (await TextManifest.loadRecords()).singleWhere(
        (record) => record.id == '$folderName/chart.mmd',
      );
      expect(savedChart.folder, folderName);
      expect(await TextManifest.getAllFolders(), contains(folderName));
      expect(find.byType(MermaidChartPage), findsNothing);
      expect(container.read(textFolderListProvider), contains(folderName));
      expect(
        find.byKey(const Key('fm_folder_new-chart-folder')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('fm_folder_new-chart-folder')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byKey(const Key('fm_file_new-chart-folder/chart.mmd')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'does not read providers if Text Storage is disposed during return reload',
    (tester) async {
      const originalContent = 'graph TD\n  A-->Before';
      final bytes = Uint8List.fromList(utf8.encode(originalContent));
      final hash = legacyFixtureHash(bytes);
      final chart = TextRecord(
        id: 'disposing-mermaid-chart',
        name: 'chart',
        hash: hash,
        format: 'mmd',
        createdAt: DateTime.utc(2024),
        size: bytes.length,
        textLength: originalContent.length,
      );
      await putText(TextManifest.library, chart.storagePath, originalContent);
      await seedFile(TextManifest.library, chart);

      final recordsNotifier = _GatedTextRecordsNotifier();
      final container = ProviderContainer(
        overrides: [textRecordsProvider.overrideWith((ref) => recordsNotifier)],
      );
      addTearDown(() {
        if (!recordsNotifier.finishReturnReload.isCompleted) {
          recordsNotifier.finishReturnReload.complete();
        }
        container.dispose();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TextStoragePage(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(recordsNotifier.loadCount, 1);

      await tester.tap(
        find.byKey(const Key('fm_file_chart.mmd')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await recordsNotifier.returnReloadStarted.future;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
              locale: Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: SizedBox.shrink()),
        ),
      );
      recordsNotifier.finishReturnReload.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
    },
  );
}
