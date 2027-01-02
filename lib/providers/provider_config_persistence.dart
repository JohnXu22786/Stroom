part of 'provider_config.dart';
// Extension methods on the State class cannot use @protected members
// (setState / state) without analyzer warnings, but the receiver IS the
// State/StateNotifier, so runtime behavior is identical to the original
// inline code.
// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member

/// 损坏备份上限（对齐 conversations 的 _maxCorruptBackups）。
const int _maxCorruptProviderBackups = 3;

extension _ProviderEntriesNotifierPersistenceExt on ProviderEntriesNotifier {
  /// Ensure migrations and later CRUD writes cannot discard unreadable data.
  /// On backup failure, retain the exact source string for a retry before any
  /// subsequent write.
  Future<void> _ensureCorruptProviderEntriesBackedUp(
    SharedPreferences prefs,
  ) async {
    final original = prefs.getString('provider_entries');
    if (original == null || original.isEmpty) return;

    var corrupt = false;
    try {
      final decoded = jsonDecode(original);
      if (decoded is! List) {
        corrupt = true;
      } else {
        for (final raw in decoded) {
          if (raw is! Map) {
            corrupt = true;
            break;
          }
          try {
            ProviderEntry.fromMap(Map<String, dynamic>.from(raw));
          } catch (_) {
            corrupt = true;
            break;
          }
        }
      }
    } catch (_) {
      corrupt = true;
    }

    if (!corrupt) return;
    if (await _backupCorruptProviderEntries(prefs, original)) {
      _corruptProviderEntriesAwaitingBackup = null;
    } else {
      _corruptProviderEntriesAwaitingBackup = original;
    }
  }

  /// 迁移旧版 chat_configs（被重构删除的 ChatProviderConfigItem 格式）到 provider_entries
  Future<void> _migrateOldChatConfigs(SharedPreferences prefs) async {
    final oldJson = prefs.getString('chat_configs');
    if (oldJson == null || oldJson.isEmpty) return;

    try {
      // 顶层也需防御：chat_configs 整体不是数组时，`as List?` 强转
      // 抛 TypeError 会静默中断迁移。
      final decoded = jsonDecode(oldJson);
      if (decoded is! List) {
        debugPrint('chat_configs 不是合法数组，跳过旧配置迁移');
        // Preserve the original payload before removing an unusable legacy
        // shape; it may still contain settings that can be recovered later.
        if (!await _backupCorruptProviderEntries(prefs, oldJson)) return;
        await prefs.remove('chat_configs');
        await prefs.remove('chat_selected_config_id');
        return;
      }
      // 兜底：使用 whereType 安全过滤，避免非 Map 条目导致的闪退
      final oldList = decoded.whereType<Map<String, dynamic>>().toList();
      final hasUnmigratableRows = oldList.length != decoded.length ||
          oldList.any((config) {
            final models = config['models'];
            return (models != null && models is! List) ||
                (models is List &&
                    models.any((model) => model is! Map<String, dynamic>));
          });
      if (hasUnmigratableRows &&
          !await _backupCorruptProviderEntries(prefs, oldJson)) {
        // Keep the legacy value available for another attempt if its
        // unrecoverable rows could not be backed up.
        return;
      }
      if (oldList.isEmpty) {
        await prefs.remove('chat_configs');
        await prefs.remove('chat_selected_config_id');
        return;
      }

      final migratedConfigs = <ProviderConfigItem>[];
      final migratedConfigIdentities = <String>{};
      for (final oldItem in oldList) {
        // 兜底：安全过滤 oldItem['models']。
        // 注意：oldItem['models'] 本身可能是非 List（损坏数据），
        // 用 `is! List` 判断而不是 `as List?` 强转（强转抛 TypeError
        // 会静默中断迁移，chat_configs 永不清理、每次启动重复迁移）。
        final rawModels = oldItem['models'];
        final oldModels = rawModels is List
            ? rawModels.whereType<Map<String, dynamic>>().toList()
            : <Map<String, dynamic>>[];

        final models = oldModels.map((m) {
          final typeConfig = m['typeConfig'] is Map
              ? Map<String, dynamic>.from(m['typeConfig'] as Map)
              : <String, dynamic>{};
          // 与 startup 迁移副本保持一致：迁移 per-model 的
          // context/maxTokens（旧数据把压缩阈值挂在 model 上，
          // 不迁移则老用户的自动压缩静默失效）。
          final context = m['maxTokens'] ?? m['context'];
          if (context != null) typeConfig['context'] = context;
          final temperature = m['temperature'];
          if (temperature != null) typeConfig['temperature'] = temperature;

          // `is! String`/`is! bool` 而非强转：损坏数据中字段值可能
          // 是任意类型。
          final modelId = m['modelId'];
          return ModelConfig(
            name: modelId is String ? modelId : '',
            modelId: modelId is String ? modelId : '',
            supportStream:
                m['supportStream'] is bool ? m['supportStream'] as bool : true,
            typeConfig: typeConfig,
          );
        }).toList();

        final migratedConfig = ProviderConfigItem(
          providerName:
              oldItem['providerName'] is String ? oldItem['providerName'] : '',
          host: oldItem['host'] is String ? oldItem['host'] : '',
          key: oldItem['key'] is String ? oldItem['key'] : '',
          models: models,
        );
        if (migratedConfigIdentities.add(
          _legacyConfigIdentity(migratedConfig),
        )) {
          migratedConfigs.add(migratedConfig);
        }
      }

      if (migratedConfigs.isEmpty) return;

      // 读取或初始化当前 provider_entries
      String? existingJson;
      try {
        existingJson = prefs.getString('provider_entries');
      } catch (_) {}

      List<Map<String, dynamic>> existingEntries = [];
      if (existingJson != null && existingJson.isNotEmpty) {
        try {
          final decoded = jsonDecode(existingJson);
          if (decoded is! List) {
            // load() already quarantined this original value before entering
            // migrations, so don't create a duplicate backup here.
            existingEntries = [];
          } else {
            // 兜底：使用 whereType 安全过滤非 Map 条目
            existingEntries =
                decoded.whereType<Map<String, dynamic>>().toList();
          }
        } catch (_) {
          // load() already quarantined this original value before entering
          // migrations, so don't create a duplicate backup here.
          existingEntries = [];
        }
      }

      // 只有可正常解析的自定义 LLM 条目才算已迁移；损坏条目不能阻止
      // 从 chat_configs 恢复仍可用的旧设置。
      final usableLlmEntryIndex = existingEntries.indexWhere((entry) {
        if (entry['type'] != 'llm' || entry['id'] == 'builtin_llm') {
          return false;
        }
        try {
          final parsed = ProviderEntry.fromMap(entry);
          if (parsed.configs.isEmpty) return false;
          jsonEncode(parsed.toMap());
          return true;
        } catch (_) {
          return false;
        }
      });
      var legacyConfigsPersisted = usableLlmEntryIndex >= 0;
      if (usableLlmEntryIndex < 0) {
        existingEntries.add({
          'id': 'migrated_llm',
          'type': 'llm',
          'name': 'LLM供应商',
          'configs': migratedConfigs
              .map((config) => config.toCredentialMigrationMap())
              .toList(),
        });

        legacyConfigsPersisted = await prefs.setString(
          'provider_entries',
          jsonEncode(existingEntries),
        );
      } else {
        final existingEntry = existingEntries[usableLlmEntryIndex];
        final parsedEntry = ProviderEntry.fromMap(existingEntry);
        final rawConfigs = existingEntry['configs'];
        final representedConfigs = <String>{};
        for (var i = 0; i < parsedEntry.configs.length; i++) {
          final rawConfig = rawConfigs is List &&
                  i < rawConfigs.length &&
                  rawConfigs[i] is Map<String, dynamic>
              ? rawConfigs[i] as Map<String, dynamic>
              : rawConfigs is List
                  ? null
                  : existingEntry;
          representedConfigs.add(
            _legacyConfigIdentity(
              parsedEntry.configs[i],
              storedConfig: rawConfig,
              legacyFormat: rawConfigs is! List,
            ),
          );
        }
        final unrepresentedConfigs = <ProviderConfigItem>[];
        for (final config in migratedConfigs) {
          if (representedConfigs.add(_legacyConfigIdentity(config))) {
            unrepresentedConfigs.add(config);
          }
        }

        if (unrepresentedConfigs.isNotEmpty) {
          final configs = rawConfigs is List
              ? rawConfigs
              : parsedEntry.configs
                  .map((config) =>
                      _legacyProviderEntryConfig(existingEntry, config)
                          .toCredentialMigrationMap())
                  .toList();
          configs.addAll(
            unrepresentedConfigs.map<Map<String, dynamic>>(
              (config) => config.toCredentialMigrationMap(),
            ),
          );
          existingEntry['configs'] = configs;
          legacyConfigsPersisted = await prefs.setString(
            'provider_entries',
            jsonEncode(existingEntries),
          );
        }
      }

      // 只有目标已存在或写入成功后才删除旧数据，避免偏好存储写入失败时
      // 丢失唯一一份可恢复的供应商配置。
      if (!legacyConfigsPersisted) return;
      await prefs.remove('chat_configs');
      await prefs.remove('chat_selected_config_id');
      debugPrint(
        'Migrated ${oldList.length} old chat config(s) to provider_entries',
      );
    } catch (e) {
      debugPrint('Failed to migrate old chat configs: $e');
    }
  }

  String _legacyConfigIdentity(
    ProviderConfigItem config, {
    Map<String, dynamic>? storedConfig,
    bool legacyFormat = false,
  }) {
    final storedModels = storedConfig?['models'];
    return jsonEncode([
      config.providerName,
      config.host,
      config.key,
      config.models.asMap().entries.map((entry) {
        final storedModel =
            storedModels is List && entry.key < storedModels.length
                ? storedModels[entry.key]
                : null;
        final supportStream = storedModel is Map<String, dynamic> &&
                storedModel['supportStream'] is bool
            ? storedModel['supportStream'] as bool
            : legacyFormat
                ? true
                : entry.value.supportStream;
        final typeConfig = Map<String, dynamic>.from(entry.value.typeConfig);
        if (storedModel is Map<String, dynamic>) {
          final temperature = storedModel['temperature'];
          if (temperature != null) typeConfig['temperature'] = temperature;
          final context = storedModel['maxTokens'] ?? storedModel['context'];
          if (context != null) typeConfig['context'] = context;
        }
        return [
          entry.value.modelId,
          supportStream,
          _canonicalLegacyIdentityValue(typeConfig),
        ];
      }).toList(),
    ]);
  }

  ProviderConfigItem _legacyProviderEntryConfig(
    Map<String, dynamic> legacyEntry,
    ProviderConfigItem parsedConfig,
  ) {
    final config = parsedConfig.copy();
    final rawModels = legacyEntry['models'];
    if (rawModels is! List) return config;

    for (var i = 0; i < config.models.length && i < rawModels.length; i++) {
      final rawModel = rawModels[i];
      if (rawModel is! Map<String, dynamic>) continue;
      final model = config.models[i];
      final typeConfig = Map<String, dynamic>.from(model.typeConfig);
      final temperature = rawModel['temperature'];
      if (temperature != null) typeConfig['temperature'] = temperature;
      final context = rawModel['maxTokens'] ?? rawModel['context'];
      if (context != null) typeConfig['context'] = context;
      model.typeConfig = typeConfig;
      model.supportStream = rawModel['supportStream'] is bool
          ? rawModel['supportStream'] as bool
          : true;
    }
    return config;
  }

  Object? _canonicalLegacyIdentityValue(Object? value) {
    if (value is Map) {
      final keys = value.keys.whereType<String>().toList()..sort();
      return {
        for (final key in keys) key: _canonicalLegacyIdentityValue(value[key]),
      };
    }
    if (value is List) {
      return value.map(_canonicalLegacyIdentityValue).toList();
    }
    return value;
  }

  Future<void> _migrateOldCustomParams(SharedPreferences prefs) async {
    try {
      final json = prefs.getString('provider_entries');
      if (json == null || json.isEmpty) return;

      // 兜底：使用 whereType 安全过滤非 Map 条目，避免 `.cast<>()` 或 `as Map` 闪退
      final list =
          (jsonDecode(json) as List).whereType<Map<String, dynamic>>().toList();
      bool changed = false;

      for (final entry in list) {
        final configs = entry['configs'] as List?;
        if (configs == null) continue;
        for (final config in configs) {
          // 兜底：跳过非 Map 的 config 条目
          if (config is! Map<String, dynamic>) continue;
          final configMap = config;
          final models = configMap['models'] as List?;
          if (models == null) continue;
          for (final model in models) {
            // 兜底：跳过非 Map 的 model 条目
            if (model is! Map<String, dynamic>) continue;
            final modelMap = model;
            final customParams = modelMap['customParams'] as List?;
            if (customParams == null) continue;
            for (int i = 0; i < customParams.length; i++) {
              // 兜底：跳过非 Map 的 customParam 条目
              if (customParams[i] is! Map<String, dynamic>) continue;
              final param = customParams[i] as Map<String, dynamic>;
              if (param['type'] == null) {
                param['type'] = 'string';
                changed = true;
              }
            }
          }
        }
      }

      if (changed) {
        await prefs.setString('provider_entries', jsonEncode(list));
      }
    } catch (e) {
      debugPrint('Failed to migrate custom param types: $e');
    }
  }

  /// 迁移旧版推理力度参数：为 isEffortParam 标志出现之前保存的数据
  /// 补上标志（旧语义：第一个非开关推理参数即推理力度）。
  ///
  /// 幂等：仅当全部推理参数都不含 `isEffortParam` 键（即数据诞生于
  /// 该标志之前）时才处理，把第一个「非开关、参数名非空且有选项」的参数
  /// 标记为推理力度（与 [findEffortParam] 的旧数据回退规则一致）。
  /// 现代数据（键已存在，false 表示刻意不设力度）不受影响。
  /// 模型级与供应商级推理参数均处理。
  Future<void> _migrateLegacyEffortParams(SharedPreferences prefs) async {
    try {
      final json = prefs.getString('provider_entries');
      if (json == null || json.isEmpty) return;

      final list =
          (jsonDecode(json) as List).whereType<Map<String, dynamic>>().toList();
      bool changed = false;

      for (final entry in list) {
        // 推理力度概念只存在于 LLM 模型（聊天侧），其余类型不迁移
        if (entry['type'] != 'llm') continue;
        final configs = entry['configs'] as List?;
        if (configs == null) continue;
        for (final config in configs) {
          if (config is! Map<String, dynamic>) continue;

          // 供应商级推理参数
          final providerParams = config['reasoningParams'] as List?;
          if (providerParams != null &&
              providerParams.isNotEmpty &&
              !providerParams.any(
                (p) => p is Map && p.containsKey('isEffortParam'),
              )) {
            for (final rawParam in providerParams) {
              if (_promoteLegacyEffortParam(rawParam)) {
                changed = true;
                break;
              }
            }
          }

          final models = config['models'] as List?;
          if (models == null) continue;
          for (final model in models) {
            if (model is! Map<String, dynamic>) continue;
            final reasoningParams = model['reasoningParams'] as List?;
            if (reasoningParams == null || reasoningParams.isEmpty) continue;
            // 现代数据：任何参数都带 isEffortParam 键 → 不迁移
            if (reasoningParams.any(
              (p) => p is Map && p.containsKey('isEffortParam'),
            )) {
              continue;
            }
            for (final rawParam in reasoningParams) {
              if (_promoteLegacyEffortParam(rawParam)) {
                changed = true;
                break;
              }
            }
          }
        }
      }

      if (changed) {
        await prefs.setString('provider_entries', jsonEncode(list));
      }
    } catch (e) {
      debugPrint('Failed to migrate legacy effort params: $e');
    }
  }

  /// 将单个旧格式推理参数提升为推理力度（isEffortParam=true）。
  /// 规则与 [findEffortParam] 的旧数据回退一致：非开关、参数名非空、
  /// 有选项（无选项的力度参数无法选择值，promote 后也无法使用）。
  /// 返回是否发生了修改。
  bool _promoteLegacyEffortParam(dynamic rawParam) {
    if (rawParam is! Map<String, dynamic>) return false;
    // defaultValue 时代的旧格式（无 options）：fromMap 会忽略
    // isEffortParam，promote 只会造成持久化与内存解析不一致。
    if (rawParam.containsKey('defaultValue') &&
        !rawParam.containsKey('options')) {
      return false;
    }
    final isToggle = rawParam['isReasoningToggle'] as bool? ?? false;
    if (isToggle) return false;
    final name = rawParam['paramName'] as String? ?? '';
    if (name.trim().isEmpty) return false;
    final options = rawParam['options'];
    if (options is! List || options.isEmpty) return false;
    rawParam['isEffortParam'] = true;
    return true;
  }

  /// 创建内置 MCP 配置列表（预置的供应商 MCP 服务 + HTTP 工具配置）
  List<ProviderConfigItem> _createBuiltinMcpConfigs() {
    return [
      // ================================================================
      // Remote MCP (SSE) — 有官方托管 Remote MCP 服务，全端可用
      // ================================================================
      _buildMcpConfig(
        name: 'Exa',
        transport: 'sse',
        url: 'https://mcp.exa.ai/mcp',
        headers: {'x-api-key': ''},
        env: {},
        apiKeyHint: '请在 Exa 官网获取 API Key',
        description: '通过 Exa MCP 接口进行网络搜索、内容提取和深度研究，支持语义搜索与关键词搜索',
      ),
      _buildMcpConfig(
        name: 'Tavily',
        transport: 'sse',
        url: 'https://mcp.tavily.com/mcp/',
        headers: {},
        env: {},
        apiKeyHint:
            '请在 Tavily 官网获取 API Key，支持 ?tavilyApiKey= 或 Authorization: Bearer',
        description: 'AI 原生搜索引擎，专为大语言模型优化的实时网络搜索服务',
      ),
      _buildMcpConfig(
        name: 'Jina AI',
        transport: 'sse',
        url: 'https://mcp.jina.ai/sse',
        headers: {'Authorization': 'Bearer '},
        env: {},
        apiKeyHint: '请在 Jina AI 官网获取 API Key (Bearer Token)',
        description: '多模态 AI 服务，支持网页内容提取、Embedding 和搜索结果抓取',
      ),
      _buildMcpConfig(
        name: 'Firecrawl',
        transport: 'sse',
        url: 'https://mcp.firecrawl.dev/v2/mcp',
        headers: {},
        env: {},
        apiKeyHint: '请在 Firecrawl 官网获取 API Key，也可免 Key 试用（免费版有限额）',
        description: '网页抓取与内容提取服务，可将任意网页转为干净的 Markdown 或结构化数据',
      ),
      _buildMcpConfig(
        name: 'Zhipu',
        transport: 'sse',
        url: 'https://open.bigmodel.cn/api/mcp/web_reader/mcp',
        headers: {'Authorization': 'Bearer '},
        env: {},
        apiKeyHint: '请在智谱 AI 开放平台获取 API Key (Bearer Token)',
        description: '智谱 AI 开放平台的网页阅读器 MCP 服务，支持网页内容抓取与理解',
      ),

      // ================================================================
      // HTTP Tools（纯 Dart 实现，无 MCP 协议，直接调 HTTP API）
      // ================================================================
      _buildMcpConfig(
        name: 'Brave Search',
        transport: 'http',
        url: 'https://api.search.brave.com/res/v1/web/search',
        headers: {'X-Subscription-Token': ''},
        env: {},
        isHttpTool: true,
        apiKeyHint: '请在 Brave Search 官网获取 API Key',
        description: '隐私优先的独立搜索引擎，提供高质量网络搜索结果（需配置 API Key）',
      ),
      _buildMcpConfig(
        name: 'Bocha',
        transport: 'http',
        url: 'https://api.bochaai.com/v1/web-search',
        headers: {'Authorization': 'Bearer '},
        env: {},
        isHttpTool: true,
        apiKeyHint: '请在博查 AI 开放平台获取 API Key (Bearer Token)',
        description: '博查 AI 网络搜索服务，提供智能化的中文网页搜索结果',
      ),
      _buildMcpConfig(
        name: 'Querit',
        transport: 'http',
        url: 'https://api.querit.ai/v1/search',
        headers: {'Authorization': 'Bearer '},
        env: {},
        isHttpTool: true,
        apiKeyHint: '请在 Querit 官网获取 API Key (Bearer Token)',
        description: 'Querit AI 搜索服务，提供智能搜索与内容发现能力',
      ),
      _buildMcpConfig(
        name: 'Searxng',
        transport: 'http',
        url: 'http://localhost:8080',
        headers: {},
        env: {},
        isHttpTool: true,
        apiKeyHint: '设置 SearXNG 实例 URL（如 http://your-instance:8080），可选 API Key',
        description: '自托管的元搜索引擎，聚合多种搜索源，注重隐私保护（需自建实例）',
      ),
    ];
  }

  /// 构建单个内置 MCP 配置项
  ProviderConfigItem _buildMcpConfig({
    required String name,
    required String transport,
    String? command,
    List<String>? args,
    String? url,
    Map<String, String>? headers,
    Map<String, String>? env,
    String? apiKeyHint,
    bool isHttpTool = false,
    String? description,
  }) {
    final typeConfig = <String, dynamic>{
      'transport': transport,
      'isVendor': true,
      'apiKeyHint': apiKeyHint,
    };
    if (description != null && description.isNotEmpty) {
      typeConfig['description'] = description;
    }
    if (command != null) typeConfig['command'] = command;
    if (args != null && args.isNotEmpty) typeConfig['args'] = args;
    if (url != null) typeConfig['url'] = url;
    if (headers != null && headers.isNotEmpty) typeConfig['headers'] = headers;
    if (env != null && env.isNotEmpty) typeConfig['env'] = env;
    if (isHttpTool) typeConfig['isHttpTool'] = true;

    return ProviderConfigItem(
      providerName: name,
      groupId: defaultMcpGroupIdForProvider(name),
      host: url ?? '',
      key: '',
      models: [
        ModelConfig(
          name: name,
          modelId: transport,
          typeConfig: typeConfig,
        ),
      ],
    );
  }

  /// 迁移：为已有 MCP 条目添加或更新内置 MCP 配置
  Future<void> _migrateBuiltinMcpConfigs(
    SharedPreferences prefs,
    List<ProviderEntry> entries,
  ) async {
    final mcpEntryIdx = entries.indexWhere((e) => e.type == 'mcp');
    if (mcpEntryIdx < 0) return;

    final mcpEntry = entries[mcpEntryIdx];
    final builtin = _createBuiltinMcpConfigs();
    final existingByName = {
      for (final c in mcpEntry.configs) c.providerName: c,
    };
    bool changed = false;

    for (final builtinConfig in builtin) {
      final existing = existingByName[builtinConfig.providerName];
      if (existing == null) {
        // 新增的配置
        mcpEntry.configs.add(builtinConfig);
        changed = true;
      } else {
        // 已有配置：检查是否需要更新（transport 或类型变化）
        final oldTypeConfig = existing.models.isNotEmpty
            ? existing.models[0].typeConfig
            : <String, dynamic>{};
        final newTypeConfig = builtinConfig.models.isNotEmpty
            ? builtinConfig.models[0].typeConfig
            : <String, dynamic>{};

        final oldTransport = oldTypeConfig['transport'] as String?;
        final oldIsRestApi = oldTypeConfig['isRestApi'] as bool? ?? false;
        final oldIsHttpTool = oldTypeConfig['isHttpTool'] as bool? ?? false;
        final newTransport = newTypeConfig['transport'] as String?;
        final newIsHttpTool = newTypeConfig['isHttpTool'] as bool? ?? false;

        // 如果 transport 变了（如 stdio→sse），或从 isRestApi 变成 isHttpTool，替换为新版
        if (oldTransport != newTransport ||
            oldIsRestApi ||
            oldIsHttpTool != newIsHttpTool) {
          final idx = mcpEntry.configs.indexOf(existing);
          if (idx >= 0) {
            // Preserve user's API key if they had one
            // A protocol upgrade must not invalidate assistant exclusions
            // or reactivate a service the user explicitly disabled.
            final updatedConfig = ProviderConfigItem.fromMap({
              ...builtinConfig.toMap(),
              'id': existing.id,
              'enabled': existing.enabled,
            });
            // Secure migration may already have moved this service's key out
            // of typeConfig and hydrated it into the in-memory config. Keep
            // its reference and key while upgrading the public preset row.
            updatedConfig.credentialRef = existing.credentialRef;
            updatedConfig.key = existing.key;
            updatedConfig.groupId =
                existing.groupId == builtinMcpServicesGroupId &&
                        oldTypeConfig['isVendor'] == true &&
                        builtinConfig.groupId == builtinSearchMcpGroupId
                    ? builtinSearchMcpGroupId
                    : existing.groupId ?? updatedConfig.groupId;
            if (oldTypeConfig['headers'] is Map) {
              updatedConfig.models[0].typeConfig['headers'] =
                  Map<String, dynamic>.from(oldTypeConfig['headers'] as Map);
            }
            final extractedApiKey = _extractApiKeyFromConfig(existing);
            final oldApiKey =
                extractedApiKey.isNotEmpty ? extractedApiKey : existing.key;
            if (oldApiKey.isNotEmpty) {
              updatedConfig.models[0].typeConfig['apiKey'] = oldApiKey;
              // Also update headers/env with the old key
              _applyApiKeyToTypeConfig(
                  updatedConfig.models[0].typeConfig, oldApiKey);
            }
            final connectivityTest = oldTypeConfig['connectivityTest'];
            if (connectivityTest is Map) {
              updatedConfig.models[0].typeConfig['connectivityTest'] =
                  Map<String, dynamic>.from(connectivityTest);
            }
            mcpEntry.configs[idx] = updatedConfig;
            changed = true;
          }
        } else {
          // Keep the same row for the description backfill below.
          if (existing.groupId == builtinMcpServicesGroupId &&
              oldTypeConfig['isVendor'] == true &&
              builtinConfig.groupId == builtinSearchMcpGroupId) {
            existing.groupId = builtinSearchMcpGroupId;
            changed = true;
          }
          // 补充缺失的描述信息（新添加字段）
          final oldDesc = oldTypeConfig['description'] as String?;
          final newDesc = newTypeConfig['description'] as String?;
          if ((oldDesc == null || oldDesc.isEmpty) &&
              newDesc != null &&
              newDesc.isNotEmpty) {
            final idx = mcpEntry.configs.indexOf(existing);
            if (idx >= 0) {
              final updatedConfig = existing.copy();
              final models = updatedConfig.models;
              if (models.isNotEmpty) {
                models[0].typeConfig['description'] = newDesc;
              }
              mcpEntry.configs[idx] = updatedConfig;
              changed = true;
            }
          }
        }
      }
    }

    if (changed) {
      entries[mcpEntryIdx] = mcpEntry;
      await prefs.setString(
        'provider_entries',
        jsonEncode(entries.map((e) => e.toMap()).toList()),
      );
    }
  }

  /// Extract API key from an existing config
  String _extractApiKeyFromConfig(ProviderConfigItem config) {
    final typeConfig = config.models.isNotEmpty
        ? config.models[0].typeConfig
        : <String, dynamic>{};
    // Placeholders ('Bearer ' 前缀等) are treated as unset so the migration
    // never captures a fake key (or the corrupted 'Bearer Bearer' legacy form).
    return McpServerConfig.extractApiKeyFromTypeConfig(typeConfig);
  }

  /// Apply an API key to a typeConfig (update headers/env placeholders)
  void _applyApiKeyToTypeConfig(
      Map<String, dynamic> typeConfig, String apiKey) {
    if (apiKey.isEmpty) return;
    typeConfig['apiKey'] = apiKey;
    // Update headers
    final headersRaw = typeConfig['headers'];
    if (headersRaw is Map) {
      for (final key in headersRaw.keys.toList()) {
        final val = headersRaw[key].toString();
        if (val.isEmpty || val.endsWith(' ')) {
          if (key.toLowerCase() == 'authorization') {
            headersRaw[key] = 'Bearer $apiKey';
          } else {
            headersRaw[key] = apiKey;
          }
        }
      }
    }
    // Update env
    final envRaw = typeConfig['env'];
    if (envRaw is Map) {
      for (final key in envRaw.keys.toList()) {
        final val = envRaw[key].toString();
        if (val.isEmpty) envRaw[key] = apiKey;
      }
    }
  }

  /// 损坏的 provider_entries 原始数据备份（对齐 conversations 的
  /// _backupCorruptConversationsFile 模式）：结构性损坏或全部条目损坏
  /// 时把原始 JSON 存到独立 key，最多保留 [_maxCorruptProviderBackups] 份，
  /// 避免回退默认后后续 _persist 把含 API key 的原始配置永久覆盖。
  Future<bool> _backupCorruptProviderEntries(
      SharedPreferences prefs, String corruptJson) async {
    try {
      final baseKey =
          'provider_entries_corrupt_${DateTime.now().millisecondsSinceEpoch}';
      var backupKey = baseKey;
      var suffix = 1;
      while (prefs.containsKey(backupKey)) {
        backupKey = '$baseKey.$suffix';
        suffix++;
      }
      final saved = await prefs.setString(backupKey, corruptJson);
      if (!saved) return false;
      // 只保留最近的 N 份
      final keys = prefs.getKeys().toList()
        ..sort()
        ..retainWhere((k) => k.startsWith('provider_entries_corrupt_'));
      while (keys.length > _maxCorruptProviderBackups) {
        await prefs.remove(keys.removeAt(0));
      }
      debugPrint(
          '[ProviderEntriesNotifier] 已备份损坏的 provider_entries 到 $backupKey');
      return true;
    } catch (e) {
      debugPrint('Failed to back up corrupt provider entries: $e');
      return false;
    }
  }

  Future<void> _persist({
    bool rethrowOnFailure = false,
    bool persistMcpGroups = true,
    ProviderEntriesState? stateToPersist,
  }) async {
    final operation = OperationLog.start(
      OperationLogModule.storage,
      OperationLogAction.providerPersist,
    );
    SharedPreferences? prefs;
    String? previousEntries;
    String? previousGroups;
    List<String>? previousDisabledBuiltinTools;
    var attemptedEntriesWrite = false;
    var attemptedGroupsWrite = false;
    var attemptedDisabledBuiltinToolsWrite = false;
    var partialWrite = false;
    try {
      prefs = await SharedPreferences.getInstance();
      final pendingCorruptEntries = _corruptProviderEntriesAwaitingBackup;
      if (pendingCorruptEntries != null) {
        final backedUp = await _backupCorruptProviderEntries(
          prefs,
          pendingCorruptEntries,
        );
        if (!backedUp) {
          throw StateError(
            'Cannot persist provider configuration before corrupt data is backed up.',
          );
        }
        _corruptProviderEntriesAwaitingBackup = null;
      }
      if (rethrowOnFailure) {
        previousEntries = prefs.getString('provider_entries');
        if (persistMcpGroups) {
          previousGroups = prefs.getString('mcp_provider_groups');
        }
        previousDisabledBuiltinTools =
            prefs.getStringList('disabled_builtin_tool_names');
      }
      final currentEntries = prefs.getString('provider_entries');
      if (_providerEntriesSourceUnreadable) {
        _reloadBeforeNextMutation = true;
        throw StateError('Stored provider entries require recovery.');
      }
      if (currentEntries != _loadedProviderEntriesSourceJson) {
        _reloadBeforeNextMutation = true;
        _providerEntriesSourceConflictGeneration++;
        throw StateError('Provider settings changed since they were loaded.');
      }

      final targetState = stateToPersist ?? state;
      final persistedSourceEntries = targetState.entries.map((entry) {
        if (entry.type != 'llm') return entry;
        return ProviderEntry(
          id: entry.id,
          type: entry.type,
          name: entry.name,
          enabled: entry.enabled,
          legacyFields: entry.legacyFields,
          configs: entry.configs
              .where((config) => !isLlmModelGroupProviderConfig(config))
              .toList(),
        );
      }).toList(growable: false);
      final migrationInput = jsonEncode(
        persistedSourceEntries.map((entry) {
          final serialized = entry.type == 'llm'
              ? entry.toCredentialMigrationMap()
              : entry.toMap();
          if (entry.type == 'llm') {
            final configs = serialized['configs'];
            if (configs is List) {
              for (var index = 0; index < configs.length; index++) {
                if (configs[index] is Map &&
                    index < entry.configs.length &&
                    entry.configs[index].key.isNotEmpty) {
                  (configs[index] as Map)['key'] = entry.configs[index].key;
                }
              }
            }
          }
          return serialized;
        }).toList(),
      );
      try {
        await LlmAccountMigrationService(
          preferences: _SharedPreferencesLlmAccountPreferences(prefs),
          credentialStore: _credentialStore,
        ).migrate(
          sourceProviderEntriesJson: migrationInput,
          expectedStoredProviderEntriesJson: currentEntries,
          checkExpectedStoredProviderEntriesJson: true,
        );
      } on LlmAccountMigrationException {
        _reloadBeforeNextMutation = true;
        if (prefs.getString('provider_entries') != currentEntries) {
          _providerEntriesSourceConflictGeneration++;
        }
        throw StateError('Secure credential migration is unavailable.');
      }
      final entriesAfterMigration = prefs.getString('provider_entries');
      _applyCredentialReferencesFromSavedEntries(
        persistedSourceEntries,
        entriesAfterMigration,
      );
      final persistedState = ProviderEntriesState(
        entries: persistedSourceEntries,
        mcpGroups: targetState.mcpGroups,
        disabledBuiltinToolNames: targetState.disabledBuiltinToolNames,
      );
      final json = jsonEncode(
        persistedState.entries.map((entry) {
          final map = entry.toMap();
          if (entry.type == 'llm') {
            map['configs'] = entry.configs
                .where((config) => !isLlmModelGroupProviderConfig(config))
                .map((config) => config.toMap())
                .toList();
          }
          return map;
        }).toList(),
      );
      if (prefs.getString('provider_entries') != entriesAfterMigration) {
        _reloadBeforeNextMutation = true;
        _providerEntriesSourceConflictGeneration++;
        throw StateError('Provider settings changed during persistence.');
      }
      attemptedEntriesWrite = entriesAfterMigration != previousEntries;
      if (entriesAfterMigration != json) {
        attemptedEntriesWrite = true;
        final entriesSaved = await prefs.setString('provider_entries', json);
        if (!entriesSaved) {
          partialWrite = true;
          operation.warn(OperationLogStage.writing);
        }
        if (rethrowOnFailure && !entriesSaved) {
          throw StateError('Failed to persist provider configuration.');
        }
      }
      if (persistMcpGroups) {
        attemptedGroupsWrite = true;
        final groupsSaved = await prefs.setString(
          'mcp_provider_groups',
          jsonEncode(
            persistedState.mcpGroups.map((group) => group.toMap()).toList(),
          ),
        );
        if (!groupsSaved) {
          partialWrite = true;
          operation.warn(OperationLogStage.writing);
        }
        if (rethrowOnFailure && !groupsSaved) {
          throw StateError('Failed to persist provider configuration.');
        }
      }
      attemptedDisabledBuiltinToolsWrite = true;
      final builtinToolsSaved = await prefs.setStringList(
        'disabled_builtin_tool_names',
        persistedState.disabledBuiltinToolNames.toList()..sort(),
      );
      if (!builtinToolsSaved) {
        partialWrite = true;
        operation.warn(OperationLogStage.writing);
      }
      if (rethrowOnFailure && !builtinToolsSaved) {
        throw StateError('Failed to persist provider configuration.');
      }
      if (partialWrite) {
        operation
            .fail(StateError('provider configuration persistence incomplete'));
      } else {
        operation.success();
      }
    } catch (e) {
      if (rethrowOnFailure) operation.warn(OperationLogStage.rollback);
      operation.fail(e);
      debugPrint('Failed to persist provider entries: $e');
      if (rethrowOnFailure) {
        var rollbackFailed = false;
        if (prefs != null) {
          if (attemptedEntriesWrite) {
            try {
              final restored = previousEntries == null
                  ? await prefs.remove('provider_entries')
                  : await prefs.setString('provider_entries', previousEntries);
              if (!restored) {
                rollbackFailed = true;
                debugPrint('Failed to roll back provider entries.');
              }
            } catch (rollbackError) {
              rollbackFailed = true;
              debugPrint(
                  'Failed to roll back provider entries: $rollbackError');
            }
          }
          if (attemptedGroupsWrite) {
            try {
              final restored = previousGroups == null
                  ? await prefs.remove('mcp_provider_groups')
                  : await prefs.setString(
                      'mcp_provider_groups', previousGroups);
              if (!restored) {
                rollbackFailed = true;
                debugPrint('Failed to roll back MCP groups.');
              }
            } catch (rollbackError) {
              rollbackFailed = true;
              debugPrint('Failed to roll back MCP groups: $rollbackError');
            }
          }
          if (attemptedDisabledBuiltinToolsWrite) {
            try {
              final restored = previousDisabledBuiltinTools == null
                  ? await prefs.remove('disabled_builtin_tool_names')
                  : await prefs.setStringList(
                      'disabled_builtin_tool_names',
                      previousDisabledBuiltinTools,
                    );
              if (!restored) {
                rollbackFailed = true;
                debugPrint('Failed to roll back built-in tool settings.');
              }
            } catch (rollbackError) {
              rollbackFailed = true;
              debugPrint(
                  'Failed to roll back built-in tool settings: $rollbackError');
            }
          }
        }
        if (rollbackFailed) throw const ProviderEntriesRollbackException();
        rethrow;
      }
    }
    _loadedProviderEntriesSourceJson = prefs?.getString('provider_entries');
    _reloadBeforeNextMutation = false;
  }

  void _applyCredentialReferencesFromSavedEntries(
    List<ProviderEntry> entries,
    String? savedJson,
  ) {
    if (savedJson == null) return;
    try {
      final decoded = jsonDecode(savedJson);
      if (decoded is! List) return;
      final referencesByConfigIdentity = <String, String>{};
      for (final entry in decoded.whereType<Map>()) {
        final entryId = entry['id'];
        if (entryId is! String || entry['configs'] is! List) continue;
        for (final config in (entry['configs'] as List).whereType<Map>()) {
          final id = config['id'];
          final reference = config['credentialRef'];
          if (id is String && reference is String) {
            referencesByConfigIdentity['$entryId\u0000$id'] = reference;
          }
        }
      }
      for (final entry in entries) {
        for (final config in entry.configs) {
          final reference =
              referencesByConfigIdentity['${entry.id}\u0000${config.id}'];
          if (reference != null && config.credentialRef == null) {
            config.credentialRef = reference;
          }
        }
      }
    } catch (_) {
      // A failed parse leaves the legacy state untouched for the next reload.
    }
  }
}
