import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:archive/archive.dart' hide ZLibDecoder;
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;
import 'package:uuid/uuid.dart';

import 'attachment_recovery.dart';
import '../catcatch/models/media_kind.dart'
    show CatCatchMediaKind, catCatchMediaKindFromPath;
import 'backup_location_manager.dart';
import 'backup_service_shared.dart';
import '../l10n/app_localizations.dart';
import '../widgets/backup_operation_error_dialog.dart';
import 'browser_cookie_service.dart';
import 'browser_profile_service.dart';
import 'data_migration_service.dart';
import 'directory_cutover_migration.dart';
import 'directory_library.dart';
import 'task_references.dart';
import '../utils/file_picker_utils.dart';
import '../utils/file_manifest.dart' show AudioRecord;
import '../utils/directory_store.dart';
import '../utils/directory_file_kind.dart';
import 'directory_mode.dart';
import 'manifest_database.dart';
import 'startup_data_validation_unavailable.dart';
import 'startup_preferences.dart';
import 'storage_service.dart';
import '../anki/database/anki_database.dart';
import '../anki/sync/anki_media_sync.dart';
import '../utils/app_version.dart';
import '../utils/atomic_file.dart';
import '../utils/backup_archive_path.dart';
import '../utils/system_pick_utils.dart';
import '../utils/startup_migration_lock.dart';
import '../utils/web_file_store.dart';
import 'app_log_service.dart';
import '../catcatch/models/catcatch_task.dart' show CatCatchTask;
import '../providers/background_task_provider.dart' show BackgroundTask;
import '../providers/task_provider_shared.dart' show SynthesisTask;
import '../task_flow/models/task_flow_definition.dart' show TaskFlowDefinition;
import '../task_flow/models/task_flow_execution.dart' show TaskFlowExecution;
import '../task_flow/models/flow_payload.dart' show FlowPayload;
import '../task_flow/services/flow_temporary_artifact_storage.dart'
    show FlowTemporaryArtifactStorage;

/// Exception thrown when a backup operation is cancelled.
class BackupCancelledException implements Exception {
  final String message;
  const BackupCancelledException([this.message = '备份操作已取消']);

  @override
  String toString() => message;
}

/// Exception thrown when a backup file fails validation BEFORE any
/// existing data is touched (invalid/corrupt archive, manifest, JSON).
///
/// 调用方可用 `is BackupValidationException` 区分"恢复开始前就失败"
/// （未删除任何数据，无需重启）与"恢复中途失败"（可能已部分清除）。
class BackupValidationException implements Exception {
  final String message;
  const BackupValidationException(this.message);

  @override
  String toString() => message;
}

Map<String, List<String>> _legacyAudioCompanions(Iterable<String> paths) {
  final candidates = <String, List<String>>{};
  for (final path in paths) {
    if (!path.toLowerCase().endsWith('.txt')) continue;
    final primary = path.substring(0, path.length - 4);
    candidates.putIfAbsent(primary, () => []).add(path);
  }
  return candidates;
}

String? _legacyAudioCompanionName(
  String primary,
  Map<String, List<String>> companions,
) {
  final matches = companions[primary] ?? const <String>[];
  if (matches.length > 1) {
    throw BackupValidationException(
      'Ambiguous audio source companion for $primary',
    );
  }
  return matches.isEmpty ? null : matches.single;
}

String? _legacyAudioSourceText(Map raw) {
  final camelCase = raw['sourceText'];
  if (camelCase is String && camelCase.isNotEmpty) return camelCase;
  final snakeCase = raw['source_text'];
  return snakeCase is String && snakeCase.isNotEmpty ? snakeCase : null;
}

/// Exception thrown when a data operation cannot safely begin before any
/// existing data is touched.
class DataManagementPreflightException implements Exception {
  final String message;
  const DataManagementPreflightException(this.message);

  @override
  String toString() => message;
}

class _RestoreTemporaryArtifactCleanupException extends StateError {
  _RestoreTemporaryArtifactCleanupException()
      : super(
          'Restore completed, but some replaced TaskFlow temporary artifacts '
          'could not be removed.',
        );
}

/// 恢复中途（已删除选中类别的现有数据之后）发现归档条目损坏时抛出。
///
/// 与 [BackupValidationException] 区分：校验期失败意味着"什么都没动"，
/// 而此异常意味着恢复可能已部分完成，调用方必须提示用户重启应用。
/// 由流式恢复的条目解压层抛出，校验期调用方将其包装为
/// [BackupValidationException]。
class _RestoreEntryCorruptException implements Exception {
  final String message;
  const _RestoreEntryCorruptException(this.message);

  @override
  String toString() => message;
}

typedef _RestoreCollisionCandidate = ({
  String destination,
  String sourcePath,
  String normalizedSourcePath,
  String targetDirectory,
  String targetPath,
  String relativePath,
  String fileName,
  bool isAttachment,
  bool normalizationInsensitive,
});

class _RestorePathOverlapIndex {
  final Map<String, String> originalPathsByComparablePath;
  final List<String> sortedComparablePaths;

  _RestorePathOverlapIndex(Iterable<String> paths, String Function(String) key)
      : originalPathsByComparablePath = {
          for (final path in paths) key(path): path,
        },
        sortedComparablePaths = [] {
    sortedComparablePaths.addAll(originalPathsByComparablePath.keys);
    sortedComparablePaths.sort();
  }

  String? exactOrAncestor(String path) {
    final exact = originalPathsByComparablePath[path];
    if (exact != null) return exact;
    final segments = path.split('/');
    for (var length = segments.length - 1; length > 0; length--) {
      final ancestor = segments.take(length).join('/');
      final original = originalPathsByComparablePath[ancestor];
      if (original != null) return original;
    }
    return null;
  }

  bool hasDescendant(String path) {
    final prefix = '$path/';
    var low = 0;
    var high = sortedComparablePaths.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (sortedComparablePaths[middle].compareTo(prefix) < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low < sortedComparablePaths.length &&
        sortedComparablePaths[low].startsWith(prefix);
  }

  bool hasEqualOrDescendant(String path) =>
      originalPathsByComparablePath.containsKey(path) || hasDescendant(path);
}

// Keep distinct source indices even when two aliases share a destination.
// Native keys only narrow the search. The device probe remains authoritative.
class _AttachmentPathIndex {
  final _children = <String, _AttachmentPathIndex>{};
  final _byKey = <String, List<_AttachmentPathIndex>>{};
  final _exact = <int>[];
  final _descendants = <int>[];

  void add(Map<String, Set<String>> keys, List<String> parts, int index) {
    var node = this;
    for (final part in parts) {
      node._descendants.add(index);
      node = node._children.putIfAbsent(part, () {
        final child = _AttachmentPathIndex();
        for (final key in keys[part]!) {
          (node._byKey[key] ??= []).add(child);
        }
        return child;
      });
    }
    node._exact.add(index);
  }

  Iterable<int> overlaps(
      Map<String, Set<String>> keys, List<String> parts) sync* {
    var candidates = {this};
    for (final part in parts) {
      candidates = {
        for (final node in candidates)
          for (final key in keys[part]!) ...?node._byKey[key],
      };
      if (candidates.isEmpty) return;
      for (final node in candidates) {
        yield* node._exact;
      }
    }
    for (final node in candidates) {
      yield* node._descendants;
    }
  }
}

class _UnifiedLibraryFilesSnapshot {
  Future<Map<String, DirectoryFileStat>>? _scan;
  Future<Set<String>>? _audioOnlyPaths;

  Future<Map<String, DirectoryFileStat>> scan() => _scan ??= _scanStore();

  Future<Set<String>> audioOnlyPaths(DirectoryStore store) =>
      _audioOnlyPaths ??= _scanAudioOnlyPaths(store);

  Future<Set<String>> _scanAudioOnlyPaths(DirectoryStore store) async =>
      DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
        store,
        (await scan()).keys,
      );

  Future<Map<String, DirectoryFileStat>> _scanStore() async =>
      (await DirectoryMode.store('files')).scanFiles();
}

// ====================================================================
// BackupSelection — 选择性备份/恢复的数据类别
// ====================================================================
//
// 用于手动操作时选择要备份或恢复的数据类别。
// 私有启动快照使用 structuredOnly 选择。
//
// 【重要】该类字段变更说明：
// - v1: conversations(聊天记录和设置) + attachments(附件)
// - v2: 将 conversations 拆分为 chatRecordsAndAttachments(聊天记录和附件)
//       和 settings(设置)，attachments 合并到 chatRecordsAndAttachments
// ====================================================================

/// 备份/恢复的选择项。
///
/// 每个 bool 字段表示是否包含对应的数据类别。
/// 所有字段默认为 `true`（全量）。
class BackupSelection {
  /// 聊天记录和附件（聊天相关Preferences + 附件文件）
  final bool chatRecordsAndAttachments;

  /// 设置（设置相关Preferences）
  final bool settings;

  /// 图片文件（pictures/）
  final bool pictures;

  /// 音频文件（tts_audio/）
  final bool audio;

  /// 视频文件（videos/）
  final bool videos;

  /// 文本文件（texts/）
  final bool texts;

  /// 任务、流程配置、流程附件、CatCatch 文件和任务列表状态。
  final bool tasks;

  /// Anki 闪卡原始数据库（collection.anki2）
  final bool ankiData;

  /// 内置浏览器Cookies及平台支持的网站数据
  final bool browserCookies;

  /// 是否包含媒体文件与附件文件（图片/音频/视频/文本/附件本体）。
  ///
  /// 默认 true（手动备份全量）。设为 false 时只收集结构化数据：
  /// 媒体**记录**（stroom_manifest.json）与聊天记录照常打包，
  /// 但媒体/附件**文件**不进备份 —— 用于私有目录结构化快照
  /// （文件是内容寻址的，损坏风险低；结构化数据才是损坏高发区）。
  final bool includeMediaFiles;

  const BackupSelection({
    this.chatRecordsAndAttachments = true,
    this.settings = true,
    this.pictures = true,
    this.audio = true,
    this.videos = true,
    this.texts = true,
    this.tasks = true,
    this.ankiData = true,
    this.browserCookies = true,
    this.includeMediaFiles = true,
  });

  /// 全量选择（所有类别）。
  static const all = BackupSelection();

  /// 结构化数据快照选择：保留结构化数据，排除媒体/附件文件和浏览器Cookies。
  static const structuredOnly = BackupSelection(
    includeMediaFiles: false,
    browserCookies: false,
  );

  /// 根据选择结果返回包含的类别名称列表（用于 UI 显示）。
  List<String> get selectedLabels {
    final labels = <String>[];
    if (chatRecordsAndAttachments) labels.add('聊天记录和附件');
    if (settings) labels.add('设置');
    if (pictures) labels.add('图片');
    if (audio) labels.add('音频');
    if (videos) labels.add('视频');
    if (texts) labels.add('文本');
    if (tasks) labels.add('任务');
    if (ankiData) labels.add('Anki闪卡数据');
    if (browserCookies) labels.add('内置浏览器数据');
    return labels;
  }

  Set<String> get selectedPartIds => {
        if (chatRecordsAndAttachments) DataParts.chat,
        if (settings) DataParts.settings,
        if (pictures) DataParts.pictures,
        if (audio) DataParts.audio,
        if (videos) DataParts.videos,
        if (texts) DataParts.texts,
        if (tasks) DataParts.tasks,
        if (ankiData) DataParts.anki,
        if (browserCookies) DataParts.browserCookies,
      };
}

// ====================================================================
// BackupService — 数据备份与恢复
// ====================================================================
//
// 将应用数据导出为 zip 文件，或从 zip 文件恢复。
// 原生平台流式读写归档；Web 平台在内存中构建/解析，避免使用
// 不受支持的 dart:io File/Directory。
// ====================================================================

class BackupService {
  static int? _lastBackupFileTimestampSeconds;
  @visibleForTesting
  static bool? restorePathsCaseInsensitiveForTesting;
  @visibleForTesting
  static bool? restorePathsNormalizationInsensitiveForTesting;
  @visibleForTesting
  static bool? restorePathsCaseExpansionInsensitiveForTesting;
  @visibleForTesting
  static bool? restorePathsWindowsNameNormalizationInsensitiveForTesting;
  @visibleForTesting
  static String? restoreAppDirectoryForTesting;
  @visibleForTesting
  static Future<DirectorySnapshot> Function()?
      debugLegacyRestoreSnapshotForTesting;
  @visibleForTesting
  static bool restorePathsWindowsSeparatorsForTesting = false;
  @visibleForTesting
  static void Function(int entryIndex)? beforeRestoreBinaryPublishForTesting;
  @visibleForTesting
  static bool skipRestoreRollbackForTesting = false;
  static const _restoreRollbackDirectoryPrefix = '.stroom-restore-rollback-';
  static const _webRestoreRollbackPrefix = '.stroom-restore-rollback-web-';
  static const _webRestoreRollbackUuid = Uuid();
  static const _restoreInProgressMarker = 'restore-in-progress';
  static const _startupPreferenceRestoreMarker = 'startup-preferences';
  static const _sharedPreferenceRestoreMarker = 'shared-preferences';
  static const _audioDraftsDirectory = 'audio_drafts';
  static const _unifiedUnknownFilesArchivePrefix = 'unclassified_files';
  static final _audioRecordingDraftFileName = RegExp(
    r'^recording_\d+\.m4a$',
    caseSensitive: false,
  );
  static const _catCatchRuntimeSubdirectories = [
    'downloads',
    '.progress',
    'converted',
  ];

  BackupService._();

  static Future<String> createBackup({
    required String outputPath,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    AttachmentExportCheck? attachmentCheck,
    BackupSelection selection = BackupSelection.all,
    bool useStartupPreferenceAdapter = false,
  }) {
    return _createBackup(
      attachmentCheck: attachmentCheck,
      outputPath: outputPath,
      onProgress: onProgress,
      isCancelled: isCancelled,
      selection: selection,
      useStartupPreferenceAdapter: useStartupPreferenceAdapter,
    );
  }

  static Future<String> _createBackup({
    required String outputPath,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    AttachmentExportCheck? attachmentCheck,
    BackupSelection selection = BackupSelection.all,
    bool useStartupPreferenceAdapter = false,
    bool skipMissingSelectedFiles = false,
  }) async {
    final operationClock = Stopwatch()..start();
    await AppLogService.info(
      'BackupService',
      'createBackup: start, selectedCategories=${selection.selectedLabels.length}, '
          'includeMediaFiles=${selection.includeMediaFiles}',
    );
    try {
      if (kIsWeb) {
        throw UnsupportedError(
          'createBackup is not available on web. Use exportBackup instead.',
        );
      }
      if (isCancelled != null && isCancelled()) {
        throw const BackupCancelledException();
      }
      // Rollback snapshots must preserve raw preferences without projecting
      // repairs into the very snapshot needed to undo a restore.
      if (attachmentCheck == null &&
          !skipMissingSelectedFiles &&
          !useStartupPreferenceAdapter) {
        attachmentCheck = await checkExportAttachments(selection);
        if (attachmentCheck != null && attachmentCheck.issueCount > 0) {
          throw const FileSystemException('Attachment verification incomplete');
        }
      }
      // 使用流式写入：逐个文件处理并直接写入磁盘，
      // 峰值内存从 O(总备份大小) 降低到 O(最大单文件大小)。
      await _createBackupStreaming(
        attachmentCheck: attachmentCheck,
        outputPath: outputPath,
        onProgress: onProgress,
        isCancelled: isCancelled,
        selection: selection,
        useStartupPreferenceAdapter: useStartupPreferenceAdapter,
        skipMissingSelectedFiles: skipMissingSelectedFiles,
      );
      await AppLogService.info(
        'BackupService',
        'createBackup: success, elapsedMs=${operationClock.elapsedMilliseconds}',
      );
      return outputPath;
    } on BackupCancelledException {
      await AppLogService.info(
        'BackupService',
        'createBackup: cancelled, elapsedMs=${operationClock.elapsedMilliseconds}',
      );
      rethrow;
    } catch (error, stackTrace) {
      await AppLogService.error(
        'BackupService',
        'createBackup: failed, elapsedMs=${operationClock.elapsedMilliseconds}',
        error.runtimeType,
        stackTrace,
      );
      rethrow;
    }
  }

  static Future<void> restoreBackup(
    String zipPath, {
    void Function(double progress)? onProgress,
    BackupSelection selection = BackupSelection.all,
    bool skipPostRestoreMigration = false,
    bool skipMissingCategories = false,
    bool trustEmptyLegacyTaskPayloads = false,
    bool useStartupPreferenceAdapter = false,
  }) async {
    final operationClock = Stopwatch()..start();
    await AppLogService.info(
      'BackupService',
      'restoreBackup: start, selectedCategories=${selection.selectedLabels.length}',
    );
    try {
      if (kIsWeb) {
        throw UnsupportedError(
          'restoreBackup is not available on web. Use importBackup instead.',
        );
      }
      // 流式恢复：只解析中央目录 + 按条目分块解压落盘，
      // 峰值内存 O(块大小)，不再把整个备份包 readAsBytes 进内存。
      await _restoreFromZipFile(
        zipPath,
        onProgress: onProgress,
        selection: selection,
        skipPostRestoreMigration: skipPostRestoreMigration,
        skipMissingCategories: skipMissingCategories,
        trustEmptyLegacyTaskPayloads: trustEmptyLegacyTaskPayloads,
        useStartupPreferenceAdapter: useStartupPreferenceAdapter,
      );
      await AppLogService.info(
        'BackupService',
        'restoreBackup: success, elapsedMs=${operationClock.elapsedMilliseconds}',
      );
    } catch (error, stackTrace) {
      await AppLogService.error(
        'BackupService',
        'restoreBackup: failed, elapsedMs=${operationClock.elapsedMilliseconds}',
        error.runtimeType,
        stackTrace,
      );
      rethrow;
    }
  }

  /// Rolls back a restore interrupted by process termination.
  ///
  /// A completed snapshot is marked immediately before selected data can be
  /// changed. The marker remains until the restore (or its in-process rollback)
  /// completes, so startup can safely replay the snapshot after a crash.
  static Future<void> recoverInterruptedRestores() async {
    if (kIsWeb || WebFileStore.isTestMode) {
      await _recoverInterruptedWebStoreRestores();
      return;
    }

    final appDirectory = Directory(await AppStorage.directory);
    if (!(await appDirectory.exists())) return;

    await for (final entity in appDirectory.list(followLinks: false)) {
      if (entity is! Directory ||
          !p
              .basename(entity.path)
              .startsWith(_restoreRollbackDirectoryPrefix)) {
        continue;
      }
      final marker = File(p.join(entity.path, _restoreInProgressMarker));
      if (!(await marker.exists())) {
        // Snapshot creation had not finished, so the restore had not begun.
        await entity.delete(recursive: true);
        continue;
      }

      final archivePath = p.join(entity.path, 'pre-restore.zip');
      if (!(await File(archivePath).exists())) {
        throw StateError(
          'Interrupted restore recovery archive is missing: $archivePath',
        );
      }
      final markerContents = await marker.readAsString();
      final bool useStartupPreferenceAdapter;
      final BackupSelection originalSelection;
      final BackupSelection recoverySelection;
      final bool skipMissingCategories;
      if (markerContents == _startupPreferenceRestoreMarker ||
          markerContents == _sharedPreferenceRestoreMarker) {
        final legacyState = await _readSnapshotSelection(archivePath);
        useStartupPreferenceAdapter =
            markerContents == _startupPreferenceRestoreMarker;
        originalSelection = legacyState.selection;
        recoverySelection = legacyState.availableSelection;
        skipMissingCategories = legacyState.skipMissingCategories;
      } else {
        final recoveryState = _parseRestoreRecoveryMarker(markerContents);
        final archiveState = await _readSnapshotSelection(archivePath);
        final recordedSnapshotSelection = recoveryState.snapshotSelection;
        if (recordedSnapshotSelection != null &&
            !_sameRestoreSelection(
              recordedSnapshotSelection,
              archiveState.selection,
            )) {
          throw const FormatException(
            'Interrupted restore marker does not match its archive.',
          );
        }
        if (!(_restoreSelectionIsSubset(
          archiveState.selection,
          recoveryState.selection,
        ))) {
          throw const FormatException(
            'Interrupted restore archive exceeds its selected categories.',
          );
        }
        useStartupPreferenceAdapter = recoveryState.useStartupPreferenceAdapter;
        originalSelection = recoveryState.selection;
        recoverySelection = archiveState.availableSelection;
        skipMissingCategories = archiveState.skipMissingCategories;
      }
      await _restoreFromZipFile(
        archivePath,
        selection: recoverySelection,
        skipMissingCategories: skipMissingCategories,
        skipPostRestoreMigration: true,
        useStartupPreferenceAdapter: useStartupPreferenceAdapter,
        skipAnkiMigrationMarkerInvalidation: true,
        skipAnkiSyncIndexClear: true,
        skipRollbackSnapshot: true,
        replaceBrowserCookiesExactly: true,
      );
      final absentSelection = _selectionDifference(
        originalSelection,
        recoverySelection,
      );
      if (absentSelection.selectedPartIds.isNotEmpty) {
        await clearSelectedData(
          absentSelection,
          useStartupPreferenceAdapter: useStartupPreferenceAdapter,
        );
      }
      await entity.delete(recursive: true);
    }
  }

  /// Read-only preflight for the Web startup lock fallback. A restore journal
  /// must never be replayed concurrently by tabs when origin-wide locks are
  /// unavailable.
  static Future<bool> hasInterruptedWebRestore() async =>
      (await WebFileStore.keysWithPrefix(_webRestoreRollbackPrefix)).isNotEmpty;

  /// Replays WebFileStore snapshots left by an interrupted selected restore.
  /// The journal marker is written only after every snapshot entry is durable.
  static Future<void> _recoverInterruptedWebStoreRestores() async {
    final keys = await WebFileStore.keysWithPrefix(_webRestoreRollbackPrefix);
    final journalIds = <String>{};
    for (final key in keys) {
      final remainder = key.substring(_webRestoreRollbackPrefix.length);
      final separator = remainder.indexOf('/');
      if (separator >= 0) journalIds.add(remainder.substring(0, separator));
    }

    for (final journalId in journalIds) {
      await _replayWebStoreRollbackJournal(journalId);
    }
  }

  static Future<void> _replayWebStoreRollbackJournal(
    String journalId, {
    Set<String>? publishedPaths,
  }) async {
    final journalPrefix = '$_webRestoreRollbackPrefix$journalId/';
    final marker = await WebFileStore.read('${journalPrefix}journal');
    if (marker == null) {
      // Snapshot creation had not committed, so live data was not touched.
      await _deleteWebStoreRollbackJournal(journalId);
      return;
    }

    final decoded = jsonDecode(utf8.decode(marker));
    if (decoded is! Map || !const {1, 2}.contains(decoded['version'])) {
      throw const FormatException('Invalid Web restore rollback journal.');
    }
    final hasArchive = decoded['version'] == 2;
    final selection = _parseRestoreSelection(decoded['selection']);
    bool selected(String key) =>
        _isSelectedWebStoreKey(key, selection) &&
        (!hasArchive || !_isDirectoryLibraryKey(key));
    final rawEntries = decoded['entries'];
    if (rawEntries is! List || rawEntries.any((entry) => entry is! String)) {
      throw const FormatException('Invalid Web restore rollback entries.');
    }
    final entries = <MapEntry<String, Uint8List>>[];
    for (var index = 0; index < rawEntries.length; index++) {
      final key = rawEntries[index] as String;
      if (!selected(key)) {
        throw const FormatException(
          'Web restore rollback journal contains an unselected key.',
        );
      }
      final bytes = await WebFileStore.read('${journalPrefix}data/$index');
      if (bytes == null) {
        throw const FormatException(
          'Web restore rollback journal snapshot entry is missing.',
        );
      }
      entries.add(MapEntry(key, bytes));
    }

    final restoredPaths = publishedPaths ?? <String>{};
    if (hasArchive && publishedPaths == null) {
      final archive = await WebFileStore.read('${journalPrefix}snapshot.zip');
      if (archive == null) {
        throw const FormatException('Missing Web restore rollback snapshot.');
      }
      await _restoreFromBytes(
        archive,
        publishedPaths: restoredPaths,
        selection: selection,
        skipPostRestoreMigration: true,
        skipMissingCategories: true,
        skipRollbackSnapshot: true,
        skipAnkiMigrationMarkerInvalidation: true,
        replaceBrowserCookiesExactly: true,
      );
    }
    for (final key in await WebFileStore.keysWithPrefix('')) {
      if (!key.startsWith(_webRestoreRollbackPrefix) && selected(key)) {
        await WebFileStore.delete(key);
      }
    }
    for (final entry in entries) {
      await WebFileStore.write(entry.key, entry.value);
    }
    if (hasArchive && kIsWeb) {
      await _reconcileRestoredTaskOutputVersions(
        selection,
        restoredPaths: restoredPaths,
      );
    }
    await _deleteWebStoreRollbackJournal(journalId);
  }

  static Future<void> _deleteWebStoreRollbackJournal(String journalId) async {
    final prefix = '$_webRestoreRollbackPrefix$journalId/';
    // The live restore or replay is complete. Remove the commit marker first
    // so an interruption during snapshot cleanup is treated as an orphan.
    await WebFileStore.delete('${prefix}journal');
    try {
      for (final key in await WebFileStore.keysWithPrefix(prefix)) {
        await WebFileStore.delete(key);
      }
    } catch (error) {
      // Leftover payloads are harmless without the marker and are retried at
      // startup. Cleanup failure must not roll back a completed restore.
      debugPrint('Web restore rollback journal cleanup deferred: $error');
    }
  }

  static Future<
      ({
        BackupSelection selection,
        BackupSelection availableSelection,
        bool skipMissingCategories,
      })> _readSnapshotSelection(String archivePath) async {
    final reader = _ZipStreamReader(archivePath);
    try {
      final manifestBytes = reader.readMetaFile('manifest.json');
      if (manifestBytes == null) {
        throw const BackupValidationException(
          'Interrupted restore archive has no manifest.',
        );
      }
      final decoded = jsonDecode(utf8.decode(manifestBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const BackupValidationException(
          'Interrupted restore manifest is invalid.',
        );
      }
      final declaredSelection = _selectionFromDeclaredParts(
        decoded['dataParts'],
      );
      final includeMediaFiles = decoded['includeMediaFiles'];
      if (includeMediaFiles != null && includeMediaFiles is! bool) {
        throw const BackupValidationException(
          'Interrupted restore media selection is invalid.',
        );
      }
      final selection = _selectionWithMediaFiles(
        declaredSelection ?? BackupSelection.all,
        includeMediaFiles ?? true,
      );
      Uint8List? readMetaFile(String name) => reader.readMetaFile(name);
      final metadata = _validateAndParseMetadata(
        readMetaFile,
        selection,
        archiveEntries: reader.entries.map((entry) => entry.name).toSet(),
        archiveEntrySizes: {
          for (final entry in reader.entries)
            entry.name: entry.uncompressedSize,
        },
        skipMissingCategories: true,
      );
      if (declaredSelection == null) {
        return (
          selection: selection,
          availableSelection: metadata.restoreSelection,
          skipMissingCategories: true,
        );
      }
      return (
        selection: selection,
        availableSelection: metadata.restoreSelection,
        skipMissingCategories: true,
      );
    } finally {
      reader.close();
    }
  }

  static BackupSelection _selectionWithMediaFiles(
    BackupSelection selection,
    bool includeMediaFiles,
  ) =>
      BackupSelection(
        chatRecordsAndAttachments: selection.chatRecordsAndAttachments,
        settings: selection.settings,
        pictures: selection.pictures,
        audio: selection.audio,
        videos: selection.videos,
        texts: selection.texts,
        tasks: selection.tasks,
        ankiData: selection.ankiData,
        browserCookies: selection.browserCookies,
        includeMediaFiles: includeMediaFiles,
      );

  static bool _sameRestoreSelection(
    BackupSelection first,
    BackupSelection second,
  ) =>
      first.chatRecordsAndAttachments == second.chatRecordsAndAttachments &&
      first.settings == second.settings &&
      first.pictures == second.pictures &&
      first.audio == second.audio &&
      first.videos == second.videos &&
      first.texts == second.texts &&
      first.tasks == second.tasks &&
      first.ankiData == second.ankiData &&
      first.browserCookies == second.browserCookies &&
      first.includeMediaFiles == second.includeMediaFiles;

  static bool _restoreSelectionIsSubset(
    BackupSelection subset,
    BackupSelection superset,
  ) =>
      (!subset.chatRecordsAndAttachments ||
          superset.chatRecordsAndAttachments) &&
      (!subset.settings || superset.settings) &&
      (!subset.pictures || superset.pictures) &&
      (!subset.audio || superset.audio) &&
      (!subset.videos || superset.videos) &&
      (!subset.texts || superset.texts) &&
      (!subset.tasks || superset.tasks) &&
      (!subset.ankiData || superset.ankiData) &&
      (!subset.browserCookies || superset.browserCookies) &&
      subset.includeMediaFiles == superset.includeMediaFiles;

  static BackupSelection _selectionDifference(
    BackupSelection original,
    BackupSelection snapshot,
  ) =>
      BackupSelection(
        chatRecordsAndAttachments: original.chatRecordsAndAttachments &&
            !snapshot.chatRecordsAndAttachments,
        settings: original.settings && !snapshot.settings,
        pictures: original.pictures && !snapshot.pictures,
        audio: original.audio && !snapshot.audio,
        videos: original.videos && !snapshot.videos,
        texts: original.texts && !snapshot.texts,
        tasks: original.tasks && !snapshot.tasks,
        ankiData: original.ankiData && !snapshot.ankiData,
        browserCookies: original.browserCookies && !snapshot.browserCookies,
        includeMediaFiles: original.includeMediaFiles,
      );

  static ({
    BackupSelection selection,
    BackupSelection? snapshotSelection,
    bool useStartupPreferenceAdapter,
  }) _parseRestoreRecoveryMarker(String contents) {
    final decoded = jsonDecode(contents);
    if (decoded is! Map) {
      throw const FormatException('Invalid interrupted restore marker.');
    }
    const versionOneKeys = {
      'version',
      'useStartupPreferenceAdapter',
      'selection',
    };
    final actualMarkerKeys = decoded.keys.toSet();
    final version = decoded['version'];
    const versionTwoKeys = {...versionOneKeys, 'snapshotSelection'};
    final expectedMarkerKeys = switch (version) {
      1 => versionOneKeys,
      2 => versionTwoKeys,
      _ => throw const FormatException(
          'Invalid interrupted restore marker version.',
        ),
    };
    if (actualMarkerKeys.length != expectedMarkerKeys.length ||
        !actualMarkerKeys.containsAll(expectedMarkerKeys)) {
      throw const FormatException('Invalid interrupted restore marker fields.');
    }
    final useStartupPreferenceAdapter = decoded['useStartupPreferenceAdapter'];
    if (useStartupPreferenceAdapter is! bool) {
      throw const FormatException('Incomplete interrupted restore marker.');
    }

    return (
      useStartupPreferenceAdapter: useStartupPreferenceAdapter,
      selection: _parseRestoreSelection(decoded['selection']),
      snapshotSelection: version == 2
          ? _parseRestoreSelection(decoded['snapshotSelection'])
          : null,
    );
  }

  static Map<String, bool> _restoreSelectionMarkerFields(
    BackupSelection selection,
  ) =>
      {
        'chatRecordsAndAttachments': selection.chatRecordsAndAttachments,
        'settings': selection.settings,
        'pictures': selection.pictures,
        'audio': selection.audio,
        'videos': selection.videos,
        'texts': selection.texts,
        'tasks': selection.tasks,
        'ankiData': selection.ankiData,
        'browserCookies': selection.browserCookies,
        'includeMediaFiles': selection.includeMediaFiles,
      };

  static BackupSelection _parseRestoreSelection(Object? rawSelection) {
    const selectionKeys = {
      'chatRecordsAndAttachments',
      'settings',
      'pictures',
      'audio',
      'videos',
      'texts',
      'tasks',
      'ankiData',
      'browserCookies',
      'includeMediaFiles',
    };
    if (rawSelection is! Map) {
      throw const FormatException('Incomplete interrupted restore marker.');
    }
    final actualSelectionKeys = rawSelection.keys.toSet();
    if (actualSelectionKeys.length != selectionKeys.length ||
        !actualSelectionKeys.containsAll(selectionKeys)) {
      throw const FormatException('Incomplete interrupted restore selection.');
    }
    bool selectionFlag(String key) {
      final value = rawSelection[key];
      if (value is! bool) {
        throw FormatException('Invalid interrupted restore selection: $key.');
      }
      return value;
    }

    return BackupSelection(
      chatRecordsAndAttachments: selectionFlag('chatRecordsAndAttachments'),
      settings: selectionFlag('settings'),
      pictures: selectionFlag('pictures'),
      audio: selectionFlag('audio'),
      videos: selectionFlag('videos'),
      texts: selectionFlag('texts'),
      tasks: selectionFlag('tasks'),
      ankiData: selectionFlag('ankiData'),
      browserCookies: selectionFlag('browserCookies'),
      includeMediaFiles: selectionFlag('includeMediaFiles'),
    );
  }

  static bool _isSelectedWebStoreKey(String key, BackupSelection selection) {
    final rootKey = key.startsWith('/') ? key.substring(1) : key;
    if (selection.tasks &&
        const {
          'task_list_last_read.json',
          'app_launches.json',
        }.contains(rootKey)) {
      return true;
    }
    if (selection.ankiData &&
        (rootKey == 'collection.anki2' ||
            (selection.includeMediaFiles &&
                rootKey.startsWith('collection.media/')))) {
      return true;
    }
    if (selection.browserCookies && rootKey == 'browser_cookies.json') {
      return true;
    }
    if ((selection.chatRecordsAndAttachments || selection.tasks) &&
        selection.includeMediaFiles &&
        (key.startsWith('attachments/') || key.startsWith('temp_edited/'))) {
      return true;
    }
    for (final dir in _restoreKnownDirs) {
      if (key.startsWith('$dir/')) {
        if (dir == 'attachments' &&
            selection.tasks &&
            selection.includeMediaFiles) {
          return true;
        }
        return _shouldRestoreDir(dir, selection);
      }
    }
    return false;
  }

  static bool _isDirectoryLibraryKey(String key) => const {
        'pictures',
        'videos',
        'texts',
        'tts_audio',
        'attachments',
      }.contains(key.split('/').first);

  static Future<String> _snapshotSelectedWebStoreFiles(
    BackupSelection selection,
    Uint8List snapshot,
  ) async {
    final journalId = _webRestoreRollbackUuid.v4();
    final prefix = '$_webRestoreRollbackPrefix$journalId/';
    // DirectoryStore has its own IndexedDB database. Persist the same
    // selected archive used for in-process rollback, including empty folders.
    await WebFileStore.write('${prefix}snapshot.zip', snapshot);
    // Preserve exact task, cookie and auxiliary keys too. The portable
    // archive omits local runtime state and can normalize empty categories.
    final keys = <String>[];
    for (final key in await WebFileStore.keysWithPrefix('')) {
      if (_isDirectoryLibraryKey(key) ||
          !_isSelectedWebStoreKey(key, selection)) {
        continue;
      }
      final bytes = await WebFileStore.read(key);
      if (bytes == null) continue;
      await WebFileStore.write('${prefix}data/${keys.length}', bytes);
      keys.add(key);
    }
    // This final write is the commit point: recovery ignores partial snapshots
    // created before live selected data could have been changed.
    await WebFileStore.write(
      '${prefix}journal',
      Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'version': 2,
            'selection': _restoreSelectionMarkerFields(selection),
            'entries': keys,
          }),
        ),
      ),
    );
    return journalId;
  }

  // ================================================================
  // 核心：流式备份 — 收集计划 + 后台 isolate 构建，UI 零阻塞
  // ================================================================

  /// 流式创建备份。
  ///
  /// 分两个阶段：
  /// 1. 主 isolate 收集备份计划（数据库/偏好设置/文件路径，轻量异步）；
  /// 2. 后台 isolate 同步构建 ZIP（store 模式，磁盘到磁盘流式写入，
  ///    不经过内存缓冲）。
  ///
  /// 为什么必须放后台 isolate：即使使用 store 模式流式写入，
  /// 单个大文件（如 600MB 视频）的 CRC32 计算与分块读写仍是同步 CPU
  /// 密集操作，在主 isolate 执行会冻结整个应用前端。放入后台 isolate
  /// 后主 isolate 只需 await，UI 帧渲染完全不受影响（与音频分离的
  /// [Isolate.run] 方案一致）。
  ///
  /// 峰值内存：O(最大单文件的分块读取缓冲 64KB + CRC32 计算缓冲 1MB)，
  /// 不随备份文件数量或单文件大小增长。
  ///
  /// 仅限原生平台（使用 dart:io）。Web 平台请使用 [_buildBackupBytes]。
  static Future<void> _createBackupStreaming({
    required String outputPath,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    AttachmentExportCheck? attachmentCheck,
    BackupSelection selection = BackupSelection.all,
    bool useStartupPreferenceAdapter = false,
    bool skipMissingSelectedFiles = false,
  }) async {
    void checkCancelled() {
      if (isCancelled != null && isCancelled()) {
        throw const BackupCancelledException();
      }
    }

    onProgress?.call(0.0);
    await _yieldToEventLoop();
    checkCancelled();

    // ------------------------------------------------------------
    // 第 1 阶段（主 isolate）：收集备份计划（轻量异步操作）。
    // ------------------------------------------------------------
    final plan = await _collectBackupPlan(
      attachmentCheck: attachmentCheck,
      selection: selection,
      checkCancelled: checkCancelled,
      onProgress: onProgress,
      useStartupPreferenceAdapter: useStartupPreferenceAdapter,
      skipMissingSelectedFiles: skipMissingSelectedFiles,
    );

    // ------------------------------------------------------------
    // 第 2 阶段：同步构建 ZIP。
    // 生产环境放后台 isolate；测试环境（FakeAsync 不支持真实
    // Isolate）在调用方 isolate 同步执行并保留逐文件取消检查。
    // ------------------------------------------------------------
    debugPrint('[BackupService] streaming: building archive in background');
    onProgress?.call(0.95);
    checkCancelled();
    if (WebFileStore.isTestMode) {
      _createBackupStreamingSync(
        plan.jsonFiles,
        plan.memoryFiles,
        plan.diskFiles,
        outputPath,
        isCancelled: isCancelled,
      );
    } else {
      try {
        await Isolate.run(
          () => _createBackupStreamingSync(
            plan.jsonFiles,
            plan.memoryFiles,
            plan.diskFiles,
            outputPath,
          ),
        );
      } on UnsupportedError catch (e) {
        // Isolate 不可用（受限环境）：回退主 isolate 同步执行
        debugPrint('[BackupService] Isolate 不可用，回退同步执行: $e');
        _createBackupStreamingSync(
          plan.jsonFiles,
          plan.memoryFiles,
          plan.diskFiles,
          outputPath,
          isCancelled: isCancelled,
        );
      }
    }
    onProgress?.call(1.0);
    await _yieldToEventLoop();
    checkCancelled();
  }

  /// 主 isolate 收集备份计划。
  ///
  /// 只执行轻量异步操作（数据库记录、偏好设置、附件路径收集），
  /// 所有大文件读写都推迟到 [._createBackupStreamingSync] 执行。
  static Future<_BackupPlan> _collectBackupPlan({
    AttachmentExportCheck? attachmentCheck,
    required BackupSelection selection,
    required void Function() checkCancelled,
    void Function(double progress)? onProgress,
    bool useStartupPreferenceAdapter = false,
    bool skipMissingSelectedFiles = false,
  }) async {
    final jsonFiles = <String, String>{};
    final memoryFiles = <String, Uint8List>{};
    final diskFiles = <List<String>>[];
    final useStreaming = !kIsWeb && !WebFileStore.isTestMode;
    final unifiedFilesSnapshot =
        DirectoryMode.unified && selection.includeMediaFiles
            ? _UnifiedLibraryFilesSnapshot()
            : null;

    final browserCookieSnapshot = selection.browserCookies && useStreaming
        ? await BrowserCookieService.snapshotCookiesForBackup()
        : null;
    final ankiDbPath = await _findAnkiDatabasePath(selection);
    if (browserCookieSnapshot != null) {
      jsonFiles[_browserCookieArchivePath] = jsonEncode(browserCookieSnapshot);
    }

    // 1. manifest.json
    debugPrint('[BackupService] streaming: building manifest');
    jsonFiles['manifest.json'] = jsonEncode({
      'version': 3,
      'createdAt': DateTime.now().toIso8601String(),
      'appVersion': appVersion,
      'dataParts': _exportedPartIds(
        selection,
        hasBrowserCookieSnapshot: browserCookieSnapshot != null,
        hasAnkiDatabase: ankiDbPath != null,
      ).toList(),
      'dataPartVersions': await DataMigrationService.getStoredPartVersions(),
    });
    onProgress?.call(0.05);
    await _yieldToEventLoop();
    checkCancelled();

    // 2. SharedPreferences — 拆分聊天记录和设置
    if (selection.chatRecordsAndAttachments || selection.settings) {
      debugPrint('[BackupService] streaming: reading preferences');
      if (useStartupPreferenceAdapter) {
        final chatKeys = <String>[];
        final settingsKeys = <String>[];
        for (final key in await StartupPreferences.getKeys()) {
          if (key.startsWith('flutter.') ||
              DataMigrationService.isFormatMetadataKey(key) ||
              _isDeviceLocalPreferenceKey(key) ||
              (key == _browserCookieRetentionKey &&
                  !selection.browserCookies)) {
            continue;
          }
          if (_isChatPrefKey(key)) {
            if (selection.chatRecordsAndAttachments) chatKeys.add(key);
          } else if (selection.settings) {
            settingsKeys.add(key);
          }
        }

        final values = await StartupPreferences.getValues({
          ...chatKeys,
          ...settingsKeys,
        });
        final encoded = _isBackupFlutterTest
            ? _encodeBackupPreferenceGroups(values, chatKeys, settingsKeys)
            : await Isolate.run(
                () => _encodeBackupPreferenceGroups(
                  values,
                  chatKeys,
                  settingsKeys,
                ),
              );
        if (selection.chatRecordsAndAttachments) {
          jsonFiles['chat_data.json'] = encoded['chat_data']!;
        }
        if (selection.settings) {
          jsonFiles['settings.json'] = encoded['settings']!;
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        final chatData = <String, dynamic>{};
        final settingsData = <String, dynamic>{};
        for (final key in prefs.getKeys()) {
          if (key.startsWith('flutter.') ||
              DataMigrationService.isFormatMetadataKey(key) ||
              _isDeviceLocalPreferenceKey(key) ||
              (key == _browserCookieRetentionKey &&
                  !selection.browserCookies)) {
            continue;
          }
          if (_isChatPrefKey(key)) {
            if (selection.chatRecordsAndAttachments) {
              chatData[key] = prefs.get(key);
            }
          } else if (selection.settings) {
            settingsData[key] = prefs.get(key);
          }
        }
        if (selection.chatRecordsAndAttachments) {
          await attachmentCheck?.applyTo(chatData);
          jsonFiles['chat_data.json'] = jsonEncode(chatData);
        }
        if (selection.settings) {
          jsonFiles['settings.json'] = jsonEncode(settingsData);
        }
      }
    }
    onProgress?.call(0.15);
    await _yieldToEventLoop();
    checkCancelled();

    // 3. 任务文件 + Anki + Cookies
    if (selection.tasks) {
      debugPrint('[BackupService] streaming: adding task files');
      final appDir = useStreaming ? await AppStorage.directory : '';
      final taskFlowAttachmentPaths =
          selection.includeMediaFiles && !kIsWeb && !WebFileStore.isTestMode
              ? await _taskFlowAttachmentPathsForBackup(appDir)
              : <String, String>{};
      await _addTaskPlanFile(
        jsonFiles,
        memoryFiles,
        diskFiles,
        'synthesis/tasks.json',
        p.join(appDir, 'synthesis', 'tasks.json'),
        useStreaming,
        appDir: appDir,
      );
      await _addTaskPlanFile(
        jsonFiles,
        memoryFiles,
        diskFiles,
        'catcatch/tasks.json',
        p.join(appDir, 'catcatch', 'tasks.json'),
        useStreaming,
        appDir: appDir,
      );
      await _addTaskPlanFile(
        jsonFiles,
        memoryFiles,
        diskFiles,
        'background/tasks.json',
        p.join(appDir, 'background', 'tasks.json'),
        useStreaming,
        appDir: appDir,
      );
      await _addTaskPlanFile(
        jsonFiles,
        memoryFiles,
        diskFiles,
        'task_flows/flows.json',
        p.join(appDir, 'task_flows', 'flows.json'),
        useStreaming,
        appDir: appDir,
      );
      await _addTaskPlanFile(
        jsonFiles,
        memoryFiles,
        diskFiles,
        'task_flows/executions.json',
        p.join(appDir, 'task_flows', 'executions.json'),
        useStreaming,
        appDir: appDir,
      );

      // CatCatch completed outputs are stored separately from their gallery
      // copies. Keep the task list's open-file action working after transfer.
      if (selection.includeMediaFiles) {
        for (final entry in taskFlowAttachmentPaths.entries) {
          await _addPlanFile(
            diskFiles,
            memoryFiles,
            'task_flow_attachments/${entry.key}',
            entry.value,
            useStreaming,
            required: !skipMissingSelectedFiles,
          );
        }
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'catcatch/completed',
          sourcePath: p.join(appDir, 'catcatch', 'completed'),
          useStreaming: useStreaming,
        );
        if (!kIsWeb && !WebFileStore.isTestMode) {
          await _addCatCatchRuntimeFilesToPlan(
            diskFiles,
            memoryFiles,
            catcatchDir: p.join(appDir, 'catcatch'),
            useStreaming: useStreaming,
          );
        }
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'task_flow_temporary',
          sourcePath: p.join(appDir, 'task_flow_temporary'),
          useStreaming: useStreaming,
        );
      }
      await _addTaskStatePlanFile(
        diskFiles,
        memoryFiles,
        appDir: appDir,
        archiveName: 'task_state/task_list_last_read.json',
        sourceName: 'task_list_last_read.json',
        useStreaming: useStreaming,
      );
      await _addTaskStatePlanFile(
        diskFiles,
        memoryFiles,
        appDir: appDir,
        archiveName: 'task_state/app_launches.json',
        sourceName: 'app_launches.json',
        useStreaming: useStreaming,
      );
    }
    if (ankiDbPath != null) {
      await _addPlanFile(
        diskFiles,
        memoryFiles,
        'anki/collection.anki2',
        ankiDbPath,
        useStreaming,
      );
      if (selection.includeMediaFiles) {
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'anki/collection.media',
          sourcePath: await _appDataDirectoryPath('collection.media'),
          useStreaming: useStreaming,
        );
      }
    }
    onProgress?.call(0.25);
    await _yieldToEventLoop();
    checkCancelled();

    // 4. 二进制文件 — 逐个处理，用到时才加载数据库记录
    debugPrint('[BackupService] streaming: adding binary files');
    final appDir = useStreaming ? await AppStorage.directory : '';
    // 图片
    if (selection.pictures) {
      if (selection.includeMediaFiles) {
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'pictures',
          sourcePath: p.join(appDir, 'pictures'),
          useStreaming: useStreaming,
          unifiedFilesSnapshot: unifiedFilesSnapshot,
        );
      }
    }
    onProgress?.call(0.45);
    await _yieldToEventLoop();
    checkCancelled();

    // 音频
    if (selection.audio) {
      if (selection.includeMediaFiles) {
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'tts_audio',
          sourcePath: p.join(appDir, 'tts_audio'),
          useStreaming: useStreaming,
          unifiedFilesSnapshot: unifiedFilesSnapshot,
        );
        await _addAudioRecordingDraftsToPlan(
          diskFiles,
          memoryFiles,
          appDir: appDir,
          useStreaming: useStreaming,
        );
      }
    }
    onProgress?.call(0.6);
    await _yieldToEventLoop();
    checkCancelled();

    // 视频
    if (selection.videos) {
      if (selection.includeMediaFiles) {
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'videos',
          sourcePath: p.join(appDir, 'videos'),
          useStreaming: useStreaming,
          unifiedFilesSnapshot: unifiedFilesSnapshot,
        );
      }
    }
    onProgress?.call(0.75);
    await _yieldToEventLoop();
    checkCancelled();

    // 文本
    if (selection.texts) {
      if (selection.includeMediaFiles) {
        await _addDirectoryPlanFiles(
          diskFiles,
          memoryFiles,
          archivePrefix: 'texts',
          sourcePath: p.join(appDir, 'texts'),
          useStreaming: useStreaming,
          unifiedFilesSnapshot: unifiedFilesSnapshot,
        );
      }
    }
    if (DirectoryMode.unified &&
        selection.includeMediaFiles &&
        _unifiedSelectionIncludesAllLibraries(selection)) {
      await _addDirectoryPlanFiles(
        diskFiles,
        memoryFiles,
        archivePrefix: _unifiedUnknownFilesArchivePrefix,
        sourcePath: p.join(appDir, 'files'),
        useStreaming: useStreaming,
        unifiedFilesSnapshot: unifiedFilesSnapshot,
      );
    }
    onProgress?.call(0.85);
    await _yieldToEventLoop();
    checkCancelled();

    // 附件
    if (selection.chatRecordsAndAttachments && selection.includeMediaFiles) {
      final attachmentPaths = attachmentCheck?.files.keys ?? const <String>{};
      for (final storagePath in attachmentPaths) {
        if (!(storagePath.startsWith('attachments/'))) continue;
        if (attachmentCheck != null &&
            (!useStreaming || attachmentCheck.requiresMemory(storagePath))) {
          memoryFiles[storagePath] = await attachmentCheck.readVerified(
            storagePath,
          );
          continue;
        }
        final sourcePath = await resolveSafeAttachmentSourcePath(
          appDir,
          storagePath,
        );
        if (sourcePath == null) {
          if (attachmentCheck != null)
            throw StateError('Attachment unavailable during backup.');
          continue;
        }
        await _addPlanFile(
          diskFiles,
          memoryFiles,
          storagePath,
          sourcePath,
          useStreaming,
          required: !skipMissingSelectedFiles,
        );
      }
    }
    if (selection.chatRecordsAndAttachments && selection.includeMediaFiles) {
      await _addDirectoryPlanFiles(
        diskFiles,
        memoryFiles,
        archivePrefix: 'attachments',
        // A chat-only backup must not capture task-owned copies. Otherwise
        // rollback would try to replace a protected, unselected attachment.
        excluded: {
          ...?attachmentCheck?.excluded,
          ...await _taskFlowAttachmentsToPreserve(selection),
        },
        sourcePath: p.join(appDir, 'attachments'),
        useStreaming: useStreaming,
      );
    }
    onProgress?.call(0.93);
    await _yieldToEventLoop();
    checkCancelled();

    // Directory archives store ordinary paths in the ZIP itself. This small
    // sidecar only preserves empty folders; it is not a file index.

    jsonFiles['directory_manifest.json'] = jsonEncode({
      'version': 1,
      'folders': await _directoryArchiveFolders(selection),
    });

    for (final entry in diskFiles) {
      final expected = attachmentCheck?.files[entry.first];
      if (expected != null) entry.add(expected.hash);
    }
    final plannedArchivePaths = {...jsonFiles.keys, ...memoryFiles.keys};
    diskFiles.removeWhere((entry) => !plannedArchivePaths.add(entry.first));
    final manifest = Map<String, dynamic>.from(
      jsonDecode(jsonFiles['manifest.json']!) as Map,
    )
      ..['fileInventoryVersion'] = 1
      ..['includeMediaFiles'] = selection.includeMediaFiles
      ..['fileInventories'] = await _fileInventoriesFromPlan(
        diskFiles,
        memoryFiles,
        selection,
      );
    jsonFiles['manifest.json'] = jsonEncode(manifest);

    return _BackupPlan(
      jsonFiles: jsonFiles,
      memoryFiles: memoryFiles,
      diskFiles: diskFiles,
    );
  }

  /// 将一个文件加入备份计划。
  ///
  /// [useStreaming] 为 true（原生生产环境）时记录磁盘路径，由后台
  /// isolate 流式读取；false（Web/测试模式）时立即读入内存。
  static Future<void> _addPlanFile(
    List<List<String>> diskFiles,
    Map<String, Uint8List> memoryFiles,
    String archiveName,
    String filePath,
    bool useStreaming, {
    bool required = true,
  }) async {
    if (useStreaming) {
      if (!(await File(filePath).exists())) {
        if (required) {
          throw FileSystemException('备份文件不存在', filePath);
        }
        return;
      }
      diskFiles.add([archiveName, filePath]);
      return;
    }
    // Web/测试模式：从内存读取
    final parts = archiveName.split('/');
    if (parts.length < 2) {
      if (required) throw FileSystemException('无效的备份路径', archiveName);
      return;
    }
    final subDir = parts[0];
    final fileName = parts.sublist(1).join('/');
    try {
      final data = await readBackupFile(subDir, fileName);
      if (data != null) {
        memoryFiles[archiveName] = data;
      } else if (required) {
        throw FileSystemException('备份文件不存在', '$subDir/$fileName');
      }
    } catch (e) {
      debugPrint('添加文件 $archiveName 失败: $e');
      if (required) rethrow;
    }
  }

  static Future<void> _addTaskPlanFile(
    Map<String, String> jsonFiles,
    Map<String, Uint8List> memoryFiles,
    List<List<String>> diskFiles,
    String archiveName,
    String filePath,
    bool useStreaming, {
    required String appDir,
  }) async {
    final data = useStreaming
        ? (await File(filePath).exists()
            ? await File(filePath).readAsBytes()
            : null)
        : await readBackupFile(
            p.posix.dirname(archiveName),
            p.posix.basename(archiveName),
          );
    if (data == null) {
      jsonFiles[archiveName] = '[]';
    } else {
      try {
        final decoded = jsonDecode(utf8.decode(data));
        final portable = _mapPortableTaskPaths(
          decoded,
          appDir: appDir,
          restoring: false,
        );
        jsonFiles[archiveName] = jsonEncode(portable);
      } catch (_) {
        // Keep corrupt/legacy bytes intact so restore validation can report
        // the original file instead of silently changing the payload.
        memoryFiles[archiveName] = data;
      }
    }
  }

  static Future<void> _addTaskStatePlanFile(
    List<List<String>> diskFiles,
    Map<String, Uint8List> memoryFiles, {
    required String appDir,
    required String archiveName,
    required String sourceName,
    required bool useStreaming,
  }) async {
    if (kIsWeb || WebFileStore.isTestMode) return;
    final sourcePath = p.join(appDir, sourceName);
    final file = File(sourcePath);
    if (!(await file.exists())) return;
    if (useStreaming) {
      diskFiles.add([archiveName, sourcePath]);
    } else {
      memoryFiles[archiveName] = await file.readAsBytes();
    }
  }

  static bool _isAudioRecordingDraft(String relativePath) =>
      _audioRecordingDraftFileName.hasMatch(relativePath);

  /// Finds unregistered recordings left in the documents root and drafts
  /// already restored into the dedicated audio_drafts directory.
  static Future<Map<String, String>> _collectAudioRecordingDrafts(
    String appDir,
  ) async {
    if (kIsWeb || WebFileStore.isTestMode) return {};
    final pathsByName = <String, String>{};
    final directories = [
      Directory(appDir),
      Directory(p.join(appDir, _audioDraftsDirectory)),
    ];
    for (final directory in directories) {
      if (!(await directory.exists())) continue;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File ||
            !_isAudioRecordingDraft(p.basename(entity.path)) ||
            await entity.length() == 0) {
          continue;
        }
        final name = p.basename(entity.path);
        final existingPath = pathsByName[name];
        if (existingPath == null ||
            (await entity.lastModified()).isAfter(
              await File(existingPath).lastModified(),
            )) {
          pathsByName[name] = entity.path;
        }
      }
    }
    return pathsByName;
  }

  static Future<void> _addAudioRecordingDraftsToPlan(
    List<List<String>> diskFiles,
    Map<String, Uint8List> memoryFiles, {
    required String appDir,
    required bool useStreaming,
  }) async {
    for (final entry in (await _collectAudioRecordingDrafts(appDir)).entries) {
      await _addPlanFile(
        diskFiles,
        memoryFiles,
        '$_audioDraftsDirectory/${entry.key}',
        entry.value,
        useStreaming,
      );
    }
  }

  static Future<void> _addAudioRecordingDraftsToArchive(
    Archive archive, {
    required String appDir,
  }) async {
    final archived = archive.files.map((file) => file.name).toSet();
    for (final entry in (await _collectAudioRecordingDrafts(appDir)).entries) {
      final archiveName = '$_audioDraftsDirectory/${entry.key}';
      if (archived.contains(archiveName)) continue;
      final data = await File(entry.value).readAsBytes();
      archive.addFile(ArchiveFile(archiveName, data.length, data));
      archived.add(archiveName);
    }
  }

  static Map<String, List<Map<String, dynamic>>> _newFileInventories(
    BackupSelection selection,
  ) =>
      {
        if (selection.chatRecordsAndAttachments)
          DataParts.chat: <Map<String, dynamic>>[],
        if (selection.pictures) DataParts.pictures: <Map<String, dynamic>>[],
        if (selection.audio) DataParts.audio: <Map<String, dynamic>>[],
        if (selection.videos) DataParts.videos: <Map<String, dynamic>>[],
        if (selection.texts) DataParts.texts: <Map<String, dynamic>>[],
        if (DirectoryMode.unified &&
            selection.includeMediaFiles &&
            _unifiedSelectionIncludesAllLibraries(selection))
          _unifiedUnknownFilesArchivePrefix: <Map<String, dynamic>>[],
        if (selection.tasks) DataParts.tasks: <Map<String, dynamic>>[],
        if (selection.ankiData) DataParts.anki: <Map<String, dynamic>>[],
      };

  static List<String> _fileInventoryPrefixes(
    String category,
    bool includeMediaFiles,
  ) {
    if (!(includeMediaFiles)) {
      return category == DataParts.tasks ? const ['task_state/'] : const [];
    }
    switch (category) {
      case DataParts.chat:
        return const ['attachments/'];
      case DataParts.pictures:
        return const ['pictures/'];
      case DataParts.audio:
        return const ['tts_audio/', 'audio_drafts/'];
      case DataParts.videos:
        return const ['videos/'];
      case DataParts.texts:
        return const ['texts/'];
      case _unifiedUnknownFilesArchivePrefix:
        return const [_unifiedUnknownFilesArchivePrefix + '/'];
      case DataParts.tasks:
        return [
          'task_state/',
          'task_flow_attachments/',
          'task_flow_temporary/',
          'catcatch/completed/',
          for (final directory in _catCatchRuntimeSubdirectories)
            'catcatch/$directory/',
        ];
      case DataParts.anki:
        return const ['anki/collection.media/'];
      default:
        return const [];
    }
  }

  static bool _isFileInventoryPath(
    String category,
    String archivePath,
    bool includeMediaFiles,
  ) {
    for (final prefix in _fileInventoryPrefixes(category, includeMediaFiles)) {
      if (!(archivePath.startsWith(prefix))) continue;
      final relativePath = archivePath.substring(prefix.length);
      if (!(_isSafeRelativeArchivePath(relativePath))) return false;
      if (category == DataParts.tasks && prefix == 'task_state/') {
        return _taskStateArchiveFiles.contains(archivePath);
      }
      if (category == DataParts.audio && prefix == 'audio_drafts/') {
        return _isAudioRecordingDraft(relativePath);
      }
      if (category == DataParts.tasks && prefix.startsWith('catcatch/')) {
        return _isCatCatchMediaPath(archivePath.substring('catcatch/'.length));
      }
      return true;
    }
    return false;
  }

  static void _addFileInventoryEntry(
    Map<String, List<Map<String, dynamic>>> inventories,
    BackupSelection selection,
    String archivePath,
    int size,
  ) {
    for (final entry in inventories.entries) {
      if (!(_isFileInventoryPath(
        entry.key,
        archivePath,
        selection.includeMediaFiles,
      ))) {
        continue;
      }
      entry.value.add({'path': archivePath, 'size': size});
      return;
    }
  }

  static void _sortFileInventories(
    Map<String, List<Map<String, dynamic>>> inventories,
  ) {
    for (final files in inventories.values) {
      files.sort(
        (left, right) =>
            (left['path'] as String).compareTo(right['path'] as String),
      );
    }
  }

  static Future<Map<String, List<Map<String, dynamic>>>>
      _fileInventoriesFromPlan(
    List<List<String>> diskFiles,
    Map<String, Uint8List> memoryFiles,
    BackupSelection selection,
  ) async {
    final inventories = _newFileInventories(selection);
    for (final entry in memoryFiles.entries) {
      _addFileInventoryEntry(
        inventories,
        selection,
        entry.key,
        entry.value.length,
      );
    }
    for (final entry in diskFiles) {
      if (inventories.keys.every(
        (category) => !_isFileInventoryPath(
          category,
          entry.first,
          selection.includeMediaFiles,
        ),
      )) {
        continue;
      }
      _addFileInventoryEntry(
        inventories,
        selection,
        entry.first,
        await File(entry[1]).length(),
      );
    }
    _sortFileInventories(inventories);
    return inventories;
  }

  static Map<String, int> _plannedFileSizes(Map<String, String> jsonFiles) {
    final expectedSizes = <String, int>{};
    final manifestJson = jsonFiles['manifest.json'];
    if (manifestJson != null) {
      final manifest = jsonDecode(manifestJson);
      if (manifest is Map && manifest.containsKey('fileInventoryVersion')) {
        if (manifest['fileInventoryVersion'] != 1 ||
            manifest['fileInventories'] is! Map) {
          throw const FormatException('Invalid backup file inventory.');
        }

        final inventories = manifest['fileInventories'] as Map;
        for (final entries in inventories.values) {
          if (entries is! List) {
            throw const FormatException('Invalid backup file inventory.');
          }
          for (final entry in entries) {
            if (entry is! Map ||
                entry['path'] is! String ||
                entry['size'] is! int ||
                (entry['size'] as int) < 0 ||
                expectedSizes.containsKey(entry['path'])) {
              throw const FormatException('Invalid backup file inventory.');
            }
            expectedSizes[entry['path'] as String] = entry['size'] as int;
          }
        }
      }
    }

    return expectedSizes;
  }

  static Map<String, List<Map<String, dynamic>>> _fileInventoriesFromArchive(
    Archive archive,
    BackupSelection selection,
  ) {
    final inventories = _newFileInventories(selection);
    for (final file in archive.files) {
      if (file.isFile) {
        _addFileInventoryEntry(inventories, selection, file.name, file.size);
      }
    }
    _sortFileInventories(inventories);
    return inventories;
  }

  static bool _hasCompleteFileInventory({
    required Map<String, dynamic> manifest,
    required String category,
    required Set<String> archiveEntries,
    required Map<String, int> archiveEntrySizes,
    bool requireMediaFiles = false,
  }) {
    if (!(manifest.containsKey('fileInventoryVersion'))) return true;
    if (manifest['fileInventoryVersion'] != 1 ||
        manifest['includeMediaFiles'] is! bool) {
      return false;
    }
    final rawInventories = manifest['fileInventories'];
    if (rawInventories is! Map || rawInventories[category] is! List) {
      return false;
    }

    final includeMediaFiles = manifest['includeMediaFiles'] == true;
    if (requireMediaFiles && !includeMediaFiles) return false;
    final prefixes = _fileInventoryPrefixes(category, includeMediaFiles);
    final expectedEntries = <String>{};
    for (final value in rawInventories[category] as List) {
      if (value is! Map || value['path'] is! String || value['size'] is! int) {
        return false;
      }
      final path = value['path'] as String;
      final size = value['size'] as int;
      if (!_isFileInventoryPath(category, path, includeMediaFiles) ||
          size < 0 ||
          !expectedEntries.add(path) ||
          archiveEntrySizes[path] != size) {
        return false;
      }
    }

    final actualEntries = <String>{};
    for (final path in archiveEntries) {
      if (!prefixes.any((prefix) => path.startsWith(prefix)) ||
          path.endsWith('/')) {
        continue;
      }
      if (!(_isFileInventoryPath(category, path, includeMediaFiles))) {
        return false;
      }
      actualEntries.add(path);
    }
    return actualEntries.length == expectedEntries.length &&
        actualEntries.containsAll(expectedEntries);
  }

  /// Adds CatCatch in-progress download files and resume metadata, which are
  /// stored separately from task records and completed outputs.
  static Future<void> _addCatCatchRuntimeFilesToPlan(
    List<List<String>> diskFiles,
    Map<String, Uint8List> memoryFiles, {
    required String catcatchDir,
    required bool useStreaming,
  }) async {
    for (final subdirectory in _catCatchRuntimeSubdirectories) {
      await _addDirectoryPlanFiles(
        diskFiles,
        memoryFiles,
        archivePrefix: 'catcatch/$subdirectory',
        sourcePath: p.join(catcatchDir, subdirectory),
        useStreaming: useStreaming,
      );
    }
  }

  /// Adds every app-managed file below a storage directory to the backup.
  /// Manifest-listed files are added first and remain required; this pass also
  /// preserves unreferenced files which have not yet been cleaned up.
  static Future<void> _addDirectoryPlanFiles(
    List<List<String>> diskFiles,
    Map<String, Uint8List> memoryFiles, {
    Set<String> excluded = const {},
    required String archivePrefix,
    required String sourcePath,
    required bool useStreaming,
    bool Function(String relativePath)? includeRelativePath,
    _UnifiedLibraryFilesSnapshot? unifiedFilesSnapshot,
  }) async {
    final archived = <String>{
      ...memoryFiles.keys,
      ...diskFiles.map((entry) => entry.first),
    };
    if (const {
      'pictures',
      'videos',
      'texts',
      'tts_audio',
      'attachments',
      _unifiedUnknownFilesArchivePrefix,
    }.contains(archivePrefix)) {
      final store = await DirectoryMode.store(
        archivePrefix == _unifiedUnknownFilesArchivePrefix
            ? 'files'
            : archivePrefix,
      );
      final files = DirectoryMode.unified && unifiedFilesSnapshot != null
          ? await unifiedFilesSnapshot.scan()
          : await store.scanFiles();
      final audioPaths = await _unifiedAudioPathsFor(
        store,
        files.keys,
        snapshot: unifiedFilesSnapshot,
      );
      for (final relative in files.keys) {
        final archiveName = '$archivePrefix/$relative';
        if (excluded.contains(archiveName) ||
            archived.contains(archiveName) ||
            (DirectoryMode.unified &&
                archivePrefix != 'attachments' &&
                (archivePrefix == _unifiedUnknownFilesArchivePrefix
                    ? _unifiedPathIsKnownType(relative, audioPaths: audioPaths)
                    : !_unifiedPathBelongsToRoot(
                        relative,
                        archivePrefix,
                        audioPaths: audioPaths,
                      ))) ||
            (includeRelativePath != null && !includeRelativePath(relative))) {
          continue;
        }
        if (kIsWeb || WebFileStore.isTestMode) {
          memoryFiles[archiveName] = await store.read(relative);
        } else {
          final sourcePath = await store.nativePath(relative);
          if (sourcePath == null) {
            throw FileSystemException(
              'Directory file unavailable during backup',
              archiveName,
            );
          }
          await _addPlanFile(
            diskFiles,
            memoryFiles,
            archiveName,
            sourcePath,
            useStreaming,
            required: true,
          );
        }
        archived.add(archiveName);
      }
      return;
    }
    if (kIsWeb || WebFileStore.isTestMode) {
      final prefix = '$archivePrefix/';
      for (final key in await WebFileStore.keysWithPrefix(prefix)) {
        if (excluded.contains(key) ||
            archived.contains(key) ||
            !_isSafeRelativeArchivePath(key.substring(prefix.length))) {
          continue;
        }
        await _addPlanFile(
          diskFiles,
          memoryFiles,
          key,
          sourcePath,
          false,
          required: false,
        );
        archived.add(key);
      }
      if (archivePrefix == 'attachments') {
        for (final key in await WebFileStore.keysWithPrefix('temp_edited/')) {
          final archiveName = 'attachments/${p.posix.basename(key)}';
          if (excluded.contains(archiveName) || archived.contains(archiveName))
            continue;
          await _addPlanFile(
            diskFiles,
            memoryFiles,
            archiveName,
            key,
            false,
            required: false,
          );
          archived.add(archiveName);
        }
      }
      return;
    }

    final nativeSourcePath = archivePrefix == 'attachments'
        ? await resolveSafeAttachmentDirectoryPath(p.dirname(sourcePath))
        : sourcePath;
    if (nativeSourcePath == null) return;
    final directory = Directory(nativeSourcePath);
    if (!(await directory.exists())) return;
    var count = 0;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final relativePath = p.relative(entity.path, from: directory.path);
      final archiveRelativePath = relativePath.split(p.separator).join('/');
      if (!_isSafeRelativeArchivePath(archiveRelativePath) ||
          (includeRelativePath != null &&
              !includeRelativePath(archiveRelativePath))) {
        continue;
      }
      final archiveName = '$archivePrefix/$archiveRelativePath';
      if (excluded.contains(archiveName) || archived.contains(archiveName))
        continue;
      await _addPlanFile(
        diskFiles,
        memoryFiles,
        archiveName,
        entity.path,
        useStreaming,
        required: false,
      );
      archived.add(archiveName);
      if (++count % 25 == 0) await _yieldToEventLoop();
    }
  }

  /// Lists empty directories without maintaining a per-file archive index.
  static Future<Map<String, List<String>>> _directoryArchiveFolders(
    BackupSelection selection,
  ) async {
    final result = <String, List<String>>{};
    for (final root in const [
      'pictures',
      'videos',
      'texts',
      'tts_audio',
      'attachments',
    ]) {
      final selected = switch (root) {
        'pictures' => selection.pictures,
        'videos' => selection.videos,
        'texts' => selection.texts,
        'tts_audio' => selection.audio,
        _ => selection.chatRecordsAndAttachments,
      };
      if (!selected || !selection.includeMediaFiles) continue;
      if (DirectoryMode.unified && root != 'attachments') {
        result[root] = <String>[];
        continue;
      }
      final store = await DirectoryMode.store(root);
      final folders = <String>[];
      final pending = <String>[''];
      while (pending.isNotEmpty) {
        final parent = pending.removeLast();
        for (final entry in await store.list(parent)) {
          if (!(entry.isFolder)) continue;
          if ((await store.list(entry.path)).isEmpty) folders.add(entry.path);
          pending.add(entry.path);
        }
      }
      result[root] = folders;
    }
    if (DirectoryMode.unified &&
        selection.includeMediaFiles &&
        _unifiedSelectionIncludesAllLibraries(selection)) {
      final store = await DirectoryMode.store('files');
      final folders = <String>[];
      final pending = <String>[''];
      while (pending.isNotEmpty) {
        final parent = pending.removeLast();
        for (final entry in await store.list(parent)) {
          if (!entry.isFolder) continue;
          if ((await store.list(entry.path)).isEmpty) folders.add(entry.path);
          pending.add(entry.path);
        }
      }
      result[_unifiedUnknownFilesArchivePrefix] = folders;
    }
    return result;
  }

  static bool _unifiedPathBelongsToRoot(
    String path,
    String root, {
    required Set<String> audioPaths,
  }) {
    final companion = DirectoryFileKindClassifier.isAudioCompanion(
      _unifiedAudioCompanionPath(path),
      audioPaths,
    );
    return switch (root) {
      'pictures' => DirectoryFileKindClassifier.matches(
          path,
          DirectoryFileKind.image,
        ),
      'videos' => !audioPaths.contains(_unifiedAudioCompanionPath(path)) &&
          DirectoryFileKindClassifier.matches(path, DirectoryFileKind.video),
      'tts_audio' => _unifiedIsAudioPath(path, audioPaths) || companion,
      'texts' => !companion &&
          DirectoryFileKindClassifier.matches(path, DirectoryFileKind.text),
      _ => false,
    };
  }

  static Set<String> _unifiedAudioPaths(Iterable<String> paths) => paths
      .where(
        (path) =>
            DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio),
      )
      .map(_unifiedAudioCompanionPath)
      .toSet();

  static Future<Set<String>> _unifiedAudioPathsFor(
    DirectoryStore store,
    Iterable<String> paths, {
    _UnifiedLibraryFilesSnapshot? snapshot,
  }) async {
    final audioOnlyPaths = !DirectoryMode.unified
        ? const <String>{}
        : snapshot != null
            ? await snapshot.audioOnlyPaths(store)
            : await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
                store,
                paths,
              );
    return {
      ..._unifiedAudioPaths(paths),
      ...audioOnlyPaths.map(_unifiedAudioCompanionPath),
    };
  }

  static bool _unifiedIsAudioPath(String path, Set<String> audioPaths) =>
      DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio) ||
      audioPaths.contains(_unifiedAudioCompanionPath(path));

  static String _unifiedAudioCompanionPath(String path) => path;

  static bool _unifiedSelectionIncludesPath(
    String path,
    BackupSelection selection, {
    required Set<String> audioPaths,
  }) =>
      (selection.pictures &&
          _unifiedPathBelongsToRoot(
            path,
            'pictures',
            audioPaths: audioPaths,
          )) ||
      (selection.audio &&
          _unifiedPathBelongsToRoot(
            path,
            'tts_audio',
            audioPaths: audioPaths,
          )) ||
      (selection.videos &&
          _unifiedPathBelongsToRoot(path, 'videos', audioPaths: audioPaths)) ||
      (selection.texts &&
          _unifiedPathBelongsToRoot(path, 'texts', audioPaths: audioPaths));

  static bool _unifiedSelectionIncludesAllLibraries(
    BackupSelection selection,
  ) =>
      selection.pictures &&
      selection.audio &&
      selection.videos &&
      selection.texts;

  static bool _unifiedPathIsKnownType(
    String path, {
    required Set<String> audioPaths,
  }) =>
      _unifiedPathBelongsToRoot(path, 'pictures', audioPaths: audioPaths) ||
      _unifiedPathBelongsToRoot(path, 'videos', audioPaths: audioPaths) ||
      _unifiedPathBelongsToRoot(path, 'tts_audio', audioPaths: audioPaths) ||
      _unifiedPathBelongsToRoot(path, 'texts', audioPaths: audioPaths);

  static Future<void> _addPortableTaskFileToArchive(
    Archive archive,
    String archiveName,
    String sourcePath, {
    required String appDir,
  }) async {
    final file = File(sourcePath);
    if (!(await file.exists())) {
      addStringToArchive(archive, archiveName, '[]');
      return;
    }
    final data = await file.readAsBytes();
    try {
      final decoded = jsonDecode(utf8.decode(data));
      final portable = _mapPortableTaskPaths(
        decoded,
        appDir: appDir,
        restoring: false,
      );
      addStringToArchive(archive, archiveName, jsonEncode(portable));
    } catch (_) {
      archive.addFile(ArchiveFile(archiveName, data.length, data));
    }
  }

  static Future<void> _addTaskStateFileToArchive(
    Archive archive, {
    required String appDir,
    required String archiveName,
    required String sourceName,
  }) async {
    if (kIsWeb || WebFileStore.isTestMode) return;
    final file = File(p.join(appDir, sourceName));
    if (!(await file.exists())) return;
    final data = await file.readAsBytes();
    archive.addFile(ArchiveFile(archiveName, data.length, data));
  }

  static Future<void> _addCatCatchRuntimeFilesToArchive(
    Archive archive, {
    required String catcatchDir,
  }) async {
    for (final subdirectory in _catCatchRuntimeSubdirectories) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: 'catcatch/$subdirectory',
        sourcePath: p.join(catcatchDir, subdirectory),
      );
    }
  }

  /// Adds every file in a native directory or WebFileStore prefix. This keeps
  /// orphaned app-managed files available in manual backups and also captures
  /// media files that the manifest database does not currently reference.
  static Future<void> _addDirectoryToArchive(
    Archive archive, {
    Set<String> excluded = const {},
    required String archivePrefix,
    required String sourcePath,
    _UnifiedLibraryFilesSnapshot? unifiedFilesSnapshot,
  }) async {
    final archived = archive.files.map((file) => file.name).toSet();

    if (const {
      'pictures',
      'videos',
      'texts',
      'tts_audio',
      'attachments',
      _unifiedUnknownFilesArchivePrefix,
    }.contains(archivePrefix)) {
      final store = await DirectoryMode.store(
        archivePrefix == _unifiedUnknownFilesArchivePrefix
            ? 'files'
            : archivePrefix,
      );
      final files = DirectoryMode.unified && unifiedFilesSnapshot != null
          ? await unifiedFilesSnapshot.scan()
          : await store.scanFiles();
      final audioPaths = await _unifiedAudioPathsFor(
        store,
        files.keys,
        snapshot: unifiedFilesSnapshot,
      );
      for (final relative in files.keys) {
        final archiveName = '$archivePrefix/$relative';
        if (excluded.contains(archiveName) ||
            archived.contains(archiveName) ||
            (DirectoryMode.unified &&
                archivePrefix != 'attachments' &&
                (archivePrefix == _unifiedUnknownFilesArchivePrefix
                    ? _unifiedPathIsKnownType(relative, audioPaths: audioPaths)
                    : !_unifiedPathBelongsToRoot(
                        relative,
                        archivePrefix,
                        audioPaths: audioPaths,
                      )))) {
          continue;
        }
        final data = await store.read(relative);
        archive.addFile(ArchiveFile(archiveName, data.length, data));
        archived.add(archiveName);
      }
      return;
    }

    Future<void> addStoredFile(String archiveName, String key) async {
      if (excluded.contains(archiveName) || archived.contains(archiveName))
        return;
      final data = await WebFileStore.read(key, readOnly: true);
      if (data == null) return;
      archive.addFile(ArchiveFile(archiveName, data.length, data));
      archived.add(archiveName);
    }

    if (kIsWeb || WebFileStore.isTestMode) {
      final prefix = '$archivePrefix/';
      for (final key in await WebFileStore.keysWithPrefix(prefix)) {
        final relativePath = key.substring(prefix.length);
        if (!(_isSafeRelativeArchivePath(relativePath))) continue;
        await addStoredFile(key, key);
      }
      if (archivePrefix == 'attachments') {
        for (final key in await WebFileStore.keysWithPrefix('temp_edited/')) {
          await addStoredFile('attachments/${p.posix.basename(key)}', key);
        }
      }
      return;
    }

    final nativeSourcePath = archivePrefix == 'attachments'
        ? await resolveSafeAttachmentDirectoryPath(p.dirname(sourcePath))
        : sourcePath;
    if (nativeSourcePath == null) return;
    final directory = Directory(nativeSourcePath);
    if (!(await directory.exists())) return;
    var count = 0;
    await for (final entity in directory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final relativePath = p.relative(entity.path, from: directory.path);
      final safeRelativePath = relativePath.split(p.separator).join('/');
      if (!(_isSafeRelativeArchivePath(safeRelativePath))) continue;
      final archiveName = '$archivePrefix/$safeRelativePath';
      if (excluded.contains(archiveName) || archived.contains(archiveName))
        continue;
      final data = await entity.readAsBytes();
      archive.addFile(ArchiveFile(archiveName, data.length, data));
      archived.add(archiveName);
      if (++count % 25 == 0) await _yieldToEventLoop();
    }
  }

  /// Resolves an app-managed directory only for the native file-system path.
  /// Tests and Web use WebFileStore, so asking path_provider for a native
  /// documents directory there can stall inside Flutter's fake async zone.
  static Future<String> _appDataDirectoryPath(String subdirectory) async {
    if (kIsWeb || WebFileStore.isTestMode) return '';
    return p.join(await AppStorage.directory, subdirectory);
  }

  /// 添加内存中的数据到 ZIP（store 模式，数据小无需压缩）。
  static void _addInMemoryFile(ZipEncoder encoder, String name, String json) {
    final data = Uint8List.fromList(utf8.encode(json));
    final af = ArchiveFile(name, data.length, data);
    af.compression = CompressionType.none;
    encoder.add(af);
  }

  // ================================================================
  // 核心：在内存中构建备份归档（Web/导出用）
  // ================================================================

  /// 判断 SharedPreferences 键是否为聊天相关键。
  ///
  /// 聊天键仅包括：对话数据和活跃对话ID。
  /// 所有非 `flutter.*` 前缀的其他键归类为"设置"。
  static bool _isChatPrefKey(String key) {
    return key == 'conversations' || key == 'active_conversation_id';
  }

  static const _browserCookieRetentionKey = 'browser_cookie_retention';

  static const _portableAppDataPathPrefix = 'stroom-app-data:/';

  /// Makes task file references portable by storing paths relative to the
  /// Stroom data directory inside the archive. Paths outside that directory
  /// are left untouched because the app cannot safely relocate them.
  static Object? _mapPortableTaskPaths(
    Object? value, {
    required String appDir,
    required bool restoring,
    bool removePortablePaths = false,
    bool isWebLibraryReference = false,
  }) {
    if (value is String) {
      if (restoring &&
          removePortablePaths &&
          value.startsWith(_portableAppDataPathPrefix)) {
        return null;
      }
      if (restoring && value.startsWith(_portableAppDataPathPrefix)) {
        final relative = value.substring(_portableAppDataPathPrefix.length);
        if (!(_isSafeRelativeArchivePath(relative))) return value;
        if (kIsWeb || WebFileStore.isTestMode) return relative;
        return p.joinAll([appDir, ...relative.split('/')]);
      }
      if (!(restoring)) {
        if (value.startsWith('attachments/') ||
            (kIsWeb &&
                isWebLibraryReference &&
                const [
                  'files/',
                  'pictures/',
                  'videos/',
                  'texts/',
                  'tts_audio/',
                ].any(value.startsWith) &&
                _isSafeRelativeArchivePath(value))) {
          return '$_portableAppDataPathPrefix$value';
        }
        if (value.startsWith('task_flow_temporary/') &&
            _isSafeRelativeArchivePath(value)) {
          return '$_portableAppDataPathPrefix$value';
        }
        if (value.startsWith('temp_edited/')) {
          return '$_portableAppDataPathPrefix'
              'attachments/${p.posix.basename(value)}';
        }
        final normalizedAppDir = p.normalize(appDir);
        final normalizedPath = p.normalize(value);
        if (p.isAbsolute(normalizedPath) &&
            p.isWithin(normalizedAppDir, normalizedPath)) {
          final relative = p.relative(normalizedPath, from: normalizedAppDir);
          return '$_portableAppDataPathPrefix'
              '${relative.split(p.separator).join('/')}';
        }
      }
      return value;
    }
    if (value is List) {
      return value
          .map(
            (child) => _mapPortableTaskPaths(
              child,
              appDir: appDir,
              restoring: restoring,
              removePortablePaths: removePortablePaths,
            ),
          )
          .toList();
    }
    if (value is Map) {
      final mapped = value.map(
        (key, child) => MapEntry(
          key,
          _mapPortableTaskPaths(
            child,
            appDir: appDir,
            restoring: restoring,
            removePortablePaths: removePortablePaths,
            isWebLibraryReference: const {
                  'downloadedFilePath',
                  'nativeRegisteredPath',
                  'fileReference',
                }.contains(key) ||
                (key == 'inputText' && value['inputManifestType'] != null) ||
                (key == 'text' && value['manifestType'] != null),
          ),
        ),
      );
      if (restoring && !removePortablePaths) {
        // These are durable attachment keys even on native platforms. Only
        // the companion text/inputText fields use an absolute local path.
        for (final key in const ['ownedStoragePath', 'inputStoragePath']) {
          final packed = value[key];
          if (packed is String &&
              packed.startsWith('${_portableAppDataPathPrefix}attachments/')) {
            final relative = packed.substring(
              _portableAppDataPathPrefix.length,
            );
            if (_isSafeRelativeArchivePath(relative)) mapped[key] = relative;
          }
        }
      }
      if (restoring && removePortablePaths) {
        mapped.removeWhere((key, _) {
          final originalValue = value[key];
          return originalValue is String &&
              originalValue.startsWith(_portableAppDataPathPrefix);
        });
        // A temporary artifact is only meaningful while its file reference
        // exists. Drop the ownership marker together with the omitted file.
        mapped.removeWhere(
          (key, child) =>
              key == 'temporaryArtifact' &&
              child is Map &&
              !child.containsKey('reference'),
        );
      }
      return mapped;
    }
    return value;
  }

  static Future<void> _restorePortableTaskPaths(
    BackupSelection selection, {
    required Set<String> taskFilesToRestore,
  }) async {
    if (!(selection.tasks)) return;
    final isWebStore = kIsWeb || WebFileStore.isTestMode;
    final appDir = isWebStore ? '' : await AppStorage.directory;
    for (final relativePath in const [
      'synthesis/tasks.json',
      'catcatch/tasks.json',
      'background/tasks.json',
      'task_flows/flows.json',
      'task_flows/executions.json',
    ]) {
      if (!(taskFilesToRestore.contains(relativePath))) continue;
      try {
        final file = isWebStore
            ? null
            : File(p.joinAll([appDir, ...relativePath.split('/')]));
        final data = isWebStore
            ? await WebFileStore.read(relativePath)
            : file != null && await file.exists()
                ? await file.readAsBytes()
                : null;
        if (data == null) continue;
        final decoded = jsonDecode(utf8.decode(data));
        final restored = _mapPortableTaskPaths(
          decoded,
          appDir: appDir,
          restoring: true,
          removePortablePaths: !selection.includeMediaFiles,
        );
        final restoredJson = jsonEncode(restored);
        if (isWebStore) {
          await WebFileStore.write(
            relativePath,
            Uint8List.fromList(utf8.encode(restoredJson)),
          );
        } else {
          await AtomicFile.writeString(file!, restoredJson);
        }
      } catch (e) {
        throw Exception('恢复任务文件路径失败：$relativePath ($e)');
      }
    }
  }

  /// Device-specific filesystem permissions cannot be transferred safely.
  static bool _isDeviceLocalPreferenceKey(String key) =>
      key == AttachmentRecovery.versionKey ||
      key == AttachmentRecovery.indexKey ||
      key == 'backup_saf_uri' ||
      key == 'browser_cookie_backup_restore_pending';

  /// 判断一个 SharedPreferences 键是否属于 [selection] 中选中的类别。
  ///
  /// `flutter.*` 内部键永不参与备份/恢复/清除。
  static bool _isKeyInSelection(String key, BackupSelection selection) {
    if (key.startsWith('flutter.') ||
        _isDeviceLocalPreferenceKey(key) ||
        DataMigrationService.isFormatMetadataKey(key)) {
      return false;
    }
    if (key == _browserCookieRetentionKey) {
      return selection.settings && selection.browserCookies;
    }
    if (_isChatPrefKey(key)) return selection.chatRecordsAndAttachments;
    return selection.settings;
  }

  /// 短暂的延迟以让出事件循环，确保 UI 可以处理帧渲染。
  /// 这是防止导出备份时页面冻结的关键机制。
  ///
  /// 生产环境中使用 1ms 定时器，确保事件循环有机会处理帧渲染请求；
  /// 测试环境中使用 Future.microtask，因为 Flutter 测试的 FakeAsync Zone
  /// 会将所有 Future.delayed 创建为 FakeTimer，无法被简单的 await 推进，
  /// 必须通过 pump() 才能完成。
  static Future<void> _yieldToEventLoop() {
    // 测试环境：使用微任务（FakeAsync 中不会创建 FakeTimer）
    if (WebFileStore.isTestMode) {
      return Future<void>.microtask(() {});
    }
    // 生产环境：1ms 定时器，通过事件循环让出给帧渲染
    return Future<void>.delayed(const Duration(milliseconds: 1));
  }

  /// 将 Archive 中的文件列表提取为可跨隔离传输的格式。
  static List<Map<String, Object?>> _extractArchiveFiles(Archive archive) {
    final files = <Map<String, Object?>>[];
    for (final file in archive.files) {
      if (file.isFile) {
        files.add({
          'name': file.name,
          'size': file.size,
          'content': Uint8List.fromList(file.content as List<int>),
        });
      }
    }
    return files;
  }

  /// 在后台隔离（Isolate）中执行 zip 编码，避免阻塞主 UI 线程。
  ///
  /// [files] 是 [_extractArchiveFiles] 提取的可传输文件列表。
  /// 在测试模式下（Isolate 无法在 Flutter 测试环境的 FakeAsync Zone 中正常
  /// 工作），回退到同步编码。在其他不支持 Isolate 的环境也回退到同步编码。
  static Future<Uint8List> _encodeArchiveInBackground(
    List<Map<String, Object?>> files,
  ) async {
    // 测试模式下无法使用 Isolate.run（FakeAsync Zone 不支持真正的 Isolate），
    // 回退到同步编码
    if (WebFileStore.isTestMode) {
      return _encodeArchiveSync(files);
    }

    try {
      return await Isolate.run(() {
        final archive = Archive();
        for (final f in files) {
          final name = f['name'] as String;
          final content = f['content'] as Uint8List;
          archive.addFile(ArchiveFile(name, content.length, content));
        }
        final encoded = ZipEncoder().encode(archive);
        return Uint8List.fromList(encoded);
      });
    } on UnsupportedError catch (e) {
      // Isolate 不可用（如部分 Web 环境），回退到同步编码
      // 同步编码会短暂阻塞主线程，但至少功能可用
      debugPrint('Isolate 编码不可用，回退到同步编码: $e');
      return _encodeArchiveSync(files);
    }
  }

  /// 同步编码（回退路径）— 直接在当前线程执行 zip 编码。
  static Uint8List _encodeArchiveSync(List<Map<String, Object?>> files) {
    final archive = Archive();
    for (final f in files) {
      final name = f['name'] as String;
      final content = f['content'] as Uint8List;
      archive.addFile(ArchiveFile(name, content.length, content));
    }
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  /// 构建备份归档的字节数据（双平台通用）。
  ///
  /// [isCancelled] 是一个可选的回调，在每次让出事件循环时被调用。
  /// 如果返回 `true`，则抛出 [BackupCancelledException] 终止备份。
  ///
  /// [selection] 控制哪些数据类别包含在归档中。默认全量。
  ///
  /// 备份格式版本：
  /// - v1: preferences.json（聊天+设置合并）+ attachments/ 分开
  /// - v2: chat_data.json（聊天记录）+ settings.json（设置）+
  ///       attachments/ 作为聊天记录和附件的一部分
  static Future<Uint8List> _buildBackupBytes({
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    AttachmentExportCheck? attachmentCheck,
    BackupSelection selection = BackupSelection.all,
  }) async {
    void checkCancelled() {
      if (isCancelled != null && isCancelled()) {
        throw const BackupCancelledException();
      }
    }

    onProgress?.call(0.0);
    await _yieldToEventLoop();
    checkCancelled();
    final archive = Archive();
    final unifiedFilesSnapshot =
        DirectoryMode.unified && selection.includeMediaFiles
            ? _UnifiedLibraryFilesSnapshot()
            : null;
    final browserCookieSnapshot =
        selection.browserCookies && !kIsWeb && !WebFileStore.isTestMode
            ? await BrowserCookieService.snapshotCookiesForBackup()
            : null;
    final ankiDbPath = await _findAnkiDatabasePath(selection);

    // 1. manifest.json（始终包含）
    debugPrint('[BackupService] _buildBackupBytes: building manifest');
    final manifest = {
      'version': 3,
      'createdAt': DateTime.now().toIso8601String(),
      'appVersion': appVersion,
      'dataParts': _exportedPartIds(
        selection,
        hasBrowserCookieSnapshot: browserCookieSnapshot != null,
        hasAnkiDatabase: ankiDbPath != null,
      ).toList(),
      'dataPartVersions': await DataMigrationService.getStoredPartVersions(),
    };
    addStringToArchive(archive, 'manifest.json', jsonEncode(manifest));
    onProgress?.call(0.05);
    await _yieldToEventLoop();
    checkCancelled();

    // Directory mode archives carry paths directly and need no record index.
    // Keep the old manifest codec only for archives created before cutover.

    addStringToArchive(
      archive,
      'directory_manifest.json',
      jsonEncode({
        'version': 1,
        'folders': await _directoryArchiveFolders(selection),
      }),
    );

    onProgress?.call(0.15);
    await _yieldToEventLoop();
    checkCancelled();

    // 3. SharedPreferences — 拆分聊天记录和设置
    // chatRecordsAndAttachments → chat_data.json（聊天相关键）
    // settings → settings.json（设置相关键）
    final chatData = <String, dynamic>{};
    final settingsData = <String, dynamic>{};

    if (selection.chatRecordsAndAttachments || selection.settings) {
      debugPrint('[BackupService] _buildBackupBytes: reading preferences');
      final prefs = await SharedPreferences.getInstance();
      for (final key in prefs.getKeys()) {
        if (key.startsWith('flutter.') ||
            DataMigrationService.isFormatMetadataKey(key) ||
            _isDeviceLocalPreferenceKey(key) ||
            (key == _browserCookieRetentionKey && !selection.browserCookies)) {
          continue;
        }
        if (_isChatPrefKey(key)) {
          if (selection.chatRecordsAndAttachments) {
            chatData[key] = prefs.get(key);
          }
        } else {
          if (selection.settings) {
            settingsData[key] = prefs.get(key);
          }
        }
      }
    }

    if (selection.chatRecordsAndAttachments) {
      await attachmentCheck?.applyTo(chatData);
      addStringToArchive(archive, 'chat_data.json', jsonEncode(chatData));
    }
    if (selection.settings) {
      addStringToArchive(archive, 'settings.json', jsonEncode(settingsData));
    }
    onProgress?.call(0.25);
    await _yieldToEventLoop();
    checkCancelled();

    // 4. 任务文件（按存储格式：synthesis/tasks.json, catcatch/tasks.json）
    if (selection.tasks) {
      debugPrint('[BackupService] _buildBackupBytes: adding task files');
      if (!kIsWeb && !WebFileStore.isTestMode) {
        final appDir = await AppStorage.directory;
        final taskFlowAttachmentPaths = selection.includeMediaFiles
            ? await _taskFlowAttachmentPathsForBackup(appDir)
            : <String, String>{};
        await _addPortableTaskFileToArchive(
          archive,
          'synthesis/tasks.json',
          p.join(appDir, 'synthesis', 'tasks.json'),
          appDir: appDir,
        );
        await _addPortableTaskFileToArchive(
          archive,
          'catcatch/tasks.json',
          p.join(appDir, 'catcatch', 'tasks.json'),
          appDir: appDir,
        );
        await _addPortableTaskFileToArchive(
          archive,
          'background/tasks.json',
          p.join(appDir, 'background', 'tasks.json'),
          appDir: appDir,
        );
        await _addPortableTaskFileToArchive(
          archive,
          'task_flows/flows.json',
          p.join(appDir, 'task_flows', 'flows.json'),
          appDir: appDir,
        );
        await _addPortableTaskFileToArchive(
          archive,
          'task_flows/executions.json',
          p.join(appDir, 'task_flows', 'executions.json'),
          appDir: appDir,
        );
        if (selection.includeMediaFiles) {
          for (final entry in taskFlowAttachmentPaths.entries) {
            final data = await File(entry.value).readAsBytes();
            archive.addFile(
              ArchiveFile(
                'task_flow_attachments/${entry.key}',
                data.length,
                data,
              ),
            );
          }
          await _addDirectoryToArchive(
            archive,
            archivePrefix: 'catcatch/completed',
            sourcePath: p.join(appDir, 'catcatch', 'completed'),
          );
          await _addDirectoryToArchive(
            archive,
            archivePrefix: 'task_flow_temporary',
            sourcePath: p.join(appDir, 'task_flow_temporary'),
          );
        }
        await _addTaskStateFileToArchive(
          archive,
          appDir: appDir,
          archiveName: 'task_state/task_list_last_read.json',
          sourceName: 'task_list_last_read.json',
        );
        await _addTaskStateFileToArchive(
          archive,
          appDir: appDir,
          archiveName: 'task_state/app_launches.json',
          sourceName: 'app_launches.json',
        );
      } else if (kIsWeb) {
        // Use the same JSON keys as the live Web providers. Older Web
        // archives did not declare tasks and contained only placeholders.
        for (final key in const [
          'synthesis/tasks.json',
          'catcatch/tasks.json',
          'background/tasks.json',
          'task_flows/flows.json',
          'task_flows/executions.json',
        ]) {
          final data = await WebFileStore.read(key, readOnly: true);
          final rows = data == null ? [] : jsonDecode(utf8.decode(data));
          final portable = _mapPortableTaskPaths(
            rows,
            appDir: '',
            restoring: false,
          );
          addStringToArchive(archive, key, jsonEncode(portable));
        }
        if (selection.includeMediaFiles) {
          final keys = await _collectTaskFlowAttachmentKeys(const {
            'task_flows/flows.json',
            'task_flows/executions.json',
          });
          if (keys == null) {
            throw const DataManagementPreflightException('无法读取任务流附件引用，已取消备份。');
          }
          final store = await DirectoryMode.store('attachments');
          for (final key in keys) {
            if (!key.startsWith('attachments/')) continue;
            final relative = key.substring('attachments/'.length);
            final data = await store.read(relative);
            archive.addFile(
              ArchiveFile('task_flow_attachments/$relative', data.length, data),
            );
          }
          for (final prefix in const [
            'catcatch/completed',
            'task_flow_temporary',
          ]) {
            await _addDirectoryToArchive(
              archive,
              archivePrefix: prefix,
              sourcePath: '',
            );
          }
        }
      } else {
        addStringToArchive(archive, 'synthesis/tasks.json', '[]');
        addStringToArchive(archive, 'catcatch/tasks.json', '[]');
        addStringToArchive(archive, 'background/tasks.json', '[]');
        addStringToArchive(archive, 'task_flows/flows.json', '[]');
        addStringToArchive(archive, 'task_flows/executions.json', '[]');
      }
      if (selection.includeMediaFiles && !kIsWeb && !WebFileStore.isTestMode) {
        final catcatchDir = p.join(await AppStorage.directory, 'catcatch');
        await _addCatCatchRuntimeFilesToArchive(
          archive,
          catcatchDir: catcatchDir,
        );
      }
    }
    onProgress?.call(0.35);
    await _yieldToEventLoop();
    checkCancelled();

    // 4b. Anki 闪卡数据库（原始格式）
    if (ankiDbPath != null) {
      await addTaskFileToArchive(
        archive,
        'anki/collection.anki2',
        ankiDbPath,
        required: true,
      );
      if (selection.includeMediaFiles) {
        await _addDirectoryToArchive(
          archive,
          archivePrefix: 'anki/collection.media',
          sourcePath: await _appDataDirectoryPath('collection.media'),
        );
      }
    }

    // 4c. 浏览器Cookies持久化数据
    if (browserCookieSnapshot != null) {
      addStringToArchive(
        archive,
        _browserCookieArchivePath,
        jsonEncode(browserCookieSnapshot),
      );
    }

    // 5. 二进制文件（按存储格式：pictures/, tts_audio/, videos/, texts/, attachments/）
    debugPrint('[BackupService] _buildBackupBytes: adding binary files');

    if (selection.pictures && selection.includeMediaFiles) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: 'pictures',
        sourcePath: await _appDataDirectoryPath('pictures'),
        unifiedFilesSnapshot: unifiedFilesSnapshot,
      );
    }
    onProgress?.call(0.5);
    await _yieldToEventLoop();
    checkCancelled();

    if (selection.audio && selection.includeMediaFiles) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: 'tts_audio',
        sourcePath: await _appDataDirectoryPath('tts_audio'),
        unifiedFilesSnapshot: unifiedFilesSnapshot,
      );
      if (!kIsWeb && !WebFileStore.isTestMode) {
        await _addAudioRecordingDraftsToArchive(
          archive,
          appDir: await AppStorage.directory,
        );
      }
    }
    onProgress?.call(0.65);
    await _yieldToEventLoop();
    checkCancelled();

    if (selection.videos && selection.includeMediaFiles) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: 'videos',
        sourcePath: await _appDataDirectoryPath('videos'),
        unifiedFilesSnapshot: unifiedFilesSnapshot,
      );
    }
    onProgress?.call(0.75);
    await _yieldToEventLoop();
    checkCancelled();

    if (selection.texts && selection.includeMediaFiles) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: 'texts',
        sourcePath: await _appDataDirectoryPath('texts'),
        unifiedFilesSnapshot: unifiedFilesSnapshot,
      );
    }
    if (DirectoryMode.unified &&
        selection.includeMediaFiles &&
        _unifiedSelectionIncludesAllLibraries(selection)) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: _unifiedUnknownFilesArchivePrefix,
        sourcePath: await _appDataDirectoryPath('files'),
        unifiedFilesSnapshot: unifiedFilesSnapshot,
      );
    }
    onProgress?.call(0.8);
    await _yieldToEventLoop();
    checkCancelled();

    if (selection.chatRecordsAndAttachments && selection.includeMediaFiles) {
      final attachmentPaths =
          attachmentCheck?.files.keys ?? await collectAttachmentPaths();
      final pathList = attachmentPaths.toList();
      for (var i = 0; i < pathList.length; i++) {
        final storagePath = pathList[i];
        final parts = storagePath.split('/');
        if (parts.length < 2) continue;
        final subDir = parts[0];
        final fileName = parts.sublist(1).join('/');
        if (attachmentCheck != null) {
          final bytes = await attachmentCheck.readVerified(storagePath);
          archive.addFile(ArchiveFile(storagePath, bytes.length, bytes));
        } else {
          await addFileToArchive(archive, storagePath, subDir, fileName);
        }
        if (i % 10 == 0) {
          await _yieldToEventLoop();
          checkCancelled();
        }
      }
    }
    if (selection.chatRecordsAndAttachments && selection.includeMediaFiles) {
      await _addDirectoryToArchive(
        archive,
        archivePrefix: 'attachments',
        // A chat-only backup must not capture task-owned copies. Otherwise
        // rollback would try to replace a protected, unselected attachment.
        excluded: {
          ...?attachmentCheck?.excluded,
          ...await _taskFlowAttachmentsToPreserve(selection),
        },
        sourcePath: await _appDataDirectoryPath('attachments'),
      );
    }
    onProgress?.call(0.85);
    await _yieldToEventLoop();
    checkCancelled();

    manifest
      ..['fileInventoryVersion'] = 1
      ..['includeMediaFiles'] = selection.includeMediaFiles
      ..['fileInventories'] = _fileInventoriesFromArchive(archive, selection);
    addStringToArchive(archive, 'manifest.json', jsonEncode(manifest));

    // 6. 编码 — 在后台隔离中执行，不阻塞主 UI 线程
    debugPrint('[BackupService] _buildBackupBytes: encoding archive');
    final files = _extractArchiveFiles(archive);
    onProgress?.call(0.9);
    await _yieldToEventLoop();
    checkCancelled();

    final encoded = await _encodeArchiveInBackground(files);
    onProgress?.call(1.0);
    return encoded;
  }

  /// 从字节数据恢复备份（双平台通用）。
  ///
  /// [selection] 控制只恢复哪些数据类别。默认全量恢复。
  ///
  /// [skipPostRestoreMigration] 为 true 时，恢复后不执行
  /// `migrateDataFormatIfNeeded`（数据保持快照中的旧格式与旧版本记录）。
  /// 仅迁移失败回退场景使用：此时迁移代码本身有缺陷，恢复后立即重跑
  /// 同一条坏迁移只会再次破坏数据；保持旧格式 + 旧版本记录才能让
  /// 用户回退旧版应用正常使用（旧版读到旧版本记录，版本哨兵不拦截）。
  ///
  /// 兼容 v1 和 v2 备份格式：
  /// - v1: preferences.json（聊天+设置合并），attachments/ 分开
  /// - v2: chat_data.json（聊天记录）+ settings.json（设置），
  ///       attachments/ 作为聊天记录和附件的一部分
  static Future<List<String>> _restoreFromBytes(
    Uint8List bytes, {
    Set<String>? publishedPaths,
    void Function(double progress)? onProgress,
    BackupSelection selection = BackupSelection.all,
    bool skipPostRestoreMigration = false,
    bool skipMissingCategories = false,
    bool skipRollbackSnapshot = false,
    bool skipAnkiMigrationMarkerInvalidation = false,
    bool replaceBrowserCookiesExactly = false,
  }) {
    Future<List<String>> restore() => AttachmentRecovery.duringRestore(
          () => _restoreFromBytesImpl(
            bytes,
            publishedPaths: publishedPaths,
            selection: selection,
            onProgress: onProgress,
            skipPostRestoreMigration: skipPostRestoreMigration,
            skipMissingCategories: skipMissingCategories,
            skipRollbackSnapshot: skipRollbackSnapshot,
            skipAnkiMigrationMarkerInvalidation:
                skipAnkiMigrationMarkerInvalidation,
            replaceBrowserCookiesExactly: replaceBrowserCookiesExactly,
          ),
        );

    // Internal rollback and startup replay already own the origin lock.
    if (!kIsWeb || skipRollbackSnapshot) return restore();
    return StartupMigrationLock.withLock(
      () async {
        if (await hasInterruptedWebRestore()) {
          throw StateError(
            'Restart Stroom to recover an interrupted restore before importing.',
          );
        }
        await (await SharedPreferences.getInstance()).reload();
        return restore();
      },
      hasPendingWork: () async => true,
    );
  }

  static Future<List<String>> _restoreFromBytesImpl(
    Uint8List bytes, {
    Set<String>? publishedPaths,
    void Function(double progress)? onProgress,
    BackupSelection selection = BackupSelection.all,
    bool skipPostRestoreMigration = false,
    bool skipMissingCategories = false,
    bool skipRollbackSnapshot = false,
    bool skipAnkiMigrationMarkerInvalidation = false,
    bool replaceBrowserCookiesExactly = false,
  }) async {
    onProgress?.call(0.0);
    await _yieldToEventLoop();

    Archive? archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      debugPrint('[BackupService] _restoreFromBytes: 备份文件解压失败: $e');
      throw BackupValidationException('无效的备份文件：无法解压 ($e)');
    }
    onProgress?.call(0.1);
    await _yieldToEventLoop();

    // 读取所有文件内容到内存 Map
    final fileMap = <String, Uint8List>{};
    var fileIndex = 0;
    for (final f in archive) {
      if (f.isFile) {
        fileMap[f.name] = Uint8List.fromList(f.content as List<int>);
      }
      fileIndex++;
      if (fileIndex % 50 == 0) await _yieldToEventLoop();
    }

    debugPrint(
      '[BackupService] _restoreFromBytes: archive decoded (${fileMap.length} files)',
    );

    // ================================================================
    // 预解析并校验备份中的全部 JSON 数据（在删除任何现有文件之前）。
    // 无效备份直接中止恢复，避免"选中类别的文件已被删除但恢复失败"
    // 造成的数据丢失。
    // ================================================================
    final metadata = _validateAndParseMetadata(
      (name) => fileMap[name],
      selection,
      archiveEntries: fileMap.keys.toSet(),
      archiveEntrySizes: {
        for (final entry in fileMap.entries) entry.key: entry.value.length,
      },
      skipMissingCategories: skipMissingCategories,
    );
    final restoreSelection = metadata.restoreSelection;
    _validateArchiveEntryChecksums(archive, fileMap, restoreSelection);
    if (!(replaceBrowserCookiesExactly)) {
      await _preflightBrowserCookieMerge(
        restoreSelection,
        metadata.browserCookiesData,
      );
    }
    final taskFlowAttachmentKeys = await _taskFlowAttachmentsToPreserve(
      restoreSelection,
      taskFilesToReplace: metadata.taskFilesToReplace,
    );
    final deferredTaskFlowExecutionIds =
        await _taskFlowExecutionIdsToCleanupAfterRestore(
      restoreSelection,
      metadata.taskFilesToReplace,
      skipRollbackSnapshot: skipRollbackSnapshot,
    );
    await _validateAttachmentRestoreTargets(
      restoreSelection,
      archive.files.map((file) => file.name),
      entryFingerprint: (name) {
        final data = fileMap[name];
        return data == null ? null : sha256.convert(data).toString();
      },
      taskFlowAttachmentKeysToPreserve: taskFlowAttachmentKeys,
    );
    final collisionEntries = metadata.isDirectoryArchive
        ? fileMap.keys
        : _legacyRestoreCollisionEntryNames(fileMap.keys);
    await _validateMediaRestoreTargetCollisions(
      restoreSelection,
      collisionEntries,
      entryFingerprint: (name) {
        final data = fileMap[name];
        return data == null ? null : sha256.convert(data).toString();
      },
      completeFileInventories: metadata.completeFileInventories,
      directoryFolders: metadata.isDirectoryArchive
          ? _restoreFolderDestinations(metadata, restoreSelection)
          : const {},
    );
    if (restoreSelection.browserCookies) {
      try {
        await BrowserProfileService.prepareForRestore();
      } catch (e) {
        throw DataManagementPreflightException('请先重启应用，完成上一次内置浏览器数据操作后再导入：$e');
      }
    }
    onProgress?.call(0.15);
    await _yieldToEventLoop();

    // Resolve every archive entry to its destination and retain its bytes
    // before clearing selected live data.
    final stagedEntries =
        <({String subDir, String fileName, Uint8List bytes})>[];
    for (final entry in fileMap.entries) {
      await _restoreArchiveEntry(entry.key, restoreSelection, (
        subDir,
        fileName,
      ) async {
        stagedEntries.add((
          subDir: subDir,
          fileName: fileName,
          bytes: entry.value,
        ));
      }, deferAnkiMigrationMarkerInvalidation: true);
    }
    if (!(metadata.isDirectoryArchive)) {
      final converted = await _convertLegacyArchiveEntries(
        metadata,
        stagedEntries,
      );
      stagedEntries
        ..clear()
        ..addAll(converted);
      await _validateAttachmentRestoreTargets(
        restoreSelection,
        converted
            .where((entry) => entry.subDir == 'attachments')
            .map((entry) => 'attachments/${entry.fileName}'),
        entryFingerprint: (_) => null,
        taskFlowAttachmentKeysToPreserve: taskFlowAttachmentKeys,
        convertedTargets: true,
      );
      await _validateLegacySharedNamespaceTargets(
        converted
            .map((entry) => (subDir: entry.subDir, fileName: entry.fileName)),
        _legacyRestoreFolderTargets(metadata, restoreSelection),
        restoreSelection,
        metadata.completeFileInventories,
      );
      final convertedBytes = {
        for (final entry in converted)
          if (_isLegacySharedMediaRoot(entry.subDir))
            '${entry.subDir}/${entry.fileName}': entry.bytes,
      };
      await _validateMediaRestoreTargetCollisions(
        restoreSelection,
        convertedBytes.keys,
        entryFingerprint: (name) {
          final data = convertedBytes[name];
          return data == null ? null : sha256.convert(data).toString();
        },
        completeFileInventories: metadata.completeFileInventories,
        directoryFolders:
            _restoreFolderDestinations(metadata, restoreSelection),
      );
    }

    await _validateUnifiedAudioCompanionRestoreTargets(
      restoreSelection,
      stagedEntries.map(
        (entry) => (
          path: '${entry.subDir}/${entry.fileName}',
          loadBytes: () async => entry.bytes,
          stagedPath: null,
        ),
      ),
      metadata.completeFileInventories,
    );

    final rollbackBytes = skipRollbackSnapshot
        ? null
        : await _buildBackupBytes(selection: restoreSelection);
    final webStoreJournal =
        skipRollbackSnapshot || !(kIsWeb || WebFileStore.isTestMode)
            ? null
            : await _snapshotSelectedWebStoreFiles(
                restoreSelection,
                rollbackBytes!,
              );
    try {
      // 先清除本次确实要恢复的数据类别。手动导入会先将备份中不存在的类别
      // 从 restoreSelection 排除，避免空备份内容清掉当前数据。
      await _prepareSelectedFilesForRestore(
        restoreSelection,
        taskFlowAttachmentKeys: taskFlowAttachmentKeys,
        taskFilesToReplace: metadata.taskFilesToReplace,
        completeFileInventories: metadata.completeFileInventories,
        deferAnkiMigrationMarkerInvalidation: true,
      );

      // 恢复数据库记录与 SharedPreferences（使用已解析校验的数据）
      debugPrint('[BackupService] _restoreFromBytes: restoring database');
      await _restoreRecordsAndPrefs(metadata, restoreSelection);
      await _restoreDirectoryFolders(metadata, restoreSelection);
      onProgress?.call(0.55);
      await _yieldToEventLoop();

      // Restore selected binary files and task files from the staged entries.
      debugPrint(
        '[BackupService] _restoreFromBytes: restoring binary files (selection: ${restoreSelection.selectedLabels})',
      );
      for (var restoreIndex = 0;
          restoreIndex < stagedEntries.length;
          restoreIndex++) {
        final entry = stagedEntries[restoreIndex];
        beforeRestoreBinaryPublishForTesting?.call(restoreIndex);
        await _publishRestoredEntry(entry.subDir, entry.fileName, entry.bytes);
        if ((restoreIndex + 1) % 20 == 0) await _yieldToEventLoop();
      }
      await _restorePortableTaskPaths(
        restoreSelection,
        taskFilesToRestore: metadata.taskFilesToReplace,
      );
      final restoredPaths = publishedPaths ?? <String>{};
      for (final entry in stagedEntries) {
        restoredPaths.add(
          '${DirectoryMode.canonicalRoot(entry.subDir)}/${entry.fileName}',
        );
      }
      await _reconcileRestoredTaskOutputVersions(
        restoreSelection,
        restoredPaths: restoredPaths,
        taskFiles: metadata.taskFilesToReplace,
      );

      // 数据迁移：确保恢复后的数据格式是最新的
      final restoredPartIds = _restoredPartIds(metadata, restoreSelection);
      final deferVersionCommit =
          !skipPostRestoreMigration && !_isBackupFlutterTest;
      final restoredPartVersions =
          await DataMigrationService.mergeRestoredPartVersions(
        backupVersions: metadata.dataPartVersions,
        restoredParts: restoredPartIds,
        deferCommit: deferVersionCommit,
      );
      if (!skipPostRestoreMigration && restoredPartIds.isNotEmpty) {
        await DataMigrationService.migrateDataFormatIfNeeded(
          onlyParts: restoredPartIds,
          restoredPartVersions:
              deferVersionCommit ? restoredPartVersions : null,
          validateRestoredDataBeforeVersionCommit: deferVersionCommit,
        );
      }
      if (restoreSelection.ankiData && !skipAnkiMigrationMarkerInvalidation) {
        await _invalidateAnkiSyncMetadataMigrationMarker();
      }
      await _restoreBrowserCookiesAfterDataRestore(
        restoreSelection,
        metadata.browserCookiesData,
        replaceExisting: replaceBrowserCookiesExactly,
      );
      if (webStoreJournal != null) {
        await _deleteWebStoreRollbackJournal(webStoreJournal);
      }
    } catch (restoreError, restoreStackTrace) {
      if (skipRestoreRollbackForTesting) {
        Error.throwWithStackTrace(restoreError, restoreStackTrace);
      }
      if (rollbackBytes != null) {
        final publishHook = beforeRestoreBinaryPublishForTesting;
        beforeRestoreBinaryPublishForTesting = null;
        Object? rollbackError;
        StackTrace? rollbackStackTrace;
        try {
          final rollbackPaths = <String>{};
          try {
            await _restoreFromBytes(
              rollbackBytes,
              publishedPaths: rollbackPaths,
              selection: restoreSelection,
              skipPostRestoreMigration: true,
              skipMissingCategories: true,
              skipRollbackSnapshot: true,
              skipAnkiMigrationMarkerInvalidation: true,
              replaceBrowserCookiesExactly: true,
            );
          } catch (error, stackTrace) {
            rollbackError = error;
            rollbackStackTrace = stackTrace;
          }
          if (webStoreJournal != null && rollbackError == null) {
            try {
              await _replayWebStoreRollbackJournal(
                webStoreJournal,
                publishedPaths: rollbackPaths,
              );
            } catch (error, stackTrace) {
              rollbackError ??= error;
              rollbackStackTrace ??= stackTrace;
            }
          }
          if (rollbackError != null) {
            debugPrint(
              '[BackupService] byte restore rollback failed: $rollbackError\n'
              '${rollbackStackTrace ?? StackTrace.current}',
            );
            throw StateError(
              'Restore failed: $restoreError; rollback also failed: $rollbackError.',
            );
          }
        } finally {
          beforeRestoreBinaryPublishForTesting = publishHook;
        }
      }
      Error.throwWithStackTrace(restoreError, restoreStackTrace);
    }
    if (await _deleteTaskFlowTemporaryArtifacts(deferredTaskFlowExecutionIds)) {
      throw _RestoreTemporaryArtifactCleanupException();
    }
    onProgress?.call(1.0);
    return metadata.skippedLabels;
  }

  // ================================================================
  // 流式恢复（原生）：_restoreFromBytes 的磁盘流式等价实现
  // ================================================================

  /// 从磁盘 ZIP 文件流式恢复（原生平台，[restoreBackup] 使用）。
  ///
  /// 与 [_restoreFromBytes]（Web/内存版）的恢复语义完全一致，但内存
  /// 策略不同：
  /// 1. 只解析 ZIP 中央目录（文件末尾小块），不把整个备份包读进内存；
  /// 2. 元数据文件（manifest / 数据库清单 / 偏好设置）按需少量读取；
  /// 3. 二进制条目按 64KB 分块流式解压并直接落盘（见 [_ZipStreamReader]）。
  ///
  /// 峰值内存 O(最大元数据文件 + 分块缓冲)，不随备份体积增长 ——
  /// 手动导入含数百 MB 视频的备份不再 OOM（与旧自动备份的流式创建对称）。
  static Future<List<String>> _restoreFromZipFile(
    String zipPath, {
    void Function(double progress)? onProgress,
    BackupSelection selection = BackupSelection.all,
    bool skipPostRestoreMigration = false,
    bool skipMissingCategories = false,
    bool trustEmptyLegacyTaskPayloads = false,
    bool useStartupPreferenceAdapter = false,
    bool skipAnkiMigrationMarkerInvalidation = false,
    bool skipAnkiSyncIndexClear = false,
    bool skipRollbackSnapshot = false,
    bool replaceBrowserCookiesExactly = false,
  }) =>
      AttachmentRecovery.duringRestore(
        () => _restoreFromZipFileImpl(
          zipPath,
          selection: selection,
          onProgress: onProgress,
          skipPostRestoreMigration: skipPostRestoreMigration,
          skipMissingCategories: skipMissingCategories,
          trustEmptyLegacyTaskPayloads: trustEmptyLegacyTaskPayloads,
          useStartupPreferenceAdapter: useStartupPreferenceAdapter,
          skipAnkiMigrationMarkerInvalidation:
              skipAnkiMigrationMarkerInvalidation,
          skipAnkiSyncIndexClear: skipAnkiSyncIndexClear,
          skipRollbackSnapshot: skipRollbackSnapshot,
          replaceBrowserCookiesExactly: replaceBrowserCookiesExactly,
        ),
      );

  static Future<List<String>> _restoreFromZipFileImpl(
    String zipPath, {
    void Function(double progress)? onProgress,
    BackupSelection selection = BackupSelection.all,
    bool skipPostRestoreMigration = false,
    bool skipMissingCategories = false,
    bool trustEmptyLegacyTaskPayloads = false,
    bool useStartupPreferenceAdapter = false,
    bool skipAnkiMigrationMarkerInvalidation = false,
    bool skipAnkiSyncIndexClear = false,
    bool skipRollbackSnapshot = false,
    bool replaceBrowserCookiesExactly = false,
  }) async {
    onProgress?.call(0.0);
    await _yieldToEventLoop();

    late _ZipStreamReader reader;
    try {
      reader = _ZipStreamReader(zipPath);
    } catch (e) {
      debugPrint('[BackupService] _restoreFromZipFile: 无法解析备份文件: $e');
      throw BackupValidationException('无效的备份文件：无法读取 ($e)');
    }
    onProgress?.call(0.1);
    await _yieldToEventLoop();
    try {
      // ================================================================
      // 预解析并校验备份中的全部 JSON 数据（在删除任何现有文件之前）。
      // 无效备份直接中止恢复，避免"选中类别的文件已被删除但恢复失败"
      // 造成的数据丢失。
      //
      // 注意：元数据读取和所选条目的尺寸/CRC 预检都在删除之前；条目
      // 损坏会包装为 BackupValidationException，表示现有数据没有变动。
      // 预检通过后，实际写入仍可能因文件系统错误中断；这些错误不包装，
      // 让调用方提示恢复未完成并建议重启。
      // ================================================================
      final metadata = _validateAndParseMetadata(
        (name) {
          try {
            return reader.readMetaFile(name);
          } on _RestoreEntryCorruptException catch (e) {
            throw BackupValidationException('无效的备份文件：$e');
          }
        },
        selection,
        archiveEntries: reader.entries.map((entry) => entry.name).toSet(),
        archiveEntrySizes: {
          for (final entry in reader.entries)
            entry.name: entry.uncompressedSize,
        },
        skipMissingCategories: skipMissingCategories,
        trustEmptyLegacyTaskPayloads: trustEmptyLegacyTaskPayloads,
      );
      final restoreSelection = metadata.restoreSelection;
      _validateZipEntryChecksumsBeforeRestore(reader, restoreSelection);
      if (!(replaceBrowserCookiesExactly)) {
        await _preflightBrowserCookieMerge(
          restoreSelection,
          metadata.browserCookiesData,
        );
      }
      final taskFlowAttachmentKeys = await _taskFlowAttachmentsToPreserve(
        restoreSelection,
        taskFilesToReplace: metadata.taskFilesToReplace,
      );
      final deferredTaskFlowExecutionIds =
          await _taskFlowExecutionIdsToCleanupAfterRestore(
        restoreSelection,
        metadata.taskFilesToReplace,
        skipRollbackSnapshot: skipRollbackSnapshot,
      );
      await _validateAttachmentRestoreTargets(
        restoreSelection,
        reader.entries.map((entry) => entry.name),
        entryFingerprint: reader.entryFingerprint,
        taskFlowAttachmentKeysToPreserve: taskFlowAttachmentKeys,
      );
      final collisionEntries = metadata.isDirectoryArchive
          ? reader.entries.map((entry) => entry.name)
          : _legacyRestoreCollisionEntryNames(
              reader.entries.map((entry) => entry.name),
            );
      await _validateMediaRestoreTargetCollisions(
        restoreSelection,
        collisionEntries,
        entryFingerprint: reader.entryFingerprint,
        completeFileInventories: metadata.completeFileInventories,
        directoryFolders: metadata.isDirectoryArchive
            ? _restoreFolderDestinations(metadata, restoreSelection)
            : const {},
      );
      if (restoreSelection.browserCookies) {
        try {
          await BrowserProfileService.prepareForRestore();
        } catch (e) {
          throw DataManagementPreflightException(
            '请先重启应用，完成上一次内置浏览器数据操作后再导入：$e',
          );
        }
      }
      onProgress?.call(0.15);
      await _yieldToEventLoop();

      // Extract every selected binary entry to a private staging directory
      // before changing any selected destination files, records or prefs.
      // This keeps a late ZIP read/decompression/filesystem failure from
      // leaving a partially restored app state.
      final appDir =
          WebFileStore.isTestMode ? null : await AppStorage.directory;
      final stageParent =
          appDir == null ? Directory.systemTemp : Directory(appDir);
      final stagingDirectory = await stageParent.createTemp(
        '.stroom-restore-$pid-',
      );
      final stagedEntries = <({String subDir, String fileName, String path})>[];
      Directory? rollbackDirectory;
      var retainRollbackSnapshot = false;
      try {
        debugPrint(
          '[BackupService] _restoreFromZipFile: staging binary files '
          '(selection: ${restoreSelection.selectedLabels})',
        );
        var handledEntryCount = 0;
        for (final entry in reader.entries) {
          final handled = await _restoreArchiveEntry(
            entry.name,
            restoreSelection,
            (subDir, fileName) async {
              final stagedFile = File(
                p.join(stagingDirectory.path, subDir, fileName),
              );
              await stagedFile.parent.create(recursive: true);
              await AtomicFile.writeFromSync(
                stagedFile,
                (output) => reader.extractEntry(entry, output.writeFromSync),
              );
              stagedEntries.add((
                subDir: subDir,
                fileName: fileName,
                path: stagedFile.path,
              ));
            },
            deferAnkiMigrationMarkerInvalidation: true,
          );
          if (handled) {
            handledEntryCount++;
            if (handledEntryCount % 20 == 0) await _yieldToEventLoop();
          }
        }

        if (!(metadata.isDirectoryArchive)) {
          final List<
              ({
                String subDir,
                String fileName,
                Future<Uint8List> Function() loadBytes
              })> converted;
          try {
            converted = await _convertLegacyArchiveStagedFiles(
              metadata,
              stagedEntries,
            );
          } on ArgumentError catch (error) {
            throw DataManagementPreflightException(
              '旧版备份中的媒体文件路径冲突，已取消导入：$error',
            );
          }
          await _validateAttachmentRestoreTargets(
            restoreSelection,
            converted
                .where((entry) => entry.subDir == 'attachments')
                .map((entry) => 'attachments/${entry.fileName}'),
            entryFingerprint: (_) => null,
            taskFlowAttachmentKeysToPreserve: taskFlowAttachmentKeys,
            convertedTargets: true,
          );
          await _validateLegacySharedNamespaceTargets(
            converted.map(
              (entry) => (subDir: entry.subDir, fileName: entry.fileName),
            ),
            _legacyRestoreFolderTargets(metadata, restoreSelection),
            restoreSelection,
            metadata.completeFileInventories,
          );
          await _validateMediaRestoreTargetCollisions(
            restoreSelection,
            converted
                .where((entry) => _isLegacySharedMediaRoot(entry.subDir))
                .map((entry) => '${entry.subDir}/${entry.fileName}'),
            entryFingerprint: (_) => null,
            completeFileInventories: metadata.completeFileInventories,
            directoryFolders: _restoreFolderDestinations(
              metadata,
              restoreSelection,
            ),
          );
          stagedEntries.clear();
          for (final entry in converted) {
            final stagedFile = File(
              p.join(
                stagingDirectory.path,
                'converted',
                entry.subDir,
                entry.fileName,
              ),
            );
            await stagedFile.parent.create(recursive: true);
            await AtomicFile.writeBytes(stagedFile, await entry.loadBytes());
            stagedEntries.add((
              subDir: entry.subDir,
              fileName: entry.fileName,
              path: stagedFile.path,
            ));
          }
        }

        await _validateUnifiedAudioCompanionRestoreTargets(
          restoreSelection,
          stagedEntries.map(
            (entry) => (
              path: '${entry.subDir}/${entry.fileName}',
              loadBytes: () => File(entry.path).readAsBytes(),
              stagedPath: entry.path,
            ),
          ),
          metadata.completeFileInventories,
        );

        // Keep a streaming snapshot of the selected pre-restore state. If a
        // staged file cannot be published, the restore can roll back files,
        // manifest records, and selected preferences together.
        String? rollbackArchivePath;
        File? rollbackMarker;
        if (!(skipRollbackSnapshot)) {
          final rollbackParent =
              appDir == null ? Directory.systemTemp : Directory(appDir);
          rollbackDirectory = await rollbackParent.createTemp(
            '$_restoreRollbackDirectoryPrefix$pid-',
          );
          rollbackArchivePath = p.join(
            rollbackDirectory.path,
            'pre-restore.zip',
          );
          await _createBackup(
            outputPath: rollbackArchivePath,
            selection: restoreSelection,
            useStartupPreferenceAdapter: useStartupPreferenceAdapter,
            skipMissingSelectedFiles: true,
          );
          if (appDir != null) {
            final snapshotState = await _readSnapshotSelection(
              rollbackArchivePath,
            );
            rollbackMarker = File(
              p.join(rollbackDirectory.path, _restoreInProgressMarker),
            );
            final markerContents = jsonEncode({
              'version': 2,
              'useStartupPreferenceAdapter': useStartupPreferenceAdapter,
              'selection': _restoreSelectionMarkerFields(restoreSelection),
              'snapshotSelection': _restoreSelectionMarkerFields(
                snapshotState.selection,
              ),
            });
            final temporaryMarker = File('${rollbackMarker.path}.tmp');
            await temporaryMarker.writeAsString(markerContents, flush: true);
            await temporaryMarker.rename(rollbackMarker.path);
          }
        }

        try {
          // 勾选即清空：先清除选中类别的现有文件（语义与内存版一致）。
          await _prepareSelectedFilesForRestore(
            restoreSelection,
            taskFlowAttachmentKeys: taskFlowAttachmentKeys,
            taskFilesToReplace: metadata.taskFilesToReplace,
            completeFileInventories: metadata.completeFileInventories,
            deferAnkiMigrationMarkerInvalidation: true,
            deferAnkiSyncIndexClear: true,
          );

          // 恢复数据库记录与 SharedPreferences（使用已解析校验的数据）
          debugPrint('[BackupService] _restoreFromZipFile: restoring database');
          await _restoreRecordsAndPrefs(
            metadata,
            restoreSelection,
            useStartupPreferenceAdapter: useStartupPreferenceAdapter,
          );
          await _restoreDirectoryFolders(metadata, restoreSelection);
          onProgress?.call(0.55);
          await _yieldToEventLoop();

          // Restore all extracted files after ZIP reads and writes have succeeded.
          debugPrint(
            '[BackupService] _restoreFromZipFile: publishing binary files '
            '(selection: ${restoreSelection.selectedLabels})',
          );
          var publishedEntryCount = 0;
          for (final entry in stagedEntries) {
            beforeRestoreBinaryPublishForTesting?.call(publishedEntryCount);
            final stagedFile = File(entry.path);
            if (WebFileStore.isTestMode ||
                _directoryRestoreRoots.contains(entry.subDir)) {
              await _publishRestoredEntry(
                entry.subDir,
                entry.fileName,
                await stagedFile.readAsBytes(),
              );
            } else {
              final destination = File(
                p.join(appDir!, entry.subDir, entry.fileName),
              );
              await destination.parent.create(recursive: true);
              await stagedFile.rename(destination.path);
            }
            publishedEntryCount++;
            if (publishedEntryCount % 20 == 0) await _yieldToEventLoop();
          }
          await _restorePortableTaskPaths(
            restoreSelection,
            taskFilesToRestore: metadata.taskFilesToReplace,
          );
          await _reconcileRestoredTaskOutputVersions(
            restoreSelection,
            restoredPaths: {
              for (final entry in stagedEntries)
                '${DirectoryMode.canonicalRoot(entry.subDir)}/${entry.fileName}',
            },
            taskFiles: metadata.taskFilesToReplace,
          );

          // 数据迁移：确保恢复后的数据格式是最新的
          // （迁移失败回退场景传 skipPostRestoreMigration=true，保持旧格式。）
          final restoredPartIds = _restoredPartIds(metadata, restoreSelection);
          final deferVersionCommit =
              !skipPostRestoreMigration && !_isBackupFlutterTest;
          final restoredPartVersions =
              await DataMigrationService.mergeRestoredPartVersions(
            backupVersions: metadata.dataPartVersions,
            restoredParts: restoredPartIds,
            deferCommit: deferVersionCommit,
          );
          if (!skipPostRestoreMigration && restoredPartIds.isNotEmpty) {
            await DataMigrationService.migrateDataFormatIfNeeded(
              onlyParts: restoredPartIds,
              restoredPartVersions:
                  deferVersionCommit ? restoredPartVersions : null,
              validateRestoredDataBeforeVersionCommit: deferVersionCommit,
            );
          }
          await _restoreBrowserCookiesAfterDataRestore(
            restoreSelection,
            metadata.browserCookiesData,
            replaceExisting: replaceBrowserCookiesExactly,
          );
          if (restoreSelection.ankiData &&
              restoreSelection.includeMediaFiles &&
              metadata.completeFileInventories.contains(DataParts.anki) &&
              !skipAnkiSyncIndexClear &&
              !kIsWeb &&
              !WebFileStore.isTestMode) {
            await AnkiMediaSync.clearSyncIndexes(
              documentsPath: await AppStorage.directory,
            );
          }
          if (restoreSelection.ankiData &&
              !skipAnkiMigrationMarkerInvalidation) {
            await _invalidateAnkiSyncMetadataMigrationMarker();
          }
          if (await _deleteTaskFlowTemporaryArtifacts(
            deferredTaskFlowExecutionIds,
          )) {
            throw _RestoreTemporaryArtifactCleanupException();
          }
          if (rollbackMarker != null && await rollbackMarker.exists()) {
            await rollbackMarker.delete();
          }
          onProgress?.call(1.0);
          return metadata.skippedLabels;
        } catch (restoreError, restoreStackTrace) {
          if (skipRollbackSnapshot) {
            Error.throwWithStackTrace(restoreError, restoreStackTrace);
          }
          if (restoreError is _RestoreTemporaryArtifactCleanupException) {
            if (rollbackMarker != null && await rollbackMarker.exists()) {
              await rollbackMarker.delete();
            }
            Error.throwWithStackTrace(restoreError, restoreStackTrace);
          }
          Object? rollbackError;
          StackTrace? rollbackStackTrace;
          try {
            await _restoreFromZipFile(
              rollbackArchivePath!,
              selection: restoreSelection,
              skipPostRestoreMigration: true,
              useStartupPreferenceAdapter: useStartupPreferenceAdapter,
              skipAnkiMigrationMarkerInvalidation: true,
              skipAnkiSyncIndexClear: true,
              skipRollbackSnapshot: true,
              replaceBrowserCookiesExactly: true,
            );
            if (rollbackMarker != null && await rollbackMarker.exists()) {
              await rollbackMarker.delete();
            }
          } catch (error, stackTrace) {
            rollbackError = error;
            rollbackStackTrace = stackTrace;
            retainRollbackSnapshot = true;
            debugPrint(
              '[BackupService] restore rollback failed; snapshot retained at '
              '${rollbackDirectory!.path}: $rollbackError\n'
              '$rollbackStackTrace',
            );
          }
          if (retainRollbackSnapshot) {
            throw StateError(
              'Restore failed: $restoreError; rollback also failed: '
              '$rollbackError.\n$rollbackStackTrace '
              'The recovery archive is retained at '
              '${p.join(rollbackDirectory!.path, 'pre-restore.zip')}.',
            );
          }
          Error.throwWithStackTrace(restoreError, restoreStackTrace);
        }
      } finally {
        try {
          if (await stagingDirectory.exists()) {
            await stagingDirectory.delete(recursive: true);
          }
        } catch (cleanupError) {
          debugPrint(
            '[BackupService] failed to remove restore staging directory '
            '${stagingDirectory.path}: $cleanupError',
          );
        }
        if (!retainRollbackSnapshot && rollbackDirectory != null) {
          try {
            if (await rollbackDirectory.exists()) {
              await rollbackDirectory.delete(recursive: true);
            }
          } catch (cleanupError) {
            debugPrint(
              '[BackupService] failed to remove restore rollback snapshot '
              '${rollbackDirectory.path}: $cleanupError',
            );
          }
        }
      }
    } finally {
      reader.close();
    }
  }

  /// 预解析并校验备份中的全部 JSON 元数据（在任何删除操作之前调用）。
  ///
  /// [readFile] 读取归档中的文件（不存在返回 `null`）。
  /// 无效备份抛 [BackupValidationException]。
  ///
  /// 兼容 v1 和 v2 备份格式：
  /// - v1: preferences.json（聊天+设置合并），attachments/ 分开
  /// - v2: chat_data.json（聊天记录）+ settings.json（设置），
  ///       attachments/ 作为聊天记录和附件的一部分
  static _RestoreMetadata _validateAndParseMetadata(
    Uint8List? Function(String name) readFile,
    BackupSelection selection, {
    required Set<String> archiveEntries,
    required Map<String, int> archiveEntrySizes,
    required bool skipMissingCategories,
    bool trustEmptyLegacyTaskPayloads = false,
  }) {
    // 验证 manifest（兼容 v1 和 v2）
    final manifestJson = readFile('manifest.json');
    if (manifestJson == null) {
      throw BackupValidationException('无效的备份文件：缺少 manifest.json');
    }
    final Map<String, dynamic> manifest;
    try {
      final decoded = jsonDecode(utf8.decode(manifestJson));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('结构不是对象');
      }
      manifest = decoded;
    } catch (e) {
      throw BackupValidationException('无效的备份文件：manifest.json 损坏 ($e)');
    }
    final int? version;
    try {
      version = manifest['version'] as int?;
    } catch (e) {
      throw BackupValidationException('无效的备份文件：version 字段损坏 ($e)');
    }
    if (version == null || (version != 1 && version != 2 && version != 3)) {
      throw BackupValidationException('不支持的备份版本: $version (仅支持 v1、v2 和 v3)');
    }
    final isV1Format = version == 1;
    final isDirectoryArchive = version == 3;
    final directoryFolders = <String, List<String>>{};
    if (isDirectoryArchive) {
      final raw = readFile('directory_manifest.json');
      if (raw == null) {
        throw const BackupValidationException(
          '无效的目录备份：缺少 directory_manifest.json',
        );
      }
      try {
        final decoded = jsonDecode(utf8.decode(raw));
        if (decoded is! Map<String, dynamic> ||
            decoded['version'] != 1 ||
            decoded['folders'] is! Map<String, dynamic>) {
          throw const FormatException('目录元数据结构错误');
        }
        for (final entry
            in (decoded['folders'] as Map<String, dynamic>).entries) {
          if (!const {
                'pictures',
                'videos',
                'texts',
                'tts_audio',
                'attachments',
                _unifiedUnknownFilesArchivePrefix,
              }.contains(entry.key) ||
              entry.value is! List) throw const FormatException('目录根或文件夹列表无效');
          final folders = <String>[];
          for (final folder in entry.value as List) {
            if (folder is! String ||
                !DirectoryStore.isValidPath(folder) ||
                !_isSafeRelativeArchivePath(folder)) {
              throw const FormatException('文件夹路径无效');
            }
            folders.add(folder);
          }
          directoryFolders[entry.key] = folders;
        }
      } catch (e) {
        throw BackupValidationException('无效的目录备份：目录元数据损坏 ($e)');
      }
    }

    // 数据库清单（stroom_manifest.json，兼容旧路径 database/manifest_data.json）
    Map<String, dynamic>? dbData;
    final needsMediaManifest = selection.pictures ||
        selection.audio ||
        selection.videos ||
        selection.texts;
    final dbJson = needsMediaManifest && !isDirectoryArchive
        ? readFile('stroom_manifest.json') ??
            readFile('database/manifest_data.json')
        : null;
    if (dbJson != null) {
      try {
        final decoded = jsonDecode(utf8.decode(dbJson));
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('结构不是对象');
        }
        // 校验嵌套结构（与 _restoreDatabaseFromJson 的取值逻辑一致），
        // 防止恢复中途因字段形状错误抛错
        void validateRecordList(
          Object? value,
          String field,
          Set<String> allowedColumns,
          Set<String> stringColumns,
          Set<String> integerColumns,
        ) {
          bool isSafeStorageComponent(Object? value) {
            if (value is! String ||
                value.isEmpty ||
                value == '.' ||
                value == '..' ||
                value.length > 255 ||
                value.contains('/') ||
                value.contains('\\') ||
                value.contains(':') ||
                RegExp(r'[<>"|?*\x00-\x1F]').hasMatch(value) ||
                value.endsWith('.') ||
                value.endsWith(' ')) {
              return false;
            }
            return true;
          }

          if (value == null) return;
          if (value is! List) throw FormatException('$field 不是数组');
          for (final item in value) {
            if (item is! Map<String, dynamic>) {
              throw FormatException('$field 包含非对象记录');
            }

            final columns = <String, Object?>{};
            final sanitizedItem = <String, dynamic>{};
            for (final entry in item.entries) {
              final column = entry.key == 'directoryPath'
                  ? 'directory_path'
                  : camelToSnake[entry.key] ?? entry.key;
              if (!(allowedColumns.contains(column))) {
                // Ignore fields from newer app versions. This app cannot
                // persist unknown columns, but they should not make an
                // otherwise usable cross-version backup unrestorable.
                continue;
              }
              if (columns.containsKey(column)) {
                throw FormatException('$field 中字段 ${entry.key} 重复');
              }
              columns[column] = entry.value;
              sanitizedItem[entry.key] = entry.value;
            }

            for (final requiredColumn in const {
              'id',
              'name',
              'hash',
              'created_at',
            }) {
              if (!(columns.containsKey(requiredColumn))) {
                throw FormatException('$field 缺少必需字段 $requiredColumn');
              }
            }

            for (final entry in columns.entries) {
              final value = entry.value;
              if (stringColumns.contains(entry.key)) {
                if (value is! String) {
                  throw FormatException('$field 字段 ${entry.key} 不是字符串');
                }
              } else if (integerColumns.contains(entry.key)) {
                if (entry.key == 'duration' ? value is! num : value is! int) {
                  throw FormatException('$field 字段 ${entry.key} 不是有效数字');
                }
              } else if (entry.key == 'created_at' ||
                  entry.key == 'modified_at') {
                if (value is String) {
                  try {
                    DateTime.parse(value);
                  } on FormatException {
                    throw FormatException('$field 字段 ${entry.key} 日期无效');
                  }
                } else if (value is! int) {
                  throw FormatException('$field 字段 ${entry.key} 不是有效日期');
                }
              }
            }

            for (final storageField in const ['hash', 'format']) {
              if (columns.containsKey(storageField) &&
                  !isSafeStorageComponent(columns[storageField])) {
                throw FormatException('$field 字段 $storageField 不是安全的存储路径组件');
              }
            }

            final directoryPath = columns['directory_path'];
            if (directoryPath != null &&
                (directoryPath is! String ||
                    !_isSafeRelativeArchivePath(directoryPath))) {
              throw FormatException('$field 字段 directoryPath 不是安全的相对路径');
            }

            final hash = columns['hash'] as String;
            final format = columns['format'] as String? ??
                switch (field) {
                  'image_records' => 'jpg',
                  'video_records' => 'mp4',
                  'audio_records' => 'wav',
                  _ => 'txt',
                };
            final storageName = switch (field) {
              'text_records' =>
                '$hash.${format == 'srt' || format == 'vtt' ? format : 'txt'}',
              'audio_records' => AudioRecord.storageFileNameFor(
                  hash: hash,
                  format: format,
                ),
              _ => '$hash.$format',
            };
            if (!isSafeStorageComponent(storageName) ||
                utf8.encode(storageName).length > 255) {
              throw FormatException('$field 生成的存储文件名无效或过长');
            }
            if (field == 'audio_records') {
              final archiveStorageName = '$hash.$format';
              if (!isSafeStorageComponent(archiveStorageName) ||
                  utf8.encode(archiveStorageName).length > 255) {
                throw FormatException('$field 备份文件名无效或过长');
              }
            }

            item
              ..clear()
              ..addAll(sanitizedItem);
          }
        }

        void validateFolderList(Object? value, String field) {
          if (value == null) return;
          if (value is! List) throw FormatException('$field 不是数组');
          for (final item in value) {
            if (item is! String) {
              throw FormatException('$field 包含非字符串项');
            }
          }
        }

        const commonColumns = {
          'id',
          'name',
          'hash',
          'format',
          'created_at',
          'modified_at',
          'size',
          'folder',
          'directory_path',
        };
        const commonStringColumns = {
          'id',
          'name',
          'hash',
          'format',
          'folder',
          'directory_path',
        };
        const commonIntegerColumns = {'size'};
        bool needsLegacyFolders(Object? value) =>
            value is! List || value.isEmpty;
        bool usesLegacyFolders = false;
        if (selection.pictures) {
          final folders = decoded[ManifestTables.imageFolders];
          validateRecordList(
            decoded['image_records'],
            'image_records',
            commonColumns,
            commonStringColumns,
            commonIntegerColumns,
          );
          validateFolderList(folders, ManifestTables.imageFolders);
          usesLegacyFolders = usesLegacyFolders || needsLegacyFolders(folders);
        }
        if (selection.audio) {
          final folders = decoded[ManifestTables.audioFolders];
          validateRecordList(
            decoded['audio_records'],
            'audio_records',
            {...commonColumns, 'source_text', 'duration'},
            {...commonStringColumns, 'source_text'},
            {...commonIntegerColumns, 'duration'},
          );
          validateFolderList(folders, ManifestTables.audioFolders);
          usesLegacyFolders = usesLegacyFolders || needsLegacyFolders(folders);
        }
        if (selection.videos) {
          final folders = decoded[ManifestTables.videoFolders];
          validateRecordList(
            decoded['video_records'],
            'video_records',
            {...commonColumns, 'duration'},
            commonStringColumns,
            {...commonIntegerColumns, 'duration'},
          );
          validateFolderList(folders, ManifestTables.videoFolders);
          usesLegacyFolders = usesLegacyFolders || needsLegacyFolders(folders);
        }
        if (selection.texts) {
          final folders = decoded[ManifestTables.textFolders];
          validateRecordList(
            decoded['text_records'],
            'text_records',
            {...commonColumns, 'text_length'},
            commonStringColumns,
            {...commonIntegerColumns, 'text_length'},
          );
          validateFolderList(folders, ManifestTables.textFolders);
          usesLegacyFolders = usesLegacyFolders || needsLegacyFolders(folders);
        }
        // Older v1 manifests used one shared folder list as a fallback for
        // every selected media type that has no per-type folders.
        if (usesLegacyFolders) {
          validateFolderList(decoded['folders'], 'folders');
        }
        dbData = decoded;
      } catch (e) {
        throw BackupValidationException('无效的备份文件：数据库记录损坏 ($e)');
      }
    }
    // The directory archive has no media record index. Empty arrays here are
    // an in-memory validation shape only; actual entries are validated against
    // the path inventory and restored from the tree.
    if (isDirectoryArchive) {
      dbData = {
        'image_records': <Map<String, dynamic>>[],
        'audio_records': <Map<String, dynamic>>[],
        'video_records': <Map<String, dynamic>>[],
        'text_records': <Map<String, dynamic>>[],
      };
    }

    // 偏好设置：只校验选中类别的文件（未选中的类别不参与恢复，
    // 其文件损坏不应阻止其他类别的恢复）
    Map<String, dynamic>? v1Prefs;
    Map<String, dynamic>? chatPrefs;
    Map<String, dynamic>? settingsPrefs;
    Map<String, dynamic>? validatePrefsFile(String name) {
      final raw = readFile(name);
      if (raw == null) return null;
      try {
        final decoded = jsonDecode(utf8.decode(raw));
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('结构不是对象');
        }
        return decoded;
      } catch (e) {
        throw BackupValidationException('无效的备份文件：$name 损坏 ($e)');
      }
    }

    if (isV1Format) {
      if (selection.chatRecordsAndAttachments || selection.settings) {
        v1Prefs = validatePrefsFile('preferences.json');
      }
    } else {
      if (selection.chatRecordsAndAttachments) {
        chatPrefs = validatePrefsFile('chat_data.json');
      }
      if (selection.settings) {
        settingsPrefs = validatePrefsFile('settings.json');
      }
    }

    final declaredSelection = _selectionFromDeclaredParts(
      manifest['dataParts'],
    );
    final availableSelection = declaredSelection != null
        ? _getAvailableDeclaredSelection(
            declared: declaredSelection,
            manifest: manifest,
            archiveEntries: archiveEntries,
            archiveEntrySizes: archiveEntrySizes,
            dbData: dbData,
            chatPrefs: isV1Format ? v1Prefs : chatPrefs,
            requireMediaFiles: selection.includeMediaFiles,
            requireAttachmentFiles: selection.chatRecordsAndAttachments &&
                selection.includeMediaFiles,
            readFile: readFile,
            requireTaskAttachments:
                selection.tasks && selection.includeMediaFiles,
          )
        : _getAvailableSelection(
            manifest: manifest,
            archiveEntries: archiveEntries,
            archiveEntrySizes: archiveEntrySizes,
            dbData: dbData,
            v1Prefs: v1Prefs,
            chatPrefs: chatPrefs,
            settingsPrefs: settingsPrefs,
            isV1: isV1Format,
            hasTaskData: skipMissingCategories &&
                selection.tasks &&
                (trustEmptyLegacyTaskPayloads
                    ? _hasTaskPayloadFile(archiveEntries)
                    : _hasNonEmptyTaskPayload(readFile)),
            requireMediaFiles: selection.includeMediaFiles,
            requireAttachmentFiles: selection.chatRecordsAndAttachments &&
                selection.includeMediaFiles,
            readFile: readFile,
            requireTaskAttachments:
                selection.tasks && selection.includeMediaFiles,
          );
    if (!skipMissingCategories && declaredSelection != null) {
      final missingDeclaredCategories = selection.selectedLabels
          .where((label) => !declaredSelection.selectedLabels.contains(label))
          .toList();
      if (missingDeclaredCategories.isNotEmpty) {
        throw BackupValidationException(
          '备份中未包含所选类别：'
          '${missingDeclaredCategories.join('、')}。未更改本机数据。',
        );
      }
      final unavailableDeclaredCategories =
          _intersectSelections(selection, declaredSelection)
              .selectedLabels
              .where(
                (label) => !availableSelection.selectedLabels.contains(label),
              )
              .toList();
      if (unavailableDeclaredCategories.isNotEmpty) {
        throw BackupValidationException(
          '备份中所选类别的数据不完整：'
          '${unavailableDeclaredCategories.join('、')}。未更改本机数据。',
        );
      }
    }
    final skippedLabels = skipMissingCategories
        ? selection.selectedLabels
            .where(
              (label) => !availableSelection.selectedLabels.contains(label),
            )
            .toList()
        : <String>[];
    final candidateRestoreSelection = skipMissingCategories
        ? _intersectSelections(selection, availableSelection)
        : selection;
    final restoreSelection = candidateRestoreSelection;
    final hasLegacyBrowserProfile = archiveEntries.any(
      (entry) =>
          entry.startsWith('browser_data/') &&
          entry != _legacyBrowserCookieArchivePath &&
          !entry.endsWith('/'),
    );
    if (selection.browserCookies && hasLegacyBrowserProfile) {
      skippedLabels.add('内置浏览器网站存储');
    }
    final completeFileInventories = <String>{};
    if (manifest['fileInventoryVersion'] == 1) {
      for (final category in restoreSelection.selectedPartIds) {
        if (category == DataParts.settings ||
            category == DataParts.browserCookies) {
          continue;
        }
        final taskPayloadComplete = category != DataParts.tasks ||
            const [
              'synthesis/tasks.json',
              'catcatch/tasks.json',
              'background/tasks.json',
              'task_flows/flows.json',
              'task_flows/executions.json',
            ].every(
              (path) =>
                  archiveEntries.contains(path) ||
                  archiveEntries.contains('files/$path'),
            );
        if (_hasCompleteFileInventory(
              manifest: manifest,
              category: category,
              archiveEntries: archiveEntries,
              archiveEntrySizes: archiveEntrySizes,
              requireMediaFiles: restoreSelection.includeMediaFiles,
            ) &&
            taskPayloadComplete) {
          completeFileInventories.add(category);
        }
      }
    }
    if (DirectoryMode.unified &&
        restoreSelection.includeMediaFiles &&
        _unifiedSelectionIncludesAllLibraries(restoreSelection)) {
      final unknownFilesPresent = archiveEntries.any(
        (path) => path.startsWith('$_unifiedUnknownFilesArchivePrefix/'),
      );
      final rawFileInventories = manifest['fileInventories'];
      final hasDeclaredUnknownInventory =
          manifest['fileInventoryVersion'] == 1 &&
              rawFileInventories is Map &&
              rawFileInventories.containsKey(_unifiedUnknownFilesArchivePrefix);
      if (unknownFilesPresent && !hasDeclaredUnknownInventory) {
        throw const BackupValidationException('无效的备份文件：未知目录文件清单不完整。');
      }
      if (unknownFilesPresent || hasDeclaredUnknownInventory) {
        if (!_hasCompleteFileInventory(
          manifest: manifest,
          category: _unifiedUnknownFilesArchivePrefix,
          archiveEntries: archiveEntries,
          archiveEntrySizes: archiveEntrySizes,
          requireMediaFiles: true,
        )) {
          throw const BackupValidationException('无效的备份文件：未知目录文件清单不完整。');
        }
        completeFileInventories.add(_unifiedUnknownFilesArchivePrefix);
      }
    }

    // Clear every known task payload only when a current archive proves its
    // task file inventory is complete. Older backups replace only files they
    // contain, preserving task state and task types added in newer versions.
    final taskFilesToReplace = restoreSelection.tasks
        ? completeFileInventories.contains(DataParts.tasks)
            ? <String>{
                ..._taskPayloadFiles
                    .map(_canonicalTaskPayloadName)
                    .whereType<String>(),
                ..._taskStateArchiveFiles,
              }
            : _taskFilesPresentInArchive(archiveEntries)
        : <String>{};

    if (restoreSelection.tasks) {
      _validateTaskPayloads(readFile, archiveEntries);
    }

    Uint8List? browserCookiesData;
    if (restoreSelection.browserCookies) {
      browserCookiesData = readFile(_browserCookieArchivePath) ??
          readFile(_legacyBrowserCookieArchivePath);
      if (browserCookiesData != null) {
        try {
          BrowserCookieService.validateCookieSnapshotForRestore(
            jsonDecode(utf8.decode(browserCookiesData)),
          );
        } catch (e) {
          throw BackupValidationException('无效的备份文件：内置浏览器 Cookies 数据损坏 ($e)');
        }
      }
    }

    Map<String, dynamic>? versionPrefs = v1Prefs ?? settingsPrefs;
    if (versionPrefs == null) {
      // Older archives stored the source format version in preferences. Read
      // that metadata even when restoring another category, but ignore a
      // malformed unselected preferences file so it cannot block the restore.
      final rawPrefs = readFile(
        isV1Format ? 'preferences.json' : 'settings.json',
      );
      if (rawPrefs != null) {
        try {
          final decoded = jsonDecode(utf8.decode(rawPrefs));
          if (decoded is Map<String, dynamic>) versionPrefs = decoded;
        } catch (_) {}
      }
    }
    final dataPartVersions =
        _parseBackupPartVersions(manifest['dataPartVersions']) ??
            _parseBackupPartVersions(versionPrefs?['data_format_versions']) ??
            DataMigrationService.partVersionsFromLegacyGlobal(
              versionPrefs?['data_format_version'],
            );

    for (final part in restoreSelection.selectedPartIds) {
      final backupVersion = dataPartVersions?[part];
      final currentVersion = DataMigrationService.currentPartVersions[part];
      if (backupVersion != null &&
          currentVersion != null &&
          backupVersion > currentVersion) {
        throw const BackupValidationException(
          '备份包含由较新版本 Stroom 创建的数据格式，请先更新应用后再导入',
        );
      }
    }

    return _RestoreMetadata(
      isV1: isV1Format,
      isDirectoryArchive: isDirectoryArchive,
      directoryFolders: directoryFolders,
      restoreChatPreferences: declaredSelection?.chatRecordsAndAttachments ??
          (isV1Format
              ? v1Prefs?.keys.any(_isChatPrefKey) ?? false
              : chatPrefs != null),
      dbData: dbData,
      v1Prefs: v1Prefs,
      chatPrefs: chatPrefs,
      settingsPrefs: settingsPrefs,
      restoreSelection: restoreSelection,
      taskFilesToReplace: taskFilesToReplace,
      completeFileInventories: completeFileInventories,
      skippedLabels: skippedLabels,
      dataPartVersions: dataPartVersions,
      browserCookiesData: browserCookiesData,
    );
  }

  /// 新格式清单明确记录导出时选中的类别；旧备份没有该字段，需按归档
  /// 内容推断。显式字段可区分“选中的空类别”和“未导出的类别”。
  /// Web 和测试文件存储不导出原生 Anki 数据库与浏览器
  /// Cookies，因此清单也必须排除这些类别，避免导入时清理目标端数据。
  static Future<String?> _findAnkiDatabasePath(
    BackupSelection selection,
  ) async {
    if (!selection.ankiData || kIsWeb || WebFileStore.isTestMode) return null;
    try {
      final path = p.join(await AppStorage.directory, 'collection.anki2');
      return await File(path).exists() ? path : null;
    } catch (_) {
      return null;
    }
  }

  static Set<String> _exportedPartIds(
    BackupSelection selection, {
    required bool hasBrowserCookieSnapshot,
    required bool hasAnkiDatabase,
  }) {
    final parts = selection.selectedPartIds;
    if (kIsWeb || WebFileStore.isTestMode) {
      if (!kIsWeb) parts.remove(DataParts.tasks);
      parts
        ..remove(DataParts.anki)
        ..remove(DataParts.browserCookies);
    } else if (!(hasBrowserCookieSnapshot)) {
      parts.remove(DataParts.browserCookies);
    }
    if (!(hasAnkiDatabase)) parts.remove(DataParts.anki);
    return parts;
  }

  static BackupSelection? _selectionFromDeclaredParts(Object? value) {
    if (value == null) return null;
    if (value is! List || value.any((part) => part is! String)) {
      throw BackupValidationException('无效的备份文件：dataParts 字段损坏');
    }
    final parts = value.whereType<String>().toSet();
    return BackupSelection(
      chatRecordsAndAttachments: parts.contains(DataParts.chat),
      settings: parts.contains(DataParts.settings),
      pictures: parts.contains(DataParts.pictures),
      audio: parts.contains(DataParts.audio),
      videos: parts.contains(DataParts.videos),
      texts: parts.contains(DataParts.texts),
      tasks: parts.contains(DataParts.tasks),
      ankiData: parts.contains(DataParts.anki),
      browserCookies: parts.contains(DataParts.browserCookies),
    );
  }

  static BackupSelection _intersectSelections(
    BackupSelection requested,
    BackupSelection available,
  ) =>
      BackupSelection(
        chatRecordsAndAttachments: requested.chatRecordsAndAttachments &&
            available.chatRecordsAndAttachments,
        settings: requested.settings && available.settings,
        pictures: requested.pictures && available.pictures,
        audio: requested.audio && available.audio,
        videos: requested.videos && available.videos,
        texts: requested.texts && available.texts,
        tasks: requested.tasks && available.tasks,
        ankiData: requested.ankiData && available.ankiData,
        browserCookies: requested.browserCookies && available.browserCookies,
        includeMediaFiles: requested.includeMediaFiles,
      );

  static bool _isSafeRelativeArchivePath(String path) =>
      isSafeBackupArchivePath(path);

  static bool _isCatCatchMediaPath(String relativePath) =>
      relativePath.startsWith('completed/') ||
      _catCatchRuntimeSubdirectories.any(
        (directory) => relativePath.startsWith('$directory/'),
      );

  static void _validateArchiveEntryChecksums(
    Archive archive,
    Map<String, Uint8List> fileMap,
    BackupSelection selection,
  ) {
    for (final file in archive) {
      if (!file.isFile ||
          !_shouldValidateArchiveEntryChecksum(file.name, selection)) {
        continue;
      }
      final expected = file.crc32;
      final content = fileMap[file.name];
      if (expected == null || content == null) {
        throw BackupValidationException('无效的备份文件：条目 ${file.name} 缺少校验信息');
      }
      final checksum = _ZipCrc32()..add(content);
      if (checksum.value != expected) {
        throw BackupValidationException('无效的备份文件：条目 ${file.name} CRC32 校验失败');
      }
    }
  }

  static void _validateZipEntryChecksumsBeforeRestore(
    _ZipStreamReader reader,
    BackupSelection selection,
  ) {
    for (final entry in reader.entries) {
      if (!(_shouldValidateArchiveEntryChecksum(entry.name, selection))) {
        continue;
      }
      try {
        reader.extractEntry(entry, (_) {});
      } on _RestoreEntryCorruptException catch (e) {
        throw BackupValidationException('无效的备份文件：$e');
      }
    }
  }

  static bool _shouldValidateArchiveEntryChecksum(
    String rawKey,
    BackupSelection selection,
  ) {
    if (rawKey == 'manifest.json' || rawKey == 'directory_manifest.json') {
      return true;
    }
    if (rawKey == 'stroom_manifest.json' ||
        rawKey == 'database/manifest_data.json') {
      return selection.pictures ||
          selection.audio ||
          selection.videos ||
          selection.texts;
    }
    if (rawKey == 'preferences.json') {
      return selection.chatRecordsAndAttachments || selection.settings;
    }
    if (rawKey == 'chat_data.json') {
      return selection.chatRecordsAndAttachments;
    }
    if (rawKey == 'settings.json') return selection.settings;
    if (rawKey == _browserCookieArchivePath ||
        rawKey == _legacyBrowserCookieArchivePath) {
      return selection.browserCookies;
    }
    if (!(_isSafeRelativeArchivePath(rawKey))) return false;

    if (DirectoryMode.unified &&
        selection.includeMediaFiles &&
        _unifiedSelectionIncludesAllLibraries(selection) &&
        rawKey.startsWith('$_unifiedUnknownFilesArchivePrefix/')) {
      return true;
    }

    var key = rawKey;
    if (key.startsWith('files/')) {
      key = key.substring('files/'.length);
    }
    if (key.startsWith('temp_edited/')) {
      key = 'attachments/${p.posix.basename(key)}';
    }
    if (key.startsWith('tasks/')) {
      key = key.substring('tasks/'.length);
      if (key == 'synthesis_tasks.json') key = 'synthesis/tasks.json';
      if (key == 'catcatch_tasks.json') key = 'catcatch/tasks.json';
    }
    if (key == 'collection.anki2') return selection.ankiData;

    for (final dir in _restoreKnownDirs) {
      if (!(key.startsWith('$dir/'))) continue;
      final relativePath = key.substring(dir.length + 1);
      if (dir == 'catcatch' && relativePath != 'tasks.json') {
        return selection.tasks &&
            selection.includeMediaFiles &&
            _isCatCatchMediaPath(relativePath) &&
            _isSafeRelativeArchivePath(relativePath);
      }
      if (dir == _audioDraftsDirectory) {
        return selection.audio &&
            selection.includeMediaFiles &&
            _isAudioRecordingDraft(relativePath) &&
            _isSafeRelativeArchivePath(relativePath);
      }
      return _shouldRestoreDir(dir, selection) &&
          _isSafeRelativeArchivePath(relativePath);
    }
    return false;
  }

  static bool _hasAllMediaFiles({
    required Map<String, dynamic>? dbData,
    required Set<String> archiveEntries,
    required String recordsKey,
    required String directory,
    required String defaultExtension,
  }) {
    final records = dbData?[recordsKey];
    if (records is! List) return false;
    for (final record in records) {
      if (record is! Map || record['hash'] is! String) return false;
      final rawExtension = record['format'];
      if (rawExtension != null && rawExtension is! String) return false;
      final directoryPath = record['directoryPath'] ?? record['directory_path'];
      final extension = (rawExtension as String?) ?? defaultExtension;
      final relativePath = directoryPath is String
          ? directoryPath
          : '${record['hash']}.$extension';
      if (!_isSafeRelativeArchivePath(relativePath) ||
          !archiveEntries.contains('$directory/$relativePath')) {
        return false;
      }
    }
    return true;
  }

  static BackupSelection _getAvailableDeclaredSelection({
    required BackupSelection declared,
    required Map<String, dynamic> manifest,
    required Set<String> archiveEntries,
    required Map<String, int> archiveEntrySizes,
    required Map<String, dynamic>? dbData,
    required Map<String, dynamic>? chatPrefs,
    required bool requireMediaFiles,
    required bool requireAttachmentFiles,
    required Uint8List? Function(String name) readFile,
    required bool requireTaskAttachments,
  }) {
    final entries = archiveEntries
        .where((entry) => !entry.endsWith('/') && !entry.endsWith(r'\'))
        .map(
          (entry) => entry.startsWith('files/')
              ? entry.substring('files/'.length)
              : entry,
        )
        .toSet();

    final hasManifest = dbData != null;
    return BackupSelection(
      chatRecordsAndAttachments: declared.chatRecordsAndAttachments &&
          entries.contains('chat_data.json') &&
          _hasAllReferencedAttachmentFiles(
            chatPrefs: chatPrefs,
            archiveEntries: entries,
            requireFiles: requireAttachmentFiles,
          ) &&
          (!requireAttachmentFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.chat,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireAttachmentFiles,
              )),
      settings: declared.settings && entries.contains('settings.json'),
      pictures: declared.pictures &&
          hasManifest &&
          (!requireMediaFiles ||
              _hasAllMediaFiles(
                    dbData: dbData,
                    archiveEntries: entries,
                    recordsKey: 'image_records',
                    directory: 'pictures',
                    defaultExtension: 'jpg',
                  ) &&
                  _hasCompleteFileInventory(
                    manifest: manifest,
                    category: DataParts.pictures,
                    archiveEntries: archiveEntries,
                    archiveEntrySizes: archiveEntrySizes,
                    requireMediaFiles: requireMediaFiles,
                  )),
      audio: declared.audio &&
          hasManifest &&
          (!requireMediaFiles ||
              _hasAllMediaFiles(
                    dbData: dbData,
                    archiveEntries: entries,
                    recordsKey: 'audio_records',
                    directory: 'tts_audio',
                    defaultExtension: 'wav',
                  ) &&
                  _hasCompleteFileInventory(
                    manifest: manifest,
                    category: DataParts.audio,
                    archiveEntries: archiveEntries,
                    archiveEntrySizes: archiveEntrySizes,
                    requireMediaFiles: requireMediaFiles,
                  )),
      videos: declared.videos &&
          hasManifest &&
          (!requireMediaFiles ||
              _hasAllMediaFiles(
                    dbData: dbData,
                    archiveEntries: entries,
                    recordsKey: 'video_records',
                    directory: 'videos',
                    defaultExtension: 'mp4',
                  ) &&
                  _hasCompleteFileInventory(
                    manifest: manifest,
                    category: DataParts.videos,
                    archiveEntries: archiveEntries,
                    archiveEntrySizes: archiveEntrySizes,
                    requireMediaFiles: requireMediaFiles,
                  )),
      texts: declared.texts &&
          hasManifest &&
          (!requireMediaFiles ||
              _hasAllMediaFiles(
                    dbData: dbData,
                    archiveEntries: entries,
                    recordsKey: 'text_records',
                    directory: 'texts',
                    defaultExtension: 'txt',
                  ) &&
                  _hasCompleteFileInventory(
                    manifest: manifest,
                    category: DataParts.texts,
                    archiveEntries: archiveEntries,
                    archiveEntrySizes: archiveEntrySizes,
                    requireMediaFiles: requireMediaFiles,
                  )),
      tasks: declared.tasks &&
          const [
            'synthesis/tasks.json',
            'catcatch/tasks.json',
            'background/tasks.json',
            'task_flows/flows.json',
            'task_flows/executions.json',
          ].every(entries.contains) &&
          _hasCompleteFileInventory(
            manifest: manifest,
            category: DataParts.tasks,
            archiveEntries: archiveEntries,
            archiveEntrySizes: archiveEntrySizes,
            requireMediaFiles: requireTaskAttachments,
          ) &&
          (!requireTaskAttachments ||
              _hasAllPortableTaskFileReferences(
                readFile: readFile,
                archiveEntries: entries,
              )),
      ankiData: !kIsWeb &&
          declared.ankiData &&
          (entries.contains('anki/collection.anki2') ||
              entries.contains('collection.anki2')) &&
          (!requireMediaFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.anki,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireMediaFiles,
              )),
      browserCookies: declared.browserCookies &&
          !kIsWeb &&
          _hasBrowserCookieArchiveEntry(entries),
    );
  }

  static bool _hasAllReferencedAttachmentFiles({
    required Map<String, dynamic>? chatPrefs,
    required Set<String> archiveEntries,
    required bool requireFiles,
  }) {
    if (!(requireFiles)) return true;
    final rawConversations = chatPrefs?['conversations'];
    if (rawConversations == null) return true;
    if (rawConversations is! String) return false;

    final Object? decoded;
    try {
      decoded = jsonDecode(rawConversations);
    } catch (_) {
      return false;
    }
    if (decoded is! List) return false;

    bool allPresent = true;
    void checkAttachments(Object? rawAttachments) {
      if (rawAttachments == null) return;
      if (rawAttachments is! List) {
        allPresent = false;
        return;
      }
      for (final attachment in rawAttachments) {
        if (attachment is! Map) {
          allPresent = false;
          continue;
        }
        for (final key in const ['storagePath', 'thumbnailPath']) {
          final path = attachment[key];
          if (path == null || path == '') continue;
          if (path is! String) {
            allPresent = false;
            continue;
          }
          final normalizedPath = path.replaceAll(r'\', '/');
          if (!(_isSafeRelativeArchivePath(normalizedPath))) {
            allPresent = false;
            continue;
          }
          if (key == 'storagePath' &&
              attachment['missingOriginal'] == true &&
              AttachmentRecovery.key(normalizedPath) != null) {
            continue;
          }
          final archivePaths = normalizedPath.startsWith('temp_edited/')
              ? {normalizedPath, 'attachments/${p.basename(normalizedPath)}'}
              : {normalizedPath};
          if (!(archivePaths.any(archiveEntries.contains))) allPresent = false;
        }
      }
    }

    for (final conversation in decoded) {
      if (conversation is! Map) {
        allPresent = false;
        continue;
      }
      final messages = conversation['messages'];
      if (messages is! List) {
        allPresent = false;
      } else {
        for (final message in messages) {
          if (message is! Map) {
            allPresent = false;
            continue;
          }
          checkAttachments(message['attachments']);
        }
      }
      checkAttachments(conversation['draftAttachments']);
    }
    return allPresent;
  }

  static bool _hasAllPortableTaskFileReferences({
    required Uint8List? Function(String name) readFile,
    required Set<String> archiveEntries,
  }) {
    final entries = archiveEntries
        .map(
          (entry) => entry.startsWith('files/')
              ? entry.substring('files/'.length)
              : entry,
        )
        .toSet();
    var allPresent = true;

    bool hasPortableTemporaryFlowResult(
      Object? value, {
      required String executionId,
      required String expectedBlockId,
    }) {
      if (value is! Map) return false;
      final reference = value['fileReference'];
      final artifact = value['temporaryArtifact'];
      final artifactExecutionId =
          artifact is Map ? artifact['executionId'] : null;
      final artifactBlockId = artifact is Map ? artifact['blockId'] : null;
      if (reference is! String ||
          artifact is! Map ||
          executionId.isEmpty ||
          artifactExecutionId is! String ||
          artifactExecutionId.isEmpty ||
          artifactExecutionId != executionId ||
          artifactBlockId is! String ||
          artifactBlockId.isEmpty ||
          artifactBlockId != expectedBlockId ||
          artifact['reference'] != reference ||
          !reference.startsWith(_portableAppDataPathPrefix)) {
        return false;
      }
      final relative = reference.substring(_portableAppDataPathPrefix.length);
      if (!(_isSafeRelativeArchivePath(relative))) return false;
      final pathSegments = relative.split('/');
      return pathSegments.length == 4 &&
          pathSegments[0] == 'task_flow_temporary' &&
          pathSegments[1] ==
              sha256.convert(utf8.encode(artifactExecutionId)).toString() &&
          pathSegments[2] ==
              sha256.convert(utf8.encode(artifactBlockId)).toString() &&
          pathSegments[3].isNotEmpty;
    }

    bool hasPersistableFlowPayload(Object? value) {
      if (value is! Map) return false;
      try {
        FlowPayload.fromMap(Map<String, dynamic>.from(value));
        return true;
      } catch (_) {
        return false;
      }
    }

    void inspect(Object? value, {bool skipResult = false}) {
      if (value is String && value.startsWith(_portableAppDataPathPrefix)) {
        final relative = value.substring(_portableAppDataPathPrefix.length);
        final isTaskAttachment = relative.startsWith('attachments/');
        final isCatCatchFile = relative.startsWith('catcatch/') &&
            _isCatCatchMediaPath(relative.substring('catcatch/'.length));
        final isTemporaryFlowArtifact = relative.startsWith(
          'task_flow_temporary/',
        );
        if (!isTaskAttachment && !isCatCatchFile && !isTemporaryFlowArtifact) {
          return;
        }
        final packagedPath = isTaskAttachment
            ? 'task_flow_attachments/'
                '${relative.substring('attachments/'.length)}'
            : relative;
        if (!_isSafeRelativeArchivePath(relative) ||
            !entries.contains(packagedPath)) {
          allPresent = false;
        }
      } else if (value is Map) {
        final skipOwnResult = skipResult;
        final rawSteps = value['subTasks'];
        if (rawSteps is Iterable) {
          final steps = rawSteps.toList();
          for (var index = 0; index < steps.length; index++) {
            final step = steps[index];
            final successor =
                index + 1 < steps.length ? steps[index + 1] : null;
            final executionId = value['id'];
            final cleanupStatus =
                step is Map ? step['artifactCleanupStatus'] : null;
            final result = step is Map ? step['result'] : null;
            final snapshot = value['snapshot'];
            final snapshotFlow = snapshot is Map ? snapshot['flow'] : null;
            final snapshotBlocks =
                snapshotFlow is Map ? snapshotFlow['blocks'] : null;
            final snapshotBlock =
                snapshotBlocks is List && index < snapshotBlocks.length
                    ? snapshotBlocks[index]
                    : null;
            final expectedBlockId =
                snapshotBlock is Map && snapshotBlock['id'] is String
                    ? snapshotBlock['id'] as String
                    : '';
            final hasTemporaryArtifact =
                result is Map && result.containsKey('temporaryArtifact');
            final hasValidTemporaryArtifact = hasPortableTemporaryFlowResult(
              result,
              executionId: executionId is String ? executionId : '',
              expectedBlockId: expectedBlockId,
            );
            final hasSuccessfulSuccessor = successor is Map &&
                successor['outcome'] == 'succeeded' &&
                hasPersistableFlowPayload(successor['result']);
            // Validate ownership even when the archive contains the referenced
            // path. A portable file alone cannot prove that this execution
            // owns it or that cleanup/resume may safely skip it.
            if ((hasTemporaryArtifact ||
                    cleanupStatus == 'pending' ||
                    cleanupStatus == 'cleaned') &&
                !hasValidTemporaryArtifact) {
              allPresent = false;
            }
            final hasCleanupCheckpoint =
                hasValidTemporaryArtifact && hasSuccessfulSuccessor;
            if ((cleanupStatus == 'pending' || cleanupStatus == 'cleaned') &&
                !hasCleanupCheckpoint) {
              allPresent = false;
            }
            final cleanupCanSkip =
                (cleanupStatus == 'pending' || cleanupStatus == 'cleaned') &&
                    hasCleanupCheckpoint;
            // Deletion is idempotent and resume reconciles a pending cleanup
            // after its successor result was durably saved. A crash after the
            // file delete but before persisting `cleaned` can leave this ref
            // pointing at a file that is already gone.
            inspect(step, skipResult: cleanupCanSkip);
          }
        }
        for (final entry in value.entries) {
          // A cleaned flow result keeps its historical reference so execution
          // resume can skip that step. Its owned file is intentionally gone
          // and therefore is not a required backup entry.
          if ((skipOwnResult && entry.key == 'result') ||
              (rawSteps is Iterable && entry.key == 'subTasks')) {
            continue;
          }
          inspect(entry.value);
        }
      } else if (value is Iterable) {
        for (final child in value) {
          inspect(child);
        }
      }
    }

    for (final name in const [
      'catcatch/tasks.json',
      'files/catcatch/tasks.json',
      'tasks/catcatch_tasks.json',
      'files/tasks/catcatch_tasks.json',
      'task_flows/flows.json',
      'files/task_flows/flows.json',
      'task_flows/executions.json',
      'files/task_flows/executions.json',
    ]) {
      if (!(archiveEntries.contains(name))) continue;
      final raw = readFile(name);
      if (raw == null) {
        allPresent = false;
        continue;
      }
      try {
        inspect(jsonDecode(utf8.decode(raw)));
      } catch (_) {
        allPresent = false;
      }
    }
    return allPresent;
  }

  static Set<String> _restoredPartIds(
    _RestoreMetadata metadata,
    BackupSelection selection,
  ) {
    final parts = {...selection.selectedPartIds};
    if (selection.chatRecordsAndAttachments &&
        !metadata.restoreChatPreferences) {
      parts.remove(DataParts.chat);
    }
    return parts;
  }

  static BackupSelection _getAvailableSelection({
    required Map<String, dynamic> manifest,
    required Set<String> archiveEntries,
    required Map<String, int> archiveEntrySizes,
    required Map<String, dynamic>? dbData,
    required Map<String, dynamic>? v1Prefs,
    required Map<String, dynamic>? chatPrefs,
    required Map<String, dynamic>? settingsPrefs,
    required bool isV1,
    required bool hasTaskData,
    required bool requireMediaFiles,
    required bool requireAttachmentFiles,
    required Uint8List? Function(String name) readFile,
    required bool requireTaskAttachments,
  }) {
    final normalizedEntries = archiveEntries
        .where((entry) => !entry.endsWith('/') && !entry.endsWith(r'\'))
        .map(
          (entry) => entry.startsWith('files/')
              ? entry.substring('files/'.length)
              : entry,
        )
        .toSet();
    bool hasNonEmptyList(Map<String, dynamic>? data, String key) =>
        data?[key] is List && (data![key] as List).isNotEmpty;

    bool hasDirectory(String directory) =>
        normalizedEntries.any((entry) => entry.startsWith('$directory/'));

    bool hasFileInventoryEntries(String category) {
      final rawInventories = manifest['fileInventories'];
      if (rawInventories is! Map || rawInventories[category] is! List) {
        return false;
      }
      return (rawInventories[category] as List).isNotEmpty;
    }

    bool hasV1Preference(bool Function(String key) predicate) =>
        v1Prefs?.keys.any(
          (key) =>
              !_isDeviceLocalPreferenceKey(key) &&
              !DataMigrationService.isFormatMetadataKey(key) &&
              predicate(key),
        ) ??
        false;

    bool hasSettingsPreference(Map<String, dynamic>? prefs) =>
        prefs?.keys.any(
          (key) =>
              key != _browserCookieRetentionKey &&
              !key.startsWith('flutter.') &&
              !_isDeviceLocalPreferenceKey(key) &&
              !DataMigrationService.isFormatMetadataKey(key),
        ) ??
        false;

    bool hasMediaData(
      String recordsKey,
      String foldersKey,
      String directory,
      String defaultExtension,
    ) {
      final records = dbData?[recordsKey];
      if (records != null) {
        if (records is! List) return false;
        if (records.isNotEmpty) {
          if (!(requireMediaFiles)) return true;
          return _hasAllMediaFiles(
            dbData: dbData,
            archiveEntries: normalizedEntries,
            recordsKey: recordsKey,
            directory: directory,
            defaultExtension: defaultExtension,
          );
        }
      }
      if (requireMediaFiles && hasDirectory(directory)) return false;
      return hasNonEmptyList(dbData, foldersKey);
    }

    final hasChatData = normalizedEntries.contains('chat_data.json') ||
        (isV1 && hasV1Preference(_isChatPrefKey));
    final chatAttachmentsPresent = _hasAllReferencedAttachmentFiles(
          chatPrefs: isV1 ? v1Prefs : chatPrefs,
          archiveEntries: normalizedEntries,
          requireFiles: requireAttachmentFiles,
        ) &&
        (!requireAttachmentFiles ||
            _hasCompleteFileInventory(
              manifest: manifest,
              category: DataParts.chat,
              archiveEntries: archiveEntries,
              archiveEntrySizes: archiveEntrySizes,
              requireMediaFiles: requireAttachmentFiles,
            ));

    return BackupSelection(
      chatRecordsAndAttachments: hasChatData && chatAttachmentsPresent,
      settings: hasSettingsPreference(settingsPrefs) ||
          (isV1 &&
              hasV1Preference(
                (key) =>
                    !_isChatPrefKey(key) &&
                    key != _browserCookieRetentionKey &&
                    !DataMigrationService.isFormatMetadataKey(key),
              )),
      pictures: hasMediaData(
            'image_records',
            ManifestTables.imageFolders,
            'pictures',
            'jpg',
          ) &&
          (!requireMediaFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.pictures,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireMediaFiles,
              )),
      audio: (hasMediaData(
                'audio_records',
                ManifestTables.audioFolders,
                'tts_audio',
                'wav',
              ) ||
              hasFileInventoryEntries(DataParts.audio)) &&
          (!requireMediaFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.audio,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireMediaFiles,
              )),
      videos: hasMediaData(
            'video_records',
            ManifestTables.videoFolders,
            'videos',
            'mp4',
          ) &&
          (!requireMediaFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.videos,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireMediaFiles,
              )),
      texts: hasMediaData(
            'text_records',
            ManifestTables.textFolders,
            'texts',
            'txt',
          ) &&
          (!requireMediaFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.texts,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireMediaFiles,
              )),
      tasks: !kIsWeb &&
          hasTaskData &&
          _hasCompleteFileInventory(
            manifest: manifest,
            category: DataParts.tasks,
            archiveEntries: archiveEntries,
            archiveEntrySizes: archiveEntrySizes,
            requireMediaFiles: requireTaskAttachments,
          ) &&
          (!requireTaskAttachments ||
              _hasAllPortableTaskFileReferences(
                readFile: readFile,
                archiveEntries: normalizedEntries,
              )),
      ankiData: !kIsWeb &&
          (normalizedEntries.contains('anki/collection.anki2') ||
              normalizedEntries.contains('collection.anki2')) &&
          (!requireMediaFiles ||
              _hasCompleteFileInventory(
                manifest: manifest,
                category: DataParts.anki,
                archiveEntries: archiveEntries,
                archiveEntrySizes: archiveEntrySizes,
                requireMediaFiles: requireMediaFiles,
              )),
      browserCookies:
          !kIsWeb && _hasBrowserCookieArchiveEntry(normalizedEntries),
    );
  }

  static const _taskStateArchiveFiles = [
    'task_state/task_list_last_read.json',
    'task_state/app_launches.json',
  ];

  static const _taskPayloadFiles = [
    'synthesis/tasks.json',
    'files/synthesis/tasks.json',
    'catcatch/tasks.json',
    'files/catcatch/tasks.json',
    'background/tasks.json',
    'files/background/tasks.json',
    'task_flows/flows.json',
    'files/task_flows/flows.json',
    'task_flows/executions.json',
    'files/task_flows/executions.json',
    'tasks/synthesis_tasks.json',
    'files/tasks/synthesis_tasks.json',
    'tasks/catcatch_tasks.json',
    'files/tasks/catcatch_tasks.json',
  ];

  static bool _hasTaskPayloadFile(Set<String> archiveEntries) =>
      _taskPayloadFiles.any(archiveEntries.contains);

  /// Older Web archives have task filenames containing only placeholder
  /// empty arrays. Without `dataParts`, count task data as available only if
  /// at least one recognized task file actually contains records.
  static bool _hasNonEmptyTaskPayload(
    Uint8List? Function(String name) readFile,
  ) {
    for (final name in _taskPayloadFiles) {
      final raw = readFile(name);
      if (raw == null) continue;
      try {
        final decoded = jsonDecode(utf8.decode(raw));
        if (decoded is List && decoded.isNotEmpty) return true;
        if (decoded is Map) {
          final jobs = decoded['jobs'];
          if (jobs is List && jobs.isNotEmpty) return true;
        }
      } catch (_) {
        // A malformed or unrelated task entry is not usable task data.
      }
    }
    return false;
  }

  /// Parses every selected task payload through the same model factories used
  /// by the task providers. A malformed entry must be caught before restore
  /// clears the existing task files.
  static void _validateTaskPayloads(
    Uint8List? Function(String name) readFile,
    Set<String> archiveEntries,
  ) {
    for (final name in _taskPayloadFiles) {
      if (!(archiveEntries.contains(name))) continue;
      final raw = readFile(name);
      if (raw == null) continue;
      final target = _canonicalTaskPayloadName(name);
      if (target == null) continue;
      try {
        final decoded = jsonDecode(utf8.decode(raw));
        if (decoded is! List) {
          final legacyName = name.startsWith('files/')
              ? name.substring('files/'.length)
              : name;
          if (legacyName == 'tasks/synthesis_tasks.json' &&
              decoded is Map &&
              decoded['jobs'] is List &&
              (decoded['jobs'] as List).every((job) => job is Map)) {
            // Older backups stored synthesis jobs in an object envelope.
            // Preserve this supported legacy payload as-is.
            continue;
          }
          throw const FormatException('结构不是数组');
        }
        for (final item in decoded) {
          if (item is! Map) {
            throw const FormatException('包含非对象任务记录');
          }
          final map = Map<String, dynamic>.from(item);
          switch (target) {
            case 'synthesis/tasks.json':
              SynthesisTask.fromMap(map);
              break;
            case 'catcatch/tasks.json':
              CatCatchTask.fromMap(map);
              break;
            case 'background/tasks.json':
              BackgroundTask.fromMap(map);
              break;
            case 'task_flows/flows.json':
              TaskFlowDefinition.fromMap(map);
              break;
            case 'task_flows/executions.json':
              TaskFlowExecution.fromMap(map);
              break;
          }
        }
      } catch (e) {
        throw BackupValidationException('无效的备份文件：$name 损坏 ($e)');
      }
    }
  }

  static String? _canonicalTaskPayloadName(String name) {
    var normalized =
        name.startsWith('files/') ? name.substring('files/'.length) : name;
    if (normalized == 'tasks/synthesis_tasks.json') {
      normalized = 'synthesis/tasks.json';
    } else if (normalized == 'tasks/catcatch_tasks.json') {
      normalized = 'catcatch/tasks.json';
    }
    return const {
      'synthesis/tasks.json',
      'catcatch/tasks.json',
      'background/tasks.json',
      'task_flows/flows.json',
      'task_flows/executions.json',
    }.contains(normalized)
        ? normalized
        : null;
  }

  static Set<String> _taskFilesPresentInArchive(Set<String> archiveEntries) {
    final taskFiles = <String>{};
    for (var entry in archiveEntries) {
      if (entry.startsWith('files/')) {
        entry = entry.substring('files/'.length);
      }
      final payload = _canonicalTaskPayloadName(entry);
      if (payload != null) taskFiles.add(payload);
      if (_taskStateArchiveFiles.contains(entry)) taskFiles.add(entry);
    }
    return taskFiles;
  }

  static Future<Set<String>> _taskFlowAttachmentsToPreserve(
    BackupSelection selection, {
    Set<String>? taskFilesToReplace,
  }) async {
    if ((!selection.chatRecordsAndAttachments && !selection.tasks) ||
        !selection.includeMediaFiles) {
      return <String>{};
    }

    const taskFlowFiles = <String>{
      'task_flows/flows.json',
      'task_flows/executions.json',
    };
    final taskFlowFilesToPreserve = taskFilesToReplace == null
        ? (selection.tasks ? <String>{} : taskFlowFiles)
        : taskFlowFiles.difference(taskFilesToReplace);
    if (taskFlowFilesToPreserve.isEmpty) return <String>{};

    final preservedTaskFiles = await _collectTaskFlowAttachmentKeys(
      taskFlowFilesToPreserve,
    );
    if (preservedTaskFiles == null) {
      throw const DataManagementPreflightException(
        '无法读取未被替换任务中的附件引用，已取消操作以避免误删数据。',
      );
    }
    return preservedTaskFiles;
  }

  static Future<void> _clearLiveCookiesForSelectedData(
    BackupSelection selection,
  ) async {
    if (!selection.browserCookies ||
        kIsWeb ||
        WebFileStore.isTestMode ||
        !(Platform.isAndroid ||
            Platform.isIOS ||
            Platform.isMacOS ||
            Platform.isWindows ||
            Platform.isLinux)) {
      return;
    }
    if (!(await BrowserCookieService.clearPlatformCookies())) {
      throw Exception('清除本机内置浏览器Cookies失败，已中止清除');
    }
  }

  static String _comparableAttachmentPath(String path) {
    if (kIsWeb) return path;
    final normalized = Platform.isWindows ? path.replaceAll(r'\', '/') : path;
    return Platform.isWindows || Platform.isMacOS || Platform.isIOS
        ? normalized.toLowerCase()
        : normalized;
  }

  static Map<String, List<String>> _restoreFolderDestinations(
    _RestoreMetadata metadata,
    BackupSelection selection,
  ) {
    final result = <String, List<String>>{
      for (final entry in metadata.directoryFolders.entries)
        entry.key: entry.value,
    };
    final dbData = metadata.dbData;
    if (metadata.isDirectoryArchive || dbData == null) return result;
    const roots = <({String root, String table, bool selected})>[
      (root: 'pictures', table: ManifestTables.imageFolders, selected: false),
      (root: 'videos', table: ManifestTables.videoFolders, selected: false),
      (root: 'texts', table: ManifestTables.textFolders, selected: false),
      (root: 'tts_audio', table: ManifestTables.audioFolders, selected: false),
    ];
    for (final item in roots) {
      final selected = switch (item.root) {
        'pictures' => selection.pictures,
        'videos' => selection.videos,
        'texts' => selection.texts,
        _ => selection.audio,
      };
      if (!selected) continue;
      final values = dbData[item.table];
      if (values is List)
        result[item.root] = values.whereType<String>().toList();
    }
    return result;
  }

  /// Reject selected media paths that resolve to the same destination on
  /// case-insensitive filesystems before restore preparation deletes data.
  static Future<void> _validateMediaRestoreTargetCollisions(
    BackupSelection selection,
    Iterable<String> archiveEntries, {
    required String? Function(String name) entryFingerprint,
    Set<String> completeFileInventories = const {},
    Map<String, List<String>> directoryFolders = const {},
  }) async {
    if (!(selection.includeMediaFiles)) return;

    const mediaDirectories = {
      'pictures',
      'tts_audio',
      'audio_drafts',
      'videos',
      'texts',
      'synthesis',
      'catcatch',
      'task_flow_temporary',
      'anki',
      'attachments',
    };
    final appDirectory = restoreAppDirectoryForTesting ??
        (kIsWeb || WebFileStore.isTestMode ? null : await AppStorage.directory);
    final nameRulesByDirectory = <String, (bool, bool)>{};
    final canonicalTargetDirectories = <String, String>{};
    final destinations = <String, List<_RestoreCollisionCandidate>>{};
    final expansionCandidates = <_RestoreCollisionCandidate>[];
    final registeredCandidates = <_RestoreCollisionCandidate>[];
    final destinationPrefixes = <String>{};

    Future<void> addDestination({
      required String directory,
      required String relativePath,
      required String sourcePath,
      required String normalizedSourcePath,
      bool isAttachment = false,
    }) async {
      final targetDirectory = appDirectory == null
          ? p.posix.join(directory, p.posix.dirname(relativePath))
          : directory == 'anki'
              ? p.join(appDirectory, p.posix.dirname(relativePath))
              : p.join(appDirectory, directory, p.posix.dirname(relativePath));
      final bool caseInsensitive;
      final bool normalizationInsensitive;
      final override = restorePathsCaseInsensitiveForTesting;
      final directoryStoreTarget = const {
            'pictures',
            'videos',
            'texts',
            'tts_audio',
            'attachments'
          }.contains(directory) ||
          (directory == 'files' && DirectoryMode.unified);
      if (override != null) {
        // DirectoryStore enforces case-folded path identity on every host.
        // Test overrides can model platform lookup rules, but cannot make a
        // DirectoryStore publish accept paths its own index treats as equal.
        caseInsensitive = override || directoryStoreTarget;
        normalizationInsensitive =
            restorePathsNormalizationInsensitiveForTesting ?? false;
      } else if (directoryStoreTarget) {
        caseInsensitive = true;
        normalizationInsensitive = false;
      } else if (kIsWeb || WebFileStore.isTestMode) {
        caseInsensitive = false;
        normalizationInsensitive = false;
      } else if (nameRulesByDirectory.containsKey(targetDirectory)) {
        final rules = nameRulesByDirectory[targetDirectory]!;
        caseInsensitive = rules.$1;
        normalizationInsensitive = rules.$2;
      } else {
        final rules = await _restoreTargetDirectoryNameRules(targetDirectory);
        caseInsensitive = rules.$1;
        normalizationInsensitive = rules.$2;
        nameRulesByDirectory[targetDirectory] = rules;
      }
      final canonicalTargetDirectory = appDirectory == null
          ? targetDirectory
          : canonicalTargetDirectories[targetDirectory] ??=
              await _canonicalRestoreTargetRoot(targetDirectory);
      final targetPath = appDirectory == null
          ? '$directory/$relativePath'
          : p.join(canonicalTargetDirectory, p.posix.basename(relativePath));
      final targetPathForTesting = restorePathsWindowsSeparatorsForTesting
          ? targetPath.replaceAll('/', r'\')
          : targetPath;
      var comparableDestination = targetPathForTesting.replaceAll(r'\', '/');
      if (normalizationInsensitive) {
        comparableDestination = unorm.nfc(comparableDestination);
      }
      if (caseInsensitive) {
        comparableDestination = directoryStoreTarget
            ? directoryPathKey(comparableDestination)
            : _caseInsensitiveRestorePath(comparableDestination);
      }

      final candidate = (
        destination: '$directory/$relativePath',
        sourcePath: sourcePath,
        normalizedSourcePath: normalizedSourcePath,
        targetDirectory: targetDirectory,
        targetPath: targetPathForTesting,
        relativePath: relativePath,
        fileName: p.posix.basename(relativePath),
        isAttachment: isAttachment,
        normalizationInsensitive: normalizationInsensitive,
      );
      final windowsNameNormalization =
          restorePathsWindowsNameNormalizationInsensitiveForTesting == true ||
              (restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                      null &&
                  !kIsWeb &&
                  Platform.isWindows);
      if (caseInsensitive || windowsNameNormalization) {
        final candidateHasExpansion = caseInsensitive &&
                restorePathsCaseExpansionInsensitiveForTesting == true ||
            caseInsensitive && _hasExpandingCaseFold(candidate.destination);
        final candidateHasWindowsNameNormalization = windowsNameNormalization &&
            _windowsNormalizedRestorePath(candidate.destination) !=
                candidate.destination;
        final possibleCandidates = candidateHasExpansion ||
                candidateHasWindowsNameNormalization ||
                windowsNameNormalization
            ? registeredCandidates
            : expansionCandidates;
        for (final previous in possibleCandidates) {
          final expandedPathsOverlap = _expandedPathsMayOverlap(
            previous,
            candidate,
          );
          final windowsNormalizedPathsOverlap =
              _windowsNormalizedPathsMayOverlap(previous, candidate);
          if (!expandedPathsOverlap && !windowsNormalizedPathsOverlap) {
            continue;
          }
          if (_isSafeSharedTaskAttachmentAlias(
            previous,
            candidate,
            entryFingerprint,
          )) {
            continue;
          }
          final windowsOverrideMatches =
              restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                      true &&
                  override != null &&
                  _windowsNormalizedPathsOverlapForTesting(
                    previous,
                    candidate,
                    caseInsensitive: override,
                  );
          if (restorePathsCaseExpansionInsensitiveForTesting == true &&
                  expandedPathsOverlap ||
              windowsOverrideMatches ||
              await _restoreTargetPathsOverlap(previous, candidate)) {
            throw const DataManagementPreflightException(
              '备份中的媒体路径在当前设备上重名。为避免覆盖文件，已取消导入。',
            );
          }
        }
      }
      final pathSegments = comparableDestination.split('/');
      var prefixCollision = destinationPrefixes.contains(comparableDestination);
      for (var i = 1; !prefixCollision && i < pathSegments.length; i++) {
        final ancestor = pathSegments.take(i).join('/');
        prefixCollision = destinations.containsKey(ancestor);
      }
      if (prefixCollision) {
        throw const DataManagementPreflightException(
          '备份中的媒体文件路径与目录路径冲突。为避免覆盖文件，已取消导入。',
        );
      }
      final matches = destinations.putIfAbsent(
        comparableDestination,
        () => <_RestoreCollisionCandidate>[],
      );
      if (matches.isNotEmpty) {
        final sharedTaskAttachmentAlias = isAttachment &&
            matches.length == 1 &&
            _isSafeSharedTaskAttachmentAlias(
              matches.single,
              candidate,
              entryFingerprint,
            );
        if (!(sharedTaskAttachmentAlias)) {
          throw const DataManagementPreflightException(
            '备份中的媒体路径在当前设备上重名。为避免覆盖文件，已取消导入。',
          );
        }
      }
      matches.add(candidate);
      if (caseInsensitive && _hasExpandingCaseFold(candidate.destination)) {
        expansionCandidates.add(candidate);
      }
      registeredCandidates.add(candidate);
      for (var i = 1; i < pathSegments.length; i++) {
        destinationPrefixes.add(pathSegments.take(i).join('/'));
      }
    }

    for (final sourcePath in archiveEntries) {
      var archivePath = sourcePath;
      if (!(_isSafeRelativeArchivePath(archivePath))) continue;
      if (DirectoryMode.unified &&
          selection.includeMediaFiles &&
          _unifiedSelectionIncludesAllLibraries(selection) &&
          archivePath.startsWith('$_unifiedUnknownFilesArchivePrefix/')) {
        final relativePath = archivePath.substring(
          '$_unifiedUnknownFilesArchivePrefix/'.length,
        );
        if (_isSafeRelativeArchivePath(relativePath)) {
          await addDestination(
            directory: 'files',
            relativePath: relativePath,
            sourcePath: sourcePath,
            normalizedSourcePath: archivePath,
          );
        }
        continue;
      }
      if (archivePath.startsWith('files/')) {
        archivePath = archivePath.substring('files/'.length);
      }

      if (selection.chatRecordsAndAttachments &&
          selection.includeMediaFiles &&
          archivePath.startsWith('temp_edited/')) {
        final relativePath = p.posix.basename(archivePath);
        await addDestination(
          directory: 'attachments',
          relativePath: relativePath,
          sourcePath: sourcePath,
          normalizedSourcePath: archivePath,
          isAttachment: true,
        );
        continue;
      }
      if (selection.chatRecordsAndAttachments &&
          selection.includeMediaFiles &&
          archivePath.startsWith('attachments/')) {
        final relativePath = archivePath.substring('attachments/'.length);
        if (_isSafeRelativeArchivePath(relativePath)) {
          await addDestination(
            directory: 'attachments',
            relativePath: relativePath,
            sourcePath: sourcePath,
            normalizedSourcePath: archivePath,
            isAttachment: true,
          );
        }
        continue;
      }
      if (selection.tasks &&
          selection.includeMediaFiles &&
          archivePath.startsWith('task_flow_attachments/')) {
        final relativePath = archivePath.substring(
          'task_flow_attachments/'.length,
        );
        if (_isSafeRelativeArchivePath(relativePath)) {
          await addDestination(
            directory: 'attachments',
            relativePath: relativePath,
            sourcePath: sourcePath,
            normalizedSourcePath: archivePath,
            isAttachment: true,
          );
        }
        continue;
      }
      if (archivePath.startsWith('tasks/')) {
        archivePath = archivePath.substring('tasks/'.length);
        if (archivePath == 'synthesis_tasks.json') {
          archivePath = 'synthesis/tasks.json';
        } else if (archivePath == 'catcatch_tasks.json') {
          archivePath = 'catcatch/tasks.json';
        }
      }
      for (final directory in mediaDirectories) {
        if (!(archivePath.startsWith('$directory/'))) continue;
        if (!(_shouldRestoreDir(directory, selection))) break;
        final relativePath = archivePath.substring(directory.length + 1);
        if (!(_isSafeRelativeArchivePath(relativePath))) break;
        if (directory == 'audio_drafts' &&
            !_isAudioRecordingDraft(relativePath)) {
          break;
        }
        if (directory == 'synthesis' && relativePath != 'tasks.json') break;
        if (directory == 'catcatch' &&
            relativePath != 'tasks.json' &&
            !_isCatCatchMediaPath(relativePath)) {
          break;
        }
        if (directory == 'anki' &&
            (!selection.includeMediaFiles ||
                !relativePath.startsWith('collection.media/'))) {
          break;
        }
        final targetDirectory = DirectoryMode.unified &&
                const {
                  'pictures',
                  'videos',
                  'texts',
                  'tts_audio',
                }.contains(directory)
            ? 'files'
            : directory;
        await addDestination(
          directory: targetDirectory,
          relativePath: relativePath,
          sourcePath: sourcePath,
          normalizedSourcePath: archivePath,
        );
        break;
      }
    }

    final hasUnifiedFileDestinations = destinations.values.any(
      (candidates) => candidates.any(
        (candidate) => candidate.destination.startsWith('files/'),
      ),
    );
    final selectedFolderRoots = <String>[
      if (selection.pictures) 'pictures',
      if (selection.videos) 'videos',
      if (selection.texts) 'texts',
      if (selection.audio) 'tts_audio',
      if (_unifiedSelectionIncludesAllLibraries(selection))
        _unifiedUnknownFilesArchivePrefix,
    ];
    final hasUnifiedFolderDestinations = selectedFolderRoots.any(
      (root) => directoryFolders[root]?.isNotEmpty == true,
    );
    if (DirectoryMode.unified &&
        selection.includeMediaFiles &&
        (hasUnifiedFileDestinations || hasUnifiedFolderDestinations)) {
      final store = await DirectoryMode.store('files');
      final currentFiles = await store.scanFiles();
      final currentFolders = <String>{};
      final pendingFolders = <String>[''];
      while (pendingFolders.isNotEmpty) {
        final parent = pendingFolders.removeLast();
        for (final entry in await store.list(parent)) {
          if (!entry.isFolder) continue;
          currentFolders.add(entry.path);
          pendingFolders.add(entry.path);
        }
      }
      final audioPaths = await _unifiedAudioPathsFor(store, currentFiles.keys);
      final windowsNameNormalization =
          restorePathsWindowsNameNormalizationInsensitiveForTesting == true ||
              (restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                      null &&
                  !kIsWeb &&
                  Platform.isWindows);
      final unknownInventoryComplete = completeFileInventories.contains(
        _unifiedUnknownFilesArchivePrefix,
      );
      final fullLibraryRestoreWillClearCurrentFiles =
          _unifiedSelectionIncludesAllLibraries(selection) &&
              unknownInventoryComplete;
      bool currentPathWillBeRemoved(String path) =>
          fullLibraryRestoreWillClearCurrentFiles ||
          _unifiedSelectionIncludesPath(
            path,
            selection,
            audioPaths: audioPaths,
          ) ||
          (unknownInventoryComplete &&
              !_unifiedPathIsKnownType(path, audioPaths: audioPaths));
      final remainingFiles = currentFiles.keys
          .where((path) => !currentPathWillBeRemoved(path))
          .toSet();
      final filesThatRemainUntilFolderPruning =
          fullLibraryRestoreWillClearCurrentFiles
              ? const <String>[]
              : currentFiles.keys
                  .where(
                    (path) => !(unknownInventoryComplete &&
                        !_unifiedPathIsKnownType(
                          path,
                          audioPaths: audioPaths,
                        )),
                  )
                  .toList();
      final remainingFolders = fullLibraryRestoreWillClearCurrentFiles
          ? const <String>[]
          : currentFolders.toList();
      final indexes = <String, _RestorePathOverlapIndex>{};
      for (final candidates in destinations.values) {
        for (final candidate in candidates) {
          if (!candidate.destination.startsWith('files/')) {
            continue;
          }
          final rules = restorePathsCaseInsensitiveForTesting != null
              ? (
                  restorePathsCaseInsensitiveForTesting!,
                  restorePathsNormalizationInsensitiveForTesting ?? false,
                )
              : kIsWeb || WebFileStore.isTestMode
                  ? (false, false)
                  : nameRulesByDirectory[candidate.targetDirectory] ??
                      await _restoreTargetDirectoryNameRules(
                        candidate.targetDirectory,
                      );
          String comparablePath(String path) {
            var value = path.replaceAll('\\', '/');
            if (rules.$2) value = unorm.nfc(value);
            if (windowsNameNormalization) {
              value = _windowsNormalizedCaseInsensitiveRestorePath(value);
            } else if (rules.$1) {
              value = _caseInsensitiveRestorePath(value);
            }
            if (windowsNameNormalization || rules.$1) {
              value = _expandedCaseInsensitiveRestorePath(value);
            }
            return value;
          }

          final rulesKey = '${rules.$1}:${rules.$2}:$windowsNameNormalization';
          _RestorePathOverlapIndex indexFor(
            String name,
            Iterable<String> paths,
          ) =>
              indexes.putIfAbsent(
                '$rulesKey:$name',
                () => _RestorePathOverlapIndex(paths, comparablePath),
              );

          final candidatePath = comparablePath(candidate.relativePath);
          final unselectedFileIndex = indexFor(
            'unselected-files',
            remainingFiles,
          );
          final remainingFileIndex = indexFor(
            'remaining-files',
            filesThatRemainUntilFolderPruning,
          );
          if (unselectedFileIndex.exactOrAncestor(candidatePath) != null ||
              remainingFileIndex.hasDescendant(candidatePath)) {
            throw const DataManagementPreflightException(
              '恢复文件会覆盖未选中的共享目录文件。为避免数据丢失，已取消导入。',
            );
          }
          if (indexFor(
            'remaining-folders',
            remainingFolders,
          ).hasEqualOrDescendant(candidatePath)) {
            throw const DataManagementPreflightException(
              '恢复文件与共享目录中的文件夹冲突。为避免数据丢失，已取消导入。',
            );
          }
        }
      }
      if (hasUnifiedFolderDestinations) {
        final folderNameRules = restorePathsCaseInsensitiveForTesting != null
            ? (
                restorePathsCaseInsensitiveForTesting!,
                restorePathsNormalizationInsensitiveForTesting ?? false,
              )
            : kIsWeb || WebFileStore.isTestMode
                ? (false, false)
                : await _restoreTargetDirectoryNameRules(
                    p.join(appDirectory!, 'files'),
                  );
        final folderWindowsNormalization =
            restorePathsWindowsNameNormalizationInsensitiveForTesting == true ||
                (restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                        null &&
                    !kIsWeb &&
                    Platform.isWindows);
        String comparableFolderPath(String path) {
          var value = path.replaceAll('\\', '/');
          if (folderNameRules.$2) value = unorm.nfc(value);
          if (folderWindowsNormalization) {
            value = _windowsNormalizedCaseInsensitiveRestorePath(value);
          } else if (folderNameRules.$1) {
            value = _caseInsensitiveRestorePath(value);
          }
          if (folderNameRules.$1 || folderWindowsNormalization) {
            value = _expandedCaseInsensitiveRestorePath(value);
          }
          return value;
        }

        final folderIndexes = <String, _RestorePathOverlapIndex>{};
        _RestorePathOverlapIndex folderIndex(
          String name,
          Iterable<String> paths,
        ) =>
            folderIndexes.putIfAbsent(
              name,
              () => _RestorePathOverlapIndex(paths, comparableFolderPath),
            );
        final unselectedFileIndex = folderIndex(
          'unselected-files',
          currentFiles.keys.where((path) => !currentPathWillBeRemoved(path)),
        );
        final archiveFileIndex = folderIndex(
          'archive-files',
          destinations.values
              .expand((candidates) => candidates)
              .where((candidate) => candidate.destination.startsWith('files/'))
              .map((candidate) => candidate.relativePath),
        );
        for (final folderRoot in selectedFolderRoots) {
          for (final folder in directoryFolders[folderRoot] ?? const []) {
            final candidateFolderPath = comparableFolderPath(folder);
            if (archiveFileIndex.exactOrAncestor(candidateFolderPath) != null) {
              throw const DataManagementPreflightException(
                '备份中的文件路径与目录路径冲突。为避免覆盖文件，已取消导入。',
              );
            }
            if (unselectedFileIndex.exactOrAncestor(candidateFolderPath) !=
                null) {
              throw const DataManagementPreflightException(
                '恢复目录与共享目录中的文件冲突。为避免数据丢失，已取消导入。',
              );
            }
          }
        }
      }
    }
  }

  static Future<void> _validateUnifiedAudioCompanionRestoreTargets(
    BackupSelection selection,
    Iterable<
            ({
              String path,
              Future<Uint8List> Function() loadBytes,
              String? stagedPath,
            })>
        incomingFiles,
    Set<String> completeFileInventories,
  ) async {
    if (!DirectoryMode.unified || !selection.includeMediaFiles) return;
    final candidates = incomingFiles.toList();
    final store = await DirectoryMode.store('files');
    final currentFiles = await store.scanFiles();
    final existingTextPathsByPrimary = <String, String>{
      for (final path in currentFiles.keys)
        if (path.toLowerCase().endsWith('.txt'))
          path.substring(0, path.length - 4): path,
    };
    final livePrimaryCandidates = <String>{};
    final incomingAudioPaths = <String>{};
    for (final incoming in candidates) {
      final separator = incoming.path.indexOf('/');
      if (separator < 0) continue;
      final root = incoming.path.substring(0, separator);
      if (!const {'files', 'pictures', 'videos', 'texts', 'tts_audio'}
          .contains(root)) {
        continue;
      }
      final path = incoming.path.substring(separator + 1);
      if (path.toLowerCase().endsWith('.txt')) {
        livePrimaryCandidates.add(path.substring(0, path.length - 4));
        continue;
      }
      // Cleanup also removes a live companion when only its primary returns.
      if (existingTextPathsByPrimary.containsKey(path)) {
        livePrimaryCandidates.add(path);
      }
      if (root == 'tts_audio' ||
          DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio)) {
        incomingAudioPaths.add(path);
      }
    }
    final audioPaths = await _unifiedAudioPathsFor(
      store,
      currentFiles.keys.where(livePrimaryCandidates.contains),
    );
    final fullLibraryRestoreWillClearCurrentFiles =
        _unifiedSelectionIncludesAllLibraries(selection) &&
            completeFileInventories.contains(
              _unifiedUnknownFilesArchivePrefix,
            );
    bool currentPathWillBeRemoved(String path) =>
        fullLibraryRestoreWillClearCurrentFiles ||
        _unifiedSelectionIncludesPath(path, selection,
            audioPaths: audioPaths) ||
        (completeFileInventories.contains(_unifiedUnknownFilesArchivePrefix) &&
            !_unifiedPathIsKnownType(path, audioPaths: audioPaths));
    final remainingAudio =
        audioPaths.where((path) => !currentPathWillBeRemoved(path)).toSet();
    final remainingCompanionPrimaries = <String>{};
    for (final path in incomingAudioPaths) {
      final textPath = existingTextPathsByPrimary[path];
      if (textPath != null && !currentPathWillBeRemoved(textPath)) {
        remainingCompanionPrimaries.add(path);
      }
    }
    const ambiguousSharedAudioExtensions = {'avi', 'flv', 'mov', 'mpeg', 'mpg'};
    final incomingAudioOnly = <String>{};
    if (!kIsWeb) {
      for (final incoming in candidates) {
        final separator = incoming.path.indexOf('/');
        if (separator < 0 ||
            !const {'files', 'videos'}
                .contains(incoming.path.substring(0, separator))) {
          continue;
        }
        final path = incoming.path.substring(separator + 1);
        final retainedTextPath = existingTextPathsByPrimary[path];
        if (!ambiguousSharedAudioExtensions
                .contains(DirectoryFileKindClassifier.extension(path)) ||
            retainedTextPath == null ||
            currentPathWillBeRemoved(retainedTextPath)) {
          continue;
        }
        String? probePath = incoming.stagedPath;
        Directory? probeDirectory;
        try {
          if (probePath == null) {
            probeDirectory = await Directory.systemTemp.createTemp(
              'stroom-restore-audio-probe-',
            );
            final file = File(p.join(probeDirectory.path, p.basename(path)));
            await file.writeAsBytes(await incoming.loadBytes(), flush: true);
            probePath = file.path;
          }
          if (await catCatchMediaKindFromPath(probePath) ==
              CatCatchMediaKind.audio) {
            incomingAudioOnly.add(path);
          }
        } finally {
          if (probeDirectory != null) {
            await probeDirectory.delete(recursive: true);
          }
        }
      }
    }
    for (final incomingFile in candidates) {
      final incoming = incomingFile.path;
      final separator = incoming.indexOf('/');
      if (separator < 0) continue;
      final root = incoming.substring(0, separator);
      if (!const {'files', 'pictures', 'videos', 'texts', 'tts_audio'}
          .contains(root)) {
        continue;
      }
      final path = incoming.substring(separator + 1);
      final isCompanion = path.toLowerCase().endsWith('.txt');
      final primaryPath =
          isCompanion ? path.substring(0, path.length - 4) : path;
      if (isCompanion && remainingAudio.contains(primaryPath)) {
        throw const DataManagementPreflightException(
          '恢复文件会与保留的音频配对文本冲突。为避免数据丢失，已取消导入。',
        );
      }
      if (remainingCompanionPrimaries.contains(path) ||
          incomingAudioOnly.contains(path)) {
        throw const DataManagementPreflightException(
          '恢复音频会与保留的配对文本冲突。为避免数据丢失，已取消导入。',
        );
      }
    }
  }

  static bool _isSafeSharedTaskAttachmentAlias(
    _RestoreCollisionCandidate previous,
    _RestoreCollisionCandidate current,
    String? Function(String name) entryFingerprint,
  ) {
    if (!previous.isAttachment || !current.isAttachment) return false;
    if (previous.destination != current.destination) return false;
    final destination = current.destination;
    final relativePath = destination.substring('attachments/'.length);
    final taskAlias = 'task_flow_attachments/$relativePath';
    final isAliasPair = (previous.normalizedSourcePath == destination &&
            current.normalizedSourcePath == taskAlias) ||
        (current.normalizedSourcePath == destination &&
            previous.normalizedSourcePath == taskAlias);
    if (!(isAliasPair)) return false;
    final previousFingerprint = entryFingerprint(previous.sourcePath);
    return previousFingerprint != null &&
        previousFingerprint == entryFingerprint(current.sourcePath);
  }

  static String _caseInsensitiveRestorePath(String path) =>
      path.runes.map((rune) {
        if (rune == 0x0345) return 'ι';
        final character = String.fromCharCode(rune);
        final uppercase = character.toUpperCase();
        return uppercase.runes.length == 1
            ? uppercase.toLowerCase()
            : character.toLowerCase();
      }).join();

  static String _expandedCaseInsensitiveRestorePath(String path) =>
      path.runes.map((rune) {
        if (rune == 0x0345) return 'ι';
        if (rune == 0x00df || rune == 0x1e9e) return 'ss';
        return String.fromCharCode(rune).toUpperCase().toLowerCase();
      }).join();

  static Future<String> _canonicalRestoreTargetRoot(String targetRoot) async {
    var directory = Directory(targetRoot);
    final missingSegments = <String>[];
    while (!await directory.exists()) {
      final parent = directory.parent;
      if (parent.path == directory.path) break;
      missingSegments.insert(0, p.basename(directory.path));
      directory = parent;
    }
    try {
      final resolvedParent = await directory.resolveSymbolicLinks();
      return p.normalize(p.joinAll([resolvedParent, ...missingSegments]));
    } catch (error) {
      throw DataManagementPreflightException('无法检查恢复目标目录是否指向相同位置，已取消导入：$error');
    }
  }

  static String _windowsNormalizedRestorePath(String path) => path
      .replaceAll(r'\', '/')
      .split('/')
      .map((component) => component.replaceFirst(RegExp(r'[ .]+$'), ''))
      .join('/');

  static String _windowsNormalizedCaseInsensitiveRestorePath(String path) =>
      _caseInsensitiveRestorePath(_windowsNormalizedRestorePath(path));

  static bool _hasExpandingCaseFold(String path) => path.runes.any((rune) {
        if (rune == 0x0345) return false;
        return String.fromCharCode(rune).toUpperCase().runes.length > 1;
      });

  static bool _expandedPathsMayOverlap(
    _RestoreCollisionCandidate left,
    _RestoreCollisionCandidate right,
  ) {
    final leftPortablePath = left.targetPath.replaceAll(r'\', '/');
    final rightPortablePath = right.targetPath.replaceAll(r'\', '/');
    final leftPath = left.normalizationInsensitive
        ? unorm.nfc(leftPortablePath)
        : leftPortablePath;
    final rightPath = right.normalizationInsensitive
        ? unorm.nfc(rightPortablePath)
        : rightPortablePath;
    final expandedLeft = _expandedCaseInsensitiveRestorePath(leftPath);
    final expandedRight = _expandedCaseInsensitiveRestorePath(rightPath);
    return expandedLeft == expandedRight ||
        expandedLeft.startsWith('$expandedRight/') ||
        expandedRight.startsWith('$expandedLeft/');
  }

  static bool _windowsNormalizedPathsMayOverlap(
    _RestoreCollisionCandidate left,
    _RestoreCollisionCandidate right,
  ) {
    final leftPath = _windowsNormalizedCaseInsensitiveRestorePath(
      left.targetPath,
    );
    final rightPath = _windowsNormalizedCaseInsensitiveRestorePath(
      right.targetPath,
    );
    return leftPath == rightPath ||
        leftPath.startsWith('$rightPath/') ||
        rightPath.startsWith('$leftPath/');
  }

  static bool _windowsNormalizedPathsOverlapForTesting(
    _RestoreCollisionCandidate left,
    _RestoreCollisionCandidate right, {
    required bool caseInsensitive,
  }) {
    String normalize(String path) {
      final windowsPath = _windowsNormalizedRestorePath(path);
      return caseInsensitive
          ? _caseInsensitiveRestorePath(windowsPath)
          : windowsPath;
    }

    final leftPath = normalize(left.targetPath);
    final rightPath = normalize(right.targetPath);
    return leftPath == rightPath ||
        leftPath.startsWith('$rightPath/') ||
        rightPath.startsWith('$leftPath/');
  }

  static Future<bool> _restoreTargetPathsOverlap(
    _RestoreCollisionCandidate left,
    _RestoreCollisionCandidate right,
  ) async {
    final leftParts = p.split(left.targetPath);
    final rightParts = p.split(right.targetPath);
    final sharedLength = leftParts.length < rightParts.length
        ? leftParts.length
        : rightParts.length;
    for (var i = 0; i < sharedLength; i++) {
      final leftOriginalPart = leftParts[i];
      final rightOriginalPart = rightParts[i];
      var leftPart = leftParts[i];
      var rightPart = rightParts[i];
      if (left.normalizationInsensitive || right.normalizationInsensitive) {
        leftPart = unorm.nfc(leftPart);
        rightPart = unorm.nfc(rightPart);
      }
      if (leftOriginalPart == rightOriginalPart) {
        continue;
      }
      final caseEquivalent = _caseInsensitiveRestorePath(leftPart) ==
          _caseInsensitiveRestorePath(rightPart);
      final windowsNameNormalization =
          restorePathsWindowsNameNormalizationInsensitiveForTesting == true ||
              (restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                      null &&
                  Platform.isWindows);
      final windowsNamesMatch = windowsNameNormalization &&
          _windowsNormalizedCaseInsensitiveRestorePath(leftPart) ==
              _windowsNormalizedCaseInsensitiveRestorePath(rightPart);
      final parentDirectory = p.joinAll([...leftParts.take(i)]);
      if (caseEquivalent) {
        if (!(await _restoreTargetNamesAreEquivalent(
          parentDirectory,
          leftOriginalPart,
          rightOriginalPart,
        ))) {
          return false;
        }
        continue;
      }
      if (!windowsNamesMatch &&
          _expandedCaseInsensitiveRestorePath(leftPart) !=
              _expandedCaseInsensitiveRestorePath(rightPart)) {
        return false;
      }
      if (!(await _restoreTargetNamesAreEquivalent(
        parentDirectory,
        leftOriginalPart,
        rightOriginalPart,
      ))) {
        return false;
      }
    }
    return true;
  }

  static Future<bool> _restoreTargetNamesAreEquivalent(
    String targetDirectory,
    String leftName,
    String rightName,
  ) async {
    var directory = Directory(targetDirectory);
    while (!await directory.exists()) {
      final parent = directory.parent;
      if (parent.path == directory.path) break;
      directory = parent;
    }

    Directory? probeDirectory;
    try {
      probeDirectory = await directory.createTemp('.stroom-name-check-');
      await File(p.join(probeDirectory.path, leftName)).create(exclusive: true);
      return await File(p.join(probeDirectory.path, rightName)).exists();
    } catch (error) {
      throw DataManagementPreflightException('无法检查恢复目标文件名的大小写规则，已取消导入：$error');
    } finally {
      if (probeDirectory != null) {
        try {
          await probeDirectory.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  static Future<(bool, bool)> _restoreTargetDirectoryNameRules(
    String targetDirectory,
  ) async {
    var directory = Directory(targetDirectory);
    while (!await directory.exists()) {
      final parent = directory.parent;
      if (parent.path == directory.path) break;
      directory = parent;
    }

    File? caseProbeFile;
    File? normalizationProbeFile;
    try {
      final probePrefix =
          '.stroom_restore_name_${pid}_${DateTime.now().microsecondsSinceEpoch}_';
      final caseProbeName = '${probePrefix}a';
      caseProbeFile = File(p.join(directory.path, caseProbeName));
      await caseProbeFile.create(exclusive: true);
      final alternateCaseExists = await File(
        p.join(directory.path, '${probePrefix}A'),
      ).exists();

      final normalizationProbeName = '${probePrefix}café';
      normalizationProbeFile = File(
        p.join(directory.path, normalizationProbeName),
      );
      await normalizationProbeFile.create(exclusive: true);
      final alternateNormalizationExists = await File(
        p.join(directory.path, unorm.nfd(normalizationProbeName)),
      ).exists();
      return (alternateCaseExists, alternateNormalizationExists);
    } catch (error) {
      throw DataManagementPreflightException('无法检查恢复目标文件系统的大小写规则，已取消导入：$error');
    } finally {
      if (caseProbeFile != null) {
        try {
          await caseProbeFile.delete();
        } catch (_) {}
      }
      if (normalizationProbeFile != null) {
        try {
          await normalizationProbeFile.delete();
        } catch (_) {}
      }
    }
  }

  /// Prevent restoring attachment files from overwriting files referenced by
  /// categories or task flows the user left untouched.
  @visibleForTesting
  static Future<void> validateAttachmentRestoreTargetsForTest(
    Iterable<String> entries,
    Set<String> protectedKeys,
  ) =>
      _validateAttachmentRestoreTargets(
        BackupSelection.all,
        entries,
        entryFingerprint: (_) => null,
        taskFlowAttachmentKeysToPreserve: protectedKeys,
      );

  static Future<void> _validateAttachmentRestoreTargets(
    BackupSelection selection,
    Iterable<String> archiveEntries, {
    required String? Function(String name) entryFingerprint,
    required Set<String> taskFlowAttachmentKeysToPreserve,
    bool convertedTargets = false,
  }) async {
    if (!(selection.includeMediaFiles)) return;

    final archivedAttachmentKeys = <String>[];
    final sourcePaths = <String>[];
    final normalizedSourcePaths = <String>[];
    for (final rawArchivePath in archiveEntries) {
      var archivePath = rawArchivePath;
      if (!(_isSafeRelativeArchivePath(archivePath))) continue;
      if (archivePath.startsWith('files/')) {
        archivePath = archivePath.substring('files/'.length);
      }
      if (selection.tasks && archivePath.startsWith('task_flow_attachments/')) {
        final relativePath = archivePath.substring(
          'task_flow_attachments/'.length,
        );
        if (_isSafeRelativeArchivePath(relativePath)) {
          archivedAttachmentKeys.add('attachments/$relativePath');
          sourcePaths.add(rawArchivePath);
          normalizedSourcePaths.add(archivePath);
        }
      } else if (selection.chatRecordsAndAttachments &&
          archivePath.startsWith('temp_edited/')) {
        archivedAttachmentKeys.add(
          'attachments/${p.posix.basename(archivePath)}',
        );
        sourcePaths.add(rawArchivePath);
        normalizedSourcePaths.add(archivePath);
      } else if ((convertedTargets || selection.chatRecordsAndAttachments) &&
          archivePath.startsWith('attachments/')) {
        final relativePath = archivePath.substring('attachments/'.length);
        if (_isSafeRelativeArchivePath(relativePath)) {
          archivedAttachmentKeys.add('attachments/$relativePath');
          sourcePaths.add(rawArchivePath);
          normalizedSourcePaths.add(archivePath);
        }
      }
    }
    if (archivedAttachmentKeys.isEmpty) return;

    final appDirectory =
        kIsWeb || WebFileStore.isTestMode ? null : await AppStorage.directory;

    final protectedKeys = <String>{...taskFlowAttachmentKeysToPreserve};
    if (selection.tasks && !selection.chatRecordsAndAttachments) {
      final chatAttachmentKeys = await _collectChatAttachmentKeysStrict();
      if (chatAttachmentKeys == null) {
        throw const DataManagementPreflightException(
          '无法安全检查未选中的聊天附件，已取消任务数据导入以保护现有数据。',
        );
      }
      protectedKeys.addAll(chatAttachmentKeys);
    }

    final index = _AttachmentPathIndex();
    final keys = <String, Set<String>>{};
    List<String> components(String path) {
      final parts =
          (appDirectory == null ? _webAttachmentComparablePath(path) : path)
              .split('/');
      for (final part in parts) {
        keys.putIfAbsent(
            part,
            () => appDirectory == null
                ? {part}
                : {
                    unorm.nfc(part),
                    _caseInsensitiveRestorePath(part),
                    _expandedCaseInsensitiveRestorePath(part),
                    if (Platform.isWindows ||
                        restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                            true)
                      _windowsNormalizedCaseInsensitiveRestorePath(part),
                  });
      }
      return parts;
    }

    for (var j = 0; j < archivedAttachmentKeys.length; j++) {
      final parts = components(archivedAttachmentKeys[j]);
      for (final i in index.overlaps(keys, parts)) {
        if (appDirectory == null ||
            await _attachmentTargetPathsOverlap(
              archivedAttachmentKeys[i],
              archivedAttachmentKeys[j],
              appDirectory: appDirectory,
            )) {
          final destination = archivedAttachmentKeys[i];
          final taskAlias = 'task_flow_attachments/'
              '${destination.substring('attachments/'.length)}';
          final isSharedTaskAttachment =
              destination == archivedAttachmentKeys[j] &&
                  ((normalizedSourcePaths[i] == destination &&
                          normalizedSourcePaths[j] == taskAlias) ||
                      (normalizedSourcePaths[j] == destination &&
                          normalizedSourcePaths[i] == taskAlias));
          if (isSharedTaskAttachment) {
            final fingerprint = entryFingerprint(sourcePaths[i]);
            if (fingerprint != null &&
                fingerprint == entryFingerprint(sourcePaths[j])) {
              continue;
            }
          }
          throw const DataManagementPreflightException(
            '备份中的附件路径在当前设备上重名。为避免覆盖文件，已取消导入。',
          );
        }
      }
      index.add(keys, parts, j);
    }

    for (final protectedKey in protectedKeys) {
      for (final i in index.overlaps(keys, components(protectedKey))) {
        if (appDirectory == null ||
            await _attachmentTargetPathsOverlap(
              archivedAttachmentKeys[i],
              protectedKey,
              appDirectory: appDirectory,
            )) {
          throw const DataManagementPreflightException(
            '备份中的附件与本机未选中的聊天或任务附件路径重名。为保护未选中的数据，已取消导入。',
          );
        }
      }
    }
  }

  static String _webAttachmentComparablePath(String path) {
    var result = path;
    if (restorePathsNormalizationInsensitiveForTesting == true) {
      result = unorm.nfc(result);
    }
    if (restorePathsWindowsNameNormalizationInsensitiveForTesting == true) {
      result = _windowsNormalizedRestorePath(result);
    }
    if (restorePathsCaseInsensitiveForTesting == true) {
      result = _caseInsensitiveRestorePath(result);
    }
    if (restorePathsCaseExpansionInsensitiveForTesting == true) {
      result = _expandedCaseInsensitiveRestorePath(result);
    }
    return result;
  }

  static Future<bool> _attachmentTargetPathsOverlap(
    String left,
    String right, {
    required String appDirectory,
  }) async {
    const attachmentPrefix = 'attachments/';
    if (!left.startsWith(attachmentPrefix) ||
        !right.startsWith(attachmentPrefix)) {
      return false;
    }
    final leftParts = left.substring(attachmentPrefix.length).split('/');
    final rightParts = right.substring(attachmentPrefix.length).split('/');
    final sharedLength = leftParts.length < rightParts.length
        ? leftParts.length
        : rightParts.length;
    for (var i = 0; i < sharedLength; i++) {
      final leftPart = leftParts[i];
      final rightPart = rightParts[i];
      if (leftPart == rightPart) continue;
      final normalizationEquivalent =
          unorm.nfc(leftPart) == unorm.nfc(rightPart);
      final caseEquivalent = _caseInsensitiveRestorePath(leftPart) ==
          _caseInsensitiveRestorePath(rightPart);
      final expandedEquivalent =
          _expandedCaseInsensitiveRestorePath(leftPart) ==
              _expandedCaseInsensitiveRestorePath(rightPart);
      final windowsEquivalent = (Platform.isWindows ||
              restorePathsWindowsNameNormalizationInsensitiveForTesting ==
                  true) &&
          _windowsNormalizedCaseInsensitiveRestorePath(leftPart) ==
              _windowsNormalizedCaseInsensitiveRestorePath(rightPart);
      if (!normalizationEquivalent &&
          !caseEquivalent &&
          !expandedEquivalent &&
          !windowsEquivalent) {
        return false;
      }
      final parentDirectory = p.joinAll([
        appDirectory,
        'attachments',
        ...leftParts.take(i),
      ]);
      if (!(await _restoreTargetNamesAreEquivalent(
        parentDirectory,
        leftPart,
        rightPart,
      ))) {
        return false;
      }
    }
    return true;
  }

  /// Keep the existing cookie snapshot until all other selected data has been
  /// restored, so an earlier failure leaves the destination's cookies intact.
  static Future<void> _prepareSelectedFilesForRestore(
    BackupSelection selection, {
    required Set<String> taskFlowAttachmentKeys,
    required Set<String> taskFilesToReplace,
    required Set<String> completeFileInventories,
    bool deferAnkiMigrationMarkerInvalidation = false,
    bool deferAnkiSyncIndexClear = false,
  }) async {
    if (await _deleteSelectedFiles(
      selection,
      taskFlowAttachmentKeys: taskFlowAttachmentKeys,
      preserveBrowserCookieSnapshot: selection.browserCookies,
      taskFilesToReplace: taskFilesToReplace,
      completeFileInventories: completeFileInventories,
      invalidateAnkiMigrationMarker: !deferAnkiMigrationMarkerInvalidation,
      clearAnkiSyncIndexes: !deferAnkiSyncIndexClear,
    )) {
      throw Exception('部分数据文件删除失败，请重启应用后重试');
    }
  }

  static Future<List<({String subDir, String fileName, Uint8List bytes})>>
      _convertLegacyArchiveEntries(
    _RestoreMetadata metadata,
    List<({String subDir, String fileName, Uint8List bytes})> entries,
  ) async {
    final dbData = metadata.dbData ?? const <String, dynamic>{};
    const schemas =
        <({String root, String table, String foldersTable, String extension})>[
      (
        root: 'pictures',
        table: 'image_records',
        foldersTable: ManifestTables.imageFolders,
        extension: 'jpg',
      ),
      (
        root: 'videos',
        table: 'video_records',
        foldersTable: ManifestTables.videoFolders,
        extension: 'mp4',
      ),
      (
        root: 'texts',
        table: 'text_records',
        foldersTable: ManifestTables.textFolders,
        extension: 'txt',
      ),
      (
        root: 'tts_audio',
        table: 'audio_records',
        foldersTable: ManifestTables.audioFolders,
        extension: 'wav',
      ),
    ];
    final consumed = <String>{};
    final converted = <({String subDir, String fileName, Uint8List bytes})>[];
    final referenceMappings = <DirectoryReferenceMapping>[];
    final sharedFileTargets = <String>{};
    final sharedUnindexedSourceTargets = <String>{};
    final sharedFolderTargets = <String>{};
    for (final schema in schemas) {
      if (!_legacyRestoreSchemaSelected(
          metadata.restoreSelection, schema.root)) {
        continue;
      }
      final records = dbData[schema.table];
      final recordList = records is List ? records : const <dynamic>[];
      final sourceFolders = _legacyRestoreFolders(
        dbData,
        schema.foldersTable,
      );
      final byPath = {
        for (final entry in entries)
          if (entry.subDir == schema.root) entry.fileName: entry,
      };
      final companions = schema.root == 'tts_audio'
          ? _legacyAudioCompanions(byPath.keys)
          : const <String, List<String>>{};
      final files = <LegacyDirectoryFile>[];
      for (final raw in recordList.whereType<Map>()) {
        final hash = raw['hash'];
        if (hash is! String || hash.isEmpty) continue;
        final format =
            raw['format'] is String && (raw['format'] as String).isNotEmpty
                ? raw['format'] as String
                : schema.extension;
        final directoryRecordPath =
            raw['directoryPath'] ?? raw['directory_path'];
        final oldName = directoryRecordPath is String
            ? directoryRecordPath
            : schema.root == 'texts'
                ? '$hash.txt'
                : '$hash.$format';
        final entry = byPath[oldName];
        if (entry == null) continue;
        final companionName = schema.root == 'tts_audio'
            ? directoryRecordPath is String
                ? _legacyAudioCompanionName(oldName, companions)
                : byPath.containsKey('$hash.txt')
                    ? '$hash.txt'
                    : null
            : null;
        final companion = companionName == null ? null : byPath[companionName];
        final id = raw['id'] is String && (raw['id'] as String).isNotEmpty
            ? raw['id'] as String
            : '$hash-${files.length}';
        final name = raw['name'] is String && (raw['name'] as String).isNotEmpty
            ? raw['name'] as String
            : hash;
        files.add(
          LegacyDirectoryFile(
            id: id,
            folder: raw['folder'] is String ? raw['folder'] as String : '',
            fileName: schema.root == 'texts'
                ? '$name.${format == 'srt' || format == 'vtt' ? format : 'txt'}'
                : '$name.$format',
            legacyStoragePath: '${schema.root}/$oldName',
            bytes: entry.bytes,
            companionLegacyStoragePath:
                companionName == null ? null : '${schema.root}/$companionName',
            companionBytes: companion?.bytes ??
                (schema.root == 'tts_audio' &&
                        _legacyAudioSourceText(raw) != null
                    ? Uint8List.fromList(
                        utf8.encode(_legacyAudioSourceText(raw)!),
                      )
                    : null),
          ),
        );
        consumed.add('${schema.root}/$oldName');
        if (directoryRecordPath is! String) {
          for (final preview in DirectoryMigrationPlan.legacyPreviews(
            schema.root,
            hash,
          )) {
            consumed.add('${schema.root}/$preview');
          }
        }
        if (companion != null) consumed.add('${schema.root}/$companionName');
      }
      for (final entry in entries.where(
        (item) =>
            item.subDir == schema.root &&
            !consumed.contains('${schema.root}/${item.fileName}'),
      )) {
        files.add(
          LegacyDirectoryFile(
            id: 'unindexed:${entry.fileName}',
            folder: p.posix.dirname(entry.fileName) == '.'
                ? ''
                : p.posix.dirname(entry.fileName),
            fileName: p.posix.basename(entry.fileName),
            legacyStoragePath: '${schema.root}/${entry.fileName}',
            isUnindexed: true,
            bytes: entry.bytes,
          ),
        );
      }
      if (files.isEmpty && sourceFolders.isEmpty) continue;
      final plan = DirectoryMigrationPlan.build(
        root: schema.root,
        files: files,
        folders: sourceFolders,
        reservedFileTargets:
            DirectoryMode.unified ? sharedFileTargets : const [],
        reservedFolderTargets:
            DirectoryMode.unified ? sharedFolderTargets : const [],
      );
      if (DirectoryMode.unified) {
        _validateUnindexedLegacyTargets(
          plan,
          reservedUnindexedSourceTargets: sharedUnindexedSourceTargets,
        );
      }
      referenceMappings.addAll(plan.referenceMappings);
      if (metadata.dbData != null) {
        metadata.dbData![schema.foldersTable] = plan.folders.toList();
      }
      for (final planned in plan.files) {
        if (DirectoryMode.unified) {
          sharedFileTargets.add(planned.path);
          if (planned.source.isUnindexed) {
            sharedUnindexedSourceTargets.add(
              _unindexedLegacySourceTarget(plan, planned),
            );
          }
          if (planned.companionPath != null) {
            sharedFileTargets.add(planned.companionPath!);
          }
        }
        converted.add((
          subDir: schema.root,
          fileName: planned.path,
          bytes: planned.source.bytes,
        ));
        if (planned.companionPath != null &&
            planned.source.companionBytes != null) {
          converted.add((
            subDir: schema.root,
            fileName: planned.companionPath!,
            bytes: planned.source.companionBytes!,
          ));
        }
        consumed.add(planned.source.legacyStoragePath);
      }
      if (DirectoryMode.unified) sharedFolderTargets.addAll(plan.folders);
    }
    final attachmentEntries =
        entries.where((entry) => entry.subDir == 'attachments').toList();
    if (attachmentEntries.isNotEmpty) {
      final preferredNames = _legacyAttachmentNames(metadata);
      final seenStagedPaths = <String>{};
      final uniqueAttachmentEntries = attachmentEntries
          .where((entry) => seenStagedPaths.add(entry.fileName))
          .toList();

      final attachmentPlan = DirectoryMigrationPlan.build(
        root: 'attachments',
        reservedFileTargets: preferredNames.keys.where(
          (path) =>
              !seenStagedPaths.contains(path) &&
              DirectoryStore.isValidPath(path),
        ),
        files: [
          for (final entry in uniqueAttachmentEntries)
            LegacyDirectoryFile(
              id: entry.fileName,
              folder: p.posix.dirname(entry.fileName) == '.'
                  ? ''
                  : p.posix.dirname(entry.fileName),
              fileName: preferredNames[entry.fileName] == null
                  ? p.posix.basename(entry.fileName)
                  : p.posix.basename(preferredNames[entry.fileName]!),
              legacyStoragePath: 'attachments/${entry.fileName}',
              legacyAliases: entry.fileName.contains('/')
                  ? const []
                  : ['temp_edited/${entry.fileName}'],
              bytes: entry.bytes,
            ),
        ],
      );
      referenceMappings.addAll(attachmentPlan.referenceMappings);
      final targets = {
        for (final file in attachmentPlan.files)
          file.source.legacyStoragePath.substring('attachments/'.length): file,
      };
      for (final entry in uniqueAttachmentEntries) {
        final file = targets[entry.fileName]!;
        converted.add((
          subDir: 'attachments',
          fileName: file.path,
          bytes: file.source.bytes,
        ));
        consumed.add('attachments/${entry.fileName}');
      }
    }
    converted.addAll(
      entries.where(
        (entry) => !((entry.subDir == 'attachments' &&
                consumed.contains('attachments/${entry.fileName}')) ||
            schemas.any(
              (schema) =>
                  schema.root == entry.subDir &&
                  consumed.contains('${schema.root}/${entry.fileName}'),
            )),
      ),
    );
    if (referenceMappings.isNotEmpty) {
      final references = _legacyTaskReferences(referenceMappings);
      for (var index = 0; index < converted.length; index++) {
        final entry = converted[index];
        final kind = switch ('${entry.subDir}/${entry.fileName}') {
          'synthesis/tasks.json' => 'synthesis',
          'background/tasks.json' => 'background',
          'catcatch/tasks.json' => 'catcatch',
          'task_flows/flows.json' => 'flow',
          'task_flows/executions.json' => 'execution',
          _ => null,
        };
        if (kind == null) continue;
        final decoded = jsonDecode(utf8.decode(entry.bytes));
        if (decoded is! List) continue;
        _remapLegacyTasks(decoded, kind, references);
        converted[index] = (
          subDir: entry.subDir,
          fileName: entry.fileName,
          bytes: Uint8List.fromList(utf8.encode(jsonEncode(decoded))),
        );
      }
      _rewriteLegacyAttachments(metadata, referenceMappings);
    }
    return converted;
  }

  /// Unified libraries share one physical namespace. Per-library legacy
  /// conversion plans cannot see each other's allocations, so reject an
  /// ambiguous cross-library target before the restore clears selected data.
  /// Same-library replacement remains intentional and is handled by the
  /// regular restore/rollback path.
  static Future<void> _validateLegacySharedNamespaceTargets(
    Iterable<({String subDir, String fileName})> entries,
    Iterable<({String root, String path})> folders,
    BackupSelection selection,
    Set<String> completeFileInventories,
  ) async {
    if (!DirectoryMode.unified || !selection.includeMediaFiles) return;
    final targets = _legacyRestoreTargetKeys(entries);
    final sharedTargetKeys =
        targets.keys.where((target) => target.startsWith('files/')).toSet();
    final sharedFolderKeys = {
      for (final folder in folders)
        if (DirectoryMode.canonicalRoot(folder.root) == 'files')
          'files/${directoryPathKey(unorm.nfc(folder.path))}',
    };
    if (sharedTargetKeys.isEmpty && sharedFolderKeys.isEmpty) return;
    final targetPrefixes = <String>{
      for (final target in sharedTargetKeys)
        ..._legacyRestorePathPrefixes(target),
    };
    final folderPrefixes = <String>{
      for (final target in sharedFolderKeys)
        ..._legacyRestorePathPrefixes(target),
    };
    if (sharedFolderKeys.any(
      (folder) => _legacyRestorePathPrefixes(folder).any(
        sharedTargetKeys.contains,
      ),
    )) {
      throw const DataManagementPreflightException(
        '旧版备份中的媒体文件与文件夹目标冲突，已取消导入。',
      );
    }
    bool targetIsAncestorOrSelf(String path) =>
        _legacyRestorePathPrefixes(path).any(sharedTargetKeys.contains);

    late final DirectoryStore store;
    final DirectorySnapshot live;
    try {
      store = await DirectoryMode.store('files');
      live = await (debugLegacyRestoreSnapshotForTesting?.call() ??
          store.scanSnapshot());
    } catch (error) {
      throw StartupDataValidationUnavailable.storage(error);
    }
    final audioPaths = await _unifiedAudioPathsFor(store, live.files.keys);
    for (final path in live.files.keys) {
      final selected = _unifiedSelectionIncludesPath(path, selection,
              audioPaths: audioPaths) ||
          (completeFileInventories.contains(
                _unifiedUnknownFilesArchivePrefix,
              ) &&
              !_unifiedPathIsKnownType(path, audioPaths: audioPaths));
      final livePath = 'files/${directoryPathKey(unorm.nfc(path))}';
      if (!selected &&
          (targetIsAncestorOrSelf(livePath) ||
              targetPrefixes.contains(livePath) ||
              folderPrefixes.contains(livePath))) {
        throw const DataManagementPreflightException(
          '旧版备份目标与未选择的媒体文件冲突，已取消导入。',
        );
      }
    }
    for (final folder in live.folders) {
      final liveFolder = 'files/${directoryPathKey(unorm.nfc(folder))}';
      if (targetIsAncestorOrSelf(liveFolder)) {
        throw const DataManagementPreflightException(
          '旧版备份目标与媒体文件夹冲突，已取消导入。',
        );
      }
    }
  }

  static bool _isLegacySharedMediaRoot(String root) =>
      const {'pictures', 'videos', 'texts', 'tts_audio'}.contains(root);

  static bool _legacyRestoreSchemaSelected(
          BackupSelection selection, String root) =>
      selection.includeMediaFiles &&
      switch (root) {
        'pictures' => selection.pictures,
        'videos' => selection.videos,
        'texts' => selection.texts,
        'tts_audio' => selection.audio,
        _ => false,
      };

  static List<String> _legacyRestoreFolders(
    Map<String, dynamic> dbData,
    String folderTable,
  ) {
    final typeFolders = dbData[folderTable];
    final legacyFolders = dbData['folders'];
    final values = typeFolders is List && typeFolders.isNotEmpty
        ? typeFolders
        : legacyFolders;
    return values is List ? values.whereType<String>().toList() : const [];
  }

  static Iterable<String> _legacyRestoreCollisionEntryNames(
    Iterable<String> entries,
  ) sync* {
    for (final entry in entries) {
      final root = entry.split('/').first;
      if (!DirectoryMode.unified || !_isLegacySharedMediaRoot(root)) {
        yield entry;
      }
    }
  }

  static Iterable<({String root, String path})> _legacyRestoreFolderTargets(
    _RestoreMetadata metadata,
    BackupSelection selection,
  ) sync* {
    for (final entry
        in _restoreFolderDestinations(metadata, selection).entries) {
      final root = DirectoryMode.canonicalRoot(entry.key);
      if (root != 'files') continue;
      for (final path in entry.value) {
        yield (root: root, path: path);
      }
    }
  }

  @visibleForTesting
  static void validateLegacyRestoreTargetsForTesting(
    Iterable<({String subDir, String fileName})> entries,
  ) {
    _legacyRestoreTargetKeys(entries);
  }

  @visibleForTesting
  static Future<void> validateLegacySharedNamespaceTargetsForTesting(
    Iterable<({String subDir, String fileName})> entries,
    BackupSelection selection,
  ) =>
      _validateLegacySharedNamespaceTargets(
        entries,
        const [],
        selection,
        const {},
      );

  static Map<String, String> _legacyRestoreTargetKeys(
    Iterable<({String subDir, String fileName})> entries,
  ) {
    final targets = <String, String>{};
    final targetPrefixes = <String>{};
    for (final entry in entries) {
      final root = DirectoryMode.canonicalRoot(entry.subDir);
      final key = '$root/${directoryPathKey(unorm.nfc(entry.fileName))}';
      if (_legacyRestorePathPrefixes(key).any(targets.containsKey) ||
          targetPrefixes.contains(key)) {
        throw const DataManagementPreflightException(
          '旧版备份中的媒体文件目标路径冲突，已取消导入。',
        );
      }
      targets[key] = '${entry.subDir}/${entry.fileName}';
      targetPrefixes.addAll(_legacyRestorePathPrefixes(key));
    }
    return targets;
  }

  static void _validateUnindexedLegacyTargets(
    DirectoryMigrationPlan plan, {
    required Iterable<String> reservedUnindexedSourceTargets,
  }) {
    // Keep rejecting path aliases between unindexed files, where no record
    // mapping can disambiguate the sources. The planner may safely allocate
    // an unindexed file away from an indexed target before this check.
    final targets = <({String subDir, String fileName})>[
      for (final path in reservedUnindexedSourceTargets)
        (subDir: 'files', fileName: path),
      for (final planned in plan.files)
        if (planned.source.isUnindexed)
          (
            subDir: 'files',
            fileName: _unindexedLegacySourceTarget(plan, planned),
          ),
    ];
    _legacyRestoreTargetKeys(targets);
  }

  static String _unindexedLegacySourceTarget(
    DirectoryMigrationPlan plan,
    PlannedDirectoryFile planned,
  ) {
    final parent =
        plan.folderTargets[planned.source.folder] ?? planned.source.folder;
    return parent.isEmpty
        ? planned.source.fileName
        : '$parent/${planned.source.fileName}';
  }

  static Iterable<String> _legacyRestorePathPrefixes(String path) sync* {
    var end = path.indexOf('/');
    while (end >= 0) {
      yield path.substring(0, end);
      end = path.indexOf('/', end + 1);
    }
    yield path;
  }

  static TaskReferences _legacyTaskReferences(
    List<DirectoryReferenceMapping> mappings,
  ) =>
      TaskReferences.indexed([
        for (final mapping in mappings)
          TaskReferences(
            mapping.root,
            mapping.from,
            mapping.to,
            attachmentSource: mapping.attachmentSource,
            isFolder: mapping.isFolder,
            isRecordId: mapping.isRecordId,
            destinationRoot: DirectoryMode.canonicalRoot(
              mapping.destinationRoot ?? mapping.root,
            ),
          ),
      ]);

  static void _remapLegacyTasks(
    List rows,
    String kind,
    TaskReferences references,
  ) {
    // TaskReferences works on storage keys. Keep portable fields marked until
    // the normal restore pass resolves them against the destination device.
    final portable = <(Map, String)>[];
    void unpack(Object? value) {
      if (value is List) {
        value.forEach(unpack);
      } else if (value is Map) {
        for (final key in value.keys) {
          final child = value[key];
          if (child is String && child.startsWith(_portableAppDataPathPrefix)) {
            portable.add((value, key as String));
            value[key] = child.substring(_portableAppDataPathPrefix.length);
          } else {
            unpack(child);
          }
        }
      }
    }

    unpack(rows);
    for (final row in rows.whereType<Map>()) {
      switch (kind) {
        case 'synthesis':
          references.synthesis(row);
        case 'background':
          references.background(row);
        case 'catcatch':
          references.catcatch(row);
        case 'flow':
          references.flow(row);
        case 'execution':
          references.execution(row);
      }
    }
    for (final (map, key) in portable) {
      map[key] = '$_portableAppDataPathPrefix${map[key]}';
    }
  }

  static String _legacyAttachmentKey(String path) {
    final normalized = path.replaceAll('\\', '/');
    if (normalized.startsWith('attachments/')) return normalized;
    // Legacy edited files are archived by basename, even for nested aliases.
    if (normalized.startsWith('temp_edited/')) {
      return 'temp_edited/${p.posix.basename(normalized)}';
    }
    final index = normalized.lastIndexOf('/attachments/');
    return index >= 0
        ? normalized.substring(index + 1)
        : 'attachments/$normalized';
  }

  static Map<String, String?> _legacyAttachmentNames(
      _RestoreMetadata metadata) {
    final preferredNames = <String, String?>{};
    for (final prefs in [metadata.chatPrefs, metadata.v1Prefs]) {
      final raw = prefs?['conversations'];
      if (raw is! String) continue;
      final conversations = jsonDecode(raw);
      if (conversations is! List) continue;
      void collect(Object? rawItems) {
        if (rawItems is! List) return;
        for (final rawItem in rawItems.whereType<Map>()) {
          final name = rawItem['fileName'];
          // A nameless reference still reserves its missing source path.
          for (final key in ['storagePath', 'thumbnailPath']) {
            final path = rawItem[key];
            if (path is! String) continue;
            final canonical = _legacyAttachmentKey(path);
            final relative = canonical.startsWith('temp_edited/')
                ? p.posix.basename(canonical)
                : canonical.substring('attachments/'.length);
            preferredNames[relative] ??=
                name is String && name.isNotEmpty ? name : null;
          }
        }
      }

      for (final conversation in conversations.whereType<Map>()) {
        collect(conversation['draftAttachments']);
        for (final message in (conversation['messages'] as List? ?? const [])
            .whereType<Map>()) {
          collect(message['attachments']);
        }
      }
    }
    return preferredNames;
  }

  // Always look up the original name once. One attachment's new visible
  // filename may itself be another attachment's legacy storage name.
  static void _rewriteLegacyAttachments(
    _RestoreMetadata metadata,
    List<DirectoryReferenceMapping> mappings,
  ) {
    final targets = <String, String>{};
    for (final mapping in mappings) {
      if (mapping.root != 'attachments') continue;
      final key = mapping.attachmentSource == AttachmentSource.legacyEdit
          ? mapping.from
          : 'attachments/${mapping.from}';
      targets.putIfAbsent(key, () => mapping.to);
    }
    if (targets.isEmpty) return;
    void rewrite(Object? items) {
      if (items is! List) return;
      for (final item in items.whereType<Map>()) {
        for (final key in ['storagePath', 'thumbnailPath']) {
          final path = item[key];
          if (path is! String) continue;
          final target = targets[_legacyAttachmentKey(path)];
          if (target != null) item[key] = 'attachments/$target';
        }
      }
    }

    for (final prefs in [metadata.chatPrefs, metadata.v1Prefs]) {
      if (prefs == null || prefs['conversations'] is! String) continue;
      final decoded = jsonDecode(prefs['conversations'] as String);
      if (decoded is! List) continue;
      for (final conversation in decoded.whereType<Map>()) {
        rewrite(conversation['draftAttachments']);
        for (final message in (conversation['messages'] as List? ?? const [])
            .whereType<Map>()) {
          rewrite(message['attachments']);
        }
      }
      prefs['conversations'] = jsonEncode(decoded);
    }
  }

  /// Converts staged restore payloads using lazy file reads. Only the JSON
  /// reference file being rewritten and one payload being copied are resident
  /// in memory at a time.
  static Future<
      List<
          ({
            String subDir,
            String fileName,
            Future<Uint8List> Function() loadBytes
          })>> _convertLegacyArchiveStagedFiles(
    _RestoreMetadata metadata,
    List<({String subDir, String fileName, String path})> entries,
  ) async {
    final dbData = metadata.dbData ?? const <String, dynamic>{};
    const schemas =
        <({String root, String table, String foldersTable, String extension})>[
      (
        root: 'pictures',
        table: 'image_records',
        foldersTable: ManifestTables.imageFolders,
        extension: 'jpg',
      ),
      (
        root: 'videos',
        table: 'video_records',
        foldersTable: ManifestTables.videoFolders,
        extension: 'mp4',
      ),
      (
        root: 'texts',
        table: 'text_records',
        foldersTable: ManifestTables.textFolders,
        extension: 'txt',
      ),
      (
        root: 'tts_audio',
        table: 'audio_records',
        foldersTable: ManifestTables.audioFolders,
        extension: 'wav',
      ),
    ];
    final consumed = <String>{};
    final converted = <({
      String subDir,
      String fileName,
      Future<Uint8List> Function() loadBytes,
    })>[];
    final mappings = <DirectoryReferenceMapping>[];
    final sharedFileTargets = <String>{};
    final sharedUnindexedSourceTargets = <String>{};
    final sharedFolderTargets = <String>{};
    Future<Uint8List> loadPath(String path) async => File(path).readAsBytes();

    for (final schema in schemas) {
      if (!_legacyRestoreSchemaSelected(
          metadata.restoreSelection, schema.root)) {
        continue;
      }
      final rawRecords = dbData[schema.table];
      final recordList = rawRecords is List ? rawRecords : const <dynamic>[];
      final sourceFolders = _legacyRestoreFolders(
        dbData,
        schema.foldersTable,
      );
      final byPath = {
        for (final entry in entries)
          if (entry.subDir == schema.root) entry.fileName: entry,
      };
      final companions = schema.root == 'tts_audio'
          ? _legacyAudioCompanions(byPath.keys)
          : const <String, List<String>>{};
      final files = <LegacyDirectoryFile>[];
      for (final raw in recordList.whereType<Map>()) {
        final rawHash = raw['hash'];
        if (rawHash is! String || rawHash.isEmpty) continue;
        final format =
            raw['format'] is String && (raw['format'] as String).isNotEmpty
                ? raw['format'] as String
                : schema.extension;
        final directoryRecordPath =
            raw['directoryPath'] ?? raw['directory_path'];
        final sourceName = directoryRecordPath is String
            ? directoryRecordPath
            : schema.root == 'texts'
                ? '$rawHash.txt'
                : '$rawHash.$format';
        final source = byPath[sourceName];
        if (source == null) continue;
        final companionName = schema.root == 'tts_audio'
            ? directoryRecordPath is String
                ? _legacyAudioCompanionName(sourceName, companions)
                : byPath.containsKey('$rawHash.txt')
                    ? '$rawHash.txt'
                    : null
            : null;
        final companion = companionName == null ? null : byPath[companionName];
        final name = raw['name'] is String && (raw['name'] as String).isNotEmpty
            ? raw['name'] as String
            : rawHash;
        final path = source.path;
        final sourceText =
            schema.root == 'tts_audio' ? _legacyAudioSourceText(raw) : null;
        final sourceTextBytes = sourceText == null
            ? null
            : Uint8List.fromList(utf8.encode(sourceText));
        final companionByteLength = companion == null
            ? sourceTextBytes?.length ?? 0
            : await File(companion.path).length();
        files.add(
          LegacyDirectoryFile(
            id: raw['id'] is String ? raw['id'] as String : rawHash,
            folder: raw['folder'] is String ? raw['folder'] as String : '',
            fileName: schema.root == 'texts'
                ? '$name.${format == 'srt' || format == 'vtt' ? format : 'txt'}'
                : '$name.$format',
            legacyStoragePath: '${schema.root}/$sourceName',
            loadBytes: () => loadPath(path),
            companionLegacyStoragePath:
                companionName == null ? null : '${schema.root}/$companionName',
            companionAvailable: companion != null || sourceTextBytes != null,
            companionByteLength: companionByteLength,
            loadCompanionBytes: companion != null
                ? () => loadPath(companion.path)
                : sourceTextBytes != null
                    ? () async => sourceTextBytes
                    : null,
          ),
        );
        consumed.add('${schema.root}/$sourceName');
        if (directoryRecordPath is! String) {
          for (final preview in DirectoryMigrationPlan.legacyPreviews(
            schema.root,
            rawHash,
          )) {
            consumed.add('${schema.root}/$preview');
          }
        }
        if (companion != null) consumed.add('${schema.root}/$companionName');
      }
      for (final source in entries.where(
        (item) =>
            item.subDir == schema.root &&
            !consumed.contains('${schema.root}/${item.fileName}'),
      )) {
        final path = source.path;
        files.add(
          LegacyDirectoryFile(
            id: 'unindexed:${source.fileName}',
            folder: p.posix.dirname(source.fileName) == '.'
                ? ''
                : p.posix.dirname(source.fileName),
            fileName: p.posix.basename(source.fileName),
            legacyStoragePath: '${schema.root}/${source.fileName}',
            isUnindexed: true,
            loadBytes: () => loadPath(path),
          ),
        );
      }
      if (files.isEmpty && sourceFolders.isEmpty) continue;
      final plan = DirectoryMigrationPlan.build(
        root: schema.root,
        files: files,
        folders: sourceFolders,
        reservedFileTargets:
            DirectoryMode.unified ? sharedFileTargets : const [],
        reservedFolderTargets:
            DirectoryMode.unified ? sharedFolderTargets : const [],
      );
      if (DirectoryMode.unified) {
        _validateUnindexedLegacyTargets(
          plan,
          reservedUnindexedSourceTargets: sharedUnindexedSourceTargets,
        );
      }
      mappings.addAll(plan.referenceMappings);
      if (metadata.dbData != null) {
        metadata.dbData![schema.foldersTable] = plan.folders.toList();
      }
      for (final file in plan.files) {
        if (DirectoryMode.unified) {
          sharedFileTargets.add(file.path);
          if (file.source.isUnindexed) {
            sharedUnindexedSourceTargets.add(
              _unindexedLegacySourceTarget(plan, file),
            );
          }
          if (file.companionPath != null) {
            sharedFileTargets.add(file.companionPath!);
          }
        }
        converted.add((
          subDir: schema.root,
          fileName: file.path,
          loadBytes: file.source.readBytes,
        ));
        if (file.companionPath != null) {
          converted.add((
            subDir: schema.root,
            fileName: file.companionPath!,
            loadBytes: () async =>
                await file.source.readCompanionBytes() ?? Uint8List(0),
          ));
        }
        consumed.add(file.source.legacyStoragePath);
      }
      if (DirectoryMode.unified) sharedFolderTargets.addAll(plan.folders);
    }

    final attachmentSources = entries
        .where((entry) =>
            entry.subDir == 'attachments' ||
            entry.subDir == 'task_flow_attachments')
        .toList();
    if (attachmentSources.isNotEmpty) {
      final preferredNames = _legacyAttachmentNames(metadata);
      final stagedAttachmentPaths = <String>{};
      final uniqueAttachmentSources = attachmentSources.where((entry) {
        // Direct and task-flow aliases can stage to the same path. The restore
        // preflight verifies their bytes; collapse only sources that share the
        // exact staged path. Distinct files with a shared display name must
        // reach DirectoryMigrationPlan so it can allocate separate names.
        if (!stagedAttachmentPaths.add(entry.path)) {
          consumed.add('${entry.subDir}/${entry.fileName}');
          return false;
        }
        return true;
      }).toList();
      final present = {
        for (final entry in uniqueAttachmentSources) entry.fileName
      };
      final plan = DirectoryMigrationPlan.build(
        root: 'attachments',
        reservedFileTargets: preferredNames.keys.where(
          (path) => !present.contains(path) && DirectoryStore.isValidPath(path),
        ),
        files: [
          for (final entry in uniqueAttachmentSources)
            LegacyDirectoryFile(
              id: '${entry.subDir}/${entry.fileName}',
              folder: p.posix.dirname(entry.fileName) == '.'
                  ? ''
                  : p.posix.dirname(entry.fileName),
              fileName: p.posix.basename(
                preferredNames[entry.fileName] ?? entry.fileName,
              ),
              legacyStoragePath: '${entry.subDir}/${entry.fileName}',
              legacyAliases: entry.fileName.contains('/')
                  ? const []
                  : ['temp_edited/${entry.fileName}'],
              loadBytes: () => loadPath(entry.path),
            ),
        ],
      );
      mappings.addAll(plan.referenceMappings);
      for (final file in plan.files) {
        converted.add((
          subDir: 'attachments',
          fileName: file.path,
          loadBytes: file.source.readBytes,
        ));
        consumed.add(file.source.legacyStoragePath);
      }
      consumed.addAll(
        attachmentSources.map((entry) => '${entry.subDir}/${entry.fileName}'),
      );
    }
    converted.addAll([
      for (final entry in entries)
        if (!(((entry.subDir == 'attachments' ||
                    entry.subDir == 'task_flow_attachments') &&
                consumed.contains('${entry.subDir}/${entry.fileName}')) ||
            schemas.any(
              (schema) =>
                  schema.root == entry.subDir &&
                  consumed.contains('${schema.root}/${entry.fileName}'),
            )))
          (
            subDir: entry.subDir,
            fileName: entry.fileName,
            loadBytes: () => loadPath(entry.path),
          ),
    ]);

    if (mappings.isNotEmpty) {
      final references = _legacyTaskReferences(mappings);
      for (var index = 0; index < converted.length; index++) {
        final entry = converted[index];
        final kind = switch ('${entry.subDir}/${entry.fileName}') {
          'synthesis/tasks.json' => 'synthesis',
          'background/tasks.json' => 'background',
          'catcatch/tasks.json' => 'catcatch',
          'task_flows/flows.json' => 'flow',
          'task_flows/executions.json' => 'execution',
          _ => null,
        };
        if (kind == null) continue;
        final decoded = jsonDecode(utf8.decode(await entry.loadBytes()));
        if (decoded is! List) continue;
        _remapLegacyTasks(decoded, kind, references);
        final rewritten = Uint8List.fromList(utf8.encode(jsonEncode(decoded)));
        converted[index] = (
          subDir: entry.subDir,
          fileName: entry.fileName,
          loadBytes: () async => rewritten,
        );
      }
      _rewriteLegacyAttachments(metadata, mappings);
    }
    return converted;
  }

  static const _directoryRestoreRoots = {
    'pictures',
    'videos',
    'texts',
    'tts_audio',
    'attachments',
    'files',
  };

  static Future<void> _publishRestoredEntry(
    String subDir,
    String fileName,
    Uint8List bytes,
  ) async {
    if (!_directoryRestoreRoots.contains(subDir)) {
      await writeBackupFile(subDir, fileName, bytes);
      return;
    }
    if (!(DirectoryStore.isValidPath(fileName))) {
      throw ArgumentError.value(fileName, 'fileName');
    }
    final store = await DirectoryMode.store(subDir);
    final segments = fileName.split('/');
    var parent = '';
    for (final segment in segments.take(segments.length - 1)) {
      final target = parent.isEmpty ? segment : '$parent/$segment';
      final current = await store.list(parent);
      if (!(current.any((entry) => entry.path == target && entry.isFolder))) {
        await store.createFolder(target, exact: true);
      }
      parent = target;
    }
    var replace = false;
    try {
      await store.read(fileName);
      replace = true;
    } on DirectoryEntryUnavailable {
      replace = false;
    }
    await store.write(fileName, bytes, replace: replace, exact: true);
  }

  static Future<void> _restoreDirectoryFolders(
    _RestoreMetadata metadata,
    BackupSelection selection,
  ) async {
    if (!selection.includeMediaFiles ||
        (!metadata.isDirectoryArchive && metadata.dbData == null)) {
      return;
    }
    final roots = <({String root, String table, bool selected})>[
      (
        root: 'pictures',
        table: ManifestTables.imageFolders,
        selected: selection.pictures,
      ),
      (
        root: 'videos',
        table: ManifestTables.videoFolders,
        selected: selection.videos,
      ),
      (
        root: 'texts',
        table: ManifestTables.textFolders,
        selected: selection.texts,
      ),
      (
        root: 'tts_audio',
        table: ManifestTables.audioFolders,
        selected: selection.audio,
      ),
      if (DirectoryMode.unified &&
          _unifiedSelectionIncludesAllLibraries(selection))
        (root: 'files', table: '', selected: true),
    ];
    for (final item in roots) {
      if (!(item.selected)) continue;
      final store = await DirectoryMode.store(item.root);
      final values = metadata.isDirectoryArchive
          ? metadata.directoryFolders[item.root == 'files'
              ? _unifiedUnknownFilesArchivePrefix
              : item.root]
          : metadata.dbData![item.table] as List?;
      if (values == null) continue;
      final folders = values.whereType<String>().toList()
        ..sort((a, b) => a.split('/').length.compareTo(b.split('/').length));
      for (final folder in folders) {
        if (!(DirectoryStore.isValidPath(folder))) {
          throw ArgumentError.value(folder, 'folder');
        }
        final segments = folder.split('/');
        var parent = '';
        for (final segment in segments) {
          final target = parent.isEmpty ? segment : '$parent/$segment';
          final current = await store.list(parent);
          if (!(current.any(
            (entry) => entry.path == target && entry.isFolder,
          ))) {
            await store.createFolder(target, exact: true);
          }
          parent = target;
        }
      }
    }
    if (selection.chatRecordsAndAttachments) {
      final folders = metadata.directoryFolders['attachments'] ?? const [];
      final store = await DirectoryMode.store('attachments');
      final ordered = folders.toList()
        ..sort((a, b) => a.split('/').length.compareTo(b.split('/').length));
      for (final folder in ordered) {
        if (DirectoryStore.isValidPath(folder)) {
          var parent = '';
          for (final segment in folder.split('/')) {
            final target = parent.isEmpty ? segment : '$parent/$segment';
            final current = await store.list(parent);
            if (!(current.any(
              (entry) => entry.path == target && entry.isFolder,
            ))) {
              await store.createFolder(target, exact: true);
            }
            parent = target;
          }
        }
      }
    }
  }

  /// Directory writes receive a new modification time. Rebase persisted task
  /// versions after every selected output and task row has been published so
  /// restored completed tasks still open the file they reference.
  static Future<void> _reconcileRestoredTaskOutputVersions(
    BackupSelection selection, {
    Set<String>? restoredPaths,
    Set<String>? taskFiles,
  }) async {
    if (!selection.tasks || !selection.includeMediaFiles) return;
    const files = [
      ('synthesis', 'tasks.json'),
      ('background', 'tasks.json'),
      ('catcatch', 'tasks.json'),
      ('task_flows', 'executions.json'),
    ];
    for (final (directory, name) in files) {
      if (taskFiles != null && !taskFiles.contains('$directory/$name')) {
        continue;
      }
      final bytes = await readBackupFile(directory, name);
      if (bytes == null) continue;
      Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(bytes));
      } catch (_) {
        continue;
      }
      var changed = false;
      Future<void> visit(Object? value) async {
        if (value is Map) {
          for (final (pathKey, versionKey) in const [
            ('downloadedFilePath', 'outputVersion'),
            ('fileReference', 'fileVersion'),
            ('ownedStoragePath', 'fileVersion'),
            ('inputStoragePath', 'inputFileVersion'),
            ('manifestStoragePath', 'fileVersion'),
            ('inputManifestStoragePath', 'inputFileVersion'),
          ]) {
            final path = value[pathKey];
            if (path is! String || value[versionKey] is! String) continue;
            ({String root, String relative})? location;
            // Manifest paths are relative, even when the first folder is
            // named after a Web storage root.
            if (pathKey == 'manifestStoragePath' ||
                pathKey == 'inputManifestStoragePath') {
              final type = value[pathKey == 'manifestStoragePath'
                  ? 'manifestType'
                  : 'inputManifestType'];
              final root = switch (type) {
                'image' => 'pictures',
                'audio' => 'tts_audio',
                'video' => 'videos',
                _ => null,
              };
              if (root == null || !DirectoryStore.isValidPath(path)) continue;
              location = (root: root, relative: path);
            } else {
              location = await DirectoryMode.locate(path);
            }
            if (location == null &&
                (pathKey == 'ownedStoragePath' ||
                    pathKey == 'inputStoragePath') &&
                path.startsWith('attachments/')) {
              final relative = path.substring('attachments/'.length);
              if (DirectoryStore.isValidPath(relative)) {
                location = (root: 'attachments', relative: relative);
              }
            }
            if (location == null &&
                (path.startsWith(_portableAppDataPathPrefix) ||
                    WebFileStore.isTestMode)) {
              final parts = (path.startsWith(_portableAppDataPathPrefix)
                      ? path.substring(_portableAppDataPathPrefix.length)
                      : path)
                  .split('/');
              if (parts.length > 1 &&
                  _directoryRestoreRoots.contains(parts.first)) {
                final relative = parts.skip(1).join('/');
                if (DirectoryStore.isValidPath(relative)) {
                  location = (root: parts.first, relative: relative);
                }
              }
            }
            if (location == null) continue;
            // Unified containers such as .mov cannot be classified by suffix.
            // Only rebase references to outputs actually published by this import.
            final target =
                '${DirectoryMode.canonicalRoot(location.root)}/${location.relative}';
            if (restoredPaths?.contains(target) ??
                _isSelectedWebStoreKey(
                  '${location.root}/${location.relative}',
                  selection,
                )) {
              try {
                value[versionKey] = await (await DirectoryMode.store(
                  location.root,
                ))
                    .version(location.relative);
                changed = true;
              } on DirectoryEntryUnavailable {
                // Keep the backup's value when the referenced output is absent.
              }
            }
          }
          for (final child in value.values.toList()) {
            await visit(child);
          }
        } else if (value is List) {
          for (final child in value) {
            await visit(child);
          }
        }
      }

      await visit(decoded);
      if (changed) {
        await writeBackupFile(
          directory,
          name,
          Uint8List.fromList(utf8.encode(jsonEncode(decoded))),
        );
      }
    }
  }

  /// Checks the destination snapshot before any selected data is changed.
  static Future<void> _preflightBrowserCookieMerge(
    BackupSelection selection,
    Uint8List? cookieData,
  ) async {
    if (!selection.browserCookies || cookieData == null) return;
    try {
      await BrowserCookieService.getCookiesFromFileChecked();
    } catch (e) {
      throw DataManagementPreflightException(
        '本机内置浏览器 Cookies 数据无法安全合并，已取消导入：$e',
      );
    }
  }

  /// Applies cookies after all other selected data and migrations succeed.
  /// Imports merge the portable snapshot into the destination. Legacy WebView
  /// profile entries are ignored by [_restoreArchiveEntry].
  static Future<void> _restoreBrowserCookiesAfterDataRestore(
    BackupSelection selection,
    Uint8List? cookieData, {
    bool replaceExisting = false,
  }) async {
    if (!selection.browserCookies || cookieData == null) return;

    await BrowserCookieService.runExclusiveRetentionOperation(() async {
      final previousFileData = await readBackupFile('', 'browser_cookies.json');
      final previousRestorePending =
          await BrowserCookieService.hasBackupRestorePending();
      try {
        final existingCookies = replaceExisting
            ? const <Map<String, dynamic>>[]
            : (await BrowserCookieService.getCookiesFromFileChecked())
                .values
                .expand((cookies) => cookies)
                .toList();
        final importedCookies = (jsonDecode(utf8.decode(cookieData)) as List)
            .cast<Map<String, dynamic>>();
        final cookieDataToWrite = replaceExisting
            ? cookieData
            : Uint8List.fromList(
                utf8.encode(
                  jsonEncode(
                    BrowserCookieService.mergeCookieSnapshots(
                      existingCookies,
                      importedCookies,
                    ),
                  ),
                ),
              );
        await writeBackupFile('', 'browser_cookies.json', cookieDataToWrite);
        await BrowserCookieService.markBackupRestorePending();
        if (!WebFileStore.isTestMode &&
            !await BrowserCookieService.restoreCookiesFromFileChecked(
              force: true,
              rollbackOnFailure: true,
            )) {
          throw Exception('部分内置浏览器Cookies未能恢复');
        }
      } catch (e) {
        await _rollbackCookiesAfterFailedRestore(
          previousFileData: previousFileData,
          previousRestorePending: previousRestorePending,
        );
        rethrow;
      }
    });
  }

  @visibleForTesting
  static Future<void> restoreBrowserCookiesSnapshotForTest(
    Uint8List cookieData, {
    bool replaceExisting = false,
  }) =>
      _restoreBrowserCookiesAfterDataRestore(
        const BackupSelection(
          chatRecordsAndAttachments: false,
          settings: false,
          pictures: false,
          audio: false,
          videos: false,
          texts: false,
          tasks: false,
          ankiData: false,
          browserCookies: true,
        ),
        cookieData,
        replaceExisting: replaceExisting,
      );

  static Future<void> _rollbackCookiesAfterFailedRestore({
    required Uint8List? previousFileData,
    required bool previousRestorePending,
  }) async {
    try {
      if (previousFileData == null) {
        await _deleteFile('', 'browser_cookies.json');
      } else {
        await writeBackupFile('', 'browser_cookies.json', previousFileData);
      }
    } catch (e) {
      debugPrint('恢复失败后回滚Cookies状态时出错: $e');
    } finally {
      if (previousRestorePending) {
        await BrowserCookieService.markBackupRestorePending();
      } else {
        await BrowserCookieService.clearBackupRestorePending();
      }
    }
  }

  static Map<String, int>? _parseBackupPartVersions(Object? value) {
    Object? decoded = value;
    if (decoded is String) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {
        return null;
      }
    }
    if (decoded is! Map) return null;

    final versions = <String, int>{};
    for (final part in DataMigrationService.currentPartVersions.keys) {
      final version = decoded[part];
      if (version is num) versions[part] = version.toInt();
    }
    return versions.isEmpty ? null : versions;
  }

  /// 恢复数据库记录与 SharedPreferences（删除操作已在调用前完成）。
  ///
  /// 注意：偏好设置必须将要恢复的所有数据合并后一次性调用
  /// [_restorePreferencesFromJson]，因为该方法会清除选中类别的现有键。
  /// 分两次调用会导致先恢复的数据被后一次清除。
  static Future<void> _restoreRecordsAndPrefs(
    _RestoreMetadata metadata,
    BackupSelection selection, {
    bool useStartupPreferenceAdapter = false,
  }) async {
    // 恢复数据库记录（使用已解析校验的数据）

    // Media records are transient projections of the restored directory
    // tree. Never reopen the retired hash manifest after cutover.

    // 恢复 SharedPreferences（兼容 v1/v2 格式）
    final restoreChatPreferences =
        selection.chatRecordsAndAttachments && metadata.restoreChatPreferences;
    final preferenceSelection = BackupSelection(
      chatRecordsAndAttachments: restoreChatPreferences,
      settings: selection.settings,
      browserCookies: selection.browserCookies,
      includeMediaFiles: false,
    );
    if (metadata.isV1) {
      // v1 格式：preferences.json 包含所有键（聊天+设置合并）
      // 按 key 分类拆分：只恢复选中类别对应的键，未选中的类别保持原样
      if (restoreChatPreferences || selection.settings) {
        debugPrint(
          '[BackupService] _restoreRecordsAndPrefs: restoring v1 preferences',
        );
        final restorePrefs = <String, dynamic>{};
        if (metadata.v1Prefs != null) {
          for (final entry in metadata.v1Prefs!.entries) {
            final isChat = _isChatPrefKey(entry.key);
            if ((isChat && restoreChatPreferences) ||
                (!isChat && selection.settings)) {
              restorePrefs[entry.key] = entry.value;
            }
          }
        }
        await _restorePreferencesFromJson(
          restorePrefs,
          selection: preferenceSelection,
          useStartupPreferenceAdapter: useStartupPreferenceAdapter,
        );
      }
    } else {
      // v2 格式：chat_data.json + settings.json 分开，合并后一次性恢复
      final mergedPrefs = <String, dynamic>{};
      if (restoreChatPreferences) {
        debugPrint(
          '[BackupService] _restoreRecordsAndPrefs: merging chat_data.json',
        );
        if (metadata.chatPrefs != null) {
          mergedPrefs.addAll(metadata.chatPrefs!);
        }
      }
      if (selection.settings) {
        debugPrint(
          '[BackupService] _restoreRecordsAndPrefs: merging settings.json',
        );
        if (metadata.settingsPrefs != null) {
          mergedPrefs.addAll(metadata.settingsPrefs!);
        }
      }
      if (restoreChatPreferences || selection.settings) {
        await _restorePreferencesFromJson(
          mergedPrefs,
          selection: preferenceSelection,
          useStartupPreferenceAdapter: useStartupPreferenceAdapter,
        );
      }
    }
  }

  /// 将归档条目 [rawKey] 恢复为应用数据文件（含旧格式路径重映射与
  /// selection 过滤）。返回是否实际处理了该条目。
  ///
  /// 两个恢复路径共用此调度逻辑（内存版 [_restoreFromBytes] 与流式版
  /// [_restoreFromZipFile]），避免两套路径的映射规则漂移。
  ///
  /// [writeEntry] 负责把条目内容写出到 (subDir, fileName)。
  static Future<bool> _restoreArchiveEntry(
    String rawKey,
    BackupSelection selection,
    Future<void> Function(String subDir, String fileName) writeEntry, {
    bool deferAnkiMigrationMarkerInvalidation = false,
  }) async {
    var key = rawKey;

    // ZIP 归档可能包含显式目录条目；它们不是数据文件，不能作为类别
    // 存在的依据，也不能尝试写成普通文件。
    if (!(_isSafeRelativeArchivePath(key))) return false;

    // 跳过元数据文件
    if (_restoreSkipFiles.contains(key)) return false;

    // Unified backups preserve unclassified files under files/. Restore that
    // namespace only with a complete library selection, so selective restores
    // cannot replace files whose type is unknown.
    if (DirectoryMode.unified &&
        key.startsWith('$_unifiedUnknownFilesArchivePrefix/') &&
        selection.includeMediaFiles &&
        _unifiedSelectionIncludesAllLibraries(selection)) {
      final relative = key.substring(
        '$_unifiedUnknownFilesArchivePrefix/'.length,
      );
      if (!(_isSafeRelativeArchivePath(relative))) return false;
      await writeEntry('files', relative);
      return true;
    }

    // 旧格式 binary: 去掉 files/ 前缀
    if (key.startsWith('files/')) {
      key = key.substring('files/'.length);
    }

    // Earlier Web backups stored edited attachments in temp_edited/;
    // current storage keeps them with the rest of the attachments.
    if (key.startsWith('temp_edited/')) {
      key = 'attachments/${p.posix.basename(key)}';
    }

    // 旧格式 task: tasks/synthesis_tasks.json → synthesis/tasks.json
    if (key.startsWith('tasks/')) {
      key = key.substring('tasks/'.length);
      // synthesis_tasks.json → synthesis/tasks.json
      if (key == 'synthesis_tasks.json') key = 'synthesis/tasks.json';
      if (key == 'catcatch_tasks.json') key = 'catcatch/tasks.json';
    }

    // Previous versions could export complete WebView profiles beneath this
    // prefix. New imports restore only the portable Cookie JSON entry above.
    if (key.startsWith('browser_data/')) return false;

    // 兼容较早归档中存放在根目录的 Anki 数据库。
    if (key == 'collection.anki2') {
      if (!(selection.ankiData)) return false;
      await AnkiDatabase.closeOpenedInstance();
      if (!(deferAnkiMigrationMarkerInvalidation)) {
        await _invalidateAnkiSyncMetadataMigrationMarker();
      }
      await writeEntry('', key);
      return true;
    }

    // 匹配已知存储目录
    String? matchedDir;
    for (final dir in _restoreKnownDirs) {
      if (key.startsWith('$dir/')) {
        matchedDir = dir;
        break;
      }
    }
    if (matchedDir == null) return false;

    // 根据 selection 跳过不需要恢复的目录
    if (!(_shouldRestoreDir(matchedDir, selection))) return false;

    final relativePath = key.substring(matchedDir.length + 1);

    // 安全：拒绝含 `..` 路径段或绝对/根路径的条目名（zip-slip 防护 ——
    // 备份文件是外部输入，`p.join` 会把绝对段当作路径重置，导致写出
    // 逃逸出应用数据目录；Windows 上反斜杠同样可被 p.join 识别为
    // 分隔符，故两种都检查）。盘符前缀（Windows 风格绝对路径）在
    // 任何平台上都不是合法的备份相对路径，一律跳过（不依赖
    // p.isAbsolute —— 它在 POSIX 上不识别盘符）。
    // 未知条目按"跳过"处理，与未知目录语义一致。
    if (!(_isSafeRelativeArchivePath(relativePath))) {
      debugPrint('[BackupService] 跳过不安全路径条目: $rawKey');
      return false;
    }
    if (matchedDir == _audioDraftsDirectory &&
        !_isAudioRecordingDraft(relativePath)) {
      return false;
    }

    if (matchedDir == 'anki') {
      if (relativePath.startsWith('collection.media/') &&
          !selection.includeMediaFiles) {
        return false;
      }
      // 实际数据库位于应用数据目录根目录 collection.anki2
      //（备份归档内的路径为 anki/collection.anki2）。
      // 先关闭可能打开的数据库连接（Windows 上文件被占用时无法写入）。
      await AnkiDatabase.closeOpenedInstance();
      if (relativePath == 'collection.anki2' &&
          !deferAnkiMigrationMarkerInvalidation) {
        await _invalidateAnkiSyncMetadataMigrationMarker();
      }
      await writeEntry('', relativePath);
      return true;
    }

    if (matchedDir == 'synthesis' || matchedDir == 'catcatch') {
      if (relativePath == 'tasks.json') {
        await writeEntry(matchedDir, 'tasks.json');
      } else if (matchedDir == 'catcatch' &&
          selection.includeMediaFiles &&
          _isCatCatchMediaPath(relativePath)) {
        await writeEntry(matchedDir, relativePath);
      }
      return true;
    }

    if (matchedDir == 'task_state') {
      if (!(_taskStateArchiveFiles.contains('task_state/$relativePath'))) {
        debugPrint('[BackupService] 跳过未允许的任务状态条目: $rawKey');
        return false;
      }
      await writeEntry('', relativePath);
      return true;
    }

    if (matchedDir == 'task_flow_attachments') {
      if (!(selection.includeMediaFiles)) return false;
      await writeEntry('attachments', relativePath);
      return true;
    }

    // 普通二进制文件
    await writeEntry(matchedDir, relativePath);
    return true;
  }

  // ================================================================
  // 文件清理辅助
  // ================================================================

  static Future<void> _invalidateAnkiSyncMetadataMigrationMarker() async {
    if (kIsWeb || WebFileStore.isTestMode) return;
    await AnkiDatabase.invalidateLegacySyncMetadataMigrationMarker();
  }

  /// 删除指定目录中的一个文件。
  ///
  /// 返回是否删除成功：文件不存在视为成功；删除异常返回 `false` 并记录日志。
  static Future<bool> _deleteFile(String subDir, String fileName) async {
    try {
      if (kIsWeb || WebFileStore.isTestMode) {
        await WebFileStore.delete('$subDir/$fileName');
      } else {
        final appDir = await AppStorage.directory;
        final file = File(p.join(appDir, subDir, fileName));
        if (await file.exists()) {
          await file.delete();
        }
      }
      return true;
    } catch (e) {
      debugPrint('删除文件 $subDir/$fileName 失败: $e');
      return false;
    }
  }

  /// 删除应用数据目录下的整个子目录（仅原生模式）。
  ///
  /// Web / 测试模式下没有目录结构概念，无法递归删除，
  /// 依靠 DB 记录清除 + 逐文件删除来控制数据。
  /// 返回是否删除成功（目录不存在视为成功）。
  static Future<bool> _deleteDirectory(String subDir) async {
    try {
      if (kIsWeb || WebFileStore.isTestMode) {
        return true;
      }
      final appDir = await AppStorage.directory;
      final targetDir = Directory(p.join(appDir, subDir));
      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
        debugPrint('[BackupService] 已删除目录: $subDir');
      }
      return true;
    } catch (e) {
      debugPrint('[BackupService] 删除目录 $subDir 失败: $e');
      return false;
    }
  }

  static Future<bool> _deleteStoredDirectory(String subDir) async {
    if (!kIsWeb && !WebFileStore.isTestMode) {
      return _deleteDirectory(subDir);
    }
    try {
      await WebFileStore.deleteByPrefix('$subDir/');
      return true;
    } catch (e) {
      debugPrint('[BackupService] 删除存储前缀 $subDir/ 失败: $e');
      return false;
    }
  }

  static Future<bool> _deleteRootAudioRecordingDrafts() async {
    if (kIsWeb || WebFileStore.isTestMode) return true;
    try {
      final appDir = Directory(await AppStorage.directory);
      if (!(await appDir.exists())) return true;
      await for (final entity in appDir.list(followLinks: false)) {
        if (entity is File &&
            _audioRecordingDraftFileName.hasMatch(p.basename(entity.path))) {
          await entity.delete();
        }
      }
      return true;
    } catch (e) {
      debugPrint('[BackupService] 删除未保存录音草稿失败: $e');
      return false;
    }
  }

  // ================================================================
  // 恢复辅助
  // ================================================================

  static Future<void> _restoreDatabaseFromJson(
    Map<String, dynamic> data, {
    BackupSelection selection = BackupSelection.all,
  }) async {
    final imageRecords = selection.pictures
        ? (data['image_records'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[];
    final audioRecords = selection.audio
        ? (data['audio_records'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[];
    final videoRecords = selection.videos
        ? (data['video_records'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[];
    final textRecords = selection.texts
        ? (data['text_records'] as List<dynamic>?)
                ?.cast<Map<String, dynamic>>() ??
            <Map<String, dynamic>>[]
        : <Map<String, dynamic>>[];

    // Per-type folders (v2+ backups)
    debugPrint(
      '[BackupService] _restoreDatabaseFromJson: '
      'image(${imageRecords.length}) audio(${audioRecords.length}) '
      'video(${videoRecords.length}) text(${textRecords.length})',
    );
  }

  /// 从 Map 恢复 SharedPreferences 中选中的类别。
  ///
  /// 只清除并替换 [selection] 中选中的类别键，未选中的类别保持原样：
  /// - chatRecordsAndAttachments → 清除现有聊天键，写入备份中的聊天键
  /// - settings → 清除现有设置键，写入备份中的设置键
  ///
  /// 写入时同样按类别过滤，防止备份文件中混入其他类别的键
  /// （如异常的 chat_data.json 中包含设置键）覆盖未选中的类别。
  static Future<void> _restorePreferencesFromJson(
    Map<String, dynamic> backupPrefs, {
    required BackupSelection selection,
    bool useStartupPreferenceAdapter = false,
  }) async {
    final SharedPreferences? prefs;
    final StartupMigrationPreferences? startupPrefs;
    if (useStartupPreferenceAdapter) {
      prefs = null;
      startupPrefs = await StartupMigrationPreferences.load();
    } else {
      prefs = await SharedPreferences.getInstance();
      startupPrefs = null;
    }

    if (selection.chatRecordsAndAttachments) {
      if (prefs != null) {
        await prefs.remove(AttachmentRecovery.indexKey);
      } else {
        await startupPrefs!.remove(AttachmentRecovery.indexKey);
      }
      final removed = prefs != null
          ? await prefs.remove(AttachmentRecovery.versionKey)
          : await startupPrefs!.remove(AttachmentRecovery.versionKey);
      if (!(removed))
        throw StateError('Could not schedule attachment migration');
    }
    final keys = prefs?.getKeys() ?? await startupPrefs!.getKeys();
    final keysToRemove =
        keys.where((k) => _isKeyInSelection(k, selection)).toList();
    for (final key in keysToRemove) {
      if (prefs != null) {
        await prefs.remove(key);
      } else {
        await startupPrefs!.remove(key);
      }
    }

    for (final entry in backupPrefs.entries) {
      if (!(_isKeyInSelection(entry.key, selection))) continue;
      final v = entry.value;
      try {
        if (v is String) {
          if (prefs != null) {
            await prefs.setString(entry.key, v);
          } else {
            await startupPrefs!.setString(entry.key, v);
          }
        } else if (v is bool) {
          if (prefs != null) {
            await prefs.setBool(entry.key, v);
          } else {
            await startupPrefs!.setBool(entry.key, v);
          }
        } else if (v is int) {
          if (prefs != null) {
            await prefs.setInt(entry.key, v);
          } else {
            await startupPrefs!.setInt(entry.key, v);
          }
        } else if (v is double) {
          if (prefs != null) {
            await prefs.setDouble(entry.key, v);
          } else {
            await startupPrefs!.setDouble(entry.key, v);
          }
        } else if (v is List) {
          final stringList = v.cast<String>();
          if (prefs != null) {
            await prefs.setStringList(entry.key, stringList);
          } else {
            await startupPrefs!.setStringList(entry.key, stringList);
          }
        }
      } catch (e) {
        debugPrint('恢复偏好设置 ${entry.key} 失败: $e');
        if (useStartupPreferenceAdapter) rethrow;
      }
    }
    await AppLogService.info(
      'BackupService',
      '_restorePreferencesFromJson: restored ${backupPrefs.length} keys, removed ${keysToRemove.length}',
    );
  }

  // ================================================================
  // UI 便捷方法（双平台）
  // ================================================================

  static Future<String> _nextBackupFileName({String? directoryPath}) async {
    final existingNames = kIsWeb || directoryPath != null
        ? <String>{}
        : (await BackupLocationManager.listBackupFiles()).toSet();
    var timestampSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final lastTimestamp = _lastBackupFileTimestampSeconds;
    if (lastTimestamp != null && timestampSeconds <= lastTimestamp) {
      timestampSeconds = lastTimestamp + 1;
    }

    String fileNameFor(int seconds) {
      final timestamp = DateTime.fromMillisecondsSinceEpoch(seconds * 1000)
          .toIso8601String()
          .split('.')
          .first
          .replaceAll(':', '-');
      return 'backup_$timestamp.zip';
    }

    var fileName = fileNameFor(timestampSeconds);
    while (existingNames.contains(fileName) ||
        (directoryPath != null &&
            await File(p.join(directoryPath, fileName)).exists())) {
      timestampSeconds++;
      fileName = fileNameFor(timestampSeconds);
    }
    _lastBackupFileTimestampSeconds = timestampSeconds;
    return fileName;
  }

  static Future<bool> confirmAttachmentExport(
    BuildContext context,
    AttachmentExportCheck? check,
  ) async {
    if (check != null && check.issueCount > 0) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final s = AppLocalizations.of(ctx)!;
          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.all(24),
            title: Text(s.attachmentExportIssues(check.issueCount)),
            content: Text(s.attachmentExportExplanation),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(s.backupRestoreCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(s.attachmentExportContinue),
              ),
            ],
          );
        },
      );
      return proceed == true;
    }
    return true;
  }

  static Future<AttachmentExportCheck?> checkExportAttachments(
    BackupSelection selection,
  ) async {
    if (!selection.chatRecordsAndAttachments || !selection.includeMediaFiles)
      return null;
    final prefs = await SharedPreferences.getInstance();
    return AttachmentExportCheck.inspect(prefs.getString('conversations'));
  }

  /// 导出备份：弹出保存文件对话框，创建 zip。
  ///
  /// Returns `true` only after the backup was saved; cancellation or failure
  /// returns `false`.
  ///
  /// [onProgress] 可选回调，报告备份构建进度（0.0 ~ 1.0）。
  /// [selection] 控制哪些数据类别包含在备份中。默认全量。
  /// [onError] 由调用方提供自定义错误提示时，替代默认错误对话框。
  ///
  /// 内存策略（与旧自动备份一致，避免大备份 OOM）：
  /// - Web：没有 dart:io，只能整体构建后在浏览器下载（内存构建）。
  /// - Android/iOS：流式构建到系统临时文件（64KB 分块、后台 isolate），
  ///   再写入备份位置 —— Android 经 SAF 分块上传（整包过 Binder 会抛
  ///   TransactionTooLargeException），iOS/桌面 dart:io 直接复制。
  /// - 桌面：先让用户选择保存位置（`saveFile` 不传 bytes 只返回路径），
  ///   再流式写入该路径。
  static Future<bool> exportBackup(
    BuildContext context, {
    void Function(double progress)? onProgress,
    AttachmentExportCheck? attachmentCheck,
    BackupSelection selection = BackupSelection.all,
    void Function(String errorDetail)? onError,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final operationClock = Stopwatch()..start();
    await AppLogService.info(
      'BackupService',
      'exportBackup: start, selectedCategories=${selection.selectedLabels.length}',
    );
    try {
      if (attachmentCheck == null) {
        attachmentCheck = await checkExportAttachments(selection);
        if (!context.mounted ||
            !await confirmAttachmentExport(context, attachmentCheck) ||
            !context.mounted) return false;
      }
      final defaultName = await _nextBackupFileName();

      String? savedLocation;
      if (kIsWeb) {
        // Web：内存构建 + 浏览器下载（Web 无法流式写本地文件）
        final bytes = await _buildBackupBytes(
          onProgress: onProgress,
          selection: selection,
          attachmentCheck: attachmentCheck,
        );
        final savedUri = await saveFileWithType(
          extensions: ['zip'],
          fileName: defaultName,
          bytes: bytes,
        );
        savedLocation = savedUri?.toString();
      } else if (Platform.isAndroid || Platform.isIOS) {
        // Android/iOS：流式构建到系统临时文件，再写入备份位置
        final tempPath = p.join(Directory.systemTemp.path, defaultName);
        try {
          await createBackup(
            outputPath: tempPath,
            onProgress: onProgress,
            selection: selection,
            attachmentCheck: attachmentCheck,
          );
          await BackupLocationManager.writeBackupFileFromPath(
            defaultName,
            tempPath,
          );
        } finally {
          try {
            await File(tempPath).delete();
          } catch (_) {}
        }
        var displayPath = await BackupLocationManager.getDisplayPath();
        if (displayPath ==
            BackupLocationManager.noBackupDirectorySelectedMessage) {
          displayPath = l10n.backupServiceNoBackupFolderSelected;
        }
        savedLocation =
            displayPath.isEmpty ? defaultName : '$displayPath/$defaultName';
      } else {
        // 桌面：先选择保存位置，再流式写入，避免把整个备份留在内存中。
        final saveLocation = await getSaveLocation(
          acceptedTypeGroups: [
            XTypeGroup(extensions: ['zip']),
          ],
          suggestedName: defaultName,
          initialDirectory: SystemPickDirectories.documents(),
        );
        if (saveLocation == null) {
          // 用户取消保存
          await AppLogService.info(
            'BackupService',
            'exportBackup: cancelled, elapsedMs=${operationClock.elapsedMilliseconds}',
          );
          return false;
        }
        final outputPath = saveLocation.path;
        var destinationPath = outputPath;
        if (await File(destinationPath).exists()) {
          final uniqueName = await _nextBackupFileName(
            directoryPath: p.dirname(outputPath),
          );
          destinationPath = p.join(p.dirname(outputPath), uniqueName);
        }
        try {
          await createBackup(
            outputPath: destinationPath,
            onProgress: onProgress,
            selection: selection,
            attachmentCheck: attachmentCheck,
          );
        } catch (e) {
          // 构建失败时清理用户位置留下的半成品 zip
          try {
            final partial = File(destinationPath);
            if (await partial.exists()) {
              await partial.delete();
            }
          } catch (_) {}
          rethrow;
        }
        savedLocation = destinationPath;
      }

      if (savedLocation == null) {
        await AppLogService.info(
          'BackupService',
          'exportBackup: cancelled, elapsedMs=${operationClock.elapsedMilliseconds}',
        );
        return false;
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.backupServiceExportSavedTo(savedLocation)),
          ),
        );
      }
      await AppLogService.info(
        'BackupService',
        'exportBackup: success, elapsedMs=${operationClock.elapsedMilliseconds}',
      );
      return true;
    } catch (e, s) {
      await AppLogService.error(
        'BackupService',
        'exportBackup: failed, elapsedMs=${operationClock.elapsedMilliseconds}',
        e.runtimeType,
        s,
      );
      if (context.mounted) {
        final errorText = e.toString();
        final noBackupFolderError =
            BackupLocationManager.noBackupDirectoryWriteErrorMessage;
        final isMissingBackupFolderError = (e is Exception &&
                errorText == 'Exception: $noBackupFolderError') ||
            (e is PlatformException &&
                e.message == 'Exception: $noBackupFolderError');
        final errorDetail = isMissingBackupFolderError
            ? l10n.backupServiceNoBackupFolderSelected
            : errorText;
        if (onError != null) {
          onError(errorDetail);
        } else {
          unawaited(
            showBackupOperationErrorDialog(
              context: context,
              title: l10n.backupServiceExportFailed(''),
              diagnostic: errorDetail,
            ),
          );
        }
      }
      return false;
    }
  }

  /// 导入备份：弹出打开文件对话框，从选中的 zip 恢复。
  ///
  /// [selection] 控制只恢复哪些数据类别。默认全量恢复。
  /// 返回 `true` 表示恢复成功，`false` 表示用户取消选择文件；
  /// 恢复过程中出错时抛出异常（并已弹出错误提示）。
  /// [onError] 由调用方提供自定义错误提示时，替代默认错误对话框。
  static Future<bool> importBackup(
    BuildContext context, {
    BackupSelection selection = BackupSelection.all,
    void Function(List<String> skippedCategories)? onSkippedCategories,
    void Function(Object error)? onError,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final operationClock = Stopwatch()..start();
    await AppLogService.info(
      'BackupService',
      'importBackup: start, selectedCategories=${selection.selectedLabels.length}',
    );
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        initialDirectory: SystemPickDirectories.documents(),
      );
      if (file == null) {
        await AppLogService.info(
          'BackupService',
          'importBackup: cancelled, elapsedMs=${operationClock.elapsedMilliseconds}',
        );
        return false;
      }

      final List<String> skippedCategories;

      if (file.path != null) {
        skippedCategories = await _restoreFromZipFile(
          file.path!,
          selection: selection,
          skipMissingCategories: true,
        );
      } else if (kIsWeb) {
        final bytes = await file.readAsBytes();
        skippedCategories = await _restoreFromBytes(
          bytes,
          selection: selection,
          skipMissingCategories: true,
        );
      } else {
        final tempPath = p.join(
          Directory.systemTemp.path,
          'stroom-import-${DateTime.now().microsecondsSinceEpoch}.zip',
        );
        try {
          final sink = File(tempPath).openWrite();
          try {
            await for (final chunk in file.readAsByteStream()) {
              sink.add(chunk);
            }
            await sink.flush();
          } finally {
            await sink.close();
          }
          skippedCategories = await _restoreFromZipFile(
            tempPath,
            selection: selection,
            skipMissingCategories: true,
          );
        } finally {
          try {
            await File(tempPath).delete();
          } catch (_) {}
        }
      }

      onSkippedCategories?.call(skippedCategories);

      // 恢复成功 — 让调用方处理重启提示
      await AppLogService.info(
        'BackupService',
        'importBackup: success, skippedCategories=${skippedCategories.length}, '
            'elapsedMs=${operationClock.elapsedMilliseconds}',
      );
      return true;
    } catch (e, s) {
      await AppLogService.error(
        'BackupService',
        'importBackup: failed, elapsedMs=${operationClock.elapsedMilliseconds}',
        e.runtimeType,
        s,
      );
      if (context.mounted) {
        if (onError != null) {
          onError(e);
        } else {
          unawaited(
            showBackupOperationErrorDialog(
              context: context,
              title: l10n.backupServiceRestoreFailed(''),
              diagnostic: e.toString(),
            ),
          );
        }
      }
      // 重新抛出：让调用方区分"恢复失败"与"用户取消"
      // （失败时恢复可能已部分完成，需要提示用户重启应用）
      rethrow;
    }
  }

  /// 清除选中的数据类别（不涉及任何备份文件）。
  /// 返回值表示当前平台是否支持清除完整的内置浏览器网站存储。
  ///
  /// 只清除 [selection] 中选中的类别，未选中的类别保持原样：
  /// - 聊天记录和附件：删除聊天相关 Preferences 键 + 附件文件（含孤儿）
  /// - 设置：删除所有设置相关 Preferences 键
  /// - 图片/音频/视频/文本：删除对应数据库记录、文件夹表、逐文件删除
  ///   （Web/测试模式同样生效），并在原生模式删除整个目录
  /// - 任务：删除任务记录、流程文件、任务流专属附件、CatCatch 文件和任务状态
  /// - Anki数据：关闭数据库连接后删除 collection.anki2 与本地媒体目录
  /// - 浏览器Cookies：清除内置浏览器Cookies并删除 browser_cookies.json
  ///
  /// 与选择性恢复的语义一致：选中的类别被清空，未选中的保持原样。
  /// 若有文件删除失败（如 Windows 上文件被占用），抛出异常，由调用方提示。
  static Future<bool> clearSelectedData(
    BackupSelection selection, {
    void Function(double progress)? onProgress,
    bool useStartupPreferenceAdapter = false,
  }) async {
    onProgress?.call(0.0);
    await _yieldToEventLoop();
    if (selection.browserCookies) {
      try {
        await BrowserProfileService.prepareForRestore();
      } catch (e) {
        throw DataManagementPreflightException('请先重启应用，完成上一次内置浏览器数据操作后再清除：$e');
      }
    }
    final taskFlowAttachmentKeys = await _taskFlowAttachmentsToPreserve(
      selection,
    );

    final guardsBrowserAction = selection.browserCookies &&
        BrowserProfileService.currentPlatformName != null;
    if (guardsBrowserAction) BrowserProfileService.beginAction();
    try {
      return await _clearSelectedDataAfterPreflight(
        selection,
        taskFlowAttachmentKeys,
        onProgress,
        useStartupPreferenceAdapter: useStartupPreferenceAdapter,
      );
    } finally {
      if (guardsBrowserAction) BrowserProfileService.endAction();
    }
  }

  static Future<bool> _clearSelectedDataAfterPreflight(
    BackupSelection selection,
    Set<String> taskFlowAttachmentKeys,
    void Function(double progress)? onProgress, {
    required bool useStartupPreferenceAdapter,
  }) async {
    var browserWebsiteDataCleared = true;
    // Clear live and persisted Cookies together so browser-close persistence
    // cannot recreate the snapshot after the selected data is deleted.
    var cookieDeleteFailed = false;
    if (selection.browserCookies) {
      cookieDeleteFailed =
          await BrowserCookieService.runExclusiveRetentionOperation(() async {
        await _clearLiveCookiesForSelectedData(selection);
        final deleted = await _deleteFile('', 'browser_cookies.json');
        await BrowserCookieService.clearBackupRestorePending();
        return !deleted;
      });
    }

    // 1. SharedPreferences — 只删除选中类别的键
    if (selection.chatRecordsAndAttachments || selection.settings) {
      final SharedPreferences? prefs;
      final StartupMigrationPreferences? startupPrefs;
      final Set<String> keys;
      if (useStartupPreferenceAdapter) {
        prefs = null;
        startupPrefs = await StartupMigrationPreferences.load();
        keys = await startupPrefs.getKeys();
      } else {
        prefs = await SharedPreferences.getInstance();
        startupPrefs = null;
        keys = prefs.getKeys();
      }
      final keysToRemove =
          keys.where((key) => _isKeyInSelection(key, selection)).toList();
      for (final key in keysToRemove) {
        if (prefs != null) {
          await prefs.remove(key);
        } else {
          await startupPrefs!.remove(key);
        }
      }
      await AppLogService.info(
        'BackupService',
        'clearSelectedData: removed ${keysToRemove.length} preference keys',
      );
    }

    // 2. 选中类别的文件（附件目录整清，孤儿文件一并删除）
    final otherDeleteFailed = await _deleteSelectedFiles(
      selection,
      taskFlowAttachmentKeys: taskFlowAttachmentKeys,
      preserveBrowserCookieSnapshot: selection.browserCookies,
    );
    final deleteFailed = cookieDeleteFailed || otherDeleteFailed;

    // 3. 媒体数据库记录 + 文件夹表（文件已由 _deleteSelectedFiles 删除）

    onProgress?.call(0.6);
    await _yieldToEventLoop();

    if (deleteFailed) {
      throw Exception('部分数据文件删除失败，请重启应用后重试');
    }

    if (selection.browserCookies) {
      browserWebsiteDataCleared = await BrowserProfileService.scheduleClear();
    }

    onProgress?.call(1.0);
    return browserWebsiteDataCleared;
  }

  /// Returns attachment-store keys referenced by task-flow files that will
  /// remain in place, so clearing chat attachments does not break them. A null
  /// result means the references could not be read safely.
  static Future<Set<String>?> _collectTaskFlowAttachmentKeys(
    Set<String> taskFlowFilesToPreserve,
  ) async {
    try {
      final isWebStore = kIsWeb || WebFileStore.isTestMode;
      final appDir = isWebStore ? null : await AppStorage.directory;
      final taskFlowData = <Uint8List>[];
      for (final taskFlowFile in taskFlowFilesToPreserve) {
        final fileName = p.posix.basename(taskFlowFile);
        Uint8List? data;
        if (isWebStore) {
          if (!(await WebFileStore.exists(taskFlowFile))) continue;
          data = await WebFileStore.read(taskFlowFile);
        } else {
          final file = File(p.join(appDir!, 'task_flows', fileName));
          if (!(await file.exists())) continue;
          data = await file.readAsBytes();
        }
        if (data == null) return null;
        taskFlowData.add(data);
      }
      if (kIsWeb || WebFileStore.isTestMode || _isBackupFlutterTest) {
        return _collectTaskFlowAttachmentKeysSync(
          taskFlowData,
          appDir,
          isWebStore,
        );
      }
      return await Isolate.run(
        () => _collectTaskFlowAttachmentKeysSync(
          taskFlowData,
          appDir,
          isWebStore,
        ),
      );
    } catch (e) {
      debugPrint('读取任务流附件引用失败，保留附件以避免误删: $e');
      return null;
    }
  }

  /// Reads the execution IDs whose persisted inventory is about to be replaced.
  /// A null result means the current file could not be parsed safely, so its
  /// artifact namespaces must be retained.
  static Future<Set<String>?> _taskFlowExecutionIdsToReplace() async {
    try {
      final isWebStore = kIsWeb || WebFileStore.isTestMode;
      final appDir = isWebStore ? null : await AppStorage.directory;
      final file = isWebStore
          ? null
          : File(p.join(appDir!, 'task_flows', 'executions.json'));
      if (isWebStore) {
        if (!(await WebFileStore.exists('task_flows/executions.json'))) {
          return <String>{};
        }
      } else if (!(await file!.exists())) {
        return <String>{};
      }

      final data = isWebStore
          ? await WebFileStore.read('task_flows/executions.json')
          : await file!.readAsBytes();
      if (data == null) return null;
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! List) return null;

      final executionIds = <String>{};
      for (final value in decoded) {
        if (value is! Map) return null;
        final id = value['id'];
        if (id is String && id.isNotEmpty) executionIds.add(id);
      }
      return executionIds;
    } catch (e) {
      debugPrint('读取待替换的任务流执行记录失败，保留临时输出: $e');
      return null;
    }
  }

  static Future<Set<String>> _taskFlowExecutionIdsToCleanupAfterRestore(
    BackupSelection selection,
    Set<String> taskFilesToReplace, {
    required bool skipRollbackSnapshot,
  }) async {
    if (skipRollbackSnapshot ||
        selection.includeMediaFiles ||
        !taskFilesToReplace.contains('task_flows/executions.json')) {
      return const <String>{};
    }
    final executionIds = await _taskFlowExecutionIdsToReplace();
    if (executionIds == null) {
      throw const DataManagementPreflightException(
        '无法安全识别待替换任务流的临时输出，已取消恢复以避免数据丢失。',
      );
    }
    return executionIds;
  }

  static Future<bool> _deleteTaskFlowTemporaryArtifacts(
    Iterable<String> executionIds,
  ) async {
    var deleteFailed = false;
    for (final executionId in executionIds) {
      try {
        await FlowTemporaryArtifactStorage.deleteExecution(executionId);
      } catch (e) {
        debugPrint('删除被替换任务流的临时输出失败: $e');
        deleteFailed = true;
      }
    }
    return deleteFailed;
  }

  static bool get _isBackupFlutterTest {
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }

  static Set<String> _collectTaskFlowAttachmentKeysSync(
    List<Uint8List> taskFlowData,
    String? appDir,
    bool isWebStore,
  ) {
    final preservedKeys = <String>{};
    final attachmentDir =
        appDir == null ? null : p.normalize(p.join(appDir, 'attachments'));

    void preserveReference(String reference) {
      final slashPath = reference.replaceAll('\\', '/');
      final webPath = p.posix.normalize(slashPath);
      if (p.posix.isWithin('attachments', webPath)) {
        preservedKeys.add(webPath);
        return;
      }
      if (p.posix.isWithin('temp_edited', webPath)) {
        preservedKeys.add(webPath);
        preservedKeys.add(
          p.posix.join('attachments', p.posix.basename(webPath)),
        );
        return;
      }
      if (isWebStore) return;

      final normalized = p.normalize(reference);
      String? relativePath;
      if (p.isAbsolute(normalized) && p.isWithin(attachmentDir!, normalized)) {
        relativePath = p.relative(normalized, from: attachmentDir);
      } else if (!p.isAbsolute(normalized) &&
          normalized.split(p.separator).first == 'attachments') {
        relativePath = normalized.split(p.separator).skip(1).join('/');
      }
      if (relativePath == null || relativePath.isEmpty) return;
      final normalizedRelative = p.posix.normalize(
        relativePath.split(p.separator).join('/'),
      );
      if (normalizedRelative == '..' || normalizedRelative.startsWith('../')) {
        return;
      }
      preservedKeys.add(p.posix.join('attachments', normalizedRelative));
    }

    void collectReferences(Object? value) {
      if (value is String) {
        preserveReference(value);
      } else if (value is Map) {
        for (final child in value.values) {
          collectReferences(child);
        }
      } else if (value is Iterable) {
        for (final child in value) {
          collectReferences(child);
        }
      }
    }

    for (final data in taskFlowData) {
      collectReferences(jsonDecode(utf8.decode(data)));
    }
    return preservedKeys;
  }

  /// Returns task-flow attachment keys for the orphan cleanup pass.
  /// A null result means the task-flow files could not be read safely, so the
  /// caller must retain all attachments rather than risk deleting live data.
  static Future<Set<String>?> collectTaskFlowAttachmentKeysForSafety() =>
      _collectTaskFlowAttachmentKeys(const {
        'task_flows/flows.json',
        'task_flows/executions.json',
      });

  static Future<Map<String, String>> _taskFlowAttachmentPathsForBackup(
    String appDir,
  ) async {
    final taskFlowFiles = await _collectTaskFlowAttachmentKeys(const {
      'task_flows/flows.json',
      'task_flows/executions.json',
    });
    if (taskFlowFiles == null) {
      throw const DataManagementPreflightException(
        '无法读取任务流附件引用，已取消备份以避免遗漏任务文件。',
      );
    }
    final relativePaths = <String, String>{};
    for (final key in taskFlowFiles) {
      late final String relativePath;
      if (key.startsWith('attachments/')) {
        relativePath = key.substring('attachments/'.length);
      } else if (key.startsWith('temp_edited/')) {
        relativePath = p.posix.basename(key);
      } else {
        continue;
      }
      if (!(_isSafeRelativeArchivePath(relativePath))) {
        throw const DataManagementPreflightException('任务流包含无效附件路径，已取消备份。');
      }
      final sourcePath = await resolveSafeAttachmentSourcePath(
        appDir,
        'attachments/$relativePath',
      );
      if (sourcePath == null) {
        throw const DataManagementPreflightException('任务流包含无效附件路径，已取消备份。');
      }
      if (!(await File(sourcePath).exists())) {
        throw FileSystemException('任务流引用的附件不存在', sourcePath);
      }
      relativePaths[relativePath] = sourcePath;
    }
    return relativePaths;
  }

  static Future<Set<String>?> _collectChatAttachmentKeysStrict() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('conversations');
      if (raw == null) return <String>{};
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final appDir =
          kIsWeb || WebFileStore.isTestMode ? null : await AppStorage.directory;
      final keys = <String>{};

      String? canonicalKey(Object? value) {
        if (value is! String || value.isEmpty) return null;
        final slashPath = value.replaceAll('\\', '/');
        final normalized = p.posix.normalize(slashPath);
        if (normalized.startsWith('temp_edited/')) {
          return 'attachments/${p.posix.basename(normalized)}';
        }
        if (p.posix.isWithin('attachments', normalized)) return normalized;
        if (appDir != null && p.isAbsolute(value)) {
          final attachmentRoot = p.normalize(p.join(appDir, 'attachments'));
          final normalizedPath = p.normalize(value);
          if (p.isWithin(attachmentRoot, normalizedPath)) {
            final relative = p.relative(normalizedPath, from: attachmentRoot);
            final slashRelative = relative.split(p.separator).join('/');
            if (_isSafeRelativeArchivePath(slashRelative)) {
              return 'attachments/$slashRelative';
            }
          }
        }
        return null;
      }

      void collectAttachments(Object? value) {
        if (value == null) return;
        if (value is! List) {
          throw const FormatException('attachments is not a list');
        }
        for (final attachment in value) {
          if (attachment is! Map) {
            throw const FormatException('attachment is not an object');
          }
          for (final field in const ['storagePath', 'thumbnailPath']) {
            final rawPath = attachment[field];
            if (rawPath == null) continue;
            if (rawPath is! String) {
              throw const FormatException('attachment path is not a string');
            }
            final key = canonicalKey(rawPath);
            if (key != null) keys.add(key);
          }
        }
      }

      for (final conversation in decoded) {
        if (conversation is! Map) return null;
        final messages = conversation['messages'];
        if (messages != null) {
          if (messages is! List) return null;
          for (final message in messages) {
            if (message is! Map) return null;
            collectAttachments(message['attachments']);
          }
        }
        collectAttachments(conversation['draftAttachments']);
      }
      return keys;
    } catch (e) {
      debugPrint('无法安全收集聊天附件引用，保留任务附件: $e');
      return null;
    }
  }

  static Future<bool> _deleteAttachmentKeys(Set<String> keys) async {
    try {
      for (final key in keys) {
        if (!(key.startsWith('attachments/'))) continue;
        final relative = key.substring('attachments/'.length);
        if (!(_isSafeRelativeArchivePath(relative))) continue;
        if (kIsWeb || WebFileStore.isTestMode) {
          try {
            await (await DirectoryMode.store('attachments'))
                .delete(relative, fileOnly: true);
          } on DirectoryEntryUnavailable {
            // Already removed.
          }
        } else {
          final appDir = await AppStorage.directory;
          final file = File(
            p.joinAll([appDir, 'attachments', ...relative.split('/')]),
          );
          if (await file.exists()) await file.delete();
        }
      }
      return true;
    } catch (e) {
      debugPrint('删除任务流附件失败: $e');
      return false;
    }
  }

  /// 删除 [selection] 中选中类别的现有文件。
  ///
  /// 恢复"勾选即清空"与清除功能共用此方法。
  /// 返回是否有删除失败（调用方决定如何处理）：
  /// - 聊天附件：清理附件目录中未被未选中任务流引用的文件
  /// - 图片/音频/视频/文本：按当前数据库记录逐文件删除（Web/测试模式），
  ///   原生模式再整目录删除（清理无记录的孤儿文件）
  /// - 任务：删除任务记录、流程文件、任务流专属附件、CatCatch 文件和任务状态
  /// - Anki：关闭数据库连接后删除 collection.anki2、历史 anki/ 残留和本地媒体目录
  /// - 浏览器Cookies：默认删除 browser_cookies.json；恢复时可暂时保留
  /// [completeFileInventories] 为 null（清除操作）时可清理全部所选文件；
  /// 导入旧备份时仅清理归档清单证明完整的新增文件类别。
  static Future<bool> _deleteSelectedFiles(
    BackupSelection selection, {
    required Set<String> taskFlowAttachmentKeys,
    bool preserveBrowserCookieSnapshot = false,
    Set<String>? taskFilesToReplace,
    Set<String>? completeFileInventories,
    bool invalidateAnkiMigrationMarker = true,
    bool clearAnkiSyncIndexes = true,
  }) async {
    var deleteFailed = false;

    if (selection.includeMediaFiles) {
      if (DirectoryMode.unified) {
        try {
          final store = await DirectoryMode.store('files');
          final files = await store.scanFiles();
          final audioPaths = await _unifiedAudioPathsFor(store, files.keys);
          for (final relative in files.keys) {
            final selected = _unifiedSelectionIncludesPath(
                  relative,
                  selection,
                  audioPaths: audioPaths,
                ) ||
                (completeFileInventories?.contains(
                          _unifiedUnknownFilesArchivePrefix,
                        ) ==
                        true &&
                    !_unifiedPathIsKnownType(relative, audioPaths: audioPaths));
            if (selected) await store.delete(relative, fileOnly: true);
          }
          if (_unifiedSelectionIncludesAllLibraries(selection) &&
              (completeFileInventories == null ||
                  completeFileInventories.contains(
                    _unifiedUnknownFilesArchivePrefix,
                  ))) {
            final folders = <String>[];
            final pending = <String>[''];
            while (pending.isNotEmpty) {
              final parent = pending.removeLast();
              for (final entry in await store.list(parent)) {
                if (!entry.isFolder) continue;
                folders.add(entry.path);
                pending.add(entry.path);
              }
            }
            folders.sort(
              (left, right) =>
                  right.split('/').length.compareTo(left.split('/').length),
            );
            for (final folder in folders) {
              if ((await store.list(folder)).isEmpty) {
                await store.delete(folder, folderOnly: true);
              }
            }
          }
        } catch (error) {
          debugPrint('Could not clear unified directory library: $error');
          deleteFailed = true;
        }
      } else {
        for (final root in [
          if (selection.pictures) 'pictures',
          if (selection.audio) 'tts_audio',
          if (selection.videos) 'videos',
          if (selection.texts) 'texts',
        ]) {
          try {
            final store = await DirectoryMode.store(root);
            for (final entry in await store.list('')) {
              await store.delete(
                entry.path,
                fileOnly: !entry.isFolder,
                folderOnly: entry.isFolder,
              );
            }
          } catch (error) {
            debugPrint('Could not clear directory library $root: $error');
            deleteFailed = true;
          }
        }
      }
      if (selection.chatRecordsAndAttachments) {
        try {
          final store = await DirectoryMode.store('attachments');
          final keep =
              taskFlowAttachmentKeys.map(_comparableAttachmentPath).toSet();
          for (final path in (await store.scanFiles()).keys) {
            if (keep.contains(_comparableAttachmentPath('attachments/$path')))
              continue;
            await store.delete(path, fileOnly: true);
          }
        } catch (error) {
          debugPrint('Could not clear directory attachments: $error');
          deleteFailed = true;
        }
      }
      if (selection.audio &&
          (completeFileInventories == null ||
              completeFileInventories.contains(DataParts.audio))) {
        if (!(await _deleteStoredDirectory(_audioDraftsDirectory))) {
          deleteFailed = true;
        }
        if (!(await _deleteRootAudioRecordingDrafts())) deleteFailed = true;
      }
    }

    // 任务文件
    if (selection.tasks) {
      final taskFiles = taskFilesToReplace ??
          const {
            'synthesis/tasks.json',
            'catcatch/tasks.json',
            'background/tasks.json',
            'task_flows/flows.json',
            'task_flows/executions.json',
            'task_state/task_list_last_read.json',
            'task_state/app_launches.json',
          };
      const executionsFile = 'task_flows/executions.json';
      final cleanupReplacedExecutionArtifacts =
          selection.includeMediaFiles && taskFiles.contains(executionsFile);
      final replacedExecutionIds = cleanupReplacedExecutionArtifacts
          ? await _taskFlowExecutionIdsToReplace()
          : const <String>{};
      if (cleanupReplacedExecutionArtifacts && replacedExecutionIds == null) {
        deleteFailed = true;
      }
      if (!selection.chatRecordsAndAttachments &&
          selection.includeMediaFiles &&
          (completeFileInventories == null ||
              completeFileInventories.contains(DataParts.tasks))) {
        final replacedTaskFlows = taskFiles.intersection(const {
          'task_flows/flows.json',
          'task_flows/executions.json',
        });
        final oldTaskAttachments = await _collectTaskFlowAttachmentKeys(
          replacedTaskFlows,
        );
        final chatAttachments = await _collectChatAttachmentKeysStrict();
        if (oldTaskAttachments != null && chatAttachments != null) {
          final protectedAttachments = {
            ...chatAttachments,
            ...taskFlowAttachmentKeys,
          }.map(_comparableAttachmentPath).toSet();
          final taskOnlyAttachments = oldTaskAttachments
              .where(
                (key) => !protectedAttachments.contains(
                  _comparableAttachmentPath(key),
                ),
              )
              .toSet();
          if (!(await _deleteAttachmentKeys(taskOnlyAttachments))) {
            deleteFailed = true;
          }
        }
      }
      if (taskFiles.contains('synthesis/tasks.json') &&
          !await _deleteFile('synthesis', 'tasks.json')) {
        deleteFailed = true;
      }
      if (taskFiles.contains('catcatch/tasks.json') &&
          !await _deleteFile('catcatch', 'tasks.json')) {
        deleteFailed = true;
      }
      if (taskFiles.contains('background/tasks.json') &&
          !await _deleteFile('background', 'tasks.json')) {
        deleteFailed = true;
      }
      if (taskFiles.contains('task_flows/flows.json') &&
          !await _deleteFile('task_flows', 'flows.json')) {
        deleteFailed = true;
      }
      if (taskFiles.contains(executionsFile) &&
          (!cleanupReplacedExecutionArtifacts ||
              replacedExecutionIds != null)) {
        if (await _deleteFile('task_flows', 'executions.json')) {
          if (await _deleteTaskFlowTemporaryArtifacts(
            replacedExecutionIds ?? const <String>{},
          )) {
            deleteFailed = true;
          }
        } else {
          deleteFailed = true;
        }
      }
      if (taskFiles.contains('task_state/task_list_last_read.json') &&
          !await _deleteFile('', 'task_list_last_read.json')) {
        deleteFailed = true;
      }
      if (taskFiles.contains('task_state/app_launches.json') &&
          !await _deleteFile('', 'app_launches.json')) {
        deleteFailed = true;
      }
      if (selection.includeMediaFiles &&
          (completeFileInventories == null ||
              completeFileInventories.contains(DataParts.tasks)) &&
          !await _deleteDirectory('catcatch/completed')) {
        deleteFailed = true;
      }
      if (selection.includeMediaFiles &&
          (completeFileInventories == null ||
              completeFileInventories.contains(DataParts.tasks))) {
        for (final subdirectory in _catCatchRuntimeSubdirectories) {
          if (!(await _deleteStoredDirectory('catcatch/$subdirectory'))) {
            deleteFailed = true;
          }
        }
      }
    }

    // Anki 闪卡数据库
    // 先关闭可能打开的数据库连接（Windows 上文件被占用时无法删除），
    // 实际数据库位于应用数据目录根目录 collection.anki2；
    // 同时清理历史恢复写入的 anki/collection.anki2 残留文件。
    if (selection.ankiData) {
      await AnkiDatabase.closeOpenedInstance();
      if (invalidateAnkiMigrationMarker) {
        await _invalidateAnkiSyncMetadataMigrationMarker();
      }
      if (!(await _deleteFile('', 'collection.anki2'))) deleteFailed = true;
      if (!(await _deleteFile('anki', 'collection.anki2'))) deleteFailed = true;
      if (selection.includeMediaFiles &&
          (completeFileInventories == null ||
              completeFileInventories.contains(DataParts.anki))) {
        final mediaDirectoryDeleted = await _deleteDirectory(
          'collection.media',
        );
        if (!(mediaDirectoryDeleted)) deleteFailed = true;
        if (clearAnkiSyncIndexes &&
            mediaDirectoryDeleted &&
            !kIsWeb &&
            !WebFileStore.isTestMode) {
          try {
            await AnkiMediaSync.clearSyncIndexes(
              documentsPath: await AppStorage.directory,
            );
          } catch (e) {
            debugPrint('删除 Anki 媒体同步索引失败: $e');
            deleteFailed = true;
          }
        }
      }
    }

    // 浏览器Cookies持久化数据
    if (selection.browserCookies) {
      if (!(preserveBrowserCookieSnapshot)) {
        if (!(await _deleteFile('', 'browser_cookies.json'))) {
          deleteFailed = true;
        }
        await BrowserCookieService.clearBackupRestorePending();
      }
    }

    return deleteFailed;
  }

  // ================================================================
  // 测试辅助方法（@visibleForTesting）
  // ================================================================

  /// 公开 [_buildBackupBytes] 供测试使用。
  @visibleForTesting
  static Future<Uint8List> buildBackupBytesForTest({
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
    AttachmentExportCheck? attachmentCheck,
    BackupSelection selection = BackupSelection.all,
  }) =>
      _buildBackupBytes(
        attachmentCheck: attachmentCheck,
        onProgress: onProgress,
        isCancelled: isCancelled,
        selection: selection,
      );

  /// 公开流式备份的同步构建核心供测试使用（大文件路径）。
  ///
  /// 生产环境该函数在后台 isolate 中执行；测试中直接同步调用，
  /// 验证大文件 ZIP 构建的正确性与内存安全（store 模式流式写入）。
  @visibleForTesting
  static void createBackupStreamingSyncForTest({
    required Map<String, String> jsonFiles,
    required Map<String, Uint8List> memoryFiles,
    required List<List<String>> diskFiles,
    required String outputPath,
  }) {
    _createBackupStreamingSync(jsonFiles, memoryFiles, diskFiles, outputPath);
  }

  /// 公开 [_restoreFromBytes] 供测试使用。
  @visibleForTesting
  static Future<void> restoreFromBytesForTest(
    Uint8List bytes, {
    void Function(double progress)? onProgress,
    BackupSelection selection = BackupSelection.all,
    bool skipMissingCategories = false,
    bool skipPostRestoreMigration = false,
  }) async {
    await _restoreFromBytes(
      bytes,
      onProgress: onProgress,
      selection: selection,
      skipMissingCategories: skipMissingCategories,
      skipPostRestoreMigration: skipPostRestoreMigration,
    );
  }

  @visibleForTesting
  static Future<void> reconcileRestoredTaskOutputVersionsForTest(
    BackupSelection selection,
  ) =>
      _reconcileRestoredTaskOutputVersions(selection);

  /// 公开 [_restoreDatabaseFromJson] 供测试使用。
  @visibleForTesting
  static Future<void> restoreDatabaseFromJsonForTest(
    String json, {
    BackupSelection selection = BackupSelection.all,
  }) =>
      _restoreDatabaseFromJson(
        jsonDecode(json) as Map<String, dynamic>,
        selection: selection,
      );

  @visibleForTesting
  static bool hasAllMediaFilesForTest({
    required Map<String, dynamic> dbData,
    required Set<String> archiveEntries,
    required String recordsKey,
    required String directory,
    required String defaultExtension,
  }) =>
      _hasAllMediaFiles(
        dbData: dbData,
        archiveEntries: archiveEntries,
        recordsKey: recordsKey,
        directory: directory,
        defaultExtension: defaultExtension,
      );
}

// ====================================================================
// 备份计划 — 主 isolate 收集，后台 isolate 执行
// ====================================================================

Map<String, String> _encodeBackupPreferenceGroups(
  Map<String, Object?> values,
  List<String> chatKeys,
  List<String> settingsKeys,
) =>
    {
      'chat_data': jsonEncode({
        for (final key in chatKeys)
          if (values.containsKey(key)) key: values[key],
      }),
      'settings': jsonEncode({
        for (final key in settingsKeys)
          if (values.containsKey(key)) key: values[key],
      }),
    };

/// 备份计划：主 isolate 收集的数据与文件清单。
///
/// 所有字段都必须是可发送类型（Isolate.run 的闭包捕获项），
/// 因此磁盘文件用 [List<List<String>>]（[归档路径, 源文件路径]）而非
/// 自定义类。
class _BackupPlan {
  /// 归档内的小型 JSON 文件（manifest / 偏好设置 / 数据库清单等）。
  final Map<String, String> jsonFiles;

  /// 内存字节文件（Web/测试模式下的媒体文件）。
  final Map<String, Uint8List> memoryFiles;

  /// 磁盘文件（[归档路径, 源文件路径]），写入时流式读取。
  final List<List<String>> diskFiles;

  const _BackupPlan({
    required this.jsonFiles,
    required this.memoryFiles,
    required this.diskFiles,
  });
}

/// 同步构建 ZIP（store 模式，磁盘到磁盘流式写入）。
///
/// 顶层函数（非方法），供 [Isolate.run] 在后台 isolate 执行 ——
/// 大文件（数百 MB）的 CRC32 计算与分块读写都在后台完成，
/// 主 isolate 只 await，UI 帧渲染完全不受影响。
///
/// [isCancelled] 仅在测试/回退路径（调用方 isolate 同步执行）时传入；
/// 后台 isolate 模式下为 null（跨 isolate 无法共享闭包状态，取消检查
/// 由调用方在 isolate 启动前后完成）。
///
/// 使用 [ZipEncoder] + 自定义文件流，store 模式（不压缩）逐个文件写入
/// 磁盘。deflate 压缩模式下 [ZipEncoder] 会通过 [OutputMemoryStream]
/// 将每个文件的压缩结果完整缓存在内存中（一个大视频文件就足以 OOM），
/// 因此使用 store 模式（[CompressionType.none]）配合
/// [_FileInputStream]/[_FileOutputStream]，确保文件数据直接从磁盘流经
/// ZIP 写入目标文件，不经过任何内存缓冲。
///
/// 峰值内存：O(最大单文件的分块读取缓冲 64KB + CRC32 计算缓冲 1MB)，
/// 不随备份文件数量或单文件大小增长。
void _createBackupStreamingSync(
  Map<String, String> jsonFiles,
  Map<String, Uint8List> memoryFiles,
  List<List<String>> diskFiles,
  String outputPath, {
  bool Function()? isCancelled,
}) {
  final expectedFileSizes = BackupService._plannedFileSizes(jsonFiles);
  void checkCancelled() {
    if (isCancelled != null && isCancelled()) {
      throw const BackupCancelledException();
    }
  }

  // 使用 ZipEncoder + 自定义文件输出流（store 模式，无压缩内存缓冲）
  final output = _FileOutputStream(outputPath);
  final encoder = ZipEncoder();
  encoder.startEncode(output);

  try {
    // 1. 内存 JSON 文件（manifest / 偏好设置 / 数据库清单）
    for (final entry in jsonFiles.entries) {
      BackupService._addInMemoryFile(encoder, entry.key, entry.value);
      checkCancelled();
    }

    // 2. 内存字节文件（Web/测试模式的媒体文件）
    for (final entry in memoryFiles.entries) {
      final data = entry.value;
      final af = ArchiveFile(entry.key, data.length, data);
      af.compression = CompressionType.none;
      encoder.add(af);
      checkCancelled();
    }

    // 3. 磁盘文件 — 直接从磁盘流式读取，不加载到内存
    for (final entry in diskFiles) {
      final archiveName = entry[0];
      final sourcePath = entry[1];
      final file = File(sourcePath);
      final hasExpectedSize = expectedFileSizes.containsKey(archiveName);
      if (!(file.existsSync())) {
        if (hasExpectedSize) {
          throw FileSystemException(
            'A file listed in the backup inventory is missing.',
            sourcePath,
          );
        }
        debugPrint('[BackupService] skipping missing backup file: $sourcePath');
        checkCancelled();
        continue;
      }
      final expectedSize = expectedFileSizes[archiveName];
      if (hasExpectedSize && file.lengthSync() != expectedSize) {
        throw FileSystemException(
          'A file changed after its backup inventory was captured.',
          sourcePath,
        );
      }
      final input = _FileInputStream(sourcePath);
      if (hasExpectedSize && input.length != expectedSize) {
        input.closeSync();
        throw FileSystemException(
          'A file changed while the backup was being prepared.',
          sourcePath,
        );
      }
      final af = ArchiveFile.stream(archiveName, input);
      af.compression = CompressionType.none;
      final sink = _BackupDigestSink();
      if (entry.length > 2) output.digest = md5.startChunkedConversion(sink);
      encoder.add(af);
      if (output.digest != null) {
        output.digest!.close();
        output.digest = null;
        if (sink.value.toString() != entry[2]) {
          throw StateError('Attachment changed during backup. Please retry.');
        }
      }
      checkCancelled();
    }

    // 4. 完成编码
    encoder.endEncode();
  } catch (_) {
    output.closeSync();
    rethrow;
  }
  output.closeSync();
}

/// 从磁盘流式读取的 [InputStream] 实现（不将整个文件加载到内存）。
///
/// 每次以 [kChunkSize] 大小分块读取，配合 store 模式 ZIP 编码，
/// 确保单文件处理的内存峰值仅为块大小，不随文件大小增长。
class _FileInputStream extends InputStream {
  static const int kChunkSize = 65536;

  final RandomAccessFile _file;
  final int _fileLength;
  int _pos = 0;

  _FileInputStream(String path)
      : _file = File(path).openSync(),
        _fileLength = File(path).lengthSync(),
        super(byteOrder: ByteOrder.littleEndian);

  @override
  int get position => _pos;

  @override
  set position(int v) {
    _pos = v;
    _file.setPositionSync(v);
  }

  @override
  int get length => _fileLength;

  @override
  bool get isEOS => _pos >= _fileLength;

  @override
  bool open() => true;

  @override
  Future<void> close() async => _file.closeSync();

  @override
  void closeSync() => _file.closeSync();

  @override
  void reset() => position = 0;

  @override
  void setPosition(int v) => position = v;

  @override
  void rewind([int length = 1]) => position = _pos - length;

  @override
  void skip(int length) => position = _pos + length;

  @override
  InputStream subset({int? position, int? length, int? bufferSize}) {
    final pos = position ?? _pos;
    final len = length ?? (_fileLength - pos);
    final saved = _pos;
    _file.setPositionSync(pos);
    final data = _file.readSync(len);
    _file.setPositionSync(saved);
    return InputMemoryStream(data);
  }

  @override
  int readByte() {
    _pos++;
    return _file.readByteSync();
  }

  @override
  Uint8List toUint8List() {
    final remaining = _fileLength - _pos;
    final data = _file.readSync(remaining);
    _pos = _fileLength;
    return data;
  }
}

/// 流式写入 ZIP 文件的 [OutputStream] 实现（不将整个 ZIP 保留在内存）。
class _FileOutputStream extends OutputStream {
  ByteConversionSink? digest;
  final RandomAccessFile _file;
  int _length = 0;

  _FileOutputStream(String path)
      : _file = File(path).openSync(mode: FileMode.write),
        super(byteOrder: ByteOrder.littleEndian);

  @override
  int get length => _length;

  @override
  void clear() => _length = 0;

  @override
  void flush() {}

  @override
  void writeByte(int value) {
    _file.writeByteSync(value);
    _length++;
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final len = length ?? bytes.length;
    _file.writeFromSync(bytes, 0, len);
    _length += len;
  }

  @override
  void writeStream(InputStream stream) {
    const int chunkSize = _FileInputStream.kChunkSize;
    while (!stream.isEOS) {
      final count = chunkSize < stream.length ? chunkSize : stream.length;
      final chunk = stream.readBytes(count).toUint8List();
      digest?.add(chunk);
      _file.writeFromSync(chunk);
      _length += chunk.length;
    }
  }

  @override
  Uint8List subset(int start, [int? end]) => Uint8List(0); // 流式写入不支持随机读取

  @override
  Future<void> close() async => _file.closeSync();

  @override
  void closeSync() => _file.closeSync();
}

// ====================================================================
// 流式恢复 — ZIP 中央目录解析 + 条目分块解压落盘
// ====================================================================

/// 恢复时跳过/映射的归档条目集合（内存版与流式版恢复共用）。
const Set<String> _restoreSkipFiles = {
  'manifest.json',
  'directory_manifest.json',
  'stroom_manifest.json',
  'database/manifest_data.json',
  'preferences.json',
  'chat_data.json',
  'settings.json',
  _browserCookieArchivePath,
  _legacyBrowserCookieArchivePath,
};

const String _browserCookieArchivePath = 'browser_cookies.json';
const String _legacyBrowserCookieArchivePath = 'browser_data/cookies.json';

bool _hasBrowserCookieArchiveEntry(Set<String> entries) =>
    entries.contains(_browserCookieArchivePath) ||
    entries.contains(_legacyBrowserCookieArchivePath);

/// 恢复时识别的存储目录（兼容新旧两种路径格式）。
const List<String> _restoreKnownDirs = [
  'pictures',
  'tts_audio',
  'audio_drafts',
  'videos',
  'texts',
  'attachments',
  'synthesis',
  'catcatch',
  'background',
  'task_flows',
  'anki',
  'task_state',
  'task_flow_attachments',
  'task_flow_temporary',
];

/// 根据 selection 决定哪些目录需要恢复。
///
/// v1 格式：attachments 由旧的 conversations 标志控制（因为 v1 的
/// conversations 包含了设置+聊天记录，不包含附件），但为了兼容，
/// v1 导入时 attachments 由 chatRecordsAndAttachments 控制。
bool _shouldRestoreDir(String dir, BackupSelection selection) {
  switch (dir) {
    case 'pictures':
      return selection.pictures && selection.includeMediaFiles;
    case 'tts_audio':
    case 'audio_drafts':
      return selection.audio && selection.includeMediaFiles;
    case 'videos':
      return selection.videos && selection.includeMediaFiles;
    case 'texts':
      return selection.texts && selection.includeMediaFiles;
    case 'synthesis':
    case 'catcatch':
    case 'background':
    case 'task_flows':
      return selection.tasks;
    case 'task_state':
      return selection.tasks;
    case 'task_flow_attachments':
    case 'task_flow_temporary':
      return selection.tasks && selection.includeMediaFiles;
    case 'attachments':
      return selection.chatRecordsAndAttachments && selection.includeMediaFiles;
    case 'anki':
      return selection.ankiData;
    default:
      return false;
  }
}

/// 备份元数据校验结果（[_restoreFromBytes] / [_restoreFromZipFile] 共用）。
class _RestoreMetadata {
  final bool isV1;
  final bool isDirectoryArchive;
  final Map<String, List<String>> directoryFolders;
  final bool restoreChatPreferences;
  final Map<String, dynamic>? dbData;
  final Map<String, dynamic>? v1Prefs;
  final Map<String, dynamic>? chatPrefs;
  final Map<String, dynamic>? settingsPrefs;
  final BackupSelection restoreSelection;
  final Set<String> taskFilesToReplace;
  final Set<String> completeFileInventories;
  final List<String> skippedLabels;
  final Map<String, int>? dataPartVersions;
  final Uint8List? browserCookiesData;

  const _RestoreMetadata({
    required this.isV1,
    this.isDirectoryArchive = false,
    this.directoryFolders = const {},
    required this.restoreChatPreferences,
    required this.restoreSelection,
    required this.taskFilesToReplace,
    required this.completeFileInventories,
    required this.skippedLabels,
    required this.dataPartVersions,
    this.browserCookiesData,
    this.dbData,
    this.v1Prefs,
    this.chatPrefs,
    this.settingsPrefs,
  });
}

/// ZIP 中央目录条目信息（流式恢复用）。
class _ZipEntryInfo {
  final String name;
  final int compressionMethod;
  final int compressedSize;
  final int uncompressedSize;
  final int crc32;
  final int localHeaderOffset;

  const _ZipEntryInfo({
    required this.name,
    required this.compressionMethod,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.crc32,
    required this.localHeaderOffset,
  });
}

/// 流式 ZIP 读取器：只解析中央目录（文件末尾小块），条目内容按
/// 64KB 分块从磁盘读取 —— store 直接复制、deflate 流式解压，
/// 峰值内存 O(块大小)，不随备份体积增长。
///
/// 与 archive 包的 [ZipDecoder] 相对：decodeStream 会把每个条目的
/// 压缩数据急切读进内存（zip_file.dart: `_rawContent = readBytes(...)`），
/// 大备份（数百 MB 视频）在手动导入时必然 OOM。
class _BackupDigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

class _ZipStreamReader {
  static const int kChunkSize = 65536;

  /// 元数据文件（manifest / 数据库清单 / 偏好设置）的合理尺寸上限；
  /// 超过即视为损坏，防止恶意/损坏条目声明超大尺寸拖垮内存。
  static const int _maxMetaFileBytes = 64 * 1024 * 1024;

  static const int _localHeaderSignature = 0x04034b50;
  static const int _centralDirSignature = 0x02014b50;
  static const int _zip64EocdLocatorSignature = 0x07064b50;
  static const int _zip64EocdSignature = 0x06064b50;
  static const int _zip64ExtraId = 0x0001;

  /// 条目数上限（防止损坏文件声称天文数字的条目导致空转）。
  static const int _maxEntryCount = 1000000;

  final RandomAccessFile _file;
  final List<_ZipEntryInfo> _entries;
  final Map<String, _ZipEntryInfo> _byName;

  _ZipStreamReader._fromFile(this._file, this._entries)
      : _byName = {for (final e in _entries) e.name: e};

  /// 解析 [path] 指向的 ZIP 文件。结构损坏时抛 [FormatException]
  /// （由调用方包装为 [BackupValidationException]）。
  factory _ZipStreamReader(String path) {
    final file = File(path).openSync();
    try {
      return _ZipStreamReader._fromFile(file, _readCentralDirectory(file));
    } catch (_) {
      file.closeSync();
      rethrow;
    }
  }

  List<_ZipEntryInfo> get entries => _entries;

  void close() => _file.closeSync();

  String? entryFingerprint(String name) {
    final entry = _byName[name];
    if (entry == null) return null;
    final digestSink = _BackupDigestSink();
    final input = sha256.startChunkedConversion(digestSink);
    extractEntry(entry, input.add);
    input.close();
    return digestSink.value.toString();
  }

  /// 读取单个条目内容（仅限小型元数据文件）。
  ///
  /// 实际解压字节数超出 [_maxMetaFileBytes] 即抛 [_RestoreEntryCorruptException]
  /// （防 zip 炸弹：声明的尺寸可以撒谎，实际输出必须受控）。
  Uint8List? readMetaFile(String name) {
    final entry = _byName[name];
    if (entry == null) return null;
    if (entry.uncompressedSize > _maxMetaFileBytes) {
      throw const _RestoreEntryCorruptException('元数据文件尺寸异常');
    }
    final builder = BytesBuilder(copy: false);
    var total = 0;
    extractEntry(entry, (chunk) {
      total += chunk.length;
      if (total > _maxMetaFileBytes) {
        throw const _RestoreEntryCorruptException('元数据文件解压后超出安全上限');
      }
      builder.add(chunk);
    });
    return builder.takeBytes();
  }

  /// 把条目内容分块推送给 [onChunk]（同步执行，块内不持有状态）。
  ///
  /// 条目损坏（本地头签名错误、数据截断、解压失败、不支持的压缩方式、
  /// 解压尺寸与声明不符）时抛 [_RestoreEntryCorruptException]：
  /// - 校验期调用方（[_restoreFromZipFile] 元数据读取和条目预检）包装为
  ///   [BackupValidationException]（未删除任何数据）；
  /// - 删除之后的恢复循环直接传播（恢复可能已部分完成）。
  void extractEntry(
    _ZipEntryInfo entry,
    void Function(Uint8List chunk) onChunk,
  ) {
    // 定位条目数据区：本地头（30 字节固定）+ 文件名 + extra 之后。
    // 条目在备份中的存储方式由中央目录的尺寸字段决定（archive 包的
    // 写入器不会使用 data descriptor，尺寸总是已知）。
    try {
      _file.setPositionSync(entry.localHeaderOffset);
      final localHeader = _readExact(_file, 30);
      if (_le32(localHeader, 0) != _localHeaderSignature) {
        throw const _RestoreEntryCorruptException('本地头损坏');
      }
      final nameLen = _le16(localHeader, 26);
      final extraLen = _le16(localHeader, 28);
      final dataOffset = entry.localHeaderOffset + 30 + nameLen + extraLen;
      _file.setPositionSync(dataOffset);

      var remaining = entry.compressedSize;
      final checksum = _ZipCrc32();
      if (entry.compressionMethod == 0) {
        // store：直接分块复制，不经内存缓冲。
        // store 条目压缩尺寸必须等于解压尺寸 —— 计数核对，防止
        // 声明的 uncompressedSize 与实际数据不符时静默恢复半个文件。
        var written = 0;
        while (remaining > 0) {
          final n = remaining < kChunkSize ? remaining : kChunkSize;
          final chunk = _readExact(_file, n);
          checksum.add(chunk);
          onChunk(chunk);
          written += chunk.length;
          remaining -= chunk.length;
        }
        if (written != entry.uncompressedSize) {
          throw _RestoreEntryCorruptException(
            '条目 ${entry.name} 尺寸不符 '
            '(实际 $written / 声明 ${entry.uncompressedSize})',
          );
        }
        _verifyChecksum(entry, checksum.value);
      } else if (entry.compressionMethod == 8) {
        // deflate：raw inflate 流式解压（dart:io zlib 分块转换）。
        // dart:io 对截断的 deflate 流不报错，只输出已解压的部分 ——
        // 必须按中央目录声明的 uncompressedSize 核对实际输出字节数，
        // 否则损坏的备份会静默恢复出截断的文件。
        var outputBytes = 0;
        final decoder = ZLibDecoder(raw: true);
        final conversion = decoder.startChunkedConversion(
          _ChunkSink((chunk) {
            outputBytes += chunk.length;
            checksum.add(chunk);
            onChunk(chunk);
          }),
        );
        try {
          while (remaining > 0) {
            final n = remaining < kChunkSize ? remaining : kChunkSize;
            final chunk = _readExact(_file, n);
            conversion.add(chunk);
            remaining -= chunk.length;
          }
          // close 也可能在流末尾报错（截断/损坏），必须在 try 内
          conversion.close();
        } catch (e) {
          debugPrint('[BackupService] 条目 ${entry.name} 解压失败: $e');
          throw _RestoreEntryCorruptException('条目 ${entry.name} 解压失败 ($e)');
        }
        if (outputBytes != entry.uncompressedSize) {
          throw _RestoreEntryCorruptException(
            '条目 ${entry.name} 解压尺寸不符 '
            '(实际 $outputBytes / 声明 ${entry.uncompressedSize})',
          );
        }
        _verifyChecksum(entry, checksum.value);
      } else {
        throw _RestoreEntryCorruptException(
          '条目 ${entry.name} 使用不支持的'
          '压缩方式 (${entry.compressionMethod})',
        );
      }
    } on FormatException catch (e) {
      // _readExact 的截断/结构错误：统一为条目损坏
      throw _RestoreEntryCorruptException('条目 ${entry.name} 数据不完整 ($e)');
    }
  }

  static void _verifyChecksum(_ZipEntryInfo entry, int actual) {
    if (actual != entry.crc32) {
      throw _RestoreEntryCorruptException('条目 ${entry.name} CRC32 校验失败');
    }
  }

  // ---- 中央目录解析 ----

  static List<_ZipEntryInfo> _readCentralDirectory(RandomAccessFile file) {
    final fileLength = file.lengthSync();
    if (fileLength < 22) {
      throw const FormatException('文件过小，不是有效的 ZIP 归档');
    }

    // 1. 定位 EOCD：文件末尾最多 64KB+22 字节内反向搜索签名。
    //    注释可长达 65535 字节，故搜索窗口 = 64KB + EOCD 固定长度。
    final tailLen = fileLength < kChunkSize + 22 ? fileLength : kChunkSize + 22;
    file.setPositionSync(fileLength - tailLen);
    final tail = file.readSync(tailLen);

    int? eocdRelOffset;
    for (var i = tail.length - 22; i >= 0; i--) {
      if (tail[i] == 0x50 &&
          tail[i + 1] == 0x4b &&
          tail[i + 2] == 0x05 &&
          tail[i + 3] == 0x06) {
        final commentLen = _le16(tail, i + 20);
        // EOCD 记录必须正好延伸到文件末尾
        if (i + 22 + commentLen == tail.length) {
          eocdRelOffset = i;
          break;
        }
      }
    }
    if (eocdRelOffset == null) {
      throw const FormatException('找不到 ZIP 中央目录（EOCD）');
    }
    final eocdOffset = (fileLength - tailLen) + eocdRelOffset;

    var entryCount = _le16(tail, eocdRelOffset + 10);
    var cdSize = _le32(tail, eocdRelOffset + 12);
    var cdOffset = _le32(tail, eocdRelOffset + 16);

    // 2. ZIP64：EOCD 任一字段满值时读取 zip64 EOCD（位于 EOCD 前
    //    20 字节的定位器指向它）。
    //    注意：entryCount == 0xFFFF 同时是"恰好 65535 个条目"的合法
    //    编码 —— 定位器签名不匹配时回退到 32 位值，而不是报错。
    if (entryCount == 0xFFFF ||
        cdSize == 0xFFFFFFFF ||
        cdOffset == 0xFFFFFFFF) {
      final locatorPos = eocdOffset - 20;
      if (locatorPos >= 0) {
        file.setPositionSync(locatorPos);
        final locator = _readExact(file, 20);
        if (_le32(locator, 0) == _zip64EocdLocatorSignature) {
          final zip64EocdPos = _le64(locator, 8);
          if (zip64EocdPos < 0 || zip64EocdPos >= fileLength) {
            throw const FormatException('ZIP64 EOCD 偏移异常');
          }
          file.setPositionSync(zip64EocdPos);
          final zip64Eocd = _readExact(file, 56);
          if (_le32(zip64Eocd, 0) != _zip64EocdSignature) {
            throw const FormatException('ZIP64 EOCD 签名错误');
          }
          entryCount = _le64(zip64Eocd, 32);
          cdSize = _le64(zip64Eocd, 40);
          cdOffset = _le64(zip64Eocd, 48);
        }
      }
    }
    // 64 位值不允许为负（≥2^63 的尺寸/偏移不是合法 ZIP 数据）
    if (entryCount < 0 || cdSize < 0 || cdOffset < 0) {
      throw const FormatException('ZIP64 字段溢出（负数）');
    }
    if (entryCount > _maxEntryCount) {
      throw FormatException('ZIP 条目数异常: $entryCount');
    }
    // 中央目录必须位于文件内（APPNOTE 4.3.16 边界校验）
    if (cdOffset > eocdOffset || cdOffset + cdSize > eocdOffset) {
      throw const FormatException('中央目录超出文件范围');
    }

    // 3. 中央目录条目（固定 46 字节头 + 文件名 + extra + 注释）。
    file.setPositionSync(cdOffset);
    final entries = <_ZipEntryInfo>[];
    for (var i = 0; i < entryCount; i++) {
      final header = _readExact(file, 46);
      if (_le32(header, 0) != _centralDirSignature) {
        throw FormatException('中央目录条目 $i 签名错误');
      }
      final method = _le16(header, 10);
      final crc32 = _le32(header, 16);
      var compSize = _le32(header, 20);
      var uncompSize = _le32(header, 24);
      final nameLen = _le16(header, 28);
      final extraLen = _le16(header, 30);
      final commentLen = _le16(header, 32);
      var localOffset = _le32(header, 42);

      final nameBytes = _readExact(file, nameLen);
      final extraBytes = _readExact(file, extraLen);
      _readExact(file, commentLen); // 丢弃注释

      // ZIP64 extra（id 0x0001）：值按 [uncompressed(8), compressed(8),
      // offset(8), disk(4)] 顺序出现，只包含被置满值的字段。
      if (compSize == 0xFFFFFFFF ||
          uncompSize == 0xFFFFFFFF ||
          localOffset == 0xFFFFFFFF) {
        final zip64 = _parseZip64Extra(
          extraBytes,
          needUncompressed: uncompSize == 0xFFFFFFFF,
          needCompressed: compSize == 0xFFFFFFFF,
          needOffset: localOffset == 0xFFFFFFFF,
        );
        if (uncompSize == 0xFFFFFFFF) uncompSize = zip64.$1!;
        if (compSize == 0xFFFFFFFF) compSize = zip64.$2!;
        if (localOffset == 0xFFFFFFFF) localOffset = zip64.$3!;
      }
      // 64 位值不允许为负（≥2^63 不是合法尺寸/偏移）；负的压缩尺寸
      // 会让分块循环被跳过、静默恢复出空文件。
      if (compSize < 0 || uncompSize < 0 || localOffset < 0) {
        throw FormatException('条目 $i ZIP64 字段溢出（负数）');
      }

      entries.add(
        _ZipEntryInfo(
          name: utf8.decode(nameBytes, allowMalformed: true),
          compressionMethod: method,
          compressedSize: compSize,
          uncompressedSize: uncompSize,
          crc32: crc32,
          localHeaderOffset: localOffset,
        ),
      );
    }
    return entries;
  }

  /// 解析条目 extra 字段中的 ZIP64 数据。
  ///
  /// 每个字段读取前做边界检查（extra 声明的尺寸可能小于实际需要的
  /// 字段），字段值不允许为负（≥2^63 不是合法尺寸）。
  static (int?, int?, int?) _parseZip64Extra(
    Uint8List extra, {
    required bool needUncompressed,
    required bool needCompressed,
    required bool needOffset,
  }) {
    var i = 0;
    while (i + 4 <= extra.length) {
      final id = _le16(extra, i);
      final size = _le16(extra, i + 2);
      final dataStart = i + 4;
      if (id == _zip64ExtraId) {
        var p = dataStart;
        int? uncompressed;
        int? compressed;
        int? offset;
        if (needUncompressed) {
          // 同时核对声明的字段尺寸与实际缓冲区边界（声明可以撒谎）
          if (p + 8 > extra.length || p + 8 > dataStart + size) {
            throw const FormatException('ZIP64 extra 字段截断');
          }
          uncompressed = _le64(extra, p);
          p += 8;
        }
        if (needCompressed) {
          if (p + 8 > extra.length || p + 8 > dataStart + size) {
            throw const FormatException('ZIP64 extra 字段截断');
          }
          compressed = _le64(extra, p);
          p += 8;
        }
        if (needOffset) {
          if (p + 8 > extra.length || p + 8 > dataStart + size) {
            throw const FormatException('ZIP64 extra 字段截断');
          }
          offset = _le64(extra, p);
          p += 8;
        }
        if ((uncompressed != null && uncompressed < 0) ||
            (compressed != null && compressed < 0) ||
            (offset != null && offset < 0)) {
          throw const FormatException('ZIP64 extra 字段溢出（负数）');
        }
        return (uncompressed, compressed, offset);
      }
      i = dataStart + size;
    }
    throw const FormatException('缺少 ZIP64 extra 字段');
  }

  /// 精确读取 [count] 字节；文件提前结束时抛 [FormatException]
  /// （防止损坏条目声明的尺寸与实际数据不符时无限循环）。
  static Uint8List _readExact(RandomAccessFile file, int count) {
    final builder = BytesBuilder(copy: false);
    var remaining = count;
    while (remaining > 0) {
      final chunk = file.readSync(remaining);
      if (chunk.isEmpty) {
        throw const FormatException('文件提前结束（ZIP 结构不完整）');
      }
      builder.add(chunk);
      remaining -= chunk.length;
    }
    return builder.takeBytes();
  }

  // ---- 小端读取 ----

  static int _le16(Uint8List b, int offset) => b[offset] | (b[offset + 1] << 8);

  static int _le32(Uint8List b, int offset) =>
      b[offset] |
      (b[offset + 1] << 8) |
      (b[offset + 2] << 16) |
      (b[offset + 3] << 24);

  static int _le64(Uint8List b, int offset) {
    final lo = _le32(b, offset);
    final hi = _le32(b, offset + 4);
    return (hi << 32) | lo;
  }
}

/// Incremental CRC32 calculation for validating streamed ZIP entries.
class _ZipCrc32 {
  static final List<int> _table = List<int>.generate(256, (index) {
    var value = index;
    for (var bit = 0; bit < 8; bit++) {
      value = (value & 1) != 0 ? (value >> 1) ^ 0xedb88320 : value >> 1;
    }
    return value;
  }, growable: false);

  var _value = 0xffffffff;

  void add(List<int> bytes) {
    for (final byte in bytes) {
      _value = _table[(_value ^ byte) & 0xff] ^ (_value >> 8);
    }
  }

  int get value => (_value ^ 0xffffffff) & 0xffffffff;
}

/// 把 deflate 解压输出块转发给 [onChunk]。
class _ChunkSink implements ByteConversionSink {
  final void Function(Uint8List chunk) onChunk;

  _ChunkSink(this.onChunk);

  @override
  void add(List<int> chunk) => onChunk(Uint8List.fromList(chunk));

  @override
  void addSlice(List<int> chunk, int start, int end, bool isLast) =>
      onChunk(Uint8List.fromList(chunk.sublist(start, end)));

  @override
  void close() {}
}
