import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import '../utils/directory_store.dart';

/// Startup enables this only after the entire installation has been converted.
abstract final class DirectoryMode {
  static bool enabled = false;

  /// Override for isolated roots in tests.
  static DirectoryStore Function(String root)? open;

  /// A null destination signals deletion. Folder paths cover their descendants.
  static Future<void> Function(String root, String from, String? to)? onChange;

  static Future<DirectoryStore> store(String root) async {
    if (open != null) return open!(root);
    if (kIsWeb) return DirectoryStore.web(root);
    final documents = await getApplicationDocumentsDirectory();
    return DirectoryStore.native(root, documentsPath: documents.path);
  }
}
