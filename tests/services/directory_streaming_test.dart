@TestOn('vm')
library;

import 'package:archive/archive.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/backup_service.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/startup_preferences.dart';
import 'package:stroom/utils/text_manifest.dart';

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
  late Directory base;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    base = await Directory.systemTemp.createTemp('stroom-streaming-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(base.path);
    StartupPreferences.debugUseLegacyPreferencesForTesting = true;
    DirectoryMode.enabled = true;
    AppStorage.resetCache();
    addTearDown(() async {
      DirectoryMode.enabled = false;
      StartupPreferences.debugUseLegacyPreferencesForTesting = false;
      PathProviderPlatform.instance = previous;
      AppStorage.resetCache();
      await base.delete(recursive: true);
    });
  });
  test(
    'fresh library sees a thousand external files without a database',
    () async {
      final folder =
          await Directory('${base.path}/texts/课堂').create(recursive: true);
      for (var i = 0; i < 1000; i++) {
        File('${folder.path}/$i.md').writeAsStringSync('lesson $i');
      }
      expect(await TextManifest.loadRecordsStrict(), hasLength(1000));
      await File('${folder.path}/10.md').rename('${folder.path}/external.txt');
      final files = (await TextManifest.loadRecordsStrict()).map((e) => e.id);
      expect(files, contains('课堂/external.txt'));
      expect(files, isNot(contains('课堂/10.md')));
      expect(base.listSync().length, 1);
    },
  );
  test(
      'streaming restore opens the restored task output and leaves unselected files alone',
      () async {
    const selection = BackupSelection(
      chatRecordsAndAttachments: false,
      settings: false,
      pictures: false,
      audio: false,
      videos: false,
      texts: true,
      tasks: true,
      ankiData: false,
      browserCookies: false,
    );
    final store = await DirectoryMode.store('texts');
    await store.createFolder('notes');
    await store.createFolder('notes/empty');
    await store.write('notes/test.md', utf8.encode('original'));
    final output = await store.nativePath('notes/test.md');
    final taskFile = File('${base.path}/background/tasks.json');
    await taskFile.create(recursive: true);
    await taskFile.writeAsString(
      jsonEncode([
        {
          'id': 'job',
          'type': 'ocr',
          'createdAt': DateTime.now().toIso8601String(),
          'title': 'Test',
          'status': 'completed',
          'steps': [],
          'downloadedFilePath': output,
          'outputVersion': await store.version('notes/test.md'),
        },
      ]),
    );
    final attachments = await DirectoryMode.store('attachments');
    await attachments.createFolder('draft');
    await attachments.write('draft/report.pdf', utf8.encode('original input'));
    const owned = 'attachments/draft/report.pdf';
    final executions = File('${base.path}/task_flows/executions.json');
    await executions.create(recursive: true);
    await executions.writeAsString(
      jsonEncode([
        {
          'id': 'run',
          'inputText': '${base.path}/$owned',
          'inputStoragePath': owned,
          'inputFileVersion': 'old',
          'initialInputs': [
            {
              'text': '${base.path}/$owned',
              'ownedStoragePath': owned,
              'fileVersion': 'old',
            },
          ],
        },
      ]),
    );
    final zip = '${base.path}/archive.zip';
    await BackupService.createBackup(outputPath: zip, selection: selection);
    await store.delete('notes');
    await taskFile.delete();
    await executions.delete();
    await attachments.delete('draft');
    final other = await DirectoryMode.store('pictures');
    await other.write('keep.png', utf8.encode('keep'));
    await BackupService.restoreBackup(
      zip,
      selection: selection,
      skipPostRestoreMigration: true,
    );
    expect(await store.read('notes/test.md'), utf8.encode('original'));
    expect(
      (await store.list('notes')).map((e) => e.path),
      contains('notes/empty'),
    );
    final task = (jsonDecode(await taskFile.readAsString()) as List).single;
    final run = (jsonDecode(await executions.readAsString()) as List).single;
    expect(run['inputStoragePath'], owned);
    expect(run['inputText'], '${base.path}/$owned');
    expect(run['initialInputs'][0]['ownedStoragePath'], owned);
    expect(
      run['inputFileVersion'],
      await attachments.version('draft/report.pdf'),
    );
    expect(run['initialInputs'][0]['fileVersion'], run['inputFileVersion']);
    expect(
      await attachments.read('draft/report.pdf'),
      utf8.encode('original input'),
    );
    expect(task['downloadedFilePath'], output);
    expect(task['outputVersion'], await store.version('notes/test.md'));
    expect(await other.read('keep.png'), utf8.encode('keep'));
  });

  test(
      'legacy streaming ZIP remaps both draft and message attachments without clobbering sources',
      () async {
    final archive = Archive();
    void add(String name, List<int> data) =>
        archive.addFile(ArchiveFile(name, data.length, data));
    void json(String name, Object data) =>
        add(name, utf8.encode(jsonEncode(data)));
    json('manifest.json', {
      'version': 2,
      'createdAt': DateTime(2025).toIso8601String(),
      'appVersion': 'legacy-test',
      'dataParts': ['chat'],
    });
    json('chat_data.json', {
      'conversations': jsonEncode([
        {
          'id': 'c1',
          'messages': [
            {
              'id': 'm1',
              'attachments': [
                {'fileName': 'b.txt', 'storagePath': 'attachments/a.txt'},
              ],
            },
          ],
          'draftAttachments': [
            {'fileName': 'notes.txt', 'storagePath': 'attachments/b.txt'},
          ],
        },
      ]),
    });
    add('attachments/a.txt', [1]);
    add('attachments/b.txt', [2]);
    final zip = File('${base.path}/old.zip');
    await zip.writeAsBytes(ZipEncoder().encode(archive));
    await BackupService.restoreBackup(
      zip.path,
      selection: const BackupSelection(
        chatRecordsAndAttachments: true,
        settings: false,
        pictures: false,
        audio: false,
        videos: false,
        texts: false,
        tasks: false,
        ankiData: false,
        browserCookies: false,
      ),
      skipPostRestoreMigration: true,
    );
    final restored = (jsonDecode(
      (await StartupPreferences.getString('conversations'))!,
    ) as List)
        .single;
    expect(
      restored['messages'][0]['attachments'][0]['storagePath'],
      'attachments/b (2).txt',
    );
    expect(
      restored['draftAttachments'][0]['storagePath'],
      'attachments/notes.txt',
    );
    final store = await DirectoryMode.store('attachments');
    expect(await store.read('b (2).txt'), [1]);
    expect(await store.read('notes.txt'), [2]);
  });
}
