import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/folder_picker_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/widgets/mermaid_render_widget.dart';

bool _hasTextFieldHint(TextField field, String expected) {
  final hint = field.decoration?.hint;
  final visualHint = hint is ExcludeSemantics ? hint.child : hint;
  return visualHint is ConstrainedText && visualHint.data == expected;
}

Future<void> _dismissIslandFeedback(WidgetTester tester) async {
  final closeButton = find.byKey(const ValueKey('island-feedback-close'));
  while (closeButton.evaluate().isNotEmpty) {
    await tester.pumpAndSettle();
    if (closeButton.evaluate().isEmpty) break;
    await tester.tap(closeButton);
    await tester.pumpAndSettle();
  }
}

Future<void> _tapMenuAction(WidgetTester tester, IconData icon,
    {int toolbarIndex = 0}) async {
  await tester.tap(find.byIcon(Icons.more_horiz).at(toolbarIndex));
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(icon));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('source updates reach the native renderer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MermaidRenderWidget(mermaidCode: 'graph TD\nA-->B'),
        ),
      ),
    );
    expect(find.byType(MermaidDiagram), findsOneWidget);
    expect(find.byIcon(Icons.zoom_in), findsNothing);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.zoom_in), findsOneWidget);
    expect(find.byIcon(Icons.fit_screen), findsOneWidget);
    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pump();
    await _tapMenuAction(tester, Icons.fit_screen);
    await _tapMenuAction(tester, Icons.code);
    await tester.pumpAndSettle();
    expect(find.byType(MermaidDiagram), findsNothing);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MermaidRenderWidget(mermaidCode: 'graph LR\nC-->D'),
        ),
      ),
    );
    expect(
      tester.widget<MermaidDiagram>(find.byType(MermaidDiagram)).source,
      'graph LR\nC-->D',
    );
    expect(tester.takeException(), isNull);
  });
  group('MermaidRenderWidget - Save as MMD', () {
    testWidgets(
      'adds one .mmd extension for names entered with or without the suffix',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        ManifestDatabase.enableTestMode();
        TextManifest.invalidateCache();

        await _mountReadyMermaidWidget(
          tester,
          const MermaidRenderWidget(mermaidCode: 'graph TD\n  A-->B'),
        );

        final fileNameField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              _hasTextFieldHint(widget, '输入文件名（自动添加 .mmd 后缀）'),
        );

        Future<void> saveWithName(
          String enteredName,
          String expectedPath,
        ) async {
          await _tapMenuAction(tester, Icons.save);
          await tester.pumpAndSettle();
          await tester.enterText(fileNameField, enteredName);
          await tester.tap(find.text('根目录'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('确定'));
          await tester.pumpAndSettle();

          expect(
            find.text('已保存到文本储存区: 根目录/$expectedPath'),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('island-feedback-close')),
            findsOneWidget,
          );
          await _dismissIslandFeedback(tester);
        }

        await saveWithName('diagram', 'diagram.mmd');
        await saveWithName('diagram.mmd', 'diagram (2).mmd');
        await saveWithName('diagram.MMD', 'diagram (3).mmd');

        final savedRecords = (await TextManifest.loadRecordsUncached())
            .where((record) => record.format == 'mmd')
            .toList();
        expect(
          savedRecords.map((record) => record.name),
          ['diagram', 'diagram (2)', 'diagram (3)'],
        );
        expect(tester.takeException(), isNull);
      },
      skip: kIsWeb,
    );

    testWidgets(
      'allocates names from persisted records when the manifest cache is stale',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        ManifestDatabase.enableTestMode();
        TextManifest.invalidateCache();

        addTearDown(() {
          TextManifest.invalidateCache();
        });

        // Prime TextManifest's in-memory snapshot before another writer adds a
        // record directly to persisted storage.
        expect(await TextManifest.loadRecords(), isEmpty);
        final persistedRecord = TextRecord(
          name: 'diagram',
          hash: 'persisted-diagram-hash',
          format: 'mmd',
          createdAt: DateTime(2024),
          size: 1,
          folder: '',
          textLength: 1,
        );
        await ManifestDatabase.insertRecordWithFolders(
          recordTable: ManifestTables.textRecords,
          record: persistedRecord.toMap(),
          folderPaths: const [],
        );

        await _mountReadyMermaidWidget(
          tester,
          const MermaidRenderWidget(mermaidCode: 'graph TD\n  A-->B'),
        );

        final fileNameField = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              _hasTextFieldHint(widget, '输入文件名（自动添加 .mmd 后缀）'),
        );

        await _tapMenuAction(tester, Icons.save);
        await tester.pumpAndSettle();
        await tester.enterText(fileNameField, 'diagram');
        await tester.tap(find.text('根目录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        final savedRecords = (await TextManifest.loadRecordsUncached())
            .where((record) => record.format == 'mmd')
            .toList();
        expect(savedRecords, hasLength(2));
        expect(
          savedRecords.map((record) => record.name),
          unorderedEquals(['diagram', 'diagram (2)']),
        );
        final newRecord = savedRecords.singleWhere(
          (record) => record.hash != persistedRecord.hash,
        );
        expect(newRecord.folder, isEmpty);
        expect(
          await TextManifest.readText(newRecord.storagePath),
          'graph TD\n  A-->B',
        );
        await _dismissIslandFeedback(tester);
      },
      skip: kIsWeb,
    );

    testWidgets(
      'shows folder lookup failure and unlocks a successful retry',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        ManifestDatabase.enableTestMode();
        TextManifest.invalidateCache();

        var folderLookups = 0;
        Future<Set<String>> getFolders() async {
          folderLookups++;
          if (folderLookups == 1) {
            throw StateError('folder lookup unavailable');
          }
          return TextManifest.getAllFolders();
        }

        await _mountReadyMermaidWidget(
          tester,
          MermaidRenderWidget(
            mermaidCode: 'graph TD\n  A-->B',
            testOnlyGetAllFolders: getFolders,
          ),
        );

        await _tapMenuAction(tester, Icons.save);
        await tester.pump();
        final firstLookupException = tester.takeException();
        final folderLookupErrorShown =
            find.textContaining('获取文件夹失败').evaluate().isNotEmpty;

        await _tapMenuAction(tester, Icons.save);
        await tester.pumpAndSettle();

        expect(firstLookupException, isNull);
        expect(folderLookupErrorShown, isTrue);
        expect(folderLookups, 2);
        expect(find.byType(FolderPickerDialog), findsOneWidget);
        expect(
          find.byKey(const ValueKey('island-feedback-close')),
          findsOneWidget,
        );
        await _dismissIslandFeedback(tester);

        await tester.tap(find.text('根目录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        final savedRecord = (await TextManifest.loadRecords())
            .singleWhere((r) => r.format == 'mmd');
        expect(savedRecord.folder, '');
        expect(await TextManifest.readText(savedRecord.storagePath),
            'graph TD\n  A-->B');
        await _dismissIslandFeedback(tester);
      },
      skip: kIsWeb,
    );

    testWidgets(
      'aborts after a transient manifest read failure and retries with a unique name',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        ManifestDatabase.enableTestMode();
        TextManifest.invalidateCache();

        addTearDown(() {
          ManifestDatabase.beforeWebDataReadForTesting = null;
          TextManifest.invalidateCache();
        });

        var completedSaveCount = 0;
        await _mountReadyMermaidWidget(
          tester,
          MermaidRenderWidget(
            mermaidCode: 'graph TD\n  A-->B',
            testOnlyOnMmdSaveComplete: () => completedSaveCount++,
          ),
        );

        await _tapMenuAction(tester, Icons.save);
        await tester.pumpAndSettle();
        await tester.tap(find.text('根目录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        final firstSave = (await TextManifest.loadRecordsUncached())
            .singleWhere((record) => record.format == 'mmd');
        expect(firstSave.name, 'graph TD');
        expect(firstSave.folder, isEmpty);
        expect(completedSaveCount, 1);
        await _dismissIslandFeedback(tester);

        TextManifest.invalidateCache();
        ManifestDatabase.invalidateWebDataCacheForTesting();
        var readFailureCount = 0;
        ManifestDatabase.beforeWebDataReadForTesting = () async {
          readFailureCount++;
          ManifestDatabase.beforeWebDataReadForTesting = null;
          throw StateError('injected transient manifest read failure');
        };

        await _tapMenuAction(tester, Icons.save);
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(readFailureCount, 1);
        expect(find.byType(FolderPickerDialog), findsNothing);
        expect(completedSaveCount, 1,
            reason: 'a failed manifest read must not be reported as a save');
        expect(
          (await TextManifest.loadRecordsUncached())
              .where((record) => record.format == 'mmd')
              .map((record) => record.name),
          ['graph TD'],
          reason: 'the failed folder lookup must not create a duplicate row',
        );
        expect(
          find.byKey(const ValueKey('island-feedback-close')),
          findsOneWidget,
        );
        await _dismissIslandFeedback(tester);

        await _tapMenuAction(tester, Icons.save);
        await tester.pumpAndSettle();
        await tester.tap(find.text('根目录'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        final savedMmdRecords = (await TextManifest.loadRecordsUncached())
            .where((record) => record.format == 'mmd')
            .toList();
        expect(completedSaveCount, 2);
        expect(savedMmdRecords, hasLength(2));
        expect(
          savedMmdRecords.map((record) => record.name),
          unorderedEquals(['graph TD', 'graph TD (2)']),
        );
        expect(savedMmdRecords.map((record) => record.folder),
            everyElement(isEmpty));
        await _dismissIslandFeedback(tester);
      },
      skip: kIsWeb,
    );

    testWidgets(
      'concurrent saves with the same name get unique names in one folder',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        ManifestDatabase.enableTestMode();
        TextManifest.invalidateCache();

        final firstFolderLookupStarted = Completer<void>();
        final firstFolderLookup = Completer<Set<String>>();
        final firstNameSelected = Completer<String>();
        final secondNameLockAttempted = Completer<void>();
        final bothNamesSelected = Completer<void>();
        final releaseFirstNameSelection = Completer<void>();
        final bothSavesCompleted = Completer<void>();
        final selectedNames = <String>[];
        var completedSaveCount = 0;
        addTearDown(() {
          if (!releaseFirstNameSelection.isCompleted) {
            releaseFirstNameSelection.complete();
          }
        });

        Future<void> holdFirstNameSelection(String name) async {
          selectedNames.add(name);
          firstNameSelected.complete(name);
          await releaseFirstNameSelection.future;
        }

        Future<void> recordSecondNameSelection(String name) async {
          selectedNames.add(name);
          if (selectedNames.length == 2) bothNamesSelected.complete();
        }

        void onMmdSaveComplete() {
          completedSaveCount++;
          if (completedSaveCount == 2) bothSavesCompleted.complete();
        }

        Future<Set<String>> getFirstFolders() {
          firstFolderLookupStarted.complete();
          return firstFolderLookup.future;
        }

        await _mountReadyMermaidWidgets(
          tester,
          [
            SizedBox(
              height: 240,
              child: MermaidRenderWidget(
                mermaidCode: 'graph TD\n  A-->B',
                testOnlyGetAllFolders: getFirstFolders,
                testOnlyAfterMmdNameAllocation: holdFirstNameSelection,
                testOnlyOnMmdSaveComplete: onMmdSaveComplete,
              ),
            ),
            SizedBox(
              height: 240,
              child: MermaidRenderWidget(
                mermaidCode: 'graph TD\n  A-->C',
                testOnlyBeforeMmdFolderNameLock: () {
                  secondNameLockAttempted.complete();
                },
                testOnlyAfterMmdNameAllocation: recordSecondNameSelection,
                testOnlyOnMmdSaveComplete: onMmdSaveComplete,
              ),
            ),
          ],
        );

        await _tapMenuAction(tester, Icons.save, toolbarIndex: 0);
        await tester.runAsync(
          () async => firstFolderLookupStarted.future,
        );
        // Keep the first dialog from covering the second widget until both
        // saves have started their folder selection.
        await _tapMenuAction(tester, Icons.save, toolbarIndex: 1);
        await tester.pumpAndSettle();
        expect(find.byType(FolderPickerDialog), findsOneWidget);

        firstFolderLookup.complete({});
        await tester.pumpAndSettle();
        expect(find.byType(FolderPickerDialog), findsNWidgets(2));

        // Both diagrams default to "graph TD". Pause the first save after it
        // chooses that name, before it inserts the record.
        await tester.tap(find.text('确定').last);
        await tester.pumpAndSettle();
        await tester.runAsync(
          () async => firstNameSelected.future,
        );

        expect(selectedNames, ['graph TD']);

        // Let the second save reach the lock while the first name is still
        // unregistered. It must not choose a name from the stale snapshot.
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await secondNameLockAttempted.future;
          await Future<void>.delayed(Duration.zero);
        });
        final secondNameSelectedBeforeFirstWasSaved = selectedNames.length > 1;

        releaseFirstNameSelection.complete();
        await tester.runAsync(() async {
          await bothNamesSelected.future.timeout(const Duration(seconds: 5));
          await bothSavesCompleted.future.timeout(const Duration(seconds: 5));
        });

        expect(secondNameSelectedBeforeFirstWasSaved, isFalse);
        final savedRecords = (await TextManifest.loadRecordsUncached())
            .where((record) => record.format == 'mmd')
            .toList();
        expect(savedRecords, hasLength(2));
        expect(
          savedRecords.map((record) => record.name),
          unorderedEquals(['graph TD', 'graph TD (2)']),
        );
        expect(
          await Future.wait(
            savedRecords
                .map((record) => TextManifest.readText(record.storagePath)),
          ),
          unorderedEquals(['graph TD\n  A-->B', 'graph TD\n  A-->C']),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('island-feedback-close')),
          findsOneWidget,
        );
        await _dismissIslandFeedback(tester);
      },
      skip: kIsWeb,
    );
  });
}

Future<void> _mountReadyMermaidWidget(WidgetTester t, Widget body) async {
  await t.pumpWidget(MaterialApp(
      locale: const Locale('zh', 'CN'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body)));
  await t.pumpAndSettle();
}

Future<void> _mountReadyMermaidWidgets(WidgetTester t, List<Widget> children) =>
    _mountReadyMermaidWidget(t, Column(children: children));
