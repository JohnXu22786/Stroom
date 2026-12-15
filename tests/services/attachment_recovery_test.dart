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
  @override
  Future<String> getApplicationDocumentsPath() async => path;
  @override
  Future<String> getTemporaryPath() async => path;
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
