// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/task_flow/services/task_flow_input_cleanup.dart';

class _Documents extends PathProviderPlatform {
  _Documents(this.path);

  final String path;

  @override
  Future<String> getApplicationDocumentsPath() async => path;
}

class _FailingStringListStore extends InMemorySharedPreferencesStore {
  _FailingStringListStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  late Directory directory;
  late PathProviderPlatform previous;

  setUp(() async {
    TaskFlowInputCleanup.resetOverridesForTesting();
    SharedPreferences.setMockInitialValues({});
    AttachmentStorage.resetOverridesForTesting();
    previous = PathProviderPlatform.instance;
    directory = await Directory.systemTemp.createTemp('flow_input_cleanup_');
    PathProviderPlatform.instance = _Documents(directory.path);
    AppStorage.resetCache();
  });

  tearDown(() async {
    TaskFlowInputCleanup.resetOverridesForTesting();
    AttachmentStorage.resetOverridesForTesting();
    PathProviderPlatform.instance = previous;
    AppStorage.resetCache();
    await directory.delete(recursive: true);
  });

  Future<(String, String)> saveInput() async {
    final path = await AttachmentStorage.saveFile(
      'input.pdf',
      Uint8List.fromList([1, 2, 3]),
    );
    final relative = AttachmentStorage.relativePath(path)!;
    final version = await (await AttachmentStorage.directory).version(relative);
    return (path, version);
  }

  test(
    'successful cleanup deletes the file and clears its retry marker',
    () async {
      final (path, version) = await saveInput();

      await TaskFlowInputCleanup.enqueueAndRetry(
        [path],
        versions: {path: version},
      );
      await TaskFlowInputCleanup.retryPending();

      expect(await AttachmentStorage.readFile(path), isNull);
      expect(await TaskFlowInputCleanup.pendingReferencesForTesting(), isEmpty);
    },
  );

  test('failed cleanup remains queued for a later successful retry', () async {
    final (path, version) = await saveInput();
    var failDelete = true;
    TaskFlowInputCleanup.beforeDiscardForTesting = (_, _) async {
      if (failDelete) throw StateError('temporary storage failure');
    };

    await TaskFlowInputCleanup.enqueueAndRetry(
      [path],
      versions: {path: version},
    );

    expect(await TaskFlowInputCleanup.pendingReferencesForTesting(), [
      jsonEncode([path, version]),
    ]);
    failDelete = false;
    await TaskFlowInputCleanup.retryPending();

    expect(await AttachmentStorage.readFile(path), isNull);
    expect(await TaskFlowInputCleanup.pendingReferencesForTesting(), isEmpty);
  });

  test(
    'failed queue persistence retains ownership for a later retry',
    () async {
      final (path, version) = await saveInput();
      SharedPreferencesStorePlatform.instance = _FailingStringListStore();

      await expectLater(
        TaskFlowInputCleanup.enqueueAndRetry(
          [path],
          versions: {path: version},
        ),
        throwsA(isA<StateError>()),
      );

      expect(await AttachmentStorage.readFile(path), isNotNull);

      SharedPreferences.setMockInitialValues({});
      await TaskFlowInputCleanup.retryPending();

      expect(await AttachmentStorage.readFile(path), isNull);
      expect(await TaskFlowInputCleanup.pendingReferencesForTesting(), isEmpty);
    },
  );

  test('replacement file keeps its bytes when identity changes before cleanup',
      () async {
    final (path, version) = await saveInput();
    final relative = AttachmentStorage.relativePath(path)!;
    final store = await AttachmentStorage.directory;
    await store.delete(relative, fileOnly: true);
    await store.write(
      relative,
      Uint8List.fromList([4, 5, 6, 7]),
      exact: true,
    );

    await TaskFlowInputCleanup.enqueueAndRetry(
      [path],
      versions: {path: version},
    );

    expect(await AttachmentStorage.readFile(path), [4, 5, 6, 7]);
    expect(await TaskFlowInputCleanup.pendingReferencesForTesting(), isEmpty);
  });

  test('unversioned legacy cleanup does not delete an attachment', () async {
    final (path, _) = await saveInput();

    await TaskFlowInputCleanup.enqueueAll([path]);
    await TaskFlowInputCleanup.retryPending();

    expect(await AttachmentStorage.readFile(path), [1, 2, 3]);
    expect(await TaskFlowInputCleanup.pendingReferencesForTesting(), [path]);
  });
}
