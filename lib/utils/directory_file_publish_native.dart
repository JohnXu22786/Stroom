import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

void publishFileWithoutReplacement(String source, String target) {
  final int result;
  if (Platform.isWindows) {
    final createHardLink = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>),
          int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Void>)
        >('CreateHardLinkW');
    final targetPath = target.toNativeUtf16();
    final sourcePath = source.toNativeUtf16();
    try {
      result = createHardLink(targetPath, sourcePath, nullptr);
    } finally {
      calloc.free(targetPath);
      calloc.free(sourcePath);
    }
  } else {
    final link = DynamicLibrary.process()
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
          int Function(Pointer<Utf8>, Pointer<Utf8>)
        >('link');
    final sourcePath = source.toNativeUtf8();
    final targetPath = target.toNativeUtf8();
    try {
      result = link(sourcePath, targetPath);
    } finally {
      calloc.free(sourcePath);
      calloc.free(targetPath);
    }
  }

  final succeeded = Platform.isWindows ? result != 0 : result == 0;
  if (!succeeded) {
    throw FileSystemException(
      'Could not publish staged file without replacement',
      target,
    );
  }
}

void createDirectoryWithoutReplacement(String path) {
  final int result;
  if (Platform.isWindows) {
    final createDirectory = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, Pointer<Void>),
          int Function(Pointer<Utf16>, Pointer<Void>)
        >('CreateDirectoryW');
    final nativePath = path.toNativeUtf16();
    try {
      result = createDirectory(nativePath, nullptr);
    } finally {
      calloc.free(nativePath);
    }
  } else {
    final mkdir = DynamicLibrary.process()
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Uint32),
          int Function(Pointer<Utf8>, int)
        >('mkdir');
    final nativePath = path.toNativeUtf8();
    try {
      result = mkdir(nativePath, 0x1ff);
    } finally {
      calloc.free(nativePath);
    }
  }
  final succeeded = Platform.isWindows ? result != 0 : result == 0;
  if (!succeeded) {
    throw FileSystemException(
      'Could not create directory without replacement',
      path,
    );
  }
}

void moveDirectoryWithoutReplacement(String source, String target) {
  var result = -1;
  if (Platform.isWindows) {
    final moveFile = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
          int Function(Pointer<Utf16>, Pointer<Utf16>)
        >('MoveFileW');
    final sourcePath = source.toNativeUtf16();
    final targetPath = target.toNativeUtf16();
    try {
      result = moveFile(sourcePath, targetPath);
    } finally {
      calloc.free(sourcePath);
      calloc.free(targetPath);
    }
  } else {
    final sourcePath = source.toNativeUtf8();
    final targetPath = target.toNativeUtf8();
    try {
      if (Platform.isMacOS || Platform.isIOS) {
        final renameExclusive = DynamicLibrary.process()
            .lookupFunction<
              Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Uint32),
              int Function(Pointer<Utf8>, Pointer<Utf8>, int)
            >('renamex_np');
        result = renameExclusive(sourcePath, targetPath, 0x4);
      } else if (Platform.isAndroid || Platform.isLinux) {
        final syscallNumber = switch (Abi.current()) {
          Abi.androidArm => 382,
          Abi.androidArm64 => 276,
          Abi.androidIA32 => 353,
          Abi.androidX64 => 316,
          Abi.linuxArm => 382,
          Abi.linuxArm64 => 276,
          Abi.linuxIA32 => 353,
          Abi.linuxX64 => 316,
          _ => throw UnsupportedError('Unsupported Android ABI'),
        };
        try {
          final syscall = DynamicLibrary.process()
              .lookupFunction<
                IntPtr Function(
                  IntPtr,
                  IntPtr,
                  Pointer<Utf8>,
                  IntPtr,
                  Pointer<Utf8>,
                  IntPtr,
                ),
                int Function(int, int, Pointer<Utf8>, int, Pointer<Utf8>, int)
              >('syscall');
          result = syscall(
            syscallNumber,
            -100,
            sourcePath,
            -100,
            targetPath,
            1,
          );
        } on ArgumentError {
          result = -1;
        }
      }
    } finally {
      calloc.free(sourcePath);
      calloc.free(targetPath);
    }
  }
  final succeeded = Platform.isWindows ? result != 0 : result == 0;
  if (!succeeded) {
    if ((Platform.isAndroid || Platform.isLinux) &&
        FileSystemEntity.typeSync(target, followLinks: false) ==
            FileSystemEntityType.notFound) {
      throw UnsupportedError(
        'This kernel does not support atomic no-replace directory publication',
      );
    }
    throw FileSystemException('Could not publish staged directory', target);
  }
}
