import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/utils/directory_store.dart';

class _WindowsStore extends DirectoryStore {
  _WindowsStore(String path, {this.acquire})
      : super.native('texts', documentsPath: path);

  final void Function() Function(String)? acquire;

  @override
  void Function() acquirePublicationGuard(String path) {
    return acquire?.call(path) ?? () {};
  }
}

final class _StablePrimaryStat extends IOOverrides {
  _StablePrimaryStat(this.path, this.original, {this.onStat});
  final void Function(String)? onStat;

  final String path;
  final FileStat original;

  @override
  Future<FileStat> stat(String path) async {
    onStat?.call(path);
    return path == this.path ? original : await super.stat(path);
  }
}

final class _Race extends IOOverrides {
  _Race({this.afterStat, this.afterType, this.afterCopy});
  final void Function(String)? afterStat;
  final void Function(String)? afterType;
  final void Function(File)? afterCopy;

  @override
  Future<FileStat> stat(String path) async {
    final value = await super.stat(path);
    afterStat?.call(path);
    return value;
  }

  @override
  Future<FileSystemEntityType> fseGetType(String path, bool followLinks) async {
    final type = await super.fseGetType(path, followLinks);
    afterType?.call(path);
    return type;
  }

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return afterCopy != null && path.endsWith(p.join('src', 'original.bin'))
        ? _CorruptCopy(file, afterCopy!)
        : file;
  }
}

final class _SwapDuringRead extends IOOverrides {
  _SwapDuringRead(this.replacement);

  final Uint8List replacement;
  bool swapped = false;

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('candidate') ? _SwapOnFirstChunk(file, this) : file;
  }
}

final class _SwapOnFirstChunk implements File {
  _SwapOnFirstChunk(this.file, this.race);
  final File file;
  final _SwapDuringRead race;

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
          ..writeAsBytesSync(race.replacement)
          ..setLastModifiedSync(modified);
      }
      yield chunk;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => file.noSuchMethod(invocation);
}

class _CorruptCopy implements File {
  _CorruptCopy(this.file, this.corrupt);
  final File file;
  final void Function(File) corrupt;
  @override
  Future<File> copy(String path) async {
    final copied = await file.copy(path);
    corrupt(copied);
    return copied;
  }

  @override
  Future<FileStat> stat() => file.stat();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory base;
  late DirectoryStore store;
  late DirectoryStore other;
  final bytes = Uint8List.fromList([1, 2]);
  const dbName = 'stroom_directory_store_test';
  DirectoryStore open() => kIsWeb
      ? DirectoryStore.web('texts', databaseName: dbName)
      : DirectoryStore.native('texts', documentsPath: base.path);

  setUp(() async {
    if (!kIsWeb) base = await Directory.systemTemp.createTemp();
    store = open();
    other = open();
  });
  tearDown(() async {
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase(dbName);
    } else {
      await base.delete(recursive: true);
    }
  });

  if (kIsWeb) {
    test('Web reads media duration from the stored file after move', () async {
      // Two one-second black frames encoded as VP8 in a WebM container.
      final clip = base64Decode(
        'GkXfo59ChoEBQveBAULygQRC84EIQoKEd2VibUKHgQJChYECGFOAZwEAAAAAAAHFEU2bdLpN'
        'u4tTq4QVSalmU6yBoU27i1OrhBZUrmtTrIHGTbuMU6uEElTDZ1OsggETTbuMU6uEHFO7a1Os'
        'ggGv7AEAAAAAAABZAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVSalmoCrX'
        'sYMPQkBNgIRMYXZmV0GETGF2ZkSJiECfQAAAAAAAFlSua8iuAQAAAAAAAD/XgQFzxYgAAAAA'
        'AAAAAZyBACK1nIN1bmSIgQCGhVZfVlA4g4EBI+ODhDuaygDgkLCBELqBEJqBAlWwhFW5gQES'
        'VMNn0HNzzWPAi2PFiAAAAAAAAAABZ8iYRaOHRU5DT0RFUkSHi0xhdmMgbGlidnB4Z8ihRaOI'
        'RFVSQVRJT05Eh5MwMDowMDowMi4wMDAwMDAwMDAAH0O2dcLngQCjo4EAAIAQAgCdASoQABAA'
        'AEcIhYWImYSIAgIADA1gAP7/q1CAo5iBA+gAsQEABRCsABgAMD/0DAAAAP72uQAcU7trkbuP'
        's4EAt4r3gQHxggFo8IED',
      );
      await store.write('first.webm', clip);
      await store.move('first.webm', 'moved.webm');
      expect(await other.webVideoDuration('moved.webm'), 2000);
      await store.write('bad.webm', bytes);
      expect(await store.webVideoDuration('bad.webm'), 0);
    });
  }

  if (!kIsWeb) {
    test(
      'failed publication intent cleans its unjournaled staged payload',
      () async {
        await expectLater(
          store.writeCreatedWithVersion(
            'staged.bin',
            bytes,
            DateTime.now(),
            beforeStage: (stagedPath, targetPath) async {
              throw StateError('journal write failed');
            },
          ),
          throwsStateError,
        );
        final entries = await Directory('${base.path}/texts').list().toList();
        expect(entries.whereType<Directory>(), isEmpty);
      },
    );

    test(
      'created writes do not replace a file published after validation',
      () async {
        final payload = Uint8List.fromList([1, 2]);
        final concurrent = Uint8List.fromList([9, 8]);
        await expectLater(
          store.writeCreatedWithVersion(
            'race.bin',
            payload,
            DateTime.now(),
            afterDestinationCheck: () async {
              await File('${base.path}/texts/race.bin')
                  .writeAsBytes(concurrent);
            },
          ),
          throwsA(anything),
        );
        expect(await other.read('race.bin'), concurrent);
      },
    );
  }

  if (!kIsWeb) {
    for (final conflict in [false, true]) {
      test(
          'native safety conditional delete restores swapped file, conflict=$conflict',
          () async {
        await store.write('a', bytes);
        final path = File((await store.nativePath('a'))!);
        final version = await store.version('a');
        final modified = path.lastModifiedSync();
        final deletion = IOOverrides.runWithIOOverrides(
          () => store.deleteFileIfVersion('a', version),
          _Race(afterStat: (name) {
            if (name == path.path) {
              path.writeAsBytesSync([9]);
            } else if (conflict && name.contains('.stroom-tmp-')) {
              path.writeAsBytesSync([7]);
            }
          }),
        );
        if (conflict) {
          await expectLater(deletion, throwsA(isA<FileSystemException>()));
          expect(path.readAsBytesSync(), [7]);
          final backup = path.parent
              .listSync(recursive: true)
              .whereType<File>()
              .singleWhere((f) => f.path != path.path);
          expect(backup.readAsBytesSync(), [9]);
        } else {
          await deletion;
          expect(path.readAsBytesSync(), [9]);
          path.writeAsBytesSync(bytes);
          path.setLastModifiedSync(modified);
          final restoredVersion = await store.version('a');
          await IOOverrides.runWithIOOverrides(
            () => store.deleteFileIfVersion('a', restoredVersion,
                expectedBytes: bytes),
            _Race(afterStat: (name) {
              if (name.contains('.stroom-tmp-')) {
                File(name)
                  ..writeAsBytesSync([9, 9])
                  ..setLastModifiedSync(modified);
              }
            }),
          );
          expect(path.readAsBytesSync(), [9, 9]);
        }
      });
    }

    test('conditional delete preserves a same-size swap during digest read',
        () async {
      final original = Uint8List.fromList([1, 2, 3, 4]);
      final replacement = Uint8List.fromList([9, 8, 7, 6]);
      final source =
          await File(p.join(base.path, 'download')).writeAsBytes(original);
      final path = File(p.join(base.path, 'texts', 'a'));
      final race = _SwapDuringRead(replacement);
      late Future<void> Function() rollback;

      await IOOverrides.runWithIOOverrides(
        () async {
          await store.importNativeFile(source.path, 'a', () => false,
              onRollback: (cleanup) => rollback = cleanup);
          await rollback();
        },
        race,
      );

      expect(race.swapped, isTrue);
      expect(path.readAsBytesSync(), replacement);
    });

    test('native safety move preserves late writer', () async {
      await store.write('a', bytes);
      final target = File(p.join(base.path, 'texts', 'b'));
      await expectLater(
          IOOverrides.runWithIOOverrides(
            () => store.move('a', 'b'),
            _Race(afterType: (path) {
              if (path == target.path) target.writeAsBytesSync([9]);
            }),
          ),
          throwsA(isA<FileSystemException>()));
      expect(target.readAsBytesSync(), [9]);
      expect(await store.read('a'), bytes);
    });

    for (final family in [false, true]) {
      test('native safety rejects corrupted staged tree, family=$family',
          () async {
        store = DirectoryStore.native('files', documentsPath: base.path);
        await store.createFolder('src');
        await store.write('src/original.bin', bytes);
        final plan = await store
            .planMutation('src', 'dst', copy: true, protectedSources: {});
        await expectLater(
            IOOverrides.runWithIOOverrides(
              () async {
                if (family) {
                  await plan.commit(replace: false);
                } else {
                  await store.copy('src', 'dst');
                }
              },
              _Race(afterCopy: (file) {
                if (family) {
                  File(p.join(file.parent.path, 'extra')).createSync();
                } else {
                  file.writeAsBytesSync([9]);
                }
              }),
            ),
            throwsA(isA<DirectoryEntryUnavailable>()));
        expect(
            Directory(p.join(base.path, 'files', 'dst')).existsSync(), isFalse);
      });
    }

    test('ordinary native publication consumes staging without hard links',
        () async {
      var checked = false;
      store = _WindowsStore(base.path,
          acquire: (path) => () {
                final temp =
                    File(path).parent.listSync().whereType<Directory>().single;
                expect(temp.listSync(), isEmpty);
                checked = true;
              });
      await store.write('a.wav', bytes);
      await store.writeCreatedWithVersion('a.wav.txt', bytes, DateTime.now(),
          expected: (source: 'a.wav', version: await store.version('a.wav')),
          expectedBytes: bytes);
      expect(checked, isTrue);
      await store.copy('a.wav', 'copy.wav');
      await store.importNativeFile(
          (await store.nativePath('copy.wav'))!, 'import.wav', () => false);
      await store.write('import.wav', Uint8List(3), replace: true);
      expect(await store.read('import.wav'), Uint8List(3));
    });

    test('native safety committed companion survives release failure',
        () async {
      store = _WindowsStore(base.path,
          acquire: (path) => () {
                // Simulate a failed temp cleanup as well as a failed handle close.
                File(path)
                    .parent
                    .listSync()
                    .whereType<Directory>()
                    .single
                    .deleteSync(recursive: true);
                throw const FileSystemException('close');
              });
      await store.write('a.wav', bytes);
      await store.writeCreatedWithVersion('a.wav.txt', bytes, DateTime.now(),
          expected: (source: 'a.wav', version: await store.version('a.wav')),
          expectedBytes: bytes);
      expect(await store.read('a.wav.txt'), bytes);
    });

    test('native safety scan skips file disappearing before stat', () async {
      await store.write('a', bytes);
      await store.write('b', bytes);
      final file = File((await store.nativePath('a'))!);
      final snapshot = await IOOverrides.runWithIOOverrides(
        () => store.scanFiles(),
        _StablePrimaryStat('', file.statSync(), onStat: (path) {
          if (path == file.path) file.deleteSync();
        }),
      );
      expect(snapshot.keys, ['b']);
    });

    test('native import preserves an intervening destination', () async {
      final source = await File('${base.path}/download').writeAsBytes(bytes);
      final destination = File('${base.path}/texts/movie.mp4');
      await expectLater(
        store.importNativeFile(source.path, 'movie.mp4', () {
          if (!destination.existsSync()) destination.writeAsBytesSync([7]);
          return false;
        }),
        throwsA(isA<DirectoryConflict>()),
      );
      expect(await destination.readAsBytes(), [7]);
    });

    test('source edit rejects companion changes during primary verification',
        () async {
      final primary = Uint8List.fromList([1, 2, 3]);
      final originalText = Uint8List.fromList([65]);
      await store.write('track.wav', primary);
      await store.write('track.wav.txt', originalText);
      final primaryPath = File('${base.path}/texts/track.wav');
      final textPath = File('${base.path}/texts/track.wav.txt');

      await expectLater(
        store.edit(
          'track.wav.txt',
          Uint8List.fromList([66]),
          source: 'track.wav.txt',
          before: await store.version('track.wav.txt'),
          prepare: (_) async {},
          expectedBytes: originalText,
          guardPath: 'track.wav',
          guardVersion: await store.version('track.wav'),
          guardFingerprint: await store.fingerprint('track.wav'),
          afterPrimaryGuardCheck: () async {
            await textPath.writeAsBytes([67]);
          },
        ),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      expect(await primaryPath.readAsBytes(), primary);
      expect(await textPath.readAsBytes(), [67]);
    });

    test('source edit rejects primary replacement after fingerprint check',
        () async {
      final primary = Uint8List.fromList([1, 2, 3]);
      final originalText = Uint8List.fromList([65]);
      await store.write('track.wav', primary);
      await store.write('track.wav.txt', originalText);
      final primaryPath = File('${base.path}/texts/track.wav');
      final textPath = File('${base.path}/texts/track.wav.txt');

      await expectLater(
        store.edit(
          'track.wav.txt',
          Uint8List.fromList([66]),
          source: 'track.wav.txt',
          before: await store.version('track.wav.txt'),
          prepare: (_) async {},
          expectedBytes: originalText,
          guardPath: 'track.wav',
          guardVersion: await store.version('track.wav'),
          guardFingerprint: await store.fingerprint('track.wav'),
          afterPrimaryGuardCheck: () async {
            await primaryPath.writeAsBytes([4, 5, 6, 7]);
          },
        ),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      expect(await primaryPath.readAsBytes(), [4, 5, 6, 7]);
      expect(await textPath.readAsBytes(), originalText);
    });

    test(
        'Windows protects the primary during the last companion check through rename',
        () async {
      final primary = File(p.join(base.path, 'texts', 'track.wav'));
      final text = File('${primary.path}.txt');
      var held = false;
      var releases = 0;
      store = _WindowsStore(base.path, acquire: (path) {
        expect(path, primary.path);
        held = true;
        return () {
          held = false;
          releases++;
          expect(text.readAsBytesSync(), releases == 1 ? [65] : [66]);
        };
      });
      await store.write('track.wav', bytes);
      await store.writeCreatedWithVersion(
        'track.wav.txt',
        Uint8List.fromList([65]),
        DateTime.now(),
        expected: (
          source: 'track.wav',
          version: await store.version('track.wav')
        ),
        expectedBytes: bytes,
      );
      expect(releases, 1);
      expect(held, isFalse);
      final original = await primary.stat();
      var checks = 0;
      var attempted = false;
      await IOOverrides.runWithIOOverrides(
        () async => store.edit(
          'track.wav.txt',
          Uint8List.fromList([66]),
          source: 'track.wav.txt',
          before: await store.version('track.wav.txt'),
          prepare: (_) async {},
          expectedBytes: Uint8List.fromList([65]),
          guardPath: 'track.wav',
          guardVersion: await store.version('track.wav'),
          guardFingerprint: await store.fingerprint('track.wav'),
          afterPrimaryGuardCheck: () async {
            checks++;
          },
        ),
        _StablePrimaryStat(primary.path, original, onStat: (path) {
          if (checks != 2 || path != text.path || attempted) return;
          attempted = true;
          if (!held) {
            primary.writeAsBytesSync([3, 4]);
            primary.setLastModifiedSync(original.modified);
          }
        }),
      );
      expect(attempted, isTrue);
      expect(await primary.readAsBytes(), bytes);
      expect(releases, 2);
      expect(held, isFalse);
    });

    test('Windows refuses publication when the primary cannot be protected',
        () async {
      store = _WindowsStore(base.path,
          acquire: (_) => throw const FileSystemException('busy'));
      await store.write('track.wav', bytes);
      await store.write('track.wav.txt', bytes);
      await expectLater(
          store.edit(
            'track.wav.txt',
            Uint8List.fromList([66]),
            source: 'track.wav.txt',
            before: await store.version('track.wav.txt'),
            prepare: (_) async {},
            expectedBytes: bytes,
            guardPath: 'track.wav',
            guardVersion: await store.version('track.wav'),
            guardBytes: bytes,
          ),
          throwsA(isA<FileSystemException>()));
      expect(await store.read('track.wav.txt'), bytes);
    });

    test('Windows sharing denies writes and deletion until release', () async {
      await store.write('track.wav', bytes);
      final primary = File(p.join(base.path, 'texts', 'track.wav'));
      final release = store.acquirePublicationGuard(primary.path)!;
      try {
        expect(await primary.readAsBytes(), bytes);
        await expectLater(
            primary.writeAsBytes([3, 4]), throwsA(isA<FileSystemException>()));
        await expectLater(
            primary.delete(), throwsA(isA<FileSystemException>()));
      } finally {
        release();
      }
      await primary.writeAsBytes([3, 4]);
      await primary.delete();
    }, skip: !Platform.isWindows);

    test('Windows rejects a same-version primary edit before publication',
        () async {
      store = _WindowsStore(base.path, acquire: (path) {
        final primary = File(path);
        final modified = primary.lastModifiedSync();
        primary.writeAsBytesSync([3, 4]);
        primary.setLastModifiedSync(modified);
        return () {};
      });
      final originalText = Uint8List.fromList([65]);
      await store.write('track.wav', bytes);
      await store.write('track.wav.txt', originalText);
      final primary = File(p.join(base.path, 'texts', 'track.wav'));
      await primary.setLastModified(DateTime.utc(2024));
      final original = await primary.stat();
      final version = await store.version('track.wav');
      final fingerprint = await store.fingerprint('track.wav');
      final before = await store.version('track.wav.txt');

      // Model Windows creation time even on hosts where ctime changes.
      await expectLater(
        IOOverrides.runWithIOOverrides(
          () => store.edit(
            'track.wav.txt',
            Uint8List.fromList([66]),
            source: 'track.wav.txt',
            before: before,
            prepare: (_) async {},
            expectedBytes: originalText,
            guardPath: 'track.wav',
            guardVersion: version,
            guardFingerprint: fingerprint,
          ),
          _StablePrimaryStat(primary.path, original),
        ),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      expect(await store.version('track.wav'), version);
      expect(await primary.readAsBytes(), [3, 4]);
      expect(await store.read('track.wav.txt'), originalText);
    });

    test('Windows preserves companion edits during the final guard recheck',
        () async {
      final text = File('${base.path}/texts/track.wav.txt');
      var releases = 0;
      store = _WindowsStore(base.path, acquire: (_) {
        text.writeAsBytesSync([67]);
        return () {
          releases++;
        };
      });
      final originalText = Uint8List.fromList([65]);
      await store.write('track.wav', bytes);
      await store.write('track.wav.txt', originalText);
      await expectLater(
        store.edit(
          'track.wav.txt',
          Uint8List.fromList([66]),
          source: 'track.wav.txt',
          before: await store.version('track.wav.txt'),
          prepare: (_) async {},
          expectedBytes: originalText,
          guardPath: 'track.wav',
          guardVersion: await store.version('track.wav'),
          guardFingerprint: await store.fingerprint('track.wav'),
        ),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      expect(await text.readAsBytes(), [67]);
      expect(releases, 1);
    });

    test('renamed edit preserves an intervening destination', () async {
      await store.write('old.txt', bytes);
      await expectLater(
        store.edit(
          'new.txt',
          Uint8List(6),
          source: 'old.txt',
          before: await store.version('old.txt'),
          prepare: (_) async {
            await File('${base.path}/texts/new.txt').writeAsBytes([9]);
          },
        ),
        throwsA(isA<DirectoryConflict>()),
      );
      expect(await store.read('new.txt'), [9]);
      expect(await store.read('old.txt'), bytes);
    });
  }

  test('rejects unsafe paths before creating anything', () async {
    for (final name in [
      '',
      '/x',
      '../x',
      'a/./b',
      'a//b',
      'C:/x',
      r'a\b',
      'NUL.txt',
      'aux .txt',
      'x.',
      'a ',
      'x:y',
      'a\x00',
      'a/',
      'COM².wav',
    ]) {
      await expectLater(
        store.write(name, bytes),
        throwsArgumentError,
        reason: name,
      );
    }
    expect(await store.list(), isEmpty);
    expect(() => DirectoryStore.web('../texts'), throwsArgumentError);
  });

  test(
    'concurrent additions keep all bytes and number before extension',
    () async {
      final names = await Future.wait([
        store.write('a.tar.gz', bytes),
        other.write('a.tar.gz', Uint8List(0)),
        store.write('a.tar.gz', Uint8List(1)),
      ]);
      expect(
        names,
        unorderedEquals(['a.tar.gz', 'a.tar (2).gz', 'a.tar (3).gz']),
      );
      for (final (i, name) in names.indexed) {
        expect(await other.read(name), [bytes, Uint8List(0), Uint8List(1)][i]);
      }
      expect(await store.write('A.TAR.GZ', bytes), 'A.TAR (4).GZ');
      await store.write('ß.txt', bytes);
      expect(await store.write('ẞ.txt', bytes), 'ẞ (2).txt');
      await expectLater(
        store.move('a.tar.gz', 'ẞ.txt'),
        throwsA(isA<DirectoryConflict>()),
      );
      final long = '${'长' * 83}.txt';
      await store.write(long, bytes);
      expect(await store.write(long, bytes), '${'长' * 82} (2).txt');
      final hugeExtension = 'a.${'x' * 253}';
      await store.write(hugeExtension, bytes);
      expect(await store.write(hugeExtension, bytes), 'a (2).${'x' * 249}');
      final padded = 'b.${'x' * 248} abcd';
      await store.write(padded, bytes);
      expect(await store.write(padded, bytes), 'b (2).${'x' * 248}');
    },
  );

  test('move refuses conflicts, wrong-case parents and cycles', () async {
    await store.createFolder('A');
    await store.write('A/x', bytes);
    await store.write('b', bytes);
    await expectLater(
      store.move('b', 'A/X'),
      throwsA(isA<DirectoryConflict>()),
    );
    await expectLater(store.write('a/x', bytes), throwsStateError);
    await expectLater(
      store.write('A/X', Uint8List(0), replace: true),
      throwsStateError,
    );
    await expectLater(store.delete('A/X'), throwsStateError);
    expect(await store.read('A/x'), bytes);
    await expectLater(store.move('A', 'A/sub'), throwsArgumentError);
    await expectLater(store.copy('A', 'A/copy'), throwsArgumentError);
    expect(await store.read('b'), bytes);
  });

  test(
    'empty directories survive copy and move, copies own their bytes',
    () async {
      await store.createFolder('书');
      await store.createFolder('书/empty');
      final view = Uint8List.sublistView(
        Uint8List.fromList([0, 1, 2, 3]),
        1,
        3,
      );
      await store.write('书/文.txt', view);
      expect((await store.read('书/文.txt')).buffer.lengthInBytes, bytes.length);
      final copy = await store.copy('书', '书');
      expect(copy, '书 (2)');
      await store.move(copy, 'new');
      await store.write('书/文.txt', Uint8List(1), replace: true);
      expect(await other.read('new/文.txt'), bytes);
      expect(await store.read('书/文.txt'), [0]);
      await store.delete('书');
      expect((await store.list()).single.path, 'new');
      expect(
        (await store.list('new')).where((e) => e.isFolder).single.path,
        'new/empty',
      );
      expect(await store.list('new/empty'), isEmpty);
      if (kIsWeb) expect(await store.nativePath('new/文.txt'), isNull);
    },
  );

  group('disk', () {
    test('read-only listing does not create a missing storage root', () async {
      final root = Directory('${base.path}/attachments');
      final missingRoot = DirectoryStore.native(
        'attachments',
        documentsPath: base.path,
      );

      expect(await missingRoot.list(), isEmpty);
      expect(await root.exists(), isFalse);
      await expectLater(
        missingRoot.read('missing.jpg'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      expect(await root.exists(), isFalse);
    });

    test(
      'never follows links through a parent, leaf or storage root',
      () async {
        final outside = await Directory('${base.path}/outside').create();
        final victim = await File('${outside.path}/file').writeAsBytes(bytes);
        final root = '${base.path}/texts';
        await Link(root).create(outside.path);
        await expectLater(store.list(), throwsStateError);
        await Link(root).delete();
        await Directory(root).create();
        await Link('$root/leaf').create(victim.path);
        await Link('$root/dir').create(outside.path);
        expect(await store.list(), isEmpty);
        await expectLater(store.nativePath('leaf'), throwsStateError);
        await expectLater(store.read('dir/file'), throwsStateError);
        await expectLater(store.delete('dir/file'), throwsStateError);
        await expectLater(
          store.write('leaf', Uint8List(0), replace: true),
          throwsStateError,
        );
        expect(await victim.readAsBytes(), bytes);
      },
    );

    test(
      'rescans external files and atomically publishes replacements',
      () async {
        await store.list();
        await Directory('${base.path}/texts').create(recursive: true);
        final path = '${base.path}/texts/a.txt';
        await File(path).writeAsBytes(bytes);
        expect((await store.list()).single.path, 'a.txt');
        expect(await store.nativePath('a.txt'), path);
        final large = Uint8List(1024 * 1024);
        final write = store.write('a.txt', large, replace: true);
        for (var i = 0; i < 10; i++) {
          expect(await File(path).length(), anyOf(bytes.length, large.length));
        }
        await write;
        expect(await File(path).length(), large.length);
        expect(await File(path).parent.list().length, 1);
      },
    );

    test(
      'copy with an unsafe descendant leaves no partially published tree',
      () async {
        await store.createFolder('a');
        await store.write('a/file', bytes);
        final abandoned = await Directory(
          '${base.path}/texts/a/.stroom-tmp-abcd',
        ).create();
        await File('${abandoned.path}/payload').writeAsBytes(bytes);
        await store.copy('a', 'recovered');
        expect((await store.list('recovered')).single.path, 'recovered/file');
        await store.delete('recovered');
        await Link('${base.path}/texts/a/link').create(base.path);
        await expectLater(store.copy('a', 'b'), throwsStateError);
        expect((await store.list()).single.path, 'a');
        expect(await store.read('a/file'), bytes);
      },
    );
  }, skip: kIsWeb || Platform.isWindows);
}
