import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:path/path.dart' as p;
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/catcatch/models/media_kind.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/directory_file_kind.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';

class _FailingRecordDirectoryStore extends DirectoryStore {
  // DirectoryStore requires its named native constructor here.
  // ignore: use_super_parameters
  _FailingRecordDirectoryStore(
    String root, {
    required String documentsPath,
    required this.failPath,
    required this.recordStatStarted,
    required this.resumeRecordStatFailure,
  }) : super.native(root, documentsPath: documentsPath);

  final String failPath;
  final Completer<void> recordStatStarted;
  final Completer<void> resumeRecordStatFailure;
  bool _failRecordStat = false;

  @override
  Future<({String path, String version})> writeAvailableWithVersion(
    String path,
    Uint8List bytes,
    DateTime modified, {
    bool reserveCompanion = false,
  }) async {
    final written = await super.writeAvailableWithVersion(path, bytes, modified,
        reserveCompanion: reserveCompanion);
    if (written.path == failPath) _failRecordStat = true;
    return written;
  }

  @override
  Future<DirectoryFileStat> stat(String path) async {
    if (_failRecordStat && path == failPath) {
      _failRecordStat = false;
      recordStatStarted.complete();
      await resumeRecordStatFailure.future;
      throw DirectoryEntryUnavailable(path);
    }
    return super.stat(path);
  }
}

class _SyntheticMediaStore extends DirectoryStore {
  _SyntheticMediaStore(String base, {String root = 'files'})
      : super.native(root, documentsPath: base);

  @override
  bool get canReuseNativeProbes => true;

  @override
  Future<String?> nativePath(String path) async => 'synthetic/$path';

  @override
  Future<String> nativeProbeVersion(String nativePath) async => '1:1:1';
}

void main() {
  late Directory base;

  setUp(() async {
    if (!kIsWeb) base = await Directory.systemTemp.createTemp();
    DirectoryMode.enabled = true;
    DirectoryMode.unified = true;
    DirectoryMode.open = (root) => kIsWeb
        ? DirectoryStore.web(root, databaseName: 'unified_projection_test')
        : DirectoryStore.native(root, documentsPath: base.path);
  });

  tearDown(() async {
    DirectoryLibrary.audioProbeOverrideForTesting = null;
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
    DirectoryMode.open = null;
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase('unified_projection_test');
    } else {
      await base.delete(recursive: true);
    }
  });

  test('ambiguous media probes reuse only matching file versions', () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return CatCatchMediaKind.audio;
    };

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi', 'ordinary.txt'],
      ),
      {'clip.avi'},
    );
    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi', 'ordinary.txt'],
      ),
      {'clip.avi'},
    );
    expect(probes, Platform.isWindows ? 2 : 1);
    await store.write('note.txt', Uint8List.fromList([1]));
    final move = await store.planMutation('note.txt', 'other.txt',
        copy: false, protectedSources: const {});
    await move.commit(replace: false);
    await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store, ['clip.avi']);
    expect(probes, Platform.isWindows ? 3 : 1);

    await store.write('clip.avi', Uint8List.fromList([1, 2]), replace: true);
    await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      ['clip.avi'],
    );
    expect(probes, Platform.isWindows ? 4 : 2);
  }, skip: kIsWeb);

  test('external writes invalidate same-version media probes', () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    final nativePath = (await store.nativePath('clip.avi'))!;
    final originalModified = (await store.stat('clip.avi')).modified;
    final originalVersion = await store.version('clip.avi');
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return probes == 1 ? CatCatchMediaKind.audio : CatCatchMediaKind.video;
    };

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      {'clip.avi'},
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await File(nativePath).writeAsBytes([2]);
    await File(nativePath).setLastModified(originalModified);
    expect(await store.version('clip.avi'), originalVersion);

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      isEmpty,
    );
    expect(probes, 2);
  }, skip: kIsWeb);

  test('direct store writes invalidate same-version media probes', () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    final nativePath = (await store.nativePath('clip.avi'))!;
    final originalModified = (await store.stat('clip.avi')).modified;
    final originalVersion = await store.version('clip.avi');
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return probes == 1 ? CatCatchMediaKind.audio : CatCatchMediaKind.video;
    };

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      {'clip.avi'},
    );
    await store.write('clip.avi', Uint8List.fromList([2]), replace: true);
    await File(nativePath).setLastModified(originalModified);
    expect(await store.version('clip.avi'), originalVersion);

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      isEmpty,
    );
    expect(probes, 2);
  }, skip: kIsWeb);

  test('failed ambiguous media probes are retried instead of cached', () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      if (probes == 1) throw const FileSystemException('probe failed');
      return CatCatchMediaKind.audio;
    };

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      isEmpty,
    );
    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      {'clip.avi'},
    );
    expect(probes, 2);
  }, skip: kIsWeb);

  test('unrecognized media probes are retried instead of cached', () async {
    final store = _SyntheticMediaStore(base.path);
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return probes == 1 ? CatCatchMediaKind.other : CatCatchMediaKind.audio;
    };

    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['uncertain.avi'],
      ),
      isEmpty,
    );
    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['uncertain.avi'],
      ),
      {'uncertain.avi'},
    );
    expect(probes, 2);
  }, skip: kIsWeb);

  test('in-place media replacement invalidates a same-version probe', () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    final nativePath = (await store.nativePath('clip.avi'))!;
    final originalModified = (await store.stat('clip.avi')).modified;
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return CatCatchMediaKind.audio;
    };

    await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      ['clip.avi'],
    );
    final originalVersion = await store.version('clip.avi');

    await FileManifest.library.replace(
      'clip.avi',
      '',
      'clip',
      'avi',
      Uint8List.fromList([2]),
    );
    await File(nativePath).setLastModified(originalModified);
    expect(await store.version('clip.avi'), originalVersion);

    await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      ['clip.avi'],
    );

    expect(probes, 2);
  }, skip: kIsWeb);

  test('in-flight media probe cannot repopulate cache after replacement',
      () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    final nativePath = (await store.nativePath('clip.avi'))!;
    final originalModified = (await store.stat('clip.avi')).modified;
    final originalVersion = await store.version('clip.avi');
    final probeStarted = Completer<void>();
    final firstProbe = Completer<CatCatchMediaKind>();
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) {
      probes++;
      if (probes == 1) {
        probeStarted.complete();
        return firstProbe.future;
      }
      return Future.value(CatCatchMediaKind.video);
    };

    final inFlight = DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      ['clip.avi'],
    );
    await probeStarted.future;
    await FileManifest.library.replace(
      'clip.avi',
      '',
      'clip',
      'avi',
      Uint8List.fromList([2]),
    );
    await File(nativePath).setLastModified(originalModified);
    expect(await store.version('clip.avi'), originalVersion);

    firstProbe.complete(CatCatchMediaKind.audio);
    expect(await inFlight, isEmpty);
    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      isEmpty,
    );
    expect(probes, 2);
  }, skip: kIsWeb);

  test('save cleanup invalidates probes that started after the write',
      () async {
    final store = DirectoryStore.native('files', documentsPath: base.path);
    final recordStatStarted = Completer<void>();
    final resumeRecordStatFailure = Completer<void>();
    DirectoryMode.open = (root) => _FailingRecordDirectoryStore(
          root,
          documentsPath: base.path,
          failPath: 'clip.avi',
          recordStatStarted: recordStatStarted,
          resumeRecordStatFailure: resumeRecordStatFailure,
        );
    final probeStarted = Completer<void>();
    final firstProbe = Completer<CatCatchMediaKind>();
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) {
      probes++;
      if (probes == 1) {
        probeStarted.complete();
        return firstProbe.future;
      }
      return Future.value(CatCatchMediaKind.video);
    };

    final failedSave = FileManifest.library.save(
      '',
      'clip',
      'avi',
      Uint8List.fromList([2]),
    );
    await recordStatStarted.future;
    final originalModified = (await store.stat('clip.avi')).modified;
    final originalVersion = await store.version('clip.avi');
    final inFlight = DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      ['clip.avi'],
    );
    await probeStarted.future;
    resumeRecordStatFailure.complete();
    await expectLater(failedSave, throwsA(isA<DirectoryEntryUnavailable>()));
    await store.writeCreatedWithVersion(
      'clip.avi',
      Uint8List.fromList([3]),
      originalModified,
    );

    firstProbe.complete(CatCatchMediaKind.audio);
    expect(await inFlight, isEmpty);
    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      isEmpty,
    );
    expect(await store.version('clip.avi'), originalVersion);
    expect(probes, 2);
  }, skip: kIsWeb);

  test('failed directory changes invalidate probes after rollback', () async {
    final store = await DirectoryMode.store('files');
    await store.write('clip.avi', Uint8List.fromList([1]));
    final originalModified = (await store.stat('clip.avi')).modified;
    final originalVersion = await store.version('clip.avi');
    final temporaryMediaWritten = Completer<void>();
    final resumeRollback = Completer<void>();
    final probeStarted = Completer<void>();
    final firstProbe = Completer<CatCatchMediaKind>();
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) {
      probes++;
      if (probes == 1) {
        probeStarted.complete();
        return firstProbe.future;
      }
      return Future.value(CatCatchMediaKind.video);
    };

    final failedChange = DirectoryMode.change(
      'files',
      'clip.avi',
      'clip.avi',
      () async {
        await store.write('clip.avi', Uint8List.fromList([2]), replace: true);
        temporaryMediaWritten.complete();
        await resumeRollback.future;
        await store.delete('clip.avi', fileOnly: true);
        await store.writeCreatedWithVersion(
          'clip.avi',
          Uint8List.fromList([1]),
          originalModified,
        );
        throw StateError('simulated publication rollback');
      },
    );
    await temporaryMediaWritten.future;
    final inFlight = DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      ['clip.avi'],
    );
    await probeStarted.future;
    resumeRollback.complete();
    await expectLater(failedChange, throwsA(isA<StateError>()));
    expect(await store.version('clip.avi'), originalVersion);

    firstProbe.complete(CatCatchMediaKind.audio);
    expect(await inFlight, isEmpty);
    expect(
      await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        ['clip.avi'],
      ),
      isEmpty,
    );
    expect(probes, 2);
  }, skip: kIsWeb);

  test(
    'typed libraries share files while filtering records by extension',
    () async {
      final files = await DirectoryMode.store('files');
      await files.write('photo.png', Uint8List.fromList([1]));
      await files.write('indexed.wbmp', Uint8List.fromList([16]));
      await files.write('clip.mp4', Uint8List.fromList([2]));
      await files.write('screen.flv', Uint8List.fromList([11]));
      await files.write('voice.wav', Uint8List.fromList([3]));
      await files.write('voice.pcm', Uint8List.fromList([8]));
      await files.write('voice.aiff', Uint8List.fromList([12]));
      await files.write('narration.weba', Uint8List.fromList([9]));
      await files.write('notes.txt', Uint8List.fromList([4]));
      await files.write('captions.srt', Uint8List.fromList([17]));
      await files.write('config.json', Uint8List.fromList([13]));
      await files.write('readme.go', Uint8List.fromList([14]));
      await files.write('notes.makefile', Uint8List.fromList([18]));
      await files.write('component.astro', Uint8List.fromList([15]));
      await files.write('unknown.bin', Uint8List.fromList([5]));
      await files.write('voice.wav.txt', Uint8List.fromList([6]));
      await files.write('voice.pcm.txt', Uint8List.fromList([10]));
      await files.write('orphan.wav.txt', Uint8List.fromList([7]));

      expect(
        (await ImageManifest.library.records()).map((r) => r.id),
        unorderedEquals(['photo.png', 'indexed.wbmp']),
      );
      expect(
        (await VideoManifest.library.records()).map((r) => r.id),
        unorderedEquals(['clip.mp4', 'screen.flv']),
      );
      expect(
        (await FileManifest.library.records()).map((r) => r.id),
        unorderedEquals([
          'voice.wav',
          'voice.pcm',
          'voice.aiff',
          'narration.weba',
        ]),
      );
      expect(
        (await TextManifest.library.records()).map((r) => r.id),
        unorderedEquals([
          'notes.txt',
          'captions.srt',
          'config.json',
          'readme.go',
          'notes.makefile',
          'component.astro',
          'orphan.wav.txt',
        ]),
      );
      expect(
        (await files.scanFiles()).keys,
        containsAll(['unknown.bin', 'photo.png']),
      );
      expect(
        (await DirectoryLibrary<TextRecord>(
          'files',
          TextRecord.fromMap,
        ).records())
            .map((record) => record.id),
        containsAll(['unknown.bin', 'voice.wav.txt']),
      );
    },
  );

  test('ambiguous CatCatch containers use saved tracks in typed projections',
      () async {
    final files = await DirectoryMode.store('files');
    const audioFixtures = {
      'audio.avi': 'audio_only.avi',
      'audio.flv': 'audio_only.flv',
      'audio.mov': 'audio_only.mov',
      'audio.mpeg': 'audio_only.mpg',
      'audio.mpg': 'audio_only.mpg',
    };
    const videoFixtures = {
      'video.avi': 'video_only.avi',
      'video.flv': 'video_only.flv',
      'video.mov': 'video_only.mov',
      'video.mpeg': 'video_only.mpeg',
      'video.mpg': 'video_only.mpeg',
    };
    if (!kIsWeb) {
      for (final entry in {...audioFixtures, ...videoFixtures}.entries) {
        final fixture =
            await File('tests/fixtures/catcatch/${entry.value}').readAsBytes();
        await files.write(entry.key, Uint8List.fromList(fixture));
      }
    } else {
      for (final path in [...audioFixtures.keys, ...videoFixtures.keys]) {
        await files.write(path, Uint8List.fromList([1, 2, 3]));
      }
    }

    final audioPaths = (await FileManifest.library.records())
        .map((record) => record.id)
        .toSet();
    final videoPaths = (await VideoManifest.library.records())
        .map((record) => record.id)
        .toSet();
    if (kIsWeb) {
      expect(audioPaths, isEmpty);
      expect(videoPaths,
          containsAll([...audioFixtures.keys, ...videoFixtures.keys]));
    } else {
      expect(audioPaths, containsAll(audioFixtures.keys));
      expect(audioPaths.intersection(videoFixtures.keys.toSet()), isEmpty);
      expect(videoPaths, containsAll(videoFixtures.keys));
      expect(videoPaths.intersection(audioFixtures.keys.toSet()), isEmpty);
    }
  });

  test('audio-only overrides move ambiguous suffixes out of video filters', () {
    const audioOnlyPaths = {'audio-only.avi'};
    expect(
      DirectoryFileKindClassifier.matches(
        'audio-only.avi',
        DirectoryFileKind.audio,
        audioPaths: audioOnlyPaths,
      ),
      isTrue,
    );
    expect(
      DirectoryFileKindClassifier.matches(
        'audio-only.avi',
        DirectoryFileKind.video,
        audioPaths: audioOnlyPaths,
      ),
      isFalse,
    );
    expect(
      DirectoryFileKindClassifier.matches(
        'video-only.avi',
        DirectoryFileKind.video,
        audioPaths: audioOnlyPaths,
      ),
      isTrue,
    );
  });

  test('typed deletion keeps audio-only companions with their media', () async {
    if (kIsWeb) return;
    final files = await DirectoryMode.store('files');
    final fixture =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    await files.write('audio.avi', Uint8List.fromList(fixture));
    await files.write('audio.avi.txt', Uint8List.fromList([65]));
    await files.createFolder('folder');
    await files.write('folder/audio.avi', Uint8List.fromList(fixture));
    await files.write('folder/audio.avi.txt', Uint8List.fromList([66]));
    await files.write('folder/notes.txt', Uint8List.fromList([67]));

    await expectLater(
      TextManifest.library.delete('audio.avi.txt'),
      throwsStateError,
    );
    expect(
      (await TextManifest.library.records()).map((record) => record.id),
      isNot(contains('audio.avi.txt')),
    );

    await TextManifest.library.delete('folder', folder: true);
    expect(await files.read('folder/audio.avi'), isNotNull);
    expect(await files.read('folder/audio.avi.txt'), [66]);
    expect((await files.scanFiles()).containsKey('folder/notes.txt'), isFalse);

    await FileManifest.library.delete('audio.avi');
    final remaining = await files.scanFiles();
    expect(remaining.containsKey('audio.avi'), isFalse);
    expect(remaining.containsKey('audio.avi.txt'), isFalse);
  });

  test('video deletion preserves audio-only containers and companions',
      () async {
    if (kIsWeb) return;
    final files = await DirectoryMode.store('files');
    final audio =
        await File('tests/fixtures/catcatch/audio_only.avi').readAsBytes();
    final video =
        await File('tests/fixtures/catcatch/video_only.avi').readAsBytes();
    await files.write('audio.avi', Uint8List.fromList(audio));
    await files.write('audio.avi.txt', Uint8List.fromList([65]));

    await expectLater(
      VideoManifest.library.delete('audio.avi'),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(await files.read('audio.avi'), isNotEmpty);
    expect(await files.read('audio.avi.txt'), [65]);

    await files.createFolder('folder');
    await files.write('folder/audio.avi', Uint8List.fromList(audio));
    await files.write('folder/audio.avi.txt', Uint8List.fromList([66]));
    await files.write('folder/video.avi', Uint8List.fromList(video));
    await VideoManifest.library.delete('folder', folder: true);

    expect(await files.read('folder/audio.avi'), isNotEmpty);
    expect(await files.read('folder/audio.avi.txt'), [66]);
    expect(
      (await files.scanFiles()).containsKey('folder/video.avi'),
      isFalse,
    );
  });

  test(
    'typed folder deletion preserves files from other projections',
    () async {
      final files = await DirectoryMode.store('files');
      await files.createFolder('shared', exact: true);
      await files.write('shared/photo.png', Uint8List.fromList([1]));
      await files.write('shared/notes.txt', Uint8List.fromList([2]));
      await files.write('shared/unknown.bin', Uint8List.fromList([3]));
      await files.write('shared/voice.pcm', Uint8List.fromList([4]));
      await files.write('shared/voice.pcm.txt', Uint8List.fromList([5]));
      await files.write('shared/clip.mp4', Uint8List.fromList([6]));

      await ImageManifest.library.delete('shared', folder: true);

      expect(await files.read('shared/notes.txt'), Uint8List.fromList([2]));
      expect(await files.read('shared/unknown.bin'), Uint8List.fromList([3]));
      await expectLater(
        ImageManifest.library.delete('shared/clip.mp4'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      await TextManifest.library.delete('shared', folder: true);
      expect(await files.read('shared/voice.pcm'), Uint8List.fromList([4]));
      expect(await files.read('shared/voice.pcm.txt'), Uint8List.fromList([5]));
      await expectLater(
        TextManifest.library.delete('shared/voice.pcm.txt'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
      await FileManifest.library.delete('shared', folder: true);
      expect(await files.read('shared/clip.mp4'), Uint8List.fromList([6]));
      await expectLater(
        files.read('shared/photo.png'),
        throwsA(isA<DirectoryEntryUnavailable>()),
      );
    },
  );

  test(
      'logical roots share files, attachments stay separate, and raw stores remain available',
      () async {
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);
    expect((await DirectoryMode.store('pictures')).root, 'files');
    expect((await DirectoryMode.store('attachments')).root, 'attachments');
    expect((await DirectoryMode.rawStore('pictures')).root, 'pictures');

    await DirectoryMode.change('pictures', 'old.png', 'new.png', () async {});
    expect(changes.single.root, 'files');
  });

  test('same-path content edits notify visible library views', () async {
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);

    await DirectoryMode.change('texts', 'notes.txt', 'notes.txt', () async {});

    expect(changes, [(root: 'files', from: 'notes.txt', to: 'notes.txt')]);
  });

  test('failed directory changes preserve the original exception', () async {
    await expectLater(
      DirectoryMode.change('texts', 'source.txt', 'target.txt', () async {
        throw StateError('write failed');
      }),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'write failed',
        ),
      ),
    );
    expect(DirectoryMode.activeChange, isNull);
  });

  test(
    'published writes notify views when the output path is not known',
    () async {
      final changes = <DirectoryChange>[];
      final subscription = DirectoryMode.changes.listen(changes.add);
      addTearDown(subscription.cancel);

      await DirectoryMode.output(() async {});

      expect(changes, [(root: '*', from: '', to: null)]);
    },
  );

  test('serialized reads do not notify visible library views', () async {
    final changes = <DirectoryChange>[];
    final subscription = DirectoryMode.changes.listen(changes.add);
    addTearDown(subscription.cancel);

    expect(await DirectoryMode.read(() async => 7), 7);
    expect(changes, isEmpty);
  });

  test('metadata snapshots include empty folders for reconciliation', () async {
    final files = await DirectoryMode.store('files');
    await files.createFolder('empty');

    final created = await files.scanSnapshot();
    expect(created.files, isEmpty);
    expect(created.folders, {'empty'});

    await files.move('empty', 'renamed', folder: true);
    final renamed = await files.scanSnapshot();
    expect(renamed.folders, {'renamed'});

    await files.delete('renamed', folderOnly: true);
    expect((await files.scanSnapshot()).folders, isEmpty);
  });

  test('metadata snapshots continue across bounded pages', () async {
    final files = await DirectoryMode.store('files');
    await files.createFolder('nested');
    await files.createFolder('empty');
    for (var index = 0; index < 5; index++) {
      await files.write('nested/file-$index.txt', Uint8List.fromList([index]));
    }

    DirectorySnapshotScanCursor? cursor;
    late DirectorySnapshotPage page;
    var pages = 0;
    do {
      page = await files.scanSnapshotPage(cursor: cursor, maxEntries: 2);
      cursor = page.cursor;
      pages++;
    } while (cursor != null);

    expect(pages, greaterThan(1));
    expect(page.snapshot.files.keys, hasLength(5));
    expect(page.snapshot.folders, {'nested', 'empty'});
  });

  test(
    'metadata snapshots skip externally created invalid directories',
    () async {
      final files = await DirectoryMode.store('files');
      if (kIsWeb) {
        await files.list();
        final database = await idbFactoryBrowser.open(
          'unified_projection_test',
        );
        try {
          final transaction = database.transaction('entries', idbModeReadWrite);
          await transaction.objectStore('entries').put(true, 'files/bad:name/');
          await transaction.completed;
        } finally {
          database.close();
        }
      } else if (Platform.isWindows) {
        return;
      } else {
        await Directory('${base.path}/files/bad:name').create(recursive: true);
      }

      final snapshot = await files.scanSnapshot();

      expect(snapshot.folders, isNot(contains('bad:name')));
      expect(snapshot.files.keys, isNot(contains('bad:name')));
    },
  );

  test('locate maps physical shared paths to typed adapters', () async {
    final path = kIsWeb
        ? 'files/notes.txt'
        : p.join(await AppStorage.directory, 'files', 'notes.txt');
    expect(await DirectoryMode.locate(path), (
      root: 'texts',
      relative: 'notes.txt',
    ));
    final mediaPath = kIsWeb
        ? 'files/recording.mpeg'
        : p.join(await AppStorage.directory, 'files', 'recording.mpeg');
    expect(await DirectoryMode.locate(mediaPath), (
      root: 'files',
      relative: 'recording.mpeg',
    ));
  });

  test('legacy audio records still exclude companion text files', () async {
    DirectoryMode.unified = false;
    final audio = await DirectoryMode.store('tts_audio');
    await audio.write('voice.wav', Uint8List.fromList([1]));
    await audio.write('voice.wav.txt', Uint8List.fromList([2]));
    expect(
      (await FileManifest.library.records()).map((record) => record.id),
      unorderedEquals(['voice.wav']),
    );
  });

  test('media probe cache resists repeated scans and one-off paths', () async {
    var probes = 0;
    DirectoryLibrary.audioProbeOverrideForTesting = (_) async {
      probes++;
      return CatCatchMediaKind.audio;
    };
    final classify = DirectoryLibrary.audioOnlySharedContainerPathsForPaths;
    final store = _SyntheticMediaStore(base.path, root: 'videos');
    final paths = List.generate(10000, (index) => 'scan-$index.avi');
    expect(await classify(store, paths), hasLength(paths.length));
    for (final count in [513, 1000, 10000]) {
      final repeatedPaths = paths.take(count).toList();
      for (var scan = 0; scan < 2; scan++) {
        final beforeScan = probes;
        expect(await classify(store, repeatedPaths), hasLength(count));
        expect(probes - beforeScan, lessThan(count - 400));
      }
    }

    final replacementPaths =
        List.generate(1000, (index) => 'replacement-$index.avi');
    await classify(store, replacementPaths);
    await classify(store, replacementPaths);
    final beforeReplacementHit = probes;
    await classify(store, replacementPaths);
    expect(probes - beforeReplacementHit, lessThan(600));

    final hotPaths = replacementPaths.take(10).toList();
    final afterHotPaths = probes;
    await classify(store, List.generate(1000, (index) => 'one-off-$index.avi'));
    await classify(store, hotPaths);
    expect(probes - afterHotPaths, 1000);
  }, skip: kIsWeb);
}
