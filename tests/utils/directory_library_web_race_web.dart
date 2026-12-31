import 'dart:js_interop';
import 'dart:typed_data';

import 'package:idb_shim/idb_browser.dart' show idbFactoryBrowser;
import 'package:idb_shim/idb_shim.dart' show IdbNativeValue, idbModeReadWrite;
import 'package:web/web.dart' as web;

Future<void> replaceWithSameModified(
  String databaseName,
  String key,
  Uint8List bytes,
  DateTime modified,
) async {
  final db = await idbFactoryBrowser.open(databaseName, version: 1);
  try {
    final transaction = db.transaction('entries', idbModeReadWrite);
    final replacement = web.File(
      [bytes.toJS].toJS,
      '',
      web.FilePropertyBag(lastModified: modified.millisecondsSinceEpoch),
    );
    await transaction
        .objectStore('entries')
        .put(IdbNativeValue(replacement), key);
    await transaction.completed;
  } finally {
    db.close();
  }
}
