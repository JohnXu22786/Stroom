import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/main.dart' show initializeLinuxDatabase;
import 'package:stroom/services/manifest_database.dart';

class _DocumentsDirectory extends PathProviderPlatform {
  _DocumentsDirectory(this.path);

  final String path;

  @override
  Future<String> getApplicationDocumentsPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Linux startup opens a fresh manifest and passes SQLite integrity check',
      () async {
    final documents = await Directory.systemTemp.createTemp('stroom_startup_');
    final original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsDirectory(documents.path);
    addTearDown(() async {
      PathProviderPlatform.instance = original;
      await documents.delete(recursive: true);
    });

    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    initializeLinuxDatabase();
    final db = await ManifestDatabase.database;
    addTearDown(db.close);
    expect(db.path, '${documents.path}/stroom_manifest.db');
    expect((await db.rawQuery('PRAGMA integrity_check')).single.values, ['ok']);
  }, skip: !Platform.isLinux);
}
