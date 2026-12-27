import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart' show idbFactoryBrowser;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/services/directory_mode.dart';
import 'package:stroom/services/unified_directory_cutover.dart';
import 'package:stroom/utils/directory_store.dart';
import 'package:stroom/utils/web_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'web interrupted cutover restores references and reuses journaled targets',
    () async {
      if (!kIsWeb) return;
      await idbFactoryBrowser.deleteDatabase('stroom_directories');
      WebFileStore.enableTestMode();
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'attachments': [
                  {'storagePath': 'pictures/photo.png'},
                ],
              },
            ],
          },
        ]),
      });
      DirectoryMode.enabled = true;
      DirectoryMode.unified = false;
      addTearDown(() async {
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
        WebFileStore.disableTestMode();
        await idbFactoryBrowser.deleteDatabase('stroom_directories');
      });

      final pictures = DirectoryStore.web('pictures');
      final files = DirectoryStore.web('files');
      await pictures.write('photo.png', Uint8List.fromList([1]), exact: true);
      await pictures.createFolder('nested', exact: true);
      await pictures.write(
        'nested/inside.png',
        Uint8List.fromList([2]),
        exact: true,
      );
      var failures = 0;
      await expectLater(
        UnifiedDirectoryCutover.migrate(
          afterReferences: () async {
            if (failures++ < 2) {
              throw StateError('simulated interrupted web cutover');
            }
          },
        ),
        throwsStateError,
      );
      final prefs = await SharedPreferences.getInstance();
      final restored = jsonDecode(prefs.getString('conversations')!) as List;
      expect(
        restored.single['messages'][0]['attachments'][0]['storagePath'],
        'pictures/photo.png',
      );

      await expectLater(
        UnifiedDirectoryCutover.migrate(
          afterReferences: () async {
            if (failures++ < 2) {
              throw StateError('simulated interrupted web cutover');
            }
          },
        ),
        throwsStateError,
      );
      await UnifiedDirectoryCutover.migrate();
      expect(await files.read('photo.png'), [1]);
      expect(await files.read('nested/inside.png'), [2]);
      expect((await files.scanFiles()).length, 2);
      expect(DirectoryMode.unified, isTrue);
    },
  );

  test(
    'web startup cutover stages files and rewrites conversation references',
    () async {
      if (!kIsWeb) return;
      await idbFactoryBrowser.deleteDatabase('stroom_directories');
      WebFileStore.enableTestMode();
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        'conversations': jsonEncode([
          {
            'id': 'c1',
            'messages': [
              {
                'attachments': [
                  {'storagePath': 'pictures/photo.png'},
                ],
              },
            ],
          },
        ]),
      });
      DirectoryMode.enabled = true;
      DirectoryMode.unified = false;
      addTearDown(() async {
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
        WebFileStore.disableTestMode();
        await idbFactoryBrowser.deleteDatabase('stroom_directories');
      });

      final pictures = DirectoryStore.web('pictures');
      final files = DirectoryStore.web('files');
      await pictures.write(
        'photo.png',
        Uint8List.fromList([1, 2]),
        exact: true,
      );
      await files.write('photo.png', Uint8List.fromList([9]), exact: true);

      await UnifiedDirectoryCutover.migrate();

      expect(await files.read('photo.png'), [9]);
      expect(await files.read('photo (2).png'), [1, 2]);
      expect(await WebFileStore.read('files/photo (2).png'), [1, 2]);
      final prefs = await SharedPreferences.getInstance();
      final conversations =
          jsonDecode(prefs.getString('conversations')!) as List;
      expect(
        conversations.single['messages'][0]['attachments'][0]['storagePath'],
        'files/photo (2).png',
      );
      expect(DirectoryMode.unified, isTrue);
      expect(await UnifiedDirectoryCutover.completed(), isTrue);
    },
  );
}
