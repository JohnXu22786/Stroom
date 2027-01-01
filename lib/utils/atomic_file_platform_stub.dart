import 'dart:io';

bool get isWindows => false;

String windowsOrdinalFold(String path) => path;

bool? isCaseSensitiveDirectory(String path) => null;

Future<void> preservePermissions(File target, File replacement) async {}

void Function() guardWindowsFile(String path) =>
    throw UnsupportedError('Windows publication guards require FFI');
