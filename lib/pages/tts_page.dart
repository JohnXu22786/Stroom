import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;

import '../services/directory_mode.dart';
import '../utils/file_record.dart';
import '../l10n/app_localizations.dart';
import '../providers/tts_state_provider.dart';
import '../providers/task_provider.dart';
import '../utils/file_manifest.dart';
import '../utils/file_picker_utils.dart';
import '../utils/manifest_bridge.dart';
import '../utils/folder_path_utils.dart';
import '../utils/sort_config.dart';
import '../utils/system_pick_utils.dart';
import '../utils/audio_playback.dart';
import '../utils/audio_utils.dart';
import '../utils/audio_source_text_saver.dart';
import '../utils/tts_audio_saver.dart';
import '../utils/partial_import_refresh.dart';
import '../widgets/file_manager_view.dart';
import '../widgets/file_manager_utils.dart';
import 'files_page_shared.dart';
import 'tts_create_page.dart';
import 'audio_player_page.dart';
import 'audio_recording_page.dart';

import '../widgets/constrained_text.dart';

class TtsPage extends ConsumerStatefulWidget {
  final int tabIndex;
  final bool isActiveTab;

  const TtsPage({super.key, this.tabIndex = 1, this.isActiveTab = true});

  @override
  ConsumerState<TtsPage> createState() => _TtsPageState();
}

class _TtsPageState extends ConsumerState<TtsPage> with WidgetsBindingObserver {
  late final Future<void> Function() _refresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh = listenForLibraryRefresh(context, ref, () async {
      await Future.wait([
        ref.read(audioRecordsProvider.notifier).loadRecords(),
        ref.read(folderListProvider.notifier).loadFolders(),
      ]);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final runningTasks = ref
          .read(taskListProvider)
          .where((t) => t.status == TaskStatus.running)
          .toList();
      if (runningTasks.isNotEmpty) {
        final errorMsg =
            state == AppLifecycleState.detached ? '应用已退出，合成中断' : '应用进入后台，合成中断';
        ref
            .read(taskListProvider.notifier)
            .failAllRunningTasks(error: errorMsg);
      }
    }
  }

  String _currentFolder = '';
  bool _isImporting = false;

  String _uniqueAudioName(
    String baseName,
    List<AudioRecord> records,
    Set<String> usedInBatch,
  ) {
    bool taken(String name) =>
        usedInBatch.contains(name) ||
        records.any((r) => r.name == name && r.folder == _currentFolder);
    if (!taken(baseName)) return baseName;
    int i = 2;
    while (taken('$baseName ($i)')) {
      i++;
    }
    return '$baseName ($i)';
  }

  Future<void> _importAudio() async {
    if (_isImporting) return;
    _isImporting = true;
    var count = 0;
    // 记录加载对话框是否弹出：异常发生在弹窗之前（如文件选择器/系统
    // 相册抛错）或成功弹出之后（如 loadRecords 抛错）时，catch 中的
    // pop 会误弹下层路由（应用根路由），因此必须带条件执行
    var dialogShown = false;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.audio,
        initialDirectory: SystemPickDirectories.music(),
      );
      if (files.isEmpty) return;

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

      final records = ref.read(audioRecordsProvider);
      final usedInBatch = <String>{};
      count = await importBatchWithPartialRefresh(
        items: files,
        importItem: (file) async {
          final bytes = await file.readAsBytes();
          if (bytes.isEmpty) return false;

          final hash = DirectoryMode.enabled ? '' : computeAudioHash(bytes);
          final rawName = sanitizeFileName(file.name);
          final ext = p.extension(rawName).replaceAll('.', '').toLowerCase();
          final detectedFormat = detectAudioFormat(bytes);
          // 规范化格式：aac → m4a（与 UI 显示保持一致）
          final format = detectedFormat != 'pcm'
              ? normalizeAudioFormat(detectedFormat)
              : (ext.isNotEmpty ? ext : 'wav');
          final displayName = DirectoryMode.enabled
              ? p.basenameWithoutExtension(rawName)
              : _uniqueAudioName(
                  p.basenameWithoutExtension(rawName),
                  records,
                  usedInBatch,
                );
          usedInBatch.add(displayName);

          final record = AudioRecord(
            name: displayName,
            hash: hash,
            format: format,
            createdAt: DateTime.now(),
            size: bytes.length,
            folder: _currentFolder,
          );
          if (DirectoryMode.enabled) {
            await writeTtsAudioAndPublish(record, bytes, null);
            return true;
          }
          await FileManifest.withStorageFileSaveLock(
            record.storageFileName,
            () => writeTtsAudioAndPublish(record, bytes, null),
          );
          return true;
        },
        refresh: () async {
          await ref.read(audioRecordsProvider.notifier).loadRecords();
          await ref.read(folderListProvider.notifier).loadFolders();
        },
      );

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogShown = false;
      }

      await _refresh();
      // 没有任何文件被导入（如全部跳过）时不显示成功提示
      if (mounted && count > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.ttsAudioImportedCount(count),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        await refreshAfterPartialImport(count, () async {
          await ref.read(audioRecordsProvider.notifier).loadRecords();
          await ref.read(folderListProvider.notifier).loadFolders();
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
              AppLocalizations.of(context)!.ttsImportFailed(e.toString()),
            ),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      _isImporting = false;
    }
  }

  Future<void> _playAudio(AudioRecord file) async {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AudioPlayerPage(
            filePath: file.storagePath,
            displayName: file.name,
            expectedVersion: DirectoryMode.enabled ? file.fileVersion : null),
      ),
    );
  }

  Future<void> _exportFile(String fileId) async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final records = ref.read(audioRecordsProvider);
      final file = records.firstWhere((r) => r.id == fileId);

      var data = await FileManifest.readFile(file.storagePath);
      if (data == null || data.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l10n.ttsFileReadFailed)));
        }
        return;
      }

      var exportFormat = file.format;
      final fixed = ensureValidAudioFormat(
        data,
        requestedFormat: exportFormat,
        sampleRate: 24000,
      );
      data = fixed.$1;
      exportFormat = fixed.$2;

      final mimeType = getMimeType(exportFormat);
      final exportName = file.exportFileName(exportFormat);

      if (kIsWeb) {
        downloadAudioFile(data, exportName, mimeType);
      } else {
        final outputUri = await saveFileWithType(
          dialogTitle: l10n.ttsExportAudioFile,
          fileName: exportName,
          extensions: [exportFormat],
          bytes: data,
          initialDirectory: SystemPickDirectories.music(),
        );
        if (outputUri != null && mounted) {
          final outputPath = filePickerLocationLabel(outputUri);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.ttsExportedTo(outputPath))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.ttsExportFailed(e.toString()))),
        );
      }
    }
  }

  Future<void> _regenerateFile(AudioRecord file) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          l10n.ttsConfirmRegenerate,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.ttsRegenerateConfirmFile(file.name)),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: Colors.orange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.ttsRegenerateOverwrite,
                    style: TextStyle(
                      color: Colors.orange[700],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              l10n.cancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            child: ConstrainedText(
              l10n.ttsRegenerate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final String sourceText;
    final String? replaceVersion;
    try {
      replaceVersion = DirectoryMode.enabled
          ? await FileManifest.library.replacementVersion(file)
          : null;
      sourceText = await readRegenerationText(file);
      if (replaceVersion != null &&
          await FileManifest.library.replacementVersion(file) !=
              replaceVersion) {
        throw StateError('Stale regeneration source');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(DirectoryMode.enabled
                ? l10n.taskFlowUiSelectedFilesUnavailable(1)
                : l10n.ttsFileReadFailed)));
      }
      return;
    }
    final originalName = file.name;

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TTSCreatePage(
          initialText: sourceText.isNotEmpty ? sourceText : null,
          isOverwrite: true,
          originalTitle: originalName,
          replaceRecordId: file.id,
          replaceVersion: replaceVersion,
          // 沿用原音频所在的文件夹，重新生成的音频落回原位
          initialFolder: file.folder.isNotEmpty ? file.folder : null,
        ),
      ),
    );
  }

  Future<void> _refreshFileList() async {
    await ref.read(audioRecordsProvider.notifier).loadRecords();
    await ref.read(folderListProvider.notifier).loadFolders();
    // 刷新成功的 SnackBar 由 FileManagerView._refreshFileList 统一提示，
    // 避免与其他标签页行为不一致（重复提示）
  }

  // ====================================================================
  // Copy-file helper (used by onCopyFile callback)
  // ====================================================================
  Future<void> _copyFile(String id, String selectedFolder) async {
    if (DirectoryMode.enabled) {
      await FileManifest.library.copyFile(id, selectedFolder);
      return _refresh();
    }

    final records = ref.read(audioRecordsProvider);
    final source = records.firstWhere((r) => r.id == id);
    String copyName = '${source.name}_副本';
    int copyIdx = 2;
    while (records.any(
      (r) => r.name == copyName && r.folder == selectedFolder,
    )) {
      copyName = '${source.name}_副本 ($copyIdx)';
      copyIdx++;
    }

    await FileManifest.addRecord(
      AudioRecord(
        name: copyName,
        hash: source.hash,
        format: source.format,
        createdAt: DateTime.now(),
        size: source.size,
        folder: selectedFolder,
        sourceText: source.sourceText,
      ),
    );

    await _refresh();
  }

  /// 批量导出文件。返回用户最终使用的导出目录
  /// （用户取消目录选择或导出失败时返回 null；归档导出返回 ''）。
  Future<String?> _exportFiles(
    List<String> ids,
    String targetDirectory, {
    List<String> reservedFolders = const [],
  }) async {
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
            dialogTitle: l10n.ttsChooseExportFolder,
            initialDirectory: SystemPickDirectories.music(),
          );
          if (outputDir == null) return null;
        }
      }

      if (!mounted) return null;

      final records = ref.read(audioRecordsProvider);
      var exportedCount = 0;
      final archiveFiles = <String, Uint8List>{};
      final exportPaths = <String>{};
      final selectedFiles = ids
          .map((id) => records.firstWhere((record) => record.id == id))
          .toList();
      final selectedPaths = <String>[];
      for (final file in selectedFiles) {
        selectedPaths.add(await _userVisibleExportPath(file));
      }
      validateUserVisibleExportPaths(files: selectedPaths);
      final resolvedOutputPaths = useArchive
          ? const <String>[]
          : await resolveNonClobberingExportPaths(
              files: selectedPaths,
              directory: outputDir,
              folders: reservedFolders,
              pathExists: (path) async =>
                  await FileSystemEntity.type(path, followLinks: false) !=
                  FileSystemEntityType.notFound,
            );

      for (var index = 0; index < selectedFiles.length; index++) {
        final file = selectedFiles[index];
        var data = await FileManifest.readFile(file.storagePath);
        if (data == null) continue;

        var exportFormat = file.format;
        final fixed = ensureValidAudioFormat(
          data,
          requestedFormat: exportFormat,
          sampleRate: 24000,
        );
        data = fixed.$1;
        exportFormat = fixed.$2;

        final exportName = file.exportFileName(exportFormat);
        final relativePath = p.posix.join(file.folder, exportName);
        if (!exportPaths.add(relativePath)) {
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
          dialogTitle: l10n.ttsExportAudio,
          fileName: '音频导出.zip',
          extensions: const ['zip'],
          bytes: encodeUserVisibleExportArchive(files: archiveFiles),
          initialDirectory: SystemPickDirectories.music(),
          mimeType: 'application/zip',
        );
        if (saved == null) return null;
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.ttsExportedCount(exportedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return useArchive ? '' : outputDir;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.ttsExportFailed(e.toString())),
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
                l10n.ttsFolderExport,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              content: Text(l10n.ttsWebFolderExportHelp),
              actions: [
                TextButton(
                  key: const Key('fm_web_export_cancel_btn'),
                  onPressed: () => Navigator.pop(ctx),
                  child: ConstrainedText(
                    l10n.cancel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                ElevatedButton(
                  key: const Key('fm_web_export_individual_btn'),
                  onPressed: () => Navigator.pop(ctx, 'exportFiles'),
                  child: ConstrainedText(
                    l10n.ttsDownloadZip,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );

          if (action != 'exportFiles' || !mounted) return null;
        }

        final records = ref.read(audioRecordsProvider);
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
            var data = await FileManifest.readFile(file.storagePath);
            if (data == null) continue;

            var exportFormat = file.format;
            final fixed = ensureValidAudioFormat(
              data,
              requestedFormat: exportFormat,
              sampleRate: 24000,
            );
            data = fixed.$1;
            exportFormat = fixed.$2;

            final exportName = file.exportFileName(exportFormat);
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
          dialogTitle: l10n.ttsExportAudioFolder,
          fileName: '音频文件夹导出.zip',
          extensions: const ['zip'],
          bytes: encodeUserVisibleExportArchive(
            files: archiveFiles,
            folders: {
              ...names,
              ...ref.read(folderListProvider).where(
                    (folder) => names.any(
                      (name) => folder == name || folder.startsWith('$name/'),
                    ),
                  ),
            },
          ),
          initialDirectory: SystemPickDirectories.music(),
          mimeType: 'application/zip',
        );
        if (saved == null) return null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.ttsExportedCount(exportedCount)),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return '';
      }

      String? outputDir = targetDirectory.isNotEmpty ? targetDirectory : null;
      if (outputDir == null) {
        outputDir = await FilePicker.getDirectoryPath(
          dialogTitle: l10n.ttsChooseExportFolder,
          initialDirectory: SystemPickDirectories.music(),
        );
        if (outputDir == null) return null;
      }

      if (!mounted) return null;

      final records = ref.read(audioRecordsProvider);
      var exportedCount = 0;
      final exportPaths = <String>{};

      final selectedFolders = <String>{
        ...names,
        ...ref.read(folderListProvider).where(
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
      final folderExportPaths = <String>[];
      for (final file in folderFiles) {
        folderExportPaths.add(await _userVisibleExportPath(file));
      }
      validateUserVisibleExportPaths(
        files: folderExportPaths,
        folders: selectedFolders,
      );
      final resolvedOutputPaths = await resolveNonClobberingExportPaths(
        files: folderExportPaths,
        directory: outputDir,
        folders: selectedFolders,
        pathExists: (path) async =>
            await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.notFound,
      );
      for (final folderName in selectedFolders) {
        await createUserVisibleExportDirectory(outputDir, folderName);
      }

      for (var index = 0; index < folderFiles.length; index++) {
        final file = folderFiles[index];
        var data = await FileManifest.readFile(file.storagePath);
        if (data == null) continue;

        var exportFormat = file.format;
        final fixed = ensureValidAudioFormat(
          data,
          requestedFormat: exportFormat,
          sampleRate: 24000,
        );
        data = fixed.$1;
        exportFormat = fixed.$2;

        final exportName = file.exportFileName(exportFormat);
        final relativePath = p.posix.join(file.folder, exportName);
        if (!exportPaths.add(relativePath)) {
          throw StateError('导出路径重复: $relativePath');
        }
        final outputPath = resolvedOutputPaths[index];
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
            content: Text(l10n.ttsExportedCount(exportedCount)),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return outputDir;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.ttsExportFailed(e.toString())),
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

  Future<String> _userVisibleExportPath(AudioRecord file) async {
    final data = await FileManifest.readFile(file.storagePath);
    final exportFormat = data == null
        ? file.format
        : ensureValidAudioFormat(
            data,
            requestedFormat: file.format,
            sampleRate: 24000,
          ).$2;
    return p.posix.join(file.folder, file.exportFileName(exportFormat));
  }

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(audioRecordsProvider);
    final folders = ref.watch(folderListProvider);
    final sortConfig = ref.watch(audioSortConfigProvider);

    // Sort records
    final sortedRecords = List<AudioRecord>.from(records);
    sortedRecords.sort((a, b) {
      final cmp = compareFileRecords(a, b, sortConfig.field);
      return sortConfig.order == SortOrder.descending ? -cmp : cmp;
    });

    final config = FileManagerConfig<AudioRecord>(
      title: AppLocalizations.of(context)!.ttsPageTitle,
      allowFileIconExpansion: true,
      topActionBar: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Row(
          children: [
            // 录音 button (shortened from 开始录音)
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AudioRecordingPage(),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.mic, size: 20),
                  label: ConstrainedText(
                    AppLocalizations.of(context)!.ttsRecord,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            // 导入 button (shortened from 导入音频)
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: ElevatedButton.icon(
                  onPressed: _importAudio,
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  icon: const Icon(Icons.file_download_outlined, size: 20),
                  label: ConstrainedText(
                    AppLocalizations.of(context)!.ttsImport,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      onCurrentFolderChanged: (f) {
        _currentFolder = f;
        ref.read(filesPageCurrentFolderProvider.notifier).state = f;
      },
      showThumbnailToggle: false,
      fileIconBuilder: (file) => Container(
        width: MediaQuery.textScalerOf(context)
            .scale(24)
            .clamp(44.0, 112.0)
            .toDouble(),
        constraints: const BoxConstraints(minHeight: 44),
        margin: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            formatDisplayName(file.format),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ),
      onFileTap: (file) => _playAudio(file),
      extraPopupMenuItems: (file) => [
        PopupMenuItem(
          value: 'regenerate',
          child: ListTile(
            leading: const Icon(Icons.refresh, size: 20),
            title: Text(AppLocalizations.of(context)!.ttsRegenerateQuestion),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'export',
          child: ListTile(
            leading: const Icon(Icons.file_download, size: 20),
            title: Text(AppLocalizations.of(context)!.ttsExportLocal),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
      onExtraMenuAction: (file, value) {
        switch (value) {
          case 'regenerate':
            _regenerateFile(file);
        }
      },
      extraAppBarActions: () => [],
    );

    final navigateToParentSignal = ref.watch(
      filesPageNavigateToParentSignalProvider,
    );
    final tabResetSignal = ref.watch(
      fileTabFolderResetSignalProvider(widget.tabIndex),
    );

    return FileManagerView<AudioRecord>(
      userVisibleExportPathBuilder: _userVisibleExportPath,
      tabResetSignal: tabResetSignal,
      navigateToParentSignal: navigateToParentSignal,
      isActiveTab: widget.isActiveTab,
      sortedRecords: sortedRecords,
      folders: folders,
      sortConfig: sortConfig,
      config: config,
      invalidateRenameCache: FileManifest.invalidateCache,
      onRefresh: _refreshFileList,
      onRenameFile: (id, newName) async {
        await ref.read(audioRecordsProvider.notifier).renameRecord(id, newName);
      },
      onMoveFile: (id, targetFolder) async {
        await ref
            .read(audioRecordsProvider.notifier)
            .moveRecord(id, targetFolder);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onCopyFile: _copyFile,
      onDeleteFile: (id) async {
        await ref.read(audioRecordsProvider.notifier).deleteRecord(id);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onDeleteFiles: (ids) async {
        await ref.read(audioRecordsProvider.notifier).deleteRecords(ids);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onDeleteFolders: (names) async {
        for (final name in names) {
          await ref.read(audioRecordsProvider.notifier).deleteFolder(name);
        }
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onMoveFiles: (ids, targetFolder) async {
        for (final id in ids) {
          await ref
              .read(audioRecordsProvider.notifier)
              .moveRecord(id, targetFolder);
        }
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onMoveFolders: (names, targetFolder) async {
        for (final name in names) {
          await ref
              .read(audioRecordsProvider.notifier)
              .moveFolder(name, targetFolder);
        }
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onExportFile: _exportFile,
      onExportFilesWithFolders: (ids, targetDirectory, folders) =>
          _exportFiles(ids, targetDirectory, reservedFolders: folders),
      onExportFolders: _exportFolders,
      onExportFolder: (name) async {
        return _exportFolder(name);
      },
      onRenameFolder: (oldName, newName) async {
        await ref
            .read(audioRecordsProvider.notifier)
            .renameFolder(oldName, newName);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onMoveFolder: (sourceName, targetParent) async {
        await ref
            .read(audioRecordsProvider.notifier)
            .moveFolder(sourceName, targetParent);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onCopyFolder: (sourceName, targetParent) async {
        if (DirectoryMode.enabled) {
          await FileManifest.library
              .moveFolder(sourceName, targetParent, copy: true);
          return _refresh();
        }
        await ref
            .read(audioRecordsProvider.notifier)
            .copyFolder(sourceName, targetParent);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onDeleteFolder: (name) async {
        await ref.read(audioRecordsProvider.notifier).deleteFolder(name);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onCreateFolder: (name) async {
        await ref.read(audioRecordsProvider.notifier).createFolder(name);
        await ref.read(folderListProvider.notifier).loadFolders();
      },
      onToggleSort: (field) {
        ref.read(audioSortConfigProvider.notifier).toggle(field);
      },
      readBatchCompanions:
          DirectoryMode.enabled ? FileManifest.library.companionPaths : null,
      manifestBridge: ManifestBridge(
        getFolderBaseName: FileManifest.getFolderBaseName,
        getParentFolderPath: FileManifest.getParentFolderPath,
        getChildFolderPaths: (parent, allPaths) =>
            FileManifest.getChildFolderPaths(parent, allPaths.toList()),
        validateFolderName: FileManifest.validateFolderName,
        getAllDescendantFolderPaths:
            FolderPathUtils.getAllDescendantFolderPaths,
      ),
    );
  }
}
