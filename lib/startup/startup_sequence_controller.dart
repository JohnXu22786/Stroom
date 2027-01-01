import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugPrint, immutable, kIsWeb, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../providers/locale_provider.dart';
import '../services/app_log_service.dart';
import '../services/attachment_recovery.dart';
import '../services/backup_service.dart';
import '../services/attachment_storage.dart';
import '../services/data_migration_service.dart';
import '../services/data_safety_manager.dart';
import '../services/directory_cutover_migration.dart';
import '../services/directory_mode.dart';
import '../services/unified_directory_cutover.dart';
import '../utils/startup_migration_lock.dart';
import '../utils/web_file_store.dart';
import '../services/storage_service.dart';
import '../services/startup_data_validation_unavailable.dart';
import '../services/startup_preferences.dart';
import '../utils/app_version.dart';
import '../providers/update_provider.dart';
import 'startup_update_recovery.dart';
import 'startup_check_service.dart';

enum StartupBlockReason {
  dataVersionAhead,
  unreadableSafetyState,
  migrationFailedNoChanges,
  migrationFailedRestored,
  dataCorrupted,
  preferencesUnavailable,
  validationUnavailable,
  startupCheckFailed,
}

/// Typed startup block information consumed by the recovery screen.
@immutable
class StartupBlock {
  final StartupBlockReason reason;
  final String message;
  final String? migrationDescription;
  final String? recoverySourceVersion;

  const StartupBlock({
    required this.reason,
    required this.message,
    this.migrationDescription,
    this.recoverySourceVersion,
  });

  bool get canOfferVersionRecovery => recoverySourceVersion != null;

  static String? eligibleRecoverySourceVersion({
    required DataSafetyStatus status,
    required StartupUpdateAttempt? attempt,
    required String runningVersion,
  }) {
    if (!status.isFrozen ||
        status.isUnreadable ||
        status.failedMigration == null ||
        status.targetFormatVersion == null ||
        status.preMigrationDataSafe != true ||
        attempt == null ||
        !attempt.matchesFrozenTarget(
          frozenByVersion: status.frozenByVersion,
          runningVersion: runningVersion,
        )) {
      return null;
    }
    return attempt.sourceVersion;
  }
}

/// UI-facing progress emitted by the independent startup check controller.
@immutable
class StartupCheckProgress {
  final String message;
  final String? detail;
  final bool isWorking;
  final String? blockedMessage;
  final StartupBlock? block;

  const StartupCheckProgress({
    required this.message,
    this.detail,
    this.isWorking = true,
    this.blockedMessage,
    this.block,
  });
}

/// Result of the backend startup checks. UI-specific actions such as dialogs
/// and route transitions remain owned by StartupApp.
@immutable
class StartupCheckOutcome {
  final bool didMigrate;
  final bool checkAttachments;
  final String? warning;
  final String? failure;
  final String? blockedMessage;
  final StartupBlock? block;

  const StartupCheckOutcome({
    this.didMigrate = false,
    this.checkAttachments = false,
    this.warning,
    this.failure,
    this.blockedMessage,
    this.block,
  });
}

/// Runs startup data checks independently from the widget tree and publishes
/// progress as events. The UI can render or animate without owning check flow.
class StartupSequenceController {
  static const int _minimumDisplayMs = 1500;
  static const int _statusVisibilityDelayMs = 150;

  StartupSequenceController({
    AppLocalizations Function()? localizations,
    bool enableDirectoryCutover = true,
    Future<void> Function()? legacyOrphanCleanup,
  })  : _localizations =
            localizations ?? (() => appLocalizationsForLocale(null)),
        _enableDirectoryCutover = enableDirectoryCutover,
        _legacyOrphanCleanup = legacyOrphanCleanup;

  final AppLocalizations Function() _localizations;
  final bool _enableDirectoryCutover;
  final Future<void> Function()? _legacyOrphanCleanup;
  final StreamController<StartupCheckProgress> _events =
      StreamController<StartupCheckProgress>.broadcast(sync: true);
  bool _hasRun = false;

  Stream<StartupCheckProgress> get progress => _events.stream;

  void dispose() {
    _events.close();
  }

  void _publish(
    String message,
    String detail, {
    bool isWorking = true,
    String? blockedMessage,
    StartupBlock? block,
  }) {
    if (!_events.isClosed) {
      _events.add(
        StartupCheckProgress(
          message: message,
          detail: detail,
          isWorking: isWorking,
          blockedMessage: blockedMessage,
          block: block,
        ),
      );
    }
  }

  Future<StartupCheckOutcome> run() async {
    if (_hasRun) {
      throw StateError('StartupSequenceController can only run once.');
    }
    _hasRun = true;
    try {
      return await StartupMigrationLock.withLock(
        _runLocked,
        hasPendingWork: _hasPendingWebStartupWork,
      );
    } catch (error) {
      final message =
          _localizations().startupSafetyCheckFailed(error.toString());
      final block = StartupBlock(
        reason: StartupBlockReason.startupCheckFailed,
        message: message,
      );
      _publish(
        message,
        '',
        isWorking: false,
        blockedMessage: message,
        block: block,
      );
      return StartupCheckOutcome(blockedMessage: message, block: block);
    }
  }

  Future<bool> _hasPendingWebStartupWork() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    if (await BackupService.hasInterruptedWebRestore()) return true;
    if (!_enableDirectoryCutover) return false;
    return await DirectoryCutoverCoordinator.hasPendingWebCutover() ||
        await UnifiedDirectoryCutover.hasPendingWebCutover();
  }

  Future<StartupCheckOutcome> _runLocked() async {
    AttachmentRecovery.setStartupChecksPassed(false);
    final l10n = _localizations();
    final stopwatch = Stopwatch()..start();

    try {
      // Another tab may have updated the cached preferences while this tab
      // waited for the origin-wide startup lock. Refresh before journal reads.
      if (kIsWeb) {
        await (await SharedPreferences.getInstance()).reload();
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // This noncritical update hint must not block data-safety checks.
      try {
        if (await hasPendingUpdateRestart()) {
          debugPrint(
            '[StartupSequenceController] Clearing update restart flag',
          );
          await clearPendingUpdateRestart();
        }
      } catch (error) {
        debugPrint(
          '[StartupSequenceController] Update flag read failed: $error',
        );
      }

      _publish(l10n.startupProgressDataSafety, '0/5');
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Run recovery inside the retryable startup sequence. A failure here is
      // shown by the localized safety block instead of a pre-runApp error page.
      if (_enableDirectoryCutover && !kIsWeb) {
        await UnifiedDirectoryCutover.recover(
          documentsPath: await AppStorage.directory,
        );
        await DirectoryCutoverCoordinator.recoverInterruptedNative(
          await AppStorage.directory,
        );
      }
      if (_enableDirectoryCutover && kIsWeb) {
        await UnifiedDirectoryCutover.recover();
        await WebFileStore.migrateTaskSnapshots();
      }

      // Restore recovery may read or write library files, so it must use the
      // completed v2 routing mode before replaying a saved backup snapshot.
      if (_enableDirectoryCutover &&
          await DirectoryCutoverCoordinator.completed(
            documentsPath: kIsWeb ? null : await AppStorage.directory,
          )) {
        DirectoryMode.enabled = true;
        AttachmentStorage.directoryMode = true;
        DirectoryMode.unified = await UnifiedDirectoryCutover.completed(
          documentsPath: kIsWeb ? null : await AppStorage.directory,
        );
      }
      await BackupService.recoverInterruptedRestores();

      final versionAhead = await StartupCheckService.checkVersionAhead();
      if (versionAhead != null) {
        debugPrint(
          '[StartupSequenceController] Data version is ahead: $versionAhead',
        );
        final blocked = l10n.startupSafetyNewerDataVersion(versionAhead);
        final block = StartupBlock(
          reason: StartupBlockReason.dataVersionAhead,
          message: blocked,
        );
        _publish(
          '',
          '',
          isWorking: false,
          blockedMessage: blocked,
          block: block,
        );
        return StartupCheckOutcome(blockedMessage: blocked, block: block);
      }

      final repairResult = await DataSafetyManager.checkAndRepair();
      if (repairResult.skippedDueToFreeze || repairResult.frozen) {
        final status = await DataSafetyManager.loadStatus();
        final unreadable = repairResult.statusUnreadable || status.isUnreadable;
        final migrationFailure = !unreadable &&
            status.isFrozen &&
            status.failedMigration != null &&
            status.preMigrationDataSafe == true;
        final blocked = unreadable
            ? l10n.startupSafetyStatusUnreadable
            : migrationFailure
                ? l10n.startupSafetyMigrationFailedNoChanges(
                    status.failedMigration!,
                  )
                : l10n.startupSafetyDataCorrupted;
        final block = await _createBlock(
          reason: unreadable
              ? StartupBlockReason.unreadableSafetyState
              : migrationFailure
                  ? StartupBlockReason.migrationFailedNoChanges
                  : StartupBlockReason.dataCorrupted,
          message: blocked,
          status: status,
        );
        _publish(
          '',
          '',
          isWorking: false,
          blockedMessage: blocked,
          block: block,
        );
        return StartupCheckOutcome(blockedMessage: blocked, block: block);
      }
      if (repairResult.repaired) {
        debugPrint('[StartupSequenceController] Data restored from snapshot');
      }
      // An old unreferenced file can be the only surviving renamed copy.
      if (!_enableDirectoryCutover) {
        unawaited(
          (_legacyOrphanCleanup?.call() ??
                  DataSafetyManager.cleanupOrphans(includeAttachments: false))
              .catchError((_) {}),
        );
      }

      _publish(l10n.startupProgressFormatVersion, '1/5');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await AppLogService.info('StartupSequenceController', '开始检查数据格式版本');

      MigrationResult migrationResult;
      try {
        migrationResult = await StartupCheckService.checkFormatVersion();
        await AppLogService.info(
          'StartupSequenceController',
          '数据格式版本检查完成: needsMigration=${migrationResult.needsMigration}',
        );
      } catch (error) {
        debugPrint(
          '[StartupSequenceController] checkFormatVersion failed: $error',
        );
        if (error is StartupPreferencesUnavailable ||
            error is StartupDataValidationUnavailable) {
          rethrow;
        }
        await AppLogService.error(
          'StartupSequenceController',
          '检查数据格式版本失败',
          error,
        );
        rethrow;
      }

      final postMigrationStatus = await DataSafetyManager.loadStatus();
      if (postMigrationStatus.isFrozen || postMigrationStatus.isUnreadable) {
        final migrationFailure = postMigrationStatus.isFrozen &&
            postMigrationStatus.failedMigration != null &&
            postMigrationStatus.preMigrationDataSafe == true;
        final blocked = postMigrationStatus.isUnreadable
            ? l10n.startupSafetyStatusUnreadableAfterChecks
            : migrationFailure
                ? l10n.startupSafetyMigrationFailedRestored(
                    postMigrationStatus.failedMigration!,
                  )
                : l10n.startupSafetyDataCorrupted;
        final block = await _createBlock(
          reason: postMigrationStatus.isUnreadable
              ? StartupBlockReason.unreadableSafetyState
              : migrationFailure
                  ? StartupBlockReason.migrationFailedRestored
                  : StartupBlockReason.dataCorrupted,
          message: blocked,
          status: postMigrationStatus,
        );
        debugPrint('[StartupSequenceController] Migration left data frozen');
        _publish(
          '',
          '',
          isWorking: false,
          blockedMessage: blocked,
          block: block,
        );
        return StartupCheckOutcome(blockedMessage: blocked, block: block);
      }
      await Future<void>.delayed(
        const Duration(milliseconds: _statusVisibilityDelayMs),
      );

      // Convert indexed media into ordinary files only after the legacy data
      // format migration has passed its safety checks. The marker is written
      // by the coordinator after all roots and references are published.
      if (_enableDirectoryCutover) {
        final directoryCutoverComplete =
            await DirectoryCutoverCoordinator.completed(
          documentsPath: kIsWeb ? null : await AppStorage.directory,
        );
        if (!directoryCutoverComplete) {
          _publish(l10n.startupProgressDataFormat, '2/5');
          final plans = await LegacyDirectoryPlans.readAll();
          Future<void> rewriteReferences(
            Map<String, DirectoryMigrationPlan> plans,
            String? recoveryPath,
          ) async {
            await DirectoryReferenceMigration.rewriteAll(
              plans,
              documentsPath: kIsWeb ? null : await AppStorage.directory,
              recoveryPath: recoveryPath,
            );
          }

          if (kIsWeb) {
            await DirectoryCutoverCoordinator.migrateWeb(
              plans: plans,
              rewriteReferences: rewriteReferences,
            );
          } else {
            await DirectoryCutoverCoordinator.migrateNative(
              documentsPath: await AppStorage.directory,
              plans: plans,
              rewriteReferences: rewriteReferences,
            );
          }
        }
        DirectoryMode.enabled = true;
        AttachmentStorage.directoryMode = true;
        await UnifiedDirectoryCutover.migrate(
          documentsPath: kIsWeb ? null : await AppStorage.directory,
        );
      }

      _publish(l10n.startupProgressDataFormat, '2/5');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await AppLogService.info('StartupSequenceController', '开始验证数据格式');
      List<StartupIssue> formatIssues;
      try {
        formatIssues = await StartupCheckService.validateDataFormats();
        await AppLogService.info(
          'StartupSequenceController',
          '数据格式验证完成: 发现 ${formatIssues.length} 个问题',
        );
      } catch (error) {
        debugPrint(
          '[StartupSequenceController] validateDataFormats failed: $error',
        );
        if (error is StartupDataValidationUnavailable ||
            error is StartupPreferencesUnavailable) {
          rethrow;
        }
        await AppLogService.error(
          'StartupSequenceController',
          '验证数据格式失败',
          error,
        );
        rethrow;
      }
      await Future<void>.delayed(
        const Duration(milliseconds: _statusVisibilityDelayMs),
      );

      _publish(l10n.startupProgressDataIntegrity, '3/5');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await AppLogService.info('StartupSequenceController', '开始检查数据完整性');
      List<StartupIssue> integrityIssues;
      try {
        integrityIssues = await StartupCheckService.checkDataIntegrity();
        await AppLogService.info(
          'StartupSequenceController',
          '数据完整性检查完成: 发现 ${integrityIssues.length} 个问题',
        );
      } catch (error) {
        debugPrint(
          '[StartupSequenceController] checkDataIntegrity failed: $error',
        );
        if (error is StartupDataValidationUnavailable ||
            error is StartupPreferencesUnavailable) {
          rethrow;
        }
        await AppLogService.error(
          'StartupSequenceController',
          '检查数据完整性失败',
          error,
        );
        rethrow;
      }
      await Future<void>.delayed(
        const Duration(milliseconds: _statusVisibilityDelayMs),
      );

      _publish(l10n.startupProgressResults, '4/5');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final allIssues = <StartupIssue>[...formatIssues, ...integrityIssues];
      String? warning;
      if (allIssues.isNotEmpty) {
        for (final issue in allIssues) {
          debugPrint(
            '[StartupSequenceController] ${issue.severity.name}: ${issue.message}',
          );
        }
        final errors = allIssues
            .where((issue) => issue.severity == StartupIssueSeverity.error)
            .map((issue) => startupIssueDisplayMessage(issue.message, l10n))
            .toList();
        final warnings = allIssues
            .where((issue) => issue.severity == StartupIssueSeverity.warning)
            .map((issue) => startupIssueDisplayMessage(issue.message, l10n))
            .toList();
        if (errors.isNotEmpty || warnings.isNotEmpty) {
          final summary = StringBuffer();
          if (errors.isNotEmpty) {
            summary.writeln(l10n.startupWarningErrorCount(errors.length));
            for (final message in errors) {
              summary.writeln('  • $message');
            }
          }
          if (warnings.isNotEmpty) {
            if (summary.isNotEmpty) summary.writeln();
            summary.writeln(l10n.startupWarningWarningCount(warnings.length));
            for (final message in warnings) {
              summary.writeln('  • $message');
            }
          }
          warning = summary.toString().trim();
        }
      }

      final remaining = _minimumDisplayMs - stopwatch.elapsedMilliseconds;
      if (remaining > 0) {
        await Future<void>.delayed(Duration(milliseconds: remaining));
      }
      _publish(
        warning != null
            ? l10n.startupProgressCompleteWithWarnings(warning)
            : migrationResult.needsMigration
                ? l10n.startupProgressCompleteAfterMigration
                : l10n.startupProgressReady,
        '5/5',
        isWorking: false,
      );
      await StartupUpdateAttempt.clear();
      final safe = !allIssues.any(
        (issue) => issue.severity == StartupIssueSeverity.error,
      );
      AttachmentRecovery.setStartupChecksPassed(safe);
      return StartupCheckOutcome(
        didMigrate: migrationResult.needsMigration,
        // The entire scan, including preference reads, publication and
        // checkpoints, belongs after the application is interactive.
        checkAttachments: safe,
        warning: warning,
      );
    } catch (error, stack) {
      debugPrint('[StartupSequenceController] Startup checks failed: $error');
      debugPrint('[StartupSequenceController] Stack: $stack');
      if (error is StartupDataValidationUnavailable ||
          error is StartupPreferencesUnavailable) {
        final blocked = error is StartupPreferencesUnavailable
            ? l10n.startupSafetyPreferencesUnavailable
            : l10n.startupSafetyValidationUnavailable;
        final block = StartupBlock(
          reason: error is StartupPreferencesUnavailable
              ? StartupBlockReason.preferencesUnavailable
              : StartupBlockReason.validationUnavailable,
          message: blocked,
        );
        _publish(
          '',
          '',
          isWorking: false,
          blockedMessage: blocked,
          block: block,
        );
        return StartupCheckOutcome(blockedMessage: blocked, block: block);
      }
      final message = l10n.startupSafetyCheckFailed(error.toString());
      final block = StartupBlock(
        reason: StartupBlockReason.startupCheckFailed,
        message: message,
      );
      _publish(
        message,
        '',
        isWorking: false,
        blockedMessage: message,
        block: block,
      );
      return StartupCheckOutcome(
        failure: error.toString(),
        blockedMessage: message,
        block: block,
      );
    }
  }

  Future<StartupBlock> _createBlock({
    required StartupBlockReason reason,
    required String message,
    required DataSafetyStatus status,
  }) async {
    String? recoverySourceVersion;
    if (reason == StartupBlockReason.migrationFailedNoChanges ||
        reason == StartupBlockReason.migrationFailedRestored) {
      final attempt = await StartupUpdateAttempt.load();
      recoverySourceVersion = StartupBlock.eligibleRecoverySourceVersion(
        status: status,
        attempt: attempt,
        runningVersion: appVersion,
      );
    }
    return StartupBlock(
      reason: reason,
      message: message,
      migrationDescription: status.failedMigration,
      recoverySourceVersion: recoverySourceVersion,
    );
  }
}

/// Localizes a raw startup validation diagnostic for the progress summary.
@visibleForTesting
String startupIssueDisplayMessage(String message, AppLocalizations l10n) {
  if (message == 'provider_entries 数据格式错误：不是合法的 JSON 数组') {
    return l10n.startupIssueProviderEntriesInvalid;
  }
  if (message == 'conversations 数据格式错误：不是合法的 JSON 数组') {
    return l10n.startupIssueConversationsInvalid;
  }

  final providerEntry = RegExp(r'^provider_entries\[(\d+)\]: 条目为 null 或类型无效$')
      .firstMatch(message);
  if (providerEntry != null) {
    return l10n.startupIssueProviderEntryInvalid(providerEntry[1]!);
  }
  final providerField = RegExp(
    r'^provider_entries\[(\d+)\]: (id|type|name) 字段缺失或为空$',
  ).firstMatch(message);
  if (providerField != null) {
    final index = providerField[1]!;
    return switch (providerField[2]) {
      'id' => l10n.startupIssueProviderIdMissing(index),
      'type' => l10n.startupIssueProviderTypeMissing(index),
      _ => l10n.startupIssueProviderNameMissing(index),
    };
  }
  final providerList = RegExp(r'^provider_entries\[(\d+)\]\.([^:]+): 字段不是合法列表$')
      .firstMatch(message);
  if (providerList != null) {
    return l10n.startupIssueProviderListInvalid(
      providerList[1]!,
      providerList[2]!,
    );
  }
  final nestedProviderItem = RegExp(
    r'^provider_entries\[(\d+)\]\.([A-Za-z]+)\[(\d+)\]: 条目不是合法对象，可能会导致解析闪退$',
  ).firstMatch(message);
  if (nestedProviderItem != null) {
    return l10n.startupIssueProviderNestedItemInvalid(
      nestedProviderItem[1]!,
      '${nestedProviderItem[2]}[${nestedProviderItem[3]}]',
    );
  }
  final conversationEntry =
      RegExp(r'^conversations\[(\d+)\]: 会话为 null 或类型无效$').firstMatch(message);
  if (conversationEntry != null) {
    return l10n.startupIssueConversationInvalid(conversationEntry[1]!);
  }
  final conversationField = RegExp(
    r'^conversations\[(\d+)\]: (id|messages) 字段(缺失|不是合法列表)$',
  ).firstMatch(message);
  if (conversationField != null) {
    final index = conversationField[1]!;
    if (conversationField[2] == 'id') {
      return l10n.startupIssueConversationIdMissing(index);
    }
    return conversationField[3] == '缺失'
        ? l10n.startupIssueConversationMessagesMissing(index)
        : l10n.startupIssueConversationMessagesInvalid(index);
  }
  final unknownProvider = RegExp(
    r'^provider_entries\[(\d+)\]: 未知的供应商类型 "([\s\S]*)"，应用可能无法正常使用该供应商$',
  ).firstMatch(message);
  if (unknownProvider != null) {
    return l10n.startupIssueUnknownProviderType(
      unknownProvider[1]!,
      unknownProvider[2]!,
    );
  }
  return message;
}
