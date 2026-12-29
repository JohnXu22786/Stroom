import "package:stroom/services/storage_service.dart";
// ignore_for_file: invalid_use_of_visible_for_testing_member

import '../support/directory_fixtures.dart';
import 'dart:async';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/file_record.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/l10n/app_localizations.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_file_picker.dart';

import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/pages/task_flow_builder_page.dart';
import 'package:stroom/task_flow/providers/task_flow_provider.dart';
import 'package:stroom/task_flow/services/task_flow_execution_service.dart';
import 'package:stroom/task_flow/services/task_flow_input_cleanup.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/chat_protocol.dart' show maxAttachmentBytes;
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/image_manifest.dart';

class _Documents extends PathProviderPlatform {
  _Documents(this.path);
  final String path;

  @override
  Future<String> getApplicationDocumentsPath() async => path;
}

class _InputPicker extends FilePickerPlatform {
  _InputPicker(this.path, {this.pending, this.reportedSize = 6});
  final String path;
  final Completer<List<PlatformFile>>? pending;
  final int reportedSize;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, FileType.any);
    if (pending != null) return pending!.future;
    return [
      FakePlatformFile(
        name: 'notes.pdf',
        localPath: path,
        reportedLength: reportedSize,
      ),
    ];
  }
}

class _CaptureControl implements TaskFlowExecutionService {
  List<FlowRunInput>? submitted;
  Completer<List<String>>? pending;

  @override
  Future<List<String>> launchFlowMany(
    String flowId,
    List<FlowRunInput> inputs,
  ) async {
    submitted = inputs;
    if (pending != null) return pending!.future;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Pumps the builder page in run mode with a preloaded single-block flow.
Future<String> _pumpRunMode(
  WidgetTester tester,
  TaskFlowBlock block, {
  IOType? inputType,
  _CaptureControl? control,
  FlowRunInput? initialInput,
}) async {
  final flowNotifier = TaskFlowNotifier();
  final flowId = flowNotifier.addFlow(
    name: '测试流程',
    inputType: inputType,
    blocks: [block],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        taskFlowListProvider.overrideWith((ref) => flowNotifier),
        if (control != null)
          taskFlowExecutionServiceProvider.overrideWithValue(control),
      ],
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: TaskFlowBuilderPage(
          flowId: flowId,
          startInRunMode: true,
          initialInput: initialInput,
        ),
      ),
    ),
  );
  await tester.pump();
  return flowId;
}

Future<void> _pickDocument(
  WidgetTester tester,
  Directory directory,
  int expectedLength,
) async {
  await tester.runAsync(() => tester.tap(find.text('选择文件（可多选）')));

  // The rename happens before the picker resolves the local path and updates
  // the UI. Give real file I/O time to finish between fake-clock pumps.
  final elapsed = Stopwatch()..start();
  final name = find.text('notes.pdf');
  while (name.evaluate().isEmpty) {
    if (elapsed.elapsed > const Duration(seconds: 15)) {
      fail('The picker did not display notes.pdf after copying the file');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(name, findsOneWidget);
  expect(_startButtonEnabled(tester), isTrue);
  final storage = Directory('${directory.path}/attachments');
  final copy = storage.listSync().whereType<File>().single;
  expect(copy.path, isNot(contains('.pending.')));
  expect(copy.lengthSync(), expectedLength);
}

bool _startButtonEnabled(WidgetTester tester) {
  final button = tester.widget<FilledButton>(
    find.widgetWithText(FilledButton, '开始任务流'),
  );
  return button.onPressed != null;
}

void main() {
  useTestDirectories(widgets: true);
  setUp(() {
    AppStorage.resetCache();
    // Picker I/O runs in runAsync. Do not start native cleanup from the
    // fake clock when a test unmounts a builder with unsubmitted inputs.
    TaskFlowInputCleanup.enqueueAndRetryOverrideForTesting =
        (references, {onQueued}) async {
      expect(references, everyElement(startsWith('attachments/')));
      onQueued?.call();
    };
  });
  tearDown(AppStorage.resetCache);
  tearDown(TaskFlowInputCleanup.resetOverridesForTesting);

  group('Task flow run-mode input adapts to the FIRST block', () {
    testWidgets(
      'OCR rejects a valid image selection when another manifest record is unresolved',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        ManifestDatabase.enableTestMode();
        final folderName =
            'ocr_picker_${DateTime.now().microsecondsSinceEpoch}';
        final pictureRoot = Directory('${Directory.current.path}/pictures');
        final pictureRootExisted = pictureRoot.existsSync();
        final pictureDirectory = Directory('${pictureRoot.path}/$folderName');
        pictureDirectory.createSync(recursive: true);
        final now = DateTime(2026, 1, 1);
        var validRecord = ImageRecord(
          id: 'valid-image',
          name: 'Available image',
          hash: '$folderName/available',
          format: 'png',
          createdAt: now,
          size: 4,
        );
        final unresolvedRecord = ImageRecord(
          id: 'unresolved-image',
          name: 'Missing image',
          hash: '$folderName/missing',
          format: 'png',
          createdAt: now,
          size: 4,
        );
        addTearDown(() async {
          await ImageManifest.library.delete(validRecord.storagePath);
          await ManifestDatabase.clearAllData();
          if (pictureDirectory.existsSync()) {
            pictureDirectory.deleteSync(recursive: true);
          }
          if (!pictureRootExisted &&
              pictureRoot.existsSync() &&
              pictureRoot.listSync().isEmpty) {
            pictureRoot.deleteSync();
          }
        });
        validRecord = await seedFile(ImageManifest.library, validRecord);
        await seedFile(ImageManifest.library, unresolvedRecord);
        await putBytes(
          ImageManifest.library,
          validRecord.storagePath,
          Uint8List.fromList([1, 2, 3, 4]),
        );
        File('${pictureDirectory.path}/available.png')
            .writeAsBytesSync([1, 2, 3, 4]);

        final control = _CaptureControl();
        await _pumpRunMode(
          tester,
          TaskFlowBlock(typeKey: BlockType.ocr),
          control: control,
        );
        await tester.tap(find.text('选择图片（可多选）'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Available image'));
        await tester.tap(find.text('Missing image'));
        await ImageManifest.library.delete('Missing image.png');
        await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
        await tester.pumpAndSettle();

        expect(find.textContaining('1 个已选文件无法找到或读取'), findsOneWidget);
        expect(_startButtonEnabled(tester), isFalse);
        expect(control.submitted, isNull);
      },
    );

    testWidgets('cleared image retry starts without a phantom selection',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      DirectoryMode.enabled = true;
      addTearDown(() => DirectoryMode.enabled = false);
      await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.ocr),
          initialInput: const FlowRunInput(
              text: '',
              fileVersion: '3:123',
              fileName: 'gone.png',
              manifestType: FlowInputManifestType.image,
              manifestStoragePath: ''));
      expect(_startButtonEnabled(tester), isFalse);
      expect(find.text('gone.png'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('open flow builder follows a committed image move',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      DirectoryMode.enabled = true;
      addTearDown(() => DirectoryMode.enabled = false);
      final control = _CaptureControl();
      await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.ocr),
          control: control,
          initialInput: const FlowRunInput(
              text: '/app/pictures/old/photo.png',
              fileVersion: '9:100',
              manifestType: FlowInputManifestType.image,
              manifestStoragePath: 'old/photo.png'));
      await tester.runAsync(
          () => DirectoryMode.change('pictures', 'old', 'new', () async {}));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '开始任务流'));
      await tester.pump();
      final selected = control.submitted!.single;
      expect(selected.manifestStoragePath, 'new/photo.png');
      expect(selected.text, '/app/pictures/new/photo.png');
      expect(selected.fileVersion, '9:100');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final reuse in [false, true]) {
      testWidgets(
          reuse
              ? 'moving onto a deleted selection does not revive it'
              : 'reselecting an image refreshes its version without duplicating it',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        final previous = PathProviderPlatform.instance;
        final directory = Directory.systemTemp.createTempSync('flow_repick_');
        PathProviderPlatform.instance = _Documents(directory.path);
        DirectoryMode.open = null;
        DirectoryMode.enabled = true;
        addTearDown(() {
          DirectoryMode.enabled = false;
          PathProviderPlatform.instance = previous;
          directory.deleteSync(recursive: true);
        });
        final record = (await tester.runAsync(() => ImageManifest.library
            .save('', 'Picked image', 'png', Uint8List.fromList([1, 2, 3]))))!;
        final path = (await tester
            .runAsync(() => ImageManifest.library.resolve(record.id)))!;
        final control = _CaptureControl();
        await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.ocr),
            control: control,
            initialInput: FlowRunInput(
                text: reuse ? '${directory.path}/pictures/deleted.png' : path,
                fileVersion: 'old',
                manifestType: FlowInputManifestType.image,
                manifestStoragePath: reuse ? 'deleted.png' : record.id));
        await tester.runAsync(() => tester.tap(find.text('选择图片（可多选）')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        for (var i = 0;
            i < 50 && find.text('Picked image').evaluate().isEmpty;
            i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        await tester.tap(find.text('Picked image'));
        await tester.runAsync(() =>
            tester.tap(find.byKey(const Key('media_picker_confirm_btn'))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final start = find.widgetWithText(FilledButton, '开始任务流');
        for (var i = 0;
            i < 100 && tester.widget<FilledButton>(start).onPressed == null;
            i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)));
          await tester.pump();
        }
        expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
        if (reuse) {
          await tester.runAsync(() async {
            await DirectoryMode.change(
                'pictures', 'deleted.png', null, () async {});
            await DirectoryMode.change(
                'pictures', record.id, 'deleted.png', () async {});
          });
          await tester.pump();
        }
        await tester.tap(start);
        await tester.pump();
        expect(control.submitted!.single.fileVersion, record.fileVersion);
        expect(control.submitted!.single.manifestStoragePath,
            reuse ? 'deleted.png' : record.id);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
    testWidgets('app image picker submits its durable manifest identity',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      ManifestDatabase.enableTestMode();
      final previousDocuments = PathProviderPlatform.instance;
      final directory =
          Directory.systemTemp.createTempSync('flow_manifest_picker_');
      PathProviderPlatform.instance = _Documents(directory.path);
      final record = ImageRecord(
        id: 'Picked image.png',
        name: 'Picked image',
        hash: 'task-flow-picker/image',
        format: 'png',
        createdAt: DateTime(2026, 1, 1),
        size: 4,
      );
      addTearDown(() async {
        await ImageManifest.library.delete(record.storagePath);
        await ManifestDatabase.clearAllData();
        PathProviderPlatform.instance = previousDocuments;
        directory.deleteSync(recursive: true);
      });
      await seedFile(ImageManifest.library, record);
      await putBytes(
        ImageManifest.library,
        record.storagePath,
        Uint8List.fromList([1, 2, 3, 4]),
      );
      final persistedRecord = (await ImageManifest.loadRecords()).single;
      final resolvedPath =
          await ImageManifest.readFilePath(persistedRecord.storagePath);
      expect(resolvedPath, isNotNull);

      final control = _CaptureControl();
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.ocr),
        control: control,
      );
      await tester.tap(find.text('选择图片（可多选）'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.text('Picked image'), findsOneWidget);
      await tester.tap(find.text('Picked image'));
      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '开始任务流'));
      // Starting pushes the run page, which may keep scheduled frames active.
      await tester.pump();

      final submitted = control.submitted!.single;
      expect(submitted.text, resolvedPath);
      expect(submitted.manifestStoragePath, persistedRecord.storagePath);
      expect(submitted.manifestType, FlowInputManifestType.image);
      expect(submitted.ownedStoragePath, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a restored generic file input stays a picked file', (
      tester,
    ) async {
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
        initialInput: const FlowRunInput(text: '/stored/previous.pdf'),
      );
      expect(find.text('选择文件（可多选）'), findsOneWidget);
      expect(find.text('previous.pdf'), findsOneWidget);
      expect(find.text('输入文本或链接'), findsNothing);
      expect(_startButtonEnabled(tester), isTrue);
    });

    testWidgets('a pending file picker disables starting and removing inputs', (
      tester,
    ) async {
      final originalPicker = FilePickerPlatform.instance;
      final pending = Completer<List<PlatformFile>>();
      FilePickerPlatform.instance = _InputPicker('', pending: pending);
      addTearDown(() => FilePickerPlatform.instance = originalPicker);
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
        initialInput: const FlowRunInput(text: '/stored/previous.pdf'),
      );
      expect(_startButtonEnabled(tester), isTrue);
      await tester.tap(find.text('选择文件（可多选）'));
      await tester.pump();
      expect(_startButtonEnabled(tester), isFalse);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '选择文件（可多选）'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('移除'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      pending.complete(const []);
      await tester.pumpAndSettle();
      expect(_startButtonEnabled(tester), isTrue);
    });

    testWidgets('an active launch locks picked file controls', (tester) async {
      final control = _CaptureControl()..pending = Completer<List<String>>();
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
        initialInput: const FlowRunInput(text: '/stored/previous.pdf'),
        control: control,
      );
      await tester.tap(find.widgetWithText(FilledButton, '开始任务流'));
      await tester.pump();
      expect(control.submitted!.single.text, '/stored/previous.pdf');
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, '选择文件（可多选）'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<IconButton>(
              find.ancestor(
                of: find.byTooltip('移除'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      control.pending!.complete(const []);
      await tester.pump();
    });

    testWidgets(
      'generic file input picks a real document for the submitted run',
      (tester) async {
        final directory = Directory.systemTemp.createTempSync('flow_file_ui_');
        final sharedAttachmentDirectory = Directory(
          '${directory.path}/attachments',
        )..createSync();
        final source = File('${sharedAttachmentDirectory.path}/notes.pdf');
        source.writeAsStringSync('report');
        final originalPicker = FilePickerPlatform.instance;
        final originalDocuments = PathProviderPlatform.instance;
        FilePickerPlatform.instance = _InputPicker(source.path);
        PathProviderPlatform.instance = _Documents(directory.path);
        DirectoryMode.open = null;
        addTearDown(() {
          FilePickerPlatform.instance = originalPicker;
          PathProviderPlatform.instance = originalDocuments;
          directory.deleteSync(recursive: true);
        });
        final control = _CaptureControl();
        await _pumpRunMode(
          tester,
          TaskFlowBlock(typeKey: BlockType.chat),
          inputType: IOType.file,
          control: control,
        );

        expect(find.text('选择文件（可多选）'), findsOneWidget);
        expect(find.text('输入文本或链接'), findsNothing);
        expect(_startButtonEnabled(tester), isFalse);
        final storage = Directory('${directory.path}/attachments');
        Future<void> pickFile() async {
          await tester.runAsync(() async {
            await tester.tap(find.text('选择文件（可多选）'));
            for (var attempt = 0; attempt < 100; attempt++) {
              if (storage.existsSync() &&
                  storage.listSync().whereType<File>().any((file) =>
                      file.path != source.path && file.lengthSync() == 6)) {
                await Future<void>.delayed(const Duration(milliseconds: 10));
                return;
              }
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }
            fail('The selected document was not copied into app storage');
          });
          await tester.pumpAndSettle();
        }

        await pickFile();
        expect(find.text('notes.pdf'), findsOneWidget);
        expect(_startButtonEnabled(tester), isTrue);
        final firstCopy = storage
            .listSync()
            .whereType<File>()
            .singleWhere((file) => file.path != source.path);
        expect(firstCopy.path, isNot(source.path));
        await tester.runAsync(() async {
          await tester.tap(find.byTooltip('移除'));
          for (var attempt = 0;
              attempt < 100 && firstCopy.existsSync();
              attempt++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await tester.pumpAndSettle();
        expect(firstCopy.existsSync(), isFalse);
        expect(
          source.existsSync(),
          isTrue,
          reason:
              'Removing the flow-owned copy must preserve the shared attachment',
        );
        expect(_startButtonEnabled(tester), isFalse);

        await pickFile();
        expect(find.text('notes.pdf'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, '开始任务流'));
        await tester.pump();
        final submitted = control.submitted;
        expect(submitted, hasLength(1));
        expect(p.isAbsolute(submitted!.single.text), isTrue,
            reason: 'native run inputs keep a usable local path');
        expect(submitted.single.text, isNot(source.path));
        expect(File(submitted.single.text).readAsStringSync(), 'report');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('failed removal retains ownership for dispose cleanup',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final directory =
          Directory.systemTemp.createTempSync('flow_file_cleanup_');
      final source = File('${directory.path}/notes.pdf')
        ..writeAsStringSync('report');
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      FilePickerPlatform.instance = _InputPicker(source.path);
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      final deletedPaths = <String>[];
      final queuedReferences = <String>[];
      TaskFlowInputCleanup.enqueueAndRetryOverrideForTesting = (
        references, {
        onQueued,
      }) {
        queuedReferences.addAll(references);
        onQueued?.call();
        return Future<void>.value();
      };
      TaskFlowInputCleanup.beforeDiscardForTesting = (path, version) async {
        deletedPaths.add(path);
        if (deletedPaths.length == 1) throw StateError('disk unavailable');
      };
      addTearDown(() {
        AttachmentStorage.resetOverridesForTesting();
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });

      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );
      final storage = Directory('${directory.path}/attachments');
      Future<void> pickFile() async {
        await tester.runAsync(() async {
          await tester.tap(find.text('选择文件（可多选）'));
          for (var attempt = 0; attempt < 100; attempt++) {
            if (storage.existsSync() &&
                storage.listSync().whereType<File>().any(
                      (file) => file.lengthSync() == 6,
                    )) {
              await Future<void>.delayed(const Duration(milliseconds: 10));
              return;
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          fail('The selected document was not copied into app storage');
        });
        await tester.pumpAndSettle();
      }

      await pickFile();

      await tester.tap(find.byTooltip('移除'));
      await tester.pumpAndSettle();
      expect(deletedPaths, hasLength(1));
      expect(find.text('notes.pdf'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(queuedReferences, [deletedPaths.single]);
    });

    testWidgets('failed dispose cleanup is retried by the next builder',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final directory =
          Directory.systemTemp.createTempSync('flow_dispose_cleanup_');
      final source = File('${directory.path}/notes.pdf')
        ..writeAsStringSync('report');
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      FilePickerPlatform.instance = _InputPicker(source.path);
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      final queuedReferences = <String>[];
      var retryCount = 0;
      TaskFlowInputCleanup.retryPendingOverrideForTesting = () {
        retryCount++;
        return Future<void>.value();
      };
      TaskFlowInputCleanup.enqueueAndRetryOverrideForTesting = (
        references, {
        onQueued,
      }) {
        queuedReferences.addAll(references);
        onQueued?.call();
        return Future<void>.value();
      };
      addTearDown(() {
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });

      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('选择文件（可多选）'));
        final storage = Directory('${directory.path}/attachments');
        for (var attempt = 0; attempt < 100; attempt++) {
          if (storage.existsSync() &&
              storage.listSync().whereType<File>().any(
                    (file) => file.lengthSync() == 6,
                  )) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('The selected document was not copied into app storage');
      });
      await tester.pumpAndSettle();
      expect(find.text('notes.pdf'), findsOneWidget);
      final copyPath = Directory('${directory.path}/attachments')
          .listSync()
          .whereType<File>()
          .single
          .path;

      await tester.pumpWidget(const SizedBox.shrink());
      expect(queuedReferences, ['attachments/${p.basename(copyPath)}']);
      expect(retryCount, 1);

      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );
      expect(retryCount, 2);
    });

    testWidgets('document metadata above 10 MB does not block copying', (
      tester,
    ) async {
      const appFileLimit = 10 * 1024 * 1024;
      final directory = Directory.systemTemp.createTempSync('flow_file_size_');
      final source = File('${directory.path}/notes.pdf')
        ..writeAsStringSync('document');
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      FilePickerPlatform.instance = _InputPicker(
        source.path,
        reportedSize: appFileLimit + 1,
      );
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      addTearDown(() {
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );

      await _pickDocument(tester, directory, 8);
    });

    testWidgets('oversized PNG data can be picked as a generic file', (
      tester,
    ) async {
      final directory = Directory.systemTemp.createTempSync('flow_file_png_');
      final source = File('${directory.path}/picture.png');
      // A valid 1x1 PNG followed by a sparse tail keeps the fixture cheap
      // while exercising actual PNG signature detection past 10 MB.
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
      );
      final handle = source.openSync(mode: FileMode.write);
      handle.writeFromSync(png);
      handle.setPositionSync(maxAttachmentBytes);
      handle.writeByteSync(0);
      handle.closeSync();
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      // The picker labels it as a document; the PNG bytes decide its type.
      FilePickerPlatform.instance = _InputPicker(
        source.path,
        reportedSize: maxAttachmentBytes + 1,
      );
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      addTearDown(() {
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });
      final control = _CaptureControl();
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
        control: control,
      );

      await _pickDocument(tester, directory, maxAttachmentBytes + 1);
      await tester.tap(find.widgetWithText(FilledButton, '开始任务流'));
      await tester.pump();
      final reference = control.submitted!.single.text;
      expect(p.isAbsolute(reference), isTrue,
          reason: 'native run inputs keep a usable local path');
      final copy = File(reference);
      expect(copy.lengthSync(), maxAttachmentBytes + 1);
      final copied = copy.openSync();
      expect(copied.readSync(8), png.take(8));
      copied.closeSync();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('PNG above the flow image limit is rejected before copying', (
      tester,
    ) async {
      const imageLimit = 20 * 1024 * 1024;
      final directory = Directory.systemTemp.createTempSync(
        'flow_file_huge_png_',
      );
      final source = File('${directory.path}/picture.png');
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
      );
      final handle = source.openSync(mode: FileMode.write);
      handle.writeFromSync(png);
      handle.setPositionSync(imageLimit);
      handle.writeByteSync(0);
      handle.closeSync();
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      FilePickerPlatform.instance = _InputPicker(
        source.path,
        reportedSize: imageLimit + 1,
      );
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      addTearDown(() {
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );

      await tester.runAsync(() async {
        await tester.tap(find.text('选择文件（可多选）'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('超过 20 MB'), findsOneWidget);
      expect(_startButtonEnabled(tester), isFalse);
      expect(Directory('${directory.path}/attachments').existsSync(), isFalse);
    });

    testWidgets('real file length above 10 MB remains copyable', (
      tester,
    ) async {
      const appFileLimit = 10 * 1024 * 1024;
      final directory = Directory.systemTemp.createTempSync('flow_file_real_');
      final source = File('${directory.path}/notes.pdf');
      final handle = source.openSync(mode: FileMode.write);
      handle.setPositionSync(appFileLimit);
      handle.writeByteSync(1);
      handle.closeSync();
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      // Picker metadata can be stale; the on-disk file is over the limit.
      FilePickerPlatform.instance = _InputPicker(source.path, reportedSize: 6);
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      addTearDown(() {
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );

      await _pickDocument(tester, directory, appFileLimit + 1);
    });

    testWidgets('leaving an unsubmitted file run removes its copied input', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final directory = Directory.systemTemp.createTempSync('flow_file_exit_');
      final source = File('${directory.path}/notes.pdf')
        ..writeAsStringSync('report');
      final originalPicker = FilePickerPlatform.instance;
      final originalDocuments = PathProviderPlatform.instance;
      FilePickerPlatform.instance = _InputPicker(source.path);
      PathProviderPlatform.instance = _Documents(directory.path);
      DirectoryMode.open = null;
      final queuedReferences = <String>[];
      TaskFlowInputCleanup.retryPendingOverrideForTesting =
          () => Future<void>.value();
      TaskFlowInputCleanup.enqueueAndRetryOverrideForTesting = (
        references, {
        onQueued,
      }) {
        queuedReferences.addAll(references);
        onQueued?.call();
        return Future<void>.value();
      };
      addTearDown(() {
        FilePickerPlatform.instance = originalPicker;
        PathProviderPlatform.instance = originalDocuments;
        directory.deleteSync(recursive: true);
      });
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.chat),
        inputType: IOType.file,
      );

      final storage = Directory('${directory.path}/attachments');
      await tester.runAsync(() async {
        await tester.tap(find.text('选择文件（可多选）'));
        for (var attempt = 0; attempt < 100; attempt++) {
          if (storage.existsSync() &&
              storage.listSync().whereType<File>().any(
                    (file) => file.lengthSync() == 6,
                  )) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('The picker did not copy the selected file');
      });
      await tester.pumpAndSettle();
      final copy = storage.listSync().whereType<File>().single;
      expect(find.text('notes.pdf'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(queuedReferences, ['attachments/${p.basename(copy.path)}']);
    });

    testWidgets(
        'CatCatch first: URL + 时/分/秒 box, start disabled until a valid '
        'URL is entered', (tester) async {
      await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.catcatch));

      // Header names the first block, not the generic input type.
      expect(find.text('输入（下载网页资源）'), findsOneWidget);

      // Empty state: no URL field yet, add button present, start disabled.
      expect(find.text('添加网页资源'), findsOneWidget);
      expect(_startButtonEnabled(tester), isFalse);

      // Add an entry → the CatCatch main box appears (URL + 时/分/秒).
      await tester.tap(find.text('添加网页资源'));
      await tester.pump();
      expect(find.text('请输入视频/音频网页URL'), findsOneWidget);
      expect(find.text('时'), findsOneWidget);
      expect(find.text('分'), findsOneWidget);
      expect(find.text('秒'), findsOneWidget);
      expect(find.textContaining('预览'), findsOneWidget);
      expect(_startButtonEnabled(tester), isFalse);

      // Invalid URL keeps the start button disabled.
      await tester.enterText(
        find.widgetWithText(TextField, '请输入视频/音频网页URL'),
        'not-a-url',
      );
      await tester.pump();
      expect(_startButtonEnabled(tester), isFalse);

      // Valid URL enables start.
      await tester.enterText(
        find.widgetWithText(TextField, '请输入视频/音频网页URL'),
        'https://example.com/video',
      );
      await tester.pump();
      expect(_startButtonEnabled(tester), isTrue);
    });

    testWidgets(
        'OCR first: multi-select image picker button, no manual '
        'path/identifier text field', (tester) async {
      await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.ocr));

      expect(find.text('选择图片（可多选）'), findsOneWidget);
      // The old "输入 图片 路径或标识" manual field must be gone — the
      // user must pick real files ("必须确切的选择").
      expect(find.textContaining('路径或标识'), findsNothing);
      expect(_startButtonEnabled(tester), isFalse);
    });

    testWidgets('ASR first: multi-select audio picker button', (tester) async {
      await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.asr));

      expect(find.text('选择音频（可多选）'), findsOneWidget);
      expect(find.textContaining('路径或标识'), findsNothing);
    });

    testWidgets('AudioSeparation first: multi-select video picker button', (
      tester,
    ) async {
      await _pumpRunMode(
        tester,
        TaskFlowBlock(typeKey: BlockType.audioSeparation),
      );

      expect(find.text('选择视频（可多选）'), findsOneWidget);
      expect(find.textContaining('路径或标识'), findsNothing);
    });

    testWidgets('TTS first: plain text input box', (tester) async {
      await _pumpRunMode(tester, TaskFlowBlock(typeKey: BlockType.tts));

      expect(find.text('输入（语音合成）'), findsOneWidget);
      expect(find.text('输入文本或链接'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });
}
