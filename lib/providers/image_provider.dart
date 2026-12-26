import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/image_manifest.dart';

// ============================================================================
// 图片记录列表
// ============================================================================

final imageRecordsProvider =
    StateNotifierProvider<ImageRecordsNotifier, List<ImageRecord>>(
      (ref) => ImageRecordsNotifier(),
    );

// ============================================================================
// 文件夹列表
// ============================================================================

final imageFolderListProvider =
    StateNotifierProvider<ImageFolderListNotifier, Set<String>>(
      (ref) => ImageFolderListNotifier(),
    );

// ============================================================================
// 视图模式（false = 列表，true = 缩略图/网格）
// ============================================================================

final imageViewModeProvider =
    StateNotifierProvider<ImageViewModeNotifier, bool>((ref) {
      final notifier = ImageViewModeNotifier();
      notifier.load();
      return notifier;
    });

// ============================================================================
// 文件夹列表 Notifier
// ============================================================================

class ImageFolderListNotifier extends StateNotifier<Set<String>> {
  ImageFolderListNotifier() : super({});

  Future<void> loadFolders() async {
    final folders = await ImageManifest.getAllFolders();
    state = folders;
  }

  Future<void> addFolder(String name) async {
    await ImageManifest.addFolder(name);
    await loadFolders();
  }

  Future<void> removeFolder(String name) async {
    await ImageManifest.removeFolder(name);
    await loadFolders();
  }
}

// ============================================================================
// 图片记录 Notifier
// ============================================================================

class ImageRecordsNotifier extends StateNotifier<List<ImageRecord>> {
  ImageRecordsNotifier() : super([]);

  Future<void> loadRecords() async {
    final records = await ImageManifest.loadRecords();
    if (!mounted) return;
    records.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    state = List<ImageRecord>.from(records);
  }

  Future<void> deleteRecord(String id) async {
    await ImageManifest.deleteRecord(id);
    await loadRecords();
  }

  Future<void> deleteRecords(List<String> ids) async {
    await ImageManifest.deleteRecords(ids);
    await loadRecords();
  }

  Future<void> renameRecord(String id, String newName) async {
    await ImageManifest.renameRecord(id, newName);
    await loadRecords();
  }

  Future<void> moveRecord(String id, String targetFolder) async {
    await ImageManifest.moveRecord(id, targetFolder);
    await loadRecords();
  }

  // ====================================================================
  // 文件夹管理
  // ====================================================================

  /// 获取所有有效文件夹（含空文件夹 + 记录中存在的文件夹）
  Future<Set<String>> getFolders() async {
    return ImageManifest.getAllFolders();
  }

  /// 创建文件夹
  Future<void> createFolder(String folderName) async {
    await ImageManifest.addFolder(folderName);
  }

  /// 删除文件夹（同时删除内部所有记录）
  Future<void> deleteFolder(String folderName) async {
    await ImageManifest.removeFolder(folderName);
    await loadRecords();
  }

  /// 重命名文件夹（只更新末级名称，保留层级结构）
  Future<void> renameFolder(String oldName, String newName) async {
    await ImageManifest.library.renameFolder(oldName, newName);
    return loadRecords();
  }

  /// 移动文件夹（保持层级结构，整体搬入目标文件夹）
  Future<void> moveFolder(String sourceName, String targetParent) async {
    await ImageManifest.library.moveFolder(sourceName, targetParent);
    return loadRecords();
  }

  /// 复制文件夹（保持层级结构，整体复制到目标文件夹）
  Future<void> copyFolder(String sourceName, String targetParent) async {
    await ImageManifest.library.moveFolder(
      sourceName,
      targetParent,
      copy: true,
    );
    return loadRecords();
  }
}

// ============================================================================
// 视图模式 Notifier（持久化到 SharedPreferences）
// ============================================================================

class ImageViewModeNotifier extends StateNotifier<bool> {
  ImageViewModeNotifier() : super(false);

  static const String _storageKey = 'image_view_mode';

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state = prefs.getBool(_storageKey) ?? false;
    } catch (e) {
      debugPrint('ImageViewModeNotifier.load error: $e');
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
      debugPrint('ImageViewModeNotifier._persist error: $e');
    }
  }
}
