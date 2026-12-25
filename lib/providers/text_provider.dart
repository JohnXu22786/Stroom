import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/directory_mode.dart';
import '../utils/folder_copy_lock.dart';
import '../utils/folder_membership_lock.dart';
import '../utils/folder_operation_rollback.dart';
import '../utils/text_manifest.dart';

// ============================================================================
// 文本记录列表
// ============================================================================

final textRecordsProvider =
    StateNotifierProvider<TextRecordsNotifier, List<TextRecord>>(
  (ref) => TextRecordsNotifier(),
);

// ============================================================================
// 文件夹列表
// ============================================================================

final textFolderListProvider =
    StateNotifierProvider<TextFolderListNotifier, Set<String>>(
  (ref) => TextFolderListNotifier(),
);

// ============================================================================
// 视图模式（false = 列表，true = 缩略图/网格）
// ============================================================================

final textViewModeProvider = StateNotifierProvider<TextViewModeNotifier, bool>((
  ref,
) {
  final notifier = TextViewModeNotifier();
  notifier.load();
  return notifier;
});

// ============================================================================
// 文件夹列表 Notifier
// ============================================================================

class TextFolderListNotifier extends StateNotifier<Set<String>> {
  TextFolderListNotifier() : super({});

  Future<void> loadFolders() async {
    final folders = await TextManifest.getAllFolders();
    state = folders;
  }

  Future<void> addFolder(String name) async {
    await TextManifest.addFolder(name);
    await loadFolders();
  }

  Future<void> removeFolder(String name) async {
    await TextManifest.removeFolder(name);
    await loadFolders();
  }
}

// ============================================================================
// 文本记录 Notifier
// ============================================================================

class TextRecordsNotifier extends StateNotifier<List<TextRecord>> {
  TextRecordsNotifier() : super([]);

  Future<void> loadRecords() async {
    final records = await TextManifest.loadRecords();
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state = List<TextRecord>.from(records);
  }

  Future<void> addRecord(TextRecord record) async {
    await TextManifest.addRecord(record);
    await loadRecords();
  }

  Future<void> deleteRecord(String id) async {
    await TextManifest.deleteRecord(id);
    await loadRecords();
  }

  Future<void> deleteRecords(List<String> ids) async {
    await TextManifest.deleteRecords(ids);
    await loadRecords();
  }

  /// 重命名记录。[format] 在重命名时同步切换文件格式（如 txt → md）时传入；
  /// 为 null 或空时保持原格式不变。
  Future<void> renameRecord(String id, String newName, {String? format}) async {
    if (DirectoryMode.enabled) {
      await TextManifest.library.renameFile(id, newName, format: format);
      return loadRecords();
    }
    TextManifest.invalidateCache();
    if (format == null || format.isEmpty) {
      await TextManifest.renameRecord(id, newName);
    } else {
      final records = await TextManifest.loadRecords();
      final index = records.indexWhere((r) => r.id == id);
      if (index != -1) {
        final r = records[index];
        final updated = r.copyWithName(newName).copyWithFormat(format);
        final oldStoragePath = r.storageFileName;
        final newStoragePath = updated.storageFileName;
        final content = oldStoragePath == newStoragePath
            ? null
            : await TextManifest.readFile(oldStoragePath);
        // The record and content may change while the source bytes are read.
        // A missing initial read may also be stale if a concurrent save has
        // already repointed the record and removed its old file. The lock
        // helper includes the current hash and retries if it changes while
        // locks are being acquired, so validate and reread under those locks.
        var sourceReadFailed = false;
        await TextManifest.withRecordSaveLocks(r.id, r.hash, () async {
          final currentRecords = await TextManifest.loadRecordsUncached();
          TextRecord? current;
          for (final record in currentRecords) {
            if (record.id == r.id) {
              current = record;
              break;
            }
          }

          if (current == null) return;

          final currentUpdated =
              current.copyWithName(newName).copyWithFormat(format);
          final currentStoragePath = current.storageFileName;
          final currentNewStoragePath = currentUpdated.storageFileName;
          var currentContent = content;
          if (currentStoragePath == currentNewStoragePath) {
            currentContent = null;
          } else if (currentContent == null ||
              currentStoragePath != oldStoragePath ||
              current.hash != r.hash) {
            currentContent = await TextManifest.readFile(currentStoragePath);
          }
          if (currentStoragePath != currentNewStoragePath &&
              currentContent == null) {
            sourceReadFailed = true;
            return;
          }

          if (currentContent != null) {
            await TextManifest.writeFile(
              currentNewStoragePath,
              currentContent,
            );
          }
          try {
            await TextManifest.updateRecord(currentUpdated);
          } catch (_) {
            if (currentContent != null) {
              // Remove the new path only when no record references it. The
              // hash-locked check prevents a concurrent save from publishing
              // a reference between the check and deletion.
              try {
                await TextManifest.deleteFileIfUnreferenced(
                  currentUpdated.hash,
                  currentNewStoragePath,
                );
              } catch (cleanupError) {
                debugPrint(
                    'Failed to clean up renamed text file: $cleanupError');
              }
            }
            rethrow;
          }
          if (currentContent != null) {
            await TextManifest.deleteFileIfUnreferenced(
              current.hash,
              currentStoragePath,
            );
          }
        });
        if (sourceReadFailed) {
          await loadRecords();
          throw Exception('无法读取原文件内容，格式转换未完成');
        }
      }
    }
    await loadRecords();
  }

  Future<void> moveRecord(String id, String targetFolder) async {
    await TextManifest.moveRecord(id, targetFolder);
    await loadRecords();
  }

  // ====================================================================
  // 文件夹管理
  // ====================================================================

  /// 获取所有有效文件夹（含空文件夹 + 记录中存在的文件夹）
  Future<Set<String>> getFolders() async {
    return TextManifest.getAllFolders();
  }

  /// 创建文件夹
  Future<void> createFolder(String folderName) async {
    await TextManifest.addFolder(folderName);
  }

  /// 删除文件夹（同时删除内部所有记录）
  Future<void> deleteFolder(String folderName) async {
    await TextManifest.removeFolder(folderName);
    await loadRecords();
  }

  /// 获取某个文件夹的所有后代文件夹路径
  Future<List<String>> _getDescendantFolders(String folderPath) async {
    final prefix = folderPath.isEmpty ? '' : '$folderPath/';
    final seen = <String>{};
    final result = <String>[];
    for (final r in state) {
      if (r.folder.startsWith(prefix) && r.folder != folderPath) {
        if (seen.add(r.folder)) {
          result.add(r.folder);
        }
      }
    }
    final allFolders = await TextManifest.getAllFolders();
    for (final f in allFolders) {
      if (f.startsWith(prefix) && f != folderPath) {
        if (seen.add(f)) result.add(f);
      }
    }
    return result;
  }

  /// 重命名文件夹（只更新末级名称，保留层级结构）
  Future<void> renameFolder(String oldName, String newName) async {
    if (DirectoryMode.enabled) {
      await TextManifest.library.renameFolder(oldName, newName);
      return loadRecords();
    }
    TextManifest.invalidateCache();
    final parentPath = TextManifest.getParentFolderPath(oldName);
    final newNameTrimmed = newName.trim();
    final newPath =
        parentPath.isEmpty ? newNameTrimmed : '$parentPath/$newNameTrimmed';

    // 空源 / 非法名 / 无操作重命名（新路径与原路径相同）或自嵌套重命名：
    // 直接返回，否则 removeFolderFromCache 会把记录误移到根目录
    if (oldName.isEmpty ||
        TextManifest.validateFolderName(newNameTrimmed) != null ||
        newPath == oldName ||
        newPath.startsWith('$oldName/')) {
      return;
    }

    // 目标位置（或其下）已存在同名文件夹：拒绝（防御性，UI 层已阻止），
    // 避免两个文件夹被静默合并
    final existing = await TextManifest.getAllFolders();
    if (existing.any((f) => f == newPath || f.startsWith('$newPath/'))) return;

    final records = await TextManifest.loadRecords();
    final originalFolders = await TextManifest.getAllFolders();
    final recordsToRestore = List<TextRecord>.unmodifiable(records.where(
        (record) =>
            record.folder == oldName ||
            record.folder.startsWith('${oldName}/')));
    final rollbackFolderAncestors = <String>{};
    await runFolderOperationWithRollback<TextRecord>(
      originalRecords: recordsToRestore,
      rollbackFolderSubtrees: {oldName, newPath},
      rollbackFolderPaths: rollbackFolderAncestors,
      createdFolderPaths: folderOperationDestinationPaths(
        sourceFolder: oldName,
        destinationFolder: newPath,
        originalFolders: originalFolders,
        originalRecords: recordsToRestore,
        recordFolder: (record) => record.folder,
      ).union(rollbackFolderAncestors),
      originalFolders: originalFolders,
      recordId: (record) => record.id,
      recordFolder: (record) => record.folder,
      loadRecords: TextManifest.loadRecords,
      getFolders: TextManifest.getAllFolders,
      moveRecordIfFolder: TextManifest.moveRecordIfFolder,
      addFolder: TextManifest.addFolder,
      removeFolder: TextManifest.removeFolderMetadataFromCache,
      operation: (moveOperationRecord) async {
        for (final r in records) {
          if (r.folder == oldName) {
            await moveOperationRecord(r.id, r.folder, newPath);
          }
        }

        final descendants = await _getDescendantFolders(oldName);
        for (final desc in descendants) {
          final suffix = desc.substring(oldName.length);
          final newDescPath = '$newPath$suffix';
          for (final r in records) {
            if (r.folder == desc) {
              await moveOperationRecord(r.id, r.folder, newDescPath);
            }
          }
          // Empty subfolders (no records) must stay in the folder cache; otherwise the old-path cleanup would drop their paths.
          await TextManifest.addFolder(newDescPath);
        }

        await TextManifest.addFolder(newPath);
        await TextManifest.removeFolderMetadataFromCache(oldName);
        for (final desc in descendants) {
          await TextManifest.removeFolderMetadataFromCache(desc);
        }

        await loadRecords();
      },
    );
  }

  /// 移动文件夹（保持层级结构，整体搬入目标文件夹）
  Future<void> moveFolder(String sourceName, String targetParent) async {
    if (DirectoryMode.enabled) {
      await TextManifest.library.moveFolder(sourceName, targetParent);
      return loadRecords();
    }
    TextManifest.invalidateCache();
    final baseName = TextManifest.getFolderBaseName(sourceName);
    // 规范化目标父路径（去首尾空白与尾部斜杠），'' 表示根目录
    final targetParentClean = targetParent.trim().replaceAll(
          RegExp(r'/+$'),
          '',
        );
    final newPath =
        targetParentClean.isEmpty ? baseName : '$targetParentClean/$baseName';

    // 防止空源 / 纯空白目标 / 无操作移动（目标为当前位置）或移动到
    // 自身/子文件夹：否则 removeFolderFromCache 会把记录误移到根目录，
    // 造成数据损坏
    if (sourceName.isEmpty ||
        (targetParent.isNotEmpty && targetParentClean.isEmpty) ||
        newPath == sourceName ||
        newPath.startsWith('$sourceName/')) {
      return;
    }

    // 目标位置（或其下）已存在同名文件夹：拒绝，避免静默合并
    final existing = await TextManifest.getAllFolders();
    if (existing.any((f) => f == newPath || f.startsWith('$newPath/'))) return;

    final records = await TextManifest.loadRecords();
    final originalFolders = await TextManifest.getAllFolders();
    final recordsToRestore = List<TextRecord>.unmodifiable(records.where(
        (record) =>
            record.folder == sourceName ||
            record.folder.startsWith('${sourceName}/')));
    final rollbackFolderAncestors = <String>{};
    if (targetParentClean.isNotEmpty) {
      var ancestor = targetParentClean;
      while (ancestor.isNotEmpty) {
        rollbackFolderAncestors.add(ancestor);
        ancestor = TextManifest.getParentFolderPath(ancestor);
      }
    }
    await runFolderOperationWithRollback<TextRecord>(
      originalRecords: recordsToRestore,
      rollbackFolderSubtrees: {sourceName, newPath},
      rollbackFolderPaths: rollbackFolderAncestors,
      createdFolderPaths: folderOperationDestinationPaths(
        sourceFolder: sourceName,
        destinationFolder: newPath,
        originalFolders: originalFolders,
        originalRecords: recordsToRestore,
        recordFolder: (record) => record.folder,
      ).union(rollbackFolderAncestors),
      originalFolders: originalFolders,
      recordId: (record) => record.id,
      recordFolder: (record) => record.folder,
      loadRecords: TextManifest.loadRecords,
      getFolders: TextManifest.getAllFolders,
      moveRecordIfFolder: TextManifest.moveRecordIfFolder,
      addFolder: TextManifest.addFolder,
      removeFolder: TextManifest.removeFolderMetadataFromCache,
      operation: (moveOperationRecord) async {
        for (final r in records) {
          if (r.folder == sourceName) {
            await moveOperationRecord(r.id, r.folder, newPath);
          }
        }

        final descendants = await _getDescendantFolders(sourceName);
        for (final desc in descendants) {
          final suffix = desc.substring(sourceName.length);
          final newDescPath = '$newPath$suffix';
          for (final r in records) {
            if (r.folder == desc) {
              await moveOperationRecord(r.id, r.folder, newDescPath);
            }
          }
          // Empty subfolders (no records) must stay in the folder cache; otherwise the old-path cleanup would drop their paths.
          await TextManifest.addFolder(newDescPath);
        }

        await TextManifest.removeFolderMetadataFromCache(sourceName);
        for (final desc in descendants) {
          await TextManifest.removeFolderMetadataFromCache(desc);
        }

        await TextManifest.addFolder(newPath);
        if (targetParentClean.isNotEmpty) {
          await TextManifest.addFolder(targetParentClean);
          // 空文件夹移动不经过 moveRecord，祖先目录不会被自动跟踪，需逐级补齐
          var ancestor = TextManifest.getParentFolderPath(targetParentClean);
          while (ancestor.isNotEmpty) {
            await TextManifest.addFolder(ancestor);
            ancestor = TextManifest.getParentFolderPath(ancestor);
          }
        }

        await loadRecords();
      },
    );
  }

  /// 复制文件夹（保持层级结构，整体复制到目标文件夹）
  Future<void> copyFolder(String sourceName, String targetParent) async {
    if (DirectoryMode.enabled) {
      await TextManifest.library
          .moveFolder(sourceName, targetParent, copy: true);
      return loadRecords();
    }
    final baseName = TextManifest.getFolderBaseName(sourceName);
    // 规范化目标父路径（去首尾空白与尾部斜杠），'' 表示根目录
    final targetParentClean = targetParent.trim().replaceAll(
          RegExp(r'/+$'),
          '',
        );
    final newPath =
        targetParentClean.isEmpty ? baseName : '$targetParentClean/$baseName';

    // 防止空源 / 纯空白目标 / 复制到自身/子文件夹（或原地复制），
    // 避免文件夹内出现重复记录与自我嵌套
    if (sourceName.isEmpty ||
        (targetParent.isNotEmpty && targetParentClean.isEmpty) ||
        newPath == sourceName ||
        newPath.startsWith('$sourceName/')) {
      return;
    }

    await FolderCopyLock.withLock(
      'text',
      newPath,
      () => FolderMembershipLock.withCopyLock(
        'text',
        sourceName,
        () => _copyFolderToDestination(sourceName, targetParentClean, newPath),
      ),
    );
  }

  Future<void> _copyFolderToDestination(
    String sourceName,
    String targetParentClean,
    String newPath,
  ) async {
    final prefix = '$sourceName/';
    final initialRecords = (await TextManifest.loadRecords()).where(
      (record) =>
          record.folder == sourceName || record.folder.startsWith(prefix),
    );
    final initialKeys = initialRecords.map((record) => record.hash).toSet();
    var retry = false;
    Future<void> publishWithLocks() async {
      final records = (await TextManifest.loadRecordsStrict())
          .where(
            (record) =>
                record.folder == sourceName || record.folder.startsWith(prefix),
          )
          .toList();
      if (records.any((record) => !initialKeys.contains(record.hash))) {
        retry = true;
        return;
      }
      await FolderMembershipLock.afterCopySnapshotForTesting?.call();
      await _copyFolderSnapshot(
        sourceName,
        targetParentClean,
        newPath,
        records,
      );
    }

    await TextManifest.withCopySourceLocks(initialKeys, publishWithLocks);
    if (retry)
      await _copyFolderToDestination(sourceName, targetParentClean, newPath);
  }

  Future<void> _copyFolderSnapshot(
    String sourceName,
    String targetParentClean,
    String newPath,
    List<TextRecord> records,
  ) async {
    // 目标位置（或其下）已存在同名文件夹：拒绝，避免重复复制/合并
    final existing = await TextManifest.getAllFolders();
    if (existing.any((f) => f == newPath || f.startsWith('$newPath/'))) return;

    // Snapshot: addRecord mutates the manifest cache, which loadRecords
    // returns directly — iterating it while copying would throw
    // ConcurrentModificationError.

    final rollbackFolderAncestors = <String>{};
    if (targetParentClean.isNotEmpty) {
      var ancestor = targetParentClean;
      while (ancestor.isNotEmpty) {
        rollbackFolderAncestors.add(ancestor);
        ancestor = TextManifest.getParentFolderPath(ancestor);
      }
    }
    final rollbackRecordIds = <String>{};
    Future<void> addCopiedRecord(TextRecord record) async {
      rollbackRecordIds.add(record.id);
      await TextManifest.addRecord(record);
    }

    await runFolderOperationWithRollback<TextRecord>(
      originalRecords: const [],
      originalFolders: existing,
      rollbackFolderSubtrees: {newPath},
      rollbackRecordIds: rollbackRecordIds,
      rollbackFolderPaths: rollbackFolderAncestors,
      createdFolderPaths: folderOperationDestinationPaths(
        sourceFolder: sourceName,
        destinationFolder: newPath,
        originalFolders: existing,
        originalRecords: records,
        recordFolder: (record) => record.folder,
      ).union(rollbackFolderAncestors),
      recordId: (record) => record.id,
      recordFolder: (record) => record.folder,
      loadRecords: TextManifest.loadRecords,
      getFolders: TextManifest.getAllFolders,
      moveRecordIfFolder: TextManifest.moveRecordIfFolder,
      addFolder: TextManifest.addFolder,
      removeFolder: TextManifest.removeFolderFromCache,
      deleteRecords: TextManifest.deleteRecords,
      operation: (moveOperationRecord) async {
        for (final r in records) {
          if (r.folder == sourceName) {
            await addCopiedRecord(
              TextRecord(
                name: r.name,
                hash: r.hash,
                format: r.format,
                createdAt: DateTime.now(),
                size: r.size,
                folder: newPath,
                textLength: r.textLength,
              ),
            );
          }
        }

        final descendants = await _getDescendantFolders(sourceName);
        for (final desc in descendants) {
          final suffix = desc.substring(sourceName.length);
          final newDescPath = '$newPath$suffix';
          for (final r in records) {
            if (r.folder == desc) {
              await addCopiedRecord(
                TextRecord(
                  name: r.name,
                  hash: r.hash,
                  format: r.format,
                  createdAt: DateTime.now(),
                  size: r.size,
                  folder: newDescPath,
                  textLength: r.textLength,
                ),
              );
            }
          }
          // Empty subfolders (no records) must stay in the folder cache;
          // otherwise the old-path cleanup would drop their paths.
          await TextManifest.addFolder(newDescPath);
        }

        await TextManifest.addFolder(newPath);
        if (targetParentClean.isNotEmpty) {
          await TextManifest.addFolder(targetParentClean);
          // 空文件夹复制不经过 addRecord，祖先目录不会被自动跟踪，需逐级补齐
          var ancestor = TextManifest.getParentFolderPath(targetParentClean);
          while (ancestor.isNotEmpty) {
            await TextManifest.addFolder(ancestor);
            ancestor = TextManifest.getParentFolderPath(ancestor);
          }
        }

        await loadRecords();
      },
    );
  }
}

// ============================================================================
// 视图模式 Notifier（持久化到 SharedPreferences）
// ============================================================================

class TextViewModeNotifier extends StateNotifier<bool> {
  TextViewModeNotifier() : super(false);

  static const String _storageKey = 'text_view_mode';

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = prefs.getBool(_storageKey) ?? false;
    } catch (e) {
      debugPrint('TextViewModeNotifier.load error: $e');
    }
  }

  Future<void> toggle() async {
    final newValue = !state;
    state = newValue;
    await _persist(newValue);
  }

  Future<void> setViewMode(bool isGrid) async {
    state = isGrid;
    await _persist(isGrid);
  }

  Future<void> _persist(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_storageKey, value);
    } catch (e) {
      debugPrint('TextViewModeNotifier._persist error: $e');
    }
  }
}
