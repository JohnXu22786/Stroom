import 'dart:convert';
import 'dart:io' show Directory, File, Platform, Process;
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show
        defaultTargetPlatform,
        kIsWeb,
        TargetPlatform,
        debugPrint,
        visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/app_localizations.dart';
import '../services/startup_preferences.dart';
import '../services/operation_log.dart';
import '../services/notification_service.dart';
import '../startup/startup_update_recovery.dart';
import '../utils/app_version.dart';
import 'locale_provider.dart';
import 'update_provider_shared.dart';
export 'update_provider_shared.dart';

final updateProvider = StateNotifierProvider<UpdateNotifier, UpdateState>(
  (ref) => UpdateNotifier(
    localizations: () => appLocalizationsForLocale(ref.read(localeProvider)),
  ),
);

class UpdateState {
  final bool isChecking;
  final String? latestVersion;
  final String? releaseNotes;
  final String? downloadUrl;
  final String? error;
  final bool updateAvailable;

  // Download fields
  final bool isDownloading;
  final bool isVerifying;
  final double downloadProgress;
  final int downloadReceivedBytes;
  final int? downloadTotalBytes;
  final bool downloadInBackground;
  final bool downloadComplete;
  final String? downloadError;
  final String? downloadedFilePath;
  final String? updateAttemptId;

  // True while an explicit installer action is opening.
  final bool isInstalling;

  /// Whether the user accepts pre-release versions in update checks.
  /// When true, checks include pre-releases; when false, only stable releases.
  final bool acceptPreRelease;

  /// All available versions newer than the current installed version.
  /// Sorted descending (newest first). Null when no check has been performed
  /// or no updates are available.
  final List<AvailableUpdate>? availableVersions;

  /// Index of the currently selected version in [availableVersions].
  /// Defaults to 0 (newest version).
  final int selectedVersionIndex;

  const UpdateState({
    this.isChecking = false,
    this.latestVersion,
    this.releaseNotes,
    this.downloadUrl,
    this.error,
    this.updateAvailable = false,
    this.isDownloading = false,
    this.isVerifying = false,
    this.downloadProgress = 0.0,
    this.downloadReceivedBytes = 0,
    this.downloadTotalBytes,
    this.downloadInBackground = false,
    this.downloadComplete = false,
    this.downloadError,
    this.downloadedFilePath,
    this.updateAttemptId,
    this.isInstalling = false,
    this.acceptPreRelease = false,
    this.availableVersions,
    this.selectedVersionIndex = 0,
  });

  UpdateState copyWith({
    bool? isChecking,
    String? latestVersion,
    String? releaseNotes,
    String? downloadUrl,
    String? error,
    bool clearError = false,
    bool? updateAvailable,
    bool? isDownloading,
    bool? isVerifying,
    double? downloadProgress,
    int? downloadReceivedBytes,
    int? downloadTotalBytes,
    bool clearDownloadTotalBytes = false,
    bool? downloadInBackground,
    bool? downloadComplete,
    String? downloadError,
    bool clearDownloadError = false,
    String? downloadedFilePath,
    String? updateAttemptId,
    bool? isInstalling,
    bool? acceptPreRelease,
    List<AvailableUpdate>? availableVersions,
    int? selectedVersionIndex,
  }) {
    return UpdateState(
      isChecking: isChecking ?? this.isChecking,
      latestVersion: latestVersion ?? this.latestVersion,
      releaseNotes: releaseNotes ?? this.releaseNotes,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      error: clearError ? null : error ?? this.error,
      updateAvailable: updateAvailable ?? this.updateAvailable,
      isDownloading: isDownloading ?? this.isDownloading,
      isVerifying: isVerifying ?? this.isVerifying,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      downloadReceivedBytes:
          downloadReceivedBytes ?? this.downloadReceivedBytes,
      downloadTotalBytes: clearDownloadTotalBytes
          ? null
          : downloadTotalBytes ?? this.downloadTotalBytes,
      downloadInBackground: downloadInBackground ?? this.downloadInBackground,
      downloadComplete: downloadComplete ?? this.downloadComplete,
      downloadError:
          clearDownloadError ? null : downloadError ?? this.downloadError,
      downloadedFilePath: downloadedFilePath ?? this.downloadedFilePath,
      updateAttemptId: updateAttemptId ?? this.updateAttemptId,
      isInstalling: isInstalling ?? this.isInstalling,
      acceptPreRelease: acceptPreRelease ?? this.acceptPreRelease,
      availableVersions: availableVersions ?? this.availableVersions,
      selectedVersionIndex: selectedVersionIndex ?? this.selectedVersionIndex,
    );
  }
}

const String _kAllReleasesUrl =
    'https://api.github.com/repos/JohnXu22786/Stroom/releases?per_page=100';
const String _kSkippedVersionKey = 'update_skipped_version';
const String _kUpdateAvailableKey = 'update_available_data';
const String _kAcceptPreReleaseKey = 'update_accept_pre_release';
const String _kPendingUpdateRestartKey = 'pending_update_restart';
const String _kDownloadedFilePathKey = 'update_downloaded_file_path';
const String _kDownloadedAttemptIdKey = 'update_download_attempt_id';
const String _kDownloadedVersionKey = 'update_download_version';

/// In-memory flag that survives as long as the Dart isolate is alive.
/// Set to `true` right before the APK installer is launched on Android.
/// Checked by [Application]'s lifecycle listener to detect warm resume
/// after an APK update install.
///
/// Unlike the SharedPreferences flag ([_kPendingUpdateRestartKey]), this
/// flag IS cleared when the process is killed.  By comparing the two:
/// - In-memory set + SharedPref set = process survived install → warm resume
/// - In-memory clear + SharedPref set = process was killed → cold restart
bool _pendingRestartInMemory = false;

/// The SharedPreferences key used to persist the pending-update-restart flag.
///
/// Exported so that [main.dart] and [startup_app.dart] can check and clear
/// it during cold-start without importing the notifier.
String get pendingUpdateRestartKey => _kPendingUpdateRestartKey;

/// The SharedPreferences key used to persist the downloaded installer file
/// path for cleanup on next app startup.
String get downloadFilePathKey => _kDownloadedFilePathKey;

/// Returns `true` if a pending-update-restart flag was found in
/// SharedPreferences.  The caller should clear the flag after handling it.
///
/// This is used in two places:
/// 1. [StartupApp._runStartupSequence] — on cold start, checks and clears it.
/// 2. [Application] lifecycle listener — on warm resume from installer.
Future<bool> hasPendingUpdateRestart() async {
  return await StartupPreferences.getBool(_kPendingUpdateRestartKey) ?? false;
}

/// Clears the pending-update-restart flag from SharedPreferences.
///
/// Called after the flag has been handled on either cold start or warm resume.
Future<void> clearPendingUpdateRestart() async {
  await StartupPreferences.remove(_kPendingUpdateRestartKey);
}

/// Returns the current value of the in-memory pending-restart flag.
///
/// This flag is set to `true` right before the APK installer is launched
/// on Android, and cleared when the warm-resume handler fires or when the
/// process is killed.  The flag is exposed primarily for testing.
bool get isPendingRestartInMemory => _pendingRestartInMemory;

/// Sets the in-memory pending-restart flag.
///
/// Only intended for use in testing and by [_installOnAndroid].
void setPendingRestartInMemory(bool value) {
  _pendingRestartInMemory = value;
}

class UpdateNotifier extends StateNotifier<UpdateState> {
  final Dio _dio;
  final AppLocalizations Function() _localizations;
  CancelToken? _downloadCancelToken;
  String? _downloadTargetVersion;
  bool _recordStartupAttempt = true;

  UpdateNotifier({Dio? dio, AppLocalizations Function()? localizations})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
              ),
            ),
        _localizations =
            localizations ?? (() => appLocalizationsForLocale(null)),
        super(const UpdateState());

  /// Finds the download URL for the given [platformKey] from the release [assets].
  ///
  /// Matches by checking if the asset name contains the platform key (e.g., 'android',
  /// 'windows', 'macos', 'linux'). Returns the [browser_download_url] of the first match,
  /// or `null` if no asset matches.
  static String? findAssetDownloadUrl(
      List<dynamic> assets, String platformKey) {
    final key = platformKey.toLowerCase();
    String? installerUrl;
    String? fallbackUrl;

    for (final asset in assets) {
      // 防御：非 Map 资产条目（异常响应数据）跳过。
      if (asset is! Map) continue;
      final rawName = asset['name'];
      // 防御：字段值类型错误只跳过该资产，不拖垮整个 release。
      if (rawName is! String) continue;
      final name = rawName.toLowerCase();
      if (!name.contains(key)) continue;

      final url = asset['browser_download_url'];
      if (url is! String) continue;

      // 优先选择安装包 (.exe/.msi/.dmg)，其次才是压缩包
      if (name.endsWith('.exe') ||
          name.endsWith('.msi') ||
          name.endsWith('.dmg')) {
        installerUrl = url;
      } else {
        fallbackUrl ??= url;
      }
    }

    return installerUrl ?? fallbackUrl;
  }

  /// Determines the current platform and returns the matching download URL from [assets].
  ///
  /// On Web, returns `null` since updates are not supported.
  /// Falls back to `null` if no matching asset is found for the current platform.
  static String? getPlatformDownloadUrl(List<dynamic> assets) {
    if (kIsWeb) return null;

    final platformKey = currentPlatformKey;
    return platformKey == null
        ? null
        : findAssetDownloadUrl(assets, platformKey);
  }

  static String? get currentPlatformKey {
    if (kIsWeb) return null;
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'android';
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return null;
  }

  /// Finds the exact recorded source release without changing normal update
  /// selection or its cached pending-update state.
  Future<StartupRollbackCandidate?> findStartupRollbackCandidate(
      String sourceVersion) async {
    final platformKey = currentPlatformKey;
    if (platformKey == null ||
        // iOS requires an OS-managed app installation path; opening a local
        // IPA through the generic file handler cannot safely install it.
        defaultTargetPlatform == TargetPlatform.iOS ||
        !StartupUpdateAttempt.isExactVersion(sourceVersion)) {
      return null;
    }
    try {
      final response = await _dio.get(_kAllReleasesUrl);
      final releases = response.data;
      if (releases is! List) return null;
      return StartupRollbackCandidate.fromReleases(
        sourceVersion: sourceVersion,
        platformKey: platformKey,
        releases: releases,
      );
    } catch (error) {
      debugPrint(
          '[UpdateNotifier] Startup rollback release lookup failed: $error');
      return null;
    }
  }

  /// Attempts to load the persisted [acceptPreRelease] preference
  /// from SharedPreferences and applies it to the current state.
  Future<void> loadAcceptPreRelease() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getBool(_kAcceptPreReleaseKey) ?? false;
      state = state.copyWith(acceptPreRelease: value);
    } catch (_) {
      // Default to false on error
      state = state.copyWith(acceptPreRelease: false);
    }
  }

  /// Sets whether the user accepts pre-release versions in update checks.
  /// Persists the value to SharedPreferences.
  Future<void> setAcceptPreRelease(bool value) async {
    state = state.copyWith(acceptPreRelease: value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kAcceptPreReleaseKey, value);
    } catch (e) {
      debugPrint('setAcceptPreRelease failed: $e');
    }
  }

  /// Selects a version from [availableVersions] by index and updates
  /// the state to reflect the selected version's details.
  ///
  /// The [latestVersion], [releaseNotes], and [downloadUrl] fields are
  /// updated to match the selected [AvailableUpdate]. Does nothing if
  /// the index is out of range.
  void selectVersion(int index) {
    final versions = state.availableVersions;
    if (versions == null || index < 0 || index >= versions.length) return;
    final selected = versions[index];
    state = state.copyWith(
      selectedVersionIndex: index,
      latestVersion: selected.version,
      releaseNotes: selected.releaseNotes,
      downloadUrl: selected.downloadUrl,
    );
  }

  /// Resets transient update state while preserving user preferences
  /// (e.g., [acceptPreRelease]).
  UpdateState _resetState() {
    return UpdateState(acceptPreRelease: state.acceptPreRelease);
  }

  /// 测试用：覆盖当前安装版本号。
  ///
  /// [appVersion] 是编译期常量（String.fromEnvironment），测试中无法
  /// 改变，通过此字段模拟自定义构建版本（如 "dev"）。
  @visibleForTesting
  static String? debugAppVersionOverride;

  /// 测试用：覆盖 CD 构建写入的发布时间（[appReleaseTime]）。
  ///
  /// [appReleaseTime] 是编译期常量（String.fromEnvironment），测试中
  /// 无法改变，通过此字段模拟 CD 构建写入的发布时间。
  @visibleForTesting
  static String? debugAppReleaseTimeOverride;

  /// 解析当前安装版本号。
  ///
  /// [Version.parse] 是宽松解析：无法解析的输入得到 0.0.0 且从不抛
  /// 异常。自定义构建版本（如 "dev"）会被误判为 0.0.0，导致所有发布
  /// 版都被视为「新版本」并弹出更新对话框。因此先校验格式（必须以
  /// 数字.数字 开头）再解析；格式不合法时返回 `null`。
  static Version? _parseInstalledVersion(String versionStr) {
    final match = RegExp(r'^\d+\.\d+(\.\d+)?').firstMatch(versionStr);
    if (match == null) return null;
    try {
      return Version.parse(versionStr);
    } catch (_) {
      return null;
    }
  }

  /// 正在执行的更新检查 Future（防并发）。
  ///
  /// 错误边界「重试」重新挂载 Application 后可能发起第二次检查：
  /// 此时不能静默跳过（否则在途检查完成后的更新弹窗无人消费），
  /// 而是等待同一个在途检查完成并共享其结果。
  Future<void>? _inFlightCheck;
  bool _inFlightCheckManual = true;
  int _checkGeneration = 0;

  bool _checkMustYield(int generation, String? startingAttemptId,
      {bool clearChecking = true}) {
    final protectedState = state.isDownloading ||
        state.isVerifying ||
        state.downloadComplete ||
        state.isInstalling ||
        state.updateAttemptId != startingAttemptId;
    if (clearChecking &&
        generation == _checkGeneration &&
        protectedState &&
        state.isChecking) {
      state = state.copyWith(isChecking: false);
    }
    return generation != _checkGeneration || protectedState;
  }

  Future<void> checkForUpdate({bool silent = false, bool manual = true}) async {
    if (state.isDownloading ||
        state.isVerifying ||
        state.downloadComplete ||
        state.isInstalling) return;
    if (state.isChecking) {
      // 已有检查在途：等待它完成（调用方随后读取 state 即可）。
      final existingCheckWasManual = _inFlightCheckManual;
      await (_inFlightCheck ?? Future<void>.value());
      if (manual && !existingCheckWasManual) {
        await checkForUpdate(silent: silent, manual: true);
      }
      return;
    }

    // Web platform does not support direct download updates
    if (kIsWeb) {
      state = _resetState();
      return;
    }

    final generation = ++_checkGeneration;
    final startingAttemptId = state.updateAttemptId;
    state = state.copyWith(isChecking: true, clearError: true);

    final future = _performCheck(
      silent: silent,
      manual: manual,
      generation: generation,
      startingAttemptId: startingAttemptId,
    );
    _inFlightCheck = future;
    _inFlightCheckManual = manual;
    try {
      await future;
    } finally {
      // 只清理自己启动的检查：若期间已有新的检查启动（旧 future
      // 完成后、本 finally 运行前），不能把它误清掉。
      if (identical(_inFlightCheck, future)) {
        _inFlightCheck = null;
        _inFlightCheckManual = true;
      }
    }
  }

  Future<void> _performCheck({
    required bool silent,
    required bool manual,
    required int generation,
    required String? startingAttemptId,
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.update,
      OperationLogAction.check,
    );
    try {
      await _checkForUpdates(
        silent: silent,
        manual: manual,
        generation: generation,
        startingAttemptId: startingAttemptId,
      );
      if (_checkMustYield(generation, startingAttemptId,
          clearChecking: false)) {
        operation.cancel();
      } else {
        operation.success();
      }
    } catch (e) {
      if (_checkMustYield(generation, startingAttemptId)) {
        operation.cancel();
        return;
      }
      operation.fail(e);
      if (!silent) {
        state = state.copyWith(
          isChecking: false,
          updateAvailable: false,
          error: _localizations().updateCheckNetworkError(e),
        );
      } else {
        state = _resetState();
      }
    }
  }

  /// Fetches ALL releases from GitHub (up to 100), filters those newer
  /// than the current build, and populates [availableVersions].
  ///
  /// 新旧判断优先使用 CD 构建时写入的发布时间（[appReleaseTime]）：
  /// 直接与 release 页面的 `published_at` 比对，晚于它的发布都算新版本，
  /// 全部进入 [availableVersions] 供用户在更新面板中选择。本地构建
  /// （未写入时间）时回退到「在列表中查找当前版本号」的旧逻辑。
  /// 所有时间先归一化到 UTC+0 再比较。
  ///
  /// When [acceptPreRelease] is `false`, pre-release versions (marked by
  /// GitHub's `prerelease` field) are excluded from the list.
  /// When [acceptPreRelease] is `true`, all versions including pre-releases
  /// are included.
  ///
  /// The resulting list is sorted descending (newest first), with the first
  /// entry selected by default. Manual checks retain skipped releases; an
  /// automatic startup prompt is suppressed when its newest release is skipped.
  Future<void> _checkForUpdates({
    required bool silent,
    required bool manual,
    required int generation,
    required String? startingAttemptId,
  }) async {
    final response = await _dio.get(_kAllReleasesUrl);
    if (_checkMustYield(generation, startingAttemptId)) return;
    if (response.statusCode != 200) {
      if (!silent) {
        state = state.copyWith(
          isChecking: false,
          updateAvailable: false,
          error: _localizations().updateCheckHttpFailed(
            response.statusCode.toString(),
          ),
        );
      } else {
        state = _resetState();
      }
      return;
    }

    // GitHub 限流（HTTP 403）等场景返回的是 JSON 对象而非数组，
    // 直接 `as List` 会抛 TypeError 并产生误导性的错误信息。
    if (response.data is! List) {
      if (!silent) {
        state = state.copyWith(
          isChecking: false,
          updateAvailable: false,
          error: _localizations().updateCheckInvalidResponse,
        );
      } else {
        state = _resetState();
      }
      return;
    }

    final releases = response.data as List<dynamic>;
    final currentVersionStr =
        (debugAppVersionOverride ?? appVersion).replaceFirst(RegExp(r'^v'), '');

    SharedPreferences? prefs;
    String? skippedVersion;
    try {
      prefs = await SharedPreferences.getInstance();
      skippedVersion = prefs.getString(_kSkippedVersionKey);
    } catch (e) {
      // Skipping a version is optional; an unavailable preference store must
      // not prevent users from checking for updates from the recovery page.
      debugPrint('读取已跳过版本失败，继续检查更新: $e');
    }
    if (_checkMustYield(generation, startingAttemptId)) return;

    // 优先使用 CD 构建时写入的发布时间（appReleaseTime）作为比较基准：
    // 该时间就是当前二进制对应的 release 发布时间，直接与 release 页面
    // 比对，晚于它的发布都算新版本 —— 无需在列表中匹配当前版本号，
    // 同 base 的 hotfix 等后续构建同样会出现在候选里。
    // 本地构建（未写入时间）时回退到旧逻辑：在 release 列表中查找
    // 当前版本号对应的发布时间。
    // 时间基准统一为 UTC+0：写入端（CD）与比对端（GitHub published_at）
    // 都可能是不同时区来源，先 .toUtc() 归一化再比较，避免时区偏移。
    final bakedReleaseTime = debugAppReleaseTimeOverride ?? appReleaseTime;
    final bakedCutoff = DateTime.tryParse(bakedReleaseTime)?.toUtc();

    DateTime? cutoffDate;
    Version? currentVersion;
    if (bakedCutoff != null) {
      cutoffDate = bakedCutoff;
      // 仅用于个别 release 缺少 published_at 时的版本号回退比较。
      currentVersion = _parseInstalledVersion(currentVersionStr);
    } else {
      // Find the current version's release in the GitHub list to get its
      // published_at date. This enables date-based comparison: only releases
      // published AFTER the current version's release date are shown, regardless
      // of version number. This way, a hotfix published after a major version
      // won't re-prompt the user about that older major version.
      for (final release in releases) {
        // 防御：列表元素可能是非 Map（异常响应数据），跳过而非崩溃。
        if (release is! Map) continue;
        final tagName = release['tag_name'];
        // 防御：字段值类型错误（如 int）同样跳过。
        if (tagName is! String) continue;
        final versionStr = tagName.replaceAll(RegExp(r'^v'), '');
        if (versionStr == currentVersionStr) {
          final publishedAtStr = release['published_at'];
          if (publishedAtStr is String) {
            cutoffDate = DateTime.tryParse(publishedAtStr)?.toUtc();
          }
          // 该分支仅在发布 tag 与安装版本号完全一致时可达（意味着
          // 版本号是合法 semver），宽松解析即可。
          currentVersion = Version.parse(versionStr);
          break;
        }
      }
      // If the exact tag match failed, try to find a release with the same
      // base version (major.minor.patch). This handles cases where the current
      // installed version has a pre-release/hotfix suffix (e.g. "0.2.13-hotfix")
      // while the GitHub tag is "v0.2.13" (without suffix). Using the same-base
      // release's published_at ensures correct date-based comparison.
      if (cutoffDate == null) {
        // 防御：当前安装版本号可能是非 semver 的自定义构建（如 "dev"）。
        // Version.parse 是宽松解析（从不抛异常，非法输入得到 0.0.0），
        // 必须显式校验格式，否则 0.0.0 会让所有发布版都被当作新版本。
        final parsedCurrent = _parseInstalledVersion(currentVersionStr);
        if (parsedCurrent != null) {
          for (final release in releases) {
            if (release is! Map) continue;
            final tagName = release['tag_name'];
            if (tagName is! String) continue;
            final versionStr = tagName.replaceAll(RegExp(r'^v'), '');
            Version parsed;
            try {
              parsed = Version.parse(versionStr);
            } catch (_) {
              continue; // 无法解析的版本号（异常数据）跳过
            }
            if (parsed.major == parsedCurrent.major &&
                parsed.minor == parsedCurrent.minor &&
                parsed.patch == parsedCurrent.patch) {
              final publishedAtStr = release['published_at'];
              if (publishedAtStr is String) {
                cutoffDate = DateTime.tryParse(publishedAtStr)?.toUtc();
              }
              break;
            }
          }
        }
      }
      // Fall back to version-based comparison when the current version is not
      // found in the releases list (e.g., very old version or custom build).
      // 同样防御非 semver 版本号：格式不合法则跳过本次检查（记录日志），
      // 而不是把 0.0.0 当作当前版本导致所有发布版都弹更新提示。
      if (currentVersion == null) {
        final parsedCurrent = _parseInstalledVersion(currentVersionStr);
        if (parsedCurrent == null) {
          debugPrint('[UpdateNotifier] 当前版本号不是合法 semver'
              '（$currentVersionStr），跳过本次更新检查');
          if (!silent) {
            state = state.copyWith(
              isChecking: false,
              updateAvailable: false,
              clearError: true,
            );
          } else {
            state = _resetState();
          }
          return;
        }
        currentVersion = parsedCurrent;
      }
    }

    // Collect all available updates newer than current version.
    // The acceptPreRelease toggle only controls the default SELECTION and
    // DISPLAY in the dialog — ALL versions (including pre-releases) are
    // always collected here.
    final List<AvailableUpdate> availableList = [];

    for (final release in releases) {
      // 防御：整个条目的处理包在 try/catch 中 —— 单个条目字段损坏
      // （非 String 的 tag_name/published_at/assets 等）只跳过该条目，
      // 绝不中断整个更新检查。
      try {
        // 防御：列表元素可能是非 Map（异常响应数据），跳过而非崩溃。
        if (release is! Map) continue;
        final tagName = release['tag_name'];
        if (tagName is! String) continue;
        final versionStr = tagName.replaceAll(RegExp(r'^v'), '');
        final parsed = Version.parse(versionStr);

        // 始终跳过当前版本号本身（版本号完全一致）：同 tag 被删除后
        // 重建的 release（GitHub 会更新 published_at）不会作为「更新」
        // 再次提示用户。
        if (versionStr == currentVersionStr) continue;

        // 回退模式（无内置发布时间）额外跳过同 base 版本
        // （如 "0.2.13-hotfix" 与 "0.2.13"），避免向用户重复提示
        // 同一版本；有内置发布时间时，晚于该时间的同 base hotfix
        // 同样算新版本，交给用户在更新面板中选择。
        if (bakedCutoff == null &&
            currentVersion != null &&
            (parsed.major == currentVersion.major &&
                parsed.minor == currentVersion.minor &&
                parsed.patch == currentVersion.patch)) {
          continue;
        }

        // Date-based comparison（有比较基准时：内置发布时间或列表中匹配
        // 到的当前版本发布时间）。双方统一转 UTC+0 再比较（.toUtc()），
        // 避免写入端与 GitHub 时间来源的时区差异影响判断。
        if (cutoffDate != null) {
          final publishedAtStr = release['published_at'];
          final publishedAt = publishedAtStr is String
              ? DateTime.tryParse(publishedAtStr)?.toUtc()
              : null;
          if (publishedAt != null) {
            if (!publishedAt.isAfter(cutoffDate)) continue;
          } else {
            // published_at 缺失或无法解析：有版本号时回退版本比较，
            // 否则跳过该条目。注意：回退比较基于 semver，同 base 的
            // hotfix（0.2.13-hotfix < 0.2.13）可能被丢弃 —— GitHub
            // 对已发布 release 总是提供 published_at，此分支仅在数据
            // 异常时触发，属有意的防御性取舍。
            if (currentVersion == null) continue;
            if (!(parsed > currentVersion)) continue;
          }
        } else {
          // Fall back to version-based comparison when the current version
          // is not in the releases list or has no published_at field.
          if (currentVersion == null) continue;
          if (!(parsed > currentVersion)) continue;
        }

        // Find download URL for this release on current platform
        final rawAssets = release['assets'];
        final assets = rawAssets is List ? rawAssets : const <dynamic>[];
        final htmlUrl = release['html_url'];
        final directDownloadUrl = getPlatformDownloadUrl(assets);
        final downloadUrl =
            directDownloadUrl ?? (htmlUrl is String ? htmlUrl : '');
        final body = release['body'];
        final isPrerelease = release['prerelease'] is bool
            ? release['prerelease'] as bool
            : false;

        availableList.add(AvailableUpdate(
          version: versionStr,
          releaseNotes: body is String ? body : '',
          downloadUrl: downloadUrl,
          isPreRelease: isPrerelease,
        ));
      } catch (_) {
        // 单个条目异常（如无法解析的版本号）：跳过该条目继续。
      }
    }

    // Sort descending (newest first)
    availableList.sort((a, b) {
      final va = Version.parse(a.version);
      final vb = Version.parse(b.version);
      return vb.compareTo(va); // descending
    });

    if (availableList.isNotEmpty) {
      // Determine default selection index based on display filter.
      // When acceptPreRelease=false, skip pre-releases and select first stable.
      int defaultIndex = 0;
      if (!state.acceptPreRelease) {
        for (int i = 0; i < availableList.length; i++) {
          if (!availableList[i].isPreRelease) {
            defaultIndex = i;
            break;
          }
        }
      }

      // A skipped release suppresses the automatic prompt only when it is
      // the release this check would actually display. Never fall through to
      // an older visible release; manual checks keep the complete list.
      if (!manual && availableList[defaultIndex].version == skippedVersion) {
        state =
            _resetState().copyWith(acceptPreRelease: state.acceptPreRelease);
        return;
      }

      // Only show dialog if at least one version matches the display filter
      // (e.g., hide dialog when only pre-releases exist and toggle is off).
      final hasVisibleVersion =
          state.acceptPreRelease || availableList.any((v) => !v.isPreRelease);

      if (hasVisibleVersion) {
        final first = availableList[defaultIndex];

        // Persist the newly selected version's data for pending update detection
        final updateData = jsonEncode({
          'latest_version': first.version,
          'release_notes': first.releaseNotes,
          'download_url': first.downloadUrl,
        });
        try {
          await prefs?.setString(_kUpdateAvailableKey, updateData);
        } catch (e) {
          debugPrint('保存可用更新信息失败: $e');
        }
        if (_checkMustYield(generation, startingAttemptId)) return;

        state = UpdateState(
          acceptPreRelease: state.acceptPreRelease,
          updateAvailable: true,
          availableVersions: availableList,
          selectedVersionIndex: defaultIndex,
          latestVersion: first.version,
          releaseNotes: first.releaseNotes,
          downloadUrl: first.downloadUrl,
        );
      } else {
        state = _resetState();
      }
    } else {
      state = _resetState();
    }
  }

  Future<Map<String, dynamic>?> getPendingUpdate() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kUpdateAvailableKey);
    if (raw == null) return null;
    return jsonDecode(raw) as Map<String, dynamic>?;
  }

  Future<void> skipVersion(String version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSkippedVersionKey, version);
      await prefs.remove(_kUpdateAvailableKey);
    } catch (e) {
      debugPrint('skipVersion failed: $e');
    }
    state = _resetState();
  }

  Future<void> clearPendingUpdate() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kUpdateAvailableKey);
    state = _resetState();
  }

  /// Downloads the update to an app-private staging file and atomically
  /// publishes it when complete. Installation remains an explicit action.
  ///
  /// On success, saves the file path to [UpdateState.downloadedFilePath]
  /// and sets [UpdateState.downloadComplete] to true.
  /// On failure, sets [UpdateState.downloadError] with an error message.
  ///
  /// The [downloadDir] parameter is optional and used primarily for testing
  /// to avoid dependency on platform path providers.
  Future<void> downloadUpdate({
    String? downloadDir,
    String? downloadUrlOverride,
    String? targetVersion,
    bool recordStartupAttempt = true,
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.update,
      OperationLogAction.download,
    );
    final url = downloadUrlOverride ?? state.downloadUrl;
    if (url == null || url.isEmpty) {
      operation.fail(StateError('download URL unavailable'));
      state = state.copyWith(
        isDownloading: false,
        downloadError: _localizations().updateDownloadUrlUnavailable,
      );
      return;
    }

    // 防止重复下载
    if (state.isDownloading) {
      operation.cancel();
      return;
    }
    _downloadTargetVersion = targetVersion ?? state.latestVersion;
    _recordStartupAttempt = recordStartupAttempt;
    final attemptId =
        '${DateTime.now().microsecondsSinceEpoch}-${_downloadTargetVersion ?? 'unknown'}';

    state = state.copyWith(
      isDownloading: true,
      downloadProgress: 0.0,
      downloadReceivedBytes: 0,
      clearDownloadTotalBytes: true,
      downloadInBackground: false,
      clearDownloadError: true,
      downloadComplete: false,
      downloadedFilePath: null,
      updateAttemptId: attemptId,
      isInstalling: false,
    );
    final cancelToken = CancelToken();
    _downloadCancelToken = cancelToken;
    await _clearPersistedDownloadedPackage(deleteFile: true);
    if (cancelToken.isCancelled) {
      operation.cancel();
      _downloadCancelToken = null;
      state = state.copyWith(
        isDownloading: false,
        downloadProgress: 0.0,
        downloadReceivedBytes: 0,
        clearDownloadTotalBytes: true,
        downloadComplete: false,
        downloadedFilePath: null,
        clearDownloadError: true,
        isInstalling: false,
        downloadInBackground: false,
      );
      return;
    }

    // Check if the URL is a GitHub release page (html_url fallback) rather than a direct download
    // /releases/tag/ indicates a release page, /releases/download/ is a direct asset download
    if (url.contains('/releases/tag/')) {
      operation.fail(ArgumentError('download URL is not a direct asset'));
      final wasBackground = state.downloadInBackground;
      state = state.copyWith(
        isDownloading: false,
        downloadInBackground: false,
        downloadError: _localizations().updateNoDirectDownloadLink,
      );
      await _notifyBackgroundUpdateFailure(
        attemptId,
        wasBackground: wasBackground,
      );
      return;
    }

    try {
      final tempDir = downloadDir ?? await _getDownloadDirectory();
      final uri = Uri.parse(url);
      final fileName =
          uri.pathSegments.isNotEmpty ? uri.pathSegments.last : 'update';
      if (fileName.isEmpty ||
          fileName == '.' ||
          fileName == '..' ||
          fileName.contains('/') ||
          fileName.contains(r'\')) {
        throw ArgumentError.value(fileName, 'fileName', 'Invalid filename');
      }
      final downloadDirectory =
          p.normalize(await Directory(tempDir).resolveSymbolicLinks());
      final filePath = p.normalize(p.join(downloadDirectory, fileName));
      if (!p.isWithin(downloadDirectory, filePath)) {
        throw ArgumentError.value(fileName, 'fileName', 'Invalid filename');
      }

      final stagingDirectory =
          await Directory(downloadDirectory).createTemp('.stroom-update-');
      final stagedFile = File(p.join(stagingDirectory.path, fileName));
      Response<dynamic>? response;
      var published = false;
      try {
        response = await _dio.download(
          url,
          stagedFile.path,
          cancelToken: cancelToken,
          onReceiveProgress: (received, total) {
            state = state.copyWith(
              downloadReceivedBytes: received,
              downloadTotalBytes: total > 0 ? total : null,
              clearDownloadTotalBytes: total <= 0,
              downloadProgress:
                  total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0,
            );
          },
        );

        if (cancelToken.isCancelled) throw cancelToken.cancelError!;

        if (response.statusCode == 200) {
          state = state.copyWith(isVerifying: true);
          await _validateStagedPackage(stagedFile, fileName);
          state = state.copyWith(isVerifying: false);
          await stagedFile.rename(filePath);
          published = true;
        }
      } finally {
        if (await stagingDirectory.exists()) {
          await stagingDirectory.delete(recursive: true);
        }
      }

      if (cancelToken.isCancelled) {
        if (published) await File(filePath).delete();
        throw cancelToken.cancelError!;
      }

      if (response.statusCode != 200) {
        operation.fail(StateError('update download returned non-success'));
        final wasBackground = state.downloadInBackground;
        _downloadCancelToken = null;
        state = state.copyWith(
          isDownloading: false,
          isVerifying: false,
          downloadInBackground: false,
          downloadError: _localizations().updateDownloadHttpFailed(
            response.statusCode.toString(),
          ),
        );
        await _notifyBackgroundUpdateFailure(
          attemptId,
          wasBackground: wasBackground,
        );
        return;
      }

      final downloadedBytes = await File(filePath).length();
      if (cancelToken.isCancelled) {
        if (published) await File(filePath).delete();
        throw cancelToken.cancelError!;
      }
      _downloadCancelToken = null;
      state = state.copyWith(
        isDownloading: false,
        isVerifying: false,
        downloadProgress: 1.0,
        downloadReceivedBytes: downloadedBytes,
        downloadTotalBytes: downloadedBytes,
        downloadComplete: true,
        downloadedFilePath: filePath,
        isInstalling: false,
      );

      // Persist the path for cleanup on the next app startup.
      await _saveDownloadedFilePath();
      operation.success();

      // A background completion is a durable in-app message. A foreground
      // completion stays in the dialog with an explicit install action.
      if (state.downloadInBackground) {
        try {
          await NotificationService().updateReady(
            attemptId: attemptId,
            version: _downloadTargetVersion ?? '',
            isAttemptCurrent: () =>
                state.updateAttemptId == attemptId && state.downloadComplete,
          );
        } catch (error) {
          final notificationOperation = OperationLog.start(
            OperationLogModule.notification,
            OperationLogAction.deliver,
          );
          notificationOperation.fail(error);
        }
      }
    } on DioException catch (e) {
      _downloadCancelToken = null;
      if (CancelToken.isCancel(e)) {
        operation.cancel();
        state = state.copyWith(
          isDownloading: false,
          isVerifying: false,
          downloadProgress: 0.0,
          downloadReceivedBytes: 0,
          clearDownloadTotalBytes: true,
          downloadComplete: false,
          downloadedFilePath: null,
          clearDownloadError: true,
          isInstalling: false,
          downloadInBackground: false,
        );
        return;
      }
      operation.fail(e);
      final wasBackground = state.downloadInBackground;
      state = state.copyWith(
        isDownloading: false,
        isVerifying: false,
        downloadInBackground: false,
        downloadError: _localizations().updateDownloadFailed(e),
      );
      await _notifyBackgroundUpdateFailure(
        attemptId,
        wasBackground: wasBackground,
      );
    } catch (e) {
      operation.fail(e);
      _downloadCancelToken = null;
      final wasBackground = state.downloadInBackground;
      state = state.copyWith(
        isDownloading: false,
        isVerifying: false,
        downloadInBackground: false,
        downloadError: _localizations().updateDownloadFailed(e),
      );
      await _notifyBackgroundUpdateFailure(
        attemptId,
        verification: e is StateError,
        wasBackground: wasBackground,
      );
    }
  }

  Future<void> _notifyBackgroundUpdateFailure(
    String attemptId, {
    bool verification = false,
    bool wasBackground = true,
  }) async {
    if (!wasBackground || state.downloadError == null) return;
    try {
      final service = NotificationService();
      final isCurrent = () =>
          state.updateAttemptId == attemptId && state.downloadError != null;
      if (verification) {
        await service.updateVerificationFailed(
          attemptId: attemptId,
          version: _downloadTargetVersion ?? '',
          error: state.downloadError!,
          isAttemptCurrent: isCurrent,
        );
      } else {
        await service.updateFailed(
          attemptId: attemptId,
          version: _downloadTargetVersion ?? '',
          error: state.downloadError!,
          isAttemptCurrent: isCurrent,
        );
      }
    } catch (error) {
      debugPrint('[UpdateNotifier] Could not announce failed update: $error');
    }
  }

  /// Aborts the active request. The staging directory is removed by the
  /// download's `finally` block before the state becomes retryable.
  void cancelDownload() {
    _downloadCancelToken?.cancel('Update download cancelled by user');
  }

  Future<void> _validateStagedPackage(File file, String fileName) async {
    final lowerName = fileName.toLowerCase();
    final length = await file.length();
    if (length == 0) throw StateError('Downloaded update package is empty');

    final handle = await file.open();
    late final List<int> header;
    try {
      header = await handle.read(8);
      if (lowerName.endsWith('.zip') ||
          lowerName.endsWith('.apk') ||
          lowerName.endsWith('.ipa')) {
        final stream = InputFileStream(file.path);
        late final Archive archive;
        try {
          archive = ZipDecoder().decodeStream(stream, throwOnError: true);
        } finally {
          await stream.close();
        }
        final files = archive.files.where((entry) => entry.isFile).toList();
        if (files.isEmpty ||
            (lowerName.endsWith('.apk') &&
                !files.any((entry) => entry.name == 'AndroidManifest.xml'))) {
          throw StateError('Downloaded update archive failed validation');
        }
        return;
      }

      // Installer formats have stable file signatures. Reject an HTML page or
      // arbitrary nonempty response before exposing it as a ready installer.
      bool startsWith(List<int> signature) =>
          signature.length <= header.length &&
          List<int>.generate(signature.length, (index) => index)
              .every((index) => header[index] == signature[index]);
      if (lowerName.endsWith('.exe') && !startsWith([0x4d, 0x5a]) ||
          lowerName.endsWith('.msi') &&
              !startsWith([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]) ||
          lowerName.endsWith('.deb') &&
              !startsWith([0x21, 0x3c, 0x61, 0x72, 0x63, 0x68, 0x3e, 0x0a]) ||
          lowerName.endsWith('.rpm') && !startsWith([0xed, 0xab, 0xee, 0xdb]) ||
          lowerName.endsWith('.appimage') &&
              !startsWith([0x7f, 0x45, 0x4c, 0x46]) ||
          lowerName.endsWith('.pkg') && !startsWith([0x78, 0x61, 0x72, 0x21])) {
        throw StateError('Downloaded update package failed validation');
      }
      if (lowerName.endsWith('.dmg')) {
        if (length < 512) {
          throw StateError('Downloaded update package failed validation');
        }
        await handle.setPosition(length - 512);
        final trailer = await handle.read(4);
        if (trailer.join(',') != '107,111,108,121') {
          throw StateError('Downloaded update package failed validation');
        }
      }
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError('Downloaded update package failed validation');
    } finally {
      await handle.close();
    }
  }

  /// Keeps the current download alive after its dialog is dismissed and
  /// leaves the completed package ready for an explicit install action.
  void downloadInBackground() {
    if (state.isDownloading) {
      state = state.copyWith(downloadInBackground: true);
    }
  }

  /// Brings an active background download back under the visible update
  /// dialog, so progress and cancellation remain available in the app.
  void keepDownloadInForeground() => bringDownloadToForeground();

  /// Restores the download dialog as the owner of visible progress.
  void bringDownloadToForeground() {
    if (state.isDownloading && state.downloadInBackground) {
      state = state.copyWith(downloadInBackground: false);
    }
  }

  Future<String> _getDownloadDirectory() async {
    // A system temporary directory may be shared with other processes (for
    // example, /tmp on Linux). Keep update publication in the app's own cache
    // directory so an unrelated process cannot replace the parent directory
    // while a download is in flight.
    final dir = await getApplicationCacheDirectory();
    return dir.path;
  }

  /// Opens/installs the previously downloaded file using the system default handler.
  ///
  /// For Android APKs, uses FileProvider + install intent via MethodChannel.
  /// For desktop:
  ///   - Installers (.exe/.msi/.dmg): launch directly
  ///   - Zip archives: extract, replace running app files, restart
  /// Does nothing if [downloadedFilePath] is null or on Web.
  Future<void> installDownloadedFile() async {
    final filePath = state.downloadedFilePath;
    if (filePath == null || filePath.isEmpty) return;
    if (kIsWeb) return;

    // Clear previous error before attempting installation
    state = state.copyWith(clearDownloadError: true);

    final targetVersion = _downloadTargetVersion ?? state.latestVersion;
    if (_recordStartupAttempt &&
        (targetVersion == null ||
            !await StartupUpdateAttempt.record(
              sourceVersion: appVersion,
              targetVersion: targetVersion,
            ))) {
      state = state.copyWith(
        downloadError: _localizations().startupSafetyUpdateAttemptUnavailable,
      );
      return;
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _installOnAndroid(filePath);
      } catch (e) {
        state = state.copyWith(
          downloadError: _localizations().updateInstallFailed(e),
        );
      }
    } else if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux) {
      try {
        await _installOnDesktop(filePath);
      } catch (e) {
        state = state.copyWith(
          downloadError: _localizations().updateFailed(e),
        );
      }
    } else {
      // Fallback: use system default handler
      try {
        final uri = Uri.file(filePath);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        } else {
          state = state.copyWith(
            downloadError:
                _localizations().updateManualInstallFileError(filePath),
          );
        }
      } catch (e) {
        state = state.copyWith(
          downloadError: _localizations().updateInstallFailed(e),
        );
      }
    }
  }

  /// 桌面端更新（所有非 Web 平台都会自动触发安装）：
  ///
  /// ### Windows
  /// - .exe / .msi → [Process.start] 直接启动安装程序
  ///
  /// ### macOS
  /// - .dmg → [launchUrl] 挂载磁盘映像
  /// - .pkg → [launchUrl] 启动安装器
  ///
  /// ### Linux
  /// - .appimage (case-insensitive) → `chmod +x` 后直接运行
  /// - .deb / .rpm → [launchUrl] 通过系统包管理器打开
  ///
  /// ### 全部桌面端
  /// - .zip → 解压后走自更新流程（替换文件并重启）
  /// - 其他类型 → [launchUrl] 以系统默认方式打开
  ///
  /// 启动安装程序后，会尝试清理下载的安装包文件。如果文件被占用，
  /// 将在下次启动时通过 [cleanupStaleInstallerFiles] 清理。
  Future<void> _installOnDesktop(String filePath) async {
    final fileName = filePath.split(Platform.pathSeparator).last.toLowerCase();

    if (Platform.isWindows) {
      if (fileName.endsWith('.exe') || fileName.endsWith('.msi')) {
        // Windows: 直接启动安装程序
        await Process.start(filePath, [], runInShell: true);
        // 启动后尝试清理安装包
        await cleanupDownloadedFile();
        return;
      }
    } else if (Platform.isMacOS) {
      if (fileName.endsWith('.dmg') || fileName.endsWith('.pkg')) {
        // macOS: 挂载 dmg 或启动 pkg 安装器
        final uri = Uri.file(filePath);
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        // 启动后尝试清理安装包
        await cleanupDownloadedFile();
        return;
      }
    } else if (Platform.isLinux) {
      if (fileName.endsWith('.appimage')) {
        // Linux AppImage: 加执行权限后直接运行
        await Process.run('chmod', ['+x', filePath]);
        await Process.run(filePath, []);
        // 启动后尝试清理安装包
        await cleanupDownloadedFile();
        return;
      }
      if (fileName.endsWith('.deb') || fileName.endsWith('.rpm')) {
        // Linux 包: 通过系统默认打开（会调起包管理器）
        final uri = Uri.file(filePath);
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        // 启动后尝试清理安装包
        await cleanupDownloadedFile();
        return;
      }
    }

    // .zip：自更新流程（解压 → 替换 → 重启）
    // 安装包将在下次启动时通过 cleanupStaleInstallerFiles 清理
    if (fileName.endsWith('.zip')) {
      await _selfUpdateFromZip(filePath);
      return;
    }

    // 其他类型，用系统默认打开
    final uri = Uri.file(filePath);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      // 启动后尝试清理安装包
      await cleanupDownloadedFile();
    }
  }

  /// 从 zip 自更新：解压 → 创建替换脚本 → 启动脚本 → 退出应用
  Future<void> _selfUpdateFromZip(String zipPath) async {
    // 1. 确定当前安装目录
    final executablePath = Platform.resolvedExecutable;
    final installDir = File(executablePath).parent;

    await _runZipUpdate(
      zipPath,
      installDir.path,
      createScript: (installDir, updateDir, extractedExe) => Platform.isWindows
          ? _createWindowsUpdateScript(installDir, updateDir, extractedExe)
          : _createUnixUpdateScript(installDir, updateDir, extractedExe),
      startScript: (scriptPath) async {
        if (Platform.isWindows) {
          await Process.start(scriptPath, [], runInShell: true);
        } else {
          await Process.start('/bin/bash', [scriptPath], runInShell: false);
        }
      },
    );
  }

  @visibleForTesting
  Future<void> selfUpdateFromZipForTesting(
    String zipPath,
    String installDir, {
    required Future<String> Function(
            String installDir, String updateDir, String extractedExe)
        createScript,
    required Future<void> Function(String scriptPath) startScript,
    void Function(String updateDirPath)? onUpdateDirCreated,
  }) =>
      _runZipUpdate(
        zipPath,
        installDir,
        createScript: createScript,
        startScript: startScript,
        onUpdateDirCreated: onUpdateDirCreated,
      );

  Future<void> _runZipUpdate(
    String zipPath,
    String installDir, {
    required Future<String> Function(
            String installDir, String updateDir, String extractedExe)
        createScript,
    required Future<void> Function(String scriptPath) startScript,
    void Function(String updateDirPath)? onUpdateDirCreated,
  }) async {
    // 2. 解压到临时更新目录
    final updateDir = Directory.systemTemp.createTempSync('stroom_update_');
    final expectedScriptPath =
        '${updateDir.path}_update.${Platform.isWindows ? 'bat' : 'sh'}';
    var scriptCreationStarted = false;
    String? scriptPath;
    try {
      onUpdateDirCreated?.call(updateDir.path);
      final extractedExe =
          await _extractAndFindExecutable(zipPath, updateDir.path);

      // 3. 创建更新脚本
      scriptCreationStarted = true;
      scriptPath = await createScript(installDir, updateDir.path, extractedExe);

      // 4. 启动脚本
      await startScript(scriptPath);

      // 5. 弹出更新脚本后退出应用
      // 脚本会：等待 → 杀掉当前进程 → 替换文件 → 启动新版本
    } catch (error, stackTrace) {
      try {
        await updateDir.delete(recursive: true);
      } catch (_) {
        // Keep the original update failure if cleanup also fails.
      }
      for (final path in {
        if (scriptCreationStarted) expectedScriptPath,
        scriptPath,
      }) {
        if (path == null) continue;
        try {
          await File(path).delete();
        } catch (_) {
          // Keep the original update failure if cleanup also fails.
        }
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// 解压 zip 文件到目标目录
  Future<void> _extractZip(String zipPath, String outputDir) async {
    final bytes = await File(zipPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final outputRoot = p.normalize(p.absolute(outputDir));

    for (final entry in archive) {
      // ZIP names use forward slashes, but treat backslashes as separators too
      // so archives cannot traverse paths when extracted on another platform.
      final entryName = entry.name.replaceAll('\\', '/');
      if (p.posix.isAbsolute(entryName) || p.windows.isAbsolute(entry.name)) {
        throw FormatException('ZIP entry path is absolute: ${entry.name}');
      }

      final entryPath = p.normalize(p.join(outputRoot, entryName));
      final relativePath = p.relative(entryPath, from: outputRoot);
      // Windows removes trailing dots and spaces from path components, so
      // validate that interpretation too (for example, ".. \\outside.txt").
      final windowsEntryName = entryName
          .split('/')
          .map((part) => part.replaceFirst(RegExp(r'[ .]+$'), ''))
          .join('/');
      final windowsEntryPath =
          p.normalize(p.join(outputRoot, windowsEntryName));
      final windowsRelativePath =
          p.relative(windowsEntryPath, from: outputRoot);
      if (_escapesDirectory(relativePath) ||
          _escapesDirectory(windowsRelativePath)) {
        throw FormatException(
            'ZIP entry path escapes extraction directory: ${entry.name}');
      }

      if (entry.isFile) {
        final file = File(entryPath);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(entry.content as List<int>);
        if (!Platform.isWindows && entry.mode & 0x49 != 0) {
          await Process.run('chmod', ['+x', file.path]);
        }
      } else {
        await Directory(entryPath).create(recursive: true);
      }
    }
  }

  bool _escapesDirectory(String relativePath) =>
      relativePath == '..' ||
      relativePath.startsWith('..${p.separator}') ||
      p.isAbsolute(relativePath);

  @visibleForTesting
  Future<void> extractZipForTesting(String zipPath, String outputDir) =>
      _extractZip(zipPath, outputDir);

  Future<String> _extractAndFindExecutable(
      String zipPath, String outputDir) async {
    await _extractZip(zipPath, outputDir);
    return _findExecutable(outputDir);
  }

  String _fileName(String path) => path.split(Platform.pathSeparator).last;

  /// 在提取目录中查找主可执行文件
  String _findExecutable(String dirPath, {String? currentExecutableName}) {
    final dir = Directory(dirPath);
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .where(_isApplicationExecutable)
        .toList();

    // 查找第一个可执行文件（优先与当前 exe 同名的）
    final currentExeName =
        currentExecutableName ?? _fileName(Platform.resolvedExecutable);
    for (final file in files) {
      final name = _fileName(file.path);
      if (_isUpdateExecutableName(name) &&
          !name.toLowerCase().contains('msvcp') &&
          !name.toLowerCase().contains('vcruntime')) {
        if (name == currentExeName) return file.path;
      }
    }
    // 没找到同名，返回第一个 exe
    for (final file in files) {
      final name = _fileName(file.path);
      if (_isUpdateExecutableName(name) &&
          !name.toLowerCase().contains('msvcp') &&
          !name.toLowerCase().contains('vcruntime')) {
        return file.path;
      }
    }
    throw const FormatException(
        'ZIP update does not contain a valid application executable.');
  }

  bool _isApplicationExecutable(File file) {
    if (Platform.isWindows) {
      return _fileName(file.path).toLowerCase().endsWith('.exe') &&
          _hasValidPeHeader(file);
    }
    if (file.statSync().mode & 0x49 == 0) return false;
    if (Platform.isMacOS) return _hasValidMachOHeader(file);
    if (Platform.isLinux) return _hasValidElfHeader(file);
    return false;
  }

  bool _hasValidElfHeader(File file) {
    final prefix = _readBytesAt(file, 0, 16);
    if (prefix.length < 16 ||
        !_bytesStartWith(prefix, const [0x7f, 0x45, 0x4c, 0x46])) {
      return false;
    }
    final is64Bit = prefix[4] == 2;
    if ((!is64Bit && prefix[4] != 1) ||
        (prefix[5] != 1 && prefix[5] != 2) ||
        prefix[6] != 1) {
      return false;
    }
    final littleEndian = prefix[5] == 1;
    final headerSize = is64Bit ? 64 : 52;
    if (file.lengthSync() < headerSize) return false;
    final header = _readBytesAt(file, 0, headerSize);
    final programOffset = _readUnsigned(
        header, is64Bit ? 32 : 28, is64Bit ? 8 : 4,
        littleEndian: littleEndian);
    final programEntrySize =
        _readUnsigned(header, is64Bit ? 54 : 42, 2, littleEndian: littleEndian);
    final programCount =
        _readUnsigned(header, is64Bit ? 56 : 44, 2, littleEndian: littleEndian);
    final expectedEntrySize = is64Bit ? 56 : 32;
    final elfType = _readUnsigned(header, 16, 2, littleEndian: littleEndian);
    final entryPoint =
        _readUnsigned(header, 24, is64Bit ? 8 : 4, littleEndian: littleEndian);
    final declaredHeaderSize =
        _readUnsigned(header, is64Bit ? 52 : 40, 2, littleEndian: littleEndian);
    if ((elfType != 2 && elfType != 3) ||
        entryPoint == 0 ||
        declaredHeaderSize != headerSize ||
        programCount == 0 ||
        programEntrySize != expectedEntrySize ||
        programOffset < headerSize ||
        programOffset + programEntrySize * programCount > file.lengthSync()) {
      return false;
    }
    final programHeaders =
        _readBytesAt(file, programOffset, programEntrySize * programCount);
    var hasExecutableLoadSegment = false;
    var hasInterpreter = false;
    for (var i = 0; i < programCount; i++) {
      final offset = i * programEntrySize;
      final type =
          _readUnsigned(programHeaders, offset, 4, littleEndian: littleEndian);
      final flags = _readUnsigned(
        programHeaders,
        offset + (is64Bit ? 4 : 24),
        4,
        littleEndian: littleEndian,
      );
      final dataOffset = _readUnsigned(
        programHeaders,
        offset + (is64Bit ? 8 : 4),
        is64Bit ? 8 : 4,
        littleEndian: littleEndian,
      );
      final dataSize = _readUnsigned(
        programHeaders,
        offset + (is64Bit ? 32 : 16),
        is64Bit ? 8 : 4,
        littleEndian: littleEndian,
      );
      final hasFileData =
          dataSize > 0 && dataOffset + dataSize <= file.lengthSync();
      final virtualAddress = _readUnsigned(
        programHeaders,
        offset + (is64Bit ? 16 : 8),
        is64Bit ? 8 : 4,
        littleEndian: littleEndian,
      );
      final memorySize = _readUnsigned(
        programHeaders,
        offset + (is64Bit ? 40 : 20),
        is64Bit ? 8 : 4,
        littleEndian: littleEndian,
      );
      hasExecutableLoadSegment |= type == 1 &&
          flags & 1 != 0 &&
          hasFileData &&
          entryPoint >= virtualAddress &&
          entryPoint - virtualAddress < dataSize &&
          entryPoint < virtualAddress + memorySize;
      hasInterpreter |= type == 3 && hasFileData;
    }
    return hasExecutableLoadSegment && (elfType != 3 || hasInterpreter);
  }

  bool _hasValidMachOHeader(File file) {
    if (_hasValidMachOExecutableAt(file, 0, file.lengthSync())) return true;
    final magic = _readBytesAt(file, 0, 8);
    final fatFormats = <(List<int>, bool, bool)>[
      ([0xca, 0xfe, 0xba, 0xbe], false, false),
      ([0xbe, 0xba, 0xfe, 0xca], true, false),
      ([0xca, 0xfe, 0xba, 0xbf], false, true),
      ([0xbf, 0xba, 0xfe, 0xca], true, true),
    ];
    final fatFormat =
        fatFormats.where((format) => _bytesStartWith(magic, format.$1));
    if (fatFormat.isEmpty || magic.length < 8) return false;
    final (_, littleEndian, is64Bit) = fatFormat.first;
    final architectureCount =
        _readUnsigned(magic, 4, 4, littleEndian: littleEndian);
    final architectureSize = is64Bit ? 32 : 20;
    final tableEnd = 8 + architectureCount * architectureSize;
    if (architectureCount == 0 ||
        architectureCount > 32 ||
        tableEnd > file.lengthSync()) {
      return false;
    }
    for (var i = 0; i < architectureCount; i++) {
      final offset = 8 + i * architectureSize;
      final architecture = _readBytesAt(file, offset, architectureSize);
      final sliceOffset = _readUnsigned(
        architecture,
        8,
        is64Bit ? 8 : 4,
        littleEndian: littleEndian,
      );
      final sliceSize = _readUnsigned(
        architecture,
        is64Bit ? 16 : 4,
        is64Bit ? 8 : 4,
        littleEndian: littleEndian,
      );
      if (sliceOffset < tableEnd ||
          sliceSize == 0 ||
          sliceOffset + sliceSize > file.lengthSync()) {
        return false;
      }
      if (_hasValidMachOExecutableAt(file, sliceOffset, sliceSize)) return true;
    }
    return false;
  }

  bool _hasValidMachOExecutableAt(File file, int offset, int sliceSize) {
    final magic = _readBytesAt(file, offset, 4);
    final formats = <(List<int>, bool, bool)>[
      ([0xfe, 0xed, 0xfa, 0xce], false, false),
      ([0xce, 0xfa, 0xed, 0xfe], true, false),
      ([0xfe, 0xed, 0xfa, 0xcf], false, true),
      ([0xcf, 0xfa, 0xed, 0xfe], true, true),
    ];
    final format = formats.where((format) => _bytesStartWith(magic, format.$1));
    if (format.isEmpty) return false;
    final (_, littleEndian, is64Bit) = format.first;
    final headerSize = is64Bit ? 32 : 28;
    if (sliceSize < headerSize) return false;
    final header = _readBytesAt(file, offset, headerSize);
    final fileType = _readUnsigned(header, 12, 4, littleEndian: littleEndian);
    final commandCount =
        _readUnsigned(header, 16, 4, littleEndian: littleEndian);
    final commandBytes =
        _readUnsigned(header, 20, 4, littleEndian: littleEndian);
    if (fileType != 2 ||
        commandCount == 0 ||
        commandBytes < 24 ||
        headerSize + commandBytes > sliceSize) {
      return false;
    }
    final commandsEnd = offset + headerSize + commandBytes;
    var commandOffset = offset + headerSize;
    var entryOffset = -1;
    final executableRanges = <(int, int)>[];
    for (var i = 0; i < commandCount; i++) {
      final command = _readBytesAt(file, commandOffset, 8);
      if (command.length < 8) return false;
      final commandType =
          _readUnsigned(command, 0, 4, littleEndian: littleEndian);
      final commandSize =
          _readUnsigned(command, 4, 4, littleEndian: littleEndian);
      if (commandSize < 8 || commandOffset + commandSize > commandsEnd) {
        return false;
      }
      if (commandType == 0x80000028 && commandSize >= 24) {
        final mainCommand = _readBytesAt(file, commandOffset, 24);
        entryOffset =
            _readUnsigned(mainCommand, 8, 8, littleEndian: littleEndian);
      } else if (commandType == 0x19 && is64Bit && commandSize >= 72) {
        final segment = _readBytesAt(file, commandOffset, 72);
        final fileOffset =
            _readUnsigned(segment, 40, 8, littleEndian: littleEndian);
        final fileSize =
            _readUnsigned(segment, 48, 8, littleEndian: littleEndian);
        final protections =
            _readUnsigned(segment, 60, 4, littleEndian: littleEndian);
        if (protections & 4 != 0 &&
            fileSize > 0 &&
            fileOffset + fileSize <= sliceSize) {
          executableRanges.add((fileOffset, fileOffset + fileSize));
        }
      } else if (commandType == 0x1 && !is64Bit && commandSize >= 56) {
        final segment = _readBytesAt(file, commandOffset, 56);
        final fileOffset =
            _readUnsigned(segment, 32, 4, littleEndian: littleEndian);
        final fileSize =
            _readUnsigned(segment, 36, 4, littleEndian: littleEndian);
        final protections =
            _readUnsigned(segment, 44, 4, littleEndian: littleEndian);
        if (protections & 4 != 0 &&
            fileSize > 0 &&
            fileOffset + fileSize <= sliceSize) {
          executableRanges.add((fileOffset, fileOffset + fileSize));
        }
      }
      commandOffset += commandSize;
    }
    return commandOffset == commandsEnd &&
        entryOffset >= 0 &&
        executableRanges
            .any((range) => entryOffset >= range.$1 && entryOffset < range.$2);
  }

  bool _hasValidPeHeader(File file) {
    final fileLength = file.lengthSync();
    if (fileLength < 64) return false;
    final handle = file.openSync();
    try {
      final dosHeader = handle.readSync(64);
      if (!_bytesStartWith(dosHeader, const [0x4d, 0x5a])) return false;
      final peOffset = _readUnsigned(dosHeader, 60, 4, littleEndian: true);
      if (peOffset < 64 || peOffset + 24 > fileLength) return false;
      handle.setPositionSync(peOffset);
      final peHeader = handle.readSync(24);
      if (!_bytesStartWith(peHeader, const [0x50, 0x45, 0, 0])) return false;
      final sectionCount = _readUnsigned(peHeader, 6, 2, littleEndian: true);
      final optionalSize = _readUnsigned(peHeader, 20, 2, littleEndian: true);
      final imageCharacteristics =
          _readUnsigned(peHeader, 22, 2, littleEndian: true);
      final optionalOffset = peOffset + 24;
      if (sectionCount == 0 ||
          imageCharacteristics & 0x0002 == 0 ||
          imageCharacteristics & 0x2000 != 0 ||
          optionalSize < 96 ||
          optionalOffset + optionalSize > fileLength) {
        return false;
      }
      handle.setPositionSync(optionalOffset);
      final optionalHeader = handle.readSync(optionalSize);
      final optionalMagic =
          _readUnsigned(optionalHeader, 0, 2, littleEndian: true);
      final entryPoint =
          _readUnsigned(optionalHeader, 16, 4, littleEndian: true);
      final minimumOptionalSize = optionalMagic == 0x10b
          ? 96
          : optionalMagic == 0x20b
              ? 112
              : optionalSize + 1;
      if (optionalSize < minimumOptionalSize || entryPoint == 0) return false;
      final sectionOffset = optionalOffset + optionalSize;
      final sectionTableSize = sectionCount * 40;
      if (sectionOffset + sectionTableSize > fileLength) return false;
      handle.setPositionSync(sectionOffset);
      final sections = handle.readSync(sectionTableSize);
      for (var i = 0; i < sectionCount; i++) {
        final offset = i * 40;
        final rawSize =
            _readUnsigned(sections, offset + 16, 4, littleEndian: true);
        final rawOffset =
            _readUnsigned(sections, offset + 20, 4, littleEndian: true);
        final virtualSize =
            _readUnsigned(sections, offset + 8, 4, littleEndian: true);
        final virtualAddress =
            _readUnsigned(sections, offset + 12, 4, littleEndian: true);
        final characteristics =
            _readUnsigned(sections, offset + 36, 4, littleEndian: true);
        if (characteristics & 0x20000000 != 0 &&
            rawSize > 0 &&
            rawOffset + rawSize <= fileLength &&
            entryPoint >= virtualAddress &&
            entryPoint - virtualAddress < rawSize &&
            entryPoint <
                virtualAddress +
                    (virtualSize > rawSize ? virtualSize : rawSize)) {
          return true;
        }
      }
      return false;
    } finally {
      handle.closeSync();
    }
  }

  List<int> _readBytesAt(File file, int offset, int length) {
    if (offset < 0 || length < 0 || offset + length > file.lengthSync()) {
      return const [];
    }
    final handle = file.openSync();
    try {
      handle.setPositionSync(offset);
      return handle.readSync(length);
    } finally {
      handle.closeSync();
    }
  }

  bool _bytesStartWith(List<int> bytes, List<int> prefix) =>
      bytes.length >= prefix.length &&
      List.generate(prefix.length, (index) => bytes[index] == prefix[index])
          .every((matches) => matches);

  int _readUnsigned(List<int> bytes, int offset, int length,
      {required bool littleEndian}) {
    var value = 0;
    for (var i = 0; i < length; i++) {
      final byte = bytes[offset + (littleEndian ? i : length - i - 1)];
      value |= byte << (i * 8);
    }
    return value;
  }

  bool _isUpdateExecutableName(String name) =>
      Platform.isWindows ? name.toLowerCase().endsWith('.exe') : true;

  @visibleForTesting
  String findExecutableForTesting(String dirPath,
          {String? currentExecutableName}) =>
      _findExecutable(dirPath, currentExecutableName: currentExecutableName);

  /// Windows 更新脚本 (.bat)
  Future<String> _createWindowsUpdateScript(
      String installDir, String updateDir, String extractedExe) async {
    final exeName = _fileName(extractedExe);
    final scriptContent = '''@echo off
timeout /t 3 /nobreak > nul
taskkill /f /im $exeName 2>nul
xcopy /E /Y "$updateDir\\*" "$installDir\\"
if errorlevel 1 exit /b %errorlevel%
rmdir /S /Q "$updateDir"
start "" "$installDir\\$exeName"
del "%~f0"
''';
    final scriptFile = File('${updateDir}_update.bat');
    await scriptFile.writeAsString(scriptContent);
    return scriptFile.path;
  }

  @visibleForTesting
  Future<String> createWindowsUpdateScriptForTesting(
          String installDir, String updateDir, String extractedExe) =>
      _createWindowsUpdateScript(installDir, updateDir, extractedExe);

  /// macOS/Linux 更新脚本 (.sh)
  Future<String> _createUnixUpdateScript(
      String installDir, String updateDir, String extractedExe) async {
    final exeName = _fileName(extractedExe);
    final exePath = '$installDir/$exeName';
    final scriptContent = '''#!/bin/bash
sleep 3
pkill -9 "$exeName" 2>/dev/null
cp -R "$updateDir/"* "$installDir/" || exit \$?
rm -rf -- "$updateDir"
chmod +x "$exePath"
"$exePath" &
rm -- "\$0"
''';
    final scriptFile = File('${updateDir}_update.sh');
    await scriptFile.writeAsString(scriptContent);
    // 设置执行权限
    await Process.run('chmod', ['+x', scriptFile.path]);
    return scriptFile.path;
  }

  @visibleForTesting
  Future<String> createUnixUpdateScriptForTesting(
          String installDir, String updateDir, String extractedExe) =>
      _createUnixUpdateScript(installDir, updateDir, extractedExe);

  /// Retries installation of the already-downloaded file.
  ///
  /// Sets [UpdateState.isInstalling] to provide visual feedback in the UI,
  /// then calls [installDownloadedFile]. Resets [UpdateState.isInstalling] to
  /// `false` after the install attempt completes (success or failure).
  ///
  /// This is used by the update dialog's "打开安装包" button when the user
  /// wants to open an already-downloaded installer again.
  Future<void> retryInstall() async {
    state = state.copyWith(isInstalling: true, clearDownloadError: true);
    try {
      await installDownloadedFile();
      if (state.downloadError == null) {
        await _clearPersistedDownloadedPackage(deleteFile: false);
      }
    } finally {
      state = state.copyWith(isInstalling: false);
    }
  }

  /// Deletes the downloaded installer file at [state.downloadedFilePath].
  ///
  /// This is called after the installer process has been launched:
  /// - For direct installers (.exe/.msi etc.): called immediately after
  ///   [Process.start] returns, best-effort deletion.
  /// - For zip self-update: the file is cleaned up on next app startup via
  ///   [cleanupStaleInstallerFiles].
  ///
  /// Does nothing if [state.downloadedFilePath] is null, empty, or the
  /// file does not exist. Errors are silently caught.
  Future<void> cleanupDownloadedFile() async {
    final path = state.downloadedFilePath;
    if (path == null || path.isEmpty) return;
    final operation = OperationLog.start(
      OperationLogModule.update,
      OperationLogAction.delete,
    );
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
      await _clearPersistedDownloadedPackage(deleteFile: false);
      operation.success();
    } catch (e) {
      // File may still be in use (e.g., installer process is reading it).
      // It will be cleaned up on next startup.
      operation.fail(e);
    }
  }

  /// Persists the downloaded file path to SharedPreferences so it can be
  /// cleaned up on the next app startup if the file was not deleted before.
  Future<void> _saveDownloadedFilePath() async {
    final path = state.downloadedFilePath;
    if (path == null || path.isEmpty) return;
    final operation = OperationLog.start(
      OperationLogModule.update,
      OperationLogAction.save,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDownloadedFilePathKey, path);
      await prefs.setString(
          _kDownloadedAttemptIdKey, state.updateAttemptId ?? '');
      await prefs.setString(
        _kDownloadedVersionKey,
        _downloadTargetVersion ?? state.latestVersion ?? '',
      );
      operation.success();
    } catch (e) {
      operation.fail(e);
    }
  }

  /// Cleans up stale installer files from a previous update session.
  ///
  /// Called on app startup ([Application._runPostStartupTasks]). Reads the
  /// persisted file path from SharedPreferences, deletes the file if it
  /// exists, and removes the key from SharedPreferences.
  ///
  /// This handles the case where:
  /// - The app was restarted after a zip self-update.
  /// - The installer file could not be deleted immediately after launch
  ///   (file in use).
  /// - The user launched the app after a manual update.
  Future<void> cleanupStaleInstallerFiles({
    Map<String, String> resumableAttempts = const {},
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.update,
      OperationLogAction.delete,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      final path = prefs.getString(_kDownloadedFilePathKey);
      if (path == null || path.isEmpty) {
        operation.cancel();
        return;
      }

      final file = File(path);
      final attemptId = prefs.getString(_kDownloadedAttemptIdKey);
      final downloadedVersion = prefs.getString(_kDownloadedVersionKey);
      final installedVersion = _parseInstalledVersion(
        debugAppVersionOverride ?? appVersion,
      );
      final packageVersion = _parseInstalledVersion(downloadedVersion ?? '');
      if (await file.exists() &&
          attemptId != null &&
          attemptId.isNotEmpty &&
          resumableAttempts[attemptId] == downloadedVersion &&
          packageVersion != null &&
          installedVersion != null &&
          packageVersion > installedVersion) {
        // Keep only packages with a matching unread update-ready event. The
        // tap resolver validates the package before restoring its install UI.
        operation.cancel();
        return;
      }
      if (await file.exists()) {
        await file.delete();
        debugPrint('[UpdateNotifier] Cleaned up stale installer: $path');
      }
      // Remove the key regardless (file may have already been deleted).
      await prefs.remove(_kDownloadedFilePathKey);
      await prefs.remove(_kDownloadedAttemptIdKey);
      await prefs.remove(_kDownloadedVersionKey);
      operation.success();
    } catch (e) {
      operation.fail(e);
    }
  }

  Future<bool> restoreCompletedUpdateAttempt({
    required String attemptId,
    required String version,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_kDownloadedAttemptIdKey) != attemptId ||
          prefs.getString(_kDownloadedVersionKey) != version) {
        return false;
      }
      final installedVersion =
          _parseInstalledVersion(debugAppVersionOverride ?? appVersion);
      final packageVersion = _parseInstalledVersion(version);
      if (installedVersion == null ||
          packageVersion == null ||
          packageVersion <= installedVersion) {
        await _clearPersistedDownloadedPackage(deleteFile: true);
        return false;
      }
      final path = prefs.getString(_kDownloadedFilePathKey);
      if (path == null || path.isEmpty) return false;
      final file = File(path);
      if (!await file.exists()) return false;
      await _validateStagedPackage(file, p.basename(file.path));
      _downloadTargetVersion = version;
      state = state.copyWith(
        updateAvailable: true,
        latestVersion: version,
        updateAttemptId: attemptId,
        downloadComplete: true,
        downloadedFilePath: path,
        isDownloading: false,
        downloadInBackground: false,
        clearDownloadError: true,
        isInstalling: false,
      );
      return true;
    } catch (error) {
      debugPrint(
          '[UpdateNotifier] Could not restore downloaded update: $error');
      return false;
    }
  }

  bool restoreFailedUpdateAttempt({
    required String attemptId,
    required String version,
    required bool verificationFailed,
  }) {
    final installedVersion =
        (debugAppVersionOverride ?? appVersion).replaceFirst(RegExp(r'^v'), '');
    final failedVersion = version.replaceFirst(RegExp(r'^v'), '');
    final installedVersionValue = _parseInstalledVersion(installedVersion);
    final failedVersionValue = _parseInstalledVersion(failedVersion);
    if (failedVersion.isEmpty ||
        failedVersionValue == null ||
        (installedVersionValue != null &&
            !(failedVersionValue > installedVersionValue)) ||
        (state.updateAttemptId != null && state.updateAttemptId != attemptId) ||
        state.isDownloading ||
        state.isVerifying ||
        state.downloadComplete ||
        state.isInstalling) {
      return false;
    }
    state = _resetState().copyWith(
      updateAvailable: true,
      latestVersion: failedVersion,
      updateAttemptId: attemptId,
      downloadComplete: false,
      isDownloading: false,
      downloadInBackground: false,
      downloadError: verificationFailed
          ? _localizations().appUpdateVerificationFailedStatus
          : _localizations().appUpdateFailedStatus,
    );
    return true;
  }

  /// Refreshes release metadata before retrying a restored failure so an old
  /// notification can never supply a stale download URL.
  Future<bool> retryFailedUpdate({
    required String attemptId,
    required String version,
  }) async {
    if (state.updateAttemptId != attemptId ||
        state.latestVersion != version ||
        state.downloadError == null ||
        state.downloadUrl != null ||
        state.isDownloading ||
        state.isVerifying ||
        state.downloadComplete ||
        state.isInstalling) {
      return false;
    }

    final verificationFailed = state.downloadError ==
        _localizations().appUpdateVerificationFailedStatus;
    await checkForUpdate(silent: false, manual: true);
    if (state.error != null) {
      return restoreFailedUpdateAttempt(
        attemptId: attemptId,
        version: version,
        verificationFailed: verificationFailed,
      );
    }
    if (state.updateAttemptId != null && state.updateAttemptId != attemptId) {
      return false;
    }
    final matchingReleaseIndex = state.availableVersions?.indexWhere(
          (release) => release.version == version,
        ) ??
        -1;
    if (matchingReleaseIndex < 0) return false;

    selectVersion(matchingReleaseIndex);
    if (state.latestVersion != version || state.downloadUrl == null)
      return false;
    await downloadUpdate(targetVersion: version);
    return true;
  }

  Future<void> _clearPersistedDownloadedPackage(
      {required bool deleteFile}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final path = prefs.getString(_kDownloadedFilePathKey);
      if (deleteFile && path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      await prefs.remove(_kDownloadedFilePathKey);
      await prefs.remove(_kDownloadedAttemptIdKey);
      await prefs.remove(_kDownloadedVersionKey);
    } catch (error) {
      debugPrint(
          '[UpdateNotifier] Could not clear saved update package: $error');
    }
  }

  /// Android 专用：通过 FileProvider 生成 content:// URI 并触发安装
  ///
  /// Native side ([MainActivity.kt]) returns `"ok"` on success or throws a
  /// [PlatformException] on failure. Its stable error code is mapped to a
  /// localized message here; platform exception prose is never shown to users.
  ///
  /// Before launching the installer, saves a [pending_update_restart] flag in
  /// SharedPreferences AND sets the in-memory flag.  These are checked by the
  /// startup/lifecycle code to detect the "reopen after update" scenario and
  /// handle it gracefully (avoiding crashes caused by stale state or
  /// data inconsistency between the old and new APK).
  Future<void> _installOnAndroid(String filePath) async {
    // Save flags BEFORE launching the installer, so they survive a
    // potential process kill during APK installation.
    // Only set the in-memory flag AFTER the SharedPreferences write succeeds,
    // ensuring both flags are consistent.
    bool prefsOk = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      prefsOk = await prefs.setBool(_kPendingUpdateRestartKey, true);
    } catch (_) {}
    _pendingRestartInMemory = prefsOk;
    if (!prefsOk) {
      await _clearPendingRestartFlags();
      state = state.copyWith(
        downloadError: _localizations().startupSafetyUpdateAttemptUnavailable,
      );
      return;
    }

    try {
      const channel = MethodChannel('com.johntsui.stroom/install');
      await channel.invokeMethod<String>('installApk', {
        'filePath': filePath,
      });
      // Success — native side successfully launched the package installer.
      // No error to report.
    } on PlatformException catch (e) {
      // Install failed — clear both flags to prevent false "update complete" dialog
      await _clearPendingRestartFlags();
      state = state.copyWith(
        downloadError: switch (e.code) {
          'ACTIVITY_NOT_FOUND' =>
            _localizations().updateApkInstallerUnavailable,
          'SECURITY_EXCEPTION' =>
            _localizations().updateApkInstallPermissionDenied,
          _ => _localizations().updateApkInstallFailedNoDetails,
        },
      );
    } catch (e) {
      // Install failed — clear both flags
      await _clearPendingRestartFlags();
      state = state.copyWith(
        downloadError: _localizations().updateInstallFailed(e),
      );
    }
  }

  /// Clears both the SharedPreferences and in-memory pending-restart flags.
  /// Called when the install attempt fails or is cancelled.
  Future<void> _clearPendingRestartFlags() async {
    _pendingRestartInMemory = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kPendingUpdateRestartKey);
    } catch (_) {}
  }
}
