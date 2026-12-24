import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;

import '../services/data_migration_service.dart';
import '../services/data_integrity_json_parser.dart' as json_parser;
import '../services/startup_data_validation_unavailable.dart';
import '../services/startup_preferences.dart';
import '../utils/web_file_store.dart';

// ====================================================================
// Startup Issue Severity
// ====================================================================

/// Severity level of a startup check issue.
enum StartupIssueSeverity {
  /// Informational — no action needed.
  info,

  /// Warning — data is suboptimal but the app can still function.
  warning,

  /// Error — data is corrupted and should be repaired or reset.
  error,
}

// ====================================================================
// Startup Issue
// ====================================================================

/// Describes a single issue found during startup checks.
class StartupIssue {
  final String message;
  final StartupIssueSeverity severity;
  final String? dataKey;

  const StartupIssue({
    required this.message,
    this.severity = StartupIssueSeverity.info,
    this.dataKey,
  });
}

/// The result of checking JSON syntax and data-format semantics together.
class StartupJsonBatchResult {
  final List<String?> parseErrors;
  final List<StartupIssue> formatIssues;

  const StartupJsonBatchResult({
    required this.parseErrors,
    required this.formatIssues,
  });
}

@visibleForTesting
Future<List<StartupIssue>> Function(List<StartupIssue> Function() computation)?
    debugStartupIsolateRunnerForTesting;

@visibleForTesting
SendPort? debugJsonBatchProbeForTesting;

Future<List<StartupIssue>> _runStartupIsolate(
  List<StartupIssue> Function() computation,
) {
  final runner = debugStartupIsolateRunnerForTesting;
  return runner == null ? Isolate.run(computation) : runner(computation);
}

// ====================================================================
// Startup Check Report
// ====================================================================

/// The full report returned by [StartupCheckService.runAllChecks].
class StartupCheckReport {
  final bool formatVersionChecked;
  final bool dataFormatsValidated;
  final bool dataIntegrityChecked;
  final bool migrationPerformed;
  final List<StartupIssue> issues;

  const StartupCheckReport({
    required this.formatVersionChecked,
    required this.dataFormatsValidated,
    required this.dataIntegrityChecked,
    required this.migrationPerformed,
    this.issues = const [],
  });

  /// Returns only error-level issues.
  List<StartupIssue> get errors =>
      issues.where((i) => i.severity == StartupIssueSeverity.error).toList();

  /// Returns only warning-level issues.
  List<StartupIssue> get warnings =>
      issues.where((i) => i.severity == StartupIssueSeverity.warning).toList();
}

// ====================================================================
// StartupCheckService — 启动检查服务
// ====================================================================
//
// 在应用启动时执行以下检查（按顺序）：
// 1. 数据格式版本检查 — 检查存储数据版本，必要时迁移备份
// 2. 数据格式验证 — 验证关键数据的 JSON 结构是否完整
// 3. 数据完整性检查 — 检查数据一致性（例如引用完整性）
//
// 迁移完成后只有新版本的数据存在，不保留旧版本兼容层。
// ====================================================================

class StartupCheckService {
  StartupCheckService._();

  // ================================================================
  // 1. 数据格式版本检查与迁移
  // ================================================================

  /// 检查数据格式版本，必要时执行迁移。
  ///
  /// 如果版本过低，将自动先执行备份（到应用数据目录外的位置），
  /// 再执行迁移到当前版本。迁移后只有新格式数据存在。
  ///
  /// 每次启动都执行此检查（包括版本已是最新时的恢复性检查）。
  static Future<MigrationResult> checkFormatVersion() async {
    final dataResult = await DataMigrationService.checkAndMigrate();
    if (kIsWeb && await WebFileStore.migrateAttachmentValuesToBlobs()) {
      return const MigrationResult(needsMigration: true, restartRequired: true);
    }
    return dataResult;
  }

  // ================================================================
  // 2. 版本哨兵：拒绝读取超前版本数据
  // ================================================================

  /// 检查是否存在「数据格式版本超前于当前应用」的部分（版本哨兵）。
  ///
  /// 返回超前部分的描述（如 `chat v2 > v1, settings v2 > v1`）；
  /// 无超前返回 null。
  ///
  /// 必须早于一切数据校验/修复/迁移执行：超前格式的数据对当前
  /// 代码可能无法解析，先做校验会把"版本超前"误判为"数据损坏"
  /// 而错误回滚。正确行为是拒绝启动，提示用户安装新版本。
  static Future<String?> checkVersionAhead() async {
    final stored = await DataMigrationService.getStoredPartVersionsForStartup();
    final ahead = DataParts.all
        .where((p) => (stored[p] ?? 0) > (DataParts.currentVersions[p] ?? 0))
        .toList();
    if (ahead.isEmpty) return null;
    return ahead
        .map((p) => '$p v${stored[p]} > v${DataParts.currentVersions[p]}')
        .join(', ');
  }

  // ================================================================
  // 是否在测试环境中运行
  // ================================================================

  /// 检测是否在 Flutter 测试环境中运行。
  /// 测试环境不支持 Isolate.run，需要回退到同步执行。
  static bool _inTestMode() {
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }

  // ================================================================
  // 可序列化的中间结果（用于 Isolate 通信）
  // ================================================================

  /// Isolate 间传递的可序列化检查结果。
  @pragma('vm:entry-point')
  static Map<String, String?> _makeIssueMap(
    String message,
    String severity,
    String? dataKey,
  ) {
    return {'message': message, 'severity': severity, 'dataKey': dataKey};
  }

  // ================================================================
  // 2. 数据格式验证（后台 Isolate 执行）
  // ================================================================

  /// 验证所有关键数据的 JSON 结构和字段完整性。
  ///
  /// 检查范围包括：
  /// - provider_entries: 确保是合法列表，每个条目有非空 id/type/name
  /// - conversations: 确保是合法列表，每个会话有 id/messages 字段
  ///
  /// CPU 密集的 JSON 解析工作会在后台 Isolate 中执行，
  /// 避免阻塞主 UI 线程导致页面顿住。测试环境下回退到同步执行。
  static Future<List<StartupIssue>> validateDataFormats({
    bool validateProviderEntries = true,
    bool validateConversations = true,
  }) async {
    final preferenceKeys = [
      if (validateProviderEntries) 'provider_entries',
      if (validateConversations) 'conversations',
    ];
    final prefsValues = await StartupPreferences.getStrings(preferenceKeys);
    final providerEntriesJson = prefsValues['provider_entries'];
    final conversationsJson = prefsValues['conversations'];

    if (kIsWeb) {
      try {
        final resultMaps = await json_parser.validateDataFormatsWeb(
          providerEntriesJson,
          conversationsJson,
        );
        return resultMaps.map((issue) {
          return StartupIssue(
            message: issue['message']!,
            severity: issue['severity'] == 'error'
                ? StartupIssueSeverity.error
                : StartupIssueSeverity.warning,
            dataKey: issue['dataKey'],
          );
        }).toList();
      } catch (e) {
        debugPrint('[StartupCheckService] Web worker validation failed: $e');
        rethrow;
      }
    }

    // 在测试环境下回退到同步执行（Isolate 在 FakeAsync 中不可用）
    if (_inTestMode() && debugStartupIsolateRunnerForTesting == null) {
      return _validateDataFormatsSync(providerEntriesJson, conversationsJson);
    }

    // 生产环境：在后台 Isolate 中执行 CPU 密集的 JSON 解析和验证
    try {
      final resultMaps = await _runStartupIsolate(() {
        return _validateDataFormatsSync(providerEntriesJson, conversationsJson);
      });
      return resultMaps;
    } catch (e) {
      debugPrint('[StartupCheckService] Isolate validation failed: $e');
      throw StartupDataValidationUnavailable.isolate(e);
    }
  }

  /// Parses an integrity-check JSON batch once and validates the two
  /// SharedPreferences payloads against the decoded values.
  ///
  /// The Task 0 integrity gate uses this to retain syntax and semantic
  /// findings without parsing `provider_entries` and `conversations` twice.
  static Future<StartupJsonBatchResult> validateJsonBatchAndDataFormats(
    List<String> contents, {
    int? providerEntriesIndex,
    int? conversationsIndex,
  }) async {
    if (kIsWeb) {
      final result = await json_parser.validateJsonBatchAndDataFormatsWeb(
        contents,
        providerEntriesIndex: providerEntriesIndex,
        conversationsIndex: conversationsIndex,
      );
      return _startupJsonBatchResultFromMap(result);
    }

    // Let native async tests observe the real isolate while FakeAsync tests
    // retain their synchronous fallback.
    final probe = debugJsonBatchProbeForTesting;
    if (_inTestMode() && probe == null) {
      return _startupJsonBatchResultFromMap(
        _validateJsonBatchAndDataFormatsSync(
          contents,
          providerEntriesIndex,
          conversationsIndex,
          probe,
        ),
      );
    }

    try {
      final result = await Isolate.run(
        () => _validateJsonBatchAndDataFormatsSync(
          contents,
          providerEntriesIndex,
          conversationsIndex,
          probe,
        ),
      );
      return _startupJsonBatchResultFromMap(result);
    } catch (e) {
      debugPrint('[StartupCheckService] JSON batch validation failed: $e');
      throw StartupDataValidationUnavailable.isolate(e);
    }
  }

  static StartupJsonBatchResult _startupJsonBatchResultFromMap(
    Map<String, Object?> result,
  ) {
    return StartupJsonBatchResult(
      parseErrors: (result['parseErrors']! as List).cast<String?>(),
      formatIssues: (result['issues']! as List).map((rawIssue) {
        final issue = Map<String, String?>.from(rawIssue as Map);
        return StartupIssue(
          message: issue['message']!,
          severity: issue['severity'] == 'error'
              ? StartupIssueSeverity.error
              : StartupIssueSeverity.warning,
          dataKey: issue['dataKey'],
        );
      }).toList(),
    );
  }

  @pragma('vm:entry-point')
  static Map<String, Object?> _validateJsonBatchAndDataFormatsSync(
    List<String> contents,
    int? providerEntriesIndex,
    int? conversationsIndex,
    SendPort? probe,
  ) {
    final parseErrors = <String?>[];
    Object? providerEntries;
    var providerEntriesParseFailed = false;
    Object? conversations;
    var conversationsParseFailed = false;
    for (var index = 0; index < contents.length; index++) {
      try {
        final decoded = jsonDecode(contents[index]);
        if (index == providerEntriesIndex) providerEntries = decoded;
        if (index == conversationsIndex) conversations = decoded;
        parseErrors.add(null);
      } catch (e) {
        parseErrors.add(e.toString());
        if (index == providerEntriesIndex) {
          providerEntriesParseFailed = true;
        }
        if (index == conversationsIndex) conversationsParseFailed = true;
      }
    }

    probe?.send((
      Isolate.current.controlPort,
      [for (final json in contents) json.length]
    ));

    final issues = <StartupIssue>[];
    if (providerEntriesIndex != null) {
      _validateProviderEntriesParsed(
        providerEntries,
        providerEntriesParseFailed,
        issues,
      );
    }
    if (conversationsIndex != null) {
      _validateConversationsParsed(
        conversations,
        conversationsParseFailed,
        issues,
      );
    }

    return {
      'parseErrors': parseErrors,
      'issues': issues
          .map(
            (issue) => _makeIssueMap(
              issue.message,
              issue.severity == StartupIssueSeverity.error
                  ? 'error'
                  : 'warning',
              issue.dataKey,
            ),
          )
          .toList(),
    };
  }

  /// 数据格式验证的同步实现（可在 Isolate 中执行或测试环境使用）。
  @pragma('vm:entry-point')
  static List<StartupIssue> _validateDataFormatsSync(
    String? providerEntriesJson,
    String? conversationsJson,
  ) {
    final issues = <StartupIssue>[];

    _validateProviderEntriesSync(providerEntriesJson, issues);
    _validateConversationsSync(conversationsJson, issues);

    return issues;
  }

  /// 验证 provider_entries 的 JSON 格式和字段完整性。
  static void _validateProviderEntriesSync(
    String? json,
    List<StartupIssue> issues,
  ) {
    if (json == null || json.isEmpty) return;

    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } catch (_) {
      _validateProviderEntriesParsed(null, true, issues);
      return;
    }

    _validateProviderEntriesParsed(decoded, false, issues);
  }

  static void _validateProviderEntriesParsed(
    Object? decoded,
    bool parseFailed,
    List<StartupIssue> issues,
  ) {
    if (parseFailed || decoded is! List) {
      issues.add(
        const StartupIssue(
          message: 'provider_entries 数据格式错误：不是合法的 JSON 数组',
          severity: StartupIssueSeverity.error,
          dataKey: 'provider_entries',
        ),
      );
      return;
    }
    final list = decoded;

    for (int i = 0; i < list.length; i++) {
      // 兜底：跳过非 Map 条目，避免 `as Map` 类型转换闪退
      if (list[i] is! Map<String, dynamic>) {
        issues.add(
          StartupIssue(
            message: 'provider_entries[$i]: 条目为 null 或类型无效',
            severity: StartupIssueSeverity.error,
            dataKey: 'provider_entries',
          ),
        );
        continue;
      }
      final entry = list[i] as Map<String, dynamic>;

      // 注意：不能用 `as String?` 强转 —— 损坏数据中字段值可能是
      // 任意类型（int/list/map），强转会抛 TypeError 中断整个检查。
      // 用 `is! String` 判断，非字符串一律视为「缺失/无效」。
      final id = entry['id'];
      if (id is! String || id.isEmpty) {
        issues.add(
          StartupIssue(
            message: 'provider_entries[$i]: id 字段缺失或为空',
            severity: StartupIssueSeverity.error,
            dataKey: 'provider_entries',
          ),
        );
      }

      final type = entry['type'];
      if (type is! String || type.isEmpty) {
        issues.add(
          StartupIssue(
            message: 'provider_entries[$i]: type 字段缺失或为空',
            severity: StartupIssueSeverity.warning,
            dataKey: 'provider_entries',
          ),
        );
      }

      final name = entry['name'];
      if (name is! String || name.isEmpty) {
        issues.add(
          StartupIssue(
            message: 'provider_entries[$i]: name 字段缺失或为空',
            severity: StartupIssueSeverity.warning,
            dataKey: 'provider_entries',
          ),
        );
      }

      // ================================================================
      // 验证嵌套列表内容 — 检查 configs/models/customParams/voices/
      // reasoningParams 中是否包含非 Map 条目（这些会导致 ProviderEntry
      // 解析时 `as Map` 闪退）。
      // ================================================================
      // 注意：configs/models 字段本身也可能是损坏的（int/map/string），
      // 不能用 `as List?` 强转 —— 非 List 类型一律按「字段无效」上报。
      _validateNestedListSync(entry, 'configs', i, issues);
      final rawConfigs = entry['configs'];
      final configs = rawConfigs is List ? rawConfigs : null;
      if (configs != null) {
        for (int ci = 0; ci < configs.length; ci++) {
          if (configs[ci] is! Map<String, dynamic>) continue;
          final config = configs[ci] as Map<String, dynamic>;
          final configPath = 'provider_entries[$i].configs[$ci]';
          _validateProviderConfigScalarFieldsSync(config, configPath, issues);
          final rawModels = config['models'];
          final configTypeConfig = config['typeConfig'];
          if (configTypeConfig != null && configTypeConfig is! Map) {
            issues.add(
              StartupIssue(
                message: '$configPath.typeConfig: 字段不是合法对象',
                severity: StartupIssueSeverity.error,
                dataKey: 'provider_entries',
              ),
            );
          }
          _validateNestedListSync(
            config,
            'customParams',
            i,
            issues,
            fieldPath: 'provider_entries[$i].configs[$ci].customParams',
          );
          _validateNestedListSync(
            config,
            'reasoningParams',
            i,
            issues,
            fieldPath: 'provider_entries[$i].configs[$ci].reasoningParams',
          );
          _validateNestedListSync(
            config,
            'models',
            i,
            issues,
            fieldPath: 'provider_entries[$i].configs[$ci].models',
          );
          final models = rawModels is List ? rawModels : null;
          if (models != null) {
            for (int mi = 0; mi < models.length; mi++) {
              if (models[mi] is! Map<String, dynamic>) continue;
              final model = models[mi] as Map<String, dynamic>;
              final modelPath = 'provider_entries[$i].configs[$ci].models[$mi]';
              _validateModelFieldsSync(model, modelPath, i, issues);
            }
          }
        }
      }
      if (!entry.containsKey('configs')) {
        final legacyModels = entry['models'];
        _validateNestedListSync(
          entry,
          'models',
          i,
          issues,
          fieldPath: 'provider_entries[$i].models',
        );
        if (legacyModels is List) {
          for (int mi = 0; mi < legacyModels.length; mi++) {
            if (legacyModels[mi] is! Map<String, dynamic>) continue;
            _validateModelFieldsSync(
              legacyModels[mi] as Map<String, dynamic>,
              'provider_entries[$i].models[$mi]',
              i,
              issues,
            );
          }
        }
      }
    }
  }

  static void _validateProviderConfigScalarFieldsSync(
    Map<String, dynamic> config,
    String configPath,
    List<StartupIssue> issues,
  ) {
    for (final field in ['id', 'providerName', 'host', 'key', 'endpointType']) {
      final value = config[field];
      if (value != null && value is! String) {
        issues.add(
          StartupIssue(
            message: '$configPath.$field: 字段类型无效',
            severity: StartupIssueSeverity.error,
            dataKey: 'provider_entries',
          ),
        );
      }
    }

    final enabled = config['enabled'];
    if (enabled != null && enabled is! bool) {
      issues.add(
        StartupIssue(
          message: '$configPath.enabled: 字段类型无效',
          severity: StartupIssueSeverity.error,
          dataKey: 'provider_entries',
        ),
      );
    }
  }

  /// 验证嵌套列表中是否包含非 Map 条目。
  static void _validateNestedListSync(
    Map<String, dynamic> parent,
    String fieldName,
    int entryIndex,
    List<StartupIssue> issues, {
    String? fieldPath,
  }) {
    final list = parent[fieldName];
    if (list == null) return;
    if (list is! List) {
      issues.add(
        StartupIssue(
          message:
              '${fieldPath ?? 'provider_entries[$entryIndex].$fieldName'}: '
              '字段不是合法列表',
          severity: StartupIssueSeverity.error,
          dataKey: 'provider_entries',
        ),
      );
      return;
    }
    for (int j = 0; j < list.length; j++) {
      if (list[j] is! Map<String, dynamic>) {
        issues.add(
          StartupIssue(
            message:
                '${fieldPath ?? 'provider_entries[$entryIndex].$fieldName'}[$j]: '
                '条目不是合法对象，可能会导致解析闪退',
            severity: StartupIssueSeverity.error,
            dataKey: 'provider_entries',
          ),
        );
      }
    }
  }

  static void _validateModelFieldsSync(
    Map<String, dynamic> model,
    String modelPath,
    int entryIndex,
    List<StartupIssue> issues,
  ) {
    _validateNestedListSync(
      model,
      'customParams',
      entryIndex,
      issues,
      fieldPath: '$modelPath.customParams',
    );
    _validateNestedListSync(
      model,
      'voices',
      entryIndex,
      issues,
      fieldPath: '$modelPath.voices',
    );
    _validateNestedListSync(
      model,
      'reasoningParams',
      entryIndex,
      issues,
      fieldPath: '$modelPath.reasoningParams',
    );
    final typeConfig = model['typeConfig'];
    if (typeConfig != null && typeConfig is! Map) {
      issues.add(
        StartupIssue(
          message: '$modelPath.typeConfig: 字段不是合法对象',
          severity: StartupIssueSeverity.error,
          dataKey: 'provider_entries',
        ),
      );
    }
  }

  /// 验证 conversations 的 JSON 格式和字段完整性。
  static void _validateConversationsSync(
    String? json,
    List<StartupIssue> issues,
  ) {
    if (json == null || json.isEmpty) return;

    Object? decoded;
    try {
      decoded = jsonDecode(json);
    } catch (_) {
      _validateConversationsParsed(null, true, issues);
      return;
    }

    _validateConversationsParsed(decoded, false, issues);
  }

  static void _validateConversationsParsed(
    Object? decoded,
    bool parseFailed,
    List<StartupIssue> issues,
  ) {
    if (parseFailed || decoded is! List) {
      issues.add(
        const StartupIssue(
          message: 'conversations 数据格式错误：不是合法的 JSON 数组',
          severity: StartupIssueSeverity.error,
          dataKey: 'conversations',
        ),
      );
      return;
    }
    final list = decoded;

    for (int i = 0; i < list.length; i++) {
      // 兜底：跳过非 Map 条目，避免 `as Map` 类型转换闪退
      if (list[i] is! Map<String, dynamic>) {
        issues.add(
          StartupIssue(
            message: 'conversations[$i]: 会话为 null 或类型无效',
            severity: StartupIssueSeverity.error,
            dataKey: 'conversations',
          ),
        );
        continue;
      }
      final conv = list[i] as Map<String, dynamic>;

      // `is! String` 而非 `as String?`：损坏数据中 id 可能是任意类型，
      // 强转会抛 TypeError 中断整个检查。
      final convId = conv['id'];
      if (convId is! String || convId.isEmpty) {
        issues.add(
          StartupIssue(
            message: 'conversations[$i]: id 字段缺失',
            severity: StartupIssueSeverity.error,
            dataKey: 'conversations',
          ),
        );
      }

      // messages 非 List（如字符串/对象）时运行时会静默当作空列表，
      // 用户聊天记录无声消失 —— 必须显式上报。
      final rawMessages = conv['messages'];
      if (rawMessages == null) {
        issues.add(
          StartupIssue(
            message: 'conversations[$i]: messages 字段缺失',
            severity: StartupIssueSeverity.warning,
            dataKey: 'conversations',
          ),
        );
      } else if (rawMessages is! List) {
        issues.add(
          StartupIssue(
            message: 'conversations[$i]: messages 字段不是合法列表',
            severity: StartupIssueSeverity.error,
            dataKey: 'conversations',
          ),
        );
      }
    }
  }

  // ================================================================
  // 3. 数据完整性检查（后台 Isolate 执行）
  // ================================================================

  /// 检查数据一致性和完整性。
  ///
  /// 当前检查项：
  /// - provider_entries 中引用的类型是否在已知类型列表中
  ///
  /// CPU 密集的 JSON 解析工作在后台 Isolate 中执行，
  /// 避免阻塞主 UI 线程。
  static Future<List<StartupIssue>> checkDataIntegrity() async {
    final providerEntriesJson = await StartupPreferences.getString(
      'provider_entries',
    );

    if (kIsWeb) {
      try {
        final resultMaps = await json_parser.checkDataIntegrityWeb(
          providerEntriesJson,
        );
        return resultMaps.map((issue) {
          return StartupIssue(
            message: issue['message']!,
            severity: issue['severity'] == 'error'
                ? StartupIssueSeverity.error
                : StartupIssueSeverity.warning,
            dataKey: issue['dataKey'],
          );
        }).toList();
      } catch (e) {
        debugPrint(
          '[StartupCheckService] Web worker integrity check failed: $e',
        );
        rethrow;
      }
    }

    // 在测试环境下回退到同步执行
    if (_inTestMode() && debugStartupIsolateRunnerForTesting == null) {
      return _checkDataIntegritySync(providerEntriesJson);
    }

    // 生产环境：在后台 Isolate 中执行
    try {
      final resultMaps = await _runStartupIsolate(() {
        return _checkDataIntegritySync(providerEntriesJson);
      });
      return resultMaps;
    } catch (e) {
      debugPrint('[StartupCheckService] Isolate check failed: $e');
      throw StartupDataValidationUnavailable.isolate(e);
    }
  }

  /// 数据完整性检查的同步实现（可在 Isolate 中或测试环境使用）。
  @pragma('vm:entry-point')
  static List<StartupIssue> _checkDataIntegritySync(
    String? providerEntriesJson,
  ) {
    final issues = <StartupIssue>[];
    if (providerEntriesJson == null || providerEntriesJson.isEmpty) {
      return issues;
    }

    List<dynamic> list;
    try {
      list = jsonDecode(providerEntriesJson) as List<dynamic>;
    } catch (e) {
      // 整体不是合法 JSON 数组：交给格式验证（validateDataFormats）
      // 报告具体错误，这里直接返回，不再重复上报。
      debugPrint('[StartupCheckService] Failed to decode provider entries: $e');
      return issues;
    }

    for (int i = 0; i < list.length; i++) {
      // 兜底：跳过非 Map 条目
      if (list[i] is! Map<String, dynamic>) {
        continue;
      }
      final entry = list[i] as Map<String, dynamic>;
      // `is! String` 而非 `as String?`：损坏数据中 type 可能是任意类型，
      // 强转会抛 TypeError 中断整个检查（遗漏其余条目）。
      final type = entry['type'];
      if (type is! String || type.isEmpty) continue;
      if (!_isKnownProviderType(type)) {
        issues.add(
          StartupIssue(
            message: 'provider_entries[$i]: 未知的供应商类型 "$type"，'
                '应用可能无法正常使用该供应商',
            severity: StartupIssueSeverity.warning,
            dataKey: 'provider_entries',
          ),
        );
      }
    }
    return issues;
  }

  /// 检查类型是否在已知的供应商类型列表中。
  static bool _isKnownProviderType(String type) {
    return ['llm', 'tts', 'ocr', 'asr', 'mcp', 'builtin'].contains(type);
  }
}
