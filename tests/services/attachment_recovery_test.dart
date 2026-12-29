import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/services/app_log_service.dart';
import 'package:stroom/services/attachment_recovery.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/startup/startup_sequence_controller.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/web_file_store.dart';

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore(String source)
      : super.withData({'flutter.conversations': source});
  bool fail = true;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (fail && key.endsWith('conversations')) return false;
    return super.setValue(type, key, value);
  }
}

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  Completer<String>? blocked;
  int calls = 0;
  @override
  Future<String> getApplicationDocumentsPath() {
    calls++;
    return blocked?.future ?? Future.value(path);
  }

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
    AttachmentRecovery.setStartupChecksPassed(true);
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
    final archived = ZipDecoder().decodeBytes(zip).files.singleWhere(
          (entry) => entry.name == old,
        );
    expect(archived.content, bytes,
        reason: 'the archive uses verified edited bytes despite a collision');
    await WebFileStore.write(edited, Uint8List(3));
    await expectLater(
        BackupService.buildBackupBytesForTest(
            selection: chatOnly, attachmentCheck: check),
        throwsStateError);
    final restoreRoot =
        await Directory.systemTemp.createTemp('attachment_export_restore_');
    final previousDirectoryOpen = DirectoryMode.open;
    DirectoryMode.open =
        (root) => DirectoryStore.native(root, documentsPath: restoreRoot.path);
    try {
      await BackupService.restoreFromBytesForTest(zip, selection: chatOnly);
      final restored = await (await DirectoryMode.store('attachments'))
          .read(old.split('/').last);
      expect(restored, bytes,
          reason:
              'restore publishes the checked edited bytes at its attachment key');
    } finally {
      DirectoryMode.open = previousDirectoryOpen;
      await restoreRoot.delete(recursive: true);
    }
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
    entries.first['hash'] = AttachmentStorage.computeHash(Uint8List(3));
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
  test('Web copy search skips unrelated sizes', () async {
    await WebFileStore.write('attachments/other', Uint8List(1000));
    await WebFileStore.write('attachments/copy', bytes);
    final digests = <String>[];
    AttachmentRecovery.onDigest = digests.add;
    addTearDown(() => AttachmentRecovery.onDigest = null);
    expect(await AttachmentRecovery().findCopy(a), bytes);
    expect(digests, ['attachments/copy']);
  });

  test('a digest-verified migrated path is usable even without a stored size',
      () async {
    final raw = jsonDecode(prefs.getString('conversations')!) as List;
    raw.first['draftAttachments'] = [];
    final file = raw.first['messages'].first['attachments'].first;
    file['storagePath'] = '/previous/app/$old';
    file['missingOriginal'] = true;
    file.remove('fileSize');
    await prefs.setString('conversations', jsonEncode(raw));
    await WebFileStore.write(old, bytes);
    await AttachmentRecovery.run();
    expect(files().single['missingOriginal'], isNull);
    expect(await WebFileStore.read(files().single['storagePath'] as String),
        bytes);
  });

  test('a Web edit without size can use its restored alias', () async {
    final source = jsonDecode(prefs.getString('conversations')!) as List;
    for (final file
        in AttachmentRecovery.attachments(source.first as AttachmentJson)) {
      file.remove('fileSize');
      file['storagePath'] = old.replaceFirst('attachments/', 'temp_edited/');
    }
    await prefs.setString('conversations', jsonEncode(source));
    await WebFileStore.write(old, bytes);
    expect(
        (await BackupService.checkExportAttachments(chatOnly))!.issueCount, 0);
    await AttachmentRecovery.run();
    expect(files().first['missingOriginal'], isNull);
    expect(await WebFileStore.read(files().first['storagePath']), bytes);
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
      AppStorage.resetCache();
      addTearDown(AppStorage.resetCache);
      hashed.clear();
      AttachmentRecovery.onDigest = hashed.add;
      addTearDown(() async {
        AttachmentRecovery.onDigest = null;
        PathProviderPlatform.instance = previous;
        await tmp.delete(recursive: true);
      });
      await Directory('${tmp.path}/attachments').create();
    });

    test(
        'automatic backup removes only confirmed references, keeping empty messages',
        () async {
      final source = prefs.getString('conversations')!.replaceAll('kept', '');
      await prefs.setString('conversations', source);
      final zip = '${tmp.path}/backup.zip';
      await BackupService.createBackup(outputPath: zip, selection: chatOnly);
      expect(prefs.getString('conversations'), source);
      await BackupService.restoreBackup(zip, selection: chatOnly);
      expect(files(), isEmpty);
      final c = jsonDecode(prefs.getString('conversations')!).single;
      expect(c['messages'].single['id'], 'message');
      expect(c['messages'].single['content'], '');
    });

    test('backup repairs a previously marked file from verified bytes',
        () async {
      final copy = File('${tmp.path}/attachments/renamed.jpg');
      await copy.writeAsBytes(bytes);
      final source = prefs
          .getString('conversations')!
          .replaceAll('"hash":', '"missingOriginal":true,"hash":');
      final check = await AttachmentExportCheck.inspect(source);
      expect(check.issueCount, 0);
      expect(check.conversations, isNot(contains('missingOriginal')));
      expect(await check.readVerified('attachments/renamed.jpg'), bytes);
    });

    test('external paths and an absent attachment root remain uncertain',
        () async {
      final source = prefs.getString('conversations')!;
      final external = source.replaceAll(old, '/other/device/$old');
      final check = await AttachmentExportCheck.inspect(external);
      expect(check.issueCount, 2);
      expect(check.conversations, contains('missingOriginal'));
      expect(check.conversations, isNot(contains('/other/device/')));
      await Directory('${tmp.path}/attachments').delete();
      expect((await AttachmentExportCheck.inspect(source)).issueCount, 2);
    });

    test(
        'live cleanup preserves image-only messages and removes broken draft references',
        () async {
      await prefs.setString('conversations',
          prefs.getString('conversations')!.replaceAll('kept', ''));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.recoverAttachments();
      final c = container.read(conversationsProvider).single;
      expect(c.messages.single.attachments, isEmpty);
      expect(c.messages.single.id, 'message');
      expect(c.messages.single.content, '');
      expect(c.draftAttachments, isEmpty);
      expect(files(), isEmpty);
    });

    test('live recovery cannot replace a draft edited during a digest',
        () async {
      await File('${tmp.path}/$old').writeAsBytes(bytes);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      final c = container.read(conversationsProvider).single;
      final edited = c.draftAttachments.single
          .copyWith(storagePath: 'attachments/new.jpg');
      AttachmentRecovery.onDigest = (_) => c.draftAttachments = [edited];
      await notifier.recoverAttachments();
      expect(c.draftAttachments.single, same(edited));
      await notifier.persistNowForTesting();
      expect(files().last['storagePath'], edited.storagePath);
    });

    test('restore invalidates an outstanding live scan', () async {
      await File('${tmp.path}/$old').writeAsBytes(bytes);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.ready;
      AttachmentRecovery.onDigest = (_) {
        unawaited(AttachmentRecovery.duringRestore(() async {}));
      };
      await notifier.recoverAttachments();
      expect(files().first['storagePath'], old);
      expect(files().last['storagePath'], old);
    });

    test('a file returning mid-search and an incomplete directory are retained',
        () async {
      final original = File('${tmp.path}/$old');
      final other = File('${tmp.path}/attachments/other');
      await other.writeAsBytes(Uint8List(3));
      AttachmentRecovery.onDigest = (_) => original.writeAsBytesSync(bytes);
      final source = prefs.getString('conversations')!;
      final check = await AttachmentExportCheck.inspect(source);
      expect(
          AttachmentRecovery.attachments(
              jsonDecode(check.conversations!).first as AttachmentJson),
          hasLength(2));
      await original.delete();
      AttachmentRecovery.onDigest = null;
      await Link('${tmp.path}/attachments/link').create(other.path);
      expect((await AttachmentExportCheck.inspect(source)).issueCount, 2);
    });

    test('export can relink a legacy empty path by digest', () async {
      await File('${tmp.path}/attachments/recovered').writeAsBytes(bytes);
      final source = prefs.getString('conversations')!.replaceAll(old, '');
      final check = await AttachmentExportCheck.inspect(source);
      expect(check.issueCount, 0);
      expect(check.conversations, contains('attachments/recovered'));
    });

    test('approved export of an external reference can be restored', () async {
      final external = prefs
          .getString('conversations')!
          .replaceAll(old, '/other/device/$old');
      await prefs.setString('conversations', external);
      final check = await AttachmentExportCheck.inspect(external);
      final zip = '${tmp.path}/external.zip';
      await BackupService.createBackup(
          outputPath: zip, selection: chatOnly, attachmentCheck: check);
      expect(prefs.getString('conversations'), external);
      await prefs.remove('conversations');
      await BackupService.restoreBackup(zip, selection: chatOnly);
      expect(files().first['missingOriginal'], isTrue);
      expect(files().first['hash'], hash);
    });

    test('a file returning after inspection invalidates the backup', () async {
      final check = await BackupService.checkExportAttachments(chatOnly);
      await File('${tmp.path}/$old').writeAsBytes(bytes);
      await expectLater(
          BackupService.createBackup(
              outputPath: '${tmp.path}/stale.zip',
              selection: chatOnly,
              attachmentCheck: check),
          throwsStateError);
    });

    test('live repair preserves opaque raw history fields', () async {
      final source = jsonDecode(prefs.getString('conversations')!) as List;
      source.single['assistantId'] = 'a';
      source.single['messages'].single['opaque'] = 42;
      source.single['messages'].single['attachments'].add({'id': 99});
      await prefs.setString('conversations', jsonEncode(source));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      final message = jsonDecode(prefs.getString('conversations')!)
          .single['messages']
          .single;
      expect(message['opaque'], 42);
      expect(message['attachments'], [
        {'id': 99}
      ]);
    });

    test(
        'failed recovery save leaves live references intact for subsequent edits',
        () async {
      final source = prefs
          .getString('conversations')!
          .replaceFirst('"title":', '"assistantId":"a","title":');
      await prefs.setString('conversations', source);
      final store = _FailingStore(source);
      final previous = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = store;
      addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(conversationsProvider.notifier);
      await notifier.recoverAttachments();
      expect(container.read(attachmentRelinkProvider), isNull);
      expect(container.read(conversationsProvider).single.draftAttachments,
          hasLength(1));
      store.fail = false;
      await notifier.persistNowForTesting();
      expect(files(), hasLength(2));
    });

    test('a legacy edited file in temporary storage is exported and recovered',
        () async {
      const name = 'edited_123_photo.jpg';
      final temp = File('${tmp.path}/$name');
      await temp.writeAsBytes(bytes);
      await prefs.setString(
          'conversations',
          prefs
              .getString('conversations')!
              .replaceAll(old, 'temp_edited/$name'));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(check.issueCount, 0);
      expect(await check.readVerified('attachments/$name'), bytes);
      await BackupService.createBackup(
          outputPath: '${tmp.path}/legacy.zip',
          selection: chatOnly,
          attachmentCheck: check);
      await AttachmentRecovery.run();
      expect(files(), hasLength(2));
      expect(
          await File('${tmp.path}/${files().first["storagePath"]}')
              .readAsBytes(),
          bytes);
      expect(await temp.readAsBytes(), bytes);
    });

    test('legacy null and unidentified slots cannot block other live repairs',
        () async {
      final source = jsonDecode(prefs.getString('conversations')!) as List;
      source.first['assistantId'] = 'a';
      final list = source.first['messages'].single['attachments'];
      list.first['storagePath'] = null;
      list.add({...a}..remove('id'));
      await prefs.setString('conversations', jsonEncode(source));
      await File('${tmp.path}/attachments/copy').writeAsBytes(bytes);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      expect(files().first['storagePath'], startsWith('attachments/'));
      expect(files().last['storagePath'], isNot(old));
      expect(files()[1]['id'], isNull);
    });

    test('restore waits for invalidated work without inheriting cancellation',
        () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      final session = AttachmentRecovery();
      final scan = AttachmentRecovery.run(
          session: session,
          live: [
            (file: {...a}, conversation: 'c')
          ],
          apply: (_) async {
            started.complete();
            await gate.future;
            await session.revalidate();
          });
      final cancelled = expectLater(scan, throwsStateError);
      await started.future;
      final restored = AttachmentRecovery.duringRestore(() async => 'done');
      gate.complete();
      await cancelled;
      expect(await restored, 'done');
    });

    test('large live cleanup persists bounded groups', () async {
      final entries = [
        for (var i = 0; i < 201; i++)
          (file: {...a, 'id': 'id$i'}, conversation: 'c')
      ];
      final batches = <int>[];
      await AttachmentRecovery.run(
          live: entries,
          apply: (changes) async {
            expect(changes.values.every((v) => v == null), isTrue);
            batches.add(changes.length);
          });
      expect(batches, [100, 100, 1]);
    });

    test('marked originals need a valid digest before reattachment', () async {
      final source = prefs
          .getString('conversations')!
          .replaceAll('"hash":', '"missingOriginal":true,"invalidHash":');
      await prefs.setString('conversations', source);
      await File('${tmp.path}/$old').writeAsBytes(Uint8List(3));
      expect((await BackupService.checkExportAttachments(chatOnly))!.issueCount,
          2);
      await AttachmentRecovery.run();
      expect(files().first['missingOriginal'], true);
    });

    test('creating the absent root cannot prove loss of a later file',
        () async {
      await Directory('${tmp.path}/attachments').delete();
      const name = 'edited_123_photo.jpg';
      await File('${tmp.path}/$name').writeAsBytes(bytes);
      final source = jsonDecode(prefs.getString('conversations')!) as List;
      source.first['messages'].first['attachments'].first['storagePath'] =
          'temp_edited/$name';
      source.first['draftAttachments'].first['hash'] =
          AttachmentStorage.computeHash(Uint8List(3));
      await prefs.setString('conversations', jsonEncode(source));
      await AttachmentRecovery.run();
      expect(files(), hasLength(2));
      expect(files().first['storagePath'], startsWith('attachments/'));
      expect(files().last['storagePath'], old);
    });

    test('only an exact embedded payload restores an image draft', () async {
      final source = jsonDecode(prefs.getString('conversations')!) as List;
      source.first['messages'] = [];
      final draft = source.first['draftAttachments'].single;
      draft['fileType'] = 'image';
      draft['base64Data'] = base64Encode(Uint8List(3));
      await prefs.setString('conversations', jsonEncode(source));
      expect((await BackupService.checkExportAttachments(chatOnly))!.issueCount,
          1);
      await AttachmentRecovery.run();
      expect(files().single['missingOriginal'], true);
      draft['base64Data'] = base64Encode(bytes);
      await prefs.setString('conversations', jsonEncode(source));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(check.issueCount, 0);
      expect(await check.readVerified(check.files.keys.single), bytes);
      await BackupService.createBackup(
          outputPath: '${tmp.path}/draft.zip',
          selection: chatOnly,
          attachmentCheck: check);
      await AttachmentRecovery.run();
      expect(files().single['missingOriginal'], isNull);
      expect(
          await File('${tmp.path}/${files().single["storagePath"]}')
              .readAsBytes(),
          bytes);
    });

    test('a later draft supplies verified original bytes for a missing message',
        () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      raw.first['draftAttachments'].first['base64Data'] = base64Encode(bytes);
      await prefs.setString('conversations', jsonEncode(raw));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(check.issueCount, 0);
      final restored = jsonDecode(check.conversations!).first;
      expect(restored['messages'].first['attachments'], hasLength(1));
      final path =
          restored['messages'].first['attachments'].first['storagePath'];
      expect(await check.readVerified(path as String), bytes);
      await AttachmentRecovery.run();
      expect(files(), hasLength(2));
      expect(files().every((a) => a['missingOriginal'] == null), isTrue);
    });

    test('read-only attachment paths never recreate a missing root', () async {
      final root = Directory('${tmp.path}/attachments');
      await root.delete();
      expect(await AttachmentStorage.readFile(old), isNull);
      expect(await AttachmentStorage.nativeFilePath(old), isNull);
      expect(
          await AttachmentStorage.readCompressedImage(
              conversationId: 'conversation', hash: hash),
          isNull);
      expect(await root.exists(), isFalse);
      expect((await BackupService.checkExportAttachments(chatOnly))!.issueCount,
          2);
    });

    test('unchanged batches checkpoint hashes before later lookups', () async {
      final entries = <RecoveryEntry>[];
      for (var i = 0; i < 101; i++) {
        final path = 'attachments/file$i';
        await File('${tmp.path}/$path').writeAsBytes(bytes);
        entries.add((
          conversation: 'c',
          file: {...a, 'storagePath': path, 'id': 'id$i'}
        ));
      }
      String? checkpoint;
      AttachmentRecovery.onDigest = (path) {
        if (path == 'attachments/file100')
          checkpoint = prefs.getString(AttachmentRecovery.indexKey);
      };
      await AttachmentRecovery.run(
          live: entries, apply: (_) async => fail('unchanged references'));
      expect(checkpoint, isNotNull);
      final json = jsonDecode(checkpoint!);
      expect(json['nextAttachment'], 100);
      expect(json['attachments/file0'][1], hash);
    });

    test('an embedded source in a skipped raw draft prevents detachment',
        () async {
      final source = jsonDecode(prefs.getString('conversations')!) as List;
      source.first['assistantId'] = 'a';
      final draft = source.first['draftAttachments'].single;
      draft['id'] = 77;
      draft['base64Data'] = base64Encode(bytes);
      await prefs.setString('conversations', jsonEncode(source));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      expect(
          container
              .read(conversationsProvider)
              .single
              .messages
              .single
              .attachments,
          hasLength(1));
      expect(files(), hasLength(2));
    });
    test('an alternative with unknown size supplies a verified copy', () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      final draft = raw.first['draftAttachments'].first;
      draft.remove('fileSize');
      draft['base64Data'] = base64Encode(bytes);
      await prefs.setString('conversations', jsonEncode(raw));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(check.issueCount, 0);
      expect(
          AttachmentRecovery.attachments(
              jsonDecode(check.conversations!).first as AttachmentJson),
          hasLength(2));
      await AttachmentRecovery.run();
      expect(files(), hasLength(2));
      expect(files().every((a) => a['missingOriginal'] == null), isTrue);
    });

    test('emergency export retains references when startup is blocked',
        () async {
      await prefs.setString(
          'data_format_versions', jsonEncode({'chat': 99999}));
      final controller = StartupSequenceController(
        enableDirectoryCutover: false,
      );
      addTearDown(controller.dispose);
      final result = await controller.run();
      expect(result.block, isNotNull);
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(check.issueCount, 2);
      expect(
          AttachmentRecovery.attachments(
              jsonDecode(check.conversations!).first as AttachmentJson),
          hasLength(2));
    });
    test('both reference orders recover a renamed copy with one unknown size',
        () async {
      final source = prefs.getString('conversations')!;
      for (final index in [0, 1]) {
        final root = Directory('${tmp.path}/attachments');
        await root.delete(recursive: true);
        await root.create();
        await File('${root.path}/renamed').writeAsBytes(bytes);
        final raw = jsonDecode(source) as List;
        raw.first['assistantId'] = 'a';
        AttachmentRecovery.attachments(raw.first as AttachmentJson)
            .elementAt(index)
            .remove('fileSize');
        await prefs.setString('conversations', jsonEncode(raw));
        final check = (await BackupService.checkExportAttachments(chatOnly))!;
        expect(check.issueCount, 0);
        final exported = AttachmentRecovery.attachments(
            jsonDecode(check.conversations!).first as AttachmentJson);
        expect(exported.map((a) => a['fileSize']), [3, 3]);
        final container = ProviderContainer();
        final notifier = container.read(conversationsProvider.notifier);
        await notifier.recoverAttachments();
        expect(files().map((a) => a['fileSize']), [3, 3]);
        for (final item in files()) {
          expect(item['missingOriginal'], isNull);
          expect(await File('${tmp.path}/${item['storagePath']}').readAsBytes(),
              bytes);
        }
        container.dispose();
        await notifier.waitForPersistenceQueueForTesting();
      }
    });

    test('conflicting sizes defer detachment before later verified copies',
        () async {
      await File('${tmp.path}/attachments/renamed').writeAsBytes(bytes);
      final entries = <RecoveryEntry>[
        for (var i = 0; i < 100; i++)
          (file: {...a, 'fileSize': 4, 'id': 'id$i'}, conversation: 'c'),
        (file: {...a}, conversation: 'c')
      ];
      final changes = <AttachmentJson?>[];
      await AttachmentRecovery.run(
          live: entries, apply: (batch) async => changes.addAll(batch.values));
      expect(changes, hasLength(101));
      expect(changes, isNot(contains(null)));
      expect(changes.last!['missingOriginal'], isNull);
    });

    test(
        'stale positive size cannot hide digest evidence from backup or earlier batches',
        () async {
      final source = prefs
          .getString('conversations')!
          .replaceAll('"fileSize":3', '"fileSize":4');
      final named = File('${tmp.path}/attachments/${hash}_17_actual.jpg');
      await named.writeAsBytes(bytes);
      final check = await AttachmentExportCheck.inspect(source);
      expect(check.issueCount, 2);
      expect(
          AttachmentRecovery.attachments(
              jsonDecode(check.conversations!).first as AttachmentJson),
          hasLength(2));
      await named.rename('${tmp.path}/attachments/renamed');
      final entries = <RecoveryEntry>[
        for (var i = 0; i < 100; i++)
          (file: {...a, 'fileSize': 4, 'id': 'id$i'}, conversation: 'c'),
        (
          file: ({...a, 'storagePath': 'attachments/renamed'}
            ..remove('fileSize')),
          conversation: 'c'
        )
      ];
      final changes = <AttachmentJson?>[];
      await AttachmentRecovery.run(
          live: entries, apply: (batch) async => changes.addAll(batch.values));
      expect(changes, isNot(contains(null)));
      expect(changes.first!['missingOriginal'], isTrue);
      expect(changes.last!['fileSize'], bytes.length);
    });

    test(
        'persisted candidate paths skipped by the model also prevent detachment',
        () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      raw.first['assistantId'] = 'a';
      raw.first['messages'].single['attachments'].single['fileSize'] = 4;
      final draft = raw.first['draftAttachments'].single;
      draft['id'] = 77;
      draft.remove('fileSize');
      draft['storagePath'] = 'attachments/renamed';
      await File('${tmp.path}/attachments/renamed').writeAsBytes(bytes);
      await prefs.setString('conversations', jsonEncode(raw));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      expect(
          files().map((a) => a['storagePath']), [old, 'attachments/renamed']);
    });
    test('deleted published copies do not replace live references', () async {
      await File('${tmp.path}/$old').writeAsBytes(bytes);
      const other = 'attachments/other';
      await File('${tmp.path}/$other').writeAsBytes(bytes);
      await prefs.setString(
          'conversations',
          prefs
              .getString('conversations')!
              .replaceFirst('"storagePath":"$old"',
                  '"storagePath":"$old","missingOriginal":true')
              .replaceFirst('"id":"draft","hash":"$hash","storagePath":"$old"',
                  '"id":"draft","hash":"$hash","storagePath":"$other"'));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      var removed = false;
      AttachmentRecovery.onDigest = (path) {
        if (path != other) return;
        for (final file in Directory('${tmp.path}/attachments').listSync()) {
          if (file.path.endsWith('.jpg') && !file.path.endsWith(old)) {
            file.deleteSync();
            removed = true;
          }
        }
      };
      await container.read(conversationsProvider.notifier).recoverAttachments();
      expect(removed, isTrue);
      expect(files().first['storagePath'], old);
      expect(files().first['missingOriginal'], isTrue);
    });
    test('distinct missing references probe their own paths only', () async {
      const count = 30;
      final source = jsonEncode([
        {
          'id': 'c',
          'messages': [],
          'draftAttachments': [
            for (var i = 0; i < count; i++)
              {...a, 'id': 'id$i', 'storagePath': 'attachments/missing$i'}
          ]
        }
      ]);
      final check = await AttachmentExportCheck.inspect(source);
      expect(check.issueCount, 0);
      expect(paths.calls, lessThan(count * 10));
    });
    test('a draft lacking a digest can still supply a verified message copy',
        () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      raw.first['assistantId'] = 'a';
      final draft = raw.first['draftAttachments'].single;
      draft.remove('hash');
      draft['base64Data'] = base64Encode(bytes);
      await prefs.setString('conversations', jsonEncode(raw));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      final restored = jsonDecode(check.conversations!)
          .first['messages']
          .single['attachments']
          .single;
      expect(await check.readVerified(restored['storagePath']), bytes);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      final message =
          container.read(conversationsProvider).single.messages.single;
      expect(
          await File('${tmp.path}/${message.attachments.single.storagePath}')
              .readAsBytes(),
          bytes);
    });

    test(
        'a pending file only affects applicable losses and can supply verified bytes',
        () async {
      final file = File('${tmp.path}/attachments/other.pending.123');
      await file.writeAsBytes(Uint8List(4));
      final first = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(first.issueCount, 0);
      expect(
          AttachmentRecovery.attachments(
              jsonDecode(first.conversations!).first as AttachmentJson),
          isEmpty);
      await file.writeAsBytes(bytes);
      final second = (await BackupService.checkExportAttachments(chatOnly))!;
      expect(second.issueCount, 0);
      expect(await second.readVerified(second.files.keys.single), bytes);
      await AttachmentRecovery.run();
      expect(files(), hasLength(2));
      expect(
          await File('${tmp.path}/${files().first['storagePath']}')
              .readAsBytes(),
          bytes);
      expect(await file.readAsBytes(), bytes);
    });

    test('a compressed draft can match a different missing original', () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      raw.first['assistantId'] = 'a';
      final draft = raw.first['draftAttachments'].single;
      draft['hash'] = AttachmentStorage.computeHash(Uint8List(4));
      draft['fileSize'] = 4;
      draft['storagePath'] = 'attachments/large';
      draft['base64Data'] = base64Encode(bytes);
      await File('${tmp.path}/attachments/large').writeAsBytes(Uint8List(4));
      await prefs.setString('conversations', jsonEncode(raw));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      final restored = jsonDecode(check.conversations!)
          .first['messages']
          .single['attachments']
          .single;
      expect(await check.readVerified(restored['storagePath']), bytes);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      final message =
          container.read(conversationsProvider).single.messages.single;
      expect(
          await File('${tmp.path}/${message.attachments.single.storagePath}')
              .readAsBytes(),
          bytes);
    });

    test('a legacy edit can supply a different digest despite stale metadata',
        () async {
      final raw = jsonDecode(prefs.getString('conversations')!) as List;
      raw.first['assistantId'] = 'a';
      final draft = raw.first['draftAttachments'].single;
      draft['hash'] = AttachmentStorage.computeHash(Uint8List(4));
      draft['fileSize'] = 4;
      draft['storagePath'] = 'temp_edited/edited_123_photo.jpg';
      await File('${tmp.path}/edited_123_photo.jpg').writeAsBytes(bytes);
      await prefs.setString('conversations', jsonEncode(raw));
      final check = (await BackupService.checkExportAttachments(chatOnly))!;
      final restored = jsonDecode(check.conversations!)
          .first['messages']
          .single['attachments']
          .single;
      expect(await check.readVerified(restored['storagePath']), bytes);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await container.read(conversationsProvider.notifier).recoverAttachments();
      final message =
          container.read(conversationsProvider).single.messages.single;
      expect(
          await File('${tmp.path}/${message.attachments.single.storagePath}')
              .readAsBytes(),
          bytes);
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
    final root = Directory('${tmp.path}/attachments');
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
