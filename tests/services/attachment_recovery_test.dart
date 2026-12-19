import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/attachment_recovery.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/utils/web_file_store.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  Completer<String>? blocked;
  @override
  Future<String> getApplicationDocumentsPath() =>
      blocked?.future ?? Future.value(path);
  @override
  Future<String> getTemporaryPath() async => path;
}

class _SlowEntry extends Fake implements File {
  _SlowEntry(this.file);
  final File file;

  @override
  String get path => file.path;

  @override
  Future<int> length() async {
    await Future<void>.delayed(const Duration(milliseconds: 800));
    return file.length();
  }
}

class _SlowDirectory extends Fake implements Directory {
  _SlowDirectory(this.root, {this.vanished = const []});
  final List<File> vanished;
  final Directory root;

  @override
  String get path => root.path;

  @override
  Future<bool> exists() => root.exists();

  @override
  Stream<FileSystemEntity> list(
      {bool recursive = false, bool followLinks = true}) async* {
    yield* Stream.fromIterable(vanished);
    await for (final entry
        in root.list(recursive: recursive, followLinks: followLinks)) {
      yield entry is File && vanished.isEmpty ? _SlowEntry(entry) : entry;
    }
  }
}

class _TrackedCopy extends Fake implements File {
  _TrackedCopy(this.file);
  final File file;
  @override
  String get path => file.path;
  @override
  Future<FileStat> stat() => file.stat();
  @override
  Future<int> length() => file.length();
  @override
  Future<File> copy(String target) async =>
      _TrackedCopy(await file.copy(target));
  @override
  Future<File> rename(String target) => file.rename(target);
  @override
  Future<bool> exists() =>
      throw StateError('Unexpected lookup after publication');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final bytes = Uint8List.fromList([3, 5, 7]);
  final hash = AttachmentStorage.computeHash(bytes);
  final old = 'attachments/${hash}_1786168430095.jpg';
  final a = {
    'id': 'a',
    'hash': hash,
    'storagePath': old,
    'fileName': 'original.jpg',
    'fileSize': 3
  };
  late SharedPreferences prefs;
  List<AttachmentJson> files() => AttachmentRecovery.attachments(
          jsonDecode(prefs.getString('conversations')!).first as AttachmentJson)
      .toList();
  setUp(() async {
    AppLogService.disableFileLogging();
    WebFileStore.enableTestMode();
    ManifestDatabase.enableTestMode();
    SharedPreferences.setMockInitialValues({
      'conversations': jsonEncode([
        {
          'id': 'conversation',
          'title': 'sample',
          'messages': [
            {
              'id': 'message',
              'content': 'kept',
              'attachments': [a]
            }
          ],
          'draftAttachments': [
            {...a, 'id': 'draft'}
          ],
        }
      ])
    });
    prefs = await SharedPreferences.getInstance();
  });
  tearDown(WebFileStore.disableTestMode);
  const chatOnly = BackupSelection(
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: false,
      tasks: false,
      ankiData: false,
      browserCookies: false);
  test(
      'edited references use the checked Web source even with a name collision',
      () async {
    final edited = old.replaceFirst('attachments/', 'temp_edited/');
    await prefs.setString('conversations',
        prefs.getString('conversations')!.replaceAll(old, edited));
    await WebFileStore.write(edited, bytes);
    await WebFileStore.write(old, Uint8List(3));
    final check = (await BackupService.checkExportAttachments(chatOnly))!;
    expect(check.issueCount, 0);
    final zip = await BackupService.buildBackupBytesForTest(
        selection: chatOnly, attachmentCheck: check);
    await WebFileStore.write(edited, Uint8List(3));
    await expectLater(
        BackupService.buildBackupBytesForTest(
            selection: chatOnly, attachmentCheck: check),
        throwsStateError);
    await BackupService.restoreFromBytesForTest(zip, selection: chatOnly);
    expect(await WebFileStore.read(old), bytes);
  });
  test(
      'incremental startup rechecks changed, lost and recovered files without rehashing stable files',
      () async {
    final source = jsonDecode(prefs.getString('conversations')!) as List;
    source.first['draftAttachments'] = [];
    final file =
        AttachmentRecovery.attachments(source.first as AttachmentJson).single;
    const path = 'attachments/current.jpg';
    file['storagePath'] = path;
    await prefs.setString('conversations', jsonEncode(source));
    await WebFileStore.write(path, bytes);
    final hashed = <String>[];
    AttachmentRecovery.onDigest = hashed.add;
    addTearDown(() => AttachmentRecovery.onDigest = null);
    await AttachmentRecovery.run();
    expect(hashed, [path]);
    hashed.clear();
    await AttachmentRecovery.run();
    expect(hashed, isEmpty);
    await WebFileStore.write(path, Uint8List(3));
    await AttachmentRecovery.run();
    expect(files().single['missingOriginal'], true);
    expect(hashed, [path]);
    await WebFileStore.delete(path);
    await AttachmentRecovery.run();
    expect(files().single['missingOriginal'], true);
    await WebFileStore.write('attachments/moved.jpg', bytes);
    await AttachmentRecovery.run();
    expect(files().single['missingOriginal'], isNull);
    expect(await WebFileStore.read(files().single['storagePath'] as String),
        bytes);
  });

  test(
      'broken reference types survive startup and recover only verified copies',
      () async {
    final broken = [
      null,
      '',
      '   ',
      7,
      {},
      'attachments/../private',
      'bad/path',
      'attachments/'
    ];
    await prefs.setString(
        'conversations',
        jsonEncode([
          {
            'id': 'c',
            'messages': [],
            'draftAttachments': [
              for (final path in broken)
                {...a, 'storagePath': path, 'thumbnailPath': 42}
            ]
          }
        ]));
    await AttachmentRecovery.run();
    expect(files(), hasLength(broken.length));
    for (final file in files()) {
      expect(file['missingOriginal'], true);
      expect(file['storagePath'], '');
      expect(file['thumbnailPath'], isNull);
      expect(file['hash'], hash);
    }
    await WebFileStore.write('attachments/verified.jpg', bytes);
    await AttachmentRecovery.run();
    expect(files().every((file) => file['missingOriginal'] == null), isTrue);
    expect(files().map((file) => file['storagePath']).toSet(),
        hasLength(broken.length));
  });

  test('manual export uses a checked copy without changing local data',
      () async {
    final raw = jsonDecode(prefs.getString('conversations')!) as List;
    final entries = AttachmentRecovery.attachments(raw.first as AttachmentJson);
    entries.first['storagePath'] = null;
    entries.first['thumbnailPath'] = 23;
    entries.last['thumbnailPath'] = 'attachments/lost.jpg';
    final source = jsonEncode(raw);
    await prefs.setString('conversations', source);
    await WebFileStore.write(old, bytes);
    final check = (await BackupService.checkExportAttachments(chatOnly))!;
    expect(check.issueCount, 2);
    expect(
        await BackupService.checkExportAttachments(
            BackupSelection.structuredOnly),
        isNull);
    final zip = await BackupService.buildBackupBytesForTest(
        selection: chatOnly, attachmentCheck: check);
    expect(prefs.getString('conversations'), source);
    expect(prefs.getString(AttachmentRecovery.indexKey), isNull);
    expect(await WebFileStore.keysWithPrefix('attachments/'), [old]);
    await prefs.remove('conversations');
    await BackupService.restoreFromBytesForTest(zip, selection: chatOnly);
    expect(files().first['missingOriginal'], true);
    expect(files().last['missingOriginal'], isNull);
    expect(files().last['thumbnailPath'], isNull);
    expect(await WebFileStore.read(old), bytes);
  });

  test(
      'startup splits shared legacy paths and re-entry leaves verified copies alone',
      () async {
    await WebFileStore.write(old, bytes);
    await AttachmentRecovery.run();
    final paths = files().map((a) => a['storagePath'] as String).toSet();
    expect(paths, hasLength(2));
    expect(paths, isNot(contains(old)));
    for (final path in paths) {
      expect(await WebFileStore.read(path), bytes);
    }
    await prefs.remove(AttachmentRecovery.versionKey);
    await AttachmentRecovery.run();
    expect(files().map((a) => a['storagePath']).toSet(), paths);
  });
  test('wrong bytes at the old path do not suppress verified recovery',
      () async {
    await WebFileStore.write(old, Uint8List(3));
    await WebFileStore.write('attachments/other.jpg', bytes);
    final original = prefs.getString('conversations')!;
    await AttachmentRecovery.run();
    final paths = files().map((a) => a['storagePath']).toList();
    expect(await WebFileStore.read(paths.first as String), bytes);
    // Simulate interruption after file publication, before the JSON commit.
    await prefs.setString('conversations', original);
    await prefs.remove(AttachmentRecovery.versionKey);
    await AttachmentRecovery.run();
    expect(files().map((a) => a['storagePath']), paths);
    expect(await WebFileStore.keysWithPrefix('attachments/'), hasLength(4));
  });

  test('retain possible recovery cache and clean only orphaned entries',
      () async {
    final keep = 'temp_compressed/conversation/$hash.jpg';
    const orphan =
        'temp_compressed/conversation/0123456789abcdef0123456789abcdef.jpg';
    await WebFileStore.write(keep, bytes);
    await WebFileStore.write(orphan, bytes);
    await AttachmentRecovery.run();
    expect(await WebFileStore.exists(keep), isTrue);
    expect(await WebFileStore.exists(orphan), isFalse);
  });

  test('legacy absolute names are never opened outside the attachment root',
      () async {
    await prefs.setString(
        'conversations',
        prefs
            .getString('conversations')!
            .replaceAll(old, '/previous/app/$old'));
    await WebFileStore.write(old, bytes);
    await AttachmentRecovery.run();
    expect(files().first['storagePath'], startsWith('attachments/'));
    expect(files().first['storagePath'], isNot(old));
    expect(AttachmentRecovery.key('attachments/../outside'), isNull);
  });

  test('missing originals retain metadata across export and restore', () async {
    final raw = jsonDecode(prefs.getString('conversations')!) as List;
    for (final item
        in AttachmentRecovery.attachments(raw.first as AttachmentJson)) {
      item['storagePath'] = '/previous/app/$old';
      item['thumbnailPath'] = '/previous/app/attachments/preview.png';
    }
    await prefs.setString('conversations', jsonEncode(raw));
    await AttachmentRecovery.run();
    expect(files().every((a) => a['missingOriginal'] == true), isTrue);
    const selection = BackupSelection(
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false);
    final zip =
        await BackupService.buildBackupBytesForTest(selection: selection);
    await prefs.remove('conversations');
    await BackupService.restoreFromBytesForTest(zip, selection: selection);
    expect(files().first['storagePath'], old);
    expect(files().last['missingOriginal'], true);
    expect(files().first['thumbnailPath'], isNull);
    expect(prefs.getString(AttachmentRecovery.versionKey), isNull);
    await WebFileStore.write('attachments/copy.jpg', bytes);
    await AttachmentRecovery.run();
    expect(files().first['missingOriginal'], isNull);
    expect(
        await WebFileStore.read(files().first['storagePath'] as String), bytes);
  });
  test('manual relink rejects wrong bytes of the same size', () async {
    await expectLater(AttachmentRecovery.saveVerified(a, Uint8List(3)),
        throwsFormatException);
    expect(await WebFileStore.keysWithPrefix('attachments/'), isEmpty);
  });
  group('native startup with a missing legacy image', () {
    late Directory tmp;
    late _Paths paths;
    final hashed = <String>[];
    setUp(() async {
      WebFileStore.disableTestMode();
      tmp = await Directory.systemTemp.createTemp('startup_recovery');
      final previous = PathProviderPlatform.instance;
      paths = _Paths(tmp.path);
      PathProviderPlatform.instance = paths;
      hashed.clear();
      AttachmentRecovery.onDigest = hashed.add;
      addTearDown(() async {
        AttachmentRecovery.onDigest = null;
        PathProviderPlatform.instance = previous;
        await tmp.delete(recursive: true);
      });
      await Directory('${tmp.path}/attachments').create();
    });

    test('skips unrelated sizes while recovering a renamed copy', () async {
      await File('${tmp.path}/attachments/other.pdf')
          .writeAsBytes(Uint8List(4096));
      await File('${tmp.path}/attachments/copy.jpg').writeAsBytes(bytes);
      await AttachmentRecovery.run();
      expect(hashed, isNot(contains('attachments/other.pdf')));
      for (final file in files()) {
        expect(file['missingOriginal'], isNull);
        expect(await File('${tmp.path}/${file["storagePath"]}').readAsBytes(),
            bytes);
      }
    });

    test('vanished directory entries do not block a verified copy', () async {
      final root = Directory('${tmp.path}/attachments');
      final cache = Directory('${root.path}/temp_compressed');
      final listed = _SlowDirectory(root,
          vanished: [File('${root.path}/gone'), File('${root.path}/gone2')]);
      await prefs.setString(
          AttachmentRecovery.indexKey,
          jsonEncode({
            'pendingSizes': {'attachments/gone2': 4},
          }));
      await File('${root.path}/copy.jpg').writeAsBytes(bytes);
      await IOOverrides.runZoned(AttachmentRecovery.run,
          createDirectory: (path) => path == root.path
              ? listed
              : path == tmp.path
                  ? tmp
                  : cache);
      expect(files().first['storagePath'], isNot(old));
      expect(files().first['missingOriginal'], isNull);
    });

    test('publication does not look up the renamed pending file', () async {
      final source = await File('${tmp.path}/$old').writeAsBytes(bytes);
      final zone = Zone.current;
      await IOOverrides.runZoned(AttachmentRecovery.run,
          createFile: (path) => path == source.path
              ? _TrackedCopy(source)
              : zone.run(() => File(path)));
      expect(files().first['storagePath'], isNot(old));
    });

    test('a slow directory scan advances on the next launch', () async {
      final root = Directory('${tmp.path}/attachments');
      final cache = Directory('${root.path}/temp_compressed');
      for (var i = 0; i < 4; i++) {
        await File('${root.path}/$i').writeAsBytes(Uint8List(100));
      }
      await File('${root.path}/copy.jpg').writeAsBytes(bytes);
      await IOOverrides.runZoned(() async {
        await AttachmentRecovery.run();
        expect(prefs.getString(AttachmentRecovery.versionKey), isNull);
        await AttachmentRecovery.run();
      },
          createDirectory: (path) => path == root.path
              ? _SlowDirectory(root)
              : path == tmp.path
                  ? tmp
                  : cache);
      expect(files().first['storagePath'], isNot(old));
      expect(
          await File('${tmp.path}/${files().first["storagePath"]}')
              .readAsBytes(),
          bytes);
    });

    test('a copy completed after an interrupted scan is verified on retry',
        () async {
      const path = 'attachments/partial.jpg';
      final copy = File('${tmp.path}/$path');
      await copy.writeAsBytes([3]);
      await prefs.setString(
          AttachmentRecovery.indexKey,
          jsonEncode({
            'pendingSizes': {path: await copy.length()},
            'nextAttachment': 1,
          }));
      await copy.writeAsBytes(bytes);
      await AttachmentRecovery.run();
      expect(files().first['missingOriginal'], isNull);
      expect(
          await File('${tmp.path}/${files().first["storagePath"]}')
              .readAsBytes(),
          bytes);
    });

    test('defers a blocked destination lookup after verifying the original',
        () async {
      await File('${tmp.path}/$old').writeAsBytes(bytes);
      final source = prefs.getString('conversations');
      final blocked = Completer<String>();
      AttachmentRecovery.onDigest = (_) => paths.blocked = blocked;
      try {
        await AttachmentRecovery.run().timeout(const Duration(seconds: 8));
        expect(prefs.getString('conversations'), source);
        expect(prefs.getString(AttachmentRecovery.versionKey), isNull);
      } finally {
        blocked.complete(tmp.path);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(prefs.getString('conversations'), source);
      expect(await Directory('${tmp.path}/attachments').list().length, 1);
    });

    test(
        'a stalled lookup on consecutive launches does not starve later repairs',
        () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      final draft =
          AttachmentRecovery.attachments(raw.first as AttachmentJson).last;
      draft['storagePath'] = '';
      draft.remove('hash');
      await prefs.setString('conversations', jsonEncode(raw));
      final blocked = Completer<String>();
      paths.blocked = blocked;
      try {
        await AttachmentRecovery.run();
        expect(files().last['missingOriginal'], isNull);
        await AttachmentRecovery.run();
        expect(files().last['missingOriginal'], isTrue);
        expect(files().first['missingOriginal'], isNull);
        expect(prefs.getString(AttachmentRecovery.versionKey), isNull);
      } finally {
        blocked.complete(tmp.path);
      }
    });

    test(
        'a retry starting at the draft preserves the original shared path owner',
        () async {
      const current = 'attachments/current.jpg';
      await File('${tmp.path}/$current').writeAsBytes(bytes);
      await prefs.setString('conversations',
          prefs.getString('conversations')!.replaceAll(old, current));
      final blocked = Completer<String>();
      paths.blocked = blocked;
      try {
        await AttachmentRecovery.run();
      } finally {
        blocked.complete(tmp.path);
      }
      await AttachmentRecovery.run();
      expect(files().first['storagePath'], current);
      expect(files().last['storagePath'], isNot(current));
      expect(
          await File('${tmp.path}/${files().last["storagePath"]}')
              .readAsBytes(),
          bytes);
    });

    test('defers a stalled scan without committing an incomplete repair',
        () async {
      for (final name in ['one', 'two']) {
        await File('${tmp.path}/attachments/$name').writeAsBytes(Uint8List(3));
      }
      final source =
          prefs.getString('conversations')!.replaceAll(old, '/previous/$old');
      await prefs.setString('conversations', source);
      final blocked = Completer<String>();
      AttachmentRecovery.onDigest = (path) {
        hashed.add(path);
        paths.blocked = blocked;
      };
      try {
        await AttachmentRecovery.run().timeout(const Duration(seconds: 8));
        expect(hashed, hasLength(1));
        expect(prefs.getString('conversations'), source);
        expect(prefs.getString(AttachmentRecovery.versionKey), isNull);
      } finally {
        blocked.complete(tmp.path);
      }
      AttachmentRecovery.onDigest = hashed.add;
      await AttachmentRecovery.run();
      expect(hashed.toSet(), hasLength(2));
      expect(hashed, hasLength(2));
      expect(files().every((file) => file['missingOriginal'] == true), isTrue);
      expect(prefs.getString(AttachmentRecovery.versionKey), isNotNull);
    });
  });

  test(
      'native export tolerates a marked missing jpg but rejects an unmarked loss',
      () async {
    WebFileStore.disableTestMode();
    final tmp = await Directory.systemTemp.createTemp('attachment_repair');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(tmp.path);
    AppStorage.resetCache();
    addTearDown(() async {
      AppStorage.resetCache();
      PathProviderPlatform.instance = previous;
      await tmp.delete(recursive: true);
    });
    final root = await Directory('${tmp.path}/attachments').create();
    const selection = BackupSelection(
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false);
    final zip = '${tmp.path}/backup.zip';
    await expectLater(
        BackupService.createBackup(outputPath: zip, selection: selection),
        throwsA(isA<FileSystemException>()));
    final check = await BackupService.checkExportAttachments(selection);
    expect(check!.issueCount, 2);
    await BackupService.createBackup(
        outputPath: zip, selection: selection, attachmentCheck: check);
    expect(files().first['missingOriginal'], isNull);
    await BackupService.restoreBackup(zip, selection: selection);
    expect(files().first['missingOriginal'], true);
    await root.create(recursive: true);
    await File('${root.path}/renamed.jpg').writeAsBytes(bytes);
    await AttachmentRecovery.run();
    expect(files().first['missingOriginal'], isNull);
    final restored = File('${tmp.path}/${files().first["storagePath"]}');
    expect(await restored.readAsBytes(), bytes);
    expect(AttachmentRecovery.key('attachments/${'x' * 256}'), isNull);
    final verified = await BackupService.checkExportAttachments(selection);
    await BackupService.createBackup(
        outputPath: zip, selection: selection, attachmentCheck: verified);
    await restored.writeAsBytes(Uint8List(3));
    await expectLater(
        BackupService.createBackup(
            outputPath: zip, selection: selection, attachmentCheck: verified),
        throwsStateError);
  });
}
