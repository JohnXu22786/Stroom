import '../../../support/directory_fixtures.dart';

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/chat/composer/chat_file_picker_dialog.dart';
import 'package:stroom/pages/chat/composer/file_picker_shared.dart';
import 'package:stroom/pages/extended_image_editor_page.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';

/// Creates a small valid PNG (8x8 green) via the real engine.
///
/// Must be called from `tester.runAsync` — engine image work never
/// completes inside the widget-test FakeAsync zone.
Future<Uint8List> _createEnginePng() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, 8, 8),
    Paint()..color = const Color(0xFF00FF00),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return byteData!.buffer.asUint8List();
}

/// Pumps until [condition] is true or [timeout] elapses, alternating
/// real-async windows (engine image work / file IO) with pumps
/// (fake-zone continuations).
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      fail('Timed out waiting for condition');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder _pickerCloseButton() => find.descendant(
  of: find.byType(AppBar),
  matching: find.byIcon(Icons.close),
);

Future<void> _waitForCleanup(WidgetTester tester, Completer<void> cleanup) =>
    _pumpUntil(tester, () => cleanup.isCompleted);

void main() {
  useTestDirectories(widgets: true);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  testWidgets('empty text files can be selected while missing files error', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await putText(TextManifest.library, 'empty-note.txt', '');
      await seedFile(
        TextManifest.library,
        TextRecord(
          name: 'empty-note',
          hash: 'empty-note',
          size: 0,
          createdAt: DateTime.now(),
        ),
      );
      await seedFile(
        TextManifest.library,
        TextRecord(
          name: 'missing-note',
          hash: 'missing-note',
          size: 10,
          createdAt: DateTime.now(),
        ),
      );
    });

    List<MapEntry<String, Uint8List>>? pickerResult;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              pickerResult = await showAppFilePickerDialog(context);
            },
            child: const Text('Open Picker'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Picker'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.text('empty-note.txt'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PreviewChip), findsOneWidget);
    expect(find.text('Could not read file'), findsNothing);

    await (await TextManifest.library.store).delete('missing-note.txt');
    await tester.tap(find.text('missing-note.txt'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Could not read file'), findsOneWidget);
    expect(find.byType(PreviewChip), findsOneWidget);

    await tester.tap(find.byKey(const Key('file_picker_confirm_btn')));
    await tester.pump();
    expect(pickerResult, hasLength(1));
    expect(pickerResult!.single.key, 'empty-note.txt');
    expect(pickerResult!.single.value, isEmpty);
  });

  // ====================================================================
  // Quick-edit flow: the editor processes the image in place (the page
  // stays open while processing) and the selection is updated with the
  // edited bytes once it pops.
  // ====================================================================
  group('AppFilePickerDialog quick-edit flow', () {
    Future<void> editSelectedImage(WidgetTester tester) async {
      await tester.tap(find.byType(PreviewChip));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
      );
      await tester.tap(find.text('保存'));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditorPage).evaluate().isEmpty,
      );
    }

    Future<(Uint8List, Directory)> openEditor(
      WidgetTester tester, {
      required Future<void> Function(String path, Uint8List bytes)?
      tempFileWriter,
      VoidCallback? onTempFileCleanupComplete,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('stroom-file-picker-test-'),
      );
      if (tempDir == null) fail('Could not create the test temp directory');
      addTearDown(
        () => tester.runAsync(() async {
          if (await tempDir.exists()) await tempDir.delete(recursive: true);
        }),
      );

      final png = await tester.runAsync(_createEnginePng);
      await tester.runAsync(() async {
        await putBytes(ImageManifest.library, 'gate-hash.png', png!);
        await seedFile(
          ImageManifest.library,
          ImageRecord(
            name: 'gate-file',
            hash: 'gate-hash',
            format: 'png',
            createdAt: DateTime.now(),
            size: png.length,
            folder: '',
          ),
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAppFilePickerDialog(
                context,
                tempFileWriter: tempFileWriter,
                tempDirectoryProvider: () async => tempDir,
                onTempFileCleanupComplete: onTempFileCleanupComplete,
              ),
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('file_picker_tab_image')));
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('gate-file.png').evaluate().isNotEmpty,
      );
      await tester.tap(find.byType(Checkbox), warnIfMissed: false);
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.byType(PreviewChip).evaluate().isNotEmpty,
      );
      final originalBytes = tester
          .widget<PreviewChip>(find.byType(PreviewChip))
          .bytes;
      await editSelectedImage(tester);
      return (originalBytes, tempDir);
    }

    testWidgets('the quick editor processes in place, then the selection holds '
        'the edited bytes', (tester) async {
      // Room for the tab content + preview bar + confirm button.
      await tester.binding.setSurfaceSize(const Size(1200, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final png = await tester.runAsync(_createEnginePng);
      // Seed the test-mode image library with one real image.
      await tester.runAsync(() async {
        await putBytes(ImageManifest.library, 'gate-hash.png', png!);
        await seedFile(
          ImageManifest.library,
          ImageRecord(
            name: 'gate-file',
            hash: 'gate-hash',
            format: 'png',
            createdAt: DateTime.now(),
            size: png.length,
            folder: '',
          ),
        );
      });

      List<MapEntry<String, Uint8List>>? pickerResult;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                pickerResult = await showAppFilePickerDialog(context);
              },
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Switch to the image tab and let the tab transition settle, then
      // wait for its records (real manifest IO in the fake zone).
      await tester.tap(find.byKey(const Key('file_picker_tab_image')));
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('gate-file.png').evaluate().isNotEmpty,
      );

      // Select the image — the file is read asynchronously (real IO).
      await tester.tap(find.byType(Checkbox), warnIfMissed: false);
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.byType(PreviewChip).evaluate().isNotEmpty,
      );
      final originalChipBytes = tester
          .widget<PreviewChip>(find.byType(PreviewChip))
          .bytes;

      // Preview chip → preview dialog → quick editor.
      await tester.tap(find.byType(PreviewChip));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Wait for the editor image to decode (engine work — real async).
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
      );

      // Confirm the edit — the editor must NOT close immediately: it
      // processes the image in place with a spinner until the pipeline
      // finishes.
      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        find.byType(ExtendedImageEditorPage),
        findsOneWidget,
        reason: 'the editor must stay on screen while processing',
      );
      expect(
        find.descendant(
          of: find.byType(ExtendedImageEditorPage),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
        reason: 'a processing spinner must be visible',
      );

      // Only after the pipeline finishes does the editor pop back to the
      // picker.
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditorPage).evaluate().isEmpty,
      );

      // The selection now holds the edited bytes — the preview chip
      // shows a NEW bytes instance.
      await _pumpUntil(
        tester,
        () =>
            tester.widget<PreviewChip>(find.byType(PreviewChip)).bytes !=
            originalChipBytes,
      );

      // Confirming returns the edited bytes.
      await tester.tap(find.byKey(const Key('file_picker_confirm_btn')));
      await tester.pump();
      expect(pickerResult, isNotNull);
      expect(
        pickerResult!.single.value,
        isNot(same(originalChipBytes)),
        reason: 'the confirmed selection must hold the edited bytes',
      );
    });

    testWidgets(
      'closing during temp write cleans up after the write finishes',
      (tester) async {
        final writeStarted = Completer<void>();
        final allowWrite = Completer<void>();
        final cleanupFinished = Completer<void>();
        String? writtenPath;
        final (_, tempDir) = await openEditor(
          tester,
          tempFileWriter: (path, bytes) async {
            writtenPath = path;
            writeStarted.complete();
            await allowWrite.future;
            await File(path).writeAsBytes(bytes);
          },
          onTempFileCleanupComplete: () {
            if (!cleanupFinished.isCompleted) cleanupFinished.complete();
          },
        );
        addTearDown(() {
          if (!allowWrite.isCompleted) allowWrite.complete();
        });
        await _pumpUntil(tester, () => writeStarted.isCompleted);

        await tester.tap(_pickerCloseButton());
        await tester.pumpAndSettle();
        allowWrite.complete();
        await _waitForCleanup(tester, cleanupFinished);

        final exists = await tester.runAsync(() => File(writtenPath!).exists());
        expect(
          exists,
          isFalse,
          reason:
              'a write finishing after picker cleanup must not orphan its '
              'temp file',
        );
        await tester.runAsync(() => tempDir.delete(recursive: true));
      },
    );

    testWidgets(
      'failed temp write deletes partial file but keeps edited bytes',
      (tester) async {
        String? partialPath;
        final (originalBytes, tempDir) = await openEditor(
          tester,
          tempFileWriter: (path, bytes) async {
            partialPath = path;
            await File(path).writeAsBytes(bytes.take(4).toList());
            throw const FileSystemException('simulated partial write failure');
          },
        );
        await _pumpUntil(
          tester,
          () =>
              tester.widget<PreviewChip>(find.byType(PreviewChip)).bytes !=
              originalBytes,
        );

        final exists = await tester.runAsync(() => File(partialPath!).exists());
        expect(
          exists,
          isFalse,
          reason: 'a failed write must remove its incomplete temp file',
        );
        expect(
          tester.widget<PreviewChip>(find.byType(PreviewChip)).bytes,
          isNot(same(originalBytes)),
          reason: 'cache failure must leave edited bytes available in memory',
        );
        await tester.tap(_pickerCloseButton());
        await tester.pumpAndSettle();
        await tester.runAsync(() => tempDir.delete(recursive: true));
      },
    );

    testWidgets('clear cleanup preserves paths from newer edits', (
      tester,
    ) async {
      final firstWriteStarted = Completer<void>();
      final releaseFirstWrite = Completer<void>();
      final secondWriteFinished = Completer<void>();
      final clearCleanupFinished = Completer<void>();
      final closeCleanupFinished = Completer<void>();
      final writtenPaths = <String>[];
      var writeCount = 0;
      var cleanupCount = 0;

      final (_, tempDir) = await openEditor(
        tester,
        tempFileWriter: (path, bytes) async {
          writtenPaths.add(path);
          writeCount++;
          if (writeCount == 1) {
            firstWriteStarted.complete();
            await releaseFirstWrite.future;
          }
          await File(path).writeAsBytes(bytes);
          if (writeCount == 2) secondWriteFinished.complete();
        },
        onTempFileCleanupComplete: () {
          cleanupCount++;
          if (cleanupCount == 1) clearCleanupFinished.complete();
          if (cleanupCount == 2) closeCleanupFinished.complete();
        },
      );
      addTearDown(() {
        if (!releaseFirstWrite.isCompleted) releaseFirstWrite.complete();
      });
      await _pumpUntil(tester, () => firstWriteStarted.isCompleted);

      await tester.tap(find.byKey(const Key('file_picker_clear_btn')));
      await tester.pump();
      await tester.tap(find.byType(Checkbox), warnIfMissed: false);
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.byType(PreviewChip).evaluate().isNotEmpty,
      );
      await editSelectedImage(tester);
      await _pumpUntil(tester, () => secondWriteFinished.isCompleted);

      releaseFirstWrite.complete();
      await _waitForCleanup(tester, clearCleanupFinished);
      await tester.pump();
      final originalEditExists = await tester.runAsync(
        () => File(writtenPaths[0]).exists(),
      );
      expect(
        originalEditExists,
        isFalse,
        reason: 'the clear cleanup must remove the file it started with',
      );
      final newerEditStillExists = await tester.runAsync(
        () => File(writtenPaths[1]).exists(),
      );
      expect(
        newerEditStillExists,
        isTrue,
        reason:
            'the clear cleanup must leave the newer edit file available '
            'while the picker remains open',
      );
      await tester.tap(_pickerCloseButton());
      await tester.pumpAndSettle();
      await _waitForCleanup(tester, closeCleanupFinished);

      final remaining = await tester.runAsync(
        () async =>
            Future.wait(writtenPaths.map((path) => File(path).exists())),
      );
      expect(
        remaining,
        everyElement(isFalse),
        reason:
            'a clear operation must not untrack a file written by a '
            'newer live edit',
      );
      await tester.runAsync(() => tempDir.delete(recursive: true));
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // Preview bar tests
  // ═══════════════════════════════════════════════════════════════
  group('AppFilePickerDialog preview bar', () {
    testWidgets('preview bar is not shown when no files are selected', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAppFilePickerDialog(context),
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Preview bar should not appear when no selection
      expect(find.byKey(const Key('file_picker_preview_bar')), findsNothing);
    });
  });

  // ═══════════════════════════════════════════════════════════════
  // System back key (Android navigation back) tests
  // ═══════════════════════════════════════════════════════════════
  group('AppFilePickerDialog system back key', () {
    /// Seeds the text library with files in the root, 'work' and
    /// 'work/inner' folders.
    Future<void> seedTextLibrary(WidgetTester tester) async {
      await tester.runAsync(() async {
        await putText(TextManifest.library, 'hash-root.txt', 'root');
        await seedFile(
          TextManifest.library,
          TextRecord(
            name: 'root-note',
            hash: 'hash-root',
            size: 4,
            createdAt: DateTime.now(),
          ),
        );
        await putText(TextManifest.library, 'hash-work.txt', 'work');
        await seedFile(
          TextManifest.library,
          TextRecord(
            name: 'work-note',
            hash: 'hash-work',
            size: 4,
            createdAt: DateTime.now(),
            folder: 'work',
          ),
        );
        await putText(TextManifest.library, 'hash-inner.txt', 'inner');
        await seedFile(
          TextManifest.library,
          TextRecord(
            name: 'inner-note',
            hash: 'hash-inner',
            size: 5,
            createdAt: DateTime.now(),
            folder: 'work/inner',
          ),
        );
      });
    }

    /// Opens the picker and waits for the text tab (the default tab) to
    /// finish loading its records.
    Future<void> openPicker(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAppFilePickerDialog(context),
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _pumpUntil(tester, () => find.text('work').evaluate().isNotEmpty);
    }

    testWidgets('system back inside a subfolder navigates up one level '
        'instead of closing the picker', (tester) async {
      await seedTextLibrary(tester);
      await openPicker(tester);

      // Drill into 'work', then into 'work/inner'.
      await tester.tap(find.text('work'));
      await tester.pump();
      await _pumpUntil(tester, () => find.text('inner').evaluate().isNotEmpty);
      await tester.tap(find.text('inner'));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.text('work/inner').evaluate().isNotEmpty,
      );

      // System back: one level up to 'work' — the picker stays open.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.text('选择文件'),
        findsOneWidget,
        reason: 'the picker must stay open while inside a folder',
      );
      expect(
        find.text('返回根目录'),
        findsOneWidget,
        reason:
            'back from work/inner must land in work, whose parent '
            'is the root',
      );
      expect(
        find.text('返回: work'),
        findsNothing,
        reason: 'the back key must leave work/inner',
      );

      // System back again: to the root — the picker still stays open.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.text('选择文件'),
        findsOneWidget,
        reason:
            'the picker must stay open at the root after the '
            'second back press',
      );
      expect(
        find.text('返回根目录'),
        findsNothing,
        reason: 'at the root there is no parent to navigate to',
      );

      // System back at the root: closes the picker.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.text('选择文件'),
        findsNothing,
        reason: 'back at the root must close the picker',
      );
    });

    testWidgets('system back at the root closes the picker with null', (
      tester,
    ) async {
      List<MapEntry<String, Uint8List>>? pickerResult;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                pickerResult = await showAppFilePickerDialog(context);
              },
              child: const Text('Open Picker'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open Picker'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(
        find.text('选择文件'),
        findsNothing,
        reason: 'back at the root must close the picker',
      );
      expect(
        pickerResult,
        isNull,
        reason: 'cancelling via the back key must return null',
      );
    });

    testWidgets('the close (X) button still closes the picker from inside a '
        'subfolder', (tester) async {
      await seedTextLibrary(tester);
      await openPicker(tester);

      await tester.tap(find.text('work'));
      await tester.pump();
      await _pumpUntil(tester, () => find.text('inner').evaluate().isNotEmpty);
      expect(
        find.text('返回根目录'),
        findsOneWidget,
        reason: 'the test must be inside the work folder',
      );

      await tester.tap(_pickerCloseButton());
      await tester.pumpAndSettle();
      expect(
        find.text('选择文件'),
        findsNothing,
        reason: 'the explicit close button must always close the picker',
      );
    });
  });

  testWidgets('long folder back row fits narrow RTL picker and navigates up', (
    tester,
  ) async {
    const parent = 'an-extremely-long-parent-folder-name-for-the-picker';
    const child = 'another-extremely-long-current-folder-name';
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      await seedFile(
        TextManifest.library,
        TextRecord(
          name: 'nested-note',
          hash: 'nested-note',
          size: 0,
          createdAt: DateTime.now(),
          folder: '$parent/$child',
        ),
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showAppFilePickerDialog(context),
            child: const Text('Open Picker'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Picker'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(
      find.ancestor(of: find.text(parent), matching: find.byType(Card)),
    );
    await tester.pump();
    await tester.tap(
      find.ancestor(of: find.text(child), matching: find.byType(Card)),
    );
    await tester.pump();

    final backRow = find.byKey(const Key('file_picker_back_item'));
    expect(backRow, findsOneWidget);
    expect(tester.takeException(), isNull);
    final rowRect = tester.getRect(backRow);
    final currentLabelRect = tester.getRect(
      find.ancestor(
        of: find.text(child),
        matching: find.byType(ConstrainedText),
      ),
    );
    expect(currentLabelRect.left, closeTo(rowRect.left + 24, 2));

    await tester.tap(
      find.descendant(of: backRow, matching: find.byIcon(Icons.arrow_back)),
    );
    await tester.pump();
    expect(find.text(child), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('AppFilePickerDialog localization', () {
    for (final (locale, title, textTab, imageTab, confirm, unreadable) in [
      (
        const Locale('en', 'US'),
        'Choose files',
        'Text',
        'Images',
        'Done',
        'Could not read file',
      ),
      (const Locale('zh', 'CN'), '选择文件', '文本', '图片', '确定', '无法读取文件'),
    ]) {
      testWidgets('$locale localizes picker chrome and read errors', (
        tester,
      ) async {
        await seedFile(
          TextManifest.library,
          TextRecord(
            name: 'missing-note',
            hash: 'missing-note-hash',
            size: 10,
            createdAt: DateTime.now(),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAppFilePickerDialog(context),
                child: const Text('Open Picker'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Picker'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text(title), findsOneWidget);
        expect(find.text(textTab), findsOneWidget);
        expect(find.text(imageTab), findsOneWidget);
        expect(find.text('missing-note.txt'), findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const Key('file_picker_confirm_btn')),
                  matching: find.byType(Text),
                ),
              )
              .data,
          confirm,
        );

        await (await TextManifest.library.store).delete('missing-note.txt');
        await tester.tap(find.text('missing-note.txt'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text(unreadable), findsOneWidget);
      });
    }
  });
}
