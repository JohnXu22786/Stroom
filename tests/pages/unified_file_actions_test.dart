import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:stroom/catcatch/models/media_kind.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/audio_player_page.dart';
import 'package:stroom/pages/gallery_viewer_page.dart';
import 'package:stroom/pages/ocr_page.dart';
import 'package:stroom/pages/text_preview_edit_page.dart';
import 'package:stroom/pages/text_storage_shared.dart';
import 'package:stroom/pages/tts_create_page.dart';
import 'package:stroom/pages/unified_file_actions.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';

import '../support/directory_fixtures.dart' show useTestDirectories;
import '../fake_file_picker.dart';

class _TextImportPicker extends FilePickerPlatform {
  _TextImportPicker(this.files);

  final List<PlatformFile> files;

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
  }) async =>
      files;
}

class _ActionsHarness extends ConsumerStatefulWidget {
  const _ActionsHarness({
    this.path,
    this.allowOpen = true,
    this.expectedVersion,
    this.expectedAudioVersion,
    this.currentFolder = 'Trips/day1',
    required this.onChanged,
    super.key,
  });

  final String? path;
  final bool allowOpen;
  final String? expectedVersion;
  final String? expectedAudioVersion;
  final String currentFolder;
  final Future<void> Function() onChanged;

  @override
  ConsumerState<_ActionsHarness> createState() => _ActionsHarnessState();
}

class _ActionsHarnessState extends ConsumerState<_ActionsHarness> {
  List<UnifiedFileAction> _create = const [];
  List<UnifiedFileAction> _file = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final create = await UnifiedFileActions.createActions(
      context,
      ref,
      currentFolder: widget.currentFolder,
      onChanged: widget.onChanged,
    );
    if (!mounted) return;
    final file = widget.path == null
        ? const <UnifiedFileAction>[]
        : await UnifiedFileActions.fileActions(
            context,
            ref,
            relativePath: widget.path!,
            expectedVersion:
                widget.expectedVersion ??
                await DirectoryMode.store('files').then(
                  (store) => store.version(widget.path!),
                ),
            onChanged: widget.onChanged,
          );
    if (!mounted) return;
    setState(() {
      _create = create;
      _file = file;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(
          children: [
            FilledButton(
              key: const ValueKey('typed-open'),
              onPressed: widget.path == null
                  ? null
                  : () => UnifiedFileActions.open(
                        context,
                        ref,
                        relativePath: widget.path!,
                        expectedVersion: widget.expectedVersion,
                        expectedAudioVersion: widget.expectedAudioVersion,
                        onChanged: widget.onChanged,
                        canOpen: () => widget.allowOpen,
                      ),
              child: const Text('Open'),
            ),
            for (var i = 0; i < _create.length; i++)
              TextButton(
                key: ValueKey('create-$i'),
                onPressed: () => _create[i].invoke(),
                child: Text(_create[i].label),
              ),
            for (var i = 0; i < _file.length; i++)
              TextButton(
                key: ValueKey('file-$i'),
                onPressed: () => _file[i].invoke(),
                child: Text(_file[i].label),
              ),
          ],
        ),
      );
}

Widget _app({
  String? path,
  bool allowOpen = true,
  String? expectedVersion,
  String? expectedAudioVersion,
  String currentFolder = 'Trips/day1',
  Key? key,
  required Future<void> Function() onChanged,
}) =>
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: _ActionsHarness(
          key: key,
          path: path,
          allowOpen: allowOpen,
          expectedVersion: expectedVersion,
          expectedAudioVersion: expectedAudioVersion,
          currentFolder: currentFolder,
          onChanged: onChanged,
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTestDirectories(widgets: true);

  late bool previousUnified;
  setUp(() {
    previousUnified = DirectoryMode.unified;
    DirectoryMode.unified = true;
  });
  tearDown(() => DirectoryMode.unified = previousUnified);

  testWidgets(
    'text create keeps the captured nested folder and cancel signal',
    (tester) async {
      var changes = 0;
      await tester.pumpWidget(
        _app(
          onChanged: () async {
            changes++;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('create-0')));
      await tester.pumpAndSettle();

      final create = tester.widget<TextCreatePage>(find.byType(TextCreatePage));
      expect(create.initialFolder, 'Trips/day1');
      Navigator.of(tester.element(find.byType(TextCreatePage))).pop();
      await tester.pumpAndSettle();
      expect(changes, 0);
    },
  );

  testWidgets('typed Open edits extensionless text and ignores stale paths', (
    tester,
  ) async {
    final record = await TextManifest.library.save(
      '',
      '.env',
      '',
      Uint8List.fromList(utf8.encode('MODE=test')),
    );
    var changes = 0;
    await tester.pumpWidget(
      _app(
        path: record.id,
        onChanged: () async {
          changes++;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();
    final editor = tester.widget<TextPreviewEditPage>(
      find.byType(TextPreviewEditPage),
    );
    expect(editor.initialContent, 'MODE=test');
    Navigator.of(tester.element(find.byType(TextPreviewEditPage))).pop();
    await tester.pumpAndSettle();
    expect(changes, 1);

    await TextManifest.library.delete(record.id);
    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();
    expect(find.byType(TextPreviewEditPage), findsNothing);
    expect(changes, 1);
  });

  testWidgets('typed Open reads one selected text path without listing library',
      (
    tester,
  ) async {
    final record = await TextManifest.library.save(
      '',
      'selected',
      'txt',
      Uint8List.fromList(utf8.encode('selected text')),
    );
    final store = await TextManifest.library.store;
    for (var i = 0; i < 80; i++) {
      await store.write('unrelated-$i.txt', Uint8List(1), exact: true);
    }
    var textScans = 0;
    DirectoryLibrary.beforeRecordsScanForTesting = (root) {
      if (root == 'texts') textScans++;
    };
    addTearDown(() => DirectoryLibrary.beforeRecordsScanForTesting = null);
    await tester.pumpWidget(_app(path: record.id, onChanged: () async {}));
    await tester.pumpAndSettle();
    textScans = 0;

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();

    expect(find.byType(TextPreviewEditPage), findsOneWidget);
    expect(
        tester
            .widget<TextPreviewEditPage>(
              find.byType(TextPreviewEditPage),
            )
            .initialContent,
        'selected text');
    expect(textScans, 0);

    Navigator.of(tester.element(find.byType(TextPreviewEditPage))).pop();
    await tester.pumpAndSettle();
    await store.write('malformed.txt', Uint8List.fromList([0xff]));
    await tester
        .pumpWidget(_app(path: 'malformed.txt', onChanged: () async {}));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();
    expect(find.byType(TextPreviewEditPage), findsNothing);
  });

  testWidgets('text beside a video remains an independent text file', (
    tester,
  ) async {
    final store = await TextManifest.library.store;
    await store.write('lesson.mov', Uint8List.fromList([1, 2, 3]), exact: true);
    await store.write(
      'lesson.mov.txt',
      Uint8List.fromList(utf8.encode('independent notes')),
      exact: true,
    );
    DirectoryLibrary.audioProbeOverrideForTesting =
        (_) async => CatCatchMediaKind.video;
    addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);

    await tester.pumpWidget(
      _app(path: 'lesson.mov.txt', onChanged: () async {}),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();

    expect(find.byType(TextPreviewEditPage), findsOneWidget);
    expect(find.text('independent notes'), findsOneWidget);
  });

  testWidgets('typed Open rechecks a newly audio-classified companion',
      (tester) async {
    final store = await TextManifest.library.store;
    await store.write(
      'clip.avi.txt',
      Uint8List.fromList(utf8.encode('audio source text')),
      exact: true,
    );
    await tester.pumpWidget(
      _app(path: 'clip.avi.txt', onChanged: () async {}),
    );
    await tester.pumpAndSettle();
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return CatCatchMediaKind.audio;
    };
    addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
    await store.write('clip.avi', Uint8List.fromList([1]), exact: true);

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(TextPreviewEditPage), findsNothing);
    expect(probes, 1);
  }, skip: kIsWeb);

  testWidgets('typed Open shows the saved companion in the audio player', (
    tester,
  ) async {
    final audio = await FileManifest.library.save(
      '',
      'voice',
      'wav',
      Uint8List.fromList([1, 2, 3]),
      sourceText: Uint8List.fromList(utf8.encode('saved source text')),
    );
    final store = await FileManifest.library.store;
    final audioVersion = await store.version(audio.id);
    final sourceVersion = await store.version(audio.textStoragePath);
    await tester.pumpWidget(
      _app(
        path: audio.textStoragePath,
        expectedVersion: sourceVersion,
        expectedAudioVersion: audioVersion,
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final page = tester.widget<AudioPlayerPage>(find.byType(AudioPlayerPage));
    expect(page.filePath, audio.id);
    expect(page.expectedVersion, audioVersion);
    expect(page.expectedSourceVersion, sourceVersion);
  });

  testWidgets('typed Open retains the displayed companion path casing', (
    tester,
  ) async {
    final audio = await FileManifest.library.save(
      '',
      'mixed-case-source',
      'wav',
      Uint8List.fromList([1, 2, 3]),
    );
    final companionPath = '${audio.id}.TXT';
    final store = await FileManifest.library.store;
    await store.write(
      companionPath,
      Uint8List.fromList(utf8.encode('source text')),
      exact: true,
    );
    final audioVersion = await store.version(audio.id);
    final sourceVersion = await store.version(companionPath);
    await tester.pumpWidget(
      _app(
        path: companionPath,
        expectedVersion: sourceVersion,
        expectedAudioVersion: audioVersion,
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final page = tester.widget<AudioPlayerPage>(find.byType(AudioPlayerPage));
    expect(page.filePath, audio.id);
    expect(page.sourceTextPath, companionPath);
    expect(page.expectedSourceVersion, sourceVersion);
  });

  testWidgets('typed Open rejects an audio primary replaced since display', (
    tester,
  ) async {
    final audio = await FileManifest.library.save(
      '',
      'voice',
      'wav',
      Uint8List.fromList([1, 2, 3]),
      sourceText: Uint8List.fromList(utf8.encode('source text')),
    );
    final store = await FileManifest.library.store;
    final audioVersion = await store.version(audio.id);
    final sourceVersion = await store.version(audio.textStoragePath);
    await tester.pumpWidget(
      _app(
        path: audio.textStoragePath,
        expectedVersion: sourceVersion,
        expectedAudioVersion: audioVersion,
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();
    await store.write(
      audio.id,
      Uint8List.fromList([4, 5, 6]),
      replace: true,
      exact: true,
    );

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();

    final unavailable = AppLocalizations.of(
      tester.element(find.byType(_ActionsHarness)),
    )!
        .taskFlowUiSelectedFilesUnavailable(1);
    expect(find.byType(AudioPlayerPage), findsNothing);
    expect(find.text(unavailable), findsOneWidget);
  });

  testWidgets('typed Open rejects a deleted audio primary since display', (
    tester,
  ) async {
    final audio = await FileManifest.library.save(
      '',
      'voice',
      'wav',
      Uint8List.fromList([1, 2, 3]),
      sourceText: Uint8List.fromList(utf8.encode('source text')),
    );
    final store = await FileManifest.library.store;
    final audioVersion = await store.version(audio.id);
    final sourceVersion = await store.version(audio.textStoragePath);
    await tester.pumpWidget(
      _app(
        path: audio.textStoragePath,
        expectedVersion: sourceVersion,
        expectedAudioVersion: audioVersion,
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();
    final unavailable = AppLocalizations.of(
      tester.element(find.byType(_ActionsHarness)),
    )!
        .taskFlowUiSelectedFilesUnavailable(1);
    await store.delete(audio.id, fileOnly: true);

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();

    expect(find.byType(AudioPlayerPage), findsNothing);
    expect(find.text(unavailable), findsOneWidget);
  });

  testWidgets('typed Open rejects a source replaced since display', (
    tester,
  ) async {
    final audio = await FileManifest.library.save(
      '',
      'voice',
      'wav',
      Uint8List.fromList([1, 2, 3]),
      sourceText: Uint8List.fromList(utf8.encode('source text')),
    );
    final store = await FileManifest.library.store;
    final audioVersion = await store.version(audio.id);
    final sourceVersion = await store.version(audio.textStoragePath);
    await tester.pumpWidget(
      _app(
        path: audio.textStoragePath,
        expectedVersion: sourceVersion,
        expectedAudioVersion: audioVersion,
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();
    await store.write(
      audio.textStoragePath,
      Uint8List.fromList(utf8.encode('external source replacement')),
      replace: true,
      exact: true,
    );

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();

    final unavailable = AppLocalizations.of(
      tester.element(find.byType(_ActionsHarness)),
    )!
        .taskFlowUiSelectedFilesUnavailable(1);
    expect(find.byType(AudioPlayerPage), findsNothing);
    expect(find.text(unavailable), findsOneWidget);
  });

  testWidgets('typed Open rejects a deleted source since display', (
    tester,
  ) async {
    final audio = await FileManifest.library.save(
      '',
      'voice',
      'wav',
      Uint8List.fromList([1, 2, 3]),
      sourceText: Uint8List.fromList(utf8.encode('source text')),
    );
    final store = await FileManifest.library.store;
    final audioVersion = await store.version(audio.id);
    final sourceVersion = await store.version(audio.textStoragePath);
    await tester.pumpWidget(
      _app(
        path: audio.textStoragePath,
        expectedVersion: sourceVersion,
        expectedAudioVersion: audioVersion,
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();
    await store.delete(audio.textStoragePath, fileOnly: true);

    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();

    final unavailable = AppLocalizations.of(
      tester.element(find.byType(_ActionsHarness)),
    )!
        .taskFlowUiSelectedFilesUnavailable(1);
    expect(find.byType(AudioPlayerPage), findsNothing);
    expect(find.text(unavailable), findsOneWidget);
  });

  testWidgets('text import preserves dotfiles and rejects invalid UTF-8', (
    tester,
  ) async {
    await TextManifest.library.save(
      '',
      '.env',
      '',
      Uint8List.fromList(utf8.encode('MODE=existing')),
    );
    final originalPicker = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = originalPicker);
    FilePickerPlatform.instance = _TextImportPicker([
      FakePlatformFile(
        name: '.env',
        bytes: Uint8List.fromList(utf8.encode('MODE=first')),
      ),
      FakePlatformFile(
        name: '.env',
        bytes: Uint8List.fromList(utf8.encode('MODE=second')),
      ),
      FakePlatformFile(
        name: '.settings.txt',
        bytes: Uint8List.fromList(utf8.encode('theme=dark')),
      ),
      FakePlatformFile(name: 'empty.txt', bytes: Uint8List(0)),
      FakePlatformFile(name: 'empty.md', bytes: Uint8List(0)),
      FakePlatformFile(name: '.empty.env', bytes: Uint8List(0)),
      FakePlatformFile(name: 'invalid.env', bytes: Uint8List.fromList([0xff])),
    ]);
    var changes = 0;
    await tester.pumpWidget(
      _app(
        currentFolder: '',
        onChanged: () async {
          changes++;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-8')));
    await tester.pumpAndSettle();

    final records = await TextManifest.library.records();
    expect(
        records.map((record) => record.id),
        unorderedEquals([
          '.env',
          ' (2).env',
          ' (3).env',
          '.settings.txt',
          'empty.txt',
          'empty.md',
          '.empty.env',
        ]));
    expect(await TextManifest.readText('.env'), 'MODE=existing');
    expect(await TextManifest.readText(' (2).env'), 'MODE=first');
    expect(await TextManifest.readText(' (3).env'), 'MODE=second');
    expect(await TextManifest.readText('.settings.txt'), 'theme=dark');
    expect(await TextManifest.readText('empty.txt'), '');
    expect(await TextManifest.readText('empty.md'), '');
    expect(await TextManifest.readText('.empty.env'), '');
    expect(changes, 1);
  });

  testWidgets('typed Open does not push a viewer after becoming inactive', (
    tester,
  ) async {
    final record = await TextManifest.library.save(
      '',
      'inactive.txt',
      'txt',
      Uint8List.fromList(utf8.encode('inactive')),
    );
    await tester.pumpWidget(
      _app(path: record.id, allowOpen: false, onChanged: () async {}),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();
    expect(find.byType(TextPreviewEditPage), findsNothing);
  });

  testWidgets('image edit opens crop tools and OCR receives selected bytes', (
    tester,
  ) async {
    final record = await ImageManifest.library.save(
      '',
      'sketch',
      'png',
      Uint8List.fromList(img.encodePng(img.Image(width: 1, height: 1))),
    );
    await tester.pumpWidget(_app(path: record.id, onChanged: () async {}));
    await tester.pumpAndSettle();
    var imageScans = 0;
    DirectoryLibrary.beforeRecordsScanForTesting = (root) {
      if (root == 'images') imageScans++;
    };
    addTearDown(() => DirectoryLibrary.beforeRecordsScanForTesting = null);

    await tester.tap(find.byKey(const ValueKey('file-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(GalleryViewerPage), findsOneWidget);
    expect(imageScans, 0);
    Navigator.of(tester.element(find.byType(GalleryViewerPage))).pop();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const ValueKey('file-1')));
    await tester.pumpAndSettle();
    final ocr = tester.widget<OcrPage>(find.byType(OcrPage));
    expect(ocr.initialImages, hasLength(1));
    expect(ocr.initialImages.single.sourceName, 'sketch.png');
    expect(imageScans, 0);
  });

  testWidgets('unsupported image formats do not expose preview or edit', (
    tester,
  ) async {
    expect(UnifiedFileActions.supportsOpen('photo.heic'), isFalse);
    expect(UnifiedFileActions.supportsOpen('photo.avif'), isFalse);
    expect(UnifiedFileActions.supportsOpen('photo.tiff'), isFalse);
    expect(UnifiedFileActions.supportsOpen('photo.png'), isTrue);
    final record = await ImageManifest.library.save(
      '',
      'photo',
      'heic',
      Uint8List.fromList([1, 2, 3]),
    );
    await tester.pumpWidget(_app(path: record.id, onChanged: () async {}));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('file-0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('typed-open')));
    await tester.pumpAndSettle();
    expect(find.byType(GalleryViewerPage), findsNothing);
  });

  testWidgets('specialized file action rejects a replacement before menu load', (
    tester,
  ) async {
    final record = await ImageManifest.library.save(
      '',
      'stale-before-menu',
      'png',
      Uint8List.fromList(img.encodePng(img.Image(width: 1, height: 1))),
    );
    final store = await FileManifest.library.store;
    final displayedVersion = await store.version(record.id);
    await store.delete(record.id, fileOnly: true);
    await store.write(record.id, Uint8List.fromList([5, 6, 7, 8]), exact: true);
    var changes = 0;
    await tester.pumpWidget(_app(
      path: record.id,
      expectedVersion: displayedVersion,
      onChanged: () async {
        changes++;
      },
    ));
    await tester.pumpAndSettle();

    expect(find.text('Edit'), findsNothing);
    expect(changes, 1);
  });

  testWidgets('specialized file action rejects replacement after menu load', (
    tester,
  ) async {
    final record = await ImageManifest.library.save(
      '',
      'stale-image',
      'png',
      Uint8List.fromList(img.encodePng(img.Image(width: 1, height: 1))),
    );
    final store = await FileManifest.library.store;
    final displayedVersion = await store.version(record.id);
    var changes = 0;
    await tester.pumpWidget(_app(
      path: record.id,
      expectedVersion: displayedVersion,
      onChanged: () async {
        changes++;
      },
    ));
    await tester.pumpAndSettle();

    await store.delete(record.id, fileOnly: true);
    await store.write(record.id, Uint8List.fromList([1, 2, 3, 4]), exact: true);
    await tester.tap(find.byKey(const ValueKey('file-0')));
    await tester.pumpAndSettle();

    expect(find.byType(GalleryViewerPage), findsNothing);
    expect(changes, 1);
  });

  testWidgets('audio regeneration requires source text and preserves choice', (
    tester,
  ) async {
    final record = await FileManifest.library.save(
      '',
      'narration',
      'mp3',
      Uint8List.fromList([1, 2, 3]),
    );
    var changes = 0;
    await tester.pumpWidget(
      _app(
        path: record.id,
        onChanged: () async {
          changes++;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Regenerate'), findsNothing);

    await FileManifest.library.saveSourceText(record.id, 'source words');
    await tester.pumpWidget(
      _app(
        key: const ValueKey('with-companion'),
        path: record.id,
        onChanged: () async {
          changes++;
        },
      ),
    );
    await tester.pumpAndSettle();
    var audioScans = 0;
    DirectoryLibrary.beforeRecordsScanForTesting = (root) {
      if (root == 'tts_audio') audioScans++;
    };
    addTearDown(() => DirectoryLibrary.beforeRecordsScanForTesting = null);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(_ActionsHarness)),
    )!;
    expect(find.text(l10n.ttsRegenerate), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('file-0')));
    await tester.pumpAndSettle();
    expect(audioScans, 0);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(l10n.imageEditorSaveAs), findsOneWidget);
    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();
    expect(find.byType(TTSCreatePage), findsNothing);
    expect(changes, 0);

    await tester.tap(find.byKey(const ValueKey('file-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.imageEditorSaveAs));
    await tester.pumpAndSettle();
    final saveAs = tester.widget<TTSCreatePage>(find.byType(TTSCreatePage));
    expect(saveAs.isOverwrite, isFalse);
    expect(saveAs.replaceRecordId, isNull);
    expect(saveAs.initialFolder, '');
    Navigator.of(tester.element(find.byType(TTSCreatePage))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('file-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, l10n.ttsRegenerate));
    await tester.pumpAndSettle();
    final overwrite = tester.widget<TTSCreatePage>(find.byType(TTSCreatePage));
    expect(overwrite.isOverwrite, isTrue);
    expect(overwrite.replaceRecordId, record.id);
    expect(overwrite.replaceVersion, isNotNull);
  });

  testWidgets('audio-only shared containers retain regeneration actions', (
    tester,
  ) async {
    final previousProbe = DirectoryLibrary.audioProbeOverrideForTesting;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async =>
        CatCatchMediaKind.audio;
    addTearDown(() =>
        DirectoryLibrary.audioProbeOverrideForTesting = previousProbe);
    final store = await FileManifest.library.store;
    await store.write('clip.avi', Uint8List.fromList([1, 2, 3]), exact: true);
    await store.write(
      'clip.avi.txt',
      Uint8List.fromList(utf8.encode('source words')),
      exact: true,
    );

    await tester.pumpWidget(
      _app(
        path: 'clip.avi',
        onChanged: () async {},
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(_ActionsHarness)),
    )!;
    expect(find.text(l10n.ttsRegenerate), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('file-0')));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
