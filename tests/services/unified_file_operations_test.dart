import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/catcatch/models/media_kind.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/services/task_references.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/unified_file_operations.dart';
import 'package:stroom/utils/directory_store.dart';

class _BatchKeys extends UnmodifiableSetView<String> {
  _BatchKeys(super.source);

  @override
  Iterator<String> get iterator => throw StateError('Unexpected batch scan');
}

final class _CopyRollbackSwap extends IOOverrides {
  _CopyRollbackSwap(this.bytes);

  final List<int> bytes;
  bool swapped = false;

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('copy-0') ? _CopyRollbackSwapFile(file, this) : file;
  }
}

final class _CopyRollbackSwapFile implements File {
  _CopyRollbackSwapFile(this.file, this.race);

  final File file;
  final _CopyRollbackSwap race;

  @override
  String get path => file.path;

  @override
  Future<FileStat> stat() => file.stat();

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      file.open(mode: mode);

  @override
  int lengthSync() => file.lengthSync();

  @override
  Future<int> length() => file.length();

  @override
  void deleteSync({bool recursive = false}) =>
      file.deleteSync(recursive: recursive);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      file.delete(recursive: recursive);

  @override
  Stream<List<int>> openRead([int? start, int? end]) async* {
    var first = true;
    await for (final chunk in file.openRead(start, end)) {
      if (first && !race.swapped) {
        first = false;
        race.swapped = true;
        final modified = file.lastModifiedSync();
        file.deleteSync();
        file
          ..writeAsBytesSync(race.bytes)
          ..setLastModifiedSync(modified);
      }
      yield chunk;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _CountingIO extends IOOverrides {
  final scans = <String, int>{};
  @override
  Directory createDirectory(String path) =>
      _CountDirectory(super.createDirectory(path), scans);
}

class _CountDirectory implements Directory {
  _CountDirectory(this.directory, this.scans);
  final Directory directory;
  final Map<String, int> scans;

  @override
  Stream<FileSystemEntity> list(
      {bool recursive = false, bool followLinks = true}) {
    scans.update(directory.path, (n) => n + 1, ifAbsent: () => 1);
    return directory.list(recursive: recursive, followLinks: followLinks);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

  for (final action in [copy, move]) {
    test(
        'ordinary movie without sidecars permits $action without a track probe',
        () async {
      await store.write('movie.mov', data);
      final op = await plan(action, 'movie.mov',
          destination: 'dest/movie.mov', expectedAudio: false);
      expect(await op.commit(), 'dest/movie.mov');
      expect(await store.read('dest/movie.mov'), data);
      expect(
          (await store.scanFiles()).containsKey('movie.mov'), action == copy);
    });
  }

  if (kIsWeb) {
    test('web treats movie and same-name text as independent files', () async {
      await store.write('movie.mov', data);
      await store.write('movie.mov.txt', other);
      final video = await plan(move, 'movie.mov',
          destination: 'dest/movie.mov', expectedAudio: false);
      expect(await video.commit(), 'dest/movie.mov');
      expect(await store.read('movie.mov.txt'), other);
      final text = await plan(move, 'movie.mov.txt',
          destination: 'dest/movie.mov.txt', expectedAudio: false);
      expect(await text.commit(), 'dest/movie.mov.txt');
      expect(await store.read('dest/movie.mov'), data);
      expect(await store.read('dest/movie.mov.txt'), other);
    });
  } else {
    for (final action in [copy, move]) {
      test('unprobed movie permits $action beside a folder named like notes',
          () async {
        await store.write('movie.mov', data);
        await store.createFolder('dest/movie.mov.txt');
        final op = await plan(action, 'movie.mov',
            destination: 'dest/movie.mov', expectedAudio: false);
        expect(await op.commit(), 'dest/movie.mov');
        expect(await store.read('dest/movie.mov'), data);
        expect((await store.scanSnapshot()).folders,
            contains('dest/movie.mov.txt'));
      });
    }

    for (final atSource in [true, false]) {
      test('unprobed movie neighbor blocks standalone text at source=$atSource',
          () async {
        const text = 'movie.mov.txt';
        await store.write(text, data);
        Future<UnifiedFilePlan> transfer() =>
            plan(move, text, destination: 'dest/$text', expectedAudio: false);
        if (atSource) {
          await store.write('movie.mov', other);
          await expectLater(
              transfer(), throwsA(isA<DirectoryEntryUnavailable>()));
        } else {
          final op = await transfer();
          await store.write('dest/movie.mov', other);
          await expectLater(
              op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
        }
        expect(await store.read(text), data);
        expect((await store.scanFiles()).containsKey('dest/$text'), isFalse);
      });
    }

    test('unprobed movie rejects a new destination companion at commit',
        () async {
      await store.write('movie.mov', data);
      final op = await plan(move, 'movie.mov',
          destination: 'dest/movie.mov', expectedAudio: false);
      await store.write('dest/movie.mov.TXT', other);
      await expectLater(op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
      expect(await store.read('dest/movie.mov.TXT'), other);
      expect(await store.read('movie.mov'), data);
    });

    test('reject an ambiguous container without a verified track kind',
        () async {
      await store.write('movie.mov', data);
      await store.write('movie.mov.txt', other);
      await expectLater(
          plan(move, 'movie.mov',
              destination: 'dest/movie.mov', expectedAudio: false),
          throwsA(isA<DirectoryEntryUnavailable>()));
      expect(await store.read('movie.mov.txt'), other);
      expect(await store.list('dest'), isEmpty);
    });

    test('commit rejects preserved metadata companion edits', () async {
      await store.write('a.wav', data);
      await store.write('a.wav.txt', data);
      final sidecar = File('${base.path}/files/a.wav.txt');
      final modified = await sidecar.lastModified();
      final op = await plan(move, 'a.wav', destination: 'dest/a.wav');
      await sidecar.writeAsBytes([3, 2, 1]);
      await sidecar.setLastModified(modified);
      await expectLater(op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
      expect(await sidecar.readAsBytes(), [3, 2, 1]);
    });
    test('unprobed copy rechecks source notes after publication', () async {
      await store.write('movie.mov', data);
      final notes = File('${base.path}/files/movie.mov.txt');
      addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
      DirectoryLibrary.audioProbeOverrideForTesting = (path) async {
        if (File(path).parent.path ==
            Directory('${base.path}/files/dest').path) {
          await notes.writeAsBytes(other);
        }
        return CatCatchMediaKind.other;
      };
      final op = await plan(copy, 'movie.mov',
          destination: 'dest/movie.mov', expectedAudio: false);
      await expectLater(op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
      expect(await notes.readAsBytes(), other);
      expect(await store.read('movie.mov'), data);
      expect(await store.list('dest'), isEmpty);
    });
    test('rollback preserves a swap during original source verification',
        () async {
      await store.write('movie.mov', data);
      final folder = Directory('${base.path}/files/dest');
      var published = false;
      var edited = false;
      addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
      DirectoryLibrary.audioProbeOverrideForTesting = (path) async {
        published = File(path).parent.path == folder.path;
        return published ? CatCatchMediaKind.audio : CatCatchMediaKind.video;
      };
      final op = await plan(copy, 'movie.mov',
          destination: 'dest/movie.mov', expectedAudio: false);
      await IOOverrides.runZoned(() async {
        await expectLater(
            op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
      }, stat: (path) async {
        if (published && !edited && path == '${base.path}/files/movie.mov') {
          final candidate = File(
              '${folder.listSync().whereType<Directory>().single.path}/copy-0');
          final modified = candidate.lastModifiedSync();
          candidate.deleteSync();
          candidate
            ..writeAsBytesSync([3, 2, 1])
            ..setLastModifiedSync(modified);
          edited = true;
        }
        return FileStat.statSync(path);
      });
      expect(edited, isTrue);
      expect(await store.read('dest/movie.mov'), [3, 2, 1]);
    });

    test('rollback preserves an identical replacement made during copy digest',
        () async {
      if (kIsWeb) return;
      await store.write('movie.mov', data);
      final folder = Directory('${base.path}/files/dest');
      final race = _CopyRollbackSwap(data);
      addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
      DirectoryLibrary.audioProbeOverrideForTesting = (path) async =>
          File(path).parent.path == folder.path
              ? CatCatchMediaKind.audio
              : CatCatchMediaKind.video;
      final op = await plan(copy, 'movie.mov',
          destination: 'dest/movie.mov', expectedAudio: false);

      await IOOverrides.runWithIOOverrides(
        () =>
            expectLater(op.commit(), throwsA(isA<DirectoryEntryUnavailable>())),
        race,
      );

      expect(race.swapped, isTrue);
      expect(await store.read('dest/movie.mov'), data);
      expect(await store.read('movie.mov'), data);
    });

    for (final companion in [false, true]) {
      test(
          'rollback preserves an external publication swap, companion=$companion',
          () async {
        await store.write('movie.mov', data);
        if (companion) {
          await store.write('movie.mov.txt', data);
        } else {
          await store.write('dest/movie.mov', other);
        }
        final folder = Directory('${base.path}/files/dest');
        final swapped =
            File('${folder.path}/movie.mov${companion ? '.txt' : ''}');
        var edited = false;
        addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
        DirectoryLibrary.audioProbeOverrideForTesting = (path) async {
          if (File(path).parent.path == folder.path &&
              swapped.existsSync() &&
              File(path).lengthSync() == data.length) {
            final modified = swapped.lastModifiedSync();
            swapped.deleteSync();
            swapped
              ..writeAsBytesSync([3, 2, 1])
              ..setLastModifiedSync(modified);
            edited = true;
            return CatCatchMediaKind.audio;
          }
          return companion ? CatCatchMediaKind.audio : CatCatchMediaKind.video;
        };
        final op = await plan(copy, 'movie.mov',
            destination: 'dest/movie.mov',
            expectedAudio: companion,
            audioPaths: companion ? {'movie.mov'} : {});
        if (companion) {
          await expectLater(
              op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
          expect(File('${folder.path}/movie.mov').existsSync(), isFalse);
        } else {
          await expectLater(
              op.commit(policy: replace),
              throwsA(isA<FileSystemException>().having(
                  (e) => File('${e.path}/previous').readAsBytesSync(),
                  'retained victim',
                  other)));
        }
        expect(edited, isTrue);
        expect(swapped.readAsBytesSync(), [3, 2, 1]);
        expect(await store.read('movie.mov'), data);
      });
    }
    for (final earlyFailure in [false, true]) {
      test(
          'reject altered staged companion bytes before releasing copies, earlyFailure=$earlyFailure',
          () async {
        await store.write('audio.wav', data);
        await store.write('audio.wav.txt', data);
        final op = await plan(copy, 'audio.wav', destination: 'dest/audio.wav');
        final folder = Directory('${base.path}/files/dest');
        var edited = false;
        await IOOverrides.runZoned(() async {
          await expectLater(
              op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
        }, stat: (name) async {
          final info = FileStat.statSync(name);
          if (!edited && name == '${base.path}/files/audio.wav') {
            for (final entry in folder.listSync().whereType<Directory>()) {
              final staged = File('${entry.path}/copy-1');
              if (staged.existsSync()) {
                edited = true;
                await staged.writeAsBytes([3, 2, 1]);
                if (earlyFailure) {
                  await File('${base.path}/files/audio.wav.txt')
                      .writeAsBytes(other);
                }
              }
            }
          }
          return info;
        });
        expect(edited, isTrue);
        expect(await store.read('audio.wav.txt'), earlyFailure ? other : data);
        expect(
            folder
                .listSync(recursive: true)
                .whereType<File>()
                .singleWhere((file) => file.path.endsWith('/copy-1'))
                .readAsBytesSync(),
            [3, 2, 1]);
        expect(await store.list('dest'), isEmpty);
      });
    }
    for (final action in [copy, move]) {
      test(
          'protect a paired movie victim during $action with stale classification',
          () async {
        await store.write('movie.mov', data);
        await store.write('dest/movie.mov', other);
        addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
        DirectoryLibrary.audioProbeOverrideForTesting = (path) async =>
            File(path).parent.path == Directory('${base.path}/files/dest').path
                ? CatCatchMediaKind.audio
                : CatCatchMediaKind.video;
        Future<UnifiedFilePlan> transfer() => plan(action, 'movie.mov',
            destination: 'dest/movie.mov', expectedAudio: false);
        final before = await transfer();
        expect(before.canReplace, isTrue);
        await store.write('dest/movie.mov.txt', data);
        expect((await transfer()).canReplace, isFalse);
        await expectLater(before.commit(policy: replace), conflict);
        expect(await store.read('dest/movie.mov'), other);
        expect(await store.read('dest/movie.mov.txt'), data);
        expect(await store.read('movie.mov'), data);
      });
      test('verify published movie classification after $action', () async {
        await store.write('movie.mov', data);
        await store.write('movie.mov.txt', other);
        addTearDown(() => DirectoryLibrary.audioProbeOverrideForTesting = null);
        DirectoryLibrary.audioProbeOverrideForTesting = (path) async =>
            File(path).parent.path == Directory('${base.path}/files/dest').path
                ? CatCatchMediaKind.audio
                : CatCatchMediaKind.video;
        final op = await plan(action, 'movie.mov',
            destination: 'dest/movie.mov', expectedAudio: false);
        await expectLater(
            op.commit(), throwsA(isA<DirectoryEntryUnavailable>()));
        expect(await store.read('movie.mov'), data);
        expect(await store.read('movie.mov.txt'), other);
        expect(await store.list('dest'), isEmpty);
      });
      for (final file in ['a.wav', 'a.mov']) {
        test('$file $action rejects a late companion during replacement',
            () async {
          await store.write(file, data);
          await store.write('dest/$file', other);
          final op = await plan(action, file,
              destination: 'dest/$file', expectedAudio: file == 'a.wav');
          final folder = Directory('${base.path}/files/dest');
          final text = action == copy ? 'dest/$file.txt' : '$file.txt';
          var edited = false;
          await IOOverrides.runZoned(() async {
            await expectLater(op.commit(policy: replace),
                action == copy ? conflict : throwsStateError);
          }, stat: (name) async {
            final info = FileStat.statSync(name);
            if (name == '${folder.path}/$file' &&
                !edited &&
                folder.listSync().any((entry) =>
                    entry.path.startsWith('${folder.path}/.stroom-tmp-'))) {
              edited = true;
              await File('${base.path}/files/$text').writeAsBytes(Uint8List(5));
            }
            return info;
          });
          expect(edited, isTrue);
          expect(await store.read('dest/$file'), other);
          expect(await store.read(file), data);
          expect(await store.read(text), Uint8List(5));
        });
      }
    }
    test('late movie neighbor rolls back standalone text replacement',
        () async {
      const name = 'movie.mov.txt';
      await store.write(name, data);
      await store.write('dest/$name', other);
      final op = await plan(move, name,
          destination: 'dest/$name', expectedAudio: false);
      final folder = Directory('${base.path}/files/dest');
      var edited = false;
      await IOOverrides.runZoned(() async {
        await expectLater(op.commit(policy: replace), throwsStateError);
      }, stat: (path) async {
        final info = FileStat.statSync(path);
        if (path == '${folder.path}/$name' &&
            !edited &&
            folder.listSync().any((entry) =>
                entry.path.startsWith('${folder.path}/.stroom-tmp-'))) {
          edited = true;
          await File('${folder.path}/movie.mov').writeAsBytes(data);
        }
        return info;
      });
      expect(edited, isTrue);
      expect(await store.read(name), data);
      expect(await store.read('dest/$name'), other);
      expect(await store.read('dest/movie.mov'), data);
    });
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
      'wide preflight scans each parent once and commit notices late conflicts',
      () async {
    for (var i = 0; i < 32; i++) {
      await store.write('$i.txt', data);
    }
    final batch = DirectoryPreflight();
    late UnifiedFilePlan first;
    Future<void> prepare() async {
      for (var i = 0; i < 24; i++) {
        final source = '$i.txt';
        await batch.read(() => store.version(source));
        final op = await plan(i.isEven ? copy : delete, source,
            destination: i.isEven ? 'dest/$source' : null, preflight: batch);
        if (i == 0) first = op;
      }
    }

    if (kIsWeb) {
      await prepare();
    } else {
      final io = _CountingIO();
      await IOOverrides.runWithIOOverrides(prepare, io);
      expect(io.scans, {
        p.join(base.path, 'files'): 1,
        p.join(base.path, 'files', 'dest'): 1
      });
    }
    await store.write('dest/0.txt', other);
    await expectLater(first.commit(), conflict);
    expect(await store.read('dest/0.txt'), other);
  });

  test('batch reservations protect companion slots without rescanning keys',
      () async {
    await store.write('a.wav', data);
    await store.write('dest/a.wav', other);
    final keys = _BatchKeys({
      for (var i = 0; i < 10000; i++) directoryPathKey('source/$i'),
      directoryPathKey('DEST'),
      directoryPathKey('dest/a (2).wav.txt'),
    });
    final op = await plan(copy, 'a.wav',
        destination: 'dest/a.wav', protectedKeys: keys);
    expect(op.canReplace, isFalse);
    expect(op.keepBothPath, 'dest/a (3).wav');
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
