// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/storage_service.dart';

class _DocumentsPathProvider extends PathProviderPlatform {
  _DocumentsPathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;
}

void main() {
  tearDown(AttachmentStorage.resetOverridesForTesting);

  test(
    'failed attachment deletion restores earlier files before rethrowing',
    () async {
      final files = <String, Uint8List>{
        'attachments/first.png': Uint8List.fromList([1, 2, 3]),
        'attachments/second.png': Uint8List.fromList([4, 5, 6]),
      };
      AttachmentStorage.deletionIdentitiesOverrideForTesting = (path) => {path};
      AttachmentStorage.readFileOverrideForTesting = (path) async {
        final bytes = files[path];
        return bytes == null ? null : Uint8List.fromList(bytes);
      };
      AttachmentStorage.deleteFileOverrideForTesting = (path) async {
        if (path == 'attachments/second.png') {
          files.remove(path);
          throw StateError('delete failed');
        }
        files.remove(path);
        return true;
      };
      AttachmentStorage.restoreFileOverrideForTesting = (path, bytes) async {
        files[path] = Uint8List.fromList(bytes);
      };

      await expectLater(
        AttachmentStorage.deleteFilesWithRollback(files.keys.toList()),
        throwsA(isA<StateError>()),
      );

      expect(
        files.keys,
        containsAll(['attachments/first.png', 'attachments/second.png']),
      );
      expect(files['attachments/first.png'], [1, 2, 3]);
      expect(files['attachments/second.png'], [4, 5, 6]);
    },
  );

  test(
    'failed deletion restores prior file bytes through directory storage',
    () async {
      final previousPathProvider = PathProviderPlatform.instance;
      final root =
          await Directory.systemTemp.createTemp('attachment_delete_rollback_');
      PathProviderPlatform.instance = _DocumentsPathProvider(root.path);
      AppStorage.resetCache();
      addTearDown(() async {
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
        await root.delete(recursive: true);
      });

      final firstBytes = Uint8List.fromList([1, 2, 3]);
      final secondBytes = Uint8List.fromList([4, 5, 6]);
      final firstPath =
          await AttachmentStorage.saveFile('first.txt', firstBytes);
      final secondPath =
          await AttachmentStorage.saveFile('second.txt', secondBytes);
      AttachmentStorage.deleteFileOverrideForTesting = (path) async {
        if (path == secondPath) throw StateError('delete failed');
        final relative = AttachmentStorage.relativePath(path)!;
        await (await AttachmentStorage.directory)
            .delete(relative, fileOnly: true);
        return true;
      };

      await expectLater(
        AttachmentStorage.deleteFilesWithRollback([firstPath, secondPath]),
        throwsA(isA<StateError>()),
      );

      expect(await AttachmentStorage.readFile(firstPath), firstBytes);
      expect(await AttachmentStorage.readFile(secondPath), secondBytes);
    },
  );

  test(
    'reports when failed attachment deletion cannot restore bytes',
    () async {
      final files = <String, Uint8List>{
        'attachments/first.png': Uint8List.fromList([1, 2, 3]),
        'attachments/second.png': Uint8List.fromList([4, 5, 6]),
      };
      AttachmentStorage.deletionIdentitiesOverrideForTesting = (path) => {path};
      AttachmentStorage.readFileOverrideForTesting = (path) async {
        final bytes = files[path];
        return bytes == null ? null : Uint8List.fromList(bytes);
      };
      AttachmentStorage.deleteFileOverrideForTesting = (path) async {
        files.remove(path);
        if (path == 'attachments/second.png') {
          throw StateError('delete failed');
        }
        return true;
      };
      AttachmentStorage.restoreFileOverrideForTesting = (path, bytes) async {
        throw StateError('restore failed');
      };

      await expectLater(
        AttachmentStorage.deleteFilesWithRollback(files.keys.toList()),
        throwsA(
          isA<AttachmentDeleteRollbackException>().having(
            (error) => error.rollbackErrors,
            'rollbackErrors',
            hasLength(2),
          ),
        ),
      );
    },
  );

  test(
    'restores all storage aliases if a surviving conversation retains one',
    () async {
      final files = <String, Uint8List>{
        'temp_edited/shared.png': Uint8List.fromList([1, 2, 3]),
        'attachments/shared.png': Uint8List.fromList([4, 5, 6]),
      };
      var retained = false;
      AttachmentStorage.deletionIdentitiesOverrideForTesting = (path) =>
          path == 'temp_edited/shared.png'
              ? {'temp_edited/shared.png', 'attachments/shared.png'}
              : {path};
      AttachmentStorage.readFileOverrideForTesting = (path) async {
        final bytes = files[path];
        return bytes == null ? null : Uint8List.fromList(bytes);
      };
      AttachmentStorage.deleteFileOverrideForTesting = (path) async {
        for (final identity in AttachmentStorage.deletionIdentities(path)) {
          files.remove(identity);
        }
        retained = true;
        return true;
      };
      AttachmentStorage.restoreFileOverrideForTesting = (path, bytes) async {
        files[path] = Uint8List.fromList(bytes);
      };

      await AttachmentStorage.deleteFilesWithRollback(
        ['temp_edited/shared.png'],
        shouldDelete: (_) => !retained,
      );

      expect(files['temp_edited/shared.png'], [1, 2, 3]);
      expect(files['attachments/shared.png'], [4, 5, 6]);
    },
  );

  test(
    'reports failed restore for a file retained during deletion',
    () async {
      final files = <String, Uint8List>{
        'temp_edited/shared.png': Uint8List.fromList([1, 2, 3]),
      };
      var retained = false;
      final failedPaths = <String>{};
      AttachmentStorage.deletionIdentitiesOverrideForTesting = (path) => {path};
      AttachmentStorage.readFileOverrideForTesting = (path) async {
        final bytes = files[path];
        return bytes == null ? null : Uint8List.fromList(bytes);
      };
      AttachmentStorage.deleteFileOverrideForTesting = (path) async {
        files.remove(path);
        retained = true;
        return true;
      };
      AttachmentStorage.restoreFileOverrideForTesting = (path, bytes) async {
        throw StateError('restore failed');
      };

      await expectLater(
        AttachmentStorage.deleteFilesWithRollback(
          ['temp_edited/shared.png'],
          shouldDelete: (_) => !retained,
          onCleanupFailure: failedPaths.add,
        ),
        throwsA(isA<AttachmentDeleteRollbackException>()),
      );

      expect(failedPaths, {'temp_edited/shared.png'});
    },
  );
}
