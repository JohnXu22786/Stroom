import 'dart:async';
import 'dart:io';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import '../widgets/island_feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/tts_state_provider.dart';
import '../services/storage_service.dart';
import '../utils/file_manifest.dart';
import '../utils/storage_file_publication.dart';

import '../widgets/constrained_text.dart';

/// Keeps paired recording controls together when they fit, and stacks them
/// when a narrow viewport cannot accommodate both buttons.
class RecordingActionGroup extends StatelessWidget {
  const RecordingActionGroup({required this.buttons, super.key});

  final List<RecordingActionButton> buttons;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final buttonWidth = availableWidth < 344
            ? (availableWidth < 272 ? availableWidth : 272.0)
            : 160.0;
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 24,
          runSpacing: 16,
          children: [
            for (final button in buttons) button.withWidth(buttonWidth),
          ],
        );
      },
    );
  }
}

/// A recording action button shared with narrow-screen QA captures.
class RecordingActionButton extends StatelessWidget {
  const RecordingActionButton({
    required this.onPressed,
    required this.icon,
    required this.label,
    required this.color,
    this.width = 160,
    this.isLoading = false,
    super.key,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final Color color;
  final double width;
  final bool isLoading;

  RecordingActionButton withWidth(double width) => RecordingActionButton(
        key: key,
        onPressed: onPressed,
        icon: icon,
        label: label,
        color: color,
        width: width,
        isLoading: isLoading,
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          elevation: 2,
        ),
        icon: isLoading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(icon, size: 22),
        label: ConstrainedText(
          label,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// 录音页面 - 使用 audio_waveforms 重构，带波形图与暂停/恢复功能
class AudioRecordingPage extends ConsumerStatefulWidget {
  const AudioRecordingPage({super.key});

  @override
  ConsumerState<AudioRecordingPage> createState() => _AudioRecordingPageState();
}

class _AudioRecordingPageState extends ConsumerState<AudioRecordingPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  final RecorderController _controller = RecorderController();
  bool _isInitialized = false;
  bool _isRecording = false;
  bool _isPaused = false;
  bool _isPermissionGranted = false;
  String? _recordedFilePath;
  String? _activeRecordingPath;
  bool _isRecoveredDraft = false;
  int _recordDurationSeconds = 0;
  bool _isSaving = false;
  bool _isStarting = false;
  bool _isStopping = false;
  StreamSubscription<RecorderState>? _stateSub;
  StreamSubscription<Duration>? _durationSub;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  Future<void> _initController() async {
    _isInitialized = true;

    // 监听录制器状态变化
    _stateSub = _controller.onRecorderStateChanged.listen(_onRecorderState);

    // 监听录音时长变化
    _durationSub = _controller.onCurrentDuration.listen((duration) {
      if (mounted) {
        setState(() {
          _recordDurationSeconds = duration.inSeconds;
        });
      }
    });

    await _restorePendingRecordingDraft();

    // 检查权限
    await _checkPermission();
    if (mounted) {
      setState(() {});
    }
  }

  static final _recordingDraftFileName = RegExp(
    r'^recording_\d+\.m4a$',
    caseSensitive: false,
  );

  Future<void> _restorePendingRecordingDraft() async {
    if (kIsWeb) return;
    try {
      final appDir = await AppStorage.directory;
      final candidatesByName = <String, File>{};
      for (final path in [appDir, p.join(appDir, 'audio_drafts')]) {
        final directory = Directory(path);
        if (!await directory.exists()) continue;
        await for (final entity in directory.list(followLinks: false)) {
          if (entity is! File ||
              !_recordingDraftFileName.hasMatch(p.basename(entity.path)) ||
              await entity.length() == 0) {
            continue;
          }
          final name = p.basename(entity.path);
          final existing = candidatesByName[name];
          if (existing == null ||
              (await entity.lastModified()).isAfter(
                await existing.lastModified(),
              )) {
            candidatesByName[name] = entity;
          }
        }
      }
      if (candidatesByName.isEmpty) return;

      int timestamp(File file) {
        final name = p.basenameWithoutExtension(file.path);
        return int.tryParse(name.substring('recording_'.length)) ?? 0;
      }

      final candidates = candidatesByName.values.toList()
        ..sort((a, b) => timestamp(b).compareTo(timestamp(a)));
      final draft = candidates.first;
      final draftSize = await draft.length();
      final durationEstimate = (draftSize * 8 / 128000).round();
      if (!mounted) return;
      setState(() {
        _recordedFilePath = draft.path;
        _recordDurationSeconds = durationEstimate;
        _isRecoveredDraft = true;
      });
    } catch (e) {
      debugPrint('[AudioRecordingPage] 恢复录音草稿失败: $e');
    }
  }

  void _onRecorderState(RecorderState state) {
    if (!mounted) return;
    setState(() {
      _isRecording = state.isRecording;
      _isPaused = state.isPaused;
      if (state.isStopped) {
        _isRecording = false;
        _isPaused = false;
      }
    });
  }

  Future<void> _checkPermission() async {
    if (kIsWeb) return;
    try {
      final granted = await _controller.checkPermission();
      if (mounted) {
        setState(() => _isPermissionGranted = granted);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isPermissionGranted = false);
      }
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _durationSub?.cancel();
    // RecorderController.dispose() 内部已经处理了停止录音和资源释放
    _controller.dispose();
    super.dispose();
  }

  Future<void> _startRecording() async {
    if (_isRecording || _isStarting) return;

    if (kIsWeb) {
      _showIslandFeedback(
        _l10n.audioRecordingBrowserUnsupportedShort,
        kind: IslandFeedbackKind.warning,
      );
      return;
    }

    setState(() => _isStarting = true);

    try {
      // 请求权限
      if (!_isPermissionGranted) {
        final granted = await _controller.checkPermission();
        if (!granted) {
          if (mounted) {
            _showIslandFeedback(
              _l10n.audioRecordingMicrophonePermissionRequired,
              kind: IslandFeedbackKind.warning,
            );
          }
          if (mounted) {
            setState(() => _isStarting = false);
          }
          return;
        }
        if (mounted) {
          setState(() => _isPermissionGranted = true);
        }
      }

      // 创建临时文件路径（.m4a = AAC 格式）
      final tempDir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final filePath = p.join(tempDir.path, 'recording_$timestamp.m4a');
      _activeRecordingPath = filePath;

      // 开始录音 - audio_waveforms 自动输出 AAC/M4A 格式
      // Android: AndroidEncoder.aacLc → .m4a
      // iOS: IosEncoder.kAudioFormatMPEG4AAC → .m4a
      await _controller.record(
        path: filePath,
        recorderSettings: const RecorderSettings(
          sampleRate: 44100,
          bitRate: 128000,
          androidEncoderSettings: AndroidEncoderSettings(
            androidEncoder: AndroidEncoder.aacLc,
          ),
          iosEncoderSettings: IosEncoderSetting(
            iosEncoder: IosEncoder.kAudioFormatMPEG4AAC,
          ),
        ),
      );

      if (mounted) {
        setState(() {
          _isRecording = true;
          _isPaused = false;
          _recordDurationSeconds = 0;
          _recordedFilePath = null;
          _isRecoveredDraft = false;
          _isStarting = false;
        });
      }
    } catch (e) {
      if (mounted) {
        _showIslandFeedback(
          _l10n.audioRecordingStartFailure(e.toString()),
          kind: IslandFeedbackKind.error,
        );
      }
      if (mounted) {
        setState(() => _isStarting = false);
      }
    }
  }

  Future<void> _pauseRecording() async {
    if (!_isRecording || _isPaused) return;
    try {
      await _controller.pause();
      // _onRecorderState 会自动更新 _isPaused
    } catch (e) {
      if (mounted) {
        _showIslandFeedback(
          _l10n.audioRecordingPauseFailure(e.toString()),
          kind: IslandFeedbackKind.error,
        );
      }
    }
  }

  Future<void> _resumeRecording() async {
    if (!_isPaused) return;
    try {
      // 暂停后调用 record() 恢复录音
      await _controller.record(path: _activeRecordingPath);
      // _onRecorderState 会自动更新 _isPaused
    } catch (e) {
      if (mounted) {
        _showIslandFeedback(
          _l10n.audioRecordingResumeFailure(e.toString()),
          kind: IslandFeedbackKind.error,
        );
      }
    }
  }

  Future<void> _stopRecording() async {
    if ((!_isRecording && !_isPaused) || _isStopping) return;

    setState(() => _isStopping = true);

    try {
      final path = await _controller.stop();
      if (mounted) {
        setState(() {
          _isRecording = false;
          _isPaused = false;
        });
        if (path != null && path.isNotEmpty) {
          _recordedFilePath = path;
          _activeRecordingPath = null;
          _isRecoveredDraft = false;
        } else {
          _showIslandFeedback(
            _l10n.audioRecordingInvalidFile,
            kind: IslandFeedbackKind.warning,
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRecording = false;
          _isPaused = false;
        });
        _showIslandFeedback(
          _l10n.audioRecordingStopFailure(e.toString()),
          kind: IslandFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isStopping = false);
      }
    }
  }

  Future<void> _saveRecording() async {
    if (_recordedFilePath == null || _isSaving) return;

    setState(() => _isSaving = true);

    try {
      final file = File(_recordedFilePath!);
      if (!await file.exists()) {
        if (mounted) {
          _showIslandFeedback(
            _l10n.audioRecordingFileNotFound,
            kind: IslandFeedbackKind.warning,
          );
        }
        return;
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        if (mounted) {
          _showIslandFeedback(
            _l10n.audioRecordingFileEmpty,
            kind: IslandFeedbackKind.warning,
          );
        }
        return;
      }

      // 计算 hash 并保存
      final hash = computeAudioHash(bytes);
      const format = 'm4a';
      final now = DateTime.now();
      final defaultName = '录音_${now.month}${now.day}_${now.hour}${now.minute}';
      final record = AudioRecord(
        name: defaultName,
        hash: hash,
        format: format,
        createdAt: now,
        size: bytes.length,
        folder: '',
        duration: _recordDurationSeconds,
      );
      await FileManifest.withStorageFileSaveLock(
        record.storageFileName,
        () async {
          await publishStorageFiles<void, AudioRecord>(
            publish: (writeFile) async {
              await writeFile(record.storageFileName, bytes);
              await FileManifest.addRecord(record);
            },
            loadRecords: FileManifest.loadRecordsStrict,
            isReferenced: (candidate, fileName) =>
                candidate.storageFileName == fileName,
            writeFile: FileManifest.writeFile,
            readFile: FileManifest.readFile,
            fileExists: FileManifest.fileExists,
            deleteFile: FileManifest.deleteFile,
          );
        },
      );

      // 删除临时文件
      try {
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}

      if (mounted) {
        // 刷新记录列表
        await ref.read(audioRecordsProvider.notifier).loadRecords();
        await ref.read(folderListProvider.notifier).loadFolders();
        if (!mounted) return;

        _showIslandFeedback(
          _l10n.audioRecordingSaved(defaultName),
          kind: IslandFeedbackKind.success,
        );

        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        _showIslandFeedback(
          _l10n.audioRecordingSaveFailure(e.toString()),
          kind: IslandFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  void _showIslandFeedback(
    String message, {
    required IslandFeedbackKind kind,
  }) {
    if (!mounted) return;
    StroomFeedback.showText(
      context,
      message,
      kind: kind,
    );
  }

  Future<void> _resetForReRecord() async {
    final discardedRecordingPath = _recordedFilePath;
    _controller.reset();
    setState(() {
      _recordedFilePath = null;
      _recordDurationSeconds = 0;
      _isRecoveredDraft = false;
    });
    if (discardedRecordingPath != null) {
      try {
        final recording = File(discardedRecordingPath);
        if (await recording.exists()) await recording.delete();
      } catch (e) {
        debugPrint('[AudioRecordingPage] 删除待保存录音失败: $e');
      }
    }
  }

  String _formatDuration(int seconds) {
    final mins = seconds ~/ 60;
    final secs = seconds % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          _l10n.audioRecordingTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
      ),
      body: Center(
        child: !_isInitialized
            ? const CircularProgressIndicator()
            : kIsWeb
                ? _buildWebNotice()
                : _buildRecordingUI(theme),
      ),
    );
  }

  Widget _buildWebNotice() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 64,
            color: Colors.orange[300],
          ),
          const SizedBox(height: 16),
          Text(
            _l10n.audioRecordingBrowserUnsupported,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            _l10n.audioRecordingUseApp,
            style: TextStyle(color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }

  Widget _buildRecordingUI(ThemeData theme) {
    // 录制中或已暂停 → 显示波形图和控制按钮
    // 录制完成但未保存 → 显示保存/重录
    // 初始状态 → 显示开始按钮
    final isIdle = !_isRecording && !_isPaused && _recordedFilePath == null;

    return SingleChildScrollView(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(height: 32),

          // 波形可视化区域 — 录制/暂停时显示实时波形
          if (_isRecording || _isPaused) ...[
            _buildWaveformArea(theme),
            const SizedBox(height: 24),
          ],

          // 录音时长显示
          Text(
            _recordedFilePath != null
                ? _formatDuration(_recordDurationSeconds)
                : (_isRecording || _isPaused
                    ? _formatDuration(_recordDurationSeconds)
                    : '00:00'),
            style: TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.w200,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: _isPaused
                  ? Colors.orange
                  : _isRecording
                      ? Colors.red
                      : null,
            ),
          ),
          const SizedBox(height: 8),
          if (_isRecoveredDraft) ...[
            Text(
              _l10n.audioRecordingDraftRecoveryHint,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
          ],

          // 录制/暂停状态标签
          if (_isRecording)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _l10n.audioRecordingRecording,
                style: TextStyle(color: Colors.red, fontSize: 13),
              ),
            ),
          if (_isPaused)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _l10n.audioRecordingPaused,
                style: TextStyle(color: Colors.orange, fontSize: 13),
              ),
            ),

          const SizedBox(height: 32),

          // 控制按钮
          if (isIdle) ...[
            // 初始状态：开始录音
            RecordingActionButton(
              onPressed: _isPermissionGranted ? _startRecording : null,
              icon: Icons.fiber_manual_record,
              label: _isStarting
                  ? _l10n.audioRecordingPreparing
                  : _l10n.audioRecordingStart,
              color: Colors.red,
              isLoading: _isStarting,
            ),
          ] else if (_isRecording) ...[
            // 录制中：暂停 + 停止
            RecordingActionGroup(
              buttons: [
                RecordingActionButton(
                  onPressed: _pauseRecording,
                  icon: Icons.pause_circle_filled,
                  label: _l10n.audioRecordingPause,
                  color: Colors.orange,
                ),
                RecordingActionButton(
                  onPressed: _stopRecording,
                  icon: Icons.stop,
                  label: _isStopping
                      ? _l10n.audioRecordingStopping
                      : _l10n.audioRecordingStop,
                  color: Colors.red,
                  isLoading: _isStopping,
                ),
              ],
            ),
          ] else if (_isPaused) ...[
            // 已暂停：恢复 + 停止
            RecordingActionGroup(
              buttons: [
                RecordingActionButton(
                  onPressed: _resumeRecording,
                  icon: Icons.play_circle_filled,
                  label: _l10n.audioRecordingResume,
                  color: Colors.green,
                ),
                RecordingActionButton(
                  onPressed: _stopRecording,
                  icon: Icons.stop,
                  label: _isStopping
                      ? _l10n.audioRecordingStopping
                      : _l10n.audioRecordingStop,
                  color: Colors.red,
                  isLoading: _isStopping,
                ),
              ],
            ),
          ] else if (_recordedFilePath != null) ...[
            // 录音完成：保存 + 重录
            RecordingActionGroup(
              buttons: [
                RecordingActionButton(
                  onPressed: _isSaving ? null : _saveRecording,
                  icon: Icons.save,
                  label: _isSaving
                      ? _l10n.audioRecordingSaving
                      : _l10n.audioRecordingSave,
                  color: theme.colorScheme.primary,
                  isLoading: _isSaving,
                ),
                RecordingActionButton(
                  onPressed: _isSaving ? null : _resetForReRecord,
                  icon: Icons.refresh,
                  label: _l10n.audioRecordingRecordAgain,
                  color: Colors.grey,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWaveformArea(ThemeData theme) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      ),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
      child: Column(
        children: [
          // 波形可视化 — audio_waveforms 内置控件
          // 录制时波形随音量实时跳动
          AudioWaveforms(
            size: const Size(double.infinity, 80),
            recorderController: _controller,
            waveStyle: WaveStyle(
              waveColor: _isPaused
                  ? Colors.orange.withValues(alpha: 0.6)
                  : Colors.red.withValues(alpha: 0.8),
              showMiddleLine: false,
              showTop: true,
              showBottom: true,
              spacing: 6.0,
              waveThickness: 3.0,
              waveCap: StrokeCap.round,
              extendWaveform: true,
              scaleFactor: 25.0,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: Colors.black.withValues(alpha: 0.05),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            margin: EdgeInsets.zero,
          ),
          const SizedBox(height: 4),
          // 波形提示文字
          Text(
            _isPaused
                ? _l10n.audioRecordingWaveformPaused
                : _l10n.audioRecordingWaveformLive,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}
