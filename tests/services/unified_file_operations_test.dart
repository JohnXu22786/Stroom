import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/task_references.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/unified_file_operations.dart';
import 'package:stroom/utils/directory_store.dart';

void main() {
  const db = 'unified_operations_test';
  late Directory base;
  late DirectoryStore store;
  final data = Uint8List.fromList([1, 2, 3]);
  final other = Uint8List.fromList([9]);
  final plan = UnifiedFileOperations.plan;
  const copy = UnifiedFileAction.copy;
  const move = UnifiedFileAction.move;
  const rename = UnifiedFileAction.rename;
  const delete = UnifiedFileAction.delete;
  const replace = UnifiedConflictPolicy.replace;
  final conflict = throwsA(isA<DirectoryConflict>());

  setUp(() async {
    if (!kIsWeb) base = await Directory.systemTemp.createTemp();
    store = kIsWeb
        ? DirectoryStore.web('files', databaseName: db)
        : DirectoryStore.native('files', documentsPath: base.path);
    DirectoryMode.open = (root) {
      expect(root, 'files');
      return store;
    };
    await store.createFolder('dest');
  });

  tearDown(() async {
    DirectoryMode.open = null;
    DirectoryMode.prepareChange = null;
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase(db);
    } else {
      await base.delete(recursive: true);
    }
  });

  if (!kIsWeb) {
    for (final action in [copy, move]) {
      test('audio $action rejects a late companion during replacement',
          () async {
        await store.write('a.wav', data);
        await store.write('dest/a.wav', other);
        final op = await plan(action, 'a.wav', destination: 'dest/a.wav');
        final folder = Directory('${base.path}/files/dest');
        final text = action == copy ? 'dest/a.wav.txt' : 'a.wav.txt';
        var edited = false;
        await IOOverrides.runZoned(() async {
          await expectLater(op.commit(policy: replace),
              action == copy ? conflict : throwsStateError);
        }, stat: (name) async {
          final info = FileStat.statSync(name);
          if (name == '${folder.path}/a.wav' &&
              !edited &&
              folder.listSync().any((entry) =>
                  entry.path.startsWith('${folder.path}/.stroom-tmp-'))) {
            edited = true;
            await File('${base.path}/files/$text').writeAsBytes(Uint8List(5));
          }
          return info;
        });
        expect(edited, isTrue);
        expect(await store.read('dest/a.wav'), other);
        expect(await store.read('a.wav'), data);
        expect(await store.read(text), Uint8List(5));
      });
    }
    test(
        'replacement restores both paths if the source changes during the destination check',
        () async {
      await store.write('a', data);
      await store.write('dest/a', other);
      final op = await plan(move, 'a', destination: 'dest/a');
      final folder = Directory('${base.path}/files/dest');
      var edited = false;
      await IOOverrides.runZoned(() async {
        await expectLater(op.commit(policy: replace), throwsStateError);
      }, stat: (name) async {
        final info = FileStat.statSync(name);
        if (name == '${folder.path}/a' &&
            !edited &&
            folder.listSync().any((entry) =>
                entry.path.startsWith('${folder.path}/.stroom-tmp-'))) {
          edited = true;
          await File('${base.path}/files/a').writeAsBytes(Uint8List(5));
        }
        return info;
      });
      expect(edited, isTrue);
      expect(await store.read('a'), Uint8List(5));
      expect(await store.read('dest/a'), other);
    });

    test('delete restores a tree edited after its last live stat', () async {
      await store.write('dest/a', data);
      final op = await plan(delete, 'dest');
      final root = Directory('${base.path}/files');
      final path = '${root.path}/dest/a';
      var edited = false;
      await IOOverrides.runZoned(
        () async {
          await expectLater(op.commit(), throwsStateError);
        },
        stat: (name) async {
          final info = FileStat.statSync(name);
          if (name == path &&
              !edited &&
              root.listSync().any(
                    (entry) =>
                        entry.path.startsWith('${root.path}/.stroom-tmp-'),
                  )) {
            edited = true;
            await File(path).writeAsBytes(other);
          }
          return info;
        },
      );
      expect(edited, isTrue);
      expect(await store.read('dest/a'), other);
    });
  }

  test(
    'mixed tree preserves unknown files, nested empty folders and references',
    () async {
      await store.createFolder('src');
      await store.createFolder('src/empty');
      if (!kIsWeb) {
        final recovery = await Directory(
          '${base.path}/files/src/.stroom-tmp-recovery',
        ).create();
        await expectLater(plan(delete, 'src'), throwsStateError);
        await recovery.delete();
      }
      await store.write('src/a.xyz', data);
      await store.write('src/b.png', other);
      final changes = <DirectoryChange>[];
      final sub = DirectoryMode.changes.listen(changes.add);
      addTearDown(sub.cancel);
      await (await plan(copy, 'src', destination: 'dest/src')).commit();
      await (await plan(rename, 'dest/src', destination: 'dest/tree')).commit();
      await (await plan(move, 'dest/tree', destination: 'tree')).commit();
      expect(await store.read('tree/a.xyz'), data);
      expect(await store.list('tree/empty'), isEmpty);
      final stale = await plan(delete, 'tree');
      await store.write('tree/new', data);
      await expectLater(stale.commit(), throwsStateError);
      await (await plan(delete, 'tree')).commit();
      expect(await store.read('src/b.png'), other);
      expect(
        (await store.scanFiles()).keys,
        unorderedEquals(['src/a.xyz', 'src/b.png']),
      );
      expect(changes, [
        (root: 'files', from: 'dest/src', to: 'dest/src'),
        (root: 'files', from: 'dest/src', to: 'dest/tree'),
        (root: 'files', from: 'dest/tree', to: 'tree'),
        (root: 'files', from: 'tree', to: null),
      ]);
    },
  );

  test(
    'audio family follows primary without absorbing unrelated text',
    () async {
      await store.write('a.wav', data);
      await store.write('a.wav.txt', other);
      await store.write('dest/a.wav.txt', data);
      final op = await plan(copy, 'a.wav', destination: 'dest/a.wav');
      expect(op.canReplace, isFalse);
      await expectLater(op.commit(policy: replace), conflict);
      expect(await op.commit(), 'dest/a (2).wav');
      await (await plan(
        rename,
        'dest/a (2).wav',
        destination: 'dest/b.wav',
      ))
          .commit();
      await (await plan(move, 'dest/b.wav', destination: 'b.wav')).commit();
      expect(await store.read('b.wav.txt'), other);
      await expectLater(plan(delete, 'b.wav.txt'), conflict);
      await (await plan(delete, 'b.wav')).commit();
      expect(
        (await store.scanFiles()).keys,
        unorderedEquals(['a.wav', 'a.wav.txt', 'dest/a.wav.txt']),
      );
      expect(await store.read('dest/a.wav.txt'), data);
      expect(
        (await plan(
          copy,
          'dest/a.wav.txt',
          destination: 'a.wav.txt',
        ))
            .canReplace,
        isFalse,
      );
    },
  );

  test('probed audio-only containers keep companions through mutations',
      () async {
    await store.write('dest/clip.avi', data);
    await store.write('dest/clip.avi.txt', other);
    final audioPaths = {'dest/clip.avi'};

    final renamePlan = await plan(
      rename,
      'dest/clip.avi',
      destination: 'dest/renamed.avi',
      audioPaths: audioPaths,
    );
    await renamePlan.commit();
    expect(await store.read('dest/renamed.avi.txt'), other);
    expect((await store.scanFiles()).containsKey('dest/clip.avi.txt'), isFalse);

    final deletePlan = await plan(
      delete,
      'dest/renamed.avi',
      audioPaths: {'dest/renamed.avi'},
    );
    await deletePlan.commit();
    expect((await store.scanFiles()).keys, isEmpty);
  });

  test(
    'replacement requires the exact confirmed individual file version',
    () async {
      await store.write('a', data);
      await store.write('dest/a', other);
      final stale = await plan(move, 'a', destination: 'dest/a');
      expect(stale.canReplace, isTrue);
      await store.write('dest/a', Uint8List(4), replace: true);
      await expectLater(stale.commit(policy: replace), conflict);
      expect(await store.read('dest/a'), Uint8List(4));
      await (await plan(
        copy,
        'a',
        destination: 'dest/a',
      ))
          .commit(policy: replace);
      expect(await store.read('a'), data);
      expect(await store.read('dest/a'), data);
      await store.write('dest/a', other, replace: true);
      await (await plan(
        move,
        'a',
        destination: 'dest/a',
      ))
          .commit(policy: replace);
      expect(await store.read('dest/a'), data);
      expect((await store.scanFiles()).length, 1);
    },
  );

  test(
      'late companion edit rolls back prepared references and leaves source intact',
      () async {
    await store.write('a.mp3', data);
    await store.write('a.mp3.txt', other);
    final op = await plan(move, 'a.mp3', destination: 'dest/a.mp3');
    final refs = <String>[];
    DirectoryMode.prepareChange = (root, from, to) async {
      refs.add(from);
      DirectoryMode.rollback = () async {
        expect(refs.removeLast(), from);
      };
      if (from == 'a.mp3') await store.write('a.mp3.txt', data, replace: true);
    };
    await expectLater(op.commit(), throwsStateError);
    expect(refs, isEmpty);
    expect(await store.read('a.mp3.txt'), data);
    expect(await store.list('dest'), isEmpty);
  });

  test(
      'cycles, reserved paths, self and protected or folder replacements are refused',
      () async {
    await store.write('a', data);
    await store.write('dest/a', other);
    for (final target in ['a', '../a', '.stroom-tmp-a']) {
      await expectLater(
        plan(move, 'a', destination: target),
        throwsArgumentError,
      );
    }
    await expectLater(
      plan(copy, 'dest', destination: 'dest/nested'),
      throwsArgumentError,
    );
    for (final op in [
      await plan(copy, 'a', destination: 'a'),
      await plan(copy, 'a', destination: 'dest'),
      await plan(copy, 'a', destination: 'dest/A'),
      await plan(
        copy,
        'a',
        destination: 'dest/a',
        protectedSources: ['dest/a'],
      ),
    ]) {
      expect(op.canReplace, isFalse);
      await expectLater(op.commit(policy: replace), conflict);
    }
  });

  test(
    'same-parent concurrent copies never overwrite and skip leaves bytes alone',
    () async {
      await store.write('a.bin', data);
      final op = await plan(copy, 'a.bin', destination: 'a.bin');
      expect(await op.commit(policy: UnifiedConflictPolicy.skip), isNull);
      final concurrent = await Future.wait([
        for (var i = 0; i < 2; i++)
          op.commit().onError<DirectoryConflict>((error, _) => null),
      ]);
      expect(concurrent, unorderedEquals(['a (2).bin', null]));
      await store.write('a (2).bin', other, replace: true);
      await expectLater(op.commit(), conflict);
      expect(await store.read('a (2).bin'), other);
      expect(
        await (await plan(copy, 'a.bin', destination: 'a.bin')).commit(),
        'a (3).bin',
      );
    },
  );

  test('a failed conversation read blocks destructive file changes', () async {
    // The preferences reader throws when the stored value has the wrong type.
    SharedPreferences.setMockInitialValues({'conversations': 1});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(conversationsProvider.notifier);
    DirectoryMode.prepareChange = (root, from, to) async {
      final change = TaskReferences(root, from, to);
      DirectoryMode.rollback = change.rollback;
      await notifier.updateReferences(change);
    };
    await store.write('a', data);
    final op = await plan(move, 'a', destination: 'dest/a');
    await expectLater(op.commit(), throwsStateError);
    expect(await store.read('a'), data);
    expect(await store.list('dest'), isEmpty);
  });

  test('message and draft links persist and roll back with files', () async {
    final attachment = Attachment(
      fileName: 'a',
      mimeType: 'text/plain',
      fileType: 'file',
      hash: '',
      storagePath: 'files/a',
      fileSize: 3,
    );
    // Imported histories can reuse the same attachment ID within a message.
    final displaced =
        attachment.copyWith(storagePath: 'files/dest/a', fileSize: 1);
    final chat = Conversation(title: 'chat')
      ..draftAttachments = [attachment, displaced]
      ..messages = [
        ChatMessage(
          role: 'user',
          content: 'files/a',
          attachments: [attachment, displaced],
        ),
      ];
    SharedPreferences.setMockInitialValues({
      'conversations': jsonEncode([chat.toMap()]),
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(conversationsProvider.notifier);
    await notifier.ready;
    await store.write('a', data);
    await store.write('dest/a', other);
    var fail = true;
    DirectoryMode.prepareChange = (root, from, to) async {
      final change = TaskReferences(root, from, to);
      DirectoryMode.rollback = change.rollback;
      await notifier.updateReferences(change);
      if (fail && from == 'a') throw StateError('interrupted');
    };
    final op = await plan(move, 'a', destination: 'dest/a');
    await expectLater(op.commit(policy: replace), throwsStateError);
    final prefs = await SharedPreferences.getInstance();
    void expectPaths(String source, String victim) {
      final saved = jsonDecode(prefs.getString('conversations')!).single;
      for (final files in [
        saved['draftAttachments'],
        saved['messages'].single['attachments'],
      ]) {
        expect(files[0]['storagePath'], source);
        expect(files[1]['storagePath'], victim);
        expect(files[1]['missingOriginal'] == true, victim.isEmpty);
      }
    }

    expectPaths('files/a', 'files/dest/a');
    expect(await store.read('dest/a'), other);
    fail = false;
    await op.commit(policy: replace);
    expectPaths('files/dest/a', '');
    expect(container.read(conversationsProvider).single.messages.single.content,
        'files/a');

    // A copy replacement invalidates the victim without redirecting the source.
    await store.write('a', other);
    await (await plan(copy, 'a', destination: 'dest/a'))
        .commit(policy: replace);
    expectPaths('', '');
    expect(await store.read('a'), other);
  });
}
