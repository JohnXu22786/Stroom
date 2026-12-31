import 'dart:typed_data';

bool isBlob(Object? value) => false;

int? blobByteLength(Object? value) => null;

Future<String?> sha256OfBlob(Object? value) async => null;

Object createLibraryFile(Uint8List bytes, {DateTime? modified}) =>
    throw UnsupportedError('Web only');

DateTime libraryFileModified(Object? value) =>
    throw UnsupportedError('Web only');

Object createBlob(Uint8List bytes) => bytes;

Future<Uint8List?> readBlob(Object? value) async => null;

Future<Uint8List?> readBlobPrefix(Object? value, int maxBytes) async => null;

Future<Uint8List?> readBlobCancellable(
  Object? value,
  Future<void> cancellation,
) async =>
    null;

Future<({Object? value, bool converted})> migrateStoredValueToBlob(
  Object objectStore,
  String key,
) async =>
    (value: null, converted: false);

Future<int> videoDurationMillis(Object? value) async => 0;

Future<T?> withFileUrl<T>(
        Object? value, Future<T?> Function(String) use) async =>
    null;
