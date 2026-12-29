import 'dart:async';
import 'dart:js_interop';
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
}
