import 'dart:typed_data';

import 'package:camera/camera.dart';

Future<XFile> writeCameraPhotoToTemp(Uint8List bytes, XFile source) async =>
    XFile.fromData(
      bytes,
      name: source.name,
      mimeType: source.mimeType ?? 'image/jpeg',
    );

XFile testPhotoFile(Uint8List bytes, XFile source, {String? mimeType}) =>
    XFile.fromData(
      bytes,
      name: source.name,
      mimeType: mimeType ?? source.mimeType,
    );

bool isOwnedCameraPhoto(String path) => false;

Future<void> deleteOwnedCameraPhoto(String path) async {}

Future<void> releaseNativeCapture(XFile source) async {}
