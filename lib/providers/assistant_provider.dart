import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../models/assistant.dart';
import 'locale_provider.dart';
import '../services/assistant_catalog_service.dart';
import '../services/bundled_official_assistant_catalog.dart';

// ============================================================================
// Provider: selected assistant ID for the current session
// ============================================================================

/// ID of the currently selected assistant (in the assistant→topic→chat flow).
final selectedAssistantIdProvider = StateProvider<String?>((ref) => null);

/// Currently selected assistant object, derived from [selectedAssistantIdProvider].
final selectedAssistantProvider = Provider<Assistant?>((ref) {
  final id = ref.watch(selectedAssistantIdProvider);
  if (id == null) return null;
  final assistants = ref.watch(assistantProvider);
  return assistants.where((a) => a.id == id).firstOrNull;
});

/// Provider that resolves the default assistant (first one, or creates one).
/// Falls back to the first assistant in the list.
final defaultAssistantProvider = Provider<Assistant?>((ref) {
  final assistants = ref.watch(assistantProvider);
  if (assistants.isEmpty) return null;
  return assistants.first;
});

/// 解析一次发送实际应使用的助手（对话绑定优先）。
///
/// 优先级：
/// 1. [conversationAssistantId] —— 对话创建时绑定的助手（持久化）。
///    全局搜索等入口可能绕过"选择助手"页面直接打开其它助手的对话，
///    此时对话的绑定才是权威（与模型恢复链、话题页过滤一致）。
///    绑定助手已被删除时该项解析失败，继续向下回退。
/// 2. [sessionAssistant] —— 会话当前选择的助手。未绑定助手的旧对话
///    语义：跟随当前选择。
/// 3. 列表第一个助手（默认助手）—— 绑定与会话选择都不可用时兜底，
///    避免静默发出"无系统提示词"的请求。
///
/// 仅当助手列表为空（加载中/异常）时返回 null，调用方保持原行为。
Assistant? resolveAssistantForSend({
  required String? conversationAssistantId,
  required Assistant? sessionAssistant,
  required List<Assistant> assistants,
}) {
  final boundId = conversationAssistantId;
  if (boundId != null && boundId.isNotEmpty) {
    final bound = assistants.where((a) => a.id == boundId).firstOrNull;
    if (bound != null) return bound;
  }
  if (sessionAssistant != null) return sessionAssistant;
  return assistants.isEmpty ? null : assistants.first;
}

// ============================================================================
// Provider: list of all assistants
// ============================================================================

final assistantProvider =
    StateNotifierProvider<AssistantsNotifier, List<Assistant>>((ref) {
      final notifier = AssistantsNotifier();
      notifier._loading = notifier._load();
      return notifier;
    });

/// Completes after assistants have been read from persistence.
final assistantInitialLoadProvider = FutureProvider<void>((ref) async {
  await ref.watch(assistantProvider.notifier).ready;
});

class AssistantsNotifier extends StateNotifier<List<Assistant>> {
  AssistantsNotifier() : super([]);

  Future<void> _loading = Future<void>.value();
  Future<void> get ready => _loading;

  // --------------------------------------------------------------------------
  // Persistence
  // --------------------------------------------------------------------------

  Future<void> _load() async {
    SharedPreferences? prefs;
    var mayCreateDefault = true;
    try {
      prefs = await SharedPreferences.getInstance();
      final json = prefs.getString('assistants');
      if (json != null) {
        Object? decoded;
        var decodedSuccessfully = false;
        try {
          decoded = jsonDecode(json);
          decodedSuccessfully = true;
        } catch (e) {
          debugPrint('Failed to decode assistants: $e');
        }

        if (!decodedSuccessfully || decoded is! List) {
          mayCreateDefault = await _backupCorruptAssistantData(prefs, json);
        } else {
          final assistants = <Assistant>[];
          var hasMalformedRow = false;
          for (final row in decoded) {
            try {
              if (row is! Map<String, dynamic>) {
                throw const FormatException('Assistant row is not an object.');
              }
              assistants.add(Assistant.fromMap(row));
            } catch (e) {
              hasMalformedRow = true;
              debugPrint('Failed to load assistant row: $e');
            }
          }
          state = assistants;

          if (hasMalformedRow) {
            final backedUp = await _backupCorruptAssistantData(prefs, json);
            if (!backedUp) {
              mayCreateDefault = false;
            } else if (assistants.isNotEmpty) {
              await _persist();
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Failed to load assistants: $e');
    }
    // If no assistants, create a default one
    if (state.isEmpty && mayCreateDefault) {
      await _createDefaultAssistant(
        appLocalizationsForLocale(
          localeFromCode(prefs?.getString(localePreferenceKey)),
        ),
      );
    }
    await _syncBundledOfficialAssistants();
    // NOTE: Old conversation migration (null assistantId → default assistant)
    // is handled inside ConversationsNotifier._load() to avoid race conditions
    // between the two providers. See conversation_provider.dart.
  }

  Future<void> _syncBundledOfficialAssistants() async {
    try {
      final bundled = await loadBundledOfficialAssistantCatalog();
      final next = List<Assistant>.of(state);
      for (final item in bundled) {
        final index = next.indexWhere(
          (assistant) =>
              (assistant.official &&
                  assistant.officialCatalogId == item.catalogId) ||
              (assistant.remoteCatalogUrl == kDefaultAssistantCatalogUrl &&
                  assistant.remoteAssistantId == item.catalogId),
        );
        if (index < 0) {
          next.add(item.assistant);
          continue;
        }
        final existing = next[index];
        final changed =
            existing.remoteVersion != item.assistant.remoteVersion ||
            existing.remoteSha256 != item.assistant.remoteSha256;
        next[index] = existing.copyWith(
          name: changed ? item.assistant.name : existing.name,
          prompt: changed ? item.assistant.prompt : existing.prompt,
          description: changed
              ? item.assistant.description
              : existing.description,
          emoji: changed ? item.assistant.emoji : existing.emoji,
          official: true,
          officialCatalogId: item.catalogId,
          remoteVersion: item.assistant.remoteVersion,
          remoteSha256: item.assistant.remoteSha256,
        );
      }
      state = next;
      await _persist();
    } catch (e) {
      debugPrint('Bundled official assistant catalog unavailable: $e');
    }
  }

  Future<bool> _backupCorruptAssistantData(
    SharedPreferences prefs,
    String corruptJson,
  ) async {
    try {
      final backupKey =
          'assistants_corrupt_${DateTime.now().microsecondsSinceEpoch}';
      final saved = await prefs.setString(backupKey, corruptJson);
      if (!saved) return false;
      debugPrint('Backed up corrupt assistants to $backupKey');
      return true;
    } catch (e) {
      debugPrint('Failed to back up corrupt assistants: $e');
      return false;
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('assistants', toJson());
    } catch (e) {
      debugPrint('Failed to persist assistants: $e');
    }
  }

  /// Serializes current state to JSON string.
  String toJson() => jsonEncode(state.map((a) => a.toMap()).toList());

  /// Restores state from a JSON string (used for testing).
  void loadFromJson(String json) {
    try {
      final list = (jsonDecode(json) as List).cast<Map<String, dynamic>>();
      state = list.map((m) => Assistant.fromMap(m)).toList();
    } catch (e) {
      debugPrint('Failed to load assistants from JSON: $e');
    }
  }

  Future<void> _createDefaultAssistant(AppLocalizations localizations) async {
    state = [
      Assistant(
        name: localizations.builtInPromptGeneralName,
        prompt: localizations.assistantDefaultPrompt,
        emoji: '🤖',
      ),
    ];
    await _persist();
  }

  // --------------------------------------------------------------------------
  // Mutations
  // --------------------------------------------------------------------------

  /// Creates a new assistant and adds it to the list.
  Assistant createAssistant({
    required String name,
    required String prompt,
    String emoji = '🤖',
    String description = '',
    AssistantSettings? settings,
    String? defaultModelName,
    String? defaultModelId,
    String? defaultProviderName,
    Set<String>? defaultToolNames,
    String? modelId,
    String? remoteCatalogUrl,
    String? remoteFileUrl,
    String? remoteAssistantId,
    String? remoteVersion,
    String? remoteFormat,
    String? remoteSha256,
    String? remoteUpdatePolicy,
    bool remoteSecurityReview = false,
    Map<String, dynamic>? remoteExtensions,
    bool official = false,
    String? officialCatalogId,
  }) {
    final assistant = Assistant(
      name: name,
      prompt: prompt,
      emoji: emoji,
      description: description,
      settings: settings,
      defaultModelName: defaultModelName,
      defaultModelId: defaultModelId,
      defaultProviderName: defaultProviderName,
      defaultToolNames: defaultToolNames,
      modelId: modelId,
      remoteCatalogUrl: remoteCatalogUrl,
      remoteFileUrl: remoteFileUrl,
      remoteAssistantId: remoteAssistantId,
      remoteVersion: remoteVersion,
      remoteFormat: remoteFormat,
      remoteSha256: remoteSha256,
      remoteUpdatePolicy: remoteUpdatePolicy,
      remoteSecurityReview: remoteSecurityReview,
      remoteExtensions: remoteExtensions,
      official: official,
      officialCatalogId: officialCatalogId,
    );
    state = [...state, assistant];
    _persist();
    return assistant;
  }

  /// Applies a validated remote definition while preserving the local UUID
  /// and user-owned update/review preferences.
  void updateRemoteAssistant({
    required String localId,
    required Assistant replacement,
    required String remoteVersion,
    required String remoteFileUrl,
    required String remoteFormat,
    required String remoteSha256,
    Map<String, dynamic>? remoteExtensions,
  }) {
    state = state.map((assistant) {
      if (assistant.id != localId) return assistant;
      return assistant.copyWith(
        name: replacement.name,
        prompt: replacement.prompt,
        emoji: replacement.emoji,
        description: replacement.description,
        settings: replacement.settings,
        defaultModelName: replacement.defaultModelName,
        clearDefaultModelName: replacement.defaultModelName == null,
        defaultModelId: replacement.defaultModelId,
        clearDefaultModelId: replacement.defaultModelId == null,
        defaultProviderName: replacement.defaultProviderName,
        clearDefaultProviderName: replacement.defaultProviderName == null,
        defaultToolNames: replacement.defaultToolNames,
        clearDefaultToolNames: replacement.defaultToolNames == null,
        remoteVersion: remoteVersion,
        remoteFileUrl: remoteFileUrl,
        remoteFormat: remoteFormat,
        remoteSha256: remoteSha256,
        remoteExtensions: remoteExtensions,
      );
    }).toList();
    _persist();
  }

  /// Refreshes content from an explicitly reimported source while retaining
  /// the local UUID, settings, model/provider defaults, and tool defaults.
  void refreshRemoteAssistantSource({
    required String localId,
    required Assistant replacement,
    required String remoteVersion,
    required String remoteFileUrl,
    required String remoteFormat,
    required String remoteSha256,
    Map<String, dynamic>? remoteExtensions,
  }) {
    state = state.map((assistant) {
      if (assistant.id != localId) return assistant;
      return assistant.copyWith(
        name: replacement.name,
        prompt: replacement.prompt,
        emoji: replacement.emoji,
        description: replacement.description,
        remoteVersion: remoteVersion,
        remoteFileUrl: remoteFileUrl,
        remoteFormat: remoteFormat,
        remoteSha256: remoteSha256,
        remoteExtensions: remoteExtensions,
      );
    }).toList();
    _persist();
  }

  /// Updates fields of an existing assistant.
  void updateAssistant({
    required String id,
    String? name,
    String? prompt,
    String? emoji,
    String? description,
    AssistantSettings? settings,
    String? modelId,
  }) {
    state = state.map((a) {
      if (a.id != id) return a;
      return a.copyWith(
        name: name,
        prompt: prompt,
        emoji: emoji,
        description: description,
        settings: settings,
        modelId: modelId,
      );
    }).toList();
    _persist();
  }

  /// Updates only the settings of an assistant.
  void updateAssistantSettings({
    required String assistantId,
    double? temperature,
    bool? enableTemperature,
    double? topP,
    bool? enableTopP,
    int? maxTokens,
    bool? enableMaxTokens,
    bool? streamOutput,
    bool? enableWebSearch,
    int? maxToolCalls,
    bool? enableMaxToolCalls,
    int? maxToolOutputChars,
    bool? enableMaxToolOutputChars,
    double? frequencyPenalty,
    bool? enableFrequencyPenalty,
    double? presencePenalty,
    bool? enablePresencePenalty,
    int? seed,
    bool clearSeed = false,
    bool? enableSeed,
    List<CustomParameter>? customParameters,
  }) {
    state = state.map((a) {
      if (a.id != assistantId) return a;
      return a.copyWith(
        settings: a.settings.copyWith(
          temperature: temperature,
          enableTemperature: enableTemperature,
          topP: topP,
          enableTopP: enableTopP,
          maxTokens: maxTokens,
          enableMaxTokens: enableMaxTokens,
          streamOutput: streamOutput,
          enableWebSearch: enableWebSearch,
          maxToolCalls: maxToolCalls,
          enableMaxToolCalls: enableMaxToolCalls,
          maxToolOutputChars: maxToolOutputChars,
          enableMaxToolOutputChars: enableMaxToolOutputChars,
          frequencyPenalty: frequencyPenalty,
          enableFrequencyPenalty: enableFrequencyPenalty,
          presencePenalty: presencePenalty,
          enablePresencePenalty: enablePresencePenalty,
          seed: seed,
          clearSeed: clearSeed,
          enableSeed: enableSeed,
          customParameters: customParameters,
        ),
      );
    }).toList();
    _persist();
  }

  /// Updates an assistant's conversation defaults: the default model
  /// (display name + absolute identity, applied to NEW conversations) and
  /// the default enabled tool names (tools not in the set stay off in new
  /// conversations).
  ///
  /// Unlike [updateAssistant]'s copyWith semantics, a null [defaultModelName]
  /// here explicitly CLEARS the default ("暂不设置"：新话题回退到对话页模型
  /// 列表的第一个，显示顺序), so the assistant is rebuilt directly instead of
  /// via copyWith. [defaultModelId]/[defaultProviderName] 是绝对身份
  /// （API 模型 ID + 供应商名），与 [defaultModelName] 一起保存；重命名
  /// 显示名后默认模型仍可解析。
  ///
  /// ASYMMETRY: a null [defaultToolNames] KEEPS the assistant's previous
  /// tool-default state. Pass a non-null set — including an empty one, which
  /// means "configured, all tools off" — to set it. Pass [clearDefaultToolNames]
  /// = true (with a null [defaultToolNames]) to return the assistant to
  /// "never configured" (new topics auto-enable all tools again).
  ///
  /// 注意：编辑助手对话框的"取消配置"按钮已移除，UI 不再产生
  /// [clearDefaultToolNames] = true 的调用；该参数保留给测试与
  /// 未来入口使用。
  void updateAssistantDefaults({
    required String id,
    String? defaultModelName,
    String? defaultModelId,
    String? defaultProviderName,
    Set<String>? defaultToolNames,
    bool clearDefaultToolNames = false,
  }) {
    assert(
      !(clearDefaultToolNames && defaultToolNames != null),
      'clearDefaultToolNames 与 defaultToolNames 互斥：清除时集合应传 null',
    );
    state = state.map((a) {
      if (a.id != id) return a;
      return Assistant(
        id: a.id,
        name: a.name,
        prompt: a.prompt,
        emoji: a.emoji,
        description: a.description,
        settings: a.settings,
        modelId: a.modelId,
        defaultModelName: defaultModelName,
        defaultModelId: defaultModelId,
        defaultProviderName: defaultProviderName,
        // 拷贝一份：不持有调用方的可变 Set 实例（对话框保存后仍会复用）。
        // 传入非 null（含空集合）即视为"已配置默认工具"；
        // clearDefaultToolNames 显式回到"从未配置"（null）。
        defaultToolNames: clearDefaultToolNames
            ? null
            : defaultToolNames != null
            ? Set<String>.from(defaultToolNames)
            : a.defaultToolNames,
        official: a.official,
        officialCatalogId: a.officialCatalogId,
        remoteCatalogUrl: a.remoteCatalogUrl,
        remoteFileUrl: a.remoteFileUrl,
        remoteAssistantId: a.remoteAssistantId,
        remoteVersion: a.remoteVersion,
        remoteFormat: a.remoteFormat,
        remoteSha256: a.remoteSha256,
        remoteUpdatePolicy: a.remoteUpdatePolicy,
        remoteSecurityReview: a.remoteSecurityReview,
        remoteExtensions: a.remoteExtensions,
        createdAt: a.createdAt,
        updatedAt: DateTime.now(),
      );
    }).toList();
    _persist();
  }

  /// Deletes an assistant by [id].
  void deleteAssistant(String id) {
    if (state.any((assistant) => assistant.id == id && assistant.official)) {
      return;
    }
    state = state.where((a) => a.id != id).toList();
    _persist();
  }

  /// Moves the assistant at [from] to the [to] position.
  ///
  /// [from]/[to] are「移除后插入」indices — the same semantics as Flutter's
  /// `ReorderableListView.onReorderItem` (and the existing conversation
  /// reorder helper): the item at [from] is removed from the list first,
  /// then inserted at [to] on the truncated list. The order is persisted.
  void reorderAssistant(int from, int to) {
    if (from < 0 || from >= state.length) return;
    if (to < 0 || to >= state.length) return;
    if (from == to) return;
    final list = List.of(state);
    final item = list.removeAt(from);
    list.insert(to, item);
    state = list;
    _persist();
  }
}
