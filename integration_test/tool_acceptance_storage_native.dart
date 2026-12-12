import 'dart:io';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/storage_service.dart';

Directory? _fixtureDirectory;
PathProviderPlatform? _previousPathProvider;
DatabaseFactory? _previousDatabaseFactory;
bool _usingFfiFactory = false;

bool get supportsManifestFixture =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.windows;

class _FixturePathProvider extends PathProviderPlatform {
  _FixturePathProvider(this.directory);

  final String directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory;

  @override
  Future<String?> getApplicationSupportPath() async => directory;

  @override
  Future<String?> getTemporaryPath() async => directory;
}

Future<void> beginManifestFixture(String token) async {
  if (!supportsManifestFixture) return;
  ManifestDatabase.assertUninitializedForTesting();
  _fixtureDirectory = await Directory.systemTemp.createTemp(
    'stroom-tools-$token-',
  );
  try {
    _previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance =
        _FixturePathProvider(_fixtureDirectory!.path);
    AppStorage.resetCache();
    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows) {
      _previousDatabaseFactory = databaseFactoryOrNull;
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      _usingFfiFactory = true;
    }
  } catch (_) {
    await endManifestFixture(token);
    rethrow;
  }
}

Future<void> endManifestFixture(String token) async {
  if (_fixtureDirectory == null) return;
  try {
    await ManifestDatabase.closeForTesting();
  } finally {
    AppStorage.resetCache();
    if (_usingFfiFactory) {
      databaseFactoryOrNull = _previousDatabaseFactory;
      _previousDatabaseFactory = null;
      _usingFfiFactory = false;
    }
    if (_previousPathProvider != null) {
      PathProviderPlatform.instance = _previousPathProvider!;
    }
    await _fixtureDirectory!.delete(recursive: true);
    _fixtureDirectory = null;
    _previousPathProvider = null;
  }
}
