import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import 'file_record.dart';
import '../services/directory_library.dart';
import 'folder_path_utils.dart';

// ====================================================================
// AudioRecord
// ====================================================================

String _safeAudioFormat(String format, {required int maxLength}) {
  const windowsInvalidCharacters = '<>:"/\\|?*';
  final codeUnits = format.codeUnits;
  var trailingDotOrSpaceStart = codeUnits.length;
  while (trailingDotOrSpaceStart > 0 &&
      (codeUnits[trailingDotOrSpaceStart - 1] == 0x20 ||
          codeUnits[trailingDotOrSpaceStart - 1] == 0x2e)) {
    trailingDotOrSpaceStart--;
  }

  final safeFormat = StringBuffer();
  for (var i = 0; i < codeUnits.length; i++) {
    final codeUnit = codeUnits[i];
    final character = String.fromCharCode(codeUnit);
    final needsEscape = codeUnit < 0x20 ||
        character == '%' ||
        windowsInvalidCharacters.contains(character) ||
        i >= trailingDotOrSpaceStart;
    if (needsEscape) {
      safeFormat
        ..write('%')
        ..write(codeUnit.toRadixString(16).padLeft(4, '0'));
    } else {
      safeFormat.write(character);
    }
  }
  final encoded = safeFormat.isEmpty ? '%' : safeFormat.toString();
  if (encoded.length <= maxLength) return encoded;

  final compact = '%fmt${sha256.convert(utf8.encode(format))}';
  if (compact.length > maxLength) {
    throw ArgumentError.value(
      format,
      'format',
      'Audio format cannot fit in a Windows file name.',
    );
  }
  return compact;
}

/// 音频文件记录
class AudioRecord
    with Hashable, Storable, Renamable<AudioRecord>, Movable<AudioRecord>
    implements FileRecord {
  @override
  final String id;
  @override
  final String name; // 用户设置的文件名
  @override
  final String hash; // 音频数据的 MD5 哈希值
  @override
  final String format; // 文件格式（wav, mp3 等）
  @override
  final DateTime createdAt;
  @override
  final DateTime modifiedAt; // 内容最后修改时间（未修改时等于 createdAt）
  @override
  final int size; // 文件大小（字节）
  @override
  final String folder; // 文件夹路径（空字符串表示根目录）
  final String sourceText; // 源文本
  final int duration; // 时长（秒）

  AudioRecord({
    String? id,
    required this.name,
    required this.hash,
    required this.format,
    required this.createdAt,
    DateTime? modifiedAt,
    required this.size,
    this.folder = '',
    this.sourceText = '',
    this.duration = 0,
  })  : modifiedAt = modifiedAt ?? createdAt,
        id = id ?? 'rec_${const Uuid().v4()}';

  /// Audio storage filename for a hash and format, safe on Windows.
  static String storageFileNameFor({
    required String hash,
    required String format,
  }) =>
      '$hash.${_safeAudioFormat(format, maxLength: 254 - hash.length)}';

  /// 音频文件的存储文件名（目录相对路径）
  String get storageFileName => id;
  String get legacyStorageFileName =>
      storageFileNameFor(hash: hash, format: format);

  /// 音频文件的实际存储路径（相对于 tts_audio 目录）
  @override
  String get storagePath => storageFileName;

  /// 文本文件的存储路径
  String get textStoragePath => '$id.txt';
  String get legacyTextStoragePath => '$hash.txt';

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'hash': hash,
        'format': format,
        'createdAt': createdAt.toIso8601String(),
        'modifiedAt': modifiedAt.toIso8601String(),
        'size': size,
        'folder': folder,
        'sourceText': sourceText,
        'duration': duration,
      };

  factory AudioRecord.fromMap(Map<String, dynamic> map) {
    final createdAt = map['createdAt'] != null
        ? DateTime.parse(map['createdAt'] as String)
        : DateTime.now();
    return AudioRecord(
      id: (map['id'] as String?) ?? 'rec_${const Uuid().v4()}',
      name: map['name'] as String? ?? '',
      hash: map['hash'] as String? ?? '',
      format: map['format'] as String? ?? 'wav',
      createdAt: createdAt,
      // 旧记录没有 modifiedAt：回退为 createdAt（向后兼容）
      modifiedAt: map['modifiedAt'] != null
          ? DateTime.parse(map['modifiedAt'] as String)
          : createdAt,
      size: (map['size'] as num?)?.toInt() ?? 0,
      folder: map['folder'] as String? ?? '',
      sourceText: map['sourceText'] as String? ?? '',
      duration: (map['duration'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  AudioRecord copyWithName(String name) => AudioRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
        sourceText: sourceText,
        duration: duration,
      );

  @override
  AudioRecord copyWithFolder(String folder) => AudioRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
        sourceText: sourceText,
        duration: duration,
      );

  AudioRecord copyWith({
    String? name,
    String? folder,
    String? sourceText,
    int? size,
    int? duration,
    DateTime? modifiedAt,
  }) =>
      AudioRecord(
        id: id,
        name: name ?? this.name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt ?? this.modifiedAt,
        size: size ?? this.size,
        duration: duration ?? this.duration,
        folder: folder ?? this.folder,
        sourceText: sourceText ?? this.sourceText,
      );
}

/// Transient views of the files in tts_audio. All mutations use DirectoryLibrary.
abstract final class FileManifest {
  static final library = DirectoryLibrary<AudioRecord>(
    'tts_audio',
    AudioRecord.fromMap,
  );
  static Future<List<AudioRecord>> loadRecords() => library.records();
  static Future<List<AudioRecord>> loadRecordsStrict() => library.records();
  static Future<void> deleteRecord(String id) => library.delete(id);
  static Future<void> deleteRecords(List<String> ids) =>
      library.deleteFiles(ids);
  static Future<void> renameRecord(String id, String newName) =>
      library.renameFile(id, newName);
  static Future<void> moveRecord(String id, String folder) =>
      library.moveFile(id, folder);
  static Future<Uint8List?> readFile(String path) => library.read(path);
  static Future<String?> readFilePath(String path) => library.resolve(path);
  static Future<Set<String>> getAllFolders({bool throwOnError = false}) =>
      library.folders();
  static Future<void> addFolder(String path) => library.createFolder(path);
  static Future<void> removeFolder(String path) =>
      library.delete(path, folder: true);
  static String getFolderBaseName(String path) =>
      FolderPathUtils.getFolderBaseName(path);
  static String getParentFolderPath(String path) =>
      FolderPathUtils.getParentFolderPath(path);
  static List<String> getChildFolderPaths(
    String parent, [
    List<String>? paths,
  ]) =>
      FolderPathUtils.getChildFolderPaths(parent, paths?.toSet() ?? {});
  static String? validateFolderName(String name) =>
      FolderPathUtils.validateFolderName(name);
  static Future<Uint8List?> _readDirectoryFile(
    String name,
    CancelToken? token,
  ) async {
    if (token?.isCancelled == true) throw token!.cancelError!;
    final result = await library.read(name);
    if (token?.isCancelled == true) throw token!.cancelError!;
    return result;
  }

  static Future<Uint8List?> readFileCancellable(
    String fileName, {
    CancelToken? cancelToken,
  }) =>
      _readDirectoryFile(fileName, cancelToken);
}
