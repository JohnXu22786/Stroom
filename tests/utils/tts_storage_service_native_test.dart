import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/utils/tts_storage_service.dart';

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'ttsDirExists checks native storage without creating the directory',
    () async {
      final documents = await Directory.systemTemp.createTemp('tts-storage-');
      final originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPathProvider(documents.path);
      final ttsDirectory = Directory(path.join(documents.path, 'tts_audio'));

      try {
        expect(await ttsDirectory.exists(), isFalse);
        expect(await StorageService.ttsDirExists(), isFalse);
        expect(await ttsDirectory.exists(), isFalse);

        await ttsDirectory.create();
        expect(await StorageService.ttsDirExists(), isTrue);
      } finally {
        PathProviderPlatform.instance = originalPathProvider;
        await documents.delete(recursive: true);
      }
    },
  );
}
