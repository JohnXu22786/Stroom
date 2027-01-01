import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/audio_playback.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/unified_files_browser_page.dart';
import 'package:stroom/pages/unified_task_list/file_opener.dart';
import 'package:stroom/pages/files_page_shared.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/widgets/constrained_text.dart';

import '../qa/round14_qa_font_loader.dart';

class _GatedPreferencesStore extends InMemorySharedPreferencesStore {
  _GatedPreferencesStore(super.data, this.gate) : super.withData();

  final Completer<void> gate;

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    await gate.future;
    return super.getAllWithParameters(parameters);
  }
}

class _TestMiniAudioPlayer extends AudioPlayerAdapter {
  final _positions = StreamController<Duration>.broadcast();
  final _durations = StreamController<Duration?>.broadcast();
  final _states = StreamController<void>.broadcast();
  final _playbackFinished = Completer<void>();
  bool isPlaying = false;
  bool disposed = false;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<Duration?> get durationStream => _durations.stream;

  @override
  Stream<void> get stateStream => _states.stream;

  @override
  bool get playing => isPlaying;

  @override
  Future<void> load(String filePath) async {
    _durations.add(const Duration(seconds: 60));
  }

  @override
  Future<void> play() {
    isPlaying = true;
    _states.add(null);
    return _playbackFinished.future;
  }

  @override
  void pause() {
    isPlaying = false;
    _states.add(null);
    if (!_playbackFinished.isCompleted) _playbackFinished.complete();
  }

  @override
  Future<void> seek(Duration position) async => _positions.add(position);

  @override
  Future<void> dispose() async {
    disposed = true;
    if (!_playbackFinished.isCompleted) _playbackFinished.complete();
    await _positions.close();
    await _durations.close();
    await _states.close();
  }
}

class _TransferBrowserStore extends DirectoryStore {
  _TransferBrowserStore(String documentsPath)
      : super.native('files', documentsPath: documentsPath);

  @override
  Future<DirectorySnapshot> scanSnapshot() async => (
        files: {
          'copy-me.txt': (size: 12, modified: DateTime(2025)),
          'move-me.txt': (size: 12, modified: DateTime(2025)),
        },
        folders: const <String>{},
      );

  @override
  Future<String> version(String path) async {
    final snapshot = await scanSnapshot();
    final stat = snapshot.files[path];
    if (stat == null) throw DirectoryEntryUnavailable(path);
    return '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
  }
}

class _BrowserStore extends Fake implements DirectoryStore {
  static Completer<void>? scanGate;
  static bool delayRead = false;
  static bool delayCreation = false;
  static Completer<void>? versionGate;
  static Object? versionFailure;
  static final versionOverrides = <String, String>{};
  static final created = <String>[];

  @override
  Future<String> createFolder(
    String path, {
    bool exact = false,
    String? webReceiptKey,
    Future<Uint8List> Function(String targetPath)? webReceipt,
    String? ownershipToken,
  }) async {
    if (delayCreation) await Future<void>.delayed(const Duration(seconds: 5));
    created.add(path);
    return path;
  }

  static int maxDepth = 30;
  static bool slowPreview = false;
  static Uint8List? portrait;
  static bool replaceText = false;
  static bool replaceFolder = false;
  static bool returnEmpty = false;
  static bool failScans = false;
  static bool includeVideo = false;
  static bool includeBulkImages = false;
  static bool includeAudioCompanion = false;
  static bool includeFilesOnlyFolder = false;
  static bool includeLongFolders = false;
  static bool failNativePath = false;
  static bool failReads = false;
  static final nativePathCalls = <String>[];
  static final resolvedPaths = <String>[];
  static final readLimits = <int?>[];

  String _level(int value) => 'Level ${value.toString().padLeft(2, '0')}';

  @override
  Future<DirectorySnapshot> scanSnapshot() async {
    await scanGate?.future;
    if (failScans) throw StateError('scan unavailable');
    if (returnEmpty) {
      return (
        files: const <String, ({int size, DateTime modified})>{},
        folders: const <String>{},
      );
    }
    return (
      files: {
        if (!replaceText) 'root.txt': (size: 12, modified: DateTime(2025)),
        if (replaceFolder) 'Archive': (size: 9, modified: DateTime(2026)),
        'root.png': (size: 8, modified: DateTime(2025)),
        if (includeAudioCompanion)
          'voice.wav': (size: 128, modified: DateTime(2025)),
        if (includeAudioCompanion)
          'voice.wav.txt': (size: 32, modified: DateTime(2025)),
        if (includeBulkImages)
          for (var index = 0; index < 120; index++)
            'bulk-image-${index.toString().padLeft(3, '0')}.png': (
              size: 512,
              modified: DateTime(2025),
            ),
        'Level 01/Level 02/needle.md': (size: 128, modified: DateTime(2025)),
        'Level 01/Level 02/photo.png': (size: 256, modified: DateTime(2025)),
        'Level 01/Level 02/vector.svg': (size: 48, modified: DateTime(2025)),
        if (includeVideo)
          'Level 01/Level 02/large.mp4': (
            size: 3 * 1024 * 1024,
            modified: DateTime(2025),
          ),
        'Level 01/sibling.txt': (size: 64, modified: DateTime(2025)),
        if (includeFilesOnlyFolder)
          'FilesOnly/readme.txt': (size: 8, modified: DateTime(2025)),
        for (var sibling = 1; sibling <= 24; sibling++)
          'Level 01/Level 02/Sibling ${sibling.toString().padLeft(2, '0')}': (
            size: sibling,
            modified: DateTime(2025),
          ),
      },
      folders: {
        ...created,
        if (replaceText) 'root.txt',
        for (var depth = 1; depth <= maxDepth; depth++)
          List.generate(depth, (i) => _level(i + 1)).join('/'),
        'Level 01/Level 02/Sibling',
        if (!replaceFolder) 'Archive',
        if (!replaceFolder) 'Archive/Child',
        'Archive-child',
        if (includeFilesOnlyFolder) 'FilesOnly',
        if (includeLongFolders)
          for (var depth = 1; depth <= 12; depth++)
            List.filled(
              depth,
              'A very long folder segment that should stay within the menu width',
            ).join('/'),
      },
    );
  }

  @override
  Future<List<DirectoryEntry>> list(
      [String folder = '', int? matchingSize]) async {
    final snapshot = await scanSnapshot();
    bool isDirectChild(String path) {
      final prefix = folder.isEmpty ? '' : '$folder/';
      if (!path.startsWith(prefix)) return false;
      return !path.substring(prefix.length).contains('/');
    }

    return [
      for (final path in snapshot.folders.where(isDirectChild))
        (path: path, isFolder: true),
      for (final entry in snapshot.files.entries.where(
        (entry) =>
            isDirectChild(entry.key) &&
            (matchingSize == null || entry.value.size == matchingSize),
      ))
        (path: entry.key, isFolder: false),
    ];
  }

  @override
  Future<T?> withWebFileUrl<T>(
    String path,
    Future<T?> Function(String) use,
  ) async {
    resolvedPaths.add(path);
    return null;
  }

  @override
  Future<String?> nativePath(String path) async {
    nativePathCalls.add(path);
    if (failNativePath) throw StateError('file no longer available');
    resolvedPaths.add(path);
    return path;
  }

  @override
  Future<String> version(String path) async {
    await versionGate?.future;
    if (versionFailure != null) throw versionFailure!;
    final override = versionOverrides[path];
    if (override != null) return override;
    final stat = (await scanSnapshot()).files[path];
    return stat == null
        ? 'version:$path'
        : '${stat.size}:${stat.modified.microsecondsSinceEpoch}';
  }

  @override
  Future<Uint8List> read(String path, {int? maxBytes}) async {
    if (failReads) throw StateError('file no longer available');
    readLimits.add(maxBytes);
    if (delayRead && path == 'root.txt') {
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    if (path == 'root.png' && portrait != null) return portrait!;
    return Uint8List.fromList(
      utf8.encode(
        path.endsWith('.txt') ? 'Files store text content' : 'sample',
      ),
    );
  }

  @override
  Future<Uint8List> readPrefix(String path, int limit) async {
    if (slowPreview) {
      await Future<void>.delayed(const Duration(seconds: 1));
      return Uint8List.fromList(utf8.encode('new preview content'));
    }
    return Uint8List.fromList(utf8.encode('sample preview content'));
  }

  @override
  Future<DirectorySnapshotPage> scanSnapshotPage({
    DirectorySnapshotScanCursor? cursor,
    int maxEntries = 256,
  }) async =>
      DirectorySnapshotPage(
        snapshot: (files: const {}, folders: const {}),
        cursor: null,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    _BrowserStore.maxDepth = 30;
    _BrowserStore.scanGate = null;
    _BrowserStore.delayRead = false;
    _BrowserStore.delayCreation = false;
    _BrowserStore.versionGate = null;
    _BrowserStore.versionFailure = null;
    _BrowserStore.versionOverrides.clear();
    _BrowserStore.created.clear();
    _BrowserStore.slowPreview = false;
    _BrowserStore.portrait = null;
    _BrowserStore.replaceText = false;
    _BrowserStore.replaceFolder = false;
    _BrowserStore.returnEmpty = false;
    _BrowserStore.failScans = false;
    _BrowserStore.includeVideo = false;
    _BrowserStore.includeBulkImages = false;
    _BrowserStore.includeAudioCompanion = false;
    _BrowserStore.includeFilesOnlyFolder = false;
    _BrowserStore.includeLongFolders = false;
    _BrowserStore.failNativePath = false;
    _BrowserStore.failReads = false;
    _BrowserStore.nativePathCalls.clear();
    _BrowserStore.resolvedPaths.clear();
    _BrowserStore.readLimits.clear();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (_) => _BrowserStore();
  });

  tearDown(() {
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
  });

  Future<void> pumpBrowser(
    WidgetTester tester, {
    bool isVisible = true,
    List<int>? legacyTabOrder,
    String? initialFolder,
    String? initialSelection,
    AudioPlayerAdapter Function()? miniAudioPlayerFactory,
    bool dark = false,
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: dark ? ThemeData.dark() : null,
          locale: locale,
          home: UnifiedFilesBrowserPage(
            isVisible: isVisible,
            legacyTabOrder: legacyTabOrder,
            initialFolder: initialFolder,
            initialSelection: initialSelection,
            testMiniAudioPlayerFactory: miniAudioPlayerFactory,
          ),
        ),
      ),
    );
    if (_BrowserStore.scanGate == null) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> openNewFolderDialog(WidgetTester tester) async {
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create folder'));
    await tester.pumpAndSettle();
  }

  testWidgets('preview supersedes a delayed open', (tester) async {
    _BrowserStore.delayRead = true;
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Open').last);
    await tester.pump();
    expect(_BrowserStore.readLimits, contains(2 * 1024 * 1024));
    await tester.tap(find.text('root.png'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Files store text content'), findsNothing);
    expect(
      find.byKey(const Key('unified-compact-preview-panel')),
      findsOneWidget,
    );
  });

  testWidgets('opening an ordinary file rejects a stale displayed version', (
    tester,
  ) async {
    await pumpBrowser(tester);
    _BrowserStore.versionOverrides['root.txt'] = 'replacement-version';

    await tester.tap(find.text('root.txt'));
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();

    expect(_BrowserStore.nativePathCalls, isNot(contains('root.txt')));
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      find.text(AppLocalizations.of(tester.element(
        find.byType(UnifiedFilesBrowserPage),
      ))!
          .taskFlowUiSelectedFilesUnavailable(1)),
      findsOneWidget,
    );
  });

  testWidgets('audio filter exposes the selected file playback action',
      (tester) async {
    _BrowserStore.includeAudioCompanion = true;
    await pumpBrowser(tester);

    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(find.text('voice.wav'), findsOneWidget);
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);

    await tester.tap(find.text('voice.wav'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play selection'), findsOneWidget);
  });

  testWidgets(
    'keyboard select all exposes actions and Escape clears selection',
    (tester) async {
      await pumpBrowser(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Copy'), findsOneWidget);
      expect(find.byTooltip('Move'), findsOneWidget);
      expect(find.byTooltip('Delete'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Copy'), findsNothing);
    },
  );

  testWidgets('deselecting the last item leaves no actionable selection', (
    tester,
  ) async {
    await pumpBrowser(tester, initialSelection: 'root.txt');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('root.txt'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete'), findsNothing);
    expect(find.text('root.txt'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('unified-compact-preview-panel')),
      findsOneWidget,
    );
  });

  testWidgets('touch selection can accumulate items after long press', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.longPress(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Copy').last, findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('root.png'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete'), findsOneWidget);
    expect(
      tester
          .widget<ListTile>(
            find
                .ancestor(
                  of: find.text('root.png'),
                  matching: find.byType(ListTile),
                )
                .first,
          )
          .selected,
      isTrue,
    );
  });

  testWidgets('selection copy and move open the top destination panel', (
    tester,
  ) async {
    final base = await tester.runAsync(
      () => Directory.systemTemp.createTemp('stroom-unified-page-transfer-'),
    );
    expect(base, isNotNull);
    addTearDown(() async => base?.delete(recursive: true));
    final rootPath = '${base!.path}/files';
    await tester.runAsync(() async {
      final root = Directory(rootPath);
      await root.create(recursive: true);
      await File('${root.path}/copy-me.txt').writeAsString('copy payload');
      await File('${root.path}/move-me.txt').writeAsString('move payload');
    });
    final store = _TransferBrowserStore(base.path);
    DirectoryMode.open = (_) => store;

    Future<void> settlePage() async {
      await tester.pump();
      for (var index = 0; index < 3000; index++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(LinearProgressIndicator).evaluate().isEmpty) {
          await tester.pumpAndSettle();
          return;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
      }
      fail('Unified page transfer did not settle');
    }

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await settlePage();

    await tester.longPress(find.text('copy-me.txt'));
    await settlePage();
    await tester.tap(find.byTooltip('Copy').last);
    await settlePage();
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      tester.widget<Dialog>(find.byType(Dialog)).alignment,
      Alignment.topCenter,
    );
    expect(find.byIcon(Icons.create_new_folder_outlined), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await settlePage();

    await tester.longPress(find.text('move-me.txt'));
    await settlePage();
    await tester.tap(find.byTooltip('Move').last);
    await settlePage();
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      tester.widget<Dialog>(find.byType(Dialog)).alignment,
      Alignment.topCenter,
    );
    expect(find.byIcon(Icons.create_new_folder_outlined), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await settlePage();
  });

  testWidgets('compact item menu uses shared outlined popup surface', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.longPress(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Copy').last, findsOneWidget);
    final popup = find.ancestor(
      of: find.text('Copy').last,
      matching: find.byType(Material),
    );
    final material = tester.widget<Material>(popup.first);
    expect(material.shape, isA<RoundedRectangleBorder>());
    final side = (material.shape! as RoundedRectangleBorder).side;
    expect(side.width, .5);
    expect(
      side.color,
      Theme.of(tester.element(find.text('Copy').last))
          .colorScheme
          .outlineVariant
          .withValues(alpha: .35),
    );
  });

  testWidgets('filter supersedes a delayed deep link', (tester) async {
    _BrowserStore.scanGate = Completer<void>();
    await pumpBrowser(tester, initialSelection: 'root.txt');
    await tester.tap(find.text('Images'));
    await tester.pump();
    _BrowserStore.scanGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('root.png'), findsOneWidget);
    expect(find.text('root.txt'), findsNothing);
  });

  testWidgets('filter change clears selections that are no longer visible', (
    tester,
  ) async {
    await pumpBrowser(tester, initialSelection: 'root.txt');
    expect(find.byTooltip('Copy'), findsOneWidget);
    await tester.tap(find.text('Images').last);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Copy'), findsNothing);
  });

  test('system opener can propagate platform failures', () async {
    await expectLater(
      openWithOsDefault(
        'files/not-supported.bin',
        launch: (_) async => throw StateError('no handler'),
        rethrowOnFailure: true,
      ),
      throwsStateError,
    );
  });

  testWidgets('deep directory tree exposes siblings and opens a deep path', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final deep = List.generate(
      30,
      (i) => 'Level ${(i + 1).toString().padLeft(2, '0')}',
    ).join('/');
    await pumpBrowser(tester, initialFolder: deep);
    for (var depth = 1; depth <= 30; depth++) {
      final path = List.generate(
        depth,
        (i) => 'Level ${(i + 1).toString().padLeft(2, '0')}',
      ).join('/');
      expect(find.byKey(Key('unified-folder-tree:$path')), findsOneWidget);
    }
    expect(
      find.byKey(const Key('unified-folder-tree:Level 01/Level 02/Sibling')),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Level 01/Level 02/Sibling',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(Key('unified-folder-tree:$deep')));
    await tester.pump();
    expect(find.text('Level 01/Level 02/needle.md · 128 B'), findsNothing);
  });

  testWidgets(
    'root disclosure actually collapses and expands top-level folders',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpBrowser(tester);
      final topLevel = find.byKey(const Key('unified-folder-tree:Level 01'));
      expect(topLevel, findsOneWidget);
      await tester.tap(find.byTooltip('Collapse folder').first);
      await tester.pumpAndSettle();
      expect(topLevel, findsNothing);
      await tester.tap(find.byTooltip('Expand folder').first);
      await tester.pumpAndSettle();
      expect(topLevel, findsOneWidget);
    },
  );

  testWidgets('expanding tree root reveals a deep current folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final deep = List.generate(
      20,
      (i) => 'Level ${(i + 1).toString().padLeft(2, '0')}',
    ).join('/');
    await pumpBrowser(tester, initialFolder: deep);
    final rootRow = find.byKey(const Key('unified-folder-tree:'));
    await tester.ensureVisible(rootRow);
    final rootToggle = find.descendant(
      of: rootRow,
      matching: find.byTooltip('Collapse folder'),
    );
    await tester.tap(rootToggle);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('unified-folder-tree:$deep')), findsNothing);
    await tester.tap(
      find.descendant(of: rootRow, matching: find.byTooltip('Expand folder')),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(Key('unified-folder-tree:$deep'));
    expect(row, findsOneWidget);
    final rect = tester.getRect(row);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(900));
  });

  testWidgets('create and search field labels use constrained text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    final searchField = tester.widget<TextField>(find.byType(TextField).first);
    expect(searchField.decoration?.label, isA<ConstrainedText>());
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await openNewFolderDialog(tester);
    final createField = tester.widget<TextField>(find.byType(TextField).last);
    expect(createField.decoration?.label, isA<ConstrainedText>());
  });

  testWidgets('late creation preserves a newer preview', (tester) async {
    _BrowserStore.delayCreation = true;
    await pumpBrowser(tester);
    await openNewFolderDialog(tester);
    await tester.enterText(find.byType(TextField), 'proposed');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(_BrowserStore.created, ['proposed']);
    expect(find.text('sample preview content'), findsOneWidget);
  });

  for (final saved in [true, false]) {
    testWidgets('legacy tab and grid migration with saved settings: $saved', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'video_view_mode': true,
        'text_view_mode': false,
        if (saved) 'unifiedFiles.grid': false,
        if (saved)
          'unifiedFiles.filterOrder': <String>[
            'all',
            'images',
            'videos',
            'text',
            'audio',
            'other',
          ],
      });
      await pumpBrowser(tester, legacyTabOrder: const [3, 2, 0, 1]);
      expect(
        tester.getTopLeft(find.text('Videos')).dx <
            tester.getTopLeft(find.text('Images')).dx,
        !saved,
      );
      expect(find.byType(GridView), saved ? findsNothing : findsOneWidget);
    });
  }

  testWidgets('user filter change wins over delayed preference restoration', (
    tester,
  ) async {
    final previousStore = SharedPreferencesStorePlatform.instance;
    final gate = Completer<void>();
    SharedPreferencesStorePlatform.instance = _GatedPreferencesStore({
      'flutter.unifiedFiles.filter': 4,
    }, gate);
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      SharedPreferencesStorePlatform.instance = previousStore;
    });

    await pumpBrowser(tester);
    await tester.tap(find.text('Images').last);
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('root.png'), findsOneWidget);
    expect(find.text('root.txt'), findsNothing);
  });

  testWidgets('returning a filter to its initial value wins over restore', (
    tester,
  ) async {
    final previousStore = SharedPreferencesStorePlatform.instance;
    final gate = Completer<void>();
    SharedPreferencesStorePlatform.instance = _GatedPreferencesStore({
      'flutter.unifiedFiles.filter': 4,
    }, gate);
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      SharedPreferencesStorePlatform.instance = previousStore;
    });

    await pumpBrowser(tester);
    await tester.tap(find.text('Images').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('All').last);
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('root.png'), findsOneWidget);
    expect(find.text('root.txt'), findsOneWidget);
  });

  testWidgets('deep link wins over delayed incompatible saved filter', (
    tester,
  ) async {
    final previousStore = SharedPreferencesStorePlatform.instance;
    final gate = Completer<void>();
    SharedPreferencesStorePlatform.instance = _GatedPreferencesStore({
      'flutter.unifiedFiles.filter': 1,
    }, gate);
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      SharedPreferencesStorePlatform.instance = previousStore;
    });

    await pumpBrowser(tester, initialSelection: 'root.txt');
    gate.complete();
    await tester.pumpAndSettle();

    final tile = find.ancestor(
      of: find.text('root.txt'),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(tile).selected, isTrue);
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
  });

  testWidgets('saved folder survives scan correcting a stale shared folder', (
    tester,
  ) async {
    final previousStore = SharedPreferencesStorePlatform.instance;
    final gate = Completer<void>();
    SharedPreferencesStorePlatform.instance = _GatedPreferencesStore({
      'flutter.unifiedFiles.folder': 'Level 01/Level 02',
    }, gate);
    final container = ProviderContainer();
    container.read(filesPageCurrentFolderProvider.notifier).state =
        'Missing/Current';
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
      SharedPreferencesStorePlatform.instance = previousStore;
      container.dispose();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(container.read(filesPageCurrentFolderProvider), '');
    gate.complete();
    await tester.pumpAndSettle();

    expect(container.read(filesPageCurrentFolderProvider), 'Level 01/Level 02');
  });

  testWidgets('late folder creation preserves newer navigation', (
    tester,
  ) async {
    _BrowserStore.delayCreation = true;
    await pumpBrowser(tester);
    await openNewFolderDialog(tester);
    await tester.enterText(find.byType(TextField), 'proposed');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unified-folder-row:Archive')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(_BrowserStore.created, ['proposed']);
    expect(
      find.byKey(const Key('unified-folder-row:Archive/Child')),
      findsOneWidget,
    );
  });

  testWidgets('name sort reverses folders and compares search basenames', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'unifiedFiles.descending': true});
    await pumpBrowser(tester);
    final archive = find.byKey(const Key('unified-folder-row:Archive'));
    final level = find.byKey(const Key('unified-folder-row:Level 01'));
    expect(
      tester.getTopLeft(level).dy,
      lessThan(tester.getTopLeft(archive).dy),
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '.txt');
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('sibling.txt')).dy,
      lessThan(tester.getTopLeft(find.text('root.txt')).dy),
    );
  });

  for (final grid in [false, true]) {
    testWidgets('folder rows show direct contents in grid=$grid', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'unifiedFiles.grid': grid});
      await pumpBrowser(tester);

      expect(find.text('1 file, 1 subfolder'), findsOneWidget);
      expect(find.text('Empty folder'), findsOneWidget);
      await tester.tap(
        find.byKey(
          Key(
            '${grid ? 'unified-grid-folder' : 'unified-folder-row'}:Level 01',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('27 files, 2 subfolders'), findsOneWidget);
    });
  }

  testWidgets('category changes reset a long listing to its start', (
    tester,
  ) async {
    _BrowserStore.includeBulkImages = true;
    addTearDown(() => _BrowserStore.includeBulkImages = false);
    await pumpBrowser(tester);
    final content = find.byType(ListView).last;
    await tester.drag(content, const Offset(0, -5000));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: content, matching: find.byType(Scrollable)),
    );
    expect(scrollable.position.pixels, greaterThan(0));

    await tester.tap(find.text('Images').last);
    await tester.pumpAndSettle();

    expect(scrollable.position.pixels, 0);

    await tester.drag(content, const Offset(0, -5000));
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, greaterThan(0));
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bulk-image');
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(scrollable.position.pixels, 0);
  });

  testWidgets('text filter hides audio companions but All retains them', (
    tester,
  ) async {
    _BrowserStore.includeAudioCompanion = true;
    addTearDown(() => _BrowserStore.includeAudioCompanion = false);
    await pumpBrowser(tester);
    expect(find.text('voice.wav.txt'), findsOneWidget);

    await tester.tap(find.text('Text').last);
    await tester.pumpAndSettle();

    expect(find.text('voice.wav.txt'), findsNothing);
    expect(find.text('root.txt'), findsOneWidget);
  });

  testWidgets('audio preview exposes compact playback alongside full Open', (
    tester,
  ) async {
    _BrowserStore.includeAudioCompanion = true;
    addTearDown(() => _BrowserStore.includeAudioCompanion = false);
    await pumpBrowser(tester);
    await tester.tap(find.text('voice.wav'));
    await tester.pumpAndSettle();

    final strings = AppLocalizations.of(
      tester.element(find.byKey(const Key('unified-compact-preview-panel'))),
    )!;
    expect(find.byTooltip(strings.audioPlayerPlaySelection), findsOneWidget);
    expect(find.text(strings.fileManagerOpen), findsOneWidget);
  });

  testWidgets('audio mini-player can pause and close its playback session', (
    tester,
  ) async {
    _BrowserStore.includeAudioCompanion = true;
    addTearDown(() => _BrowserStore.includeAudioCompanion = false);
    final player = _TestMiniAudioPlayer();
    var currentPlayer = player;
    await pumpBrowser(tester, miniAudioPlayerFactory: () => currentPlayer);
    await tester.tap(find.text('voice.wav'));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(
      tester.element(find.byKey(const Key('unified-compact-preview-panel'))),
    )!;
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('unified-compact-preview-panel')),
        matching: find.byTooltip(strings.audioPlayerPlaySelection),
      ),
    );
    await tester.pumpAndSettle();
    expect(player.isPlaying, isTrue);
    expect(find.textContaining('00:00 / 01:00'), findsOneWidget);

    final miniBar = find.byKey(const Key('unified-mini-audio-bar'));
    final pause = find.descendant(
      of: miniBar,
      matching: find.byTooltip(strings.audioPlayerPauseSelection),
    );
    tester
        .widget<IconButton>(
          find.ancestor(of: pause, matching: find.byType(IconButton)).first,
        )
        .onPressed!();
    await tester.pumpAndSettle();
    expect(player.isPlaying, isFalse);
    final closeTooltip = MaterialLocalizations.of(
      tester.element(find.byType(UnifiedFilesBrowserPage)),
    ).closeButtonTooltip;
    final close = find.descendant(
      of: miniBar,
      matching: find.byTooltip(closeTooltip),
    );
    tester
        .widget<IconButton>(
          find.ancestor(of: close, matching: find.byType(IconButton)).first,
        )
        .onPressed!();
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    expect(player.disposed, isTrue);

    final hiddenPlayer = _TestMiniAudioPlayer();
    currentPlayer = hiddenPlayer;
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('unified-compact-preview-panel')),
        matching: find.byTooltip(strings.audioPlayerPlaySelection),
      ),
    );
    await tester.pumpAndSettle();
    expect(hiddenPlayer.isPlaying, isTrue);
    await pumpBrowser(
      tester,
      isVisible: false,
      miniAudioPlayerFactory: () => hiddenPlayer,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    expect(hiddenPlayer.disposed, isTrue);
  });

  testWidgets('mini close while verifying does not lose file refresh',
      (tester) async {
    _BrowserStore.includeAudioCompanion = true;
    addTearDown(() => _BrowserStore.includeAudioCompanion = false);
    await pumpBrowser(tester,
        miniAudioPlayerFactory: () => _TestMiniAudioPlayer());
    await tester.tap(find.text('voice.wav'));
    await tester.pumpAndSettle();
    final panel = find.byKey(const Key('unified-compact-preview-panel'));
    final strings = AppLocalizations.of(tester.element(panel))!;
    await tester.tap(find.descendant(
        of: panel, matching: find.byTooltip(strings.audioPlayerPlaySelection)));
    await tester.pumpAndSettle();
    _BrowserStore.versionGate = Completer<void>();
    _BrowserStore.replaceText = true;
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();
    final bar = find.byKey(const Key('unified-mini-audio-bar'));
    tester
        .widgetList<IconButton>(
            find.descendant(of: bar, matching: find.byType(IconButton)))
        .last
        .onPressed!();
    await tester.pumpAndSettle();
    _BrowserStore.versionGate!.complete();
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const Key('unified-folder-row:root.txt')), findsOneWidget);
  });

  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (1440.0, 1.0)]) {
    testWidgets(
        'grid search selection keeps locate visible at $width scale $scale',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'unifiedFiles.grid': true});
      await pumpBrowser(tester, dark: width > 600);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Child');
      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      final folder = find.byKey(const Key('unified-grid-folder:Archive/Child'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(folder);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final check = find.descendant(
          of: folder, matching: find.byIcon(Icons.check_circle));
      final locate =
          find.descendant(of: folder, matching: find.byTooltip('Locate item'));
      expect(tester.getRect(check).overlaps(tester.getRect(locate)), isFalse);
      await tester.tap(locate);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Locate item'), findsNothing);
    });
  }

  testWidgets('overlapping mini-player starts keep only the latest request', (
    tester,
  ) async {
    _BrowserStore.includeAudioCompanion = true;
    _BrowserStore.versionGate = Completer<void>();
    addTearDown(() {
      _BrowserStore.includeAudioCompanion = false;
      _BrowserStore.versionGate = null;
    });
    final players = <_TestMiniAudioPlayer>[];
    await pumpBrowser(
      tester,
      miniAudioPlayerFactory: () {
        final player = _TestMiniAudioPlayer();
        players.add(player);
        return player;
      },
    );
    await tester.tap(find.text('voice.wav'));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(
      tester.element(find.byKey(const Key('unified-compact-preview-panel'))),
    )!;
    final play = find.descendant(
      of: find.byKey(const Key('unified-compact-preview-panel')),
      matching: find.byTooltip(strings.audioPlayerPlaySelection),
    );
    await tester.tap(play);
    await tester.tap(play);
    _BrowserStore.versionGate!.complete();
    await tester.pumpAndSettle();
    expect(players, hasLength(1));
    expect(players.single.isPlaying, isTrue);
  });

  testWidgets('mini-player reports a version lookup failure without a player', (
    tester,
  ) async {
    _BrowserStore.includeAudioCompanion = true;
    _BrowserStore.versionFailure = StateError('version unavailable');
    addTearDown(() {
      _BrowserStore.includeAudioCompanion = false;
      _BrowserStore.versionFailure = null;
    });
    final players = <_TestMiniAudioPlayer>[];
    await pumpBrowser(
      tester,
      miniAudioPlayerFactory: () {
        final player = _TestMiniAudioPlayer();
        players.add(player);
        return player;
      },
    );
    await tester.tap(find.text('voice.wav'));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(
      tester.element(find.byKey(const Key('unified-compact-preview-panel'))),
    )!;
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('unified-compact-preview-panel')),
        matching: find.byTooltip(strings.audioPlayerPlaySelection),
      ),
    );
    await tester.pumpAndSettle();
    expect(players, isEmpty);
    expect(find.textContaining('version unavailable'), findsOneWidget);
  });

  for (final locale in const [Locale('fr'), Locale('pt')]) {
    testWidgets('folder summary pluralizes zero subfolders in $locale', (
      tester,
    ) async {
      _BrowserStore.includeFilesOnlyFolder = true;
      await pumpBrowser(tester, initialFolder: 'FilesOnly', locale: locale);

      expect(
        find.text(
          locale.languageCode == 'fr'
              ? '1 fichier, 0 sous-dossiers'
              : '1 arquivo, 0 subpastas',
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('side inset reduces the usable browser width', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 44);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await pumpBrowser(tester);
    expect(find.byTooltip('Folders'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(TabBar)).dx, greaterThanOrEqualTo(44));
  });

  testWidgets('deleted destination cannot redirect folder creation', (
    tester,
  ) async {
    await pumpBrowser(tester, initialFolder: 'Archive');
    await openNewFolderDialog(tester);
    await tester.enterText(find.byType(TextField), 'proposed');
    _BrowserStore.returnEmpty = true;
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(_BrowserStore.created, isEmpty);
    expect(find.textContaining('Could not create folder'), findsOneWidget);
  });

  testWidgets('filter excludes the previous preview and open action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialSelection: 'root.txt');
    expect(find.text('sample preview content'), findsOneWidget);
    await tester.tap(find.text('Images'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsNothing);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('search dialog stays usable with keyboard in short landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(body: UnifiedFilesBrowserPage(onClose: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.text('Search').last, findsOneWidget);
  });

  testWidgets('canceling search discards the unsubmitted draft', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'cancelled draft');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      isEmpty,
    );
    expect(find.text('root.txt'), findsOneWidget);
  });

  testWidgets('create-folder dialog stays usable with keyboard in landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create folder'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Create'), findsOneWidget);
  });

  testWidgets('filter reorder dialog fits a short landscape window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.longPress(find.text('Images'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ReorderableListView), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('tree rows and guide parents stay in depth-first order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialFolder: 'Archive/Child');
    final archive = tester.getTopLeft(
      find.byKey(const Key('unified-folder-tree:Archive')),
    );
    final child = tester.getTopLeft(
      find.byKey(const Key('unified-folder-tree:Archive/Child')),
    );
    final nextRoot = tester.getTopLeft(
      find.byKey(const Key('unified-folder-tree:Level 01')),
    );
    expect(archive.dy, lessThan(child.dy));
    final archiveSibling = tester.getTopLeft(
      find.byKey(const Key('unified-folder-tree:Archive-child')),
    );
    expect(child.dy, lessThan(archiveSibling.dy));
    expect(archiveSibling.dy, lessThan(nextRoot.dy));
  });

  testWidgets('tree reveal keeps a selected row visible above later siblings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02');
    final viewport = tester.getRect(
      find.byKey(const Key('unified-tree-scroll')),
    );
    final selected = tester.getRect(
      find.byKey(const Key('unified-folder-tree:Level 01/Level 02')),
    );
    expect(selected.top, greaterThanOrEqualTo(viewport.top));
    expect(selected.bottom, lessThanOrEqualTo(viewport.bottom));
  });

  testWidgets('system Back closes drawer before leaving a folder', (
    tester,
  ) async {
    await pumpBrowser(tester, initialFolder: 'Archive');
    await tester.tap(find.byTooltip('Folders'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await tester.state<NavigatorState>(find.byType(Navigator)).maybePop();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(
      find.byKey(const Key('unified-folder-row:Archive/Child')),
      findsOneWidget,
    );
  });

  testWidgets('file to folder replacement clears selection', (tester) async {
    await pumpBrowser(tester, initialSelection: 'root.txt');
    _BrowserStore.replaceText = true;
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();
    final folder = find.byKey(const Key('unified-folder-row:root.txt'));
    expect(tester.widget<ListTile>(folder).selected, isFalse);
  });

  testWidgets('narrow layout uses folder drawer and category filters', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);

    expect(find.byTooltip('Folders'), findsOneWidget);
    await tester.tap(find.byTooltip('Folders'));
    await tester.pumpAndSettle();
    expect(find.text('Level 01').first, findsOneWidget);
    final levelOneRow = find.byKey(const Key('unified-folder-tree:Level 01'));
    await tester.ensureVisible(levelOneRow);
    await tester.pumpAndSettle();
    await tester.tap(levelOneRow);
    await tester.pumpAndSettle();
    expect(find.text('Level 02'), findsOneWidget);
    expect(
      find.byKey(const Key('unified-compact-preview-panel')),
      findsNothing,
    );
    await tester.tap(find.text('Root'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Images'));
    await tester.pumpAndSettle();
    expect(find.text('root.png'), findsOneWidget);
    expect(find.text('root.txt'), findsNothing);
  });

  testWidgets('resizing an open drawer never pops the browser route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const Scaffold(body: Text('start')),
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push<void>(
        MaterialPageRoute(builder: (_) => const UnifiedFilesBrowserPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Folders'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unified-folder-tree:Archive')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('unified-folder-row:Archive/Child')),
      findsOneWidget,
    );
    await navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unified-folder-row:Archive')), findsOneWidget);
  });

  testWidgets('resizing from drawer width restores the tree preference', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    await pumpBrowser(tester);
    tester.view.physicalSize = const Size(1200, 800);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unified-tree-scroll')), findsOneWidget);
  });

  testWidgets('RTL divider drag adjusts tree width toward the pointer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final treePanel = find
        .ancestor(
          of: find.byKey(const Key('unified-tree-scroll')),
          matching: find.byType(Scrollbar),
        )
        .first;
    final before = tester.getSize(treePanel).width;
    final divider = find.byWidgetPredicate(
      (widget) =>
          widget is GestureDetector && widget.onHorizontalDragUpdate != null,
    );
    await tester.drag(divider, const Offset(-24, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(treePanel).width, greaterThan(before));
  });

  testWidgets('invalid folder name stays editable and cannot create a path', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await openNewFolderDialog(tester);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Folder name cannot be empty'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Archive/Child');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Archive/Child'), findsOneWidget);
    expect(_BrowserStore.created, isEmpty);
    await tester.enterText(find.byType(TextField), 'Corrected');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(_BrowserStore.created, ['Corrected']);
  });

  testWidgets('toolbar allows reordering without a drag gesture', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('unified-toolbar-menu')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reorder Tabs'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move down').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Images')).dx,
      lessThan(tester.getTopLeft(find.text('All')).dx),
    );
    expect(
      (await SharedPreferences.getInstance())
          .getStringList('unifiedFiles.filterOrder')
          ?.first,
      'images',
    );
  });

  testWidgets('narrowing the tree reveals the current deep label', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'unifiedFiles.treeWidth': 280.0});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final deep = List.generate(
      30,
      (i) => 'Level ${(i + 1).toString().padLeft(2, '0')}',
    ).join('/');
    await pumpBrowser(tester, initialFolder: deep);
    final divider = find.byWidgetPredicate(
      (widget) =>
          widget is GestureDetector && widget.onHorizontalDragUpdate != null,
    );
    final prefs = await SharedPreferences.getInstance();
    final drag = await tester.startGesture(tester.getCenter(divider));
    await drag.moveBy(const Offset(-30, 0));
    await drag.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(prefs.getDouble('unifiedFiles.treeWidth'), 280);
    await drag.up();
    await tester.pump();
    expect(prefs.getDouble('unifiedFiles.treeWidth'), 200);
    await tester.pumpAndSettle();
    final row = find.byKey(Key('unified-folder-tree:$deep'));
    final label = find.descendant(of: row, matching: find.text('Level 30'));
    final viewport = tester.getRect(
      find.byKey(const Key('unified-tree-horizontal-scroll')),
    );
    expect(tester.getTopLeft(label).dx, lessThan(viewport.right - 20));
  });

  testWidgets('medium panels can both close and stay closed after reopening', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    Future<void> toggle(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byKey(const Key('unified-toolbar-menu')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    final tree = find.byKey(const Key('unified-tree-scroll'));
    final preview = find.byKey(const Key('unified-preview-panel'));
    await toggle('Folders');
    expect(tree, findsNothing);
    expect(preview, findsNothing);
    await toggle('Preview');
    expect(preview, findsOneWidget);
    await toggle('Preview');
    expect(preview, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBrowser(tester);
    expect(tree, findsNothing);
    expect(preview, findsNothing);
  });

  testWidgets('medium width switches between tree and preview', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    expect(find.byKey(const Key('unified-tree-scroll')), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('unified-toolbar-menu')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unified-tree-scroll')), findsNothing);
    expect(find.text('Preview'), findsOneWidget);
  });

  testWidgets('reopening medium-width tree reveals the current deep folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final deep = List.generate(
      30,
      (i) => 'Level ${(i + 1).toString().padLeft(2, '0')}',
    ).join('/');
    await pumpBrowser(tester, initialFolder: deep);
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('unified-toolbar-menu')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('unified-toolbar-menu')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Folders').last);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(
      find.byKey(const Key('unified-tree-scroll')),
    );
    final selected = tester.getRect(
      find.byKey(Key('unified-folder-tree:$deep')),
    );
    expect(selected.top, greaterThanOrEqualTo(viewport.top));
    expect(selected.bottom, lessThanOrEqualTo(viewport.bottom));
  });

  testWidgets('automatic wide preview default is not persisted on navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool('unifiedFiles.preview'), isNull);
    await tester.tap(find.byKey(const Key('unified-folder-row:Archive')));
    await tester.pumpAndSettle();
    expect(preferences.getBool('unifiedFiles.preview'), isNull);
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('unified-preview-panel')), findsOneWidget);
  });

  testWidgets('current deep breadcrumb stays visible with ancestor menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final deep = List.generate(
      30,
      (i) => 'Level ${(i + 1).toString().padLeft(2, '0')}',
    ).join('/');
    await pumpBrowser(tester, initialFolder: deep);
    expect(find.text('Level 30'), findsWidgets);
    await tester.tap(find.byTooltip('Ancestor folders'));
    await tester.pumpAndSettle();
    expect(find.text('Level 01'), findsWidgets);
  });

  testWidgets('ancestor menu skips folders removed during refresh', (
    tester,
  ) async {
    final parts = List.generate(9, (i) => 'Level 0${i + 1}');
    await pumpBrowser(tester, initialFolder: parts.join('/'));
    await tester.tap(find.byTooltip('Ancestor folders'));
    await tester.pumpAndSettle();
    _BrowserStore.maxDepth = 4;
    // ignore: invalid_use_of_visible_for_testing_member
    final container = tester.container();
    container.read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();
    final parent = parts.take(4).join('/');
    expect(container.read(filesPageCurrentFolderProvider), parent);
    await tester.tap(find.text('Level 05'));
    await tester.pumpAndSettle();
    expect(container.read(filesPageCurrentFolderProvider), parent);
  });

  testWidgets('ancestor menu bounds long folder labels', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const segment =
        'A very long folder segment that should stay within the menu width';
    _BrowserStore.includeLongFolders = true;
    await pumpBrowser(
      tester,
      initialFolder: List.filled(12, segment).join('/'),
    );
    await tester.tap(find.byTooltip('Ancestor folders'));
    await tester.pump(const Duration(milliseconds: 500));
    final menuItem = find.byType(PopupMenuItem<String>).first;
    final menuLabel = find.descendant(
      of: menuItem,
      matching: find.byType(ConstrainedText),
    );
    expect(menuLabel, findsOneWidget);
    expect(tester.getSize(menuLabel).width, lessThanOrEqualTo(240));
    expect(tester.takeException(), isNull);
  });

  testWidgets('German deep breadcrumbs fit narrow mobile width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('de'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const UnifiedFilesBrowserPage(
            initialFolder: 'Level 01/Level 02/Level 03/Level 04',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.content_copy), findsOneWidget);
    expect(find.text('Level 04'), findsOneWidget);
  });

  testWidgets('new action uses the floating and compact toolbar forms', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    await pumpBrowser(tester);
    expect(find.byTooltip('New'), findsOneWidget);
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    expect(find.byTooltip('New'), findsOneWidget);
  });

  testWidgets('system back signal moves the unified page up one folder', (
    tester,
  ) async {
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02/Level 03');
    // ignore: invalid_use_of_visible_for_testing_member
    final container = tester.container();
    expect(
      container.read(filesPageCurrentFolderProvider),
      'Level 01/Level 02/Level 03',
    );
    final notifier = container.read(
      filesPageNavigateToParentSignalProvider.notifier,
    );
    notifier.state++;
    await tester.pumpAndSettle();
    expect(container.read(filesPageCurrentFolderProvider), 'Level 01/Level 02');
  });

  testWidgets(
    'startup Back uses the shared folder before first scan finishes',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(filesPageCurrentFolderProvider.notifier).state =
          'Level 01/Level 02/Level 03';
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const UnifiedFilesBrowserPage(),
          ),
        ),
      );
      container.read(filesPageNavigateToParentSignalProvider.notifier).state++;
      await tester.pump();
      expect(
        container.read(filesPageCurrentFolderProvider),
        'Level 01/Level 02',
      );
      await tester.pumpAndSettle();
      expect(
        container.read(filesPageCurrentFolderProvider),
        'Level 01/Level 02',
      );
    },
  );

  testWidgets('missing unified folder preference preserves shared location', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(filesPageCurrentFolderProvider.notifier).state =
        'Level 01/Level 02/Level 03';
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(filesPageCurrentFolderProvider),
      'Level 01/Level 02/Level 03',
    );
  });

  testWidgets('Files navigation reset returns unified browser to root', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02/Level 03');
    // ignore: invalid_use_of_visible_for_testing_member
    final container = tester.container();
    final notifier = container.read(
      fileTabFolderResetSignalProvider(0).notifier,
    );
    notifier.state++;
    await tester.pumpAndSettle();
    expect(container.read(filesPageCurrentFolderProvider), isEmpty);
    expect(find.byKey(const Key('unified-folder-tree:')), findsOneWidget);
  });

  testWidgets('restored folder stays in sync with system Back state', (
    tester,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'unifiedFiles.folder',
      'Level 01/Level 02/Level 03',
    );
    await pumpBrowser(tester);
    // ignore: invalid_use_of_visible_for_testing_member
    final container = tester.container();
    expect(
      container.read(filesPageCurrentFolderProvider),
      'Level 01/Level 02/Level 03',
    );
  });

  for (final grid in [false, true]) {
    testWidgets('locate a folder result in the ${grid ? "grid" : "list"}', (
      tester,
    ) async {
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({'unifiedFiles.grid': grid});
      await pumpBrowser(tester);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Child');
      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      final folder = find.byKey(
        Key(
          grid
              ? 'unified-grid-folder:Archive/Child'
              : 'unified-folder-row:Archive/Child',
        ),
      );
      await tester.tap(
        find.descendant(of: folder, matching: find.byTooltip('Locate item')),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Locate item'), findsNothing);
      expect(
        find.descendant(of: folder, matching: find.byIcon(Icons.check_circle)),
        findsOneWidget,
      );
      expect(find.text('Archive'), findsOneWidget);
    });
  }

  testWidgets('failed compact preview open exposes the error', (tester) async {
    await pumpBrowser(tester);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    _BrowserStore.failReads = true;
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.textContaining('Could not open file'), findsOneWidget);
  });

  testWidgets('search finds deep items and shows their full relative path', (
    tester,
  ) async {
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'needle');
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Level 01/Level 02/needle.md · 128 B'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Locate item'));
    await tester.pumpAndSettle();
    expect(find.text('Level 02').last, findsOneWidget);
    expect(find.byTooltip('Locate item'), findsNothing);
    expect(find.text('photo.png'), findsOneWidget);
  });

  testWidgets(
    'search matches folder names without including every descendant',
    (tester) async {
      await pumpBrowser(tester);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Archive');
      await tester.tap(find.text('Search').last);
      await tester.pumpAndSettle();
      expect(find.text('Child'), findsNothing);
      await tester.tap(find.byKey(const Key('unified-folder-row:Archive')));
      await tester.pumpAndSettle();
      expect(find.text('Child'), findsOneWidget);
    },
  );

  testWidgets('grid locate reveals the sorted result in its folder', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Sibling 24');
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.text('Level 01/Level 02/Sibling 24'), findsOneWidget);
    await tester.tap(find.byTooltip('Locate item'));
    await tester.pumpAndSettle();
    expect(find.text('Sibling 24').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Locate item'), findsNothing);
  });

  testWidgets('entering a folder from the list expands a collapsed root', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Collapse folder').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unified-folder-row:Archive')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('unified-folder-tree:Archive')),
      findsOneWidget,
    );
  });

  testWidgets('global search shows its scope and can be cleared in place', (
    tester,
  ) async {
    await pumpBrowser(tester, initialFolder: 'Archive');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'missing');
    await tester.tap(find.text('Search all files'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.text('No matching items'), findsOneWidget);
    expect(find.textContaining('missing'), findsOneWidget);
    expect(find.textContaining('Search all files'), findsOneWidget);
    await tester.tap(find.byKey(const Key('unified-clear-search')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('unified-folder-row:Archive/Child')),
      findsOneWidget,
    );
    expect(find.textContaining('missing'), findsNothing);
  });

  testWidgets('search no-match state differs from an empty folder', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'missing');
    await tester.tap(find.text('Search').last);
    await tester.pumpAndSettle();
    expect(find.text('No matching items'), findsOneWidget);
    expect(find.text('This folder is empty'), findsNothing);
  });

  testWidgets('empty folder keeps retry feedback when refresh fails', (
    tester,
  ) async {
    _BrowserStore.returnEmpty = true;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    expect(find.text('This folder is empty'), findsOneWidget);
    _BrowserStore.failScans = true;
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.textContaining('Refresh failed'), findsOneWidget);
    expect(find.text('Refresh list'), findsOneWidget);
  });

  testWidgets('list and grid load thumbnails only for visible entries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    _BrowserStore.includeBulkImages = true;
    await pumpBrowser(tester);
    expect(_BrowserStore.readLimits.length, lessThan(120));
    final listLoads = _BrowserStore.readLimits.length;
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    expect(_BrowserStore.readLimits.length, lessThan(120));
    expect(_BrowserStore.readLimits.length, greaterThanOrEqualTo(listLoads));
    expect(tester.takeException(), isNull);
  });

  testWidgets('grid preference survives leaving and re-entering browser', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    expect(
      (await SharedPreferences.getInstance()).getBool('unifiedFiles.grid'),
      true,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    expect(find.text('List view'), findsOneWidget);
  });

  testWidgets('grid stays within a narrow phone width', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(GridView), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('unified-grid-file:root.png')),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.byKey(const Key('unified-grid-file:root.png')), findsOneWidget);
  });

  testWidgets('grid file action follows the RTL trailing edge', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'unifiedFiles.grid': true});
    await pumpBrowser(tester, locale: const Locale('ar'));

    final card = find.byKey(const Key('unified-grid-file:root.png'));
    final cardSurface = find.ancestor(of: card, matching: find.byType(Card));
    final stack =
        find.descendant(of: cardSurface, matching: find.byType(Stack)).first;
    final icon = find.descendant(
      of: cardSurface,
      matching: find.byIcon(Icons.open_in_new),
    );
    final action = find.ancestor(of: icon, matching: find.byType(IconButton));

    expect(
      tester.getRect(action).left,
      closeTo(tester.getRect(stack).left, 0.1),
    );
  });

  testWidgets('medium grid selection is visible and accessible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unified-grid-file:root.png')));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'root.png' &&
            widget.properties.selected == true,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow last row actions stay above the floating New button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02');
    await tester.scrollUntilVisible(
      find.text('Sibling 24'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -1200));
    await tester.pumpAndSettle();
    final lastRow = find.ancestor(
      of: find.text('Sibling 24'),
      matching: find.byType(ListTile),
    );
    expect(tester.getRect(lastRow).bottom, lessThan(844 - 80));
  });

  testWidgets('sort direction label describes the selected sort field', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Modified date'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Descending'), findsOneWidget);
    final selected = tester
        .widgetList<CheckedPopupMenuItem<String>>(
          find.byType(CheckedPopupMenuItem<String>),
        )
        .where((item) => item.checked);
    expect(selected.single.value, 'modified');
    expect(find.text('Z to A'), findsNothing);
  });

  testWidgets('portrait files retain their ratio in list, preview and grid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    _BrowserStore.portrait = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(600, 1200);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      return data!.buffer.asUint8List();
    });
    await pumpBrowser(tester, initialSelection: 'root.png');
    Future<void> checkImages() async {
      final widgets = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(widgets, hasLength(2));
      await tester.runAsync(() async {
        for (final widget in widgets) {
          // Resolve independently of the frame-driven decode in the widget tree.
          await widget.image.evict();
          final stream = widget.image.resolve(ImageConfiguration.empty);
          final ready = Completer<ImageInfo>();
          final listener = ImageStreamListener(
            (info, _) => ready.complete(info),
          );
          stream.addListener(listener);
          final info = await ready.future.timeout(const Duration(seconds: 5));
          stream.removeListener(listener);
          final ratio = info.image.width / info.image.height;
          info.dispose();
          expect(ratio, closeTo(.5, .01));
        }
      });
    }

    await checkImages();
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const Key('unified-toolbar-menu')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    await checkImages();
  });

  testWidgets('image decode errors show the type icon fallback', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.text('root.png'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_BrowserStore.readLimits, contains(2 * 1024 * 1024));
    final decodedImages = tester.widgetList<Image>(find.byType(Image));
    expect(decodedImages, isNotEmpty);
    expect(decodedImages.every((image) => image.image is ResizeImage), isTrue);
  });

  testWidgets('deletion cancels a delayed open', (tester) async {
    _BrowserStore.delayRead = true;
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Open').last);
    await tester.pump();
    expect(_BrowserStore.readLimits, contains(2 * 1024 * 1024));
    _BrowserStore.returnEmpty = true;
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.text('This folder is empty'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Files store text content'), findsNothing);
  });

  testWidgets('inactive Files tab cancels an outstanding text open', (
    tester,
  ) async {
    _BrowserStore.delayRead = true;
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Open').last);
    await tester.pump();
    expect(_BrowserStore.readLimits, contains(2 * 1024 * 1024));
    await pumpBrowser(tester, isVisible: false);
    await pumpBrowser(tester);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Files store text content'), findsNothing);
  });

  testWidgets('deep link overrides a saved incompatible filter', (
    tester,
  ) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'unifiedFiles.filter': 1});
    await pumpBrowser(tester, initialFolder: '', initialSelection: 'root.txt');
    final tile = find.ancestor(
      of: find.text('root.txt'),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(tile).selected, isTrue);
    expect(
      find.descendant(of: tile, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
  });

  testWidgets('absolute stored locations recover to the root', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'unifiedFiles.folder': '/missing/absolute',
    });
    await pumpBrowser(tester);
    expect(find.text('root.txt'), findsOneWidget);
  });

  testWidgets('slow replacement preview clears previous content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
    _BrowserStore.slowPreview = true;
    // ignore: invalid_use_of_visible_for_testing_member
    tester.container().read(filesRefreshSignalProvider.notifier).state++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('sample preview content'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('new preview content'), findsOneWidget);
  });

  testWidgets('refresh after a deep link keeps the newer selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialSelection: 'root.png');
    expect(find.text('root.png'), findsNWidgets(3));
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
  });

  testWidgets('stale file open shows an error and refreshes the listing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.scrollUntilVisible(
      find.text('root.txt'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    _BrowserStore.failReads = true;
    final rootTextRow = find
        .ancestor(of: find.text('root.txt'), matching: find.byType(ListTile))
        .first;
    await tester.tap(
      find.descendant(of: rootTextRow, matching: find.byTooltip('Open')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open file'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filter reorder action uses the Done label', (tester) async {
    await pumpBrowser(tester);
    await tester.longPress(find.text('Images'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Create'), findsNothing);
  });

  testWidgets('wide preview shows bounded real text content', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.scrollUntilVisible(
      find.text('root.txt'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
  });

  testWidgets('changing folders clears an unrelated selected preview', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.scrollUntilVisible(
      find.text('root.txt'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
    await tester.tap(find.byKey(const Key('unified-folder-row:Archive')));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsNothing);
  });

  testWidgets('wide preview scrolls within short landscape windows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.scrollUntilVisible(
      find.text('root.txt'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('sample preview content'), findsOneWidget);
  });

  testWidgets('compact preview keeps Open above the bottom inset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 340);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    await pumpBrowser(tester, initialSelection: 'root.png');
    await tester.tap(find.text('root.png'));
    await tester.pumpAndSettle();
    final panel = find.byKey(const Key('unified-compact-preview-panel'));
    final open = find.descendant(of: panel, matching: find.text('Open'));
    await tester.drag(
      find.descendant(of: panel, matching: find.byType(Scrollable)).last,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .getBottomLeft(
            find
                .ancestor(of: open, matching: find.bySubtype<FilledButton>())
                .first,
          )
          .dy,
      lessThanOrEqualTo(340 - 34),
    );
  });

  testWidgets('compact file selection opens a bounded preview sheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('compact pending preview is cancelled when folder changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);

    await tester.tap(find.text('root.txt'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Archive'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBrowser(tester, initialFolder: '');
    await tester.tap(find.text('root.txt'));
    await pumpBrowser(tester, isVisible: false);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('compact pending preview does not cover an open toolbar menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);

    await tester.tap(find.text('root.txt'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.byKey(const Key('unified-toolbar-menu')));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<String>), findsWidgets);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(PopupMenuItem<String>), findsWidgets);
  });

  testWidgets('compact pending preview is cancelled by a covering route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);

    await tester.tap(find.text('root.txt'));
    await tester.pump(const Duration(milliseconds: 80));
    final pageContext = tester.element(find.byType(UnifiedFilesBrowserPage));
    unawaited(
      Navigator.of(pageContext).push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 1),
          reverseTransitionDuration: const Duration(milliseconds: 1),
          pageBuilder: (context, animation, secondaryAnimation) =>
              const Scaffold(body: Center(child: Text('Cover'))),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Cover'), findsOneWidget);

    Navigator.of(pageContext).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('selection-mode taps never open the compact preview', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    _BrowserStore.failNativePath = true;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('root.txt'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
    expect(_BrowserStore.nativePathCalls, isEmpty);
    expect(find.textContaining('file no longer available'), findsNothing);
  });

  testWidgets('compact file rows open on double tap', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    _BrowserStore.failNativePath = true;

    await tester.tap(find.text('root.txt'));
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();

    expect(_BrowserStore.nativePathCalls, contains('root.txt'));
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('wide file rows open on double tap and keyboard activation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);

    _BrowserStore.failNativePath = true;
    await tester.tap(find.text('root.txt'));
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(_BrowserStore.nativePathCalls, contains('root.txt'));
    expect(find.textContaining('file no longer available'), findsOneWidget);

    _BrowserStore.failNativePath = false;
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBrowser(tester);
    _BrowserStore.nativePathCalls.clear();
    _BrowserStore.failNativePath = true;
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_BrowserStore.nativePathCalls.where((path) => path == 'root.txt'),
        hasLength(1));
    expect(find.textContaining('file no longer available'), findsOneWidget);
  });

  testWidgets('open compact preview follows replacement and deletion', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('sample preview content'), findsOneWidget);
    _BrowserStore.slowPreview = true;
    // ignore: invalid_use_of_visible_for_testing_member
    final changes = tester.container().read(
          filesRefreshSignalProvider.notifier,
        );
    changes.state++;
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('new preview content'), findsOneWidget);
    _BrowserStore.returnEmpty = true;
    changes.state++;
    await tester.pumpAndSettle();
    expect(find.text('new preview content'), findsNothing);
    expect(find.text('Open'), findsNothing);
  });

  testWidgets('open compact preview respects the rotated viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle();
    final panel = tester.getSize(
      find.byKey(const Key('unified-compact-preview-panel')),
    );
    expect(panel.height, lessThanOrEqualTo(312));
    expect(panel.width, 640);
  });

  testWidgets('compact preview sheet uses viewport height in short landscape', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(700, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.scrollUntilVisible(
      find.text('root.txt'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('root.txt'));
    await tester.pumpAndSettle();
    final sheet = tester.getRect(
      find.byKey(const Key('unified-compact-preview-panel')),
    );
    expect(sheet.height, greaterThan(240));
    expect(sheet.width, lessThanOrEqualTo(640));
  });

  testWidgets('SVG preview falls back to the file icon safely', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02');
    expect(find.text('Level 02'), findsWidgets);
    expect(find.text('needle.md'), findsOneWidget);
    expect(find.text('photo.png'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('vector.svg'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('vector.svg'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('vector.svg'), findsNWidgets(2));
  });

  testWidgets('large video preview resolves through the files store', (
    tester,
  ) async {
    _BrowserStore.includeVideo = true;
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester, initialFolder: 'Level 01/Level 02');
    await tester.scrollUntilVisible(
      find.text('large.mp4'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(
      _BrowserStore.resolvedPaths,
      contains('Level 01/Level 02/large.mp4'),
    );
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'wide browser keeps tree, content and preview in aligned panels',
    (tester) async {
      await loadRound14QaFonts();
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const RepaintBoundary(
              key: Key('unified-capture'),
              child: UnifiedFilesBrowserPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UnifiedFilesBrowserPage), findsOneWidget);
      await expectLater(
        find.byKey(const Key('unified-capture')),
        matchesGoldenFile('goldens/unified_files_browser_wide.png'),
      );
    },
  );

  testWidgets('adaptive sizes and text scaling keep controls in bounds', (
    tester,
  ) async {
    for (final size in const [
      Size(320, 568),
      Size(390, 844),
      Size(844, 390),
      Size(840, 700),
      Size(768, 1024),
      Size(1024, 768),
      Size(1100, 700),
      Size(1399, 800),
      Size(1400, 900),
      Size(1440, 900),
      Size(1536, 920),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpBrowser(tester);
      expect(tester.takeException(), isNull, reason: '$size layout');
    }

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData.light(useMaterial3: true),
          darkTheme: ThemeData.dark(useMaterial3: true),
          themeMode: ThemeMode.dark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const UnifiedFilesBrowserPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'dark theme at 150% text');
  });

  testWidgets('navigation slots grow at very large text scales', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.5)),
            child: child!,
          ),
          home: const UnifiedFilesBrowserPage(
            initialFolder: 'Level 01/Level 02/Level 03',
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final rootRow = find.byKey(const Key('unified-folder-tree:'));
    expect(tester.getSize(rootRow).height, greaterThanOrEqualTo(50));
    expect(
      tester.getSize(find.byType(AppBar)).height,
      greaterThanOrEqualTo(56),
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField).first, 'needle');
    await tester.tap(find.text('Search all files'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Search').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getSize(find.byType(AppBar)).height, greaterThan(56));
    expect(tester.takeException(), isNull);
  });

  testWidgets('New menu remains visible and readable in a narrow viewport', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    await loadRound14QaFonts();
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('New'));
    await tester.pumpAndSettle();
    expect(find.text('Create folder'), findsOneWidget);
    expect(find.text('Import'), findsAtLeastNWidgets(4));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/unified_files_browser_new_menu_narrow.png'),
    );
  });

  testWidgets('folder item menu retains its core actions', (tester) async {
    await pumpBrowser(tester);
    await tester.longPress(find.text('Archive'));
    await tester.pumpAndSettle();

    expect(find.text('Open').last, findsOneWidget);
    expect(find.text('Export').last, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('item menu exposes Open and Export actions', (tester) async {
    await pumpBrowser(tester);
    await tester.longPress(find.text('root.txt'));
    await tester.pumpAndSettle();
    expect(find.text('Open').last, findsOneWidget);
    expect(find.text('Export').last, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('item menu aborts when a selected file becomes a folder', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.longPress(find.text('root.txt'));
    await tester.pumpAndSettle();

    _BrowserStore.replaceText = true;
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Unable to access 1 selected file'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('folder menu aborts when its root becomes a file',
      (tester) async {
    await pumpBrowser(tester);
    await tester.longPress(find.text('Archive').first);
    await tester.pumpAndSettle();

    _BrowserStore.replaceFolder = true;
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Unable to access 1 selected file'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
