import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:standard_message_codec/standard_message_codec.dart';

const _mapAsset = 'packages/pro_image_editor/lib/web/web_worker.dart.js.map';
const _workerAsset = 'packages/pro_image_editor/lib/web/web_worker.dart.js';
const _workerMapFile = 'assets/$_mapAsset';
const _workerJsFile = 'assets/$_workerAsset';
const _sourceMapDirective = '//# sourceMappingURL=web_worker.dart.js.map';
const _codec = StandardMessageCodec();

void main(List<String> arguments) {
  if (arguments.length == 1 && arguments.single == '--self-test') {
    _selfTest();
    return;
  }
  if (arguments.length != 1) {
    stderr.writeln(
      'Usage: prune_web_worker_source_map.dart <flutter-build-web-output>',
    );
    exitCode = 2;
    return;
  }
  final removed = pruneWebWorkerSourceMap(Directory(arguments.single));
  stdout.writeln(
    removed
        ? 'Removed the unused pro_image_editor worker source map.'
        : 'Kept the pro_image_editor worker map (manifest or precache safety check).',
  );
}

bool pruneWebWorkerSourceMap(Directory webRoot) {
  final serviceWorker = File('${webRoot.path}/flutter_service_worker.js');
  final binaryManifest = File('${webRoot.path}/assets/AssetManifest.bin');
  final jsonManifest = File('${webRoot.path}/assets/AssetManifest.bin.json');
  final workerMap = File('${webRoot.path}/$_workerMapFile');
  final workerJs = File('${webRoot.path}/$_workerJsFile');
  final paths = [
    serviceWorker,
    binaryManifest,
    jsonManifest,
    workerMap,
    workerJs,
  ];
  if (paths.any((file) => _hasSymlinkPath(webRoot, file.path))) {
    return false;
  }
  if (serviceWorker.existsSync()) {
    try {
      if (serviceWorker.readAsStringSync().contains(_mapAsset)) return false;
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }
  if (!binaryManifest.existsSync() ||
      !jsonManifest.existsSync() ||
      !workerMap.existsSync() ||
      !workerJs.existsSync()) {
    return false;
  }

  late final Map<Object?, Object?> manifest;
  late final Map<Object?, Object?> jsonBinaryManifest;
  try {
    manifest = _decodeManifest(binaryManifest.readAsBytesSync());
    final encodedJson = jsonDecode(jsonManifest.readAsStringSync());
    if (encodedJson is! String) return false;
    final jsonBytes = base64Decode(encodedJson);
    jsonBinaryManifest = _decodeManifest(jsonBytes);
  } on FileSystemException {
    return false;
  } on FormatException {
    return false;
  }
  if (!manifest.containsKey(_mapAsset) ||
      !jsonBinaryManifest.containsKey(_mapAsset)) {
    return false;
  }

  final workerSource = workerJs.readAsStringSync();
  final updatedWorkerSource = _withoutTrailingSourceMapDirective(workerSource);
  final updatedManifest = Map<Object?, Object?>.from(manifest)
    ..remove(_mapAsset);
  final updatedJsonManifest = Map<Object?, Object?>.from(jsonBinaryManifest)
    ..remove(_mapAsset);
  final binaryBytes = _encodeManifest(updatedManifest);
  final jsonBytesAfter = _encodeManifest(updatedJsonManifest);

  binaryManifest.writeAsBytesSync(binaryBytes);
  jsonManifest.writeAsStringSync(jsonEncode(base64Encode(jsonBytesAfter)));
  if (updatedWorkerSource != workerSource) {
    workerJs.writeAsStringSync(updatedWorkerSource);
  }
  workerMap.deleteSync();
  return true;
}

bool _hasSymlinkPath(Directory root, String targetPath) {
  final rootPath = root.absolute.path;
  var current = File(targetPath).absolute;
  while (current.path != rootPath) {
    if (FileSystemEntity.typeSync(current.path, followLinks: false) ==
        FileSystemEntityType.link) {
      return true;
    }
    current = File(current.parent.path);
  }
  return FileSystemEntity.typeSync(rootPath, followLinks: false) ==
      FileSystemEntityType.link;
}

Map<Object?, Object?> _decodeManifest(List<int> bytes) {
  final decoded = _codec.decodeMessage(
    ByteData.sublistView(Uint8List.fromList(bytes)),
  );
  if (decoded is! Map) {
    throw const FormatException('AssetManifest.bin did not decode to a map');
  }
  return Map<Object?, Object?>.from(decoded);
}

List<int> _encodeManifest(Map<Object?, Object?> manifest) {
  final data = _codec.encodeMessage(manifest);
  if (data == null)
    throw const FormatException('Unable to encode asset manifest');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

String _withoutTrailingSourceMapDirective(String source) {
  final markerIndex = source.lastIndexOf(_sourceMapDirective);
  if (markerIndex < 0 ||
      source
          .substring(markerIndex + _sourceMapDirective.length)
          .trim()
          .isNotEmpty) {
    return source;
  }
  var start = markerIndex;
  if (start > 0 && source[start - 1] == '\n') {
    start--;
    if (start > 0 && source[start - 1] == '\r') start--;
  }
  return source.replaceRange(start, source.length, '');
}

void _selfTest() {
  final temp = Directory.systemTemp.createTempSync('stroom-web-map-test-');
  try {
    final root = temp;
    final assets = Directory('${root.path}/assets')..createSync();
    final mapPath = File('${root.path}/$_workerMapFile');
    mapPath.parent.createSync(recursive: true);
    mapPath.writeAsStringSync('map');
    final workerPath = File('${root.path}/$_workerJsFile');
    workerPath.parent.createSync(recursive: true);
    workerPath.writeAsStringSync(
      'const worker = true;\n$_sourceMapDirective\n',
    );
    final otherAsset = 'web/data_integrity_json_worker.js';
    final manifest = <Object?, Object?>{
      _mapAsset: <String>[_mapAsset],
      _workerAsset: <String>[_workerAsset],
      otherAsset: <String>[otherAsset],
    };
    final encodedManifest = _encodeManifest(manifest);
    File('${assets.path}/AssetManifest.bin').writeAsBytesSync(encodedManifest);
    File(
      '${assets.path}/AssetManifest.bin.json',
    ).writeAsStringSync(jsonEncode(base64Encode(encodedManifest)));
    if (!pruneWebWorkerSourceMap(root))
      throw StateError('Expected the map to be pruned');
    if (mapPath.existsSync()) throw StateError('Map file remains');
    if (workerPath.readAsStringSync() != 'const worker = true;') {
      throw StateError(
        'Worker JS content or trailing source map directive was not handled',
      );
    }
    final actual = _decodeManifest(
      File('${assets.path}/AssetManifest.bin').readAsBytesSync(),
    );
    final actualJson = _decodeManifest(
      base64Decode(
        jsonDecode(
          File('${assets.path}/AssetManifest.bin.json').readAsStringSync(),
        ) as String,
      ),
    );
    for (final current in [actual, actualJson]) {
      if (current.containsKey(_mapAsset) ||
          !current.containsKey(_workerAsset) ||
          !current.containsKey(otherAsset)) {
        throw StateError('Asset manifests were not safely updated');
      }
    }

    final linkedRoot = Directory('${root.path}/linked')..createSync();
    final linkedAssets = Directory('${linkedRoot.path}/assets')..createSync();
    final linkedPackage = Directory(
      '${linkedRoot.path}/assets/packages/pro_image_editor/lib',
    )..createSync(recursive: true);
    final linkedTarget = Directory('${root.path}/linked-target')..createSync();
    final linkedMap = File('${linkedTarget.path}/web_worker.dart.js.map')
      ..writeAsStringSync('map');
    File('${linkedTarget.path}/web_worker.dart.js')
      ..writeAsStringSync(_sourceMapDirective);
    Link('${linkedPackage.path}/web').createSync(linkedTarget.path);
    final linkedManifest = _encodeManifest(<Object?, Object?>{
      _mapAsset: <String>[_mapAsset],
    });
    File(
      '${linkedAssets.path}/AssetManifest.bin',
    ).writeAsBytesSync(linkedManifest);
    File('${linkedAssets.path}/AssetManifest.bin.json')
      ..writeAsStringSync(jsonEncode(base64Encode(linkedManifest)));
    if (pruneWebWorkerSourceMap(linkedRoot) || !linkedMap.existsSync()) {
      throw StateError(
        'A map behind a symlinked package path must be preserved',
      );
    }

    final malformedRoot = Directory('${root.path}/malformed')..createSync();
    final malformedAssets = Directory('${malformedRoot.path}/assets')
      ..createSync();
    final malformedMap = File('${malformedRoot.path}/$_workerMapFile');
    malformedMap.parent.createSync(recursive: true);
    malformedMap.writeAsStringSync('map');
    final malformedJs = File('${malformedRoot.path}/$_workerJsFile');
    malformedJs.parent.createSync(recursive: true);
    malformedJs.writeAsStringSync(_sourceMapDirective);
    File('${malformedRoot.path}/flutter_service_worker.js')
        .writeAsStringSync('');
    File('${malformedAssets.path}/AssetManifest.bin').writeAsBytesSync([0xff]);
    File('${malformedAssets.path}/AssetManifest.bin.json')
        .writeAsStringSync('{bad');
    if (pruneWebWorkerSourceMap(malformedRoot) || !malformedMap.existsSync()) {
      throw StateError('Malformed manifests must preserve the worker map');
    }

    final precachedRoot = Directory('${root.path}/precache')..createSync();
    final precachedAssets = Directory('${precachedRoot.path}/assets')
      ..createSync();
    File(
      '${precachedRoot.path}/flutter_service_worker.js',
    ).writeAsStringSync('const RESOURCES = {"$_mapAsset": "hash"};');
    final precachedMap = File('${precachedRoot.path}/$_workerMapFile');
    precachedMap.parent.createSync(recursive: true);
    precachedMap.writeAsStringSync('map');
    final precachedWorker = File('${precachedRoot.path}/$_workerJsFile');
    precachedWorker.parent.createSync(recursive: true);
    precachedWorker.writeAsStringSync('$_sourceMapDirective');
    final precacheManifest = <Object?, Object?>{
      _mapAsset: <String>[_mapAsset],
    };
    final precacheBytes = _encodeManifest(precacheManifest);
    File(
      '${precachedAssets.path}/AssetManifest.bin',
    ).writeAsBytesSync(precacheBytes);
    File(
      '${precachedAssets.path}/AssetManifest.bin.json',
    ).writeAsStringSync(jsonEncode(base64Encode(precacheBytes)));
    if (pruneWebWorkerSourceMap(precachedRoot) ||
        !File('${precachedRoot.path}/$_workerMapFile').existsSync()) {
      throw StateError('A precached map must remain in the staged output');
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
  stdout.writeln('Worker source map and asset manifest checks passed.');
}
