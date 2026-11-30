import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../providers/text_provider.dart';
import '../utils/system_pick_utils.dart';
import '../utils/file_picker_utils.dart';
import '../utils/text_manifest.dart';
import '../utils/manifest_bridge.dart';
import '../utils/folder_path_utils.dart';
import '../utils/sort_config.dart';
import '../widgets/file_manager_view.dart';
import '../widgets/file_manager_utils.dart';
import 'files_page_shared.dart';
import 'mermaid_chart_page.dart';
import 'text_preview_edit_page.dart';
import 'text_storage_shared.dart';

import '../widgets/constrained_text.dart';

/// 文本储存区页面 - 管理文本文件，支持导入、创建、预览和导出
class TextStoragePage extends ConsumerStatefulWidget {
  final int tabIndex;
  final bool isActiveTab;

  const TextStoragePage({
    super.key,
    this.tabIndex = 0,
    this.isActiveTab = true,
  });

  @override
  ConsumerState<TextStoragePage> createState() => _TextStoragePageState();
}

class _TextStoragePageState extends ConsumerState<TextStoragePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(textRecordsProvider.notifier).loadRecords();
      ref.read(textFolderListProvider.notifier).loadFolders();
    });
    // 重新进入文件页（切换底部导航）时 filesRefreshSignalProvider 递增：
    // 只重载数据，不重建页面，保留已打开的文件夹层级。
    ref.listenManual(filesRefreshSignalProvider, (prev, next) {
      ref.read(textRecordsProvider.notifier).loadRecords();
      ref.read(textFolderListProvider.notifier).loadFolders();
    });
  }

  String _currentFolder = '';
  bool _isImporting = false;

  /// 支持的文本格式
  static const _supportedFormats = {
    'txt',
    'md',
    'mmd',
    'html',
    'json',
    'xml',
    'csv',
    'yaml',
    'yml',
    'toml',
    'ini',
    'cfg',
    'log',
    'env',
  };

  // ====================================================================
  // Import text files
  // ====================================================================

  Future<void> _importTextFile() async {
    final l10n = AppLocalizations.of(context)!;
    if (_isImporting) return;
    _isImporting = true;
    // 记录加载对话框是否弹出：异常发生在弹窗之前（如文件选择器/系统
    // 相册抛错）或成功弹出之后（如 loadRecords 抛错）时，catch 中的
    // pop 会误弹下层路由（应用根路由），因此必须带条件执行
    var dialogShown = false;
    var importedCount = 0;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: _supportedFormats.toList(),
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (files.isEmpty) {
        _isImporting = false;
        return;
      }

      if (!mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        // PopScope(canPop: false)：barrierDismissible 只能拦截点击遮罩，
        // 系统返回键仍会关掉对话框 —— 若不拦截，加载完成后
        // Navigator.pop() 可能误弹下层路由（应用根路由）
        builder: (_) => const PopScope(
          canPop: false,
          child: Center(
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            ),
          ),
        ),
      );
      dialogShown = true;

      final records = ref.read(textRecordsProvider);
      final usedInBatch = <String>{};
      for (final file in files) {
        final bytes = await file.readAsBytes();
        final content = utf8.decode(bytes);
        final hash = computeTextHash(bytes);
        final rawName = sanitizeFileName(file.name);
        final ext = p.extension(rawName).replaceAll('.', '').toLowerCase();
        final format = ext.isNotEmpty ? ext : 'txt';
        if (!_supportedFormats.contains(format)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(l10n.textStorageSkipUnsupportedFormat(format)),
              ),
            );
          }
          continue;
        }
        final displayName = uniqueTextRecordName(
          p.basenameWithoutExtension(rawName),
          format,
          _currentFolder,
          records,
          usedInBatch,
        );
        usedInBatch.add('$displayName\u0000$format');

        await TextManifest.saveTextRecord(
          TextRecord(
            name: displayName,
            hash: hash,
            format: format,
            createdAt: DateTime.now(),
            size: bytes.length,
            folder: _currentFolder,
            textLength: content.length,
          ),
          content,
        );
        importedCount++;
      }

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogShown = false;
      }

      await ref.read(textRecordsProvider.notifier).loadRecords();
      await ref.read(textFolderListProvider.notifier).loadFolders();
      // 没有任何文件被导入（如全部跳过）时不显示成功提示
      if (mounted && importedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageImportSuccess(importedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted && dialogShown) {
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
      }
      // 保存是逐文件完成的；如果后续文件读取或保存失败，刷新已经成功
      // 写入的记录，避免它们直到用户手动刷新才出现在列表中。
      if (importedCount > 0) {
        try {
          await ref.read(textRecordsProvider.notifier).loadRecords();
          await ref.read(textFolderListProvider.notifier).loadFolders();
        } catch (_) {
          // Keep showing the original import error even if refreshing fails.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageImportFailed(e.toString())),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      _isImporting = false;
    }
  }

  // ====================================================================
  // Create new text
  // ====================================================================

  Future<void> _createNewText() async {
    final l10n = AppLocalizations.of(context)!;
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => TextCreatePage(initialFolder: _currentFolder),
      ),
    );

    if (result != null && mounted) {
      await ref.read(textRecordsProvider.notifier).loadRecords();
      await ref.read(textFolderListProvider.notifier).loadFolders();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.textStorageSaved),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  // ====================================================================
  // Preview text content
  // ====================================================================

  Future<void> _previewText(TextRecord file) async {
    final content = await TextManifest.readText(file.storagePath);
    if (!mounted) return;
    if (content == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.textStorageLoadFailed),
        ),
      );
      return;
    }

    // .mmd 文件直接打开图表制作页面（三态编辑模式），无需经过普通文本预览
    if (file.format == 'mmd') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              MermaidChartPage(initialCode: content, existingRecord: file),
        ),
      );
    } else {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              TextPreviewEditPage(file: file, initialContent: content),
        ),
      );
    }

    if (mounted) {
      await ref.read(textRecordsProvider.notifier).loadRecords();
      if (!mounted) return;
      await ref.read(textFolderListProvider.notifier).loadFolders();
    }
  }

  // ====================================================================
  // Export
  // ====================================================================

  Future<void> _exportFile(String id) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final records = ref.read(textRecordsProvider);
      final file = records.firstWhere((r) => r.id == id);

      final content = await TextManifest.readText(file.storagePath);
      if (content == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.textStorageReadFailed)));
        }
        return;
      }

      final exportName = '${file.name}.${file.format}';
      final data = Uint8List.fromList(utf8.encode(content));
      final outputUri = await saveFileWithType(
        dialogTitle: l10n.textStorageExportTitle,
        fileName: exportName,
        extensions: [file.format],
        bytes: data,
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (outputUri != null && mounted) {
        final outputPath = filePickerLocationLabel(outputUri);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageExportedTo(outputPath)),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageExportFailed(e.toString())),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 批量导出文件。返回用户最终使用的导出目录
  /// （用户取消目录选择或导出失败时返回 null；归档导出返回 ''）。
  Future<String?> _exportFiles(List<String> ids, String targetDirectory) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final useArchive = kIsWeb || SystemPickDirectories.isNativeMobile;
      String? outputDir;
      if (useArchive) {
        outputDir = '';
      } else {
        outputDir = targetDirectory.isNotEmpty ? targetDirectory : null;
        if (outputDir == null) {
          outputDir = await FilePicker.getDirectoryPath(
            dialogTitle: l10n.textStorageChooseExportDirectory,
            initialDirectory: SystemPickDirectories.documents(),
          );
          if (outputDir == null) return null;
        }
      }

      if (!mounted) return null;

      final records = ref.read(textRecordsProvider);
      var exportedCount = 0;
      final archiveFiles = <String, Uint8List>{};
      final exportPaths = <String>{};
      final selectedFiles = ids
          .map((id) => records.firstWhere((record) => record.id == id))
          .toList();
      final selectedPaths = selectedFiles
          .map(
            (file) => p.posix.join(file.folder, '${file.name}.${file.format}'),
          )
          .toList();
      validateUserVisibleExportPaths(files: selectedPaths);
      final resolvedOutputPaths = useArchive
          ? const <String>[]
          : await resolveNonClobberingExportPaths(
              files: selectedPaths,
              directory: outputDir,
              pathExists: (path) async =>
                  await FileSystemEntity.type(path, followLinks: false) !=
                  FileSystemEntityType.notFound,
            );

      for (var index = 0; index < selectedFiles.length; index++) {
        final file = selectedFiles[index];
        final content = await TextManifest.readText(file.storagePath);
        if (content == null) continue;

        final exportName = '${file.name}.${file.format}';
        final relativePath = p.posix.join(file.folder, exportName);
        if (!exportPaths.add(relativePath)) {
          throw StateError('导出路径重复: $relativePath');
        }

        if (useArchive) {
          final data = Uint8List.fromList(utf8.encode(content));
          archiveFiles[relativePath] = data;
        } else {
          final outputPath = resolvedOutputPaths[index];
          final fileDir = p.dirname(outputPath);
          await Directory(fileDir).create(recursive: true);
          await writeUserVisibleExportFile(
            outputPath,
            Uint8List.fromList(utf8.encode(content)),
          );
        }
        exportedCount++;
      }

      if (useArchive && exportedCount > 0) {
        final saved = await saveFileWithType(
          dialogTitle: l10n.textStorageExportTitle,
          fileName: '文本导出.zip',
          extensions: const ['zip'],
          bytes: encodeUserVisibleExportArchive(files: archiveFiles),
          initialDirectory: SystemPickDirectories.documents(),
          mimeType: 'application/zip',
        );
        if (saved == null) return null;
      }

      // Web 端全部保存被取消时返回 null（与原生端取消目录选择一致，
      // 保持选择模式不退出），且不显示「已导出 0 个文件」提示
      if (useArchive && exportedCount == 0) return null;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageExportedFiles(exportedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return useArchive ? '' : outputDir;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageExportFailed(e.toString())),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return null;
    }
  }

  /// 批量导出文件夹（保留完整文件夹层级，含子文件夹内容）。
  /// 返回用户最终使用的导出目录（用户取消或失败时返回 null；归档导出返回 ''）。
  Future<String?> _exportFolders(
    List<String> names,
    String targetDirectory,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      if (kIsWeb || SystemPickDirectories.isNativeMobile) {
        if (kIsWeb) {
          if (!mounted) return null;
          final action = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: ConstrainedText(
                l10n.textStorageFolderExportTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              content: Text(l10n.textStorageWebFolderExportInfo),
              actions: [
                TextButton(
                  key: const Key('fm_web_export_cancel_btn'),
                  onPressed: () => Navigator.pop(ctx),
                  child: ConstrainedText(
                    l10n.textStorageCancel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ElevatedButton(
                  key: const Key('fm_web_export_individual_btn'),
                  onPressed: () => Navigator.pop(ctx, 'exportFiles'),
                  child: ConstrainedText(
                    l10n.textStorageDownloadZip,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );

          if (action != 'exportFiles' || !mounted) return null;
        }

        final records = ref.read(textRecordsProvider);
        var exportedCount = 0;
        final archiveFiles = <String, Uint8List>{};
        final exportPaths = <String>{};
        for (final folderName in names) {
          final folderFiles = records
              .where(
                (r) =>
                    r.folder == folderName ||
                    r.folder.startsWith('$folderName/'),
              )
              .toList();
          for (final file in folderFiles) {
            final content = await TextManifest.readText(file.storagePath);
            if (content == null) continue;
            final exportName = '${file.name}.${file.format}';
            final data = Uint8List.fromList(utf8.encode(content));
            // 用户取消保存时不计数
            final relativePath = p.posix.join(file.folder, exportName);
            if (!exportPaths.add(relativePath)) {
              throw StateError('导出路径重复: $relativePath');
            }
            archiveFiles[relativePath] = data;
            exportedCount++;
          }
        }
        exportedCount = archiveFiles.length;
        final saved = await saveFileWithType(
          dialogTitle: l10n.textStorageExportFolderTitle,
          fileName: '文本文件夹导出.zip',
          extensions: const ['zip'],
          bytes: encodeUserVisibleExportArchive(
            files: archiveFiles,
            folders: {
              ...names,
              ...ref.read(textFolderListProvider).where(
                    (folder) => names.any(
                      (name) => folder == name || folder.startsWith('$name/'),
                    ),
                  ),
            },
          ),
          initialDirectory: SystemPickDirectories.documents(),
          mimeType: 'application/zip',
        );
        if (saved == null) return null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.textStorageExportedFiles(exportedCount)),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return '';
      }

      String? outputDir = targetDirectory.isNotEmpty ? targetDirectory : null;
      if (outputDir == null) {
        outputDir = await FilePicker.getDirectoryPath(
          dialogTitle: l10n.textStorageChooseExportDirectory,
          initialDirectory: SystemPickDirectories.documents(),
        );
        if (outputDir == null) return null;
      }

      if (!mounted) return null;

      final records = ref.read(textRecordsProvider);
      var exportedCount = 0;

      final selectedFolders = <String>{
        ...names,
        ...ref.read(textFolderListProvider).where(
              (folder) => names.any(
                (name) => folder == name || folder.startsWith('$name/'),
              ),
            ),
      };
      final folderFiles = records
          .where(
            (record) => names.any(
              (name) =>
                  record.folder == name || record.folder.startsWith('$name/'),
            ),
          )
          .toList();
      final outputPaths = await resolveNonClobberingExportPaths(
        files: folderFiles.map(
          (file) => p.posix.join(file.folder, '${file.name}.${file.format}'),
        ),
        directory: outputDir,
        folders: selectedFolders,
        pathExists: (path) async =>
            await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.notFound,
      );
      validateUserVisibleExportPaths(
        files: folderFiles.map(
          (file) => p.posix.join(file.folder, '${file.name}.${file.format}'),
        ),
        folders: selectedFolders,
      );
      for (final folderName in selectedFolders) {
        await createUserVisibleExportDirectory(outputDir, folderName);
      }

      for (var i = 0; i < folderFiles.length; i++) {
        final file = folderFiles[i];
        final content = await TextManifest.readText(file.storagePath);
        if (content == null) continue;
        final outputPath = outputPaths[i];
        final fileDir = p.dirname(outputPath);
        await createUserVisibleExportDirectory(
          outputDir,
          p.relative(fileDir, from: outputDir),
        );
        await writeUserVisibleExportFile(
          outputPath,
          Uint8List.fromList(utf8.encode(content)),
        );
        exportedCount++;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageExportedFiles(exportedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return outputDir;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.textStorageExportFailed(e.toString())),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return null;
    }
  }

  Future<String?> _exportFolder(String folderName) async {
    return _exportFolders([folderName], '');
  }

  // ====================================================================
  // Copy file helper
  // ====================================================================

  Future<void> _copyFile(String id, String selectedFolder) async {
    final records = ref.read(textRecordsProvider);
    final source = records.firstWhere((r) => r.id == id);
    final copyName = uniqueTextRecordName(
      '${source.name}_副本',
      source.format,
      selectedFolder,
      records,
      {},
    );
    await TextManifest.addRecord(
      TextRecord(
        name: copyName,
        hash: source.hash,
        format: source.format,
        createdAt: DateTime.now(),
        size: source.size,
        folder: selectedFolder,
        textLength: source.textLength,
      ),
    );
    await ref.read(textRecordsProvider.notifier).loadRecords();
    await ref.read(textFolderListProvider.notifier).loadFolders();
  }

  // ====================================================================
  // Build
  // ====================================================================

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(textRecordsProvider);
    final folders = ref.watch(textFolderListProvider);
    final sortConfig = ref.watch(textSortConfigProvider);
    final viewMode = ref.watch(textViewModeProvider);

    // Sort records
    final sortedRecords = List<TextRecord>.from(records);
    sortedRecords.sort((a, b) {
      final cmp = compareFileRecords(a, b, sortConfig.field);
      return sortConfig.order == SortOrder.descending ? -cmp : cmp;
    });

    // Top action bar
    final topActionBar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ElevatedButton.icon(
                onPressed: _createNewText,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.add_circle_outline, size: 20),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.textStorageCreateNew,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ElevatedButton.icon(
                onPressed: _importTextFile,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.file_download_outlined, size: 20),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.textStorageImport,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    // File icon builder
    Widget fileIconBuilder(TextRecord file) {
      const textStyle = TextStyle(fontWeight: FontWeight.bold, fontSize: 12);
      final painter = TextPainter(
        text: TextSpan(text: file.format.toUpperCase(), style: textStyle),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: 44);
      return Container(
        key: Key('text-storage-format-badge-${file.id}'),
        width: 44,
        constraints: BoxConstraints(minHeight: math.max(44, painter.height)),
        margin: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: ConstrainedText(
            file.format.toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      );
    }

    // FileManagerConfig
    final config = FileManagerConfig<TextRecord>(
      title: AppLocalizations.of(context)!.textStorageTitle,
      allowFileIconExpansion: true,
      topActionBar: topActionBar,
      showThumbnailToggle: false,
      fileIconBuilder: fileIconBuilder,
      onFileTap: _previewText,
      initialGridView: viewMode,
      onGridViewChanged: (v) =>
          ref.read(textViewModeProvider.notifier).setViewMode(v),
      onCurrentFolderChanged: (f) {
        _currentFolder = f;
        ref.read(filesPageCurrentFolderProvider.notifier).state = f;
      },
      // 文本类型文件重命名时显示格式下拉框（与创建页一致）
      renameFormatOptions: kTextFileFormats,
      extraPopupMenuItems: (file) => [
        // 默认菜单已包含「打开」，这里只补充页面特有的导出项
        PopupMenuItem(
          value: 'export',
          child: ListTile(
            leading: Icon(Icons.file_download, size: 20),
            title: Text(AppLocalizations.of(context)!.textStorageExportToLocal),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );

    final navigateToParentSignal = ref.watch(
      filesPageNavigateToParentSignalProvider,
    );
    final tabResetSignal = ref.watch(
      fileTabFolderResetSignalProvider(widget.tabIndex),
    );

    return FileManagerView<TextRecord>(
      tabResetSignal: tabResetSignal,
      navigateToParentSignal: navigateToParentSignal,
      isActiveTab: widget.isActiveTab,
      sortedRecords: sortedRecords,
      folders: folders,
      sortConfig: sortConfig,
      config: config,
      invalidateRenameCache: TextManifest.invalidateCache,
      onRefresh: () async {
        await ref.read(textRecordsProvider.notifier).loadRecords();
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onRenameFile: (id, newName) async {
        await ref.read(textRecordsProvider.notifier).renameRecord(id, newName);
      },
      // 文本类型文件通过下拉框切换格式时同步修改后缀
      onRenameFileWithFormat: (id, newName, format) async {
        await ref
            .read(textRecordsProvider.notifier)
            .renameRecord(id, newName, format: format);
      },
      onMoveFile: (id, targetFolder) async {
        await ref
            .read(textRecordsProvider.notifier)
            .moveRecord(id, targetFolder);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onCopyFile: _copyFile,
      onDeleteFile: (id) async {
        await ref.read(textRecordsProvider.notifier).deleteRecord(id);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onDeleteFiles: (ids) async {
        await ref.read(textRecordsProvider.notifier).deleteRecords(ids);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onDeleteFolders: (names) async {
        for (final name in names) {
          await ref.read(textRecordsProvider.notifier).deleteFolder(name);
        }
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onMoveFiles: (ids, targetFolder) async {
        for (final id in ids) {
          await ref
              .read(textRecordsProvider.notifier)
              .moveRecord(id, targetFolder);
        }
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onMoveFolders: (names, targetFolder) async {
        for (final name in names) {
          await ref
              .read(textRecordsProvider.notifier)
              .moveFolder(name, targetFolder);
        }
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onExportFile: _exportFile,
      onExportFiles: _exportFiles,
      onExportFolders: _exportFolders,
      onExportFolder: (name) async {
        return _exportFolder(name);
      },
      onRenameFolder: (oldName, newName) async {
        await ref
            .read(textRecordsProvider.notifier)
            .renameFolder(oldName, newName);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onMoveFolder: (sourceName, targetParent) async {
        await ref
            .read(textRecordsProvider.notifier)
            .moveFolder(sourceName, targetParent);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onCopyFolder: (sourceName, targetParent) async {
        await ref
            .read(textRecordsProvider.notifier)
            .copyFolder(sourceName, targetParent);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onDeleteFolder: (name) async {
        await ref.read(textRecordsProvider.notifier).deleteFolder(name);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onCreateFolder: (name) async {
        await ref.read(textRecordsProvider.notifier).createFolder(name);
        await ref.read(textFolderListProvider.notifier).loadFolders();
      },
      onToggleSort: (field) {
        ref.read(textSortConfigProvider.notifier).toggle(field);
      },
      manifestBridge: ManifestBridge(
        getFolderBaseName: TextManifest.getFolderBaseName,
        getParentFolderPath: TextManifest.getParentFolderPath,
        getChildFolderPaths: (parent, allPaths) =>
            TextManifest.getChildFolderPaths(parent, allPaths.toList()),
        validateFolderName: TextManifest.validateFolderName,
        getAllDescendantFolderPaths:
            FolderPathUtils.getAllDescendantFolderPaths,
      ),
    );
  }
}
