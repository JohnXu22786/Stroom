import 'dart:async';
import 'package:stroom/task_flow/services/block_executors/chat_executor.dart'
    show prepareFlowChatMessage;
import 'package:stroom/task_flow/services/task_flow_input_cleanup.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/pages/asr_page.dart' show SelectedAudio;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/pages/audio_separation_page.dart';
import 'package:stroom/pages/audio_player_page.dart';
import 'package:stroom/utils/audio_source_text_saver.dart';
import 'package:stroom/pages/unified_task_list/task_flow_card.dart';
import 'package:stroom/task_flow/services/flow_temporary_artifact_storage.dart';
import 'package:stroom/pages/unified_task_list/file_opener.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/task_provider.dart' show taskListProvider;
import 'package:stroom/services/asr_result_saver.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/ocr_result_saver.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/task_references.dart';
import 'package:stroom/task_flow/models/flow_payload.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/services/task_flow_validator.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/file_record.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/services/directory_library.dart';
import 'package:stroom/utils/web_file_store.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String> getApplicationDocumentsPath() async => path;
}

class _PlayerObserver extends NavigatorObserver {
  late final Completer<MaterialPageRoute<dynamic>> player;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is MaterialPageRoute<dynamic>) {
      player.complete(route);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs;
  final bytes = Uint8List.fromList([1, 2, 3]);
  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    if (!kIsWeb) {
      docs = await Directory.systemTemp.createTemp();
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(docs.path);
      addTearDown(() => PathProviderPlatform.instance = previous);
    }
    AppStorage.resetCache();
    DirectoryMode.enabled = true;
    AttachmentStorage.directoryMode = true;
  });
  tearDown(() async {
    DirectoryMode.prepareChange = null;
    DirectoryMode.enabled = AttachmentStorage.directoryMode = false;
    AppStorage.resetCache();
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase('stroom_directories');
    } else {
      await docs.delete(recursive: true);
    }
  });

  test('conversation migration rewrites attachment paths without editing text',
      () {
    final conversation = <String, dynamic>{
      'messages': [
        {
          'text': 'attachments/old.png is mentioned here',
          'attachments': [
            {'storagePath': 'attachments/old.png', 'fileName': 'old.png'},
          ],
        },
      ],
      'draftAttachments': [
        {'thumbnailPath': 'attachments/old.png', 'fileName': 'old.png'},
      ],
    };

    expect(
        TaskReferences('attachments', 'old.png', 'new.png')
            .conversation(conversation),
        isTrue);
    expect(conversation['messages'][0]['text'],
        'attachments/old.png is mentioned here');
    expect(conversation['messages'][0]['attachments'][0]['storagePath'],
        'attachments/new.png');
    expect(conversation['draftAttachments'][0]['thumbnailPath'],
        'attachments/new.png');
  });

  test('unified files changes update all library-specific relative schemas',
      () {
    final synthesis = <String, dynamic>{
      'folder': 'old/sub',
      'replaceRecordId': 'old/item.wav',
      'customParams': {'saveFolder': 'old'},
      'downloadedFilePath': 'files/old/item.wav',
    };
    final background = <String, dynamic>{
      'resultFolder': 'old/sub',
      'retryData': {'saveFolder': 'old'},
      'downloadedFilePath': 'files/old/result.txt',
    };
    final catcatch = <String, dynamic>{
      'metadata': {'videoFolder': 'old', 'audioFolder': 'old/sub'},
    };
    final flow = <String, dynamic>{
      'blocks': [
        {
          'typeKey': 'ocr',
          'params': {'saveFolder': 'old'}
        },
        {
          'typeKey': 'tts',
          'params': {'saveFolder': 'old/sub'}
        },
      ],
    };
    final change = TaskReferences('files', 'old', 'new');

    expect(change.synthesis(synthesis), isTrue);
    expect(change.background(background), isTrue);
    expect(change.catcatch(catcatch), isTrue);
    expect(change.flow(flow), isTrue);
    expect(synthesis, {
      'folder': 'new/sub',
      'replaceRecordId': 'new/item.wav',
      'customParams': {'saveFolder': 'new'},
      'downloadedFilePath': 'files/new/item.wav',
    });
    expect(background['resultFolder'], 'new/sub');
    expect(background['retryData']['saveFolder'], 'new');
    expect(background['downloadedFilePath'], 'files/new/result.txt');
    expect(catcatch['metadata'], {
      'videoFolder': 'new',
      'audioFolder': 'new/sub',
    });
    expect(flow['blocks'].map((b) => b['params']['saveFolder']),
        ['new', 'new/sub']);
  });

  test('unified file changes update typed Web task and workflow paths',
      () async {
    DirectoryMode.unified = true;
    addTearDown(() => DirectoryMode.unified = false);
    final change = TaskReferences('files', 'old', 'new');
    final synthesis = <String, dynamic>{
      'downloadedFilePath': 'texts/old/synthesis.txt',
    };
    expect(change.synthesis(synthesis), isTrue);
    expect(synthesis['downloadedFilePath'], 'texts/new/synthesis.txt');

    final catcatch = <String, dynamic>{
      'downloadedFilePath': 'videos/old/clip.mp4',
      'metadata': {'nativeRegisteredPath': 'videos/old/registered.mp4'},
    };
    expect(change.catcatch(catcatch), isTrue);
    expect(catcatch['downloadedFilePath'], 'videos/new/clip.mp4');
    expect(catcatch['metadata']['nativeRegisteredPath'],
        'videos/new/registered.mp4');

    final execution = <String, dynamic>{
      'subTasks': [
        {
          'result': {'fileReference': 'pictures/old/image.png'},
        },
      ],
    };
    expect(change.execution(execution), isTrue);
    expect(execution['subTasks'][0]['result']['fileReference'],
        'pictures/new/image.png');

    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await notifier.restoreFromPersistence();
    await FileManifest.library.createFolder('old');
    await FileManifest.library.save('old', 'output', 'wav', bytes);
    final id = notifier.addTask(type: BackgroundTaskType.ocr, title: 'web');
    notifier.completeTask(id,
        downloadedFilePath: 'tts_audio/old/output.wav',
        outputVersion: 'same-file-version');
    DirectoryMode.prepareChange = (root, from, to) async {
      final references = TaskReferences(root, from, to,
          documentsPath: kIsWeb ? null : docs.path);
      DirectoryMode.rollback = references.rollback;
      await notifier.updateReferences(references);
    };
    await FileManifest.library.renameFolder('old', 'new');
    expect(
        notifier.taskById(id)!.downloadedFilePath, 'tts_audio/new/output.wav');
    await FileManifest.library.delete('new/output.wav');
    expect(notifier.taskById(id)!.downloadedFilePath, isNull);

    expect(change.resolved('texts/older/synthesis.txt'),
        'texts/older/synthesis.txt');
    expect(change.resolved('attachments/old/source.txt'),
        'attachments/old/source.txt');
    expect(
        TaskReferences('files', 'old', null)
            .resolved('tts_audio/old/output.txt'),
        isNull);
    if (!kIsWeb) {
      final nativePath = [
        docs.path,
        'texts',
        'old',
        'synthesis.txt',
      ].join(Platform.pathSeparator);
      expect(
        TaskReferences('files', 'old', 'new', documentsPath: docs.path)
            .resolved(nativePath),
        [
          docs.path,
          'texts',
          'new',
          'synthesis.txt',
        ].join(Platform.pathSeparator),
      );
    }
  });

  test('unified file references preserve root and folder boundaries', () {
    final row = <String, dynamic>{
      'downloadedFilePath': 'files/older/result.txt',
      'unrelatedPath': 'videos/old/result.mp4',
      'resultFolder': 'old/sub',
    };

    expect(TaskReferences('files', 'old', 'new').background(row), isTrue);
    expect(row, {
      'downloadedFilePath': 'files/older/result.txt',
      'unrelatedPath': 'videos/old/result.mp4',
      'resultFolder': 'new/sub',
    });
  });

  test('destination root rewrite is scoped to matching old root paths', () {
    final row = <String, dynamic>{
      'resultFolder': 'old/sub',
      'downloadedFilePath': 'texts/old/sub/result.txt',
      'unrelatedPath': 'videos/old/sub/result.txt',
      'text': 'texts/old/sub/result.txt',
    };
    final change =
        TaskReferences('texts', 'old', 'new', destinationRoot: 'files');

    expect(change.background(row), isTrue);
    expect(row['resultFolder'], 'new/sub');
    expect(row['downloadedFilePath'], 'files/new/sub/result.txt');
    expect(row['unrelatedPath'], 'videos/old/sub/result.txt');
    expect(row['text'], 'texts/old/sub/result.txt');
  });

  test('destination root rewrite updates execution input text paths', () {
    final row = <String, dynamic>{
      'inputManifestType': 'audio',
      'inputManifestStoragePath': 'old/song.mp3',
      'inputText': 'tts_audio/old/song.mp3',
    };
    final change =
        TaskReferences('tts_audio', 'old', 'new', destinationRoot: 'files');

    expect(change.execution(row), isTrue);
    expect(row['inputManifestStoragePath'], 'new/song.mp3');
    expect(row['inputText'], 'files/new/song.mp3');
  });

  test(
      'destination root changes execution text paths for unchanged relative path',
      () {
    final row = <String, dynamic>{
      'inputManifestType': 'audio',
      'inputManifestStoragePath': 'same/song.mp3',
      'inputText': 'tts_audio/same/song.mp3',
    };
    final change =
        TaskReferences('tts_audio', 'same', 'same', destinationRoot: 'files');

    expect(change.execution(row), isTrue);
    expect(row['inputManifestStoragePath'], 'same/song.mp3');
    expect(row['inputText'], 'files/same/song.mp3');
  });

  test('destination root handles native absolute paths and exact boundaries',
      () {
    const documents = '/documents';
    final change = TaskReferences('texts', 'old', 'new',
        documentsPath: documents, destinationRoot: 'files');

    expect(change.resolved('/documents/texts/old/a.txt'),
        '/documents/files/new/a.txt');
    expect(change.resolved('/documents/texts/older/a.txt'),
        '/documents/texts/older/a.txt');
    expect(change.resolved('/other/texts/old/a.txt'), '/other/texts/old/a.txt');
  });

  test('most specific reference mapping wins over parent folder mapping', () {
    final mappings = [
      TaskReferences('texts', 'old', 'moved'),
      TaskReferences('videos', 'old/clip.mp4', 'special/clip.mp4'),
      TaskReferences('texts', 'old/child', 'child-target'),
    ];

    expect(
        TaskReferences.remapRelative('texts', 'old/child/item.txt', mappings),
        'child-target/item.txt');
    expect(TaskReferences.remapRelative('texts', 'old/other.txt', mappings),
        'moved/other.txt');
    expect(TaskReferences.remapRelative('videos', 'old/clip.mp4', mappings),
        'special/clip.mp4');
    expect(TaskReferences.remapRelative('pictures', 'old/clip.mp4', mappings),
        'old/clip.mp4');
    expect(
        TaskReferences.remapRelative('texts', 'old/child/item.txt',
            [TaskReferences('texts', 'old', null)]),
        isNull);
  });

  if (kIsWeb) {
    test('early Web snapshots upgrade once without replacing newer tasks',
        () async {
      const key = 'synthesis/tasks.json';
      const other = 'task_flows/flows.json';
      const recovery = 'task_snapshots_recovery/$other';
      addTearDown(() async {
        for (final path in [
          key,
          other,
          'task_snapshots/$key',
          'task_snapshots/$other',
          recovery
        ]) {
          await WebFileStore.delete(path);
        }
      });
      await WebFileStore.delete(key);
      await WebFileStore.write(
          'task_snapshots/$key', utf8.encode('[{"id":"old"}]'));
      await WebFileStore.write(
          'task_snapshots/$other', utf8.encode('[{"id":"first"}]'));
      await WebTaskSnapshots.save(other, '[{"id":"new"}]');
      await WebFileStore.migrateTaskSnapshots();
      expect(await WebTaskSnapshots.load(key), '[{"id":"old"}]');
      expect(await WebTaskSnapshots.load(other), '[{"id":"new"}]');
      expect(utf8.decode((await WebFileStore.read(recovery))!),
          '[{"id":"first"}]');
      await WebFileStore.delete(key);
      await WebFileStore.migrateTaskSnapshots();
      expect(await WebTaskSnapshots.load(key), isNull);
    });
  }

  if (kIsWeb)
    test('malformed synthesis rows survive a Web snapshot', () async {
      const key = 'synthesis/tasks.json';
      final rows = [
        {'broken': true}
      ];
      await WebTaskSnapshots.save(key, jsonEncode(rows));
      addTearDown(() => WebFileStore.delete(key));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(taskListProvider.notifier);
      await notifier.restoreFromPersistence();
      expect(await notifier.clearDownloadedFilePath('missing'), isTrue);
      expect(jsonDecode((await WebTaskSnapshots.load(key))!), rows);
    });

  if (kIsWeb)
    test('browser extracts AAC into a named library output', () async {
      final notifier = BackgroundTaskNotifier();
      addTearDown(() async {
        notifier.dispose();
        await notifier.pendingPersistence;
      });
      await notifier.restoreFromPersistence();
      // 10 ms of mono silence in an MP4 container, generated with ffmpeg.
      final sample = base64Decode(
          'AAAAHGZ0eXBpc29tAAACAGlzb21pc28ybXA0MQAAAAhmcmVlAAAAEG1kYXQBGCAHARggBw'
          'AAAuptb292AAAAbG12aGQAAAAAAAAAAAAAAAAAAAPoAAAACgABAAABAAAAAAAAAAAAAAAA'
          'AQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
          'AAAAAAAAAAAAACAAACOXRyYWsAAABcdGtoZAAAAAMAAAAAAAAAAAAAAAEAAAAAAAAACgAA'
          'AAAAAAAAAAAAAQEAAAAAAQAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAEAAAAAAAA'
          'AAAAAAAAAAACRlZHRzAAAAHGVsc3QAAAAAAAAAAQAAAAoAAAQAAAEAAAAAAbFtZGlhAAAA'
          'IG1kaGQAAAAAAAAAAAAAAAAAAD6AAAAEoFXEAAAAAAAtaGRscgAAAAAAAAAAc291bgAAAA'
          'AAAAAAAAAAAFNvdW5kSGFuZGxlcgAAAAFcbWluZgAAABBzbWhkAAAAAAAAAAAAAAAkZGlu'
          'ZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAAEgc3RibAAAAH5zdHNkAAAAAAAAAA'
          'EAAABubXA0YQAAAAAAAAABAAAAAAAAAAAAAQAQAAAAAD6AAAAAAAA2ZXNkcwAAAAADgICA'
          'JQABAASAgIAXQBUAAAAAAQ2IAAADYAWAgIAFFAhW5QAGgICAAQIAAAAUYnRydAAAAAAAAQ'
          '2IAAADYAAAACBzdHRzAAAAAAAAAAIAAAABAAAEAAAAAAEAAACgAAAAHHN0c2MAAAAAAAAA'
          'AQAAAAEAAAACAAAAAQAAABRzdHN6AAAAAAAAAAQAAAACAAAAFHN0Y28AAAAAAAAAAQAAAC'
          'wAAAAac2dwZAEAAAByb2xsAAAAAgAAAAH//wAAABxzYmdwAAAAAHJvbGwAAAABAAAAAgAA'
          'AAEAAAA9dWR0YQAAADVtZXRhAAAAAAAAACFoZGxyAAAAAAAAAABtZGlyYXBwbAAAAAAAAA'
          'AAAAAAAAhpbHN0');
      // ignore: invalid_use_of_visible_for_testing_member
      await runAudioSeparationForTesting(
          videos: [SelectedVideo(bytes: sample, name: 'silent.mp4')],
          bgNotifier: notifier,
          saveFolder: '',
          errorPrefix: '');
      final saved = (await FileManifest.library.records()).single;
      expect(saved.name, contains('silent'));
      expect(saved.size, greaterThan(0));
    });

  test('chat collection rejects replacement during a preceding copy', () async {
    final items = <FlowPayload>[];
    for (final title in ['first', 'second']) {
      final output = await TextManifest.library
          .saveOutput(() => '', title, 'txt', utf8.encode('sample'));
      items.add(FlowPayload.fromValue(output.path, IOType.file,
          fileVersion: output.record.fileVersion));
    }
    var copies = 0;
    final removed = <String>[];
    // ignore: invalid_use_of_visible_for_testing_member
    AttachmentStorage.saveFileOverrideForTesting = (name, data) async {
      copies++;
      await (await TextManifest.library.store)
          .write('second.txt', utf8.encode('replacement'), replace: true);
      return 'attachments/copy.txt';
    };
    // ignore: invalid_use_of_visible_for_testing_member
    AttachmentStorage.deleteFileOverrideForTesting = (path) async {
      removed.add(path);
      return true;
    };
    addTearDown(() {
      // ignore: invalid_use_of_visible_for_testing_member
      AttachmentStorage.saveFileOverrideForTesting = null;
      // ignore: invalid_use_of_visible_for_testing_member
      AttachmentStorage.deleteFileOverrideForTesting = null;
    });
    await expectLater(
        prepareFlowChatMessage(FlowPayload.collection(items), 'flow'),
        throwsA(isA<FlowFileChanged>()));
    expect(copies, 1);
    expect(removed, ['attachments/copy.txt']);
  });

  test('regeneration refuses stale audio even if source text remains',
      () async {
    final library = FileManifest.library;
    final selected = await library.save('', 'old', 'wav', bytes,
        sourceText: utf8.encode('source'));
    final store = await library.store;
    await store.delete(selected.id);
    await expectLater(library.replacementVersion(selected),
        throwsA(isA<DirectoryEntryUnavailable>()));
    await store.write(selected.id, Uint8List(16));
    await expectLater(library.replacementVersion(selected),
        throwsA(isA<DirectoryEntryUnavailable>()));
    expect(await library.read('old.wav.txt'), utf8.encode('source'));
  });

  test(
      'companion changes preserve both files during regeneration and cancellation',
      () async {
    final library = FileManifest.library;
    final old = await library.saveOutput(() => '', 'voice', 'wav', bytes,
        sourceText: utf8.encode('old'));
    final selected = await library.replacementVersion(old.record);
    await library.saveSourceText(old.record.id, 'newer');
    await expectLater(library.delete(old.record.id, version: selected),
        throwsA(isA<DirectoryEntryUnavailable>()));
    await library.discard(old.record, sourceVersion: old.sourceVersion);
    expect(await library.read('voice.wav'), bytes);
    expect(await library.read('voice.wav.txt'), utf8.encode('newer'));
    final generated = await library.save('', 'sample', 'wav', bytes);
    await library.saveSourceText(generated.id, 'added');
    await library.discard(generated);
    expect(await library.read('sample.wav'), bytes);
    expect(await library.read('sample.wav.txt'), utf8.encode('added'));
  });

  test('owned cleanup keeps replaced and unverified attachments', () async {
    final store = await AttachmentStorage.directory;
    const path = 'attachments/copy.wav';
    await store.write('copy.wav', bytes);
    final original = await store.version('copy.wav');
    await store.write('copy.wav', Uint8List(12), replace: true);
    final notifier = TaskFlowExecutionNotifier();
    addTearDown(notifier.dispose);
    await notifier.cleanupInputStoragePaths([path], versions: {path: original});
    await notifier.cleanupInputStoragePaths([path]);
    await TaskFlowInputCleanup.enqueueAndRetry([path],
        versions: {path: original});
    expect(await store.fileSize('copy.wav'), 12);
    await TaskFlowInputCleanup.enqueueAndRetry([path],
        versions: {path: await store.version('copy.wav')});
    expect(await AttachmentStorage.directoryFileSize(path), isNull);
  });

  test('task output follows an app edit but never a replacement', () async {
    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      DirectoryMode.prepareTextEdit = null;
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await notifier.restoreFromPersistence();
    final library = TextManifest.library;
    final saved = await library.saveOutput(() => '', 'edit', 'txt', bytes);
    final id = notifier.addTask(type: BackgroundTaskType.ocr, title: 'edit');
    notifier.completeTask(id,
        downloadedFilePath: saved.path,
        outputVersion: saved.record.fileVersion);
    DirectoryMode.prepareTextEdit = (path, before, after) async {
      await notifier.updateReferences(TaskReferences('texts', path, path,
          documentsPath: kIsWeb ? null : docs.path,
          edit: (before: before, after: after)));
    };
    final edited =
        await library.replace('edit.txt', '', 'edit', 'txt', Uint8List(8));
    expect(notifier.taskById(id)!.outputVersion, edited.fileVersion);
    await (await library.store).write('edit.txt', Uint8List(9), replace: true);
    await library.replace('edit.txt', '', 'edit', 'txt', Uint8List(11));
    expect(notifier.taskById(id)!.outputVersion, edited.fileVersion);
  });

  test('text version rollback leaves original bytes on persistence failure',
      () async {
    addTearDown(() => DirectoryMode.prepareTextEdit = null);
    final library = TextManifest.library;
    final saved = await library.save('', 'report', 'txt', bytes);
    DirectoryMode.prepareTextEdit =
        (_, before, after) async => throw StateError('persistence');
    await expectLater(
        library.replace(saved.id, '', 'report', 'txt', Uint8List(9)),
        throwsStateError);
    expect(await library.read(saved.id), bytes);
    expect(await (await library.store).version(saved.id), saved.fileVersion);
  });

  test('text edit updates a typed unified output version only on exact match',
      () async {
    DirectoryMode.unified = true;
    addTearDown(() => DirectoryMode.unified = false);
    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await notifier.restoreFromPersistence();
    final current =
        notifier.addTask(type: BackgroundTaskType.ocr, title: 'typed');
    notifier.completeTask(current,
        downloadedFilePath: 'files/report.txt', outputVersion: 'before');
    final stale =
        notifier.addTask(type: BackgroundTaskType.ocr, title: 'stale');
    notifier.completeTask(stale,
        downloadedFilePath: 'files/report.txt', outputVersion: 'not-before');
    String? nativeId;
    if (!kIsWeb) {
      nativeId =
          notifier.addTask(type: BackgroundTaskType.ocr, title: 'native');
      notifier.completeTask(nativeId,
          downloadedFilePath:
              '${docs.path}${Platform.pathSeparator}files${Platform.pathSeparator}report.txt',
          outputVersion: 'before');
    }

    await notifier.updateReferences(TaskReferences(
        'texts', 'report.txt', 'report.txt',
        documentsPath: kIsWeb ? null : docs.path,
        edit: (before: 'before', after: 'after')));

    expect(notifier.taskById(current)!.outputVersion, 'after');
    expect(notifier.taskById(stale)!.outputVersion, 'not-before');
    if (nativeId != null) {
      expect(notifier.taskById(nativeId)!.outputVersion, 'after');
    }
    DirectoryMode.unified = false;
    final unrelatedFilesOutput = <String, dynamic>{
      'downloadedFilePath': 'files/report.txt',
      'outputVersion': 'before',
    };
    expect(
        TaskReferences('texts', 'report.txt', 'report.txt',
                documentsPath: kIsWeb ? null : docs.path,
                edit: (before: 'before', after: 'after'))
            .background(unrelatedFilesOutput),
        isFalse);
    expect(unrelatedFilesOutput['outputVersion'], 'before');
  });

  test('queued retry folder uses the committed destination', () async {
    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await notifier.restoreFromPersistence();
    await FileManifest.library.createFolder('old');
    final entered = Completer<void>(), release = Completer<void>();
    DirectoryMode.prepareChange = (root, from, to) async {
      entered.complete();
      await release.future;
    };
    final move = FileManifest.library.renameFolder('old', 'new');
    await entered.future;
    var folder = '';
    // ignore: invalid_use_of_visible_for_testing_member
    final run = runAudioSeparationForTesting(
        videos: [SelectedVideo(bytes: bytes, name: 'pending.mp4')],
        bgNotifier: notifier,
        saveFolder: 'old',
        errorPrefix: '',
        workerExtract: (_) async {
          // ignore: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
          folder = notifier.state.first.retryData!['saveFolder'];
          return (audioBytes: bytes, format: 'wav');
        });
    release.complete();
    await move;
    await run;
    expect(folder, 'new');
  });

  test('guarded input can read resolved nested picker copies', () async {
    final store = await AttachmentStorage.directory;
    await store.createFolder('folder');
    await store.write('folder/owned.wav', bytes);
    final input = FlowRunInput(
        text: 'attachments/folder/owned.wav',
        ownedStoragePath: 'attachments/folder/owned.wav',
        fileVersion: await store.version('folder/owned.wav'));
    Future<FlowPayload> current() async => FlowPayload.fromValue(
        await resolveTaskFlowInputReference(input), IOType.audio,
        fileVersion: input.fileVersion);
    final selected = await current();
    expect(await selected.readCurrent(current), bytes);
  });

  test('guarded input read follows a move and rejects replacement', () async {
    final saved =
        await FileManifest.library.saveOutput(() => '', 'source', 'wav', bytes);
    var path = saved.path;
    FlowPayload current() => FlowPayload.fromValue(path, IOType.audio,
        fileVersion: saved.record.fileVersion);
    final selected = current();
    await FileManifest.library.renameFile(saved.record.id, 'new');
    path = (await FileManifest.library.resolve('new.wav'))!;
    expect(await selected.readCurrent(() async => current()), bytes);
    await (await FileManifest.library.store)
        .write('new.wav', Uint8List(12), replace: true);
    await expectLater(
        selected.readCurrent(() async => current()), throwsFormatException);
  });

  test('typed child input follows its preceding checkpoint only', () {
    const old = 'tts_audio/old.wav';
    final children = [
      {'sourceIndex': 0, 'input': old},
      {'sourceIndex': 1, 'input': old}
    ];
    final row = {
      'subTasks': [
        {
          'result': {
            'items': [
              {'fileReference': old},
              {'text': old}
            ]
          }
        },
        {'childOperations': children}
      ]
    };
    TaskReferences('tts_audio', 'old.wav', 'new.wav').execution(row);
    expect(children.map((c) => c['input']), ['tts_audio/new.wav', old]);
    TaskReferences('tts_audio', 'new.wav', null).execution(row);
    expect(children.map((c) => c['input']), ['', old]);
  });

  test('pending move completes before checkpoint looks up producer', () async {
    final notifier = BackgroundTaskNotifier();
    await notifier.restoreFromPersistence();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    final id = notifier.addTask(type: BackgroundTaskType.asr, title: 'pending');
    final saved =
        await FileManifest.library.saveOutput(() => '', 'old', 'wav', bytes);
    notifier.completeTask(id,
        downloadedFilePath: saved.path,
        outputVersion: saved.record.fileVersion);
    final started = Completer<void>(), release = Completer<void>();
    DirectoryMode.prepareChange = (root, from, to) async {
      final change = TaskReferences(root, from, to,
          documentsPath: kIsWeb ? null : docs.path);
      DirectoryMode.rollback = change.rollback;
      await notifier.updateReferences(change);
      started.complete();
      await release.future;
    };
    final move = FileManifest.library.renameFile(saved.record.id, 'new');
    await started.future;
    final checkpoint = DirectoryMode.publish(() async {
      final task = notifier.taskById(id)!;
      return FlowPayload.fromValue(task.downloadedFilePath!, IOType.audio,
              fileVersion: task.outputVersion)
          .captureVersions();
    });
    release.complete();
    await move;
    expect((await checkpoint).fileReference, endsWith('new.wav'));
  });

  test('selected recording follows a move and rejects a replacement', () async {
    final record = await FileManifest.library.save('', 'sample', 'wav', bytes);
    final audio = SelectedAudio.recording(record, 'reselect');
    addTearDown(audio.releaseSource);
    await audio.validateFormatAndReleaseLoadedBytes();
    await FileManifest.library.renameFile(record.id, 'renamed');
    await audio.validateFormatAndReleaseLoadedBytes();
    await (await FileManifest.library.store)
        .write('renamed.wav', Uint8List(16), replace: true);
    await expectLater(audio.loadBytes(), throwsFormatException);
  });

  test('trusted producer version cannot be replaced during checkpoint capture',
      () async {
    final saved =
        await FileManifest.library.saveOutput(() => '', 'sample', 'wav', bytes);
    final payload = FlowPayload.fromValue(saved.path, IOType.audio,
        fileVersion: saved.record.fileVersion);
    await (await FileManifest.library.store)
        .write(saved.record.id, Uint8List(17), replace: true);
    await expectLater(payload.captureVersions(), throwsFormatException);
  });

  test('move waits for the task to publish its result', () async {
    await FileManifest.library.createFolder('old');
    late Future<void> move;
    var published = false;
    DirectoryMode.prepareChange = (root, from, to) async {
      expect(published, isTrue);
    };
    await DirectoryMode.publish(() async {
      final saved = await FileManifest.library.saveOutput(
          () => 'old', 'sample', 'wav', bytes, afterWrite: () async {
        move = FileManifest.library.renameFolder('old', 'new');
      });
      expect(saved.path, endsWith('old/sample.wav'));
      published = true;
    });
    await move;
    expect(await FileManifest.library.read('new/sample.wav'), bytes);
  });

  test('rollback restores version and path after a concurrent task update',
      () async {
    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await notifier.restoreFromPersistence();
    final id =
        notifier.addTask(type: BackgroundTaskType.asr, title: 'rollback');
    notifier.completeTask(id,
        downloadedFilePath: 'texts/sample.txt', outputVersion: 'old');
    final change = TaskReferences('texts', 'sample.txt', null);
    await notifier.updateReferences(change);
    notifier.setResult(id, 'updated');
    await change.rollback();
    expect(notifier.taskById(id)!.downloadedFilePath, 'texts/sample.txt');
    expect(notifier.taskById(id)!.outputVersion, 'old');
  });

  test('audio batch follows folder moves during navigation and extraction',
      () async {
    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await notifier.restoreFromPersistence();
    await FileManifest.library.createFolder('old');
    int i = 0;
    // ignore: invalid_use_of_visible_for_testing_member
    await runAudioSeparationForTesting(
        videos: [
          for (final name in ['a.mp4', 'b.mp4'])
            SelectedVideo(bytes: bytes, name: name)
        ],
        bgNotifier: notifier,
        saveFolder: 'old',
        transition: FileManifest.library.renameFolder('old', 'interim'),
        errorPrefix: '',
        workerExtract: (_) async {
          if (i++ == 0)
            await FileManifest.library.renameFolder('interim', 'new');
          return (audioBytes: bytes, format: 'wav');
        });
    expect((await FileManifest.library.records()).map((r) => r.folder),
        ['new', 'new']);
  });

  test(
      'typed nested inputs and output references follow only the selected subtree',
      () {
    final map = <String, dynamic>{
      'inputManifestStoragePath': 'a/song.mp3',
      'inputManifestType': 'audio',
      'inputText': 'tts_audio/a/song.mp3',
      'initialInputs': [
        {
          'manifestStoragePath': 'a/song.mp3',
          'manifestType': 'video',
          'text': 'videos/a/song.mp3'
        },
        {'text': 'tts_audio/a/song.mp3'},
      ],
      'subTasks': [
        {
          'result': {
            'items': [
              {
                'fileReference': 'tts_audio/a/song.mp3',
                'text': 'tts_audio/a/song.mp3'
              },
              {'fileReference': 'tts_audio/aa/song.mp3'}
            ]
          }
        }
      ],
      'snapshot': {
        'flow': {
          'blocks': [
            {
              'typeKey': 'tts',
              'params': {'saveFolder': 'a/set'}
            }
          ]
        }
      },
    };
    final change = TaskReferences('tts_audio', 'a', 'b');
    expect(change.execution(map), isTrue);
    expect(map['inputText'], 'tts_audio/b/song.mp3');
    expect(map['inputManifestStoragePath'], 'b/song.mp3');
    expect(map['initialInputs'][0]['manifestStoragePath'], 'a/song.mp3');
    expect(map['initialInputs'][1]['text'], 'tts_audio/a/song.mp3');
    final items = map['subTasks'][0]['result']['items'];
    expect(items[0]['fileReference'], 'tts_audio/b/song.mp3');
    expect(items[0]['text'], 'tts_audio/a/song.mp3');
    expect(items[1]['fileReference'], 'tts_audio/aa/song.mp3');
    expect(
        map['snapshot']['flow']['blocks'][0]['params']['saveFolder'], 'b/set');
  });

  test(
      'saved input rejects replacement and retains its version through a rename',
      () async {
    final saved = await FileManifest.library.save('', 'song', 'mp3', bytes);
    final input = FlowRunInput(
        text: 'tts_audio/song.mp3',
        manifestStoragePath: saved.id,
        manifestType: FlowInputManifestType.audio,
        fileVersion: saved.fileVersion);
    final row = input.toMap();
    await FileManifest.library.renameFile(saved.id, 'other');
    TaskReferences('tts_audio', saved.id, 'other.mp3').input(row);
    final retried = FlowRunInput.fromMap(row);
    expect(await resolveTaskFlowInputReference(retried), endsWith('other.mp3'));
    await (await FileManifest.library.store)
        .write('other.mp3', Uint8List(13), replace: true);
    await expectLater(resolveTaskFlowInputReference(retried),
        throwsA(isA<FileSystemException>()));
  });

  test('cancelled audio separation preserves unrelated existing output',
      () async {
    await FileManifest.library.save('', 'recording', 'wav', bytes);
    var checks = 0;
    // ignore: invalid_use_of_visible_for_testing_member
    final path = await saveAudioSeparationFile(bytes,
        format: 'wav',
        displayName: 'recording',
        saveFolder: '',
        shouldSave: () => ++checks == 1);
    expect(path, isNull);
    expect((await FileManifest.library.records()).single.id, 'recording.wav');
  });

  test('deletion prevents retry against a new file at the old path', () async {
    final map = const FlowRunInput(
            text: 'tts_audio/song.mp3',
            fileVersion: '3:1234',
            manifestStoragePath: 'song.mp3',
            manifestType: FlowInputManifestType.audio)
        .toMap();
    TaskReferences('tts_audio', 'song.mp3', null).input(map);
    await FileManifest.library.save('', 'song', 'mp3', bytes);
    await expectLater(resolveTaskFlowInputReference(FlowRunInput.fromMap(map)),
        throwsA(isA<FileSystemException>()));
  });

  test(
      'failed reference update preserves audio and companion on rename and delete',
      () async {
    await FileManifest.library
        .save('', 'song', 'mp3', bytes, sourceText: bytes);
    DirectoryMode.prepareChange =
        (root, from, to) async => throw StateError('storage full');
    await expectLater(
        FileManifest.library.renameFile('song.mp3', 'other'), throwsStateError);
    await expectLater(
        FileManifest.library.delete('song.mp3'), throwsStateError);
    expect(await FileManifest.library.read('song.mp3'), bytes);
    expect(await FileManifest.library.read('song.mp3.txt'), bytes);
    expect(await FileManifest.library.read('other.mp3'), isNull);
  });

  test('ASR and OCR retain collision allocated text paths', () async {
    final notifier = BackgroundTaskNotifier();
    addTearDown(() async {
      notifier.dispose();
      await notifier.pendingPersistence;
    });
    await TextManifest.library.createFolder('out');
    final asr = notifier.addTask(type: BackgroundTaskType.asr, title: 'asr');
    final ocr = notifier.addTask(type: BackgroundTaskType.ocr, title: 'ocr');
    final first = await AsrResultSaver(
            taskId: asr,
            notifier: notifier,
            title: 'note',
            folder: 'out',
            cancelToken: CancelToken(),
            onSaved: () {})
        .saveResult('one', format: 'txt');
    final second = await OcrResultSaver(
            taskId: ocr,
            notifier: notifier,
            title: 'note',
            folder: 'out',
            onSaved: () {})
        .saveResult('two', isComplete: true);
    expect(first, endsWith('texts/out/note.txt'));
    expect(second, isNot(first));
    expect(notifier.taskById(ocr)!.downloadedFilePath, second);
    expect(await TextManifest.readText('out/note.txt'), 'one');
  });

  test('owned input never falls back to a same-name file in another folder',
      () async {
    final store = await AttachmentStorage.directory;
    await store.createFolder('pick');
    await store.write('pick/a.png', bytes);
    await store.write('a.png', bytes);
    const input =
        FlowRunInput(text: 'a.png', ownedStoragePath: 'attachments/pick/a.png');
    expect(await resolveTaskFlowInputReference(input),
        endsWith('attachments/pick/a.png'));
    await store.delete('pick/a.png');
    await expectLater(resolveTaskFlowInputReference(input),
        throwsA(isA<FileSystemException>()));
  });

  test('temporary checkpoint hides only matching duplicate opens', () {
    const artifact = FlowTemporaryArtifact(
        executionId: 'exec', blockId: 'step', reference: 'temp/file.wav');
    final step = FlowSubTask(
        blockTypeKey: 'tts',
        blockLabel: 'TTS',
        subTaskId: 's',
        subTaskType: 'synthesis',
        result: FlowPayload.collection([
          FlowPayload.file(
              type: IOType.audio,
              fileReference: artifact.reference,
              temporaryArtifact: artifact),
          FlowPayload.file(
              type: IOType.audio, fileReference: 'tts_audio/file.wav'),
        ]));
    expect(isTemporaryFlowOutput(step, artifact.reference), isTrue);
    expect(isTemporaryFlowOutput(step, 'tts_audio/file.wav'), isFalse);
  });

  void pickerTest<T extends FileRecord>(
      DirectoryLibrary<T> library, String format) {
    test('picker refuses a replaced $format selection', () async {
      final record = await library.save('', 'picker', format, bytes);
      expect(await library.readSelected(record), bytes);
      await (await library.store)
          .write(record.id, Uint8List(10), replace: true);
      expect(await library.readSelected(record), isNull);
    });
  }

  pickerTest(ImageManifest.library, 'png');
  pickerTest(VideoManifest.library, 'mp4');
  pickerTest(TextManifest.library, 'txt');

  test('orphan source files reserve audio output names', () async {
    final library = FileManifest.library;
    final store = await library.store;
    await store.write('clip.wav.txt', bytes);
    await store.write('Clip (2).WAV.TXT', bytes);
    final saved = await library.saveOutput(
        () => '', 'clip', 'wav', Uint8List(5),
        sourceText: Uint8List(6));
    expect(saved.record.id, 'clip (3).wav');
    expect(await store.read('clip.wav.txt'), bytes);
    expect(await store.read('clip (3).wav.txt'), Uint8List(6));
    if (!kIsWeb) {
      final source = await File('${docs.path}/source').writeAsBytes(bytes);
      final imported = await library.importNativeFile(
          source.path, '', 'clip', 'wav', () => false);
      expect(imported.id, 'clip (4).wav');
    }
  });

  test('source upload preserves new and changed companions', () async {
    final library = FileManifest.library;
    final audio = await library.save('', 'player', 'wav', bytes);
    final store = await library.store;
    final empty = await library.sourceVersion(audio.id);
    await store.write('player.wav.txt', bytes);
    Future<void> save(String version, {void Function(String)? saved}) =>
        saveAudioSourceText(audio.id, 'edited',
            expectedVersion: audio.fileVersion,
            expectedSource: version,
            onSaved: saved);
    await expectLater(save(empty), throwsA(isA<DirectoryEntryUnavailable>()));
    final old = await library.sourceVersion(audio.id);
    late String updated;
    await save(old, saved: (version) => updated = version);
    expect(updated, await library.sourceVersion(audio.id));
    await store.write('player.wav.txt', bytes, replace: true);
    await expectLater(save(updated), throwsA(isA<DirectoryEntryUnavailable>()));
    expect(await library.read('player.wav.txt'), bytes);
  });

  testWidgets('unified audio-only container reads through the player',
      (tester) async {
    final previous = DirectoryMode.unified;
    DirectoryMode.unified = true;
    addTearDown(() => DirectoryMode.unified = previous);
    final observer = _PlayerObserver();
    await tester.pumpWidget(MaterialApp(
        navigatorObservers: [observer],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: Text('test'))));
    final context = tester.element(find.text('test'));
    await tester.runAsync(() async {
      final bytes =
          await File('tests/fixtures/catcatch/audio_only.mov').readAsBytes();
      final store = await DirectoryMode.store('files');
      await store.createFolder('media');
      await store.write('media/voice.mov', bytes);
      final path = (await store.nativePath('media/voice.mov'))!;
      observer.player = Completer<MaterialPageRoute<dynamic>>();
      final opened = openFile(path, context);
      final route =
          await observer.player.future.timeout(const Duration(seconds: 5));
      final player = route.builder(context) as AudioPlayerPage;
      Navigator.of(context).pop();
      await opened;
      expect(await player.readAudio(), bytes);
    });
    await tester.pumpAndSettle();
  }, skip: kIsWeb);

  test('stale player cannot read or update a replacement audio source',
      () async {
    final library = FileManifest.library;
    final saved =
        await library.save('', 'report', 'wav', bytes, sourceText: bytes);
    final player =
        AudioPlayerPage(filePath: saved.id, expectedVersion: saved.fileVersion);
    expect(await player.readAudio(), bytes);
    final store = await library.store;
    await store.write(saved.id, Uint8List(10), replace: true);
    await expectLater(
        player.readAudio(), throwsA(isA<DirectoryEntryUnavailable>()));
    await expectLater(
        saveAudioSourceText(saved.id, 'stale',
            expectedVersion: saved.fileVersion),
        throwsA(isA<DirectoryEntryUnavailable>()));
    expect(await store.read('report.wav.txt'), bytes);
  });

  test('temporary audio playback reads only the verified flow checkpoint',
      () async {
    const execution = 'audio-test';
    addTearDown(() => FlowTemporaryArtifactStorage.deleteExecution(execution));
    final reference = await FlowTemporaryArtifactStorage.writeBytes(
        executionId: execution,
        blockId: 'tts',
        fileName: 'clip.wav',
        bytes: bytes);
    await FileManifest.library.save('', 'clip', 'wav', Uint8List(10));
    AudioPlayerPage player(String block) => AudioPlayerPage(
        filePath: reference,
        checkpoint: FlowTemporaryArtifact(
            executionId: execution, blockId: block, reference: reference));
    expect(await player('tts').readAudio(), bytes);
    expect(await player('other').readAudio(), isNull);
    expect(await const AudioPlayerPage(filePath: 'clip.wav').readAudio(),
        Uint8List(10));
  });

  testWidgets('open task editor cannot save over an external replacement',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Text('test'))));
    await tester.pumpAndSettle();
    final context = tester.element(find.text('test'));
    final library = TextManifest.library;
    await tester.runAsync(() async {
      final saved = await library.saveOutput(
          () => '', 'report', 'txt', utf8.encode('original'));
      await openFile(saved.path, context,
          expectedVersion: saved.record.fileVersion);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();
    final button =
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.save));
    final other = utf8.encode('other file');
    await tester.runAsync(() async {
      await (await library.store).write('report.txt', other, replace: true);
      await (button.onPressed! as Future<void> Function())();
      expect(await library.read('report.txt'), other);
    });
    await tester.pumpAndSettle();
    expect(
        find.text(AppLocalizations.of(context)!
            .taskFlowUiSelectedFilesUnavailable(1)),
        findsOneWidget);
  });
  testWidgets('replaced output requests reselection before opening',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Text('test'))));
    await tester.pumpAndSettle();
    final context = tester.element(find.text('test'));
    await tester.runAsync(() async {
      final saved =
          await TextManifest.library.saveOutput(() => '', 'new', 'txt', bytes);
      await openFile(saved.path, context, expectedVersion: 'older');
    });
    await tester.pumpAndSettle();
    expect(
        find.text(AppLocalizations.of(context)!
            .taskFlowUiSelectedFilesUnavailable(1)),
        findsOneWidget);
  });
  testWidgets('missing output requests reselection in light and dark',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(MaterialApp(
          key: ValueKey(brightness),
          theme: ThemeData(brightness: brightness),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: Text('test'))));
      await tester.pumpAndSettle();
      final context = tester.element(find.text('test'));
      await tester.runAsync(() => openFile('texts/missing.txt', context));
      await tester.pumpAndSettle();
      expect(
          find.text(AppLocalizations.of(context)!
              .taskFlowUiSelectedFilesUnavailable(1)),
          findsOneWidget);
    }
  });

  test('directory keys support bounded flow reads and never use legacy aliases',
      () async {
    await FileManifest.library.save('', 'song', 'wav', bytes);
    const key = 'tts_audio/song.wav';
    expect(await WebFileStore.attachmentLength(key), bytes.length);
    expect(await WebFileStore.readPrefix(key, maxBytes: 2), [1, 2]);
    await expectLater(WebFileStore.read(key, maxBytes: 2),
        throwsA(isA<WebFileStoreReadLimitExceededException>()));
    expect(await WebFileStore.read(key), bytes);
    expect(await WebFileStore.exists(key), isTrue);
    await FileManifest.library.delete('song.wav');
    expect(await WebFileStore.attachmentLength(key), isNull);
    expect(await WebFileStore.read(key), isNull);
  });

  test(
      'rollback preserves concurrent progress and outputs wait for the old folder',
      () async {
    final notifier = BackgroundTaskNotifier();
    await notifier.restoreFromPersistence();
    final id = notifier.addTask(type: BackgroundTaskType.asr, title: 'active');
    notifier.setResult(id, 'before', folder: 'old');
    await notifier.pendingPersistence;
    await TextManifest.library.createFolder('old');
    await TextManifest.library.createFolder('taken');
    final started = Completer<void>();
    final release = Completer<void>();
    DirectoryMode.prepareChange = (root, from, to) async {
      final change = TaskReferences(root, from, to);
      DirectoryMode.rollback = change.rollback;
      await notifier.updateReferences(change);
      started.complete();
      await release.future;
    };
    final pending = expectLater(
        TextManifest.library.renameFolder('old', 'taken'),
        throwsA(isA<DirectoryConflict>()));
    await started.future;
    notifier.setResult(id, 'updated');
    final output = TextManifest.library.saveOutput(
        () => notifier.taskById(id)!.resultFolder, 'note', 'txt', bytes);
    release.complete();
    await pending;
    expect((await output).record.id, 'old/note.txt');
    expect(notifier.taskById(id)!.result, 'updated');
    expect(notifier.taskById(id)!.resultFolder, 'old');
    notifier.dispose();
    await notifier.pendingPersistence;
  });

  test('ordinary checkpoint collection rejects same-length replacement',
      () async {
    final output =
        await FileManifest.library.saveOutput(() => '', 'clip', 'wav', bytes);
    final value = FlowPayload.collection(
        [FlowPayload.file(fileReference: output.path, type: IOType.audio)]);
    final saved = FlowPayload.fromMap((await value.captureVersions()).toMap());
    expect(await saved.items!.single.versionMatches(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await (await FileManifest.library.store)
        .write(output.record.id, Uint8List.fromList([3, 2, 1]), replace: true);
    expect(await saved.items!.single.versionMatches(), isFalse);
  });

  test('same-length replacement invalidates an owned input', () async {
    final store = await AttachmentStorage.directory;
    await store.write('pick.wav', bytes);
    final version = await store.version('pick.wav');
    await Future<void>.delayed(const Duration(milliseconds: 25));
    await store.write('pick.wav', Uint8List.fromList([3, 2, 1]), replace: true);
    expect(await store.version('pick.wav'), isNot(version));
  });

  test('background output follows folder rename through restore', () async {
    final notifier = BackgroundTaskNotifier();
    await notifier.restoreFromPersistence();
    final id = notifier.addTask(type: BackgroundTaskType.asr, title: 'test');
    await TextManifest.library.createFolder('a');
    final saved = await TextManifest.library.save('a', 'note', 'txt', bytes);
    notifier.completeTask(id,
        outputVersion: saved.fileVersion,
        downloadedFilePath: await TextManifest.readFilePath('a/note.txt'));
    DirectoryMode.prepareChange = (root, from, to) async {
      final change = TaskReferences(root, from, to,
          documentsPath: kIsWeb ? null : docs.path);
      DirectoryMode.rollback = change.rollback;
      await notifier.updateReferences(change);
    };
    await TextManifest.library.createFolder('taken');
    await expectLater(TextManifest.library.renameFolder('a', 'taken'),
        throwsA(isA<DirectoryConflict>()));
    expect(notifier.taskById(id)!.downloadedFilePath,
        endsWith('texts/a/note.txt'));
    await TextManifest.library.renameFolder('a', 'b');
    expect(notifier.taskById(id)!.downloadedFilePath,
        endsWith('texts/b/note.txt'));
    notifier.dispose();
    await notifier.pendingPersistence;
    final restored = BackgroundTaskNotifier();
    await restored.restoreFromPersistence();
    expect(restored.taskById(id)!.outputVersion, saved.fileVersion);
    expect(restored.taskById(id)!.downloadedFilePath,
        endsWith('texts/b/note.txt'));
    restored.dispose();
    await restored.pendingPersistence;
  });
}
