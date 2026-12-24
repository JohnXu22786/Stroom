import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:path/path.dart' as p;

import '../utils/app_version.dart';
import '../utils/atomic_file.dart';
import '../utils/file_manifest.dart';
import 'app_log_service.dart';
import 'backup_service.dart';
import 'backup_service_shared.dart' show collectAttachmentPathsForSafety;
import 'data_integrity_checker.dart';
import 'startup_data_validation_unavailable.dart';
import 'manifest_database.dart';
import 'snapshot_service.dart';
import 'storage_service.dart';

/// 数据安全状态。
enum DataSafetyState {
  /// 正常：按 1 小时规则执行快照。
  normal,

  /// 修复中：检测到损坏，正在从快照链回滚（暂停自动快照）。
  repairing,

  /// 冻结：自动修复全部失败，或迁移失败 —— 拒绝进入应用，
  /// 防止写入进一步破坏数据（版本感知，见 [DataSafetyStatus.frozenByVersion]）。
  frozen,

  /// 状态文件存在但不可读或无效；为保护数据，拒绝继续启动。
  unreadable,
}

/// 持久化的数据安全状态（`<AppStorage>/.data_safety.json`）。
class DataSafetyStatus {
  static final RegExp _versionPattern = RegExp(
    r'^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-(?:0|[1-9]\d*|[0-9A-Za-z-]*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9]\d*|[0-9A-Za-z-]*[A-Za-z-][0-9A-Za-z-]*))*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$',
  );

  final DataSafetyState state;

  /// 冻结时的应用版本（编译期常量 [appVersion]）。
  ///
  /// 解除条件：当前构建版本 != 冻结时版本。这样：
  /// - 原版（相同构建）→ 保持冻结（避免同一坏迁移无限重试）；
  /// - 修复版（版本号不同）→ 解除冻结并重试迁移；
  /// - 回退旧版（版本号不同）→ 解除冻结，旧版可正常使用旧格式数据。
  final String? frozenByVersion;

  /// 失败迁移的描述（如 "v4→v5"），供冻结页展示。
  final String? failedMigration;

  /// 失败迁移的目标格式版本（冻结记录，仅展示用）。
  final int? targetFormatVersion;

  /// Whether the pre-migration snapshot was successfully restored after the
  /// migration failure. Null in legacy markers means safety is unproven.
  final bool? preMigrationDataSafe;

  final DateTime? updatedAt;

  const DataSafetyStatus({
    required this.state,
    this.frozenByVersion,
    this.failedMigration,
    this.targetFormatVersion,
    this.preMigrationDataSafe,
    this.updatedAt,
  });

  static const normal = DataSafetyStatus(state: DataSafetyState.normal);
  static const unreadable = DataSafetyStatus(state: DataSafetyState.unreadable);

  bool get isFrozen => state == DataSafetyState.frozen;
  bool get isRepairing => state == DataSafetyState.repairing;
  bool get isUnreadable => state == DataSafetyState.unreadable;

  Map<String, dynamic> toJson() => {
    'state': state.name,
    if (frozenByVersion != null) 'frozenByVersion': frozenByVersion,
    if (failedMigration != null) 'failedMigration': failedMigration,
    if (targetFormatVersion != null) 'targetFormatVersion': targetFormatVersion,
    if (preMigrationDataSafe != null)
      'preMigrationDataSafe': preMigrationDataSafe,
    'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
  };

  static DataSafetyStatus fromJson(Map<String, dynamic> json) {
    final stateName = json['state'];
    if (stateName is! String) {
      throw const FormatException('数据安全状态缺少有效 state');
    }
    final matchingStates = DataSafetyState.values.where(
      (state) => state.name == stateName && state != DataSafetyState.unreadable,
    );
    if (matchingStates.isEmpty) {
      throw FormatException('无效的数据安全状态: $stateName');
    }

    final frozenByVersion = json['frozenByVersion'];
    final failedMigration = json['failedMigration'];
    final targetFormatVersion = json['targetFormatVersion'];
    final preMigrationDataSafe = json['preMigrationDataSafe'];
    final updatedAtValue = json['updatedAt'];
    if (frozenByVersion != null && frozenByVersion is! String ||
        failedMigration != null && failedMigration is! String ||
        targetFormatVersion != null &&
            (targetFormatVersion is! num ||
                !targetFormatVersion.isFinite ||
                targetFormatVersion != targetFormatVersion.toInt()) ||
        preMigrationDataSafe != null && preMigrationDataSafe is! bool ||
        updatedAtValue != null && updatedAtValue is! String) {
      throw const FormatException('数据安全状态字段格式无效');
    }
    if (matchingStates.single == DataSafetyState.frozen) {
      final version = frozenByVersion as String?;
      final isValidVersion =
          version != null && _versionPattern.hasMatch(version);
      if (!isValidVersion) {
        throw const FormatException('冻结状态缺少有效的冻结版本');
      }
    }
    final updatedAt = updatedAtValue == null
        ? null
        : DateTime.tryParse(updatedAtValue as String);
    if (updatedAtValue != null && updatedAt == null) {
      throw const FormatException('数据安全状态更新时间无效');
    }

    return DataSafetyStatus(
      state: matchingStates.single,
      frozenByVersion: frozenByVersion as String?,
      failedMigration: failedMigration as String?,
      targetFormatVersion: (targetFormatVersion as num?)?.toInt(),
      preMigrationDataSafe: preMigrationDataSafe as bool?,
      updatedAt: updatedAt,
    );
  }
}

/// 启动自愈检查结果。
class RepairResult {
  /// 本次检测到数据损坏。
  final bool corruptionFound;

  /// 已从快照回滚修复成功。
  final bool repaired;

  /// 无法自动修复，已冻结（或本次因冻结未运行）。
  final bool frozen;

  /// 因冻结状态未运行检查（冻结由相同构建触发，需用户回退/升级）。
  final bool skippedDueToFreeze;

  /// 状态文件存在但无法读取/校验，因此启动检查被拒绝。
  final bool statusUnreadable;

  /// 完整性验证暂不可用，保留当前安全状态以便后续重试。
  final bool verificationUnavailable;

  const RepairResult({
    this.corruptionFound = false,
    this.repaired = false,
    this.frozen = false,
    this.skippedDueToFreeze = false,
    this.statusUnreadable = false,
    this.verificationUnavailable = false,
  });
}

/// 数据自愈管理器：启动校验 → 损坏则从快照链回滚 → 全失败则冻结。
///
/// 规则：
/// - 冻结是**版本感知**的：仅冻结时的构建保持冻结，旧版/修复版解除。
/// - 修复期间暂停自动快照（防止坏数据覆盖好快照）；修复成功后
///   立即打一版"干净快照"再恢复正常节奏。
/// - 回滚后附件缺失（旧记录引用的文件已删）静默处理：不阻止回滚、
///   不触发再次回滚（附件缺失 ≠ 数据损坏）。
class DataSafetyManager {
  DataSafetyManager._();

  @visibleForTesting
  static Future<bool> Function()? debugRestoreLatestSnapshotForTesting;

  static const String stateFileName = '.data_safety.json';

  /// 孤儿文件清理阈值：回滚/恢复后产生的无引用文件超过此时间才删除
  ///（防误删正在写入或用户可能恢复的文件）。
  static const Duration orphanGracePeriod = Duration(days: 3);

  // ================================================================
  // 状态读写
  // ================================================================

  static Future<File> _stateFile() async {
    final appDir = await AppStorage.directory;
    return File(p.join(appDir, stateFileName));
  }

  static Future<DataSafetyStatus> loadStatus() async {
    // Web has no dart:io-backed safety marker; it cannot contain a persisted
    // marker to inspect, so preserve its existing normal startup behavior.
    if (kIsWeb) return DataSafetyStatus.normal;
    try {
      final file = await _stateFile();
      if (!await file.exists()) return DataSafetyStatus.normal;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        throw const FormatException('数据安全状态文件为空');
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('数据安全状态必须是 JSON 对象');
      }
      return DataSafetyStatus.fromJson(decoded);
    } catch (e) {
      debugPrint('[DataSafetyManager] 读取状态失败（拒绝启动）: $e');
      return DataSafetyStatus.unreadable;
    }
  }

  static Future<void> saveStatus(DataSafetyStatus status) async {
    try {
      final file = await _stateFile();
      await AtomicFile.writeString(file, jsonEncode(status.toJson()));
    } catch (e) {
      debugPrint('[DataSafetyManager] 保存状态失败: $e');
    }
  }

  /// 迁移失败时冻结（记录失败迁移信息）。
  static Future<void> freezeForMigrationFailure({
    required int targetFormatVersion,
    required String description,
    required bool preMigrationDataSafe,
  }) async {
    final current = await loadStatus();
    if (current.isUnreadable) {
      debugPrint('[DataSafetyManager] 状态未知，保持现有安全标记');
      return;
    }
    await saveStatus(
      DataSafetyStatus(
        state: DataSafetyState.frozen,
        frozenByVersion: appVersion,
        failedMigration: description,
        targetFormatVersion: targetFormatVersion,
        preMigrationDataSafe: preMigrationDataSafe,
        updatedAt: DateTime.now(),
      ),
    );
    await AppLogService.error(
      'DataSafetyManager',
      '数据格式迁移失败，已冻结（$description）',
    );
    if (current.isFrozen) {
      debugPrint('[DataSafetyManager] 保持冻结状态');
    }
  }

  /// 迁移成功（或数据恢复）后清除冻结。
  static Future<void> clearFrozen() async {
    await saveStatus(DataSafetyStatus.normal);
  }

  // ================================================================
  // 启动自愈主入口
  // ================================================================

  /// 启动时调用：处理冻结 → 校验 → 损坏则回滚修复。
  static Future<RepairResult> checkAndRepair() async {
    final status = await loadStatus();

    if (status.isUnreadable) {
      debugPrint('[DataSafetyManager] 安全状态未知，跳过修复与完整性检查');
      return const RepairResult(
        frozen: true,
        skippedDueToFreeze: true,
        statusUnreadable: true,
      );
    }

    // ---- 冻结处理（版本感知）----
    if (status.isFrozen) {
      if (status.frozenByVersion == appVersion) {
        // 同一构建：保持冻结，等待用户回退/升级（或手动处理）。
        debugPrint(
          '[DataSafetyManager] 检测到冻结（版本 $appVersion），'
          '拒绝进入应用',
        );
        return const RepairResult(skippedDueToFreeze: true, frozen: true);
      }
      // 旧版或修复版：解除冻结。
      // - 回退旧版：数据是旧格式（迁移失败时恢复的迁移前快照），
      //   旧版可正常读写；
      // - 修复版：下面正常校验，数据格式旧则触发重试迁移。
      debugPrint(
        '[DataSafetyManager] 解除冻结（冻结于 '
        '${status.frozenByVersion}，当前 $appVersion）',
      );
      await saveStatus(DataSafetyStatus.normal);
    }

    // ---- 完整性校验 ----
    final report = await DataIntegrityChecker.checkCurrentData();
    if (report.hasUnavailableChecks && !report.hasCorruption) {
      return const RepairResult(verificationUnavailable: true);
    }
    if (!report.hasCorruption) {
      if (status.isRepairing) {
        // 上次修复实际已完成（回滚已生效），恢复 normal。
        await saveStatus(DataSafetyStatus.normal);
      }
      return const RepairResult();
    }

    debugPrint(
      '[DataSafetyManager] 检测到数据损坏（${report.corruptions.length} 处），'
      '开始从快照链修复',
    );
    await AppLogService.error(
      'DataSafetyManager',
      '检测到数据损坏，开始自动修复: '
          '${report.corruptions.map((i) => '${i.part}: ${i.message}').join('; ')}',
    );
    await saveStatus(DataSafetyStatus(state: DataSafetyState.repairing));

    final repaired = await _repairFromSnapshots();
    if (repaired == true) {
      // 修复成功：立即打一版干净快照（force 无视 1 小时规则），
      // 再恢复正常状态与自动快照节奏。
      await SnapshotService.createSnapshot(force: true);
      await saveStatus(DataSafetyStatus.normal);
      return const RepairResult(corruptionFound: true, repaired: true);
    }

    if (repaired == null) {
      // Keep the repairing marker and retry when integrity verification works.
      return const RepairResult(
        corruptionFound: true,
        verificationUnavailable: true,
      );
    }

    // 全部快照都失败：冻结（无法自动修复，等待用户手动导入）。
    await saveStatus(
      DataSafetyStatus(
        state: DataSafetyState.frozen,
        frozenByVersion: appVersion,
        updatedAt: DateTime.now(),
      ),
    );
    await AppLogService.error('DataSafetyManager', '自动修复失败，数据已冻结（等待手动导入）');
    return const RepairResult(corruptionFound: true, frozen: true);
  }

  /// 从快照链（新 → 旧）尝试恢复。
  ///
  /// 每个快照：SHA-256 校验（快照本身损坏则跳过）→ 结构化恢复 →
  /// 恢复后完整性校验。返回是否修复成功。
  static Future<bool?> _repairFromSnapshots() async {
    final snapshots = await SnapshotService.listSnapshots();
    final dir = await SnapshotService.snapshotsDir;
    for (final entry in snapshots) {
      try {
        final file = File(p.join(dir.path, entry.file));
        if (!await file.exists()) {
          debugPrint('[DataSafetyManager] 快照缺失，跳过: ${entry.file}');
          continue;
        }
        if (await SnapshotService.computeSha256ForFile(file.path) !=
            entry.sha256) {
          debugPrint(
            '[DataSafetyManager] 快照校验失败（SHA 不符），'
            '跳过: ${entry.file}',
          );
          continue;
        }
        await BackupService.restoreBackup(
          file.path,
          selection: BackupSelection.structuredOnly,
          skipMissingCategories: true,
          trustEmptyLegacyTaskPayloads: true,
          useStartupPreferenceAdapter: true,
        );
        final check = await DataIntegrityChecker.checkCurrentData();
        if (check.hasUnavailableChecks && !check.hasCorruption) {
          return null;
        }
        if (!check.hasCorruption) {
          debugPrint('[DataSafetyManager] 已从快照 ${entry.file} 恢复数据');
          await AppLogService.info(
            'DataSafetyManager',
            '已从快照 ${entry.file} 恢复数据',
          );
          return true;
        }
        debugPrint('[DataSafetyManager] 快照 ${entry.file} 恢复后仍校验失败');
      } catch (e) {
        if (e is StartupDataValidationUnavailable) {
          return null;
        }
        debugPrint('[DataSafetyManager] 快照 ${entry.file} 恢复失败: $e');
      }
    }
    return false;
  }

  /// 从最近一版快照恢复（迁移失败时回退到迁移前状态）。
  ///
  /// 恢复后**不执行数据迁移**（skipPostRestoreMigration）：迁移失败
  /// 场景下迁移代码本身有缺陷，恢复旧格式后立即重跑同一条坏迁移只会
  /// 再次破坏数据；保持旧格式 + 旧版本记录，用户回退旧版应用仍可
  /// 正常使用（旧版读到旧版本记录，版本哨兵不拦截）。
  ///
  /// 返回是否成功；快照缺失/校验失败返回 false。
  static Future<bool> restoreLatestSnapshot() async {
    final testRestore = debugRestoreLatestSnapshotForTesting;
    if (testRestore != null) return testRestore();
    final snapshots = await SnapshotService.listSnapshots();
    if (snapshots.isEmpty) {
      debugPrint('[DataSafetyManager] 无快照可恢复');
      return false;
    }
    final entry = snapshots.first;
    try {
      final dir = await SnapshotService.snapshotsDir;
      final file = File(p.join(dir.path, entry.file));
      if (!await file.exists()) {
        debugPrint('[DataSafetyManager] 最近快照缺失: ${entry.file}');
        return false;
      }
      if (await SnapshotService.computeSha256ForFile(file.path) !=
          entry.sha256) {
        debugPrint('[DataSafetyManager] 最近快照校验失败（SHA 不符）');
        return false;
      }
      await BackupService.restoreBackup(
        file.path,
        selection: BackupSelection.structuredOnly,
        skipPostRestoreMigration: true,
        skipLlmAccountMigration: true,
        skipMissingCategories: true,
        trustEmptyLegacyTaskPayloads: true,
        useStartupPreferenceAdapter: true,
      );
      return true;
    } catch (e) {
      debugPrint('[DataSafetyManager] 恢复最近快照失败: $e');
      return false;
    }
  }

  // ================================================================
  // 孤儿文件清理
  // ================================================================

  /// 清理无引用的孤儿文件（回滚/恢复/删除记录后产生）。
  ///
  /// 只清理私有目录中"磁盘上有、但当前数据引用清单里没有"的文件，
  /// 且修改时间超过 [orphanGracePeriod]（3 天缓冲，防误删正在写入或
  /// 用户可能恢复的文件）。绝不触碰手动备份目录（用户主动导出的数据）。
  static Future<void> cleanupOrphans({bool includeAttachments = true}) async {
    if (kIsWeb) return;
    try {
      final appDir = await AppStorage.directory;

      // 收集当前引用集合（附件 basename + 媒体文件全名）。
      // 任何收集失败都直接中止清理：引用集合不完整时扫描删除
      // 会把真实数据误判为孤儿（例如 conversations 或任务流文件损坏，
      // 导致附件引用无法完整读取）。
      final referenced = <String>{};
      try {
        final attachments = await collectAttachmentPathsForSafety();
        if (attachments == null) {
          debugPrint('[DataSafetyManager] 收集会话附件引用失败，中止孤儿清理');
          return;
        }
        for (final storagePath in attachments) {
          referenced.add(p.basename(storagePath));
        }
        final taskFlowAttachments =
            await BackupService.collectTaskFlowAttachmentKeysForSafety();
        if (taskFlowAttachments == null) {
          debugPrint('[DataSafetyManager] 收集任务流附件引用失败，中止孤儿清理');
          return;
        }
        for (final storagePath in taskFlowAttachments) {
          referenced.add(p.basename(storagePath));
        }
      } catch (e) {
        debugPrint('[DataSafetyManager] 收集附件引用失败，中止孤儿清理: $e');
        return;
      }
      try {
        void addMediaReferences(
          List<Map<String, dynamic>> records, {
          bool audio = false,
        }) {
          for (final record in records) {
            final hash = record['hash'] as String?;
            if (hash == null) continue;
            final format = record['format'] as String? ?? 'jpg';
            // Audio filenames must use the same Windows-safe encoding as the
            // manifest so cleanup does not treat a live file as an orphan.
            referenced.add(
              audio
                  ? AudioRecord.storageFileNameFor(hash: hash, format: format)
                  : '$hash.$format',
            );
            if (audio) referenced.add('$hash.$format');
            referenced.add('${hash}_thumb_v2.png');
            if (format != 'jpg') {
              referenced.add('${hash}_thumb.jpg');
            }
            referenced.add('$hash.txt');
          }
        }

        addMediaReferences(await ManifestDatabase.getAllImageRecords());
        addMediaReferences(
          await ManifestDatabase.getAllAudioRecords(),
          audio: true,
        );
        addMediaReferences(await ManifestDatabase.getAllVideoRecords());
        addMediaReferences(await ManifestDatabase.getAllTextRecords());
      } catch (e) {
        debugPrint('[DataSafetyManager] 收集媒体引用失败，中止孤儿清理: $e');
        return;
      }

      // 扫描附件与媒体目录
      final dirsToScan = [
        if (includeAttachments) p.join(appDir, 'attachments'),
        p.join(appDir, 'pictures'),
        p.join(appDir, 'tts_audio'),
        p.join(appDir, 'videos'),
        p.join(appDir, 'texts'),
      ];
      final cutoff = DateTime.now().subtract(orphanGracePeriod);
      var deleted = 0;

      Future<void> deleteIfOrphaned(
        File file, {
        bool checkReferences = true,
      }) async {
        final name = p.basename(file.path);
        if (checkReferences && referenced.contains(name)) return;
        try {
          final stat = await file.stat();
          if (stat.modified.isAfter(cutoff)) return;
          await file.delete();
          deleted++;
          debugPrint('[DataSafetyManager] 清理孤儿文件: $name');
        } catch (e) {
          debugPrint('[DataSafetyManager] 清理孤儿文件失败 $name: $e');
        }
      }

      for (final dirPath in dirsToScan) {
        final dir = Directory(dirPath);
        final directoryType = await FileSystemEntity.type(
          dirPath,
          followLinks: false,
        );
        if (directoryType != FileSystemEntityType.directory) continue;

        final journaledBackupNames = <String>{};
        var hasUnreadableDeleteJournal = false;
        await for (final entry in dir.list(followLinks: false)) {
          if (entry is! File ||
              !p.basename(entry.path).startsWith('.manifest-delete-journal-')) {
            continue;
          }
          try {
            final decoded = jsonDecode(await entry.readAsString());
            if (decoded is! Map || decoded['files'] is! Map) {
              throw const FormatException('Invalid media deletion journal');
            }
            for (final backupName in (decoded['files'] as Map).values) {
              if (backupName is! String ||
                  p.basename(backupName) != backupName ||
                  !backupName.startsWith('.manifest-delete-backup-')) {
                throw const FormatException(
                  'Invalid media deletion backup name',
                );
              }
              journaledBackupNames.add(backupName);
            }
          } catch (e) {
            // Preserve possible recovery data when a journal cannot be read.
            hasUnreadableDeleteJournal = true;
            debugPrint('[DataSafetyManager] 读取媒体删除日志失败，保留备份文件: $e');
          }
        }

        final entries = await dir.list(followLinks: false).toList();
        for (final entry in entries) {
          if (entry is! File) continue;
          final name = p.basename(entry.path);
          if (name.startsWith('.manifest-delete-journal-')) continue;
          if (name.startsWith('.manifest-delete-backup-') &&
              (hasUnreadableDeleteJournal ||
                  journaledBackupNames.contains(name))) {
            continue;
          }
          await deleteIfOrphaned(entry);
        }
      }

      // Compressed attachment caches are disposable but live one directory
      // below attachments: temp_compressed/<conversationId>/<cache-file>.
      // Restrict this scan to that namespace and one level so user folders
      // under attachments are never recursively traversed.
      final attachmentsRoot = Directory(p.join(appDir, 'attachments'));
      final compressedCacheRoot = Directory(
        p.join(appDir, 'attachments', 'temp_compressed'),
      );
      try {
        final attachmentsType = await FileSystemEntity.type(
          attachmentsRoot.path,
          followLinks: false,
        );
        final cacheRootType = await FileSystemEntity.type(
          compressedCacheRoot.path,
          followLinks: false,
        );
        if (includeAttachments &&
            attachmentsType == FileSystemEntityType.directory &&
            cacheRootType == FileSystemEntityType.directory) {
          final conversations = await compressedCacheRoot
              .list(followLinks: false)
              .toList();
          for (final entry in conversations) {
            if (entry is! Directory) continue;
            try {
              final cacheFiles = await Directory(entry.path)
                  .list(followLinks: false)
                  .toList();
              for (final cacheFile in cacheFiles) {
                if (cacheFile is File) {
                  await deleteIfOrphaned(
                    File(cacheFile.path),
                    checkReferences: false,
                  );
                }
              }
            } catch (e) {
              debugPrint('[DataSafetyManager] 读取压缩缓存目录失败 ${entry.path}: $e');
            }
          }
        }
      } catch (e) {
        debugPrint('[DataSafetyManager] 扫描压缩缓存目录失败: $e');
      }
      if (deleted > 0) {
        await AppLogService.info(
          'DataSafetyManager',
          '孤儿文件清理完成（删除 $deleted 个）',
        );
      }
    } catch (e) {
      debugPrint('[DataSafetyManager] 孤儿清理失败: $e');
    }
  }
}
