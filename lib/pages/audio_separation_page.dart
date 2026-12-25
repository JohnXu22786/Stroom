import '../services/task_references.dart';
import '../utils/file_record.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path/path.dart' as p;
import '../services/directory_mode.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';

import '../l10n/app_localizations.dart';
import '../utils/audio_separation.dart';
import '../utils/audio_separation_web_audio_stub.dart'
    if (dart.library.js_interop) '../utils/audio_separation_web_audio.dart'
    as web_audio;
import '../utils/audio_utils.dart' show detectAudioFormat, normalizeAudioFormat;
import '../providers/background_task_provider.dart';
import '../utils/file_manifest.dart';
import '../utils/pop_animation.dart';
import '../utils/system_pick_utils.dart';
import '../widgets/folder_picker_dialog.dart';
import '../widgets/save_to_folder_selector.dart';
import 'tts_page.dart';
import 'audio_separation_shared.dart';
import 'chat/composer/video_album_picker_dialog.dart';

import '../widgets/constrained_text.dart';

/// 视频音频分离页面
///
/// 允许用户选择视频文件，提取音频并保存到音频库。
/// Web 端使用浏览器可用的音频提取器。
class AudioSeparationPage extends ConsumerStatefulWidget {
  const AudioSeparationPage({super.key, this.retryData});

  /// Retry data to pre-populate the form (video files, etc.).
  final Map<String, dynamic>? retryData;

  @override
  ConsumerState<AudioSeparationPage> createState() =>
      _AudioSeparationPageState();
}

/// Represents a single selected video file for audio separation.
class SelectedVideo {
  final Uint8List bytes;
  final String name;
  final String format;

  SelectedVideo({required this.bytes, required this.name, this.format = 'mp4'});
}

@visibleForTesting
Future<List<SelectedVideo>?> readPickedVideoFiles(
  List<XFile> files, {
  required bool Function() isMounted,
}) async {
  final videos = <SelectedVideo>[];
  for (final file in files) {
    final bytes = await file.readAsBytes();
    if (!isMounted()) return null;
    if (bytes.isEmpty) continue;
    videos.add(
      SelectedVideo(
        bytes: bytes,
        name: file.name,
        format: detectFormat(file.name),
      ),
    );
  }
  return videos;
}

// ====================================================================
// Worker — runs extraction + hash + format detection in a fresh
// Isolate per video via Isolate.run.  Each spawn costs ~5–50 ms but
// Isolate.run's Future-based await reliably yields to the event loop,
// keeping the GUI responsive during the 5-50 s of CPU work.
// ====================================================================

/// Runs extraction, MD5 hash, and format detection for one video in a
/// single [Isolate.run] call.  Returns the extracted audio bytes and
/// metadata.  The caller awaits the returned [Future] — during the
/// isolate's CPU work the main thread is free to process frames.
Future<({Uint8List audioBytes, String hash, String format})> _workerExtract(
  Uint8List videoBytes,
  String videoFormat,
) {
  final named = DirectoryMode.enabled;
  if (kIsWeb)
    return web_audio
        .extractAudioFromWebBytes(videoBytes, videoFormat)
        .then((audioBytes) => (
              audioBytes: audioBytes,
              hash: named ? '' : computeAudioHash(audioBytes),
              format: normalizeAudioFormat(detectAudioFormat(audioBytes))
            ));
  return Isolate.run(() {
    final audioBytes = extractAudioSync(
      videoBytes: videoBytes,
      videoFormat: videoFormat,
    );
    final hash = named ? '' : computeAudioHash(audioBytes);
    final format = normalizeAudioFormat(detectAudioFormat(audioBytes));
    return (audioBytes: audioBytes, hash: hash, format: format);
  });
}

/// Processes the audio separation pipeline for each video, completely
/// decoupled from the widget lifecycle. All state is passed in as
/// captured values — no access to `this`, `context`, or `ref`.
///
/// State updates are NOT applied directly to [bgNotifier].  Instead they
/// accumulate in a 250 ms throttling buffer.  The buffer flushes at most
/// 4×/second, applying all queued mutations in one batch so Riverpod
/// watchers only rebuild once per flush window — regardless of how many
/// videos or step transitions are processed.
Future<void> _runAudioSeparation({
  required List<SelectedVideo> videos,
  required BackgroundTaskNotifier bgNotifier,
  required String saveFolder,
  required String errorPrefix,
  Future<void>? transition,
  Future<({Uint8List audioBytes, String hash, String format})> Function(
    SelectedVideo video,
  )? workerExtract,
}) async {
  final throttler = _BgThrottler(bgNotifier);
  var destination = saveFolder;
  final changes = TaskReferences.watchFolder(
      'tts_audio', () => destination, (value) => destination = value);
  final taskIds = <String>{};
  try {
    if (transition != null) await transition;
    for (final video in videos) {
      final title = '音频分离_${p.basenameWithoutExtension(video.name)}';
      final taskId = bgNotifier.addTask(
        type: BackgroundTaskType.audioSeparation,
        title: title,
        retryData: null,
      );
      taskIds.add(taskId);
      var cancelled = false;
      bool isTaskLive() => !cancelled && bgNotifier.taskById(taskId) != null;
      bgNotifier.registerCancellation(taskId, () {
        cancelled = true;
        throttler.discardTask(taskId);
      });
      if (!isTaskLive()) continue;

      var activeStepIndex = 0;
      throttler.updateStep(taskId, activeStepIndex, running: true);

      try {
        final retryData = await _computeAudioSeparationRetryData(video);
        if (!isTaskLive()) continue;
        if (DirectoryMode.enabled) {
          await DirectoryMode.output(() async {
            if (!isTaskLive()) return;
            retryData['saveFolder'] = destination;
            bgNotifier.setRetryData(taskId, retryData);
          });
          if (!isTaskLive()) continue;
        } else {
          bgNotifier.setRetryData(taskId, retryData);
        }

        final result = await (workerExtract?.call(video) ??
            _workerExtract(video.bytes, video.format));
        // Isolate.run cannot be stopped after it starts, so discard a result
        // whose task was removed before it reaches persistence.
        if (!isTaskLive()) continue;

        throttler.updateStep(taskId, activeStepIndex, completed: true);
        activeStepIndex = 1;
        throttler.updateStep(taskId, activeStepIndex, running: true);

        if (!isTaskLive()) continue;
        await DirectoryMode.publish(() async {
          String? outputVersion;
          final filePath = await saveAudioSeparationFile(
            result.audioBytes,
            hash: result.hash,
            format: result.format,
            displayName: title,
            videoName: video.name,
            saveFolder: destination,
            currentFolder: () => destination,
            onVersion: (value) => outputVersion = value,
            shouldSave: isTaskLive,
          );
          if (!isTaskLive()) return;

          throttler.updateStep(taskId, 1, completed: true);
          if (DirectoryMode.enabled) {
            throttler._flush();
            bgNotifier.completeTask(taskId,
                downloadedFilePath: filePath, outputVersion: outputVersion);
          } else {
            throttler.completeTask(taskId, downloadedFilePath: filePath);
          }
        });
      } catch (e) {
        if (!isTaskLive()) continue;
        throttler.updateStep(taskId, activeStepIndex, failed: true);
        throttler.failTask(taskId, error: '$errorPrefix$e');
      }
    }
  } finally {
    await changes?.cancel();
    throttler.dispose(); // flush any remaining queued ops
    for (final taskId in taskIds) {
      bgNotifier.unregisterCancellation(taskId);
    }
  }
}

@visibleForTesting
Future<void> runAudioSeparationForTesting({
  required List<SelectedVideo> videos,
  required BackgroundTaskNotifier bgNotifier,
  required String saveFolder,
  required String errorPrefix,
  Future<void>? transition,
  Future<({Uint8List audioBytes, String hash, String format})> Function(
          SelectedVideo video)?
      workerExtract,
}) =>
    _runAudioSeparation(
      videos: videos,
      bgNotifier: bgNotifier,
      saveFolder: saveFolder,
      errorPrefix: errorPrefix,
      transition: transition,
      workerExtract: workerExtract,
    );

Future<Map<String, dynamic>> _computeAudioSeparationRetryData(
  SelectedVideo video,
) async {
  try {
    if (kIsWeb) return _serializeAudioSeparationRetryData(video);
    return await Isolate.run(() => _serializeAudioSeparationRetryData(video));
  } catch (e) {
    // Isolate may be unavailable on some Flutter platforms.
    debugPrint(
      '[AudioSeparation] Retry-data isolate failed, falling back to main thread: $e',
    );
    return _serializeAudioSeparationRetryData(video);
  }
}

Map<String, dynamic> _serializeAudioSeparationRetryData(SelectedVideo video) =>
    <String, dynamic>{
      'videos': [
        <String, dynamic>{
          'bytes': base64Encode(video.bytes),
          'name': video.name,
          'format': video.format,
        },
      ],
    };

/// Throttles [BackgroundTaskNotifier] mutations so that multiple
/// rapid updates (e.g. several updateStep calls in quick succession)
/// are coalesced into a single batch flush every 250 ms.
///
/// [addTask] is NOT throttled — it returns the task ID immediately
/// so the caller can reference it in subsequent updateStep calls.
class _BgThrottler {
  final BackgroundTaskNotifier _notifier;
  Timer? _timer;
  final List<({String taskId, void Function() apply})> _queue = [];

  _BgThrottler(this._notifier);

  void updateStep(
    String taskId,
    int index, {
    bool? completed,
    bool? running,
    bool? failed,
    bool? skipped,
  }) =>
      _enqueue(
        taskId,
        () => _notifier.updateStep(
          taskId,
          index,
          completed: completed,
          running: running,
          failed: failed,
          skipped: skipped,
        ),
      );

  void completeTask(String taskId, {String? downloadedFilePath}) => _enqueue(
        taskId,
        () => _notifier.completeTask(taskId,
            downloadedFilePath: downloadedFilePath),
      );

  void failTask(String taskId, {String? error}) =>
      _enqueue(taskId, () => _notifier.failTask(taskId, error: error));

  void discardTask(String taskId) {
    _queue.removeWhere((operation) => operation.taskId == taskId);
  }

  void _enqueue(String taskId, void Function() op) {
    _queue.add((taskId: taskId, apply: op));
    _timer ??= Timer(const Duration(milliseconds: 250), _flush);
  }

  void _flush() {
    _timer = null;
    final ops = List<({String taskId, void Function() apply})>.from(_queue);
    _queue.clear();
    for (final operation in ops) {
      try {
        operation.apply();
      } catch (e) {
        // If one op throws, still apply the rest so a single
        // failing updateStep doesn't drop the entire batch.
        debugPrint('[BgThrottler] Error applying batched op: $e');
      }
    }
  }

  void dispose() {
    _timer?.cancel();
    _flush();
  }
}

/// Saves extracted audio bytes to the library and returns the file path.
/// All parameters are explicitly passed — no dependency on widget state.
@visibleForTesting
Future<String?> saveAudioSeparationFile(
  Uint8List audioBytes, {
  required String hash,
  required String format,
  String? displayName,
  String? videoName,
  required String saveFolder,
  bool Function()? shouldSave,
  String Function()? currentFolder,
  void Function(String)? onVersion,
  Future<void> Function(AudioRecord)? registerRecord,
  Future<String?> Function(String fileName)? resolveFilePath,
}) async {
  if (audioBytes.isEmpty) {
    throw Exception('提取的音频数据为空');
  }

  final timestamp = DateTime.now();
  final effectiveVideoName = videoName ?? '视频音频';
  final name =
      displayName ?? '音频分离_${p.basenameWithoutExtension(effectiveVideoName)}';
  if (DirectoryMode.enabled) {
    if (shouldSave != null && !shouldSave()) return null;
    final output = await FileManifest.library.saveOutput(
        currentFolder ?? () => saveFolder, name, format, audioBytes);
    if (shouldSave != null && !shouldSave()) {
      await FileManifest.library.discard(output.record);
      return null;
    }
    onVersion?.call(output.record.fileVersion);
    return output.path;
  }
  final record = AudioRecord(
    name: name,
    hash: hash,
    format: format,
    createdAt: timestamp,
    size: audioBytes.length,
    sourceText: '',
    folder: saveFolder,
  );

  var skipped = false;
  await FileManifest.withStorageFileSaveLock(record.storageFileName, () async {
    if (shouldSave != null && !shouldSave()) {
      skipped = true;
      return;
    }
    await FileManifest.writeFile(record.storageFileName, audioBytes);
    if (shouldSave != null && !shouldSave()) {
      skipped = true;
      await _deleteUnreferencedAudioFile(record);
      return;
    }
    try {
      await (registerRecord ?? FileManifest.addRecord)(record);
      if (shouldSave != null && !shouldSave()) {
        skipped = true;
        try {
          await FileManifest.deleteRecord(record.id, preserveFiles: true);
        } catch (cleanupError) {
          debugPrint(
            '[AudioSeparation] Failed to remove cancelled record ${record.id}: $cleanupError',
          );
        }
        await _deleteUnreferencedAudioFile(record);
      }
    } catch (error, stackTrace) {
      await _deleteUnreferencedAudioFile(record);
      Error.throwWithStackTrace(error, stackTrace);
    }
  });

  if (skipped) return null;

  final resolvePath = resolveFilePath ?? FileManifest.readFilePath;
  late final String? filePath;
  try {
    filePath = await resolvePath(record.storageFileName);
  } catch (error, stackTrace) {
    if (shouldSave != null && !shouldSave()) {
      try {
        await _rollbackCancelledAudioSave(record);
      } catch (cleanupError) {
        debugPrint(
          '[AudioSeparation] Failed to clean cancelled save ${record.storageFileName}: $cleanupError',
        );
      }
    }
    Error.throwWithStackTrace(error, stackTrace);
  }
  if (shouldSave != null && !shouldSave()) {
    await _rollbackCancelledAudioSave(record);
    return null;
  }

  return filePath;
}

Future<void> _rollbackCancelledAudioSave(AudioRecord record) async {
  await FileManifest.withStorageFileSaveLock(record.storageFileName, () async {
    try {
      await FileManifest.deleteRecord(record.id, preserveFiles: true);
    } catch (cleanupError) {
      debugPrint(
        '[AudioSeparation] Failed to remove cancelled record ${record.id}: $cleanupError',
      );
    }
    await _deleteUnreferencedAudioFile(record);
  });
}

Future<void> _deleteUnreferencedAudioFile(AudioRecord record) async {
  try {
    final records = await FileManifest.loadRecordsStrict();
    final isReferenced = records.any(
      (existing) => existing.storageFileName == record.storageFileName,
    );
    if (!isReferenced &&
        !await FileManifest.deleteFile(record.storageFileName)) {
      debugPrint(
        '[AudioSeparation] Failed to remove unregistered audio file: ${record.storageFileName}',
      );
    }
  } catch (cleanupError) {
    debugPrint(
      '[AudioSeparation] Failed to check references for ${record.storageFileName}: $cleanupError',
    );
  }
}

class _AudioSeparationPageState extends ConsumerState<AudioSeparationPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  // 音频分离引擎
  final AudioSeparationEngine _engine = AudioSeparationEngine();

  // 选中的视频文件列表（支持多选）
  final List<SelectedVideo> _selectedVideos = [];

  bool _isProcessing = false;
  bool _hasError = false;
  String _errorMessage = '';
  bool _engineChecked = false;
  bool _engineAvailable = false;
  bool _success = false;

  /// Save-to folder selection
  String _saveFolder = '';

  StreamSubscription<DirectoryChange>? _saveFolderChanges;

  @override
  void initState() {
    super.initState();
    _saveFolderChanges = TaskReferences.watchFolder('tts_audio',
        () => _saveFolder, (value) => setState(() => _saveFolder = value));
    _checkEngine();
    _applyRetryData();
  }

  @override
  void dispose() {
    _saveFolderChanges?.cancel();
    super.dispose();
  }

  /// Pre-populate form from retry data if available.
  void _applyRetryData() {
    final data = widget.retryData;
    if (data == null) return;

    if (DirectoryMode.enabled && data['saveFolder'] is String)
      _saveFolder = data['saveFolder'];
    final videosData = data['videos'] as List<dynamic>?;
    if (videosData != null) {
      for (final videoData in videosData) {
        if (videoData is Map) {
          final bytesStr = videoData['bytes'] as String?;
          if (bytesStr != null) {
            try {
              final bytes = base64Decode(bytesStr);
              _selectedVideos.add(
                SelectedVideo(
                  bytes: bytes,
                  name: videoData['name'] as String? ?? 'video',
                  format: videoData['format'] as String? ?? 'mp4',
                ),
              );
            } catch (e) {
              debugPrint('Failed to decode retry video: $e');
            }
          }
        }
      }
    }
  }

  Future<void> _checkEngine() async {
    try {
      final available = await _engine.isAvailable();
      if (mounted) {
        setState(() {
          _engineChecked = true;
          _engineAvailable = available;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _engineChecked = true;
          _engineAvailable = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final appBarActionWidth =
        (MediaQuery.sizeOf(context).width / 3).clamp(64.0, 120.0).toDouble();
    final scrollableEmptyState = _selectedVideos.isEmpty &&
        MediaQuery.textScalerOf(context).scale(1) > 1;
    final bodyChildren = <Widget>[
      _buildVideoSourceBar(cs),
      if (_engineChecked && !_engineAvailable && !kIsWeb)
        _buildEngineWarning(cs),
      if (scrollableEmptyState)
        _buildEmptyState(cs)
      else
        Expanded(child: _buildContent(cs)),
      if (_hasError) _buildErrorBanner(cs),
      if (_success) _buildSuccessBanner(cs),
      _buildBottomBar(cs),
    ];

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          _l10n.audioSeparationTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        actions: [
          if (_selectedVideos.isNotEmpty && !_isProcessing)
            SizedBox(
              width: appBarActionWidth,
              child: TextButton.icon(
                onPressed: _clearAll,
                icon: const Icon(Icons.clear_all, size: 18),
                label: ConstrainedText(
                  _l10n.clear,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
      body: scrollableEmptyState
          ? SingleChildScrollView(
              child: Column(children: bodyChildren),
            )
          : Column(children: bodyChildren),
    );
  }

  Widget _buildVideoSourceBar(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _isProcessing ? null : _showVideoSourcePanel,
                style: ElevatedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                icon: const Icon(Icons.video_file_outlined, size: 20),
                label: ConstrainedText(
                  _l10n.audioSeparationChooseVideoSource,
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
  }

  /// Show video source selection panel with choice cards
  void _showVideoSourcePanel() {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      constraints: modalBottomSheetWidthConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _l10n.audioSeparationChooseVideoSource,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 24),
              Column(
                children: [
                  ChoiceCard(
                    icon: Icons.video_library,
                    title: _l10n.audioSeparationChooseAppAlbum,
                    subtitle: _l10n.audioSeparationChooseSavedVideoSubtitle,
                    color: Colors.green,
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickFromVideoLibrary();
                    },
                  ),
                  const SizedBox(height: 8),
                  ChoiceCard(
                    icon: Icons.file_present,
                    title: _l10n.audioSeparationChooseSystemAlbum,
                    subtitle: _l10n.audioSeparationChooseDeviceVideoSubtitle,
                    color: Colors.blue,
                    onTap: () {
                      Navigator.pop(ctx);
                      _pickVideoFile();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pick from video library - shows folder-navigable video album picker.
  Future<void> _pickFromVideoLibrary() async {
    try {
      final results = await showAppVideoPickerDialog(
        context,
        multiSelect: true,
      );
      if (results == null || results.isEmpty || !mounted) return;

      final newVideos = <SelectedVideo>[];
      for (final result in results) {
        newVideos.add(
          SelectedVideo(
            bytes: result.bytes,
            name: result.record.name,
            format: result.record.format,
          ),
        );
      }

      setState(() {
        _selectedVideos.addAll(newVideos);
        _hasError = false;
        _errorMessage = '';
        _success = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _l10n.audioSeparationChooseVideoFailure(e.toString()),
            ),
          ),
        );
      }
    }
  }

  Widget _buildEngineWarning(ColorScheme cs) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                  _l10n.audioSeparationEngineMissing,
                  style: TextStyle(fontSize: 12, color: Colors.orange[800]),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text(
              _l10n.audioSeparationEngineMissingHelp,
              style: TextStyle(fontSize: 11, color: Colors.orange[600]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(ColorScheme cs) {
    if (_selectedVideos.isEmpty) {
      return _buildEmptyState(cs);
    }

    return _buildVideoList(cs);
  }

  Widget _buildEmptyState(ColorScheme cs) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.video_file_outlined,
            size: 64,
            color: cs.onSurfaceVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Text(
            _l10n.audioSeparationNoVideoSelected,
            style: TextStyle(
              fontSize: 16,
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _l10n.audioSeparationSupportedFormatsHint,
            style: TextStyle(
              fontSize: 13,
              color: cs.onSurfaceVariant.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoList(ColorScheme cs) {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _selectedVideos.length,
      itemBuilder: (context, index) {
        final video = _selectedVideos[index];
        return Card(
          key: ValueKey('video_${video.name}_$index'),
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant, width: 0.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.videocam, color: cs.primary, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedText(
                        video.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${video.format.toUpperCase()}  |  ${formatFileSize(video.bytes.length)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_isProcessing)
                  IconButton(
                    icon: Icon(
                      Icons.close,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                    onPressed: () => _removeVideo(index),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildErrorBanner(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: cs.errorContainer,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.error_outline,
              color: cs.onErrorContainer,
              size: 18,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage,
              style: TextStyle(color: cs.onErrorContainer, fontSize: 13),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: cs.onErrorContainer, size: 18),
            onPressed: () => setState(() {
              _hasError = false;
              _errorMessage = '';
            }),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessBanner(ColorScheme cs) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: cs.primaryContainer.withValues(alpha: 0.5),
      child: Row(
        children: [
          Icon(Icons.check_circle, color: cs.primary, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _l10n.audioSeparationSuccess,
              style: TextStyle(color: cs.onPrimaryContainer, fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: _goToAudioLibrary,
            child: ConstrainedText(
              _l10n.audioSeparationView,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, color: cs.onPrimaryContainer, size: 18),
            onPressed: () => setState(() => _success = false),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(ColorScheme cs) {
    return SafeArea(
      top: false,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border(top: BorderSide(color: cs.outlineVariant, width: 0.5)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Save-to folder selector (above start button)
            _buildSaveToSelector(),
            if (_selectedVideos.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 4),
                child: Row(
                  children: [
                    Icon(Icons.videocam, size: 14, color: cs.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Flexible(
                      child: ConstrainedText(
                        _l10n.audioSeparationSelectedVideoCount(
                          _selectedVideos.length,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _selectedVideos.isEmpty || _isProcessing
                    ? null
                    : _startSeparation,
                icon: _isProcessing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.audio_file, size: 20),
                label: ConstrainedText(
                  _isProcessing
                      ? _l10n.audioSeparationExtracting
                      : _l10n.audioSeparationExtractAudio,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================================================================
  // Save-to Folder Selector
  // ==================================================================

  Widget _buildSaveToSelector() {
    return SaveToFolderSelector(
      label: _l10n.audioSeparationSaveTo,
      folder: _saveFolder.isEmpty ? _l10n.rootFolder : _saveFolder,
      onTap: _pickSaveFolder,
    );
  }

  Future<void> _pickSaveFolder() async {
    final folders = await FileManifest.getAllFolders();
    if (!mounted) return;
    final result = await FolderPickerDialog.show(
      context,
      currentFolder: _saveFolder,
      availableFolders: folders,
      title: _l10n.audioSeparationChooseSaveFolder,
      onCreateFolder: (name) async {
        await FileManifest.addFolder(name);
        return null;
      },
      onRefreshFolders: () async => FileManifest.getAllFolders(),
    );
    if (result != null && mounted) {
      setState(() => _saveFolder = result);
    }
  }

  // ==================================================================
  // Video Source Methods
  // ==================================================================

  Future<void> _pickVideoFile() async {
    try {
      // 移动端打开应用内相册选择器，
      // 桌面端打开文件选择器并定位到系统"视频"目录
      final pickedFiles = await pickGalleryMedia(
        GalleryMediaKind.video,
        context: context,
      );
      if (!mounted || pickedFiles.isEmpty) return;

      final newVideos = await readPickedVideoFiles(
        pickedFiles,
        isMounted: () => mounted,
      );
      if (newVideos == null) return;

      if (newVideos.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_l10n.audioSeparationCannotReadVideoFile)),
          );
        }
        return;
      }

      setState(() {
        _selectedVideos.addAll(newVideos);
        _hasError = false;
        _errorMessage = '';
        _success = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _l10n.audioSeparationChooseVideoFileFailure(e.toString()),
            ),
          ),
        );
      }
    }
  }

  void _clearAll() {
    setState(() {
      _selectedVideos.clear();
      _hasError = false;
      _errorMessage = '';
      _success = false;
    });
  }

  void _removeVideo(int index) {
    if (index < 0 || index >= _selectedVideos.length) return;
    setState(() {
      _selectedVideos.removeAt(index);
    });
  }

  // ==================================================================
  // Audio Extraction
  // ==================================================================

  Future<void> _startSeparation() async {
    if (_selectedVideos.isEmpty) return;
    if (_isProcessing) return; // already started — guard against double-tap

    final unsupportedFormats = _selectedVideos
        .where((video) => !_engine.canHandleVideoFormat(video.format))
        .map(
          (video) => video.format.trim().isEmpty
              ? _l10n.audioSeparationUnknownFormat
              : video.format.trim().toUpperCase(),
        )
        .toSet();
    if (unsupportedFormats.isNotEmpty) {
      setState(() {
        _hasError = true;
        _errorMessage = _l10n.audioSeparationUnsupportedFormats(
          unsupportedFormats.join(', '),
        );
      });
      return;
    }

    if (!_engineAvailable) {
      setState(() {
        _hasError = true;
        _errorMessage = _l10n.audioSeparationEngineUnavailable;
      });
      return;
    }

    // Guard against double-tap: disable the button immediately.
    if (mounted) {
      setState(() {
        _isProcessing = true;
      });
    }

    // Capture everything the processing pipeline needs BEFORE pop.
    // After the widget is disposed, `ref` and `_saveFolder` are invalid.
    final videosToProcess = List<SelectedVideo>.from(_selectedVideos);
    final bgNotifier = ref.read(backgroundTasksProvider.notifier);
    final saveFolder = _saveFolder;
    final errorPrefix = _l10n.audioSeparationTaskFailurePrefix;
    final route = ModalRoute.of(context);

    // Pop IMMEDIATELY — schedule the route transition now.
    if (mounted) {
      Navigator.pop(context);
    }

    // Wait for the pop animation to finish BEFORE starting any
    // processing.  addTask / updateStep / completeTask trigger
    // Riverpod state updates that cascade to home-page watchers;
    // if those rebuilds happen during the pop animation they
    // compete with the transition frames and freeze it mid-flight.
    // Start tracking folder changes now, but defer all task updates.
    unawaited(
      _runAudioSeparation(
        transition: waitForPopAnimation(route),
        videos: videosToProcess,
        bgNotifier: bgNotifier,
        saveFolder: saveFolder,
        errorPrefix: errorPrefix,
      ),
    );
  }

  void _goToAudioLibrary() {
    // Navigate to TtsPage (audio library) and pop the separation page
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const TtsPage()),
    );
  }
}
