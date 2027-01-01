import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

String foregroundProfileKey(String site, String accountId) =>
    sha256.convert(utf8.encode(jsonEncode([site, accountId]))).toString();

String foregroundProfilePath(String root, String site, String accountId) => path
    .join(root, 'foreground-profiles', foregroundProfileKey(site, accountId));

Future<void> removeForegroundProfile(String site, String accountId) async {
  if (kIsWeb || !Platform.isWindows) return;
  try {
    final root = await getApplicationSupportDirectory();
    await deleteProfileDirectory(root.path, site, accountId);
  } catch (_) {
    // A locked WebView2 profile must not roll back account removal.
    debugPrint('Could not remove the foreground browser profile.');
  }
}

@visibleForTesting
Future<void> deleteProfileDirectory(
  String root,
  String site,
  String accountId,
) async {
  final folder = foregroundProfilePath(root, site, accountId);
  for (final entry in [path.dirname(folder), folder]) {
    if (await FileSystemEntity.type(entry, followLinks: false) !=
        FileSystemEntityType.directory)
      return;
  }
  await Directory(folder).delete(recursive: true);
}
