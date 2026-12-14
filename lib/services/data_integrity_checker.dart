import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

import '../startup/startup_check_service.dart';
import '../utils/web_file_store.dart';
import 'manifest_database.dart';
import 'attachment_storage.dart';
import 'conversation_repository.dart';
import 'startup_data_validation_unavailable.dart';
import 'startup_preferences.dart';
import 'storage_service.dart';

/// 单条完整性校验问题。
class DataIntegrityIssue {
  /// 数据部分标识（与 [DataParts] 对齐；`file` 表示非版本化文件）。
  final String part;

  /// 人类可读的问题描述。
  final String message;

  /// true = 数据已损坏（应进入修复/回滚流程）；
  /// false = 仅警告（不影响使用，不触发回滚）。
  final bool isCorruption;

  /// True when verification could not finish and the data must not be
  /// committed as current until the check can be retried.
  final bool isUnavailable;

  const DataIntegrityIssue({
    required this.part,
    required this.message,
    required this.isCorruption,
    this.isUnavailable = false,
  });
}

/// 完整性校验报告。
class DataIntegrityReport {
  final List<DataIntegrityIssue> issues;

  const DataIntegrityReport(this.issues);

  bool get hasCorruption => issues.any((i) => i.isCorruption);

  bool get hasUnavailableChecks => issues.any((i) => i.isUnavailable);

  List<DataIntegrityIssue> get corruptions =>
      issues.where((i) => i.isCorruption).toList();
}

class _JsonIntegrityCheck {
  final String part;
  final String messagePrefix;
  final String? content;
  final String? readError;
  final String? prefsKey;

  const _JsonIntegrityCheck({
    required this.part,
    required this.messagePrefix,
    this.content,
    this.readError,
    this.prefsKey,
  });

  DataIntegrityIssue issue(String error) => DataIntegrityIssue(
        part: part,
        message: '$messagePrefix$error',
        isCorruption: true,
      );
}

class _JsonChecksReadResult {
  final List<_JsonIntegrityCheck> checks;
  final Set<String> prefsKeysReadSuccessfully;

  const _JsonChecksReadResult(this.checks, this.prefsKeysReadSuccessfully);
}

/// 启动数据完整性校验器。
///
/// 四层检查：
/// 1. 物理层：SQLite `PRAGMA integrity_check`（原生平台）、JSON 可解析性
/// 2. 格式层：版本记录 `data_format_versions` 合法性（超前版本由
///    版本哨兵另行处理，这里只判"记录本身是否可解析"）
/// 3. 语义层：复用 [StartupCheckService.validateJsonBatchAndDataFormats] 的
///    provider_entries / conversations 结构校验（防闪退检查）
///
/// 语义层只查"必然正确"的硬性不变量，绝不查"记录数"等软指标，
/// 防止正常操作触发误报回滚。
///
/// 注意：快照文件本身的 SHA-256 校验在 SnapshotService 中执行，
/// 本检查器只校验"当前正在使用的数据"。
class DataIntegrityChecker {
  DataIntegrityChecker._();

  @visibleForTesting
  static Future<void> Function()? debugConversationCheckForTesting;

  @visibleForTesting
  static Future<void> Function()? debugManifestIntegrityCheckForTesting;

  static const _taskFiles = [
    'synthesis/tasks.json',
    'catcatch/tasks.json',
    'background/tasks.json',
  ];

  static const _taskFlowFiles = [
    'task_flows/flows.json',
    'task_flows/executions.json',
  ];

  /// 检查当前数据完整性。
  static Future<DataIntegrityReport> checkCurrentData() async {
    final jsonChecksRead = await _readJsonChecks();
    final jsonChecks = jsonChecksRead.checks;
    final jsonContents = [
      for (final check in jsonChecks)
        if (check.content != null) check.content!,
    ];
    final jsonValidationFuture =
        StartupCheckService.validateJsonBatchAndDataFormats(
      jsonContents,
      providerEntriesIndex: jsonChecksRead.prefsKeysReadSuccessfully.contains(
        'provider_entries',
      )
          ? _contentIndexForPrefsKey(jsonChecks, 'provider_entries')
          : null,
      conversationsIndex:
          jsonChecksRead.prefsKeysReadSuccessfully.contains('conversations')
              ? _contentIndexForPrefsKey(jsonChecks, 'conversations')
              : null,
    );

    final sqliteIssues = <DataIntegrityIssue>[];
    await _checkSqliteDatabases(sqliteIssues);
    final conversationIssues = <DataIntegrityIssue>[];
    await _checkConversationRepository(conversationIssues);
    final jsonValidation = await jsonValidationFuture;
    final semanticIssues = <DataIntegrityIssue>[];
    for (final issue in jsonValidation.formatIssues) {
      if (issue.severity != StartupIssueSeverity.error) continue;
      semanticIssues.add(
        DataIntegrityIssue(
          part: 'chat',
          message: issue.message,
          isCorruption: true,
        ),
      );
    }
    final prefsKeysRead = jsonChecksRead.prefsKeysReadSuccessfully;
    if (!prefsKeysRead.contains('provider_entries') ||
        !prefsKeysRead.contains('conversations')) {
      await _checkSemantics(
        semanticIssues,
        validateProviderEntries: !prefsKeysRead.contains('provider_entries'),
        validateConversations: !prefsKeysRead.contains('conversations'),
      );
    }
    final manifestError = await ManifestDatabase.webManifestIntegrityError();
    if (manifestError != null) {
      semanticIssues.add(
        DataIntegrityIssue(
          part: 'media',
          message: manifestError,
          isCorruption: true,
        ),
      );
    }

    return DataIntegrityReport([
      ..._jsonIssues(jsonChecks, jsonValidation.parseErrors),
      ...sqliteIssues,
      ...conversationIssues,
      ...semanticIssues,
    ]);
  }

  static Future<void> _checkConversationRepository(
    List<DataIntegrityIssue> issues,
  ) async {
    final testCheck = debugConversationCheckForTesting;
    if (testCheck != null) {
      try {
        await testCheck();
      } catch (error) {
        issues.add(_conversationRepositoryFailure(error));
      }
      return;
    }
    if (WebFileStore.isTestMode && !kIsWeb) return;
    final repository = createConversationRepository();
    try {
      await repository.initialize();
      final integrityIssues = await repository.checkIntegrity(
        readMedia: AttachmentStorage.readFile,
      );
      for (final issue in integrityIssues) {
        issues.add(
          DataIntegrityIssue(
            part: 'chat',
            message:
                'Conversation ${issue.conversationId}, message ${issue.messageId}: '
                '${issue.reason} (${issue.reference}).',
            isCorruption: true,
          ),
        );
      }
    } catch (error) {
      issues.add(_conversationRepositoryFailure(error));
    } finally {
      await repository.close();
    }
  }

  static DataIntegrityIssue _conversationRepositoryFailure(Object error) {
    final isCorruption = error is FormatException ||
        error is TypeError ||
        error is sqflite.DatabaseException &&
            _isConfirmedDatabaseCorruption(error);
    return DataIntegrityIssue(
      part: 'chat',
      message: 'Conversation repository integrity check unavailable: $error',
      isCorruption: isCorruption,
      isUnavailable: !isCorruption,
    );
  }

  static bool _isConfirmedDatabaseCorruption(
    sqflite.DatabaseException error,
  ) {
    final primaryCode = error.getResultCode();
    final sqlitePrimaryCode = primaryCode == null ? null : primaryCode & 0xff;
    final message = error.toString().toLowerCase();
    return sqlitePrimaryCode == 11 ||
        sqlitePrimaryCode == 26 ||
        message.contains('database disk image is malformed') ||
        message.contains('file is not a database');
  }

  static int? _contentIndexForPrefsKey(
    List<_JsonIntegrityCheck> checks,
    String prefsKey,
  ) {
    var contentIndex = 0;
    for (final check in checks) {
      if (check.content == null) continue;
      if (check.prefsKey == prefsKey) return contentIndex;
      contentIndex++;
    }
    return null;
  }

  static List<DataIntegrityIssue> _jsonIssues(
    List<_JsonIntegrityCheck> checks,
    List<String?> parseErrors,
  ) {
    var parseIndex = 0;
    final issues = <DataIntegrityIssue>[];
    for (final check in checks) {
      final error = check.readError ??
          (check.content == null ? null : parseErrors[parseIndex++]);
      if (error != null) issues.add(check.issue(error));
    }
    return issues;
  }

  // ================================================================
  // 1. prefs JSON 键解析
  // ================================================================

  static Future<Set<String>> _readPrefsJsonKeys(
    List<_JsonIntegrityCheck> checks,
  ) async {
    final keysReadSuccessfully = <String>{};
    const preferenceKeys = [
      'conversations',
      'provider_entries',
      'data_format_versions',
    ];
    final values = await StartupPreferences.getValues(preferenceKeys);
    for (final key in preferenceKeys) {
      keysReadSuccessfully.add(key);
      final value = values[key];
      if (value == null) continue;
      if (value is! String) {
        checks.add(
          _JsonIntegrityCheck(
            part: key == 'data_format_versions' ? 'settings' : 'chat',
            messagePrefix: 'SharedPreferences 键 $key 无法解析: ',
            readError: 'Expected a string preference, got '
                '${value.runtimeType}.',
            prefsKey: key,
          ),
        );
        continue;
      }
      if (value.isEmpty) continue;
      checks.add(
        _JsonIntegrityCheck(
          part: key == 'data_format_versions' ? 'settings' : 'chat',
          messagePrefix: 'SharedPreferences 键 $key 无法解析: ',
          content: value,
          prefsKey: key,
        ),
      );
    }
    return keysReadSuccessfully;
  }

  // ================================================================
  // 2. 任务/任务流 JSON 文件
  // ================================================================

  static Future<void> _readTaskFiles(List<_JsonIntegrityCheck> checks) async {
    if (kIsWeb) return;
    try {
      final appDir = await AppStorage.directory;
      for (final rel in [..._taskFiles, ..._taskFlowFiles]) {
        final file = File(p.join(appDir, rel));
        if (!await file.exists()) continue;
        try {
          final content = await file.readAsString();
          if (content.trim().isEmpty) continue;
          checks.add(
            _JsonIntegrityCheck(
              part: 'tasks',
              messagePrefix: '任务文件 $rel 无法解析: ',
              content: content,
            ),
          );
        } catch (e) {
          checks.add(
            _JsonIntegrityCheck(
              part: 'tasks',
              messagePrefix: '任务文件 $rel 无法解析: ',
              readError: e.toString(),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('[DataIntegrityChecker] 任务文件检查失败: $e');
    }
  }

  // ================================================================
  // 3. Cookies JSON 文件
  // ================================================================

  static Future<void> _readCookies(List<_JsonIntegrityCheck> checks) async {
    if (kIsWeb) return;
    try {
      final appDir = await AppStorage.directory;
      final file = File(p.join(appDir, 'browser_cookies.json'));
      if (!await file.exists()) return;
      try {
        final content = await file.readAsString();
        if (content.trim().isEmpty) return;
        checks.add(
          _JsonIntegrityCheck(
            part: 'browserCookies',
            messagePrefix: 'browser_cookies.json 无法解析: ',
            content: content,
          ),
        );
      } catch (e) {
        checks.add(
          _JsonIntegrityCheck(
            part: 'browserCookies',
            messagePrefix: 'browser_cookies.json 无法解析: ',
            readError: e.toString(),
          ),
        );
      }
    } catch (e) {
      debugPrint('[DataIntegrityChecker] cookies 检查失败: $e');
    }
  }

  static Future<_JsonChecksReadResult> _readJsonChecks() async {
    final checks = <_JsonIntegrityCheck>[];
    final prefsKeysReadSuccessfully = await _readPrefsJsonKeys(checks);
    await _readTaskFiles(checks);
    await _readCookies(checks);
    return _JsonChecksReadResult(checks, prefsKeysReadSuccessfully);
  }

  // ================================================================
  // 4. SQLite 数据库（仅原生平台）
  // ================================================================

  static Future<void> _checkSqliteDatabases(
    List<DataIntegrityIssue> issues,
  ) async {
    if ((kIsWeb || WebFileStore.isTestMode) &&
        debugManifestIntegrityCheckForTesting == null) {
      return;
    }

    // ManifestDatabase（原生 SQLite）
    try {
      final testCheck = debugManifestIntegrityCheckForTesting;
      if (testCheck != null) {
        await testCheck();
      } else {
        final db = await ManifestDatabase.database;
        final rows = await db.rawQuery('PRAGMA integrity_check');
        final result =
            rows.isEmpty ? '' : (rows.first.values.first as String?);
        if (result != 'ok') {
          issues.add(
            DataIntegrityIssue(
              part: 'media',
              message: 'ManifestDatabase integrity_check: $result',
              isCorruption: true,
            ),
          );
        }
      }
    } catch (e) {
      if (e is StartupDataValidationUnavailable ||
          e is StartupPreferencesUnavailable) {
        rethrow;
      }
      if (_isFlutterTest && e is MissingPluginException) {
        debugPrint('[DataIntegrityChecker] 跳过测试环境中不可用的 ManifestDatabase 插件');
      } else {
        final isCorruption = e is sqflite.DatabaseException &&
            _isConfirmedDatabaseCorruption(e);
        issues.add(
          DataIntegrityIssue(
            part: 'media',
            message: 'ManifestDatabase 无法打开/校验: $e',
            isCorruption: isCorruption,
            isUnavailable: !isCorruption,
          ),
        );
      }
    }

    // Anki 数据库：只读打开 + integrity_check（不经过 provider，
    // 避免初始化副作用；被占用时（Windows 独占锁）降级为警告）。
    try {
      final appDir = await AppStorage.directory;
      final ankiFile = File(p.join(appDir, 'collection.anki2'));
      if (!await ankiFile.exists()) return;
      final db = await _openAnkiReadOnly(ankiFile.path);
      if (db != null) {
        try {
          final rows = await db.rawQuery('PRAGMA integrity_check');
          final result =
              rows.isEmpty ? '' : (rows.first.values.first as String?);
          if (result != 'ok') {
            issues.add(
              DataIntegrityIssue(
                part: 'anki',
                message: 'Anki integrity_check: $result',
                isCorruption: true,
              ),
            );
          }
        } finally {
          await db.close();
        }
      }
    } catch (e) {
      issues.add(
        DataIntegrityIssue(
          part: 'anki',
          message: 'Anki 数据库校验跳过（无法打开）: $e',
          isCorruption: false,
        ),
      );
    }
  }

  static bool get _isFlutterTest {
    if (kIsWeb) return false;
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }

  /// 只读打开 SQLite 数据库执行完整性检查。
  ///
  /// 使用 sqflite 的 openReadOnly；失败（如文件被其他连接独占）返回 null。
  static Future<dynamic> _openAnkiReadOnly(String path) async {
    try {
      return await sqflite.openDatabase(path, readOnly: true);
    } catch (e) {
      debugPrint('[DataIntegrityChecker] 只读打开 Anki 失败: $e');
      return null;
    }
  }

  static Future<void> _checkSemantics(
    List<DataIntegrityIssue> issues, {
    required bool validateProviderEntries,
    required bool validateConversations,
  }) async {
    try {
      final startupIssues = await StartupCheckService.validateDataFormats(
        validateProviderEntries: validateProviderEntries,
        validateConversations: validateConversations,
      );
      for (final issue in startupIssues) {
        if (issue.severity == StartupIssueSeverity.error) {
          issues.add(
            DataIntegrityIssue(
              part: 'chat',
              message: issue.message,
              isCorruption: true,
            ),
          );
        }
      }
    } catch (e) {
      if (e is StartupDataValidationUnavailable ||
          e is StartupPreferencesUnavailable) {
        rethrow;
      }
      debugPrint('[DataIntegrityChecker] 语义校验失败: $e');
    }
  }
}
