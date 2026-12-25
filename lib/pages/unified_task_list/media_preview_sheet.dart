import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:uuid/uuid.dart';
import 'package:chewie/chewie.dart';
import 'package:stroom/widgets/modal_bottom_sheet_constraints.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../catcatch/config/default_rules.dart';
import '../../catcatch/models/media_resource.dart';
import '../../l10n/app_localizations.dart';

import '../../widgets/constrained_text.dart';

const _audioPreviewExtensions = {
  'oga',
  'mp3',
  'wav',
  'm4a',
  'aac',
  'wma',
  'opus',
  'weba',
};

const _videoPreviewExtensions = {'mp4', 'webm', 'ogg', 'mov', 'mkv', 'ogv'};
final _previewVideoPlayerOptions = VideoPlayerOptions(
  allowBackgroundPlayback: true,
);

/// Whether the preview flow treats this resource as audio.
bool isAudioPreviewResource(MediaResource resource) =>
    _audioPreviewExtensions.contains(previewExtensionForResource(resource));

String previewExtensionForResource(MediaResource resource) {
  final ext = resource.ext.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
  final mime = (resource.mimeType ?? '').split(';').first.trim().toLowerCase();
  if (mime == 'audio/ogg') return 'oga';
  if (mime == 'video/ogg') return 'ogg';
  if (mime == 'video/x-theora+ogg') return 'ogv';

  const supported = {..._videoPreviewExtensions, ..._audioPreviewExtensions};
  if (supported.contains(ext)) return ext;
  const mimeExtensions = {
    'video/mp4': 'mp4',
    'video/webm': 'webm',
    'video/ogg': 'ogg',
    'video/x-theora+ogg': 'ogv',
    'video/quicktime': 'mov',
    'video/x-matroska': 'mkv',
    'audio/mpeg': 'mp3',
    'audio/ogg': 'oga',
    'audio/wav': 'wav',
    'audio/x-wav': 'wav',
    'audio/mp4': 'm4a',
    'audio/x-m4a': 'm4a',
    'audio/aac': 'aac',
    'audio/x-ms-wma': 'wma',
    'audio/opus': 'opus',
    'audio/webm': 'weba',
  };
  return mimeExtensions[mime] ?? ext;
}

/// 显示媒体预览弹窗
Future<void> showMediaPreview(
  BuildContext context,
  MediaResource resource,
  String taskTitle,
) async {
  await showModalBottomSheet(
    context: context,
    constraints: modalBottomSheetWidthConstraints(context),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) =>
        MediaPreviewSheet(resource: resource, taskTitle: taskTitle),
  );
}

class MediaPreviewSheet extends ConsumerStatefulWidget {
  final MediaResource resource;
  final String taskTitle;
  @visibleForTesting
  final AudioPlayer Function()? audioPlayerFactory;
  @visibleForTesting
  final Future<void> Function(String url, File file)? downloadToFile;

  const MediaPreviewSheet({
    super.key,
    required this.resource,
    required this.taskTitle,
    this.audioPlayerFactory,
    this.downloadToFile,
  });

  @override
  ConsumerState<MediaPreviewSheet> createState() => _MediaPreviewSheetState();
}

class _MediaPreviewError {
  const _MediaPreviewError.unsupportedFormat()
      : kind = _MediaPreviewErrorKind.unsupportedFormat,
        detail = null;

  const _MediaPreviewError.loadFailed(String error)
      : kind = _MediaPreviewErrorKind.loadFailed,
        detail = error;

  const _MediaPreviewError.playbackFailed(String error)
      : kind = _MediaPreviewErrorKind.playbackFailed,
        detail = error;

  final _MediaPreviewErrorKind kind;
  final String? detail;

  String localizedMessage(AppLocalizations strings) => switch (kind) {
        _MediaPreviewErrorKind.unsupportedFormat =>
          strings.unifiedTaskFormatUnsupported,
        _MediaPreviewErrorKind.loadFailed =>
          strings.unifiedTaskLoadFailed(detail!),
        _MediaPreviewErrorKind.playbackFailed =>
          strings.unifiedTaskPlaybackFailed(
            detail!,
          ),
      };
}

enum _MediaPreviewErrorKind { unsupportedFormat, loadFailed, playbackFailed }

class _MediaPreviewSheetState extends ConsumerState<MediaPreviewSheet>
    with WidgetsBindingObserver {
  VideoPlayerController? _videoPlayerController;
  ChewieController? _chewieController;
  bool _loading = true;
  _MediaPreviewError? _previewError;
  File? _tempFile;
  bool _downloadInProgress = false;
  bool _isAudioFormat = false;
  AudioPlayer? _audioPlayer;
  Future<void>? _videoInitialization;
  bool _videoInitializationFailed = false;
  bool _videoInitializationFailedBeforePlayerCreation = false;
  bool _wasVideoPlayingBeforePause = false;
  Future<void>? _videoPreviewDisposal;
  final List<StreamSubscription<dynamic>> _audioSubscriptions = [];
  bool _isAudioPlaying = false;
  Duration _audioPosition = Duration.zero;
  Duration _audioDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initPreview());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _videoPlayerController;
    if (controller == null || _videoInitializationFailed) return;

    if (state == AppLifecycleState.paused) {
      _wasVideoPlayingBeforePause = controller.value.isPlaying;
      if (_wasVideoPlayingBeforePause) unawaited(controller.pause());
    } else if (state == AppLifecycleState.resumed &&
        _wasVideoPlayingBeforePause) {
      _wasVideoPlayingBeforePause = false;
      unawaited(controller.play());
    }
  }

  Future<void> _initPreview() async {
    try {
      final resource = widget.resource;
      if (resource.isPlaylist && resource.isM3U8) {
        final headers = <String, String>{
          'User-Agent': DefaultRules.defaultHeaders['User-Agent']!,
          if (resource.initiator != null) 'Referer': resource.initiator!,
        };
        await _initializeVideoPreview(
          VideoPlayerController.networkUrl(
            Uri.parse(resource.url),
            httpHeaders: headers,
            videoPlayerOptions: _previewVideoPlayerOptions,
          ),
        );
        return;
      }

      final ext = previewExtensionForResource(resource);
      final isVideoFormat = _videoPreviewExtensions.contains(ext);
      final isAudioFormat = _audioPreviewExtensions.contains(ext);

      if (!isVideoFormat && !isAudioFormat) {
        setState(() {
          _loading = false;
          _previewError = const _MediaPreviewError.unsupportedFormat();
        });
        return;
      }

      _isAudioFormat = isAudioFormat;

      if (isAudioFormat) {
        await _initializeAudioPreview(resource);
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final safeName = widget.resource.name.replaceAll(
        RegExp(r'[^\w\-.]'),
        '_',
      );
      final downloadId = const Uuid().v4().replaceAll('-', '');
      _tempFile = File(
        p.join(tempDir.path, 'preview_${safeName}_$downloadId.$ext'),
      );

      _downloadInProgress = true;
      try {
        await (widget.downloadToFile ?? _downloadToFile)(
          widget.resource.url,
          _tempFile!,
        );
      } finally {
        _downloadInProgress = false;
        if (!mounted) await _deleteTempFile();
      }

      if (!mounted) return;

      if (isVideoFormat) {
        final controller = VideoPlayerController.file(
          _tempFile!,
          videoPlayerOptions: _previewVideoPlayerOptions,
        );
        await _initializeVideoPreview(controller);
      }
    } catch (e) {
      // Dispose controller to prevent resource leak on init failure
      await _disposeVideoPreview();
      _disposeAudioPlayer();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _previewError = _MediaPreviewError.loadFailed(e.toString());
      });
    }
  }

  Future<void> _initializeAudioPreview(MediaResource resource) async {
    final player = widget.audioPlayerFactory?.call() ?? AudioPlayer();
    _audioPlayer = player;

    _audioSubscriptions.add(
      player.positionStream.listen((position) {
        if (mounted) setState(() => _audioPosition = position);
      }, onError: _handleAudioError),
    );
    _audioSubscriptions.add(
      player.durationStream.listen((duration) {
        if (mounted && duration != null) {
          setState(() => _audioDuration = duration);
        }
      }, onError: _handleAudioError),
    );
    _audioSubscriptions.add(
      player.playerStateStream.listen((state) {
        if (mounted) setState(() => _isAudioPlaying = state.playing);
      }, onError: _handleAudioError),
    );
    _audioSubscriptions.add(
      player.processingStateStream.listen((state) {
        if (state == ProcessingState.completed && mounted) {
          unawaited(_rewindAudio(player));
        }
      }, onError: _handleAudioError),
    );
    _audioSubscriptions.add(
      player.errorStream.listen((error) => _handleAudioError(error)),
    );

    final headers = <String, String>{
      'User-Agent': DefaultRules.defaultHeaders['User-Agent']!,
      if (resource.initiator != null) 'Referer': resource.initiator!,
    };
    final duration = await player.setAudioSource(
      AudioSource.uri(Uri.parse(resource.url), headers: headers),
    );
    if (!mounted) return;
    setState(() {
      _audioDuration = duration ?? player.duration ?? Duration.zero;
      _loading = false;
    });
  }

  void _handleAudioError(Object error, [StackTrace? stackTrace]) {
    if (!mounted) return;
    _disposeAudioPlayer();
    setState(() {
      _loading = false;
      _previewError = _MediaPreviewError.playbackFailed(error.toString());
    });
  }

  Future<void> _rewindAudio(AudioPlayer player) async {
    try {
      await player.seek(Duration.zero);
      if (mounted) {
        setState(() {
          _isAudioPlaying = false;
          _audioPosition = Duration.zero;
        });
      }
    } catch (e) {
      _handleAudioError(e);
    }
  }

  Future<void> _seekAudio(Duration position) async {
    try {
      await _audioPlayer?.seek(position);
    } catch (e) {
      _handleAudioError(e);
    }
  }

  Future<void> _toggleAudioPlayback() async {
    final player = _audioPlayer;
    if (player == null) return;
    try {
      if (_isAudioPlaying) {
        await player.pause();
      } else {
        await player.play();
      }
    } catch (e) {
      _handleAudioError(e);
    }
  }

  void _disposeAudioPlayer() {
    for (final subscription in _audioSubscriptions) {
      unawaited(subscription.cancel());
    }
    _audioSubscriptions.clear();
    final player = _audioPlayer;
    _audioPlayer = null;
    if (player != null) unawaited(player.dispose());
  }

  Future<void> _initializeVideoPreview(VideoPlayerController controller) async {
    _videoPlayerController = controller;
    _videoInitializationFailed = false;
    _videoInitializationFailedBeforePlayerCreation = false;
    final initialization = controller.initialize();
    _videoInitialization = initialization;
    try {
      await initialization;
    } catch (_) {
      _videoInitializationFailed = true;
      _videoInitializationFailedBeforePlayerCreation =
          !_videoPlayerWasCreated(controller) &&
              controller.value.errorDescription == null;
      rethrow;
    } finally {
      _videoInitialization = null;
    }
    if (!mounted) return;
    _chewieController = ChewieController(
      videoPlayerController: controller,
      autoPlay: true,
      looping: false,
      showControls: true,
      materialProgressColors: ChewieProgressColors(
        playedColor: Colors.red,
        handleColor: Colors.red,
        backgroundColor: Colors.grey,
        bufferedColor: Colors.white24,
      ),
    );
    setState(() => _loading = false);
  }

  Future<void> _downloadToFile(String urlString, File file) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse(urlString);
      final request = await client.getUrl(uri);
      if (widget.resource.initiator != null) {
        request.headers.set('Referer', widget.resource.initiator!);
      }
      request.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      );

      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }

      await response.pipe(file.openWrite());
    } finally {
      client.close();
    }
  }

  Future<void> _deleteTempFile() async {
    try {
      final file = _tempFile;
      if (file != null && await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> _disposeVideoPreview() =>
      _videoPreviewDisposal ??= _disposeVideoPreviewAndFile();

  Future<void> _disposeVideoPreviewAndFile() async {
    _chewieController?.dispose();
    _chewieController = null;
    final controller = _videoPlayerController;
    var canDeleteTempFile = controller == null;
    if (controller != null) {
      final initialization = _videoInitialization;
      if (initialization != null) {
        await _waitForVideoPlayerCreationOrInitializationEnd(
          controller,
          initialization,
        );
      }

      if (_videoPlayerWasCreated(controller)) {
        try {
          await controller.dispose();
          canDeleteTempFile = true;
        } catch (_) {}
      } else if (_videoInitializationFailedBeforePlayerCreation ||
          controller.value.errorDescription == null) {
        // video_player leaves its creation completer unresolved when player
        // creation fails before a player ID or event subscription is assigned.
        // Its dispose waits on that completer; background playback also avoids
        // registering the plugin's lifecycle observer on this path.
        canDeleteTempFile = true;
      } else {
        // A platform can return no player ID and then report an event error.
        // Creation has settled, so disposal is safe and cancels its event
        // subscription even though there is no valid player ID.
        try {
          await controller.dispose();
          canDeleteTempFile = true;
        } catch (_) {}
      }
    }
    _videoPlayerController = null;
    if (canDeleteTempFile && !_downloadInProgress) await _deleteTempFile();
  }

  Future<void> _waitForVideoPlayerCreationOrInitializationEnd(
    VideoPlayerController controller,
    Future<void> initialization,
  ) async {
    var initializationEnded = false;
    unawaited(
      initialization.then<void>(
        (_) => initializationEnded = true,
        onError: (Object _, StackTrace _) => initializationEnded = true,
      ),
    );

    while (!_videoPlayerWasCreated(controller) && !initializationEnded) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    if (_videoPlayerWasCreated(controller)) {
      // VideoPlayerController exposes the ID before its initial display-sleep
      // platform call and event subscription are ready. Repeat that platform
      // call as a FIFO barrier so disposal cannot race subscription setup.
      // ignore: invalid_use_of_visible_for_testing_member
      final playerId = controller.playerId;
      try {
        await VideoPlayerPlatform.instance
            .setPreventsDisplaySleepDuringVideoPlayback(
          playerId,
          controller.value.preventsDisplaySleepDuringVideoPlayback,
        );
        await Future<void>.delayed(Duration.zero);
      } catch (_) {
        // Continue into controller.dispose; it still owns native cleanup.
      }
    }
  }

  bool _videoPlayerWasCreated(VideoPlayerController controller) {
    // The plugin has no public lifecycle signal for a failed create call.
    // Its testing-visible player ID is the only way to distinguish that path
    // from a controller with an open player that must be disposed first. FVP
    // can use negative IDs for players that report an open failure, so only
    // the plugin's exact uninitialized sentinel means creation is pending.
    // ignore: invalid_use_of_visible_for_testing_member
    return controller.playerId != VideoPlayerController.kUninitializedPlayerId;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeAudioPlayer();
    unawaited(_disposeVideoPreview());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final available = MediaQuery.sizeOf(context).height - bottomInset;
    final maxHeight =
        (available * (bottomInset > 0 ? .8 : .6)).clamp(0.0, 640.0);
    final header = Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        margin: const EdgeInsets.only(top: 12, bottom: 8),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.outlineVariant,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          const SizedBox(width: 48),
          Expanded(
            child: ConstrainedText(
              widget.taskTitle,
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
          SizedBox(
            width: 48,
            child: CloseButton(onPressed: () => Navigator.pop(context)),
          ),
        ]),
      ),
      const Divider(height: 1),
    ]);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
            top: false,
            child: LayoutBuilder(builder: (context, bounds) {
              final preview = _buildPreviewContent(context);
              // Keep both the controls and the player reachable with a keyboard
              // open or when the window is shorter than the preview itself.
              if (bounds.maxHeight <
                  160 + MediaQuery.textScalerOf(context).scale(24)) {
                return SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  header,
                  SizedBox(height: 200, child: preview),
                ]));
              }
              return Column(mainAxisSize: MainAxisSize.min, children: [
                header,
                Flexible(child: preview),
              ]);
            })),
      ),
    );
  }

  Widget _buildPreviewContent(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final strings = AppLocalizations.of(context)!;
    final previewError = _previewError;
    if (previewError != null) {
      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 64).clamp(0, double.infinity),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline,
                      size: 48, color: Colors.red.shade300),
                  const SizedBox(height: 16),
                  Text(
                    previewError.localizedMessage(strings),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_isAudioFormat) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.audio_file,
              size: 64,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.unifiedTaskAudioFile,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '${widget.resource.name}.${widget.resource.ext}',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            if (widget.resource.size != null) ...[
              const SizedBox(height: 4),
              Text(
                _formatSize(widget.resource.size),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
            const SizedBox(height: 20),
            Slider(
              value: _audioDuration.inMilliseconds > 0
                  ? (_audioPosition.inMilliseconds /
                          _audioDuration.inMilliseconds)
                      .clamp(0.0, 1.0)
                      .toDouble()
                  : 0.0,
              onChanged: _audioDuration > Duration.zero
                  ? (value) {
                      final position = Duration(
                        milliseconds:
                            (value * _audioDuration.inMilliseconds).round(),
                      );
                      _seekAudio(position);
                    }
                  : null,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_formatDuration(_audioPosition)),
                Text(_formatDuration(_audioDuration)),
              ],
            ),
            IconButton(
              tooltip: _isAudioPlaying
                  ? AppLocalizations.of(context)!.unifiedTaskPauseAudio
                  : AppLocalizations.of(context)!.unifiedTaskPlayAudio,
              iconSize: 48,
              onPressed: _toggleAudioPlayback,
              icon: Icon(
                _isAudioPlaying ? Icons.pause_circle : Icons.play_circle,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
      );
    }

    if (_chewieController != null) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Chewie(controller: _chewieController!),
      );
    }

    return Center(
      child: Text(AppLocalizations.of(context)!.unifiedTaskPreviewLoadFailed),
    );
  }

  String _formatSize(int? bytes) {
    if (bytes == null)
      return AppLocalizations.of(context)!.unifiedTaskUnknownSize;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}
