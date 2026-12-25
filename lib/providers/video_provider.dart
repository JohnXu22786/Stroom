import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/directory_mode.dart';
import '../utils/folder_copy_lock.dart';
import '../utils/folder_membership_lock.dart';
import '../utils/folder_operation_rollback.dart';
import '../utils/video_manifest.dart';

// ============================================================================
// 视频记录列表
// ============================================================================

final videoRecordsProvider =
    StateNotifierProvider<VideoRecordsNotifier, List<VideoRecord>>(
  (ref) => VideoRecordsNotifier(),
);

// ============================================================================
// 文件夹列表
// ============================================================================

final videoFolderListProvider =
    StateNotifierProvider<VideoFolderListNotifier, Set<String>>(
  (ref) => VideoFolderListNotifier(),
);

// ============================================================================
// 视图模式（false = 列表，true = 缩略图/网格）
// ============================================================================

final videoViewModeProvider =
    StateNotifierProvider<VideoViewModeNotifier, bool>((ref) {
  final notifier = VideoViewModeNotifier();
  notifier.load();
  return notifier;
});

// ============================================================================
// 文件夹列表 Notifier
// ============================================================================

class VideoFolderListNotifier extends StateNotifier<Set<String>> {
  VideoFolderListNotifier() : super({});

  Future<void> loadFolders() async {
    final folders = await VideoManifest.getAllFolders();
    state = folders;
  }

  Future<void> addFolder(String name) async {
    await VideoManifest.addFolder(name);
    await loadFolders();
  }

  Future<void> removeFolder(String name) async {
    await VideoManifest.removeFolder(name);
    await loadFolders();
  }
}

// ============================================================================
// 视频记录 Notifier
// ============================================================================

class VideoRecordsNotifier extends StateNotifier<List<VideoRecord>> {
  VideoRecordsNotifier() : super([]);

  Future<void> loadRecords() async {
    final records = await VideoManifest.loadRecords();
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state = List<VideoRecord>.from(records);
  }

  Future<void> addRecord(VideoRecord record) async {
    await VideoManifest.addRecord(record);
    await loadRecords();
  }

  Future<void> deleteRecord(String id) async {
    await VideoManifest.deleteRecord(id);
    await loadRecords();
  }

  Future<void> deleteRecords(List<String> ids) async {
    await VideoManifest.deleteRecords(ids);
    await loadRecords();
  }

  Future<void> renameRecord(String id, String newName) async {
    VideoManifest.invalidateCache();
    await VideoManifest.renameRecord(id, newName);
    await loadRecords();
  }

  Future<void> moveRecord(String id, String targetFolder) async {
    await VideoManifest.moveRecord(id, targetFolder);
    await loadRecords();
  }

  // ====================================================================
  // 文件夹管理
  // ====================================================================

  /// 获取所有有效文件夹（含空文件夹 + 记录中存在的文件夹）
  Future<Set<String>> getFolders() async {
    return VideoManifest.getAllFolders();
  }

  /// 创建文件夹
  Future<void> createFolder(String folderName) async {
    await VideoManifest.addFolder(folderName);
  }

  /// 删除文件夹（同时删除内部所有记录）
  Future<void> deleteFolder(String folderName) async {
    await VideoManifest.removeFolder(folderName);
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
    final allFolders = await VideoManifest.getAllFolders();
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
      await VideoManifest.library.renameFolder(oldName, newName);
      return loadRecords();
    }
    VideoManifest.invalidateCache();
    final parentPath = VideoManifest.getParentFolderPath(oldName);
    final newNameTrimmed = newName.trim();
    final newPath =
        parentPath.isEmpty ? newNameTrimmed : '$parentPath/$newNameTrimmed';

    // 空源 / 非法名 / 无操作重命名（新路径与原路径相同）或自嵌套重命名：
    // 直接返回，否则 removeFolderFromCache 会把记录误移到根目录
    if (oldName.isEmpty ||
        VideoManifest.validateFolderName(newNameTrimmed) != null ||
        newPath == oldName ||
        newPath.startsWith('$oldName/')) {
      return;
    }

    // 目标位置（或其下）已存在同名文件夹：拒绝（防御性，UI 层已阻止），
    // 避免两个文件夹被静默合并
    final existing = await VideoManifest.getAllFolders();
    if (existing.any((f) => f == newPath || f.startsWith('$newPath/'))) return;

    final records = await VideoManifest.loadRecords();
    final originalFolders = await VideoManifest.getAllFolders();
    final recordsToRestore = List<VideoRecord>.unmodifiable(records.where(
        (record) =>
            record.folder == oldName ||
            record.folder.startsWith('${oldName}/')));
    final rollbackFolderAncestors = <String>{};
    await runFolderOperationWithRollback<VideoRecord>(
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
      loadRecords: VideoManifest.loadRecords,
      getFolders: VideoManifest.getAllFolders,
      moveRecordIfFolder: VideoManifest.moveRecordIfFolder,
      addFolder: VideoManifest.addFolder,
      removeFolder: VideoManifest.removeFolderMetadataFromCache,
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
          await VideoManifest.addFolder(newDescPath);
        }

        await VideoManifest.addFolder(newPath);
        await VideoManifest.removeFolderMetadataFromCache(oldName);
        for (final desc in descendants) {
          await VideoManifest.removeFolderMetadataFromCache(desc);
        }

        await loadRecords();
      },
    );
  }

  /// 移动文件夹（保持层级结构，整体搬入目标文件夹）
  Future<void> moveFolder(String sourceName, String targetParent) async {
    if (DirectoryMode.enabled) {
      await VideoManifest.library.moveFolder(sourceName, targetParent);
      return loadRecords();
    }
    VideoManifest.invalidateCache();
    final baseName = VideoManifest.getFolderBaseName(sourceName);
    // 规范化目标父路径（去首尾空白与尾部斜杠），'' 表示根目录
    final targetParentClean =
        targetParent.trim().replaceAll(RegExp(r'/+$'), '');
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
    final existing = await VideoManifest.getAllFolders();
    if (existing.any((f) => f == newPath || f.startsWith('$newPath/'))) return;

    final records = await VideoManifest.loadRecords();
    final originalFolders = await VideoManifest.getAllFolders();
    final recordsToRestore = List<VideoRecord>.unmodifiable(records.where(
        (record) =>
            record.folder == sourceName ||
            record.folder.startsWith('${sourceName}/')));
    final rollbackFolderAncestors = <String>{};
    if (targetParentClean.isNotEmpty) {
      var ancestor = targetParentClean;
      while (ancestor.isNotEmpty) {
        rollbackFolderAncestors.add(ancestor);
        ancestor = VideoManifest.getParentFolderPath(ancestor);
      }
    }
    await runFolderOperationWithRollback<VideoRecord>(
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
      loadRecords: VideoManifest.loadRecords,
      getFolders: VideoManifest.getAllFolders,
      moveRecordIfFolder: VideoManifest.moveRecordIfFolder,
      addFolder: VideoManifest.addFolder,
      removeFolder: VideoManifest.removeFolderMetadataFromCache,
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
          await VideoManifest.addFolder(newDescPath);
        }

        await VideoManifest.removeFolderMetadataFromCache(sourceName);
        for (final desc in descendants) {
          await VideoManifest.removeFolderMetadataFromCache(desc);
        }

        await VideoManifest.addFolder(newPath);
        if (targetParentClean.isNotEmpty) {
          await VideoManifest.addFolder(targetParentClean);
          // 空文件夹移动/复制不经过 moveRecord/addRecord，
          // 祖先目录不会被自动跟踪，需逐级补齐
          var ancestor = VideoManifest.getParentFolderPath(targetParentClean);
          while (ancestor.isNotEmpty) {
            await VideoManifest.addFolder(ancestor);
            ancestor = VideoManifest.getParentFolderPath(ancestor);
          }
        }

        await loadRecords();
      },
    );
  }

  /// 复制文件夹（保持层级结构，整体复制到目标文件夹）
  Future<void> copyFolder(String sourceName, String targetParent) async {
    if (DirectoryMode.enabled) {
      await VideoManifest.library
          .moveFolder(sourceName, targetParent, copy: true);
      return loadRecords();
    }
    final baseName = VideoManifest.getFolderBaseName(sourceName);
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
      'video',
      newPath,
      () => FolderMembershipLock.withCopyLock(
        'video',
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
    final initialRecords = (await VideoManifest.loadRecords()).where(
      (record) =>
          record.folder == sourceName || record.folder.startsWith(prefix),
    );
    final initialKeys = initialRecords.map((record) => record.hash).toSet();
    final initialFolders = await VideoManifest.getAllFolders();
    final sourceFolders = <String>{sourceName};
    final foldersToLock = <String>{sourceName, newPath};
    for (final folder in initialFolders) {
      if (folder.startsWith(prefix)) {
        sourceFolders.add(folder);
        foldersToLock.add('$newPath${folder.substring(sourceName.length)}');
      }
    }
    var retry = false;
    Future<void> publishWithLocks() async {
      final currentFolders = await VideoManifest.getAllFolders();
      if (currentFolders.any(
        (folder) =>
            (folder == sourceName || folder.startsWith(prefix)) &&
            !sourceFolders.contains(folder),
      )) {
        retry = true;
        return;
      }
      final records = (await VideoManifest.loadRecordsStrict())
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

    await VideoManifest.withFolderReadLocks(
      foldersToLock,
      () => VideoManifest.withSaveLocks(
        initialKeys,
        () => VideoManifest.withRecordMutationLock(publishWithLocks),
      ),
    );
    if (retry)
      await _copyFolderToDestination(sourceName, targetParentClean, newPath);
  }

  Future<void> _copyFolderSnapshot(
    String sourceName,
    String targetParentClean,
    String newPath,
    List<VideoRecord> records,
  ) async {
    // 目标位置（或其下）已存在同名文件夹：拒绝，避免重复复制/合并
    final existing = await VideoManifest.getAllFolders();
    if (existing.any((f) => f == newPath || f.startsWith('$newPath/'))) return;

    // Snapshot: addRecord mutates the manifest cache, which loadRecords
    // returns directly — iterating it while copying would throw
    // ConcurrentModificationError.

    final rollbackFolderAncestors = <String>{};
    if (targetParentClean.isNotEmpty) {
      var ancestor = targetParentClean;
      while (ancestor.isNotEmpty) {
        rollbackFolderAncestors.add(ancestor);
        ancestor = VideoManifest.getParentFolderPath(ancestor);
      }
    }
    final rollbackRecordIds = <String>{};
    Future<void> addCopiedRecord(VideoRecord record) async {
      rollbackRecordIds.add(record.id);
      await VideoManifest.addRecord(record);
    }

    await runFolderOperationWithRollback<VideoRecord>(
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
      loadRecords: VideoManifest.loadRecords,
      getFolders: VideoManifest.getAllFolders,
      moveRecordIfFolder: VideoManifest.moveRecordIfFolder,
      addFolder: VideoManifest.addFolder,
      removeFolder: VideoManifest.removeFolderFromCache,
      deleteRecords: VideoManifest.deleteRecords,
      operation: (moveOperationRecord) async {
        for (final r in records) {
          if (r.folder == sourceName) {
            await addCopiedRecord(
              VideoRecord(
                name: r.name,
                hash: r.hash,
                format: r.format,
                createdAt: DateTime.now(),
                size: r.size,
                folder: newPath,
                duration: r.duration,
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
                VideoRecord(
                  name: r.name,
                  hash: r.hash,
                  format: r.format,
                  createdAt: DateTime.now(),
                  size: r.size,
                  folder: newDescPath,
                  duration: r.duration,
                ),
              );
            }
          }
          // Empty subfolders (no records) must stay in the folder cache;
          // otherwise the old-path cleanup would drop their paths.
          await VideoManifest.addFolder(newDescPath);
        }

        await VideoManifest.addFolder(newPath);
        if (targetParentClean.isNotEmpty) {
          await VideoManifest.addFolder(targetParentClean);
          // 空文件夹移动/复制不经过 moveRecord/addRecord，
          // 祖先目录不会被自动跟踪，需逐级补齐
          var ancestor = VideoManifest.getParentFolderPath(targetParentClean);
          while (ancestor.isNotEmpty) {
            await VideoManifest.addFolder(ancestor);
            ancestor = VideoManifest.getParentFolderPath(ancestor);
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

class VideoViewModeNotifier extends StateNotifier<bool> {
  VideoViewModeNotifier() : super(false);

  static const String _storageKey = 'video_view_mode';

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = prefs.getBool(_storageKey) ?? false;
    } catch (e) {
      debugPrint('VideoViewModeNotifier.load error: $e');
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
      debugPrint('VideoViewModeNotifier._persist error: $e');
    }
  }
}
