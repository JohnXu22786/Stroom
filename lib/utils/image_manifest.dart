import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import 'file_record.dart';
import '../services/directory_library.dart';
import 'folder_path_utils.dart';

// ====================================================================
// ImageRecord
// ====================================================================

/// 图片文件记录
class ImageRecord
    with Hashable, Storable, Renamable<ImageRecord>, Movable<ImageRecord>
    implements FileRecord {
  @override
  final String id;
  @override
  final String name; // 用户设置的文件名（不含扩展名）
  @override
  final String hash; // 图片数据的 MD5 哈希值
  @override
  final String format; // 文件格式（jpg, png 等）
  @override
  final DateTime createdAt;
  @override
  final DateTime modifiedAt; // 内容最后修改时间（未修改时等于 createdAt）
  @override
  final int size; // 文件大小（字节）
  @override
  final String folder; // 文件夹路径（空字符串表示根目录）

  ImageRecord({
    String? id,
    required this.name,
    required this.hash,
    required this.format,
    required this.createdAt,
    DateTime? modifiedAt,
    required this.size,
    this.folder = '',
  })  : modifiedAt = modifiedAt ?? createdAt,
        id = id ?? 'img_${const Uuid().v4()}';

  /// 实体文件存储名
  String get storageFileName => id;
  String get legacyStorageFileName => '$hash.$format';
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
      };

  factory ImageRecord.fromMap(Map<String, dynamic> map) {
    final createdAt = map['createdAt'] != null
        ? DateTime.parse(map['createdAt'] as String)
        : DateTime.now();
    return ImageRecord(
      id: map['id'] as String?,
      name: map['name'] as String? ?? '',
      hash: map['hash'] as String? ?? '',
      format: map['format'] as String? ?? 'jpg',
      createdAt: createdAt,
      // 旧记录没有 modifiedAt：回退为 createdAt（向后兼容）
      modifiedAt: map['modifiedAt'] != null
          ? DateTime.parse(map['modifiedAt'] as String)
          : createdAt,
      size: (map['size'] as num?)?.toInt() ?? 0,
      folder: map['folder'] as String? ?? '',
    );
  }

  @override
  ImageRecord copyWithName(String name) => ImageRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
      );

  @override
  ImageRecord copyWithFolder(String folder) => ImageRecord(
        id: id,
        name: name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt,
        size: size,
        folder: folder,
      );

  ImageRecord copyWith({
    String? name,
    String? folder,
    int? size,
    DateTime? modifiedAt,
  }) =>
      ImageRecord(
        id: id,
        name: name ?? this.name,
        hash: hash,
        format: format,
        createdAt: createdAt,
        modifiedAt: modifiedAt ?? this.modifiedAt,
        size: size ?? this.size,
        folder: folder ?? this.folder,
      );
}

/// Transient views of the files in pictures. All mutations use DirectoryLibrary.
abstract final class ImageManifest {
  static final library = DirectoryLibrary<ImageRecord>(
    'pictures',
    ImageRecord.fromMap,
  );
  static Future<List<ImageRecord>> loadRecords() => library.records();
  static Future<List<ImageRecord>> loadRecordsStrict() => library.records();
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
}
