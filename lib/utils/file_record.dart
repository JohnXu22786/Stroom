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

/// 旧版记录的校验字段，仅用于数据转换。
mixin Hashable {
  String get hash;
}

/// 文件库根目录内的相对路径。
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
  String get visibleFileName => id.substring(id.lastIndexOf('/') + 1);

  String get visibleFormat {
    if (format.isEmpty) return format;
    final fileName = visibleFileName;
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? format : fileName.substring(dot + 1);
  }

  String exportFileName(String outputFormat) => outputFormat == format
      ? visibleFileName
      : outputFormat.isEmpty
          ? name
          : '$name.$outputFormat';
}
