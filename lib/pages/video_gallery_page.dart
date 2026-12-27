import '../utils/video_preview.dart';

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:path/path.dart' as p;

import '../services/directory_mode.dart';
import '../utils/file_record.dart';
import '../providers/video_provider.dart';
import 'video_gallery_shared.dart';
import '../utils/video_manifest.dart';
import '../utils/video_player_cleanup.dart';
import '../utils/file_picker_utils.dart';
import '../utils/folder_path_utils.dart';
import '../utils/sort_config.dart';
import '../utils/manifest_bridge.dart';
import '../utils/system_pick_utils.dart';
import '../utils/partial_import_refresh.dart';
import '../widgets/file_manager_view.dart';
import '../widgets/file_manager_utils.dart';
import 'files_page_shared.dart';

import '../widgets/constrained_text.dart';

class VideoGalleryPage extends ConsumerStatefulWidget {
  final int tabIndex;
  final bool isActiveTab;
  final Future<XFile?> Function()? testCameraPicker;

  const VideoGalleryPage({
    super.key,
    this.tabIndex = 0,
    this.isActiveTab = true,
    this.testCameraPicker,
  });

  @override
  ConsumerState<VideoGalleryPage> createState() => _VideoGalleryPageState();
}

class _VideoGalleryPageState extends ConsumerState<VideoGalleryPage> {
  /// Probe video duration using VideoPlayerController (backed by fvp).
  /// This is separate from thumbnail generation.
  Future<int> _probeVideoDuration(String videoPath) async {
    final controller = VideoPlayerController.file(
      File(videoPath),
      videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
    );
    try {
      await controller.initialize();
      final duration = controller.value.duration.inMilliseconds;
      await controller.dispose();
      return duration;
    } catch (_) {
      await disposeVideoPlayerAfterInitializationFailure(controller);
      return 0;
    }
  }

  late final LibraryRefreshController _refresh;

  @override
  void initState() {
    super.initState();
    _refresh = listenForLibraryRefresh(
      context,
      ref,
      () async {
        VideoPreview.clear();
        await Future.wait([
          ref.read(videoRecordsProvider.notifier).loadRecords(),
          ref.read(videoFolderListProvider.notifier).loadFolders(),
        ]);
      },
      roots: const {'videos'},
      isActiveTab: widget.isActiveTab,
    );
  }

  @override
  void didUpdateWidget(covariant VideoGalleryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActiveTab != widget.isActiveTab) {
      _refresh.setTabActive(widget.isActiveTab);
    }
  }

  @override
  void dispose() {
    _refresh.dispose();
    super.dispose();
  }

  /// Tracks the currently-active folder (synced from FileManagerView).
  String _currentFolder = '';

  /// Guards against re-entrant imports.
  bool _isImporting = false;

  // ====================================================================
  // Record / Import
  // ====================================================================

  Future<void> _recordVideo() async {
    // 直接保存到当前正在浏览的文件夹（_currentFolder），不再弹文件夹选择
    // 记录加载对话框是否弹出：异常发生在弹窗之前（如系统相机抛错）
    // 或成功弹出之后（如 loadRecords 抛错）时，catch 中的 pop 会误弹
    // 下层路由（应用根路由），因此必须带条件执行
    var dialogShown = false;
    var videoSaved = false;

    try {
      final pickedFile =
          await (widget.testCameraPicker?.call() ??
              ImagePicker().pickVideo(source: ImageSource.camera));
      if (pickedFile == null) return;
      if (!(mounted)) return;

      // Loading indicator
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

      final bytes = await pickedFile.readAsBytes();
      if (bytes.isNotEmpty) {
        final rawName = sanitizeFileName(pickedFile.name);
        final ext = p.extension(rawName).replaceAll('.', '').toLowerCase();
        final format = ext.isNotEmpty ? ext : 'mp4';

        final displayName = p.basenameWithoutExtension(rawName);

        final destinationFolder = _currentFolder;

        await VideoManifest.library.save(
          destinationFolder,
          displayName,
          format,
          bytes,
        );

        videoSaved = true;
      }

      // Close loading indicator
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogShown = false;
      }

      await _refresh.refresh();
      // 只有真正保存了记录才提示成功（空字节时没有保存任何内容）
      if (mounted && videoSaved) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.galleryVideoSaved),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted && dialogShown) {
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .galleryVideoRecordFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _importFromGallery() async {
    if (_isImporting) return;
    _isImporting = true;
    var count = 0;
    // 记录加载对话框是否弹出：异常发生在弹窗之前（如文件选择器/系统
    // 相册抛错）或成功弹出之后（如 loadRecords 抛错）时，catch 中的
    // pop 会误弹下层路由（应用根路由），因此必须带条件执行
    var dialogShown = false;
    try {
      // 移动端打开应用内相册选择器，
      // 桌面端打开文件选择器并定位到系统"视频"目录
      final pickedFiles = await pickGalleryMedia(
        GalleryMediaKind.video,
        context: context,
      );
      if (pickedFiles.isEmpty) {
        _isImporting = false;
        return;
      }

      if (!(mounted)) return;
      // Loading indicator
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

      count = await importBatchWithPartialRefresh(
        items: pickedFiles,
        importItem: (pickedFile) async {
          final bytes = await pickedFile.readAsBytes();
          if (bytes.isEmpty) return false;

          final rawName = sanitizeFileName(pickedFile.name);
          final ext = p.extension(rawName).replaceAll('.', '').toLowerCase();
          final format = ext.isNotEmpty ? ext : 'mp4';

          final displayName = p.basenameWithoutExtension(rawName);

          final destinationFolder = _currentFolder;

          await VideoManifest.library.save(
            destinationFolder,
            displayName,
            format,
            bytes,
          );

          return true;
        },
        refresh: () async {
          await ref.read(videoRecordsProvider.notifier).loadRecords();
          await ref.read(videoFolderListProvider.notifier).loadFolders();
        },
      );

      // Close loading indicator
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogShown = false;
      }

      await _refresh.refresh();
      // 没有任何视频被导入（如全部跳过）时不显示成功提示
      if (mounted && count > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.galleryImportVideosCount(count),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      _isImporting = false;
    } catch (e) {
      _isImporting = false;
      if (mounted) {
        await refreshAfterPartialImport(count, () async {
          await ref.read(videoRecordsProvider.notifier).loadRecords();
          await ref.read(videoFolderListProvider.notifier).loadFolders();
        });
      }
      if (mounted && dialogShown) {
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.galleryImportFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  // ====================================================================
  // Playback
  // ====================================================================

  Future<void> _playVideo(VideoRecord file) async {
    String? resolved;
    try {
      resolved = await VideoManifest.readFilePath(file.storagePath);
    } catch (_) {
      // A failed scan and a missing file both prevent playback.
    }
    final filePath = resolved;
    if (filePath == null || filePath.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.galleryVideoLoadFailed),
          ),
        );
      }
      return;
    }

    if (!(mounted)) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => VideoPlayerPage(
          filePath: filePath,
          displayName: file.visibleFileName,
          isCurrent: () async =>
              await DirectoryMode.version(filePath) == file.fileVersion,
        ),
      ),
    );
  }

  // ====================================================================
  // Export
  // ====================================================================

  Future<void> _exportFile(String id) async {
    final strings = AppLocalizations.of(context)!;
    try {
      final records = ref.read(videoRecordsProvider);
      final file = records.firstWhere((r) => r.id == id);

      final data = await VideoManifest.readFile(file.storagePath);
      if (data == null || data.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.galleryFileReadFailed)),
          );
        }
        return;
      }

      final exportName = file.visibleFileName;
      final outputUri = await saveFileWithType(
        dialogTitle: strings.galleryExportVideoTitle,
        fileName: exportName,
        extensions: [if (file.format.isNotEmpty) file.format],
        bytes: data,
        initialDirectory: SystemPickDirectories.videos(),
      );
      if (outputUri != null && mounted) {
        final outputPath = filePickerLocationLabel(outputUri);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.galleryExportedTo(outputPath)),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.galleryExportFailed(e.toString())),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 批量导出文件。返回用户最终使用的导出目录
  /// （用户取消目录选择或导出失败时返回 null；归档导出返回 ''）。
  Future<String?> _exportFiles(List<String> ids, String targetDirectory) async {
    final strings = AppLocalizations.of(context)!;
    try {
      final useArchive = kIsWeb || SystemPickDirectories.isNativeMobile;
      String? outputDir;
      if (useArchive) {
        outputDir = '';
      } else {
        outputDir = targetDirectory.isNotEmpty ? targetDirectory : null;
        if (outputDir == null) {
          outputDir = await FilePicker.getDirectoryPath(
            dialogTitle: strings.galleryChooseExportDirectory,
            initialDirectory: SystemPickDirectories.videos(),
          );
          if (outputDir == null) return null;
        }
      }

      if (!(mounted)) return null;

      final records = ref.read(videoRecordsProvider);
      var exportedCount = 0;
      final archiveFiles = <String, Uint8List>{};
      final exportPaths = <String>{};
      final selectedFiles = ids
          .map((id) => records.firstWhere((record) => record.id == id))
          .toList();
      final selectedPaths = selectedFiles
          .map((file) => p.posix.join(file.folder, file.visibleFileName))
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
        final data = await VideoManifest.readFile(file.storagePath);
        if (data == null) continue;

        final exportName = file.visibleFileName;
        final relativePath = p.posix.join(file.folder, exportName);
        if (!(exportPaths.add(relativePath))) {
          throw StateError('导出路径重复: $relativePath');
        }

        if (useArchive) {
          archiveFiles[relativePath] = data;
        } else {
          final outputPath = resolvedOutputPaths[index];
          final fileDir = p.dirname(outputPath);
          await Directory(fileDir).create(recursive: true);
          await writeUserVisibleExportFile(outputPath, data);
        }
        exportedCount++;
      }

      if (useArchive && exportedCount > 0) {
        final saved = await saveFileWithType(
          dialogTitle: strings.galleryExportVideoTitle,
          fileName: strings.galleryExportVideoArchiveFileName,
          extensions: const ['zip'],
          bytes: encodeUserVisibleExportArchive(files: archiveFiles),
          initialDirectory: SystemPickDirectories.videos(),
          mimeType: 'application/zip',
        );
        if (saved == null) return null;
      }

      // Web 端全部保存被取消时返回 null（与原生端取消目录选择一致，
      // 保持选择模式不退出）
      if (useArchive && exportedCount == 0) return null;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.galleryExportedFilesCount(exportedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return outputDir;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.galleryExportFailed(e.toString())),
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
    final strings = AppLocalizations.of(context)!;
    try {
      if (kIsWeb || SystemPickDirectories.isNativeMobile) {
        if (kIsWeb) {
          if (!(mounted)) return null;
          final action = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: ConstrainedText(
                strings.galleryFolderExportTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              content: Text(strings.galleryWebFolderExportInfo),
              actions: [
                TextButton(
                  key: const Key('fm_web_export_cancel_btn'),
                  onPressed: () => Navigator.pop(ctx),
                  child: ConstrainedText(
                    strings.actionCancel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ElevatedButton(
                  key: const Key('fm_web_export_individual_btn'),
                  onPressed: () => Navigator.pop(ctx, 'exportFiles'),
                  child: ConstrainedText(
                    strings.galleryDownloadZip,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );

          if (action != 'exportFiles' || !mounted) return null;
        }

        final records = ref.read(videoRecordsProvider);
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
            final data = await VideoManifest.readFile(file.storagePath);
            if (data == null) continue;
            final exportName = file.visibleFileName;
            final relativePath = p.posix.join(file.folder, exportName);
            if (!(exportPaths.add(relativePath))) {
              throw StateError('导出路径重复: $relativePath');
            }
            archiveFiles[relativePath] = data;
            exportedCount++;
          }
        }
        exportedCount = archiveFiles.length;
        // 全部保存被取消时返回 null（保持选择模式不退出），
        // 且不显示「已导出 0 个文件」提示
        final saved = await saveFileWithType(
          dialogTitle: strings.galleryExportVideoFolderTitle,
          fileName: strings.galleryExportVideoFolderArchiveFileName,
          extensions: const ['zip'],
          bytes: encodeUserVisibleExportArchive(
            files: archiveFiles,
            folders: {
              ...names,
              ...ref
                  .read(videoFolderListProvider)
                  .where(
                    (folder) => names.any(
                      (name) => folder == name || folder.startsWith('$name/'),
                    ),
                  ),
            },
          ),
          initialDirectory: SystemPickDirectories.videos(),
          mimeType: 'application/zip',
        );
        if (saved == null) return null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(strings.galleryExportedFilesCount(exportedCount)),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return '';
      }

      String? outputDir = targetDirectory.isNotEmpty ? targetDirectory : null;
      if (outputDir == null) {
        outputDir = await FilePicker.getDirectoryPath(
          dialogTitle: strings.galleryChooseExportDirectory,
          initialDirectory: SystemPickDirectories.videos(),
        );
        if (outputDir == null) return null;
      }

      if (!(mounted)) return null;

      final records = ref.read(videoRecordsProvider);
      var exportedCount = 0;

      final selectedFolders = <String>{
        ...names,
        ...ref
            .read(videoFolderListProvider)
            .where(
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
          (file) => p.posix.join(file.folder, file.visibleFileName),
        ),
        directory: outputDir,
        folders: selectedFolders,
        pathExists: (path) async =>
            await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.notFound,
      );
      validateUserVisibleExportPaths(
        files: folderFiles.map(
          (file) => p.posix.join(file.folder, file.visibleFileName),
        ),
        folders: selectedFolders,
      );
      for (final folderName in selectedFolders) {
        await createUserVisibleExportDirectory(outputDir, folderName);
      }

      for (var i = 0; i < folderFiles.length; i++) {
        final file = folderFiles[i];
        final data = await VideoManifest.readFile(file.storagePath);
        if (data == null) continue;
        final outputPath = outputPaths[i];
        final fileDir = p.dirname(outputPath);
        await createUserVisibleExportDirectory(
          outputDir,
          p.relative(fileDir, from: outputDir),
        );
        await writeUserVisibleExportFile(outputPath, data);
        exportedCount++;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.galleryExportedFilesCount(exportedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return outputDir;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.galleryExportFailed(e.toString())),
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
  // Build
  // ====================================================================

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(videoRecordsProvider);
    final folders = ref.watch(videoFolderListProvider);
    final sortConfig = ref.watch(videoSortConfigProvider);
    final viewMode = ref.watch(videoViewModeProvider);

    // Sort records
    final sortedRecords = List<VideoRecord>.from(records);
    sortedRecords.sort((a, b) {
      final cmp = compareFileRecords(a, b, sortConfig.field);
      return sortConfig.order == SortOrder.descending ? -cmp : cmp;
    });

    // Top action bar — available only in the root folder
    final topActionBar = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ElevatedButton.icon(
                onPressed: _recordVideo,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.videocam, size: 20),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.galleryRecordVideo,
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
                onPressed: _importFromGallery,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.photo_library_outlined, size: 20),
                label: ConstrainedText(
                  AppLocalizations.of(context)!.galleryImport,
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

    Widget buildDurationBadge(VideoRecord file) {
      final durationLabel = formatDuration(file.duration);
      return Positioned(
        left: 4,
        bottom: 4,
        right: 4,
        child: Align(
          alignment: AlignmentDirectional.bottomEnd,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ConstrainedText(
              durationLabel,
              style: const TextStyle(color: Colors.white, fontSize: 11),
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.clip,
              semanticsLabel: durationLabel,
            ),
          ),
        ),
      );
    }

    // Build file-thumbnail builder — simplified, just a video cam icon
    Widget buildThumbnailFallback(VideoRecord file) {
      return Container(
        color: Colors.grey[900],
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Center(
              child: Icon(Icons.videocam, size: 40, color: Colors.red),
            ),
            if (file.duration > 0) buildDurationBadge(file),
          ],
        ),
      );
    }

    /// Internal — performs the actual thumbnail generation.
    Widget thumbnail(VideoRecord file) {
      return FutureBuilder<Uint8List?>(
        future: VideoPreview.load(file),
        builder: (context, snapshot) {
          final thumbData = snapshot.data;
          if (thumbData != null && thumbData.isNotEmpty) {
            return Container(
              color: Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(
                    thumbData,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    errorBuilder: (_, __, ___) => buildThumbnailFallback(file),
                  ),
                  if (file.duration > 0) buildDurationBadge(file),
                ],
              ),
            );
          }
          return buildThumbnailFallback(file);
        },
      );
    }

    Widget fileThumbnailBuilder(VideoRecord file) {
      return FutureBuilder<int>(
        key: ValueKey((file.id, file.fileVersion)),
        future: kIsWeb
            ? VideoPreview.webDuration(file)
            : VideoManifest.readFilePath(file.id).then(
                (path) async =>
                    path == null ? 0 : await _probeVideoDuration(path),
              ),
        builder: (context, snapshot) =>
            thumbnail(file.copyWith(duration: snapshot.data ?? 0)),
      );
    }

    // FileManagerConfig
    final config = FileManagerConfig<VideoRecord>(
      title: AppLocalizations.of(context)!.galleryVideoPageTitle,
      topActionBar: topActionBar,
      showThumbnailToggle: true,
      fileIconBuilder: (_) => const Icon(Icons.videocam, color: Colors.red),
      fileThumbnailBuilder: fileThumbnailBuilder,
      onFileTap: _playVideo,
      initialGridView: viewMode,
      onGridViewChanged: (v) =>
          ref.read(videoViewModeProvider.notifier).setViewMode(v),
      onCurrentFolderChanged: (f) {
        _currentFolder = f;
        ref.read(filesPageCurrentFolderProvider.notifier).state = f;
      },
      extraPopupMenuItems: (file) => [
        PopupMenuItem(
          value: 'export',
          child: ListTile(
            leading: Icon(Icons.file_download, size: 20),
            title: Text(AppLocalizations.of(context)!.galleryExportToLocal),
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

    return FileManagerView<VideoRecord>(
      tabResetSignal: tabResetSignal,
      navigateToParentSignal: navigateToParentSignal,
      isActiveTab: widget.isActiveTab,
      sortedRecords: sortedRecords,
      folders: folders,
      sortConfig: sortConfig,
      config: config,
      onRefresh: () async {
        VideoPreview.clear();
        await ref.read(videoRecordsProvider.notifier).loadRecords();
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onRenameFile: (id, newName) async {
        await ref.read(videoRecordsProvider.notifier).renameRecord(id, newName);
        _refresh.acknowledgeChanges();
      },
      onMoveFile: (id, targetFolder) async {
        await ref
            .read(videoRecordsProvider.notifier)
            .moveRecord(id, targetFolder);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onCopyFile: (id, selectedFolder) async {
        await VideoManifest.library.copyFile(id, selectedFolder);
        return _refresh.refresh();
      },
      onDeleteFile: (id) async {
        await ref.read(videoRecordsProvider.notifier).deleteRecord(id);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onDeleteFiles: (ids) async {
        await ref.read(videoRecordsProvider.notifier).deleteRecords(ids);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onDeleteFolders: (names) async {
        for (final name in names) {
          await ref.read(videoRecordsProvider.notifier).deleteFolder(name);
        }
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onMoveFiles: (ids, targetFolder) async {
        for (final id in ids) {
          await ref
              .read(videoRecordsProvider.notifier)
              .moveRecord(id, targetFolder);
        }
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onMoveFolders: (names, targetFolder) async {
        for (final name in names) {
          await ref
              .read(videoRecordsProvider.notifier)
              .moveFolder(name, targetFolder);
        }
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onExportFile: _exportFile,
      onExportFiles: _exportFiles,
      onExportFolders: _exportFolders,
      onExportFolder: (name) async {
        return _exportFolder(name);
      },
      onRenameFolder: (oldName, newName) async {
        await ref
            .read(videoRecordsProvider.notifier)
            .renameFolder(oldName, newName);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onMoveFolder: (sourceName, targetParent) async {
        await ref
            .read(videoRecordsProvider.notifier)
            .moveFolder(sourceName, targetParent);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onCopyFolder: (sourceName, targetParent) async {
        await VideoManifest.library.moveFolder(
          sourceName,
          targetParent,
          copy: true,
        );
        return _refresh.refresh();
      },
      onDeleteFolder: (name) async {
        await ref.read(videoRecordsProvider.notifier).deleteFolder(name);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onCreateFolder: (name) async {
        await ref.read(videoRecordsProvider.notifier).createFolder(name);
        await ref.read(videoFolderListProvider.notifier).loadFolders();
        _refresh.acknowledgeChanges();
      },
      onToggleSort: (field) {
        ref.read(videoSortConfigProvider.notifier).toggle(field);
      },
      manifestBridge: ManifestBridge(
        getFolderBaseName: VideoManifest.getFolderBaseName,
        getParentFolderPath: VideoManifest.getParentFolderPath,
        getChildFolderPaths: (parent, allPaths) =>
            VideoManifest.getChildFolderPaths(parent, allPaths.toList()),
        validateFolderName: VideoManifest.validateFolderName,
        getAllDescendantFolderPaths:
            FolderPathUtils.getAllDescendantFolderPaths,
      ),
    );
  }
}
