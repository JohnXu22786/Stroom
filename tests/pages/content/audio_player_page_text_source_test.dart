import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/text_manifest.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/directory_store.dart';

import '../../support/directory_fixtures.dart';

import 'package:stroom/utils/audio_source_text_saver.dart';

void main() {
  useTestDirectories();

  test(
    'selected text can be used as a source beside a nested recording',
    () async {
      await FileManifest.addFolder('folder');
      final audio = await FileManifest.library.save(
        'folder',
        'voice',
        'mp3',
        Uint8List(1),
      );
      final text = await TextManifest.library.save(
        '',
        'note',
        'txt',
        utf8.encode('こんにちは'),
      );
      final contents = await TextManifest.readText(text.id);
      await saveAudioSourceText(audio.id, contents!);
      expect(await readRegenerationText(audio), contents);
      await TextManifest.deleteRecord(text.id);
      expect(await TextManifest.readText(text.id), isNull);
      expect(await readRegenerationText(audio), contents);
      await putBytes(
        FileManifest.library,
        audio.textStoragePath,
        Uint8List.fromList([255]),
      );
      expect(await readRegenerationText(audio), '�');
    },
  );

  test('stale primary or source versions cannot overwrite replacements',
      () async {
    final store = await FileManifest.library.store;
    final staleSource = await FileManifest.library.save(
      '',
      'stale-source',
      'wav',
      Uint8List.fromList([1]),
      sourceText: Uint8List.fromList(utf8.encode('original source')),
    );
    final primaryVersion = await store.version(staleSource.id);
    final sourceVersion = await store.version(staleSource.textStoragePath);
    await store.write(
      staleSource.textStoragePath,
      Uint8List.fromList(utf8.encode('external source')),
      replace: true,
      exact: true,
    );
    await expectLater(
      saveAudioSourceText(
        staleSource.id,
        'stale edit',
        expectedVersion: primaryVersion,
        expectedSource: sourceVersion,
      ),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(
      utf8.decode((await FileManifest.readFile(staleSource.textStoragePath))!),
      'external source',
    );

    final stalePrimary = await FileManifest.library.save(
      '',
      'stale-primary',
      'wav',
      Uint8List.fromList([2]),
      sourceText: Uint8List.fromList(utf8.encode('primary source')),
    );
    final stalePrimaryVersion = await store.version(stalePrimary.id);
    final primarySourceVersion =
        await store.version(stalePrimary.textStoragePath);
    await store.write(
      stalePrimary.id,
      Uint8List.fromList([3]),
      replace: true,
      exact: true,
    );
    await expectLater(
      saveAudioSourceText(
        stalePrimary.id,
        'stale edit',
        expectedVersion: stalePrimaryVersion,
        expectedSource: primarySourceVersion,
      ),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
    expect(
      utf8.decode((await FileManifest.readFile(stalePrimary.textStoragePath))!),
      'primary source',
    );
  });

  test('source reads reject stale primary and companion snapshots', () async {
    final store = await FileManifest.library.store;
    final source = await FileManifest.library.save(
      '',
      'read-source',
      'wav',
      Uint8List.fromList([1]),
      sourceText: Uint8List.fromList(utf8.encode('saved source')),
    );
    final primaryVersion = await store.version(source.id);
    final sourceVersion = await store.version(source.textStoragePath);
    expect(
      await readAudioSourceText(
        source.id,
        expectedVersion: primaryVersion,
        expectedSource: sourceVersion,
      ),
      (text: 'saved source', version: sourceVersion),
    );

    await store.write(
      source.textStoragePath,
      Uint8List.fromList(utf8.encode('external source')),
      replace: true,
      exact: true,
    );
    await expectLater(
      readAudioSourceText(
        source.id,
        expectedVersion: primaryVersion,
        expectedSource: sourceVersion,
      ),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );

    final primary = await FileManifest.library.save(
      '',
      'read-primary',
      'wav',
      Uint8List.fromList([2]),
      sourceText: Uint8List.fromList(utf8.encode('primary source')),
    );
    final stalePrimaryVersion = await store.version(primary.id);
    final primaryCompanionVersion =
        await store.version(primary.textStoragePath);
    await store.write(
      primary.id,
      Uint8List.fromList([3]),
      replace: true,
      exact: true,
    );
    await expectLater(
      readAudioSourceText(
        primary.id,
        expectedVersion: stalePrimaryVersion,
        expectedSource: primaryCompanionVersion,
      ),
      throwsA(isA<DirectoryEntryUnavailable>()),
    );
  });

  test('an observed mixed-case companion path is read and saved exactly',
      () async {
    final audio = await FileManifest.library.save(
      '',
      'mixed-case-source',
      'wav',
      Uint8List.fromList([1]),
    );
    final store = await FileManifest.library.store;
    final companionPath = '${audio.id}.TXT';
    await store.write(
      companionPath,
      Uint8List.fromList(utf8.encode('original source')),
      exact: true,
    );
    final primaryVersion = await store.version(audio.id);
    final companionVersion = await store.version(companionPath);

    expect(
      await readAudioSourceText(
        audio.id,
        companionPath: companionPath,
        expectedVersion: primaryVersion,
        expectedSource: companionVersion,
      ),
      (text: 'original source', version: companionVersion),
    );

    var savedVersion = '';
    await saveAudioSourceText(
      audio.id,
      'updated source',
      companionPath: companionPath,
      expectedVersion: primaryVersion,
      expectedSource: companionVersion,
      onSaved: (version) => savedVersion = version,
    );
    expect(
      utf8.decode(await store.read(companionPath)),
      'updated source',
    );
    expect(savedVersion, await store.version(companionPath));
  });

  test('implicit source lookup preserves mixed-case companion suffix',
      () async {
    final audio = await FileManifest.library.save(
      '',
      'implicit-case-source',
      'wav',
      Uint8List.fromList([1]),
    );
    final store = await FileManifest.library.store;
    final companionPath = '${audio.id}.TXT';
    await store.write(companionPath, Uint8List.fromList(utf8.encode('before')),
        exact: true);
    expect(await readRegenerationText(audio), 'before');
    final primaryVersion = await store.version(audio.id);
    final companionVersion = await store.version(companionPath);

    expect(
      await readAudioSourceText(
        audio.id,
        expectedVersion: primaryVersion,
        expectedSource: companionVersion,
      ),
      (text: 'before', version: companionVersion),
    );
    await saveAudioSourceText(
      audio.id,
      'after',
      expectedVersion: primaryVersion,
      expectedSource: companionVersion,
    );
    expect(utf8.decode(await store.read(companionPath)), 'after');
  });
}
