import '../services/directory_mode.dart';

/// 文件记录统一接口
/// ImageRecord 和 AudioRecord 都实现此接口
abstract class FileRecord {
  String get id;
  String get name;
  String get format;
  DateTime get createdAt;

  /// 内容最后修改时间（内容未修改过的记录等于 [createdAt]）
  DateTime get modifiedAt;
  int get size;
  String get folder;
}

/// A per-selection guard, not a catalog. A move preserves both attributes.
extension FileSelectionVersion on FileRecord {
  String get fileVersion => '$size:${modifiedAt.microsecondsSinceEpoch}';
}

/// 可被 manifest 管理的记录需要提供哈希值用于去重。
mixin Hashable {
  String get hash;
}

/// 可被 manifest 管理的记录需要提供存储路径。
mixin Storable {
  String get storagePath;
}

/// 支持通过 copyWith 重命名的记录。
mixin Renamable<Self> {
  Self copyWithName(String name);
}

/// 支持通过 copyWith 移动文件夹的记录。
mixin Movable<Self> {
  Self copyWithFolder(String folder);
}

/// Legacy records carry display parts. A directory record retains the actual
/// basename, including extension spelling or the absence of an extension.
extension VisibleFileName on FileRecord {
  String get visibleFileName => DirectoryMode.enabled
      ? id.substring(id.lastIndexOf('/') + 1)
      : '$name.$format';

  String get visibleFormat => DirectoryMode.enabled && format.isNotEmpty
      ? id.substring(id.lastIndexOf('.') + 1)
      : format;

  String exportFileName(String outputFormat) => outputFormat == format
      ? visibleFileName
      : outputFormat.isEmpty
          ? name
          : '$name.$outputFormat';
}
