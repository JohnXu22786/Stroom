import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop_web.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/flutter_web_plugins.dart';
import 'package:idb_shim/idb_browser.dart' show idbFactoryBrowser;
import 'package:web/web.dart' as web;
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/web_file_store.dart';
import 'package:stroom/widgets/unified_file_exchange.dart';
import 'package:stroom/widgets/disable_desktop_drop_web_handlers_web.dart';
import 'package:stroom/widgets/unified_file_drop_target_web.dart'
    show
        collectUnifiedWebDropRootsForTesting,
        deliverUnifiedWebDropRootsForTesting;

class _MemoryDropStore extends DirectoryStore {
  _MemoryDropStore() : super.web('files');

  final Map<String, Uint8List> files = {};

  @override
  Future<String> write(
    String path,
    Uint8List bytes, {
    bool replace = false,
    bool exact = false,
  }) async {
    if (!replace && files.containsKey(path)) throw DirectoryConflict(path);
    files[path] = Uint8List.fromList(bytes);
    return path;
  }

  @override
  Future<Uint8List> read(String path, {int? maxBytes}) async => files[path]!;
}

web.FileSystemFileEntry _browserFileEntry(String name, int payload) {
  final entry = web.document.createElement('div');
  final file = web.File(
    <JSAny>[
      Uint8List.fromList([payload, 255]).toJS,
    ].toJS,
    name,
  );
  final jsEntry = entry as JSObject;
  jsEntry['isDirectory'] = false.toJS;
  jsEntry['isFile'] = true.toJS;
  jsEntry['name'] = name.toJS;
  jsEntry['fullPath'] = '/$name'.toJS;
  jsEntry['filesystem'] = web.document.createElement('div');
  jsEntry['file'] = ((JSFunction success, [JSFunction? error]) {
    success.callAsFunction(entry, file);
  }).toJS;
  return entry as web.FileSystemFileEntry;
}

web.FileSystemDirectoryEntry _browserDirectoryEntry(
  String name,
  List<List<web.FileSystemEntry>> batches, {
  void Function(int)? onRead,
}) {
  final directory = web.document.createElement('div');
  final filesystem = web.document.createElement('div');
  final reader = web.document.createElement('div');
  var batchIndex = 0;
  final jsDirectory = directory as JSObject;
  jsDirectory['isDirectory'] = true.toJS;
  jsDirectory['isFile'] = false.toJS;
  jsDirectory['name'] = name.toJS;
  jsDirectory['fullPath'] = '/$name'.toJS;
  jsDirectory['filesystem'] = filesystem;
  jsDirectory['createReader'] = (() => reader).toJS;
  (reader as JSObject)['readEntries'] =
      ((JSFunction success, [JSFunction? error]) {
    final entries = batchIndex < batches.length
        ? batches[batchIndex++]
        : <web.FileSystemEntry>[];
    onRead?.call(entries.length);
    success.callAsFunction(reader, entries.toJS);
  }).toJS;
  return directory as web.FileSystemDirectoryEntry;
}

web.FileSystemDirectoryEntry _browserDirectoryEntryWithReadError() {
  final directory = web.document.createElement('div');
  final reader = web.document.createElement('div');
  final jsDirectory = directory as JSObject;
  jsDirectory['isDirectory'] = true.toJS;
  jsDirectory['isFile'] = false.toJS;
  jsDirectory['name'] = 'broken'.toJS;
  jsDirectory['fullPath'] = '/broken'.toJS;
  jsDirectory['filesystem'] = web.document.createElement('div');
  jsDirectory['createReader'] = (() => reader).toJS;
  (reader as JSObject)['readEntries'] =
      ((JSFunction success, [JSFunction? error]) {
    error?.callAsFunction(reader, web.DOMException('reader failed'));
  }).toJS;
  return directory as web.FileSystemDirectoryEntry;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('browser drop target wraps an interactive child', (tester) async {
    if (!kIsWeb) return;
    await tester.pumpWidget(
      MaterialApp(
        home: UnifiedFileDropTarget(
          onDrop: (_) async {},
          child: const Text('Files'),
        ),
      ),
    );

    expect(find.text('Files'), findsOneWidget);
    expect(UnifiedFileDropTarget.supportsSystemDrop, isTrue);
  });

  testWidgets('disabled browser drop target leaves system drops alone', (
    tester,
  ) async {
    if (!kIsWeb) return;
    var receivedDrop = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: UnifiedFileDropTarget(
            enabled: false,
            onDrop: (_) async => receivedDrop = true,
            child: const SizedBox(
              width: 300,
              height: 200,
              child: Text('inactive files'),
            ),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.text('inactive files'));
    final transfer = web.DataTransfer();
    transfer.items.add(web.File(<JSAny>['payload'.toJS].toJS, 'payload.bin'));
    final drop = web.DragEvent(
      'drop',
      web.DragEventInit(
        bubbles: true,
        cancelable: true,
        clientX: center.dx.toInt(),
        clientY: center.dy.toInt(),
        dataTransfer: transfer,
      ),
    );
    web.window.dispatchEvent(drop);
    await tester.pump();

    expect(drop.defaultPrevented, isFalse);
    expect(receivedDrop, isFalse);
  });

  testWidgets(
    'desktop_drop globals are cleared and only target file drags are handled',
    (tester) async {
      if (!kIsWeb) return;

      DesktopDropWeb.registerWith(Registrar());
      expect(web.window.ondrop, isNotNull);
      disableDesktopDropWebHandlers();
      expect(web.window.ondrop, isNull);
      expect(web.window.ondragenter, isNull);
      expect(web.window.ondragover, isNull);
      expect(web.window.ondragleave, isNull);

      var receivedDrop = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: UnifiedFileDropTarget(
              onDrop: (_) async {},
              onDropWithCancellation: (entries, _, _) async {
                receivedDrop = entries.isNotEmpty;
              },
              child: const Text('drop zone'),
            ),
          ),
        ),
      );
      final center = tester.getCenter(find.text('drop zone'));

      final textTransfer = web.DataTransfer();
      textTransfer.setData('text/plain', 'plain text');
      final textDrop = web.DragEvent(
        'drop',
        web.DragEventInit(
          bubbles: true,
          cancelable: true,
          clientX: center.dx.toInt(),
          clientY: center.dy.toInt(),
          dataTransfer: textTransfer,
        ),
      );
      web.window.dispatchEvent(textDrop);
      expect(textDrop.defaultPrevented, isFalse);

      final fileTransfer = web.DataTransfer();
      fileTransfer.items.add(
        web.File(<JSAny>['payload'.toJS].toJS, 'payload.bin'),
      );
      final outsideFileDrop = web.DragEvent(
        'drop',
        web.DragEventInit(
          bubbles: true,
          cancelable: true,
          clientX: 700,
          clientY: 500,
          dataTransfer: fileTransfer,
        ),
      );
      web.window.dispatchEvent(outsideFileDrop);
      expect(outsideFileDrop.defaultPrevented, isFalse);

      final targetFileDrop = web.DragEvent(
        'drop',
        web.DragEventInit(
          bubbles: true,
          cancelable: true,
          clientX: center.dx.toInt(),
          clientY: center.dy.toInt(),
          dataTransfer: fileTransfer,
        ),
      );
      web.window.dispatchEvent(targetFileDrop);
      expect(targetFileDrop.defaultPrevented, isTrue);
      await tester.pump();
      expect(receivedDrop, isTrue);
    },
  );

  testWidgets('browser file drop wrapper imports real file bytes', (
    tester,
  ) async {
    if (!kIsWeb) return;
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = _MemoryDropStore();
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
    });

    final collected = Completer<List<UnifiedImportEntry>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: UnifiedFileDropTarget(
            onDrop: (_) async {},
            onDropWithCancellation: (entries, _, _) async {
              collected.complete(entries);
            },
            child: const SizedBox(
              width: 300,
              height: 200,
              child: Text('Files'),
            ),
          ),
        ),
      ),
    );
    final target = find.byType(UnifiedFileDropTarget);
    expect(target, findsOneWidget);
    final center = tester.getCenter(target);

    final transfer = web.DataTransfer();
    transfer.items.add(
      web.File(<JSAny>['first payload'.toJS].toJS, 'first.txt'),
    );
    transfer.items.add(
      web.File(<JSAny>['second payload'.toJS].toJS, 'second.txt'),
    );
    final drop = web.DragEvent(
      'drop',
      web.DragEventInit(
        bubbles: true,
        cancelable: true,
        clientX: center.dx.toInt(),
        clientY: center.dy.toInt(),
        dataTransfer: transfer,
      ),
    );
    web.window.dispatchEvent(drop);
    expect(drop.defaultPrevented, isTrue);

    await tester.pump();
    final entries = (await tester.runAsync(
      () => collected.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => throw StateError('Drop entries were not collected'),
      ),
    ))!;
    expect(entries.map((entry) => entry.path), ['first.txt', 'second.txt']);
    final result = await tester.runAsync(
      () => UnifiedFileExchange.importEntries(
        destinationFolder: '',
        entries: entries,
      ),
    );
    expect(result?.succeeded, isTrue, reason: result?.failures.toString());
    expect(
      store.files['first.txt'],
      Uint8List.fromList('first payload'.codeUnits),
    );
    expect(
      store.files['second.txt'],
      Uint8List.fromList('second payload'.codeUnits),
    );
  });

  test('browser directory roots with the same name remain distinct', () async {
    final reserved = <String>{};
    final first = UnifiedFileDropTarget.uniqueDropRootName(
      'collection',
      reserved,
    );
    final second = UnifiedFileDropTarget.uniqueDropRootName(
      'collection',
      reserved,
    );

    expect(first, 'collection');
    expect(second, 'collection (1)');
  });

  test(
    'browser import stores the exact dropped bytes and empty folder',
    () async {
      if (!kIsWeb) return;
      await idbFactoryBrowser.deleteDatabase('stroom_directories');
      WebFileStore.enableTestMode();
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      final store = DirectoryStore.web('files');
      DirectoryMode.open = (_) => store;
      addTearDown(() async {
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
        DirectoryMode.open = null;
        WebFileStore.disableTestMode();
        await idbFactoryBrowser.deleteDatabase('stroom_directories');
      });

      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: '',
        entries: [
          UnifiedImportEntry.file(
            'nested/unknown.payload',
            Uint8List.fromList([0, 255, 17, 0]),
          ),
          const UnifiedImportEntry.folder('empty'),
        ],
      );

      expect(result.succeeded, isTrue, reason: result.failures.toString());
      expect(await store.read('nested/unknown.payload'), [0, 255, 17, 0]);
      expect(await store.list('empty'), isEmpty);
    },
  );

  test(
    'browser directory root collection imports one reader in 100+100+5 batches',
    () async {
      if (!kIsWeb) return;
      const databaseName = 'stroom_directory_drop_batches';
      await idbFactoryBrowser.deleteDatabase(databaseName);
      WebFileStore.enableTestMode();
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      final store = DirectoryStore.web('files', databaseName: databaseName);
      DirectoryMode.open = (_) => store;
      addTearDown(() async {
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
        DirectoryMode.open = null;
        WebFileStore.disableTestMode();
        await idbFactoryBrowser.deleteDatabase(databaseName);
      });

      // One production reader returns 100 + 100 + 5 entries, then the empty
      // terminator required by Chromium's directory reader API.
      final files = <String, Uint8List>{};
      final children = <web.FileSystemEntry>[];
      for (var index = 0; index < 205; index++) {
        final name = 'file-$index.bin';
        files['root/all-files/$name'] = Uint8List.fromList([index, 255]);
        children.add(_browserFileEntry(name, index));
      }
      final fileBatches = <List<web.FileSystemEntry>>[
        children.sublist(0, 100),
        children.sublist(100, 200),
        children.sublist(200),
      ];
      final nestedChild = _browserDirectoryEntry('child', const []);
      final nested = _browserDirectoryEntry('nested', [
        [nestedChild],
      ]);
      final allFilesBatchSizes = <int>[];
      final root = _browserDirectoryEntry('root', [
        [
          _browserDirectoryEntry(
            'all-files',
            fileBatches,
            onRead: allFilesBatchSizes.add,
          ),
          _browserDirectoryEntry('empty', const []),
          nested,
        ],
      ]);
      final collected = await collectUnifiedWebDropRootsForTesting([
        root,
      ], uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName);
      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: '',
        entries: collected.entries,
      );

      expect(result.succeeded, isTrue, reason: result.failures.toString());
      expect(collected.failures, isEmpty);
      expect(result.importedFiles, 205);
      expect(allFilesBatchSizes, [100, 100, 5, 0]);
      expect(result.importedFolders, 5);
      expect(await store.list('root/empty'), isEmpty);
      expect(await store.list('root/nested/child'), isEmpty);
      for (final path in files.keys) {
        expect(await store.read(path), files[path], reason: path);
      }
    },
  );

  test('browser import reports bad paths and lazy source failures', () async {
    if (!kIsWeb) return;
    const databaseName = 'stroom_directory_drop_failures';
    await idbFactoryBrowser.deleteDatabase(databaseName);
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = DirectoryStore.web('files', databaseName: databaseName);
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
      await idbFactoryBrowser.deleteDatabase(databaseName);
    });

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('../escape.bin', Uint8List.fromList([99])),
        UnifiedImportEntry.fileFromSource('nested/broken.bin', () async {
          throw StateError('source disappeared');
        }),
        UnifiedImportEntry.file(
          'nested/good.bin',
          Uint8List.fromList([7, 8, 9]),
        ),
      ],
    );

    expect(result.succeeded, isFalse);
    expect(result.importedFiles, 1);
    expect(result.failures, hasLength(2));
    expect(await store.read('nested/good.bin'), [7, 8, 9]);
    expect(await store.scanFiles(), isNot(contains('escape.bin')));
    final directoryResult = await collectUnifiedWebDropRootsForTesting([
      _browserDirectoryEntryWithReadError(),
    ], uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName);
    expect(directoryResult.entries, hasLength(1));
    expect(directoryResult.failures, ['broken: Bad state: reader failed']);
  });

  test('browser import keeps audio source text as one family', () async {
    if (!kIsWeb) return;
    const databaseName = 'stroom_directory_audio_family';
    await idbFactoryBrowser.deleteDatabase(databaseName);
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = DirectoryStore.web('files', databaseName: databaseName);
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
      await idbFactoryBrowser.deleteDatabase(databaseName);
    });
    await store.write('lesson.wav', Uint8List.fromList([9]), exact: true);
    await store.write('lesson.wav.txt', Uint8List.fromList([8]), exact: true);

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav.TXT', Uint8List.fromList([2]),
            familyGroup: 'browser-source'),
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'browser-source'),
      ],
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson.wav'), [9]);
    expect(await store.read('lesson.wav.txt'), [8]);
    expect(await store.read('lesson (1).wav'), [1]);
    expect(await store.read('lesson (1).wav.TXT'), [2]);
  });

  test('browser import leaves a case-distinct primary text independent',
      () async {
    if (!kIsWeb) return;
    const databaseName = 'stroom_directory_case_distinct_family';
    await idbFactoryBrowser.deleteDatabase(databaseName);
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = DirectoryStore.web('files', databaseName: databaseName);
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
      await idbFactoryBrowser.deleteDatabase(databaseName);
    });

    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.file('lesson.wav', Uint8List.fromList([1]),
            familyGroup: 'case-distinct'),
        UnifiedImportEntry.file('Lesson.wav.TXT', Uint8List.fromList([2]),
            familyGroup: 'case-distinct'),
      ],
    );

    final files = await store.scanFiles();
    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(files.keys, contains('lesson (1).wav'));
    expect(files.keys, contains('Lesson.wav.TXT'));
    expect(files.keys, isNot(contains('lesson (1).wav.TXT')));
  });

  test('browser root files with unknown source paths remain independent',
      () async {
    if (!kIsWeb) return;
    const databaseName = 'stroom_directory_web_root_family';
    await idbFactoryBrowser.deleteDatabase(databaseName);
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = DirectoryStore.web('files', databaseName: databaseName);
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
      await idbFactoryBrowser.deleteDatabase(databaseName);
    });

    final collected = await collectUnifiedWebDropRootsForTesting([
      _browserFileEntry('lesson.wav', 1),
      _browserFileEntry('lesson.wav.txt', 2),
    ], uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName);
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: collected.entries,
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson (1).wav'), [1, 255]);
    expect(await store.read('lesson.wav.txt'), [2, 255]);
  });

  test('browser folder drop pairs audio and text from the same root', () async {
    if (!kIsWeb) return;
    const databaseName = 'stroom_directory_web_folder_family';
    await idbFactoryBrowser.deleteDatabase(databaseName);
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = DirectoryStore.web('files', databaseName: databaseName);
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
      await idbFactoryBrowser.deleteDatabase(databaseName);
    });

    final collected = await collectUnifiedWebDropRootsForTesting([
      _browserDirectoryEntry('lesson', [
        [
          _browserFileEntry('lesson.wav', 1),
          _browserFileEntry('lesson.wav.txt', 2),
        ],
      ]),
    ], uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName);
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: collected.entries,
    );

    expect(result.importedFiles, 2);
    expect(result.failures, isEmpty);
    expect(await store.read('lesson/lesson.wav'), [1, 255]);
    expect(await store.read('lesson/lesson.wav.txt'), [2, 255]);
  });

  test('browser import cancellation keeps only completed entries', () async {
    if (!kIsWeb) return;
    const databaseName = 'stroom_directory_drop_cancel';
    await idbFactoryBrowser.deleteDatabase(databaseName);
    WebFileStore.enableTestMode();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    final store = DirectoryStore.web('files', databaseName: databaseName);
    DirectoryMode.open = (_) => store;
    addTearDown(() async {
      DirectoryMode.enabled = false;
      DirectoryMode.unified = false;
      DirectoryMode.open = null;
      WebFileStore.disableTestMode();
      await idbFactoryBrowser.deleteDatabase(databaseName);
    });

    var active = true;
    final result = await UnifiedFileExchange.importEntries(
      destinationFolder: '',
      entries: [
        UnifiedImportEntry.fileFromSource('first.bin', () async {
          active = false;
          return Uint8List.fromList([1]);
        }),
        UnifiedImportEntry.file('second.bin', Uint8List.fromList([2])),
      ],
      shouldContinue: () => active,
    );

    expect(result.cancelled, isTrue);
    expect(result.importedFiles, 0);
    expect(await store.scanFiles(), isEmpty);

    List<web.FileSystemEntry> directoryRoots() {
      final files = <web.FileSystemEntry>[
        for (var index = 0; index < 205; index++)
          _browserFileEntry('file-$index.bin', index),
      ];
      return [
        _browserDirectoryEntry('cancel-root', [
          [
            _browserDirectoryEntry('all-files', [
              files.sublist(0, 100),
              files.sublist(100, 200),
              files.sublist(200),
            ]),
          ],
        ]),
      ];
    }

    var collectionChecks = 0;
    bool stopCollection() => ++collectionChecks < 12;
    final partial = await collectUnifiedWebDropRootsForTesting(
      directoryRoots(),
      uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName,
      shouldContinue: stopCollection,
    );
    final partialFileCount =
        partial.entries.where((entry) => !entry.isFolder).length;
    expect(partialFileCount, greaterThan(0));
    expect(partialFileCount, lessThan(205));

    var callbackInvoked = false;
    var deliveryChecks = 0;
    bool deactivateDuringCollection() => ++deliveryChecks < 12;
    await deliverUnifiedWebDropRootsForTesting(
      directoryRoots(),
      uniqueRootName: UnifiedFileDropTarget.uniqueDropRootName,
      shouldContinue: deactivateDuringCollection,
      onDropWithCancellation: (_, _, _) async {
        callbackInvoked = true;
      },
    );

    expect(callbackInvoked, isFalse);
    expect(deliveryChecks, greaterThanOrEqualTo(12));
    expect(await store.scanFiles(), isEmpty);
  });
}
