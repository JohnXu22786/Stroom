import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as image;
import 'package:path/path.dart' as p;

Future<XFile> writeCameraPhotoToTemp(Uint8List bytes, XFile source) async {
  final format = image.findFormatForData(bytes);
  final extension = format == image.ImageFormat.png ? 'png' : 'jpg';
  final mimeType = format == image.ImageFormat.png ? 'image/png' : 'image/jpeg';
  final folder = Directory(p.join(Directory.systemTemp.path, 'stroom_camera'));
  await folder.create(recursive: true);
  final path = p.join(
    folder.path,
    'IMG_${DateTime.now().microsecondsSinceEpoch}.$extension',
  );
  await File(path).writeAsBytes(bytes, flush: true);
  return XFile(path, name: p.basename(path), mimeType: mimeType);
}

bool isOwnedCameraPhoto(String path) =>
    p.isWithin(p.join(Directory.systemTemp.path, 'stroom_camera'), path);

Future<void> deleteOwnedCameraPhoto(String path) async {
  if (!isOwnedCameraPhoto(path)) return;
  final file = File(path);
  if (await file.exists()) await file.delete();
}

XFile testPhotoFile(Uint8List bytes, XFile source, {String? mimeType}) {
  if (source.path.isNotEmpty && File(source.path).existsSync()) {
    File(source.path).writeAsBytesSync(bytes, flush: true);
    return XFile(
      source.path,
      name: source.name,
      mimeType: mimeType ?? source.mimeType,
    );
  }
  return XFile.fromData(
    bytes,
    name: source.name,
    mimeType: mimeType ?? source.mimeType,
  );
}

/// Only fresh, app-private camera plugin captures, never picker results.
Future<void> releaseNativeCapture(XFile source) async {
  try {
    await File(source.path).delete();
  } on FileSystemException {
    // The OS can reclaim the plugin's cache entry.
  }
}
