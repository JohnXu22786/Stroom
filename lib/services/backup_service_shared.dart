import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'storage_service.dart';
import '../utils/web_file_store.dart';
import 'app_log_service.dart';
import 'startup_preferences.dart';
import 'data_migration_isolate_stub.dart'
    if (dart.library.io) 'data_migration_isolate_io.dart'
    as data_migration_isolate;

void addStringToArchive(Archive archive, String name, String content) {
  final bytes = utf8.encode(content);
  archive.addFile(ArchiveFile(name, bytes.length, bytes));
}

Future<void> addTaskFileToArchive(
  Archive archive,
  String archiveName,
  String sourcePath, {
  bool required = false,
}) async {
  debugPrint(
      '[BackupServiceShared] addTaskFileToArchive: $archiveName <- $sourcePath');
  if (WebFileStore.isTestMode) {
    if (required) {
      throw FileSystemException('无法读取必需的备份文件', sourcePath);
    }
    addStringToArchive(archive, archiveName, '[]');
    return;
  }
  try {
    final file = File(sourcePath);
    if (await file.exists()) {
      final data = await file.readAsBytes();
      archive.addFile(ArchiveFile(archiveName, data.length, data));
    } else if (required) {
      throw FileSystemException('备份文件不存在', sourcePath);
    } else {
      addStringToArchive(archive, archiveName, '[]');
    }
  } catch (e) {
    debugPrint('添加任务文件 $archiveName 失败: $e');
    if (required) rethrow;
    addStringToArchive(archive, archiveName, '[]');
  }
}

Future<void> addFileToArchive(
  Archive archive,
  String archiveName,
  String subDir,
  String fileName, {
  bool required = false,
}) async {
  debugPrint('[BackupServiceShared] addFileToArchive: $archiveName');
  try {
    final data = await readBackupFile(subDir, fileName);
    if (data != null) {
      archive.addFile(ArchiveFile(archiveName, data.length, data));
    } else if (required) {
      throw FileSystemException('备份文件不存在', '$subDir/$fileName');
    }
  } catch (e) {
    debugPrint('添加文件 $archiveName 失败: $e');
    if (required) rethrow;
  }
}

Future<Uint8List?> readBackupFile(String subDir, String fileName) async {
  try {
    if (kIsWeb || WebFileStore.isTestMode) {
      final data = await WebFileStore.read('$subDir/$fileName', readOnly: true);
      if (data != null || subDir != 'attachments') return data;
      // Edited attachments were historically stored under temp_edited/ on
      // Web, while native platforms store the same bytes in attachments/.
      return await WebFileStore.read('temp_edited/$fileName', readOnly: true);
    } else {
      final appDir = await AppStorage.directory;
      final sourcePath = subDir == 'attachments'
          ? await resolveSafeAttachmentSourcePath(
              appDir,
              '$subDir/$fileName',
            )
          : p.join(appDir, subDir, fileName);
      if (sourcePath == null) return null;
      final file = File(sourcePath);
      if (await file.exists()) {
        return await file.readAsBytes();
      }
      return null;
    }
  } catch (e) {
    await AppLogService.error(
        'BackupServiceShared', 'readBackupFile($subDir/$fileName) 失败', e);
    debugPrint('读取备份文件 $subDir/$fileName 失败: $e');
    return null;
  }
}

Future<void> writeBackupFile(
    String subDir, String fileName, Uint8List data) async {
  try {
    if (kIsWeb || WebFileStore.isTestMode) {
      await WebFileStore.write('$subDir/$fileName', data);
    } else {
      final appDir = await AppStorage.directory;
      final file = File(p.join(appDir, subDir, fileName));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data);
    }
  } catch (e) {
    await AppLogService.error(
        'BackupServiceShared', 'writeBackupFile($subDir/$fileName) 失败', e);
    debugPrint('写入备份文件 $subDir/$fileName 失败: $e');
    rethrow;
  }
}

Future<Set<String>> collectAttachmentPaths() async {
  final paths = <String>{};
  try {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString('conversations');
    if (json == null) return paths;

    // 顶层也需防御：conversations 整体不是数组时，`as List` 强转抛
    // TypeError 会让整个备份静默丢失所有附件路径。
    final decoded = jsonDecode(json);
    if (decoded is! List) {
      debugPrint('conversations 不是合法数组，跳过附件路径收集');
      return paths;
    }
    final conversations = decoded;
    for (final conv in conversations) {
      // 逐层防御：损坏数据（非 Map 会话/消息、非 List 字段、非 Map
      // 附件）只跳过对应条目，绝不中断整个扫描 —— 否则一条坏数据
      // 会让备份丢失所有附件路径（旧代码 TypeError 被外层 catch
      // 吞掉，静默丢失）。
      if (conv is! Map<String, dynamic>) continue;
      final rawMessages = conv['messages'];
      if (rawMessages is List) {
        for (final msg in rawMessages) {
          if (msg is! Map<String, dynamic>) continue;
          _collectAttachments(msg['attachments'], paths, forExport: true);
        }
      }
      // Draft attachments are persisted with the conversation too; retaining
      // the draft without its files would leave broken references after import.
      _collectAttachments(conv['draftAttachments'], paths, forExport: true);
    }
  } catch (e) {
    // 仅当整体 JSON 无法解析时才放弃（逐条目损坏已在上面跳过）。
    debugPrint('收集附件路径失败: $e');
  }
  debugPrint(
      '[BackupServiceShared] collectAttachmentPaths: ${paths.length} paths found');
  return paths;
}

/// Collects conversation attachment references for startup orphan cleanup.
/// A null result means the stored references could not be read or parsed, so
/// cleanup must abort rather than risk deleting a live attachment.
Future<Set<String>?> collectAttachmentPathsForSafety() async {
  try {
    final json = await StartupPreferences.getString('conversations');
    if (json == null) return <String>{};
    if (kIsWeb || _isBackupServiceFlutterTest) {
      return _collectAttachmentPathsFromJson(json);
    }
    return await data_migration_isolate.runInIsolate(
      () => _collectAttachmentPathsFromJson(json),
    );
  } catch (error) {
    debugPrint('启动时收集附件路径失败，中止孤儿清理: $error');
    return null;
  }
}

bool get _isBackupServiceFlutterTest {
  try {
    return Platform.environment['FLUTTER_TEST'] == 'true';
  } catch (_) {
    return false;
  }
}

Set<String> _collectAttachmentPathsFromJson(String json) {
  final decoded = jsonDecode(json);
  if (decoded is! List) {
    throw const FormatException('conversations must contain a JSON list.');
  }
  final paths = <String>{};
  for (final conv in decoded) {
    if (conv is! Map<String, dynamic>) continue;
    final rawMessages = conv['messages'];
    if (rawMessages is List) {
      for (final msg in rawMessages) {
        if (msg is! Map<String, dynamic>) continue;
        _collectAttachments(msg['attachments'], paths);
      }
    }
    _collectAttachments(conv['draftAttachments'], paths);
  }
  return paths;
}

void _collectAttachments(Object? rawAttachments, Set<String> paths,
    {bool forExport = false}) {
  if (rawAttachments is! List) return;
  for (final att in rawAttachments) {
    if (att is! Map<String, dynamic>) continue;
    final storagePath = _canonicalAttachmentPath(att['storagePath']);
    if (storagePath != null && (!forExport || att['missingOriginal'] != true)) {
      paths.add(storagePath);
    }
    final thumbnailPath = _canonicalAttachmentPath(att['thumbnailPath']);
    if (thumbnailPath != null) paths.add(thumbnailPath);
  }
}

String? _canonicalAttachmentPath(Object? value) {
  if (value is! String || value.isEmpty) return null;
  if (value.contains('\u0000')) return null;

  // Stored attachment references are app-relative keys, never arbitrary file
  // paths. Normalize both separator styles before resolving so legacy or
  // tampered references cannot escape the attachments directory when joined
  // to the app directory during export.
  final normalized = p.posix.normalize(value.replaceAll('\\', '/'));
  if (normalized.split('/').any((part) {
    return RegExp(r'^[a-zA-Z]:').hasMatch(part) ||
        RegExp(r'^\.+[ .]*$').hasMatch(part);
  })) {
    return null;
  }
  if (normalized.startsWith('temp_edited/')) {
    final fileName = p.posix.basename(normalized);
    return fileName.isEmpty || fileName == '.' || fileName == '..'
        ? null
        : 'attachments/$fileName';
  }
  if (!normalized.startsWith('attachments/')) return null;

  // Requiring the normalized key to retain its attachment-root prefix also
  // rejects paths such as `attachments/../../private-file`.
  if (normalized.length == 'attachments/'.length || normalized.endsWith('/')) {
    return null;
  }
  return normalized;
}

/// Returns a native attachment source only when resolving symlinks keeps it
/// inside the app's attachment directory. Missing files are returned unchanged
/// so the caller can preserve its existing missing-file behavior.
Future<String?> resolveSafeAttachmentSourcePath(
  String appDir,
  String storagePath,
) async {
  if (_canonicalAttachmentPath(storagePath) != storagePath) return null;

  final sourcePath = p.join(appDir, storagePath);
  final sourceFile = File(sourcePath);

  try {
    final attachmentRoot = await resolveSafeAttachmentDirectoryPath(appDir);
    if (attachmentRoot == null) return null;
    if (!await sourceFile.exists()) return sourcePath;
    final resolvedSource = await sourceFile.resolveSymbolicLinks();
    return p.isWithin(attachmentRoot, resolvedSource) ? resolvedSource : null;
  } on FileSystemException {
    return null;
  }
}

/// Returns the app's canonical attachment directory only when it resolves
/// inside the app data directory.
Future<String?> resolveSafeAttachmentDirectoryPath(String appDir) async {
  try {
    final attachmentPath = p.join(appDir, 'attachments');
    if (await FileSystemEntity.type(attachmentPath, followLinks: false) ==
        FileSystemEntityType.link) {
      return null;
    }
    final appRoot = await Directory(appDir).resolveSymbolicLinks();
    final attachmentRoot =
        await Directory(attachmentPath).resolveSymbolicLinks();
    return p.isWithin(appRoot, attachmentRoot) ? attachmentRoot : null;
  } on FileSystemException {
    return null;
  }
}
