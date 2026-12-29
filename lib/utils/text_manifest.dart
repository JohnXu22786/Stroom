import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'file_record.dart';
import 'directory_store.dart';
import '../services/directory_library.dart';
import 'folder_path_utils.dart';

// ====================================================================
// TextRecord
// ====================================================================

/// 文本文件记录
class TextRecord
    with Hashable, Storable, Renamable<TextRecord>, Movable<TextRecord>
    implements FileRecord {
  @override
  final String id;
  @override
  final String name; // 用户设置的文件名（不含扩展名）
  @override
  final String hash; // 文本内容的 MD5 哈希值
  @override
  final String format; // 文件格式（txt/srt/vtt 等）
  @override
  final DateTime createdAt;
  @override
  final DateTime modifiedAt; // 内容最后修改时间（未修改时等于 createdAt）
  @override
  final int size; // 文件大小（字节）
  @override
  final String folder; // 文件夹路径（空字符串表示根目录）
  final int textLength; // 文本字符长度

  TextRecord({
    String? id,
    required this.name,
    required this.hash,
    this.format = 'txt',
    required this.createdAt,
    DateTime? modifiedAt,
    required this.size,
    this.folder = '',
    this.textLength = 0,
  })  : modifiedAt = modifiedAt ?? createdAt,
        id = id ?? 'txt_${const Uuid().v4()}';

  /// 实体文件存储名
  String get storageFileName => id;
  String get legacyStorageFileName {
    final extension = format == 'srt' || format == 'vtt' ? format : 'txt';
    return '$hash.$extension';
  }

  @override
  String get storagePath => storageFileName;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'hash': hash,
        'format': format,
        'createdAt': createdAt.toIso8601String(),
        'modifiedAt': modifiedAt.toIso8601String(),
        'size': size,
        'folder': folder,
        'textLength': textLength,
      };

  factory TextRecord.fromMap(Map<String, dynamic> map) {
    final createdAt = map['createdAt'] != null
        ? DateTime.parse(map['createdAt'] as String)
        : DateTime.now();
    return TextRecord(
      id: map['id'] as String?,
      name: map['name'] as String? ?? '',
      hash: map['hash'] as String? ?? '',
      format: map['format'] as String? ?? 'txt',
      createdAt: createdAt,
      // 旧记录没有 modifiedAt：回退为 createdAt（向后兼容）
      modifiedAt: map['modifiedAt'] != null
          ? DateTime.parse(map['modifiedAt'] as String)
          : createdAt,
      size: (map['size'] as num?)?.toInt() ?? 0,
      folder: map['folder'] as String? ?? '',
      textLength: (map['textLength'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  TextRecord copyWithName(String name) => TextRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
        textLength: textLength,
      );

  /// 修改文件格式（重命名时通过下拉框切换扩展名）
  TextRecord copyWithFormat(String format) => TextRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
        textLength: textLength,
      );

  @override
  TextRecord copyWithFolder(String folder) => TextRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
        textLength: textLength,
      );

  TextRecord copyWith({
    String? name,
    String? folder,
    int? size,
    int? textLength,
    DateTime? modifiedAt,
  }) =>
      TextRecord(
        id: id,
        name: name ?? this.name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt ?? this.modifiedAt,
        size: size ?? this.size,
        folder: folder ?? this.folder,
        textLength: textLength ?? this.textLength,
      );
}

/// Transient views of the files in texts. All mutations use DirectoryLibrary.
abstract final class TextManifest {
  static final library = DirectoryLibrary<TextRecord>(
    'texts',
    TextRecord.fromMap,
  );
  static Future<List<TextRecord>> loadRecords() => library.records();
  static Future<List<TextRecord>> loadRecordsStrict() => library.records();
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
  static Future<List<TextRecord>> loadRecordsUncached() => library.records();
  static Future<String> _saveDirectoryText(
    TextRecord record,
    String text, {
    bool replace = false,
  }) async {
    final bytes = utf8.encode(text);
    final saved = replace
        ? await library.replace(
            record.id,
            record.folder,
            record.name,
            record.format,
            bytes,
          )
        : await library.save(record.folder, record.name, record.format, bytes);
    return (await library.resolve(saved.id))!;
  }

  static Future<bool> _createDirectoryText(
    TextRecord record,
    String text,
  ) async {
    try {
      await library.save(
        record.folder,
        record.name,
        record.format,
        utf8.encode(text),
        exact: true,
      );
      return true;
    } on DirectoryConflict {
      return false;
    }
  }

  static Future<String> updateTextRecord(TextRecord record, String text) =>
      _saveDirectoryText(record, text, replace: true);
  static Future<String> saveTextRecord(TextRecord record, String text) =>
      _saveDirectoryText(record, text);
  static Future<bool> saveTextRecordIfUnique(TextRecord record, String text) =>
      _createDirectoryText(record, text);

  /// 读取文本内容从文件
  static Future<String?> readText(String fileName) async {
    final bytes = await readFile(fileName);
    if (bytes == null) return null;
    if (bytes.isEmpty) return '';
    return utf8.decode(bytes);
  }
}
