import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/unified_directory_cutover.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/directory_file_publish_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      'conversations': jsonEncode([
        {
          'id': 'c1',
          'messages': [
            {
              'attachments': [
                {'storagePath': 'pictures/photo.png'},
                {'storagePath': 'pictures/a.txt'},
                {'storagePath': 'tts_audio/clip.wav.txt'},
                {'storagePath': 'tts_audio/a.wav'},
              ],
            },
          ],
        },
      ]),
    });
    DirectoryMode.enabled = false;
    DirectoryMode.unified = false;
  });

  test('unified migration remaps folder and record ID fields independently',
      () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final audio = DirectoryStore.native(
      'tts_audio',
      documentsPath: documents.path,
    );
    final files = DirectoryStore.native('files', documentsPath: documents.path);
    await audio.createFolder('same');
    await audio.write('same/song.wav', Uint8List.fromList([1]), exact: true);
    await audio.write('record.wav', Uint8List.fromList([2]), exact: true);
    await files.write('same', Uint8List.fromList([3]), exact: true);
    await files.write('record.wav', Uint8List.fromList([4]), exact: true);
    final tasks = Directory('${documents.path}/synthesis');
    await tasks.create(recursive: true);
    await File('${tasks.path}/tasks.json').writeAsString(jsonEncode([
      {
        'folder': 'same',
        'replaceRecordId': 'record.wav',
        'downloadedFilePath': 'tts_audio/same/song.wav',
      },
    ]));

    await UnifiedDirectoryCutover.migrate(documentsPath: documents.path);

    final restored = jsonDecode(
      await File('${tasks.path}/tasks.json').readAsString(),
    ) as List;
    expect(restored.single['folder'], 'same (2)');
    expect(restored.single['replaceRecordId'], 'record (2).wav');
    expect(restored.single['downloadedFilePath'], 'files/same (2)/song.wav');
    expect(await files.read('same (2)/song.wav'), [1]);
    expect(await files.read('record (2).wav'), [2]);
  });

  test(
    'recovery publishes a marked staged folder without replacement',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      const token = '123-456';
      const recoveryName = '.stroom-unified-recovery-v2-125';
      final staged = Directory(
        '${documents.path}/files/.stroom-tmp-folder-stage-$token',
      );
      await Directory('${staged.path}/.stroom-tmp-unified-owner-$token')
          .create(recursive: true);
      await Directory('${documents.path}/$recoveryName/references')
          .create(recursive: true);
      await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
          .writeAsString(
        jsonEncode({
          'recovery': recoveryName,
          'targets': [
            {'root': 'pictures', 'from': 'library', 'to': 'library'},
          ],
          'owned': <String>[],
          'intents': <Object>[],
          'folderIntents': [
            {'path': 'library', 'token': token},
          ],
        }),
      );

      await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

      final files = DirectoryStore.native(
        'files',
        documentsPath: documents.path,
      );
      expect(
        await Directory('${documents.path}/files/library').exists(),
        isTrue,
      );
      expect(await staged.exists(), isFalse);
      expect(await files.folderOwnershipToken('library'), token);
    },
  );

  test('recovery preserves unrelated content in a folder stage', () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    const token = '123-457';
    const recoveryName = '.stroom-unified-recovery-v2-126';
    final userFolder = Directory('${documents.path}/files/library');
    await userFolder.create(recursive: true);
    final userFile = File('${userFolder.path}/keep.txt');
    await userFile.writeAsBytes([9]);
    final staged = Directory(
      '${documents.path}/files/.stroom-tmp-folder-stage-$token',
    );
    await Directory('${staged.path}/.stroom-tmp-unified-owner-$token')
        .create(recursive: true);
    final stageSentinel = File('${staged.path}/user-note.txt');
    await stageSentinel.writeAsBytes([8]);
    await Directory('${documents.path}/$recoveryName/references')
        .create(recursive: true);
    await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
        .writeAsString(
      jsonEncode({
        'recovery': recoveryName,
        'targets': [
          {'root': 'pictures', 'from': 'library', 'to': 'library'},
        ],
        'owned': <String>[],
        'intents': <Object>[],
        'folderIntents': [
          {'path': 'library', 'token': token},
        ],
      }),
    );

    await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

    expect(await userFile.readAsBytes(), [9]);
    expect(await stageSentinel.readAsBytes(), [8]);
    expect(await staged.exists(), isTrue);
  });

  test(
    'recovery leaves a marked stage with extra content unpublished',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      const token = '123-458';
      const recoveryName = '.stroom-unified-recovery-v2-129';
      final staged = Directory(
        '${documents.path}/files/.stroom-tmp-folder-stage-$token',
      );
      await Directory('${staged.path}/.stroom-tmp-unified-owner-$token')
          .create(recursive: true);
      final sentinel = File('${staged.path}/keep.txt');
      await sentinel.writeAsBytes([8]);
      await Directory('${documents.path}/$recoveryName/references')
          .create(recursive: true);
      await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
          .writeAsString(
        jsonEncode({
          'recovery': recoveryName,
          'targets': [
            {'root': 'pictures', 'from': 'library', 'to': 'library'},
          ],
          'owned': <String>[],
          'intents': <Object>[],
          'folderIntents': [
            {'path': 'library', 'token': token},
          ],
        }),
      );

      await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

      expect(
        await Directory('${documents.path}/files/library').exists(),
        isFalse,
      );
      expect(await sentinel.readAsBytes(), [8]);
      expect(await staged.exists(), isTrue);
    },
  );

  test(
    'completed recovery tolerates an owned folder removed by the user',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      const recoveryName = '.stroom-unified-recovery-v2-127';
      await Directory('${documents.path}/$recoveryName').create();
      await File('${documents.path}/.stroom-unified-directory-v2.json')
          .writeAsString(jsonEncode({'version': 2}));
      await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
          .writeAsString(
        jsonEncode({
          'recovery': recoveryName,
          'targets': <Object>[],
          'owned': ['library'],
          'intents': <Object>[],
          'folderIntents': [
            {'path': 'library', 'token': '123-456'},
          ],
        }),
      );

      await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

      expect(
        await File(
          '${documents.path}/.stroom-unified-directory-journal-v2.json',
        ).exists(),
        isFalse,
      );
    },
  );

  test('recovery does not claim an unmarked empty user folder', () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final userFolder = Directory('${documents.path}/files/library');
    await userFolder.create(recursive: true);
    const recoveryName = '.stroom-unified-recovery-v2-124';
    await Directory('${documents.path}/$recoveryName/references')
        .create(recursive: true);
    await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
        .writeAsString(
      jsonEncode({
        'recovery': recoveryName,
        'targets': [
          {'root': 'pictures', 'from': 'library', 'to': 'library'},
        ],
        'owned': <String>[],
        'intents': <Object>[],
        'folderIntents': [
          {'path': 'library', 'token': '123-456'},
        ],
      }),
    );

    await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

    expect(await userFolder.exists(), isTrue);
    expect(
      await File('${documents.path}/.stroom-unified-directory-retry-v2.json')
          .exists(),
      isFalse,
    );
  });

  test(
    'recovers ownership from an interrupted native hard-link publication',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final filesRoot = Directory('${documents.path}/files');
      final stageDirectory = Directory('${filesRoot.path}/.stroom-tmp-owned');
      await stageDirectory.create(recursive: true);
      final staged = File('${stageDirectory.path}/payload');
      final concurrentStageFile = File('${stageDirectory.path}/user-note.txt');
      final target = File('${filesRoot.path}/photo.png');
      await staged.writeAsBytes([1, 2, 3]);
      await concurrentStageFile.writeAsBytes([7, 7]);
      publishFileWithoutReplacement(staged.path, target.path);
      final unowned = Directory('${filesRoot.path}/.stroom-tmp-other');
      await unowned.create();
      final unownedFile = File('${unowned.path}/keep');
      await unownedFile.writeAsBytes([8]);
      final recoveryName = '.stroom-unified-recovery-v2-123';
      await Directory('${documents.path}/$recoveryName/references')
          .create(recursive: true);
      await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
          .writeAsString(
        jsonEncode({
          'recovery': recoveryName,
          'targets': [
            {'root': 'pictures', 'from': 'photo.png', 'to': 'photo.png'},
          ],
          'owned': <String>[],
          'intents': [
            {'staged': staged.path, 'target': target.path},
          ],
        }),
      );

      await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

      expect(await target.readAsBytes(), [1, 2, 3]);
      expect(await stageDirectory.exists(), isTrue);
      expect(await concurrentStageFile.readAsBytes(), [7, 7]);
      expect(await unownedFile.readAsBytes(), [8]);
      expect(
        await File('${documents.path}/.stroom-unified-directory-retry-v2.json')
            .exists(),
        isTrue,
      );
    },
  );

  test(
    'recovery removes an unpublished payload but preserves stage siblings',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      const recoveryName = '.stroom-unified-recovery-v2-128';
      final stage = Directory(
        '${documents.path}/files/.stroom-tmp-unpublished',
      );
      await stage.create(recursive: true);
      final payload = File('${stage.path}/payload');
      final sentinel = File('${stage.path}/user-note.txt');
      await payload.writeAsBytes([1]);
      await sentinel.writeAsBytes([9]);
      await Directory('${documents.path}/$recoveryName/references')
          .create(recursive: true);
      await File('${documents.path}/.stroom-unified-directory-journal-v2.json')
          .writeAsString(
        jsonEncode({
          'recovery': recoveryName,
          'targets': [
            {'root': 'pictures', 'from': 'photo.png', 'to': 'photo.png'},
          ],
          'owned': <String>[],
          'folderIntents': <Object>[],
          'intents': [
            {
              'staged': payload.path,
              'target': '${documents.path}/files/photo.png',
            },
          ],
        }),
      );

      await UnifiedDirectoryCutover.recover(documentsPath: documents.path);

      expect(await payload.exists(), isFalse);
      expect(await sentinel.readAsBytes(), [9]);
      expect(await stage.exists(), isTrue);
    },
  );

  test(
    'publishes unified files and rewrites conversation references',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final pictures = DirectoryStore.native(
        'pictures',
        documentsPath: documents.path,
      );
      final files = DirectoryStore.native(
        'files',
        documentsPath: documents.path,
      );
      await pictures.write(
        'photo.png',
        Uint8List.fromList([1, 2]),
        exact: true,
      );
      await Directory('${documents.path}/pictures').create(recursive: true);
      await File('${documents.path}/pictures/A.txt').writeAsBytes([3]);
      await File('${documents.path}/pictures/a.txt').writeAsBytes([4]);
      await Directory('${documents.path}/tts_audio').create(recursive: true);
      await File('${documents.path}/tts_audio/clip.wav').writeAsBytes([5]);
      await File('${documents.path}/tts_audio/clip.wav.txt').writeAsBytes([6]);
      await File('${documents.path}/tts_audio/clip.wav.TXT').writeAsBytes([7]);
      await File('${documents.path}/tts_audio/A.wav').writeAsBytes([8]);
      await File('${documents.path}/tts_audio/A.wav.txt').writeAsBytes([9]);
      await File('${documents.path}/tts_audio/a.wav').writeAsBytes([10]);
      await File('${documents.path}/tts_audio/a.wav.txt').writeAsBytes([11]);
      await File('${documents.path}/tts_audio/b.wav').writeAsBytes([12]);
      await File('${documents.path}/tts_audio/B.wav.txt').writeAsBytes([13]);
      await File('${documents.path}/tts_audio/b.wav.txt').writeAsBytes([14]);
      await Directory('${documents.path}/tts_audio/A').create();
      await Directory('${documents.path}/tts_audio/a').create();
      await Directory('${documents.path}/synthesis').create();
      await File('${documents.path}/synthesis/tasks.json').writeAsString(
        jsonEncode([
          {'folder': 'a'},
        ]),
      );
      await files.write('photo.png', Uint8List.fromList([9]), exact: true);

      await UnifiedDirectoryCutover.migrate(documentsPath: documents.path);

      expect(await files.read('photo.png'), [9]);
      expect(await files.read('photo (2).png'), [1, 2]);
      expect(await files.read('A.txt'), [3]);
      expect(await files.read('a (2).txt'), [4]);
      expect(await files.read('clip.wav'), [5]);
      expect(await files.read('clip.wav.txt'), [6]);
      expect(await files.read('clip.wav (2).TXT'), [7]);
      expect(await files.read('A.wav'), [8]);
      expect(await files.read('A.wav.txt'), [9]);
      expect(await files.read('a (2).wav'), [10]);
      expect(await files.read('a (2).wav.txt'), [11]);
      expect(await files.read('b (2).wav'), [12]);
      expect(await files.read('b (2).wav.txt'), [14]);
      expect(await files.read('B.wav.txt'), [13]);
      final prefs = await SharedPreferences.getInstance();
      final conversations =
          jsonDecode(prefs.getString('conversations')!) as List;
      expect(
        conversations.single['messages'][0]['attachments'][0]['storagePath'],
        'files/photo (2).png',
      );
      expect(
        conversations.single['messages'][0]['attachments'][1]['storagePath'],
        'files/a (2).txt',
      );
      expect(
        conversations.single['messages'][0]['attachments'][2]['storagePath'],
        'files/clip.wav.txt',
      );
      expect(
        conversations.single['messages'][0]['attachments'][3]['storagePath'],
        'files/a (2).wav',
      );
      final synthesis = jsonDecode(
        await File('${documents.path}/synthesis/tasks.json').readAsString(),
      ) as List;
      expect(synthesis.single['folder'], 'a (2)');
      expect(DirectoryMode.unified, isTrue);
      expect(
        await UnifiedDirectoryCutover.completed(documentsPath: documents.path),
        isTrue,
      );
      await UnifiedDirectoryCutover.migrate(documentsPath: documents.path);
      expect((await files.list()).where((entry) => !entry.isFolder).length, 14);
    },
  );

  test('retry reuses numbered files past nine collision suffixes', () async {
    final documents = await Directory.systemTemp.createTemp();
    addTearDown(() => documents.delete(recursive: true));
    final pictures = DirectoryStore.native(
      'pictures',
      documentsPath: documents.path,
    );
    final files = DirectoryStore.native('files', documentsPath: documents.path);
    await pictures.write('episode.txt', Uint8List.fromList([1]), exact: true);
    for (var index = 1; index <= 10; index++) {
      final name = index == 1 ? 'episode.txt' : 'episode ($index).txt';
      await files.write(name, Uint8List.fromList([index + 10]), exact: true);
    }
    var failures = 0;
    await expectLater(
      UnifiedDirectoryCutover.migrate(
        documentsPath: documents.path,
        afterReferences: () async {
          if (failures++ < 2) {
            throw StateError('simulated interrupted stage');
          }
        },
      ),
      throwsStateError,
    );

    await expectLater(
      UnifiedDirectoryCutover.migrate(
        documentsPath: documents.path,
        afterReferences: () async {
          if (failures++ < 2) {
            throw StateError('simulated interrupted stage');
          }
        },
      ),
      throwsStateError,
    );
    await UnifiedDirectoryCutover.migrate(documentsPath: documents.path);
    expect(await files.read('episode (11).txt'), [1]);
    expect(
      (await files.scanFiles()).keys.any((path) => path == 'episode (12).txt'),
      isFalse,
    );
  });

  test(
    'retry allocates a new audio family for a case-variant companion',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final audio = DirectoryStore.native(
        'tts_audio',
        documentsPath: documents.path,
      );
      final files = DirectoryStore.native(
        'files',
        documentsPath: documents.path,
      );
      await audio.write('clip.wav', Uint8List.fromList([1]), exact: true);
      await audio.write('clip.wav.txt', Uint8List.fromList([2]), exact: true);
      await files.write('clip.wav', Uint8List.fromList([1]), exact: true);
      await files.write('clip.wav.TXT', Uint8List.fromList([9]), exact: true);
      var failed = false;
      await expectLater(
        UnifiedDirectoryCutover.migrate(
          documentsPath: documents.path,
          afterReferences: () async {
            if (!failed) {
              failed = true;
              throw StateError('simulated interrupted stage');
            }
          },
        ),
        throwsStateError,
      );

      await UnifiedDirectoryCutover.migrate(documentsPath: documents.path);
      expect(await files.read('clip (2).wav'), [1]);
      expect(await files.read('clip (2).wav.txt'), [2]);
      expect(
        (await files.scanFiles()).keys.any((path) => path == 'clip (3).wav'),
        isFalse,
      );
    },
  );

  test(
    'rolls back refs without deleting a concurrently changed destination file',
    () async {
      final documents = await Directory.systemTemp.createTemp();
      addTearDown(() => documents.delete(recursive: true));
      final pictures = DirectoryStore.native(
        'pictures',
        documentsPath: documents.path,
      );
      final files = DirectoryStore.native(
        'files',
        documentsPath: documents.path,
      );
      await Directory('${documents.path}/pictures/nested')
          .create(recursive: true);
      await pictures.write('photo.png', Uint8List.fromList([1]), exact: true);
      await pictures.write('safe.png', Uint8List.fromList([3]), exact: true);
      await pictures.write(
        'nested/inside.png',
        Uint8List.fromList([4]),
        exact: true,
      );
      var failed = false;
      await expectLater(
        UnifiedDirectoryCutover.migrate(
          documentsPath: documents.path,
          afterReferences: () async {
            if (!failed) {
              failed = true;
              final file = File('${documents.path}/files/photo.png');
              final originalModified = await file.lastModified();
              await file.writeAsBytes([2], flush: true);
              await file.setLastModified(originalModified);
              final temp = Directory(
                '${documents.path}/files/.stroom-tmp-crashed',
              );
              await temp.create();
              await File('${temp.path}/partial').writeAsBytes([99]);
              throw StateError('simulated interrupted stage');
            }
          },
        ),
        throwsStateError,
      );
      expect(await files.read('photo.png'), [2]);
      expect((await files.scanFiles()).keys.toSet(), {
        'photo.png',
        'safe.png',
        'nested/inside.png',
      });
      expect(
        await Directory('${documents.path}/files/.stroom-tmp-crashed').exists(),
        isTrue,
      );
      expect(
        await File('${documents.path}/files/.stroom-tmp-crashed/partial')
            .readAsBytes(),
        [99],
      );
      final prefs = await SharedPreferences.getInstance();
      final restored = jsonDecode(prefs.getString('conversations')!) as List;
      expect(
        restored.single['messages'][0]['attachments'][0]['storagePath'],
        'pictures/photo.png',
      );
      expect(DirectoryMode.unified, isFalse);

      await UnifiedDirectoryCutover.migrate(documentsPath: documents.path);
      expect(await files.read('photo.png'), [2]);
      expect(await files.read('photo (2).png'), [1]);
      expect(await files.read('safe.png'), [3]);
      expect(await files.read('nested/inside.png'), [4]);
      expect((await files.scanFiles()).length, 4);
    },
  );
}
