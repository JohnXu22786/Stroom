import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/widgets.dart' show Locale;
import 'package:path/path.dart' as p;

import '../../services/storage_service.dart';
import '../../services/directory_mode.dart';
import '../../utils/retry_helper.dart';

import 'package:dio/dio.dart';

import '../../providers/locale_provider.dart';
import '../config/default_rules.dart';
import '../models/catcatch_task.dart';
import '../models/media_resource.dart';
import 'sniffing_engine.dart';
import 'm3u8_parser.dart';
import 'playlist_merged_extensions.dart';
import 'webview_sniffer.dart';
import 'mpd_parser.dart';
import 'dart_cat_catch_sniffer.dart';
import 'download_manager.dart';
import 'ffmpeg_converter.dart';
import 'executor_utils.dart';
import 'executor_media.dart';
import 'executor_save.dart';

List<MediaResource> playlistSegmentsForSelection(
  MediaResource playlist,
  List<MediaResource> detectedMedia,
) {
  return detectedMedia.where((resource) {
    if (resource.isPlaylist || resource.initiator != playlist.url) return false;
    if (playlist.isMPD && playlist.groupId != null) {
      return resource.groupId == playlist.groupId;
    }
    return true;
  }).toList();
}

String playlistMergedFileExtensionForSelection(
  MediaResource playlist,
  List<MediaResource> segmentResources,
  Map<String, String> taskMetadata,
) {
  final knownExtension = PlaylistMergedExtensions.forPlaylist(
    taskMetadata,
    playlist.url,
  );
  if (knownExtension != null) return knownExtension;

  final mimeType = playlist.mimeType?.toLowerCase().split(';').first;
  if (mimeType == 'video/mp4' || mimeType == 'audio/mp4') return 'mp4';
  if (mimeType == 'video/webm' || mimeType == 'audio/webm') return 'webm';
  if (playlist.isMPD &&
      segmentResources.any(
        (resource) => const {'m4s', 'mp4'}.contains(resource.ext.toLowerCase()),
      )) {
    return 'mp4';
  }
  return 'ts';
}

class TaskExecutor {
  TaskExecutor._();

  /// 执行完整流程
  static Future<String?> executeTask({
    required CatCatchTask task,
    required void Function(CatCatchTask updated) onUpdate,
    CancelToken? cancelToken,
    CatCatchTask? Function()? currentTask,
    Dio Function()? playlistDioFactory,
    Locale? locale,
  }) async {
    return _executeSteps(
      task: task,
      startFromIndex: 0,
      onUpdate: onUpdate,
      cancelToken: cancelToken,
      currentTask: currentTask,
      playlistDioFactory: playlistDioFactory,
      locale: locale,
    );
  }

  /// 从指定步骤重试
  static Future<String?> retryFromStep({
    required CatCatchTask task,
    required StepType fromStep,
    required void Function(CatCatchTask updated) onUpdate,
    CancelToken? cancelToken,
    CatCatchTask? Function()? currentTask,
    Dio Function()? playlistDioFactory,
    Locale? locale,
  }) async {
    try {
      var stepIndex = StepType.values.indexOf(fromStep);
      if (stepIndex < 0) throw ArgumentError('Unknown step type: $fromStep');
      // Conversion retries can happen after a restart, when the download step
      // is complete but its local path was not persisted. Re-run that step.
      if (fromStep == StepType.converting &&
          (task.downloadedFilePath == null ||
              task.downloadedFilePath!.isEmpty)) {
        stepIndex = StepType.values.indexOf(StepType.downloading);
      }
      final newSteps = List<StepStatus>.from(task.steps);
      for (int i = stepIndex; i < newSteps.length; i++) {
        newSteps[i] = StepStatus.pending(newSteps[i].type);
      }
      final updatedTask = task.copyWith(
        status: TaskStatus.running,
        steps: newSteps,
        progress: stepIndex > 0
            ? ((stepIndex * 100 ~/ StepType.values.length).clamp(0, 100))
            : 0,
        clearError: true,
      );
      onUpdate(updatedTask);
      return await _executeSteps(
        task: updatedTask,
        startFromIndex: stepIndex,
        onUpdate: onUpdate,
        cancelToken: cancelToken,
        currentTask: currentTask,
        playlistDioFactory: playlistDioFactory,
        locale: locale,
      );
    } catch (e) {
      if (e is UnsupportedError) {
        throw Exception(
            appLocalizationsForLocale(locale).catCatchLoginRequired);
      }
      rethrow;
    }
  }

  /// 从指定索引执行步骤
  static Future<String?> _executeSteps({
    required CatCatchTask task,
    required int startFromIndex,
    required void Function(CatCatchTask updated) onUpdate,
    CancelToken? cancelToken,
    CatCatchTask? Function()? currentTask,
    Dio Function()? playlistDioFactory,
    Locale? locale,
  }) async {
    return _executeStepsInternal(
      task: task,
      startFromIndex: startFromIndex,
      onUpdate: onUpdate,
      cancelToken: cancelToken,
      currentTask: currentTask,
      playlistDioFactory: playlistDioFactory,
      locale: locale,
    );
  }

  /// 从指定索引执行步骤 (internal)
  static Future<String?> _executeStepsInternal({
    required CatCatchTask task,
    required int startFromIndex,
    required void Function(CatCatchTask updated) onUpdate,
    CancelToken? cancelToken,
    CatCatchTask? Function()? currentTask,
    Dio Function()? playlistDioFactory,
    Locale? locale,
  }) async {
    final steps = List<StepStatus>.from(task.steps);
    ensureExecutorSteps(steps);
    String? downloadedFilePath = task.downloadedFilePath;
    String? outputVersion;
    List<MediaResource> detectedMedia = List.from(task.detectedMedia);
    MediaResource? selectedMedia = task.selectedMedia;
    var retryPlaylistValidated =
        startFromIndex <= StepType.values.indexOf(StepType.parsingPlaylist);
    String? taskError;
    String? finish(String? downloadedFilePath) {
      if (cancelToken?.isCancelled ?? false) return null;
      markAllExecutorStepsDone(steps);
      onUpdate(task.copyWith(
          steps: steps,
          status: TaskStatus.completed,
          progress: 100,
          completedAt: DateTime.now(),
          selectedMedia: selectedMedia,
          downloadedFilePath: downloadedFilePath,
          outputVersion: outputVersion,
          clearRuntimeBrowserCookieHeader: true));
      return downloadedFilePath;
    }

    try {
      for (int i = startFromIndex; i < steps.length; i++) {
        if (cancelToken?.isCancelled ?? false) return null;
        final stepType = steps[i].type;
        if (steps[i].completed || steps[i].skipped) continue;
        markExecutorStep(steps, i, running: true);
        if (!retryPlaylistValidated) {
          final validationMedia = selectedMedia ??
              (stepType == StepType.downloading ||
                      stepType == StepType.converting ||
                      stepType == StepType.saving
                  ? (detectedMedia.isNotEmpty ? detectedMedia.first : null)
                  : null);
          if (validationMedia != null) {
            await _rejectEncryptedPlaylistOnRetry(
              task: task,
              selectedMedia: validationMedia,
              detectedMedia: detectedMedia,
              cancelToken: cancelToken,
              playlistDioFactory: playlistDioFactory,
            );
            retryPlaylistValidated = true;
          }
        }
        switch (stepType) {
          case StepType.fetching:
            onUpdate(task.copyWith(steps: steps, status: TaskStatus.running));
            final (
              detectedResources,
              fetchedPageTitle,
            ) = await _executeFetchAndAnalyze(
              task: task,
              steps: steps,
              onUpdate: onUpdate,
              cancelToken: cancelToken,
              locale: locale,
            );
            detectedMedia = detectedResources;
            // Update local task with page title so downstream steps can use it
            if (fetchedPageTitle != null &&
                fetchedPageTitle.isNotEmpty &&
                fetchedPageTitle != task.title) {
              task = task.copyWith(
                title: fetchedPageTitle,
                metadata: {...task.metadata, 'pageTitle': fetchedPageTitle},
              );
            }
            break;
          case StepType.analyzing:
            markExecutorStep(steps, i, done: true);
            onUpdate(task.copyWith(steps: steps));
            break;
          case StepType.parsingPlaylist:
            final result = await _executeParsePlaylist(
              task: task,
              steps: steps,
              media: detectedMedia,
              cancelToken: cancelToken,
              playlistDioFactory: playlistDioFactory,
            );
            if (result != null) {
              detectedMedia = result.media;
              if (result.mergedExtensions.isNotEmpty) {
                task = task.copyWith(
                  metadata: {
                    ...task.metadata,
                    PlaylistMergedExtensions.metadataKey:
                        PlaylistMergedExtensions.encode(
                      result.mergedExtensions,
                    ),
                  },
                );
              }
            }
            onUpdate(task.copyWith(steps: steps, detectedMedia: detectedMedia));
            break;
          case StepType.filtering:
            final beforeCount = detectedMedia.length;
            final filtered = SniffingEngine.filterByDuration(
              detectedMedia,
              task.expectedDurationSec,
              toleranceSec: DefaultRules.durationToleranceSeconds,
            );
            // 检测音视频分轨并标记
            final withSplitTrack = detectSplitTracks(filtered);
            final detail = buildDurationFilterDetail(
              beforeCount,
              withSplitTrack.length,
              task.expectedDurationSec,
            );
            markExecutorStep(steps, i, done: true, detail: detail);
            onUpdate(
              task.copyWith(
                steps: steps,
                detectedMedia: withSplitTrack,
                progress: calcExecutorProgress(steps),
              ),
            );
            detectedMedia = withSplitTrack;
            break;
          case StepType.userSelecting:
            if (selectedMedia == null &&
                detectedMedia.isNotEmpty &&
                (detectedMedia.length > 1 ||
                    task.metadata['deferSingleResourceSelection'] == 'true')) {
              final detail = '共${detectedMedia.length}个资源，请用户选择';
              onUpdate(
                task.copyWith(
                  steps: steps.map((s) {
                    if (s.type == StepType.userSelecting) {
                      return s.copyWith(detail: detail);
                    }
                    return s;
                  }).toList(),
                  status: TaskStatus.running,
                  detectedMedia: detectedMedia,
                  progress: calcExecutorProgress(steps),
                ),
              );
              return null;
            }
            selectedMedia ??=
                detectedMedia.isNotEmpty ? detectedMedia.first : null;
            if (selectedMedia == null) {
              throw Exception(
                appLocalizationsForLocale(locale).catCatchNoUsableMedia,
              );
            }
            final autoDetail =
                detectedMedia.length == 1 ? '剩余1个结果，自动进入下载' : '自动选择第1个结果，进入下载';
            markExecutorStep(steps, i, done: true, detail: autoDetail);
            onUpdate(
              task.copyWith(
                steps: steps,
                selectedMedia: selectedMedia,
                progress: calcExecutorProgress(steps),
              ),
            );
            break;
          case StepType.downloading:
            // 检查服务器是否支持断点续传
            if (task.metadata['resumeSupported'] == null &&
                selectedMedia != null) {
              final resumeCookieHeader =
                  task.browserCookieHeaderForUrl(selectedMedia.url);
              final supportsResume =
                  await DownloadManager.checkServerResumeSupport(
                selectedMedia.url,
                headers: DefaultRules.buildBrowserHeaders(
                  referer: selectedMedia.initiator,
                  extraHeaders: resumeCookieHeader == null
                      ? null
                      : {'Cookie': resumeCookieHeader},
                ),
              );
              onUpdate(
                task.copyWith(
                  metadata: {
                    ...task.metadata,
                    'resumeSupported': supportsResume ? 'true' : 'false',
                  },
                ),
              );
            }
            downloadedFilePath = await _executeDownload(
              task: task,
              steps: steps,
              media: selectedMedia ??
                  (detectedMedia.isNotEmpty ? detectedMedia.first : null),
              detectedMedia: detectedMedia,
              onUpdate: onUpdate,
              cancelToken: cancelToken,
              locale: locale,
            );
            break;
          case StepType.converting:
            // A restarted task may retain a completed download step without
            // its path, or the temp file may have been cleaned up. Re-download.
            if (downloadedFilePath == null ||
                downloadedFilePath.isEmpty ||
                !File(downloadedFilePath).existsSync()) {
              debugPrint('[TaskExecutor] 下载文件不存在，重新下载: $downloadedFilePath');
              downloadedFilePath = await _executeDownload(
                task: task,
                steps: steps,
                media: selectedMedia ??
                    (detectedMedia.isNotEmpty ? detectedMedia.first : null),
                detectedMedia: detectedMedia,
                onUpdate: onUpdate,
                cancelToken: cancelToken,
                locale: locale,
              );
              if (downloadedFilePath == null || downloadedFilePath.isEmpty) {
                throw Exception(
                  appLocalizationsForLocale(locale)
                      .catCatchRedownloadFileMissing,
                );
              }
              // 更新任务状态中的下载路径
              onUpdate(task.copyWith(downloadedFilePath: downloadedFilePath));
            }

            final localPath = downloadedFilePath;
            if (localPath == null || localPath.isEmpty) {
              throw Exception(
                appLocalizationsForLocale(locale).catCatchRedownloadPathEmpty,
              );
            }

            // Only formats that actually need MP4 conversion require
            // confirmation. A playlist may already have produced a playable
            // file, in which case its container must be preserved.
            final pendingConfirm = task.metadata['pendingConfirm'];
            if (pendingConfirm != 'done') {
              final ext =
                  p.extension(localPath).toLowerCase().replaceAll('.', '');
              if (isSpecialFormat(ext)) {
                onUpdate(
                  task.copyWith(
                    steps: steps,
                    downloadedFilePath: localPath,
                    metadata: {
                      ...task.metadata,
                      'pendingConfirm': 'special_format',
                      'pendingConfirmFormat': ext,
                    },
                  ),
                );
                return null;
              }
            }

            // 普通格式文件不需要转码/合并，直接跳过
            final skipExt =
                p.extension(localPath).toLowerCase().replaceAll('.', '');
            if (!isSpecialFormat(skipExt)) {
              markExecutorStep(
                steps,
                i,
                skipped: true,
                detail: '.$skipExt 格式无需转换，已跳过',
              );
              onUpdate(
                task.copyWith(
                  steps: steps,
                  progress: calcExecutorProgress(steps),
                ),
              );
              continue;
            }

            downloadedFilePath = await _executeConvert(
              task: task,
              steps: steps,
              inputPath: localPath,
              onUpdate: onUpdate,
              cancelToken: cancelToken,
              locale: locale,
            );
            break;
          case StepType.saving:
            return await DirectoryMode.publish(() async {
              final current = currentTask?.call();
              if (current != null) {
                task = task.copyWith(metadata: {
                  ...task.metadata,
                  for (final key in ['audioFolder', 'videoFolder'])
                    if (current.metadata[key] != null)
                      key: current.metadata[key]!,
                });
              }
              final savedPath = await executeSave(
                onVersion: (value) => outputVersion = value,
                currentTask: currentTask,
                task: task.copyWith(selectedMedia: selectedMedia),
                steps: steps,
                sourcePath: downloadedFilePath,
                onUpdate: onUpdate,
                cancelToken: cancelToken,
              );
              if (!kIsWeb) {
                task = task.copyWith(
                  metadata: {
                    ...task.metadata,
                    CatCatchTask.nativeRegisteredPathKey: savedPath,
                  },
                );
              }
              return finish(savedPath);
            });
        }
      }
      return finish(downloadedFilePath);
    } catch (e, s) {
      if (cancelToken?.isCancelled ?? false) return null;
      if (e is WebViewRecoveryRequiredException) {
        final metadata = {
          ...task.metadata,
          CatCatchTask.webViewRecoveryRequiredKey: 'true',
        };
        onUpdate(
          task.copyWith(
            status: TaskStatus.paused,
            steps: steps,
            detectedMedia: e.existingResources,
            title: e.pageTitle?.trim().isNotEmpty == true
                ? e.pageTitle!.trim()
                : task.title,
            metadata: metadata,
            clearError: true,
          ),
        );
        return null;
      }
      debugPrint('[TaskExecutor] Task failed: $e\n$s');
      // Format DioException with user-friendly Chinese message
      if (e is DioException) {
        taskError = formatDioError(e, locale: locale);
      } else {
        taskError = e.toString();
      }
      for (int i = startFromIndex; i < steps.length; i++) {
        if (steps[i].running) {
          markExecutorStep(steps, i, failed: true, error: taskError);
          break;
        }
      }
      onUpdate(
        task.copyWith(
          steps: steps,
          status: TaskStatus.failed,
          error: taskError,
          downloadedFilePath: downloadedFilePath,
          progress: calcExecutorProgress(steps),
          clearRuntimeBrowserCookieHeader: true,
        ),
      );
      return null;
    }
  }

  /// Step 0-1: 获取并分析
  /// 返回 (检测到的媒体资源列表, 网页标题)
  static Future<(List<MediaResource>, String?)> _executeFetchAndAnalyze({
    required CatCatchTask task,
    required List<StepStatus> steps,
    required void Function(CatCatchTask) onUpdate,
    CancelToken? cancelToken,
    Locale? locale,
  }) async {
    var capturedPageTitle = task.title;

    // -----------------------------------------------------------------------
    // Tier 1: Use DartCatCatchSniffer (pure Dart, stream-based, HTML regex)
    // This handles direct media URLs, playlists, and HTML page parsing.
    // -----------------------------------------------------------------------
    final dartSniffer = DartCatCatchSniffer();
    try {
      final headers = DefaultRules.buildBrowserHeaders(referer: task.url);

      final dartResult = await dartSniffer.sniff(
        task.url,
        headers: headers,
        cancelToken: cancelToken,
      );

      markExecutorStep(
        steps,
        0,
        running: true,
        progress: dartResult.resources.isNotEmpty ? 80 : 40,
      );
      onUpdate(task.copyWith(steps: steps, progress: 20));

      if (dartResult.resources.isNotEmpty) {
        // Dart sniffer found resources — use them directly
        var resources = dartResult.resources;

        // 主动探针：对可播放但缺少时长/分辨率信息的视频预先探测
        if (!(cancelToken?.isCancelled ?? false)) {
          resources = await probeMediaResources(
            resources,
            cancelToken: cancelToken,
          );
        }

        markExecutorStep(
          steps,
          0,
          done: true,
          detail: '获取到${resources.length}个媒体资源',
        );
        markExecutorStep(steps, 1, done: true);
        onUpdate(
          task.copyWith(
            steps: steps,
            detectedMedia: resources,
            progress: calcExecutorProgress(steps),
          ),
        );
        return (resources, capturedPageTitle);
      }

      // If Dart sniffer says needsWebViewFallback, skip Tier 2 and go directly
      // to WebView sniffing
      if (dartResult.needsWebViewFallback) {
        // On web, HeadlessInAppWebView opens a visible browser window.
        // Skip WebView sniffing and fail with a clear message instead.
        if (kIsWeb) {
          throw Exception(
            appLocalizationsForLocale(locale).catCatchWebBrowserRequired,
          );
        }
        debugPrint(
          '[TaskExecutor] DartCatCatchSniffer recommends WebView fallback',
        );
        return await _fallbackToWebView(
          task: task,
          steps: steps,
          onUpdate: onUpdate,
          cancelToken: cancelToken,
          capturedPageTitle: capturedPageTitle,
          existingResources: const [],
        );
      }
    } catch (e) {
      if (e is WebViewRecoveryRequiredException) rethrow;
      debugPrint('[TaskExecutor] DartCatCatchSniffer failed: $e');
      // On web, if direct HTTP sniffing fails, don't fall through to Tier 2/3
      // because WebView will open a visible browser window.
      if (kIsWeb) {
        rethrow;
      }
      // Non-fatal — fall through to Tier 2 (on non-web platforms)
    } finally {
      dartSniffer.dispose();
    }

    // -----------------------------------------------------------------------
    // Tier 2: Traditional SniffingEngine (existing behavior)
    // -----------------------------------------------------------------------
    markExecutorStep(steps, 0, running: true, progress: 10);
    onUpdate(task.copyWith(steps: steps, progress: 5));

    try {
      var resources = await SniffingEngine.analyzeUrl(
        task.url,
        cancelToken: cancelToken,
        onProgress: (step, progress) {
          markExecutorStep(steps, 0, running: true, progress: progress);
          onUpdate(
            task.copyWith(steps: steps, progress: (progress * 20 ~/ 100)),
          );
        },
      );

      // -------------------------------------------------------------------
      // Tier 3: WebView sniffing if direct sniffing found nothing useful
      // -------------------------------------------------------------------
      final needsWebView = resources.isEmpty ||
          (resources.length == 1 &&
              !SniffingEngine.isMediaExtension(resources.first.ext));
      if (needsWebView && !(cancelToken?.isCancelled ?? false)) {
        // On web, HeadlessInAppWebView opens a visible browser window.
        // Skip WebView sniffing and fail with a clear message instead.
        if (kIsWeb) {
          throw Exception(
            appLocalizationsForLocale(locale).catCatchWebBrowserRequired,
          );
        }
        var (webViewResources, pageTitle) = await _fallbackToWebView(
          task: task,
          steps: steps,
          onUpdate: onUpdate,
          cancelToken: cancelToken,
          capturedPageTitle: capturedPageTitle,
          existingResources: resources,
        );

        if (pageTitle != null && pageTitle.isNotEmpty) {
          capturedPageTitle = pageTitle;
        }
        resources = webViewResources;
      }

      // 主动探针：对可播放但缺少时长/分辨率信息的视频预先探测
      if (!(cancelToken?.isCancelled ?? false)) {
        resources = await probeMediaResources(
          resources,
          cancelToken: cancelToken,
        );
      }

      markExecutorStep(
        steps,
        0,
        done: true,
        detail: '获取到${resources.length}个媒体资源',
      );
      markExecutorStep(steps, 1, done: true);
      onUpdate(
        task.copyWith(
          steps: steps,
          detectedMedia: resources,
          progress: calcExecutorProgress(steps),
        ),
      );
      return (resources, capturedPageTitle);
    } catch (e) {
      debugPrint('[TaskExecutor] All sniffing tiers failed: $e');
      rethrow;
    }
  }

  /// Fallback to WebView-based sniffing (Tier 3).
  ///
  /// Launches a headless WebView to discover media resources that require
  /// JavaScript rendering.
  static Future<(List<MediaResource>, String?)> _fallbackToWebView({
    required CatCatchTask task,
    required List<StepStatus> steps,
    required void Function(CatCatchTask) onUpdate,
    CancelToken? cancelToken,
    required String capturedPageTitle,
    required List<MediaResource> existingResources,
  }) async {
    markExecutorStep(steps, 0, running: true, progress: 50);
    onUpdate(task.copyWith(steps: steps, progress: 20));

    debugPrint(
      '[TaskExecutor] Direct sniffing found only ${existingResources.length} resource(s), '
      'launching WebView background sniffer',
    );

    var resources = List<MediaResource>.from(existingResources);
    var pageTitle = capturedPageTitle;

    try {
      final attemptResult = await WebViewSniffer.runHeadlessRecoveryAttempts<
          (List<MediaResource>, String?)>(
        isCancelled: () => cancelToken?.isCancelled ?? false,
        runAttempt: (timeout) => WebViewSniffer.sniff(
          url: task.url,
          timeout: timeout,
          cancelToken: cancelToken,
          onProgress: (step, progress) {
            markExecutorStep(
              steps,
              0,
              running: true,
              progress: 50 + (progress ~/ 2),
            );
            onUpdate(
              task.copyWith(
                steps: steps,
                progress: 20 + (progress * 30 ~/ 100),
              ),
            );
          },
        ),
      );
      if (attemptResult == null) {
        if (cancelToken?.isCancelled ?? false) return (resources, pageTitle);
        throw WebViewRecoveryRequiredException(
          existingResources: resources,
          pageTitle: pageTitle,
        );
      }
      final (webViewResources, pTitle) = attemptResult;

      if (pTitle != null && pTitle.isNotEmpty) {
        pageTitle = pTitle;
      }

      // Merge results (dedup by URL)
      final existingUrls = resources.map((r) => r.url).toSet();
      for (final r in webViewResources) {
        if (!existingUrls.contains(r.url)) {
          resources = [...resources, r];
        }
      }

      debugPrint(
        '[TaskExecutor] WebView sniffer found ${webViewResources.length} resource(s), '
        'total after merge: ${resources.length}',
      );
    } catch (e) {
      if (e is WebViewRecoveryRequiredException) rethrow;
      debugPrint(
        '[TaskExecutor] WebView sniffing failed, continuing with direct results: $e',
      );
    }

    return (resources, pageTitle);
  }

  /// Step 2: 解析播放列表
  static Future<
          ({List<MediaResource> media, Map<String, String> mergedExtensions})?>
      _executeParsePlaylist({
    required CatCatchTask task,
    required List<StepStatus> steps,
    required List<MediaResource> media,
    CancelToken? cancelToken,
    Dio Function()? playlistDioFactory,
  }) async {
    final playlist = media.where((m) => m.isPlaylist).toList();
    if (playlist.isEmpty) {
      markExecutorStep(steps, 2, done: true);
      return null;
    }
    var parsedMedia = List<MediaResource>.from(media);
    final parsedM3u8Playlists = <({String url, bool hasInitializationMap})>[];
    var skippedEncryptedPlaylist = false;
    for (final pl in playlist) {
      final dio = playlistDioFactory?.call() ?? Dio();
      cancelToken?.whenCancel.then((_) {
        dio.close();
      });
      String content;
      try {
        final headers = <String, String>{
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        };
        if (pl.initiator != null) headers['Referer'] = pl.initiator!;
        final cookieHeader = task.browserCookieHeaderForUrl(pl.url);
        if (cookieHeader != null && cookieHeader.isNotEmpty) {
          headers['Cookie'] = cookieHeader;
        }
        final response = await dio.get(
          pl.url,
          options: Options(headers: headers),
        );
        content = response.data is String ? response.data as String : '';
      } finally {
        dio.close();
      }
      List<String> segments;
      List<M3U8PlaylistResource> playlistResources = [];
      List<MpdRepresentation>? dashRepresentations;
      var mediaSegmentCount = 0;
      if (pl.isM3U8) {
        late final ({
          List<String> resources,
          List<M3U8PlaylistResource> playlistResources,
          int mediaSegmentCount,
          bool hasInitializationMap,
        }) parsed;
        try {
          parsed = await M3U8Parser.parsePlaylistWithDetails(
            content,
            pl.url,
            headersForUrl: (url) {
              final headers = <String, String>{};
              if (pl.initiator != null) headers['Referer'] = pl.initiator!;
              final cookieHeader = task.browserCookieHeaderForUrl(url);
              if (cookieHeader != null && cookieHeader.isNotEmpty) {
                headers['Cookie'] = cookieHeader;
              }
              return headers;
            },
            cancellationSignal: cancelToken?.whenCancel.then<void>((_) {}),
          );
        } on UnsupportedError {
          skippedEncryptedPlaylist = true;
          parsedMedia.removeWhere(
            (resource) =>
                (resource.isPlaylist && resource.url == pl.url) ||
                (!resource.isPlaylist && resource.initiator == pl.url),
          );
          continue;
        }
        segments = parsed.resources;
        playlistResources = parsed.playlistResources;
        mediaSegmentCount = parsed.mediaSegmentCount;
        parsedM3u8Playlists.add((
          url: pl.url,
          hasInitializationMap: parsed.hasInitializationMap,
        ));
      } else if (pl.isMPD) {
        dashRepresentations = await MPDParser.parseRepresentations(
          content,
          pl.url,
          maxSegments: MPDParser.defaultMaxSegments,
        );
        segments = dashRepresentations
            .expand((representation) => representation.segments)
            .map((segment) => segment.url)
            .toList();
        mediaSegmentCount = segments.length;
      } else {
        continue;
      }
      final playlistSegmentUrls = segments.toSet();
      final existingUrls = <String>{};
      final enrichedMedia = <MediaResource>[];
      for (final resource in parsedMedia) {
        if (pl.isM3U8 && playlistSegmentUrls.contains(resource.url)) {
          continue;
        }
        if (pl.isMPD &&
            ((resource.isPlaylist && resource.url == pl.url) ||
                (!resource.isPlaylist &&
                    resource.initiator == pl.url &&
                    playlistSegmentUrls.contains(resource.url)))) {
          continue;
        }
        if (!existingUrls.add(resource.url)) continue;
        enrichedMedia.add(
          playlistSegmentUrls.contains(resource.url)
              ? resource.copyWith(initiator: pl.url, isPlayable: false)
              : resource,
        );
      }
      final selectedPlaylistResources =
          pl.isM3U8 ? playlistResources : <M3U8PlaylistResource>[];
      final segmentMedia = selectedPlaylistResources.map((resource) {
        final (name, ext) = SniffingEngine.parseFileName(resource.url);
        return MediaResource(
          url: resource.url,
          name: name,
          ext: ext.isEmpty ? 'ts' : ext,
          initiator: pl.url,
          isPlayable: false,
          isPlaylist: false,
          byteRangeStart: resource.rangeStart,
          byteRangeLength: resource.rangeLength,
        );
      }).toList();
      if (dashRepresentations != null) {
        for (var index = 0; index < dashRepresentations.length; index++) {
          final representation = dashRepresentations[index];
          final dimensions =
              representation.width != null && representation.height != null
                  ? '${representation.width}x${representation.height}'
                  : representation.id.isNotEmpty
                      ? representation.id
                      : 'representation-${index + 1}';
          final groupId =
              'dash:${Uri.encodeComponent(pl.url)}:${representation.key}';
          final (baseName, _) = SniffingEngine.parseFileName(pl.url);
          final totalDuration = representation.segments.fold<double>(
            0,
            (sum, segment) => sum + segment.duration,
          );
          enrichedMedia.add(
            MediaResource(
              url: pl.url,
              name: '${baseName}_$dimensions',
              ext: 'mpd',
              mimeType: representation.mimeType ?? 'application/dash+xml',
              initiator: pl.url,
              isPlayable: false,
              isPlaylist: true,
              duration: totalDuration > 0
                  ? Duration(seconds: totalDuration.round()).toString()
                  : null,
              groupId: groupId,
              width: representation.width,
              height: representation.height,
            ),
          );
          for (final segment in representation.segments) {
            final (name, ext) = SniffingEngine.parseFileName(segment.url);
            segmentMedia.add(
              MediaResource(
                url: segment.url,
                name: name,
                ext: ext.isEmpty ? 'ts' : ext,
                initiator: pl.url,
                isPlayable: false,
                isPlaylist: false,
                groupId: groupId,
              ),
            );
          }
        }
      }
      final totalCount = enrichedMedia.length + segmentMedia.length;
      markExecutorStep(
        steps,
        2,
        done: true,
        detail: '获取到$totalCount个资源（播放列表$mediaSegmentCount个分段）',
      );
      parsedMedia = [...enrichedMedia, ...segmentMedia];
    }
    if (skippedEncryptedPlaylist && parsedMedia.isEmpty) {
      throw UnsupportedError('Encrypted HLS playlists are not supported');
    }
    markExecutorStep(steps, 2, done: true);
    final mergedExtensions =
        PlaylistMergedExtensions.fromPlaylists(parsedM3u8Playlists);
    if (mergedExtensions.isEmpty && parsedMedia.length == media.length) {
      return null;
    }
    return (media: parsedMedia, mergedExtensions: mergedExtensions);
  }

  static Future<void> _rejectEncryptedPlaylistOnRetry({
    required CatCatchTask task,
    required MediaResource selectedMedia,
    required List<MediaResource> detectedMedia,
    CancelToken? cancelToken,
    Dio Function()? playlistDioFactory,
  }) async {
    final playlists = detectedMedia.where((resource) {
      if (!resource.isPlaylist || !resource.isM3U8) return false;
      return resource.url == selectedMedia.url ||
          resource.url == selectedMedia.initiator;
    }).toList();
    if (selectedMedia.isPlaylist &&
        selectedMedia.isM3U8 &&
        !playlists.any((playlist) => playlist.url == selectedMedia.url)) {
      playlists.add(selectedMedia);
    }
    for (final playlist in playlists) {
      Map<String, String> headersForUrl(String url) {
        final headers = <String, String>{
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        };
        if (playlist.initiator != null) {
          headers['Referer'] = playlist.initiator!;
        }
        final cookieHeader = task.browserCookieHeaderForUrl(url);
        if (cookieHeader != null && cookieHeader.isNotEmpty) {
          headers['Cookie'] = cookieHeader;
        }
        return headers;
      }

      final dio = playlistDioFactory?.call() ?? Dio();
      String content;
      try {
        final response = await dio.get(
          playlist.url,
          cancelToken: cancelToken,
          options: Options(
            headers: headersForUrl(playlist.url),
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 30),
          ),
        );
        if (response.data is! String ||
            (response.data as String).trim().isEmpty) {
          throw FormatException(
            'Unable to verify HLS playlist encryption from an empty response',
          );
        }
        content = response.data as String;
        final playlistContent =
            content.startsWith('\uFEFF') ? content.substring(1) : content;
        if (!playlistContent.trimLeft().startsWith('#EXTM3U')) {
          throw FormatException(
            'Unable to verify HLS playlist encryption from an invalid response',
          );
        }
      } finally {
        dio.close();
      }
      if (cancelToken?.isCancelled ?? false) return;
      await M3U8Parser.parsePlaylistWithDetails(
        content,
        playlist.url,
        headersForUrl: headersForUrl,
        cancellationSignal: cancelToken?.whenCancel.then<void>((_) {}),
      );
    }
  }

  static Future<String?> _executeDownload({
    required CatCatchTask task,
    required List<StepStatus> steps,
    required MediaResource? media,
    required List<MediaResource> detectedMedia,
    required void Function(CatCatchTask updated) onUpdate,
    CancelToken? cancelToken,
    Locale? locale,
  }) async {
    if (media == null) {
      throw Exception(appLocalizationsForLocale(locale).catCatchNoUsableMedia);
    }

    // Web 端无法绕过 CORS 下载，引导用户安装浏览器扩展
    if (kIsWeb) {
      throw Exception(webDownloadHint(locale: locale));
    }

    final referer = media.initiator;
    final cookieHeader = task.browserCookieHeaderForUrl(media.url);
    final browserHeaders = DefaultRules.buildBrowserHeaders(
      referer: referer,
      extraHeaders: cookieHeader == null ? null : {'Cookie': cookieHeader},
    );

    return RetryHelper.retry(
      fn: () async {
        final appDirPath = await AppStorage.directory;
        final downloadDir = p.join(appDirPath, 'catcatch', 'downloads');
        if (media.isPlaylist) {
          final segmentResources = playlistSegmentsForSelection(
            media,
            detectedMedia,
          );
          if (segmentResources.isEmpty) {
            throw Exception(
              appLocalizationsForLocale(locale).catCatchPlaylistNoSegments,
            );
          }
          final segments = segmentResources.map((m) => m.url).toList();
          final mergedExtension = playlistMergedFileExtensionForSelection(
            media,
            segmentResources,
            task.metadata,
          );
          final segmentRanges = segmentResources.map((m) {
            final start = m.byteRangeStart;
            final length = m.byteRangeLength;
            return start == null || length == null
                ? null
                : (start: start, length: length);
          }).toList();
          // 使用网页标题命名播放列表合并文件
          final playlistBaseName = p.basenameWithoutExtension(
            buildDownloadFileName(media, task.metadata),
          );
          final mergedPath = await DownloadManager.downloadSegmentsAndMerge(
            segmentUrls: segments,
            segmentRanges: segmentRanges,
            outputPath: p.join(
              downloadDir,
              '${playlistBaseName}_merged.$mergedExtension',
            ),
            headers: DefaultRules.buildBrowserHeaders(referer: referer),
            headersForUrl: (url) {
              final segmentCookieHeader = task.browserCookieHeaderForUrl(url);
              return DefaultRules.buildBrowserHeaders(
                referer: referer,
                extraHeaders: segmentCookieHeader == null
                    ? null
                    : {'Cookie': segmentCookieHeader},
              );
            },
            concurrency: DefaultRules.maxConcurrency,
            onProgress: (completed, total, progress) {
              markExecutorStep(steps, 5, running: true, progress: progress);
              onUpdate(
                task.copyWith(
                  steps: steps,
                  progress: calcExecutorProgress(steps),
                ),
              );
            },
            onBytes: (totalBytes) {
              // Byte-granularity signal — percent progress only moves at
              // segment boundaries, so a slow segment would otherwise
              // look stalled to the flow's stall detection.
              onUpdate(
                task.copyWith(steps: steps, downloadedBytes: totalBytes),
              );
            },
            cancelToken: cancelToken,
            taskId: task.id,
          );
          markExecutorStep(steps, 5, done: true);
          onUpdate(
            task.copyWith(steps: steps, progress: calcExecutorProgress(steps)),
          );
          return mergedPath;
        }
        final fileName = buildDownloadFileName(media, task.metadata);
        final tempDir = Directory(downloadDir);
        if (!await tempDir.exists()) await tempDir.create(recursive: true);
        final tempPath = p.join(
          downloadDir,
          '$fileName${DefaultRules.tempFileSuffix}',
        );

        final downloadedFilePath = await DownloadManager.downloadFile(
          url: media.url,
          saveDir: downloadDir,
          fileName: fileName,
          headers: browserHeaders,
          onProgress: (received, total) {
            final progress = total > 0 ? (received * 100 ~/ total) : 0;
            markExecutorStep(
              steps,
              5,
              running: true,
              progress: progress.clamp(0, 100),
            );
            onUpdate(
              task.copyWith(
                steps: steps,
                progress: calcExecutorProgress(steps),
                downloadedBytes: received,
              ),
            );
          },
          cancelToken: cancelToken,
          taskId: task.id,
          existingPath: tempPath,
        );
        markExecutorStep(steps, 5, done: true);
        onUpdate(
          task.copyWith(steps: steps, progress: calcExecutorProgress(steps)),
        );
        return downloadedFilePath;
      },
      maxRetries: 2,
      retryableCheck: (error) {
        if (cancelToken?.isCancelled ?? false) return false;
        return RetryHelper.isRetryableError(error);
      },
    );
  }

  /// Step 6: 转换
  static Future<String> _executeConvert({
    required CatCatchTask task,
    required List<StepStatus> steps,
    required String inputPath,
    required void Function(CatCatchTask) onUpdate,
    CancelToken? cancelToken,
    Locale? locale,
  }) async {
    // 防御性检查
    if (!File(inputPath).existsSync()) {
      throw FileSystemException(
        appLocalizationsForLocale(locale).catCatchDownloadedSourceMissing,
        inputPath,
      );
    }
    final appDirPath = await AppStorage.directory;
    final outputDir = p.join(appDirPath, 'catcatch', 'converted');
    final outputReservation = await reserveConvertedOutputPath(
      outputDir,
      inputPath,
    );
    final outputPath = outputReservation.outputPath;
    late final String result;
    try {
      result = await FFmpegConverter.convertToMp4(
        inputPath: inputPath,
        outputPath: outputPath,
        onProgress: (progress) {
          markExecutorStep(steps, 6, running: true, progress: progress);
          onUpdate(
            task.copyWith(steps: steps, progress: calcExecutorProgress(steps)),
          );
        },
        cancelToken: cancelToken,
      );
    } catch (_) {
      final reservedFile = File(outputPath);
      if (await reservedFile.exists()) await reservedFile.delete();
      rethrow;
    } finally {
      await outputReservation.release();
    }
    markExecutorStep(steps, 6, done: true);
    onUpdate(
      task.copyWith(steps: steps, progress: calcExecutorProgress(steps)),
    );
    return result;
  }
}
