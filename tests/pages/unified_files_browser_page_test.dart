import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
}

class _BrowserStore extends Fake implements DirectoryStore {
  static Completer<void>? scanGate;
  static bool delayRead = false;
  static bool delayCreation = false;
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
  static bool returnEmpty = false;
  static bool failScans = false;
  static bool includeVideo = false;
  static bool includeBulkImages = false;
  static bool includeAudioCompanion = false;
  static bool includeFilesOnlyFolder = false;
  static bool includeLongFolders = false;
  static bool failNativePath = false;
  static bool failReads = false;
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
        'Archive',
        'Archive-child',
        'Archive/Child',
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
  Future<T?> withWebFileUrl<T>(
    String path,
    Future<T?> Function(String) use,
  ) async {
    resolvedPaths.add(path);
    return null;
  }

  @override
  Future<String?> nativePath(String path) async {
    if (failNativePath) throw StateError('file no longer available');
    resolvedPaths.add(path);
    return path;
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
  }) async => DirectorySnapshotPage(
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
    _BrowserStore.created.clear();
    _BrowserStore.slowPreview = false;
    _BrowserStore.portrait = null;
    _BrowserStore.replaceText = false;
    _BrowserStore.returnEmpty = false;
    _BrowserStore.failScans = false;
    _BrowserStore.includeVideo = false;
    _BrowserStore.includeBulkImages = false;
    _BrowserStore.includeAudioCompanion = false;
    _BrowserStore.includeFilesOnlyFolder = false;
    _BrowserStore.includeLongFolders = false;
    _BrowserStore.failNativePath = false;
    _BrowserStore.failReads = false;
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
    Locale locale = const Locale('en'),
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: UnifiedFilesBrowserPage(
            isVisible: isVisible,
            legacyTabOrder: legacyTabOrder,
            initialFolder: initialFolder,
            initialSelection: initialSelection,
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

  testWidgets('page copy and move publish files through destination panel', (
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

    Future<void> waitForFile(String path, {required bool exists}) async {
      for (var index = 0; index < 3000; index++) {
        final current = await tester.runAsync(() => File(path).exists());
        if (current == exists) return;
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
      }
      fail('Expected $path to ${exists ? 'exist' : 'be removed'}');
    }

    Future<void> createDestination(String name) async {
      await tester.tap(find.byIcon(Icons.create_new_folder_outlined));
      await settlePage();
      await tester.enterText(find.byType(TextField), name);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await settlePage();
      expect(find.text(name), findsOneWidget);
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
    await tester.tap(find.text('Copy').last);
    await settlePage();
    await createDestination('Copy destination');
    await waitForFile('$rootPath/Copy destination/copy-me.txt', exists: false);
    await settlePage();
    await tester.tap(find.widgetWithText(FilledButton, 'Copy'));
    await waitForFile('$rootPath/Copy destination/copy-me.txt', exists: true);
    expect(
      await tester.runAsync(
        () => File('$rootPath/Copy destination/copy-me.txt').readAsString(),
      ),
      'copy payload',
    );
    expect(
      await tester.runAsync(() => File('$rootPath/copy-me.txt').exists()),
      isTrue,
    );

    await tester.longPress(find.text('move-me.txt'));
    await settlePage();
    await tester.tap(find.text('Move').last);
    await settlePage();
    await createDestination('Move destination');
    await waitForFile('$rootPath/Move destination/move-me.txt', exists: false);
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await waitForFile('$rootPath/move-me.txt', exists: false);
    expect(
      await tester.runAsync(
        () => File('$rootPath/Move destination/move-me.txt').readAsString(),
      ),
      'move payload',
    );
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
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final createField = tester.widget<TextField>(find.byType(TextField).last);
    expect(createField.decoration?.label, isA<ConstrainedText>());
  });

  testWidgets('late creation preserves a newer preview', (tester) async {
    _BrowserStore.delayCreation = true;
    await pumpBrowser(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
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
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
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
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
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
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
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
        matching: find.byType(PopupMenuButton<String>),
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
          matching: find.byType(PopupMenuButton<String>),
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
        matching: find.byType(PopupMenuButton<String>),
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
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(PopupMenuButton<String>),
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
    expect(find.byType(FloatingActionButton), findsOneWidget);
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
    await tester.tap(find.byType(PopupMenuButton<String>));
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
    await tester.tap(find.byType(PopupMenuButton<String>));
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
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thumbnail view'));
    await tester.pumpAndSettle();
    expect(
      (await SharedPreferences.getInstance()).getBool('unifiedFiles.grid'),
      true,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpBrowser(tester);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('List view'), findsOneWidget);
  });

  testWidgets('grid stays within a narrow phone width', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpBrowser(tester);
    await tester.tap(find.byType(PopupMenuButton<String>));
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
    final stack = find
        .descendant(of: cardSurface, matching: find.byType(Stack))
        .first;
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
    await tester.tap(find.byType(PopupMenuButton<String>));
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
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Modified date'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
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
        matching: find.byType(PopupMenuButton<String>),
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

  testWidgets('opening an image uses the in-app image viewer', (tester) async {
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Open').first);
    await tester.pumpAndSettle();
    expect(find.text('root.png'), findsNWidgets(2));
    expect(_BrowserStore.readLimits, contains(32 * 1024 * 1024));
    expect(tester.takeException(), isNull);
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

  testWidgets('opening unified text reads from the files store', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.tap(find.byTooltip('Open').last);
    await tester.pumpAndSettle();
    expect(find.text('Files store text content'), findsOneWidget);
    expect(_BrowserStore.readLimits, contains(2 * 1024 * 1024));
    expect(tester.takeException(), isNull);
  });

  for (final isImage in [true, false]) {
    testWidgets('closing ${isImage ? "image" : "text"} rechecks the folder', (
      tester,
    ) async {
      await pumpBrowser(tester);
      final open = find.byTooltip('Open');
      await tester.tap(isImage ? open.first : open.last);
      await tester.pumpAndSettle();
      _BrowserStore.returnEmpty = true;
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.text('This folder is empty'), findsOneWidget);
    });
  }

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
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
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

  testWidgets('F2 opens the shared rename dialog for a selected file', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('root.txt').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('fm_rename_file_dialog')), findsOneWidget);
    expect(
      find.byKey(const Key('fm_rename_file_format_dropdown')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('fm_rename_cancel_btn')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('fm_rename_file_dialog')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selection toolbar opens batch rename for one selected file', (
    tester,
  ) async {
    await pumpBrowser(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('root.txt').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Rename').last);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('batch_rename_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('batch_rename_cancel_btn')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'F2 commits a real file rename and follows selection and preview',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({'unifiedFiles.preview': true});
      final temp = await tester.runAsync(
        () => Directory.systemTemp.createTemp('browser_f2_rename'),
      );
      final nativeTemp = temp!;
      addTearDown(() => nativeTemp.delete(recursive: true));
      final store = DirectoryStore.native(
        'files',
        documentsPath: nativeTemp.path,
      );
      DirectoryMode.open = (_) => store;
      await tester.runAsync(() async {
        await store.write(
          'notes.txt',
          Uint8List.fromList(utf8.encode('preview follows renamed file')),
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const UnifiedFilesBrowserPage(),
          ),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.text('notes.txt').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('notes.txt'), findsWidgets);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(find.text('notes.txt').first);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      for (
        var i = 0;
        i < 100 &&
            find.byKey(const Key('fm_rename_file_dialog')).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.byKey(const Key('fm_rename_file_dialog')), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('fm_rename_file_input')),
        'renamed',
      );
      await tester.tap(find.byKey(const Key('fm_rename_file_format_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('md').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fm_rename_confirm_btn')));

      final renamedPath = '${nativeTemp.path}/files/renamed.md';
      var renamedExists = false;
      for (var i = 0; i < 100 && !renamedExists; i++) {
        renamedExists =
            await tester.runAsync(() => File(renamedPath).exists()) ?? false;
        if (!renamedExists) {
          await tester.pump(const Duration(milliseconds: 10));
        }
      }
      expect(renamedExists, isTrue);
      for (
        var i = 0;
        i < 100 && find.text('renamed.md').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(
        tester
            .widget<ListTile>(
              find.ancestor(
                of: find.text('renamed.md').first,
                matching: find.byType(ListTile),
              ),
            )
            .selected,
        isTrue,
      );
      for (
        var i = 0;
        i < 100 &&
            find
                .textContaining('preview follows renamed file')
                .evaluate()
                .isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(
        find.textContaining('preview follows renamed file'),
        findsOneWidget,
      );
      final renamedBytes = await tester.runAsync(
        () => store.read('renamed.md'),
      );
      expect(renamedBytes, utf8.encode('preview follows renamed file'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'batch rename can be undone and stale undo preserves external edits',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final temp = await tester.runAsync(
        () => Directory.systemTemp.createTemp('browser_batch_rename'),
      );
      final nativeTemp = temp!;
      addTearDown(() => nativeTemp.delete(recursive: true));
      final store = DirectoryStore.native(
        'files',
        documentsPath: nativeTemp.path,
      );
      DirectoryMode.open = (_) => store;
      await tester.runAsync(() async {
        await store.write('alpha.txt', Uint8List.fromList([1, 2, 3]));
        await store.write('beta.txt', Uint8List.fromList([4, 5, 6]));
      });
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en', 'US'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const UnifiedFilesBrowserPage(),
          ),
        ),
      );
      Future<void> waitForUi(bool Function() ready, String description) async {
        for (var i = 0; i < 200; i++) {
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        fail('Timed out waiting for $description');
      }

      Future<void> waitForFiles(List<String> names, String description) async {
        for (var i = 0; i < 200; i++) {
          final exists = await tester.runAsync(
            () async => Future.wait(
              names.map(
                (name) => File('${nativeTemp.path}/files/$name').exists(),
              ),
            ).then((results) => results.every((value) => value)),
          );
          if (exists == true) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        fail('Timed out waiting for $description');
      }

      await waitForUi(
        () => find.text('alpha.txt').evaluate().isNotEmpty,
        'the initial file listing',
      );
      expect(find.text('alpha.txt'), findsWidgets);

      Future<void> selectBatch() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.tap(find.text('alpha.txt').first);
        await tester.tap(find.text('beta.txt').first);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump(const Duration(milliseconds: 100));
        await tester.tap(find.byKey(const Key('unified-selection-rename')));
        await waitForUi(
          () => find
              .byKey(const Key('batch_rename_dialog'))
              .evaluate()
              .isNotEmpty,
          'the batch rename dialog',
        );
        expect(find.byKey(const Key('batch_rename_dialog')), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('batch_num_switch')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('batch_num_switch')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Switch>(find.byKey(const Key('batch_num_switch')))
              .value,
          isTrue,
        );
        final previewTab = find.byKey(const Key('batch_preview_tab'));
        if (previewTab.evaluate().isNotEmpty) {
          await tester.tap(previewTab);
          await tester.pumpAndSettle();
        }
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('batch_rename_apply_btn')),
              )
              .onPressed,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('batch_rename_apply_btn')));
        await tester.pump(const Duration(milliseconds: 300));
      }

      Future<void> waitForBatchNames() async {
        await waitForUi(
          () => find.byKey(const Key('batch_run_close')).evaluate().isNotEmpty,
          'batch rename completion',
        );
        await waitForFiles([
          '1_alpha.txt',
          '2_beta.txt',
        ], 'the numbered batch rename targets');
      }

      await selectBatch();
      await waitForBatchNames();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('batch_run_close')), findsOneWidget);
      tester
          .widget<FilledButton>(find.byKey(const Key('batch_run_close')))
          .onPressed!
          .call();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('batch_run_dialog')), findsNothing);
      final browserUndo = find.ancestor(
        of: find.byIcon(Icons.undo),
        matching: find.byType(IconButton),
      );
      await waitForUi(
        () =>
            browserUndo.evaluate().isNotEmpty &&
            tester.widget<IconButton>(browserUndo).onPressed != null,
        'the browser undo control',
      );
      expect(browserUndo, findsOneWidget);
      expect(tester.widget<IconButton>(browserUndo).onPressed, isNotNull);
      await tester.tap(browserUndo);
      await waitForUi(
        () => find.byKey(const Key('batch_run_undo')).evaluate().isNotEmpty,
        'the undo action in the results dialog',
      );
      expect(find.byKey(const Key('batch_run_undo')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('batch_run_undo')));
      tester
          .widget<TextButton>(find.byKey(const Key('batch_run_undo')))
          .onPressed!
          .call();
      await tester.pump();
      await tester.pump();
      await waitForUi(
        () => find.byKey(const Key('batch_run_undoing')).evaluate().isNotEmpty,
        'undo progress to start',
      );
      await waitForFiles(['alpha.txt', 'beta.txt'], 'the restored filenames');
      for (var i = 0; i < 100; i++) {
        if (find.byKey(const Key('batch_run_close')).evaluate().isNotEmpty &&
            find.byKey(const Key('batch_run_undoing')).evaluate().isEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      for (var closeIndex = 0; closeIndex < 3; closeIndex++) {
        final closeButtons = find.byKey(const Key('batch_run_close'));
        if (closeButtons.evaluate().isEmpty) {
          break;
        }
        tester.widget<FilledButton>(closeButtons.first).onPressed!.call();
        await tester.pump(const Duration(milliseconds: 300));
      }
      for (var i = 0; i < 100; i++) {
        if (find
            .byKey(const Key('unified-selection-rename'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 300));
      final alpha = await tester.runAsync(
        () => File('${nativeTemp.path}/files/alpha.txt').readAsBytes(),
      );
      final beta = await tester.runAsync(
        () => File('${nativeTemp.path}/files/beta.txt').readAsBytes(),
      );
      expect(alpha, [1, 2, 3]);
      expect(beta, [4, 5, 6]);
      for (
        var i = 0;
        i < 100 && find.text('alpha.txt').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.text('alpha.txt'), findsWidgets);
      expect(find.byKey(const Key('unified-selection-rename')), findsOneWidget);

      await selectBatch();
      await waitForBatchNames();
      await tester.pump(const Duration(milliseconds: 300));
      tester
          .widget<FilledButton>(find.byKey(const Key('batch_run_close')))
          .onPressed!
          .call();
      await tester.pumpAndSettle();
      for (var i = 0; i < 100; i++) {
        if (find.byIcon(Icons.undo).evaluate().isNotEmpty &&
            tester
                    .widget<IconButton>(
                      find.ancestor(
                        of: find.byIcon(Icons.undo),
                        matching: find.byType(IconButton),
                      ),
                    )
                    .onPressed !=
                null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.runAsync(
        () =>
            File('${nativeTemp.path}/files/1_alpha.txt')
                .writeAsBytes([9, 8, 7, 6, 5], flush: true),
      );
      expect(find.byIcon(Icons.undo), findsOneWidget);
      final staleUndoButton = find.ancestor(
        of: find.byIcon(Icons.undo),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(staleUndoButton).onPressed, isNotNull);
      tester.widget<IconButton>(staleUndoButton).onPressed!.call();
      await waitForUi(
        () => find.byType(SnackBar).evaluate().isNotEmpty,
        'stale undo feedback',
      );
      expect(find.byType(SnackBar), findsOneWidget);
      final external = await tester.runAsync(
        () => File('${nativeTemp.path}/files/1_alpha.txt').readAsBytes(),
      );
      expect(external, [9, 8, 7, 6, 5]);
      expect(
        await tester.runAsync(
          () => File('${nativeTemp.path}/files/1_alpha.txt').exists(),
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
