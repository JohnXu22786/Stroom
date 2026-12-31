import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../widgets/science/science_renderer.dart';
import '../models/assistant.dart';
import '../models/chat_message.dart';
import '../models/tool_call.dart';
import '../services/app_log_service.dart';
import '../services/attachment_storage.dart';
import '../services/attachment_recovery.dart';
import '../services/storage_service.dart';
import '../utils/web_file_store.dart';
import 'assistant_provider.dart';
import 'locale_provider.dart';
import 'chat_stream_provider.dart' show streamingConversationsProvider;
import 'temporary_conversation_settings_provider.dart'
    show loadTemporaryConversationDuration;

part 'conversation_notifier_persistence.dart';
part 'conversation_notifier_mutations.dart';

/// Legacy default retention used to interpret old duration-version records.
const Duration kTemporaryConversationDuration = Duration(hours: 1);
const int kTemporaryConversationDurationVersion = 2;

// ============================================================================
// Helper: auto-fix conversations with null assistantId
// ============================================================================

/// Ensures all conversations have an assigned assistantId.
///
/// On every load, any conversation with a null assistantId is assigned to the
/// default assistant. This replaces the old one-time migration flag approach
/// which failed if new null-assistantId conversations were created after the
/// migration flag was set, or if the default assistant wasn't persisted yet.
///
/// Returns true if any conversations were modified.
Future<bool> assignNullAssistantConversations(
  SharedPreferences prefs,
  List<Conversation> conversations, {
  List<dynamic> preservedRecords = const [],
}) async {
  try {
    // Check if any conversation has null assistantId
    final hasNull = conversations.any((c) => c.assistantId == null);
    if (!hasNull) return false;

    // Resolve the default assistant ID
    final defaultId = await _resolveDefaultAssistantId(prefs);
    if (defaultId == null) return false;

    // Assign the default ID to all null-assistantId conversations
    bool changed = false;
    for (final conv in conversations) {
      if (conv.assistantId == null) {
        conv.assistantId = defaultId;
        changed = true;
      }
    }

    // Persist the fix
    if (changed) {
      final records = <dynamic>[
        ...conversations.map(
          (conversation) =>
              conversation.toMap(includeSkillContentSnapshots: true),
        ),
        ...preservedRecords,
      ];
      await prefs.setString('conversations', jsonEncode(records));
      debugPrint(
        'Auto-assigned null-assistantId conversations to default assistant ($defaultId)',
      );
    }

    return changed;
  } catch (e) {
    debugPrint('Failed to auto-assign null-assistantId conversations: $e');
    return false;
  }
}

/// Resolves the default assistant ID from in-memory state or SharedPreferences.
///
/// Tries in order:
/// 1. The first assistant from [assistantProvider] (in-memory, if initialized)
/// 2. The first assistant from SharedPreferences
/// 3. Creates a new default assistant and persists it
Future<String?> _resolveDefaultAssistantId(SharedPreferences prefs) async {
  // Try from SharedPreferences first (safe across provider boundaries)
  final assistantsJson = prefs.getString('assistants');
  var shouldBackUpAssistants = false;
  if (assistantsJson != null && assistantsJson.isNotEmpty) {
    try {
      final decoded = jsonDecode(assistantsJson);
      if (decoded is List) {
        for (final value in decoded) {
          if (value is! Map<String, dynamic>) continue;
          final savedId = value['id'];
          if (savedId is! String || savedId.trim().isEmpty) continue;
          try {
            final id = Assistant.fromMap(value).id;
            if (id.trim().isNotEmpty) return id;
          } on Object catch (e) {
            debugPrint('Ignoring malformed saved assistant row: $e');
          }
        }
        shouldBackUpAssistants = decoded.isNotEmpty;
      } else {
        shouldBackUpAssistants = true;
      }
    } on FormatException catch (e) {
      debugPrint(
        'Ignoring malformed saved assistants while repairing chats: $e',
      );
      shouldBackUpAssistants = true;
    }
  }

  if (shouldBackUpAssistants) {
    // Keep the only recoverable copy before replacing malformed data with a
    // newly-created default assistant.
    try {
      const backupPrefix = 'assistants_corrupt_backup';
      var backupKey = backupPrefix;
      var backupIndex = 1;
      while (prefs.containsKey(backupKey)) {
        backupKey = '${backupPrefix}_$backupIndex';
        backupIndex++;
      }
      final backedUp = await prefs.setString(backupKey, assistantsJson!);
      if (!backedUp) return null;
    } on Object catch (backupError) {
      debugPrint('Could not back up malformed saved assistants: $backupError');
      return null;
    }
  }

  // No assistants exist yet - create a default one
  final localizations = appLocalizationsForLocale(
    localeFromCode(prefs.getString(localePreferenceKey)),
  );
  final defaultAssistant = Assistant(
    name: localizations.builtInPromptGeneralName,
    prompt: localizations.assistantDefaultPrompt,
    emoji: '🤖',
  );
  await prefs.setString('assistants', jsonEncode([defaultAssistant.toMap()]));
  debugPrint(
    'Created default assistant during migration (${defaultAssistant.id})',
  );
  return defaultAssistant.id;
}

// ============================================================================
// Conversation model
// ============================================================================

class Conversation {
  final String id;
  String title;
  final DateTime createdAt;
  DateTime updatedAt;
  List<ChatMessage> messages;
  bool isPinned;
  int sortOrder;
  String? assistantId;
  String draftText;
  List<InlineMessageReference> draftInlineReferences;

  /// 未发送的附件草稿（按对话隔离，与 [draftText] 一起持久化）。
  ///
  /// 图片附件带预压缩 base64（[Attachment.base64Data]，序列化时仅
  /// 携带已压缩完成的载荷，见 _saveDraftImmediately 的快照规则）；
  /// 文件/未压缩完成的图片只存引用（storagePath），恢复时重新读取。
  /// 发送成功后清空。
  List<Attachment> draftAttachments = [];

  /// Per-conversation set of MCP/built-in tool names that the user has enabled.
  /// Defaults to empty (interpreted by the chat page as "auto-enable all
  /// available tools" for new conversations; explicit empty is preserved
  /// via [hasExplicitEnabledMcpTools]).
  Set<String> enabledMcpToolNames = {};

  /// Whether the user has explicitly touched the MCP/built-in tool toggles
  /// in the "可用工具" panel for this conversation. Used to distinguish
  /// "new conversation — auto-enable all" (false) from "user toggled every
  /// tool off" (true). Persisted as a boolean flag so an explicit-empty
  /// set survives serialization.
  bool hasExplicitEnabledMcpTools = false;

  /// 上下文压缩产生的锚定摘要（对话被压缩过时为非空）。
  /// 注入后续请求的 system 级内容；UI 显示"上下文已压缩"banner。
  /// v3 原位演进：旧数据缺省 null。
  String? contextSummary;

  /// 压缩时记录的"尾部起点"消息 ID。
  ///
  /// prune 扫描时遇到该消息即停止（它及其之前 = 已压缩内容，不再处理，
  /// 遇到 summary 消息时停止扫描。
  String? compactionTailStartId;

  /// 标题是否为自动生成（截断或 AI 标题）。
  /// true 表示用户可以放心让 AI 标题助手覆盖；
  /// false 表示用户手动改过，不得覆盖（自动生成标题状态）。
  bool titleAutoGenerated = false;

  /// The display name of the model that was last used to send a message
  /// in this conversation. When set, the chat page restores this model
  /// on re-entry, taking priority over the assistant default / first model.
  /// Also pre-set at creation from the assistant's default model
  /// ([Assistant.defaultModelName]) so new topics honor the assistant
  /// defaults on first entry; the user's own switches afterwards always
  /// win (see [updateLastUsedModel]).
  /// Null for conversations that haven't used a specific model yet.
  String? lastUsedModelName;

  /// 该对话记录模型的 API 模型 ID（绝对身份）。
  ///
  /// 与 [lastUsedModelName] 一起持久化：显示名可能因模型/供应商重命名
  /// 而过期，模型 ID + 供应商名在重命名后仍能解析回同一模型。旧数据
  /// （仅显示名）为 null，回退到显示名匹配。
  String? lastUsedModelId;

  /// 该对话记录模型的供应商名称（绝对身份的一部分）。
  String? lastUsedProviderName;

  /// Stable provider configuration identity for duplicate names and model IDs.
  String? lastUsedProviderConfigId;

  /// Most recently read assistant message, used to keep conversation previews
  /// unread only until the user opens that conversation.
  String? lastReadMessageId;

  /// Explicit unread state set from the conversation list. This is separate
  /// from [lastReadMessageId] because legacy records without that marker are
  /// interpreted as read during migration.
  bool isManuallyUnread;

  /// Only a successful reply at the end of the history can produce a new
  /// unread indicator. A user message, partial reply or error cannot.
  String? get completedReplyId {
    final last = messages.lastOrNull;
    if (last == null ||
        last.role != 'assistant' ||
        last.isStreaming ||
        last.isError) {
      return null;
    }
    return last.id;
  }

  bool isUnread({required bool isRunning}) {
    final replyId = completedReplyId;
    return isManuallyUnread ||
        (!isRunning && replyId != null && replyId != lastReadMessageId);
  }

  /// 最近一次请求的实际输入 token 数（来自 API 返回的 usage，非估算）。
  /// 用于标题栏下方的上下文显示与压缩触发判断。null = 尚无计量。
  int? lastInputTokens;

  /// 最近一次请求的实际输出 token 数（来自 API usage）。
  int? lastOutputTokens;

  /// 累计花费（美元）。每次请求完成后按模型价格累加。
  double totalCost = 0;

  /// 是否为临时对话：离开当前对话后开始保留倒计时，到期自动删除。
  bool isTemporary = false;

  /// 离开对话后保存的过期时间。临时对话当前可见时为空，表示计时尚未开始。
  DateTime? temporaryExpiresAt;

  /// Legacy remaining time captured while an assistant response was active.
  /// A non-null value is reconciled on process restart.
  int? temporaryPausedRemainingMilliseconds;

  /// Stored expiry-duration version; older records omit this field.
  int temporaryExpiryVersion = kTemporaryConversationDurationVersion;

  /// In-memory signal for the header's one-shot success/activation feedback.
  int temporaryExpiryRevision = 0;

  /// Starts a fresh retention window when a temporary conversation is left.
  void resetTemporaryExpiry(DateTime startedAt, Duration duration) {
    if (!isTemporary) return;
    temporaryExpiresAt = startedAt.add(duration);
    temporaryExpiryVersion = kTemporaryConversationDurationVersion;
    temporaryPausedRemainingMilliseconds = null;
  }

  void pauseTemporaryExpiry(DateTime pausedAt) {
    if (!isTemporary ||
        temporaryExpiresAt == null ||
        temporaryPausedRemainingMilliseconds != null) {
      return;
    }
    temporaryPausedRemainingMilliseconds = temporaryExpiresAt!
        .difference(pausedAt)
        .inMilliseconds
        .clamp(0, const Duration(hours: 24).inMilliseconds);
  }

  void resumeTemporaryExpiry(DateTime resumedAt) {
    final remaining = temporaryPausedRemainingMilliseconds;
    if (!isTemporary || remaining == null) return;
    temporaryExpiresAt = resumedAt.add(Duration(milliseconds: remaining));
    temporaryPausedRemainingMilliseconds = null;
  }

  Conversation({
    String? id,
    required this.title,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<ChatMessage>? messages,
    this.isPinned = false,
    this.sortOrder = 0,
    this.assistantId,
    this.draftText = '',
    List<InlineMessageReference>? draftInlineReferences,
    List<Attachment>? draftAttachments,
    Set<String>? enabledMcpToolNames,
    this.hasExplicitEnabledMcpTools = false,
    this.contextSummary,
    this.compactionTailStartId,
    this.titleAutoGenerated = false,
    this.lastUsedModelName,
    this.lastUsedModelId,
    this.lastUsedProviderName,
    this.lastUsedProviderConfigId,
    this.lastReadMessageId,
    this.isManuallyUnread = false,
    this.lastInputTokens,
    this.lastOutputTokens,
    this.totalCost = 0,
    this.isTemporary = false,
    this.temporaryExpiresAt,
    this.temporaryPausedRemainingMilliseconds,
    this.temporaryExpiryVersion = kTemporaryConversationDurationVersion,
  })  : id = id ?? const Uuid().v4(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now(),
        messages = messages ?? [],
        enabledMcpToolNames = enabledMcpToolNames ?? {},
        draftAttachments = draftAttachments ?? [],
        draftInlineReferences = draftInlineReferences ?? [];

  Map<String, dynamic> toMap({bool includeSkillContentSnapshots = false}) => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
    'messages': messages
        .map(
          (message) => message.toMap(
            includeSkillContentSnapshots: includeSkillContentSnapshots,
          ),
        )
        .toList(),
        'isPinned': isPinned,
        'sortOrder': sortOrder,
        if (assistantId != null) 'assistantId': assistantId,
        'draftText': draftText,
        if (draftInlineReferences.isNotEmpty)
          'draftInlineReferences': draftInlineReferences.map((reference) => reference.toMap()).toList(),
        // 草稿附件序列化时携带 base64Data：快照在 composer 侧已过滤
        // （仅图片的压缩产物），历史消息附件不走此路径不受影响。
        if (draftAttachments.isNotEmpty)
          'draftAttachments': draftAttachments
              .map((a) => a.toMap(includeBase64Data: true))
              .toList(),
        if (contextSummary != null) 'contextSummary': contextSummary,
        if (compactionTailStartId != null)
          'compactionTailStartId': compactionTailStartId,
        if (titleAutoGenerated) 'titleAutoGenerated': true,
        // Persist the explicit-empty flag so a user who toggled every tool
        // off doesn't accidentally get them all re-enabled next time.
        if (hasExplicitEnabledMcpTools) 'hasExplicitEnabledMcpTools': true,
        // Persist the set whenever the user has explicitly touched the toggles,
        // even if it's empty. Otherwise omit it so new conversations fall back
        // to the "auto-enable all" default.
        if (hasExplicitEnabledMcpTools)
          'enabledMcpToolNames': enabledMcpToolNames.toList(),
        if (lastUsedModelName != null && lastUsedModelName!.isNotEmpty)
          'lastUsedModelName': lastUsedModelName,
        if (lastUsedModelId != null && lastUsedModelId!.isNotEmpty)
          'lastUsedModelId': lastUsedModelId,
        if (lastUsedProviderName != null && lastUsedProviderName!.isNotEmpty)
          'lastUsedProviderName': lastUsedProviderName,
        if (lastUsedProviderConfigId != null &&
            lastUsedProviderConfigId!.isNotEmpty)
          'lastUsedProviderConfigId': lastUsedProviderConfigId,
        // Persist null explicitly so reload can distinguish an unread
        // baseline from legacy records that never stored a read marker.
        'lastReadMessageId': lastReadMessageId,
        if (isManuallyUnread) 'isManuallyUnread': true,
        if (lastInputTokens != null) 'lastInputTokens': lastInputTokens,
        if (lastOutputTokens != null) 'lastOutputTokens': lastOutputTokens,
        if (totalCost > 0) 'totalCost': totalCost,
        if (isTemporary) 'isTemporary': true,
        if (temporaryExpiresAt != null)
          'temporaryExpiresAt': temporaryExpiresAt!.toIso8601String(),
        if (isTemporary && temporaryPausedRemainingMilliseconds != null)
          'temporaryPausedRemainingMilliseconds':
              temporaryPausedRemainingMilliseconds,
        if (isTemporary) 'temporaryExpiryVersion': temporaryExpiryVersion,
      };

  factory Conversation.fromMap(Map<String, dynamic> map) {
    // Defensive DateTime parsing for createdAt
    DateTime? createdAt;
    final createdAtRaw = map['createdAt'];
    if (createdAtRaw != null && createdAtRaw is String) {
      try {
        createdAt = DateTime.parse(createdAtRaw);
      } catch (_) {
        createdAt = DateTime.now();
      }
    }

    // Defensive DateTime parsing for updatedAt
    DateTime? updatedAt;
    final updatedAtRaw = map['updatedAt'];
    if (updatedAtRaw != null && updatedAtRaw is String) {
      try {
        updatedAt = DateTime.parse(updatedAtRaw);
      } catch (_) {
        updatedAt = DateTime.now();
      }
    }

    // Defensive message parsing: skip invalid entries so a single corrupt
    // message does not prevent loading the entire conversation.
    List<ChatMessage> messages = [];
    final messagesRaw = map['messages'];
    if (messagesRaw is List) {
      for (final e in messagesRaw) {
        if (e is Map) {
          try {
            messages.add(ChatMessage.fromMap(Map<String, dynamic>.from(e)));
          } catch (_) {
            // Skip corrupt message — log is optional to avoid noise
          }
        }
      }
    }

    // 回填附件所属对话 ID（功能上线前的旧数据没有该字段）：
    // 图片压缩磁盘缓存按（对话, 哈希）定位，回填后旧对话的图片也能
    // 在发送时/选中后写入缓存，避免"重启后每次发送都重新压缩"。
    final backfillConvId = map['id'];
    if (backfillConvId is String && backfillConvId.isNotEmpty) {
      for (final m in messages) {
        for (final a in m.attachments) {
          a.conversationId ??= backfillConvId;
        }
      }
    }

    // Defensive draft attachment parsing（草稿附件，含图片压缩 base64）
    List<Attachment> draftAttachments = [];
    final draftAttsRaw = map['draftAttachments'];
    if (draftAttsRaw is List) {
      for (final e in draftAttsRaw) {
        if (e is Map) {
          try {
            final a = Attachment.fromMap(Map<String, dynamic>.from(e));
            if (a.fileName.isNotEmpty || a.storagePath.isNotEmpty) {
              a.conversationId ??= backfillConvId is String
                  ? backfillConvId
                  : null;
              draftAttachments.add(a);
            }
          } catch (_) {
            // Skip corrupt draft attachment
          }
        }
      }
    }

    // Defensive enabledMcpToolNames parsing
    Set<String> enabledMcpToolNames = {};
    final toolsRaw = map['enabledMcpToolNames'];
    if (toolsRaw is List) {
      enabledMcpToolNames = toolsRaw.map((e) => e.toString()).toSet();
    }
    // 迁移：todowrite / todoread 已合并为单一 todowrite（读写一体）。
    // 旧数据里仅显式开启 todoread 的对话，把该偏好迁移为 todowrite，
    // 避免合并后 todo 工具在该对话中静默失效（仅开启 todoread 时
    // 新工具名不在启用集里，会被当成"未启用"）。
    if (enabledMcpToolNames.remove('todoread')) {
      enabledMcpToolNames.add('todowrite');
    }
    // hasExplicitEnabledMcpTools is true if the user has touched the toggles
    // for this conversation. Defaults to false (new conversation → auto-enable
    // all available tools). Persisted explicitly so an empty
    // enabledMcpToolNames set survives serialization.
    final hasExplicitRaw = map['hasExplicitEnabledMcpTools'];
    final hasExplicit = hasExplicitRaw is bool ? hasExplicitRaw : false;
    final lastUsedRaw = map['lastUsedModelName'];
    final lastUsedModel = lastUsedRaw is String ? lastUsedRaw : null;
    final lastUsedIdRaw = map['lastUsedModelId'];
    final lastUsedProviderRaw = map['lastUsedProviderName'];
    final lastUsedProviderConfigRaw = map['lastUsedProviderConfigId'];
    final lastReadMessageIdRaw = map['lastReadMessageId'];
    final isManuallyUnreadRaw = map['isManuallyUnread'];
    var lastReadMessageId = lastReadMessageIdRaw is String
        ? lastReadMessageIdRaw
        : null;
    if (lastReadMessageIdRaw is! String &&
        (!map.containsKey('lastReadMessageId') ||
            lastReadMessageIdRaw != null)) {
      for (final message in messages.reversed) {
        if (message.role == 'assistant' && !message.isStreaming) {
          lastReadMessageId = message.id;
          break;
        }
      }
    }

    // 数值字段统一用 num 兼容（web 端 JSON 大整数可能反序列化为
    // double，如 sortOrder 存成 3.0）；类型不匹配时给默认值而非
    // 抛错丢弃整条对话（与 messages 逐条防御力度一致）。
    final sortOrderRaw = map['sortOrder'];
    final sortOrder = sortOrderRaw is num && sortOrderRaw.isFinite
        ? sortOrderRaw.toInt()
        : 0;
    final lastInputRaw = map['lastInputTokens'];
    final lastOutputRaw = map['lastOutputTokens'];
    final idRaw = map['id'];
    final titleRaw = map['title'];
    final assistantIdRaw = map['assistantId'];
    final draftRaw = map['draftText'];
    final draftInlineReferencesRaw = map['draftInlineReferences'];
    final contextSummaryRaw = map['contextSummary'];
    final tailStartRaw = map['compactionTailStartId'];
    final titleAutoRaw = map['titleAutoGenerated'];
    final isPinnedRaw = map['isPinned'];

    // temporaryExpiresAt is absent while a temporary chat is visible. Keep
    // isTemporary so startup recovery can start a deadline for records that
    // were saved while the app was away from the conversation.
    final isTemporaryRaw = map['isTemporary'];
    DateTime? temporaryExpiresAt;
    final tempExpiresRaw = map['temporaryExpiresAt'];
    if (tempExpiresRaw is String) {
      try {
        temporaryExpiresAt = DateTime.parse(tempExpiresRaw);
      } catch (_) {
        temporaryExpiresAt = null;
      }
    }
    final isTemporary = isTemporaryRaw is bool && isTemporaryRaw;
    final temporaryExpiryVersionRaw = map['temporaryExpiryVersion'];
    final temporaryExpiryVersion = temporaryExpiryVersionRaw is int
        ? temporaryExpiryVersionRaw
        : 0;
    final pausedRemainingRaw = map['temporaryPausedRemainingMilliseconds'];
    final temporaryPausedRemainingMilliseconds =
        pausedRemainingRaw is int && pausedRemainingRaw >= 0
            ? pausedRemainingRaw
            : null;

    return Conversation(
      id: idRaw is String ? idRaw : null,
      title: titleRaw is String ? titleRaw : '',
      createdAt: createdAt,
      updatedAt: updatedAt,
      messages: messages,
      isPinned: isPinnedRaw is bool ? isPinnedRaw : false,
      sortOrder: sortOrder,
      assistantId: assistantIdRaw is String ? assistantIdRaw : null,
      draftText: draftRaw is String ? draftRaw : '',
      draftInlineReferences: draftInlineReferencesRaw is List
          ? draftInlineReferencesRaw
              .map(InlineMessageReference.fromMap)
              .whereType<InlineMessageReference>()
              .where((reference) =>
                  draftRaw is String && reference.end <= draftRaw.length)
              .toList()
          : const <InlineMessageReference>[],
      draftAttachments: draftAttachments,
      enabledMcpToolNames: enabledMcpToolNames,
      hasExplicitEnabledMcpTools: hasExplicit,
      contextSummary: contextSummaryRaw is String ? contextSummaryRaw : null,
      compactionTailStartId: tailStartRaw is String ? tailStartRaw : null,
      titleAutoGenerated: titleAutoRaw is bool ? titleAutoRaw : false,
      lastUsedModelName: lastUsedModel,
      lastUsedModelId: lastUsedIdRaw is String ? lastUsedIdRaw : null,
      lastUsedProviderName: lastUsedProviderRaw is String
          ? lastUsedProviderRaw
          : null,
      lastUsedProviderConfigId: lastUsedProviderConfigRaw is String
          ? lastUsedProviderConfigRaw
          : null,
      lastReadMessageId: lastReadMessageId,
      isManuallyUnread: isManuallyUnreadRaw is bool && isManuallyUnreadRaw,
      lastInputTokens: lastInputRaw is num && lastInputRaw.isFinite
          ? lastInputRaw.toInt()
          : null,
      lastOutputTokens: lastOutputRaw is num && lastOutputRaw.isFinite
          ? lastOutputRaw.toInt()
          : null,
      totalCost: (map['totalCost'] is num)
          ? (map['totalCost'] as num).toDouble()
          : 0,
      isTemporary: isTemporary,
      temporaryExpiresAt: temporaryExpiresAt,
      temporaryPausedRemainingMilliseconds: isTemporary
          ? temporaryPausedRemainingMilliseconds
          : null,
      temporaryExpiryVersion: temporaryExpiryVersion,
    );
  }

  @override
  String toString() => 'Conversation(id: $id, title: $title)';
}

// ============================================================================
// 稳定的"置顶优先"排序
// ============================================================================

/// 稳定的"置顶优先"排序：置顶对话在前、非置顶对话在后，块内严格保持
/// 传入顺序。
///
/// 不能用 [List.sort] 配合"比较器对同组返回 0"实现：Dart 的 `List.sort`
/// 在列表长度超过 33 时使用 dual-pivot quicksort（不稳定排序），等键元素
/// 会被任意重排——这是对话条目较多时列表顺序"自动乱掉"的根源（条目少
/// 于 34 时走稳定的插入排序，故少量条目不出问题）。
///
/// 分区实现 O(n)，天然稳定。
///
/// 这也是存储不变量：`ConversationsNotifier` 的 state 必须始终保持本
/// 函数的结果顺序（显示顺序 == 存储顺序），否则拖拽跨置顶/非置顶边界
/// 时会产生显示层无法表达的隐藏交错顺序，取消置顶或切换助手后乱序才
/// 会暴露。
List<Conversation> pinnedFirstStable(List<Conversation> conversations) {
  final pinned = <Conversation>[];
  final unpinned = <Conversation>[];
  for (final c in conversations) {
    (c.isPinned ? pinned : unpinned).add(c);
  }
  return [...pinned, ...unpinned];
}

// ============================================================================
// Providers
// ============================================================================

/// ID of the currently active conversation, or null if none is selected.
final activeConversationIdProvider = StateProvider<String?>((ref) => null);

typedef AttachmentRelink = ({
  String conversationId,
  String? messageId,
  Attachment before,
  Attachment? after,
});
final attachmentRelinkProvider = StateProvider<AttachmentRelink?>(
  (ref) => null,
);

final conversationSearchQueryProvider = StateProvider<String>((ref) => '');

/// 每秒递增一次（只要存在任意未到期临时对话）。仅倒计时胶囊等需要
/// **周期性刷新**的 UI 监听它，避免按秒重建整个对话列表/聊天页。
final temporaryCountdownTickProvider = StateProvider<int>((ref) => 0);

/// Persistent list of all conversations.
final conversationsProvider =
    StateNotifierProvider<ConversationsNotifier, List<Conversation>>((ref) {
  final notifier = ConversationsNotifier(ref);
  notifier._initialLoad = notifier._load();
  return notifier;
});

/// Completes after conversations have been read from persistence.
final conversationsInitialLoadProvider = FutureProvider<void>((ref) async {
  await ref.watch(conversationsProvider.notifier).ready;
});

class ConversationsNotifier extends StateNotifier<List<Conversation>> {
  final Map<String, ({
    int token,
    String text,
    List<Attachment>? attachments,
    List<InlineMessageReference>? references,
  })> _teardownDrafts = {};
  int _teardownDraftToken = 0;
  final Map<String, int> _temporaryVisibilityRequestById = {};
  final Set<String> _visibleTemporaryConversationIds = {};
  final Map<String, int> _temporaryGenerationHoldsById = {};
  final Ref _ref;
  @visibleForTesting
  final Future<bool> Function(
    SharedPreferences prefs,
    String key,
    String value,
  )?
  corruptConversationBackupWriter;
  @visibleForTesting
  final Future<void> Function()? corruptConversationBackupAfterWrite;
  List<dynamic> _unparsedConversationRecords = [];
  String? _corruptConversationDataAwaitingBackup;
  String? _corruptConversationRecoveryGuard;
  String? _corruptConversationRecoveryPersistedFrom;
  String? _corruptConversationRecoveryPersistedJson;

  ConversationsNotifier(
    this._ref, {
    @visibleForTesting this.corruptConversationBackupWriter,
    @visibleForTesting this.corruptConversationBackupAfterWrite,
  }) : super([]);

  List<Conversation> get currentConversations => state;

  Future<void> _initialLoad = Future<void>.value();

  /// Preserve write order when an immediate removal follows a pending create
  /// or message save. The later deletion must be the last value on disk.
  Future<void> _persistQueue = Future<void>.value();

  /// Attachment paths to remove after a successful snapshot no longer refers to them.
  final Set<String> _pendingDraftAttachmentFileDeletes = <String>{};

  /// Compressed caches to remove after a successful snapshot no longer refers
  /// to their hashes.
  final Map<({String? conversationId, String hash}), Future<void>>
      _pendingDraftAttachmentCacheDeletes = {};

  /// A single queued periodic stream save may be updated until an explicit
  /// persistence operation establishes an ordering barrier.
  _CoalescedStreamPersist? _coalescedStreamPersist;

  /// Identifies full snapshots in queue order so cleanup can protect paths
  /// referenced by any later snapshot that has not completed yet.
  int _persistRequestGeneration = 0;

  /// References held by full snapshots that are queued but not completed.
  final Map<int, Set<String>> _queuedDraftAttachmentPathsByPersistRequest = {};
  final Map<int, Set<({String? conversationId, String hash})>>
      _queuedDraftAttachmentCachesByPersistRequest = {};

  /// Message IDs with checkpoint records that still need to be replayed or
  /// invalidated by an explicit history edit.
  final Set<String> _streamCheckpointKeys = <String>{};
  bool _streamCheckpointKeyIndexIsCurrent = false;
  bool _streamJournalPresent = false;
  bool _streamCheckpointReplayInProgress = false;
  final Map<String, Set<String>> _pendingMessageDeletionIds = {};
  final Map<String, Set<String>> _pendingUnindexedMessageDeletionIds = {};
  final Map<String, Set<String>> _pendingMessageRestorationIds = {};

  /// Conversations whose deletion rollback marker could not be appended.
  /// Persist their creation timestamps so replay can keep the matching
  /// restored records until the journal is successfully cleared.
  final Map<String, String> _pendingRestoredConversations = <String, String>{};
  final Map<String, Map<String, dynamic>>
      _pendingRestoredConversationSnapshots = <String, Map<String, dynamic>>{};
  final Map<String, DateTime> _conversationDeletionTimestamps =
      <String, DateTime>{};

  /// Resolves when saved conversations have been merged into memory. Producers
  /// using a deterministic ID must wait before replacing a prior attempt.
  Future<void> get ready => _initialLoad;

  @visibleForTesting
  Future<void> loadForTesting() => _initialLoad = _load();

  @visibleForTesting
  Future<bool> persistNowForTesting() => _persistCoreResult();

  @visibleForTesting
  Future<void> waitForPersistenceQueueForTesting() => _persistQueue;

  Timer? _persistTimer;

  /// Captures a composer snapshot without changing provider state. Composer
  /// disposal can happen while Riverpod is finalizing a widget subtree, so the
  /// snapshot is merged either in a later microtask or in this notifier's
  /// final persistence pass.
  int? stageDraftForTeardown(
    String conversationId,
    String draftText, {
    List<Attachment>? draftAttachments,
    List<InlineMessageReference>? draftInlineReferences,
    String? expectedDraftText,
    String? expectedDraftAttachmentSignature,
    String? expectedDraftInlineReferenceSignature,
  }) {
    if (expectedDraftText != null &&
        !draftSnapshotMatches(
              conversationId,
              expectedDraftText,
              attachmentSignature: expectedDraftAttachmentSignature,
              inlineReferenceSignature: expectedDraftInlineReferenceSignature,
            ) &&
        !draftSnapshotMatches(
          conversationId,
          draftText,
          attachmentSignature: draftAttachments == null
              ? null
              : _draftAttachmentSignature(draftAttachments),
          inlineReferenceSignature: draftInlineReferences == null
              ? null
              : _draftInlineReferenceSignature(draftInlineReferences),
        )) {
      return null;
    }
    final token = ++_teardownDraftToken;
    _teardownDrafts[conversationId] = (
      token: token,
      text: draftText,
      attachments: draftAttachments,
      references: draftInlineReferences,
    );
    return token;
  }

  /// Whether a composer may replace the current provider value based on the
  /// last snapshot that composer itself saved.
  bool draftSnapshotMatches(
    String conversationId,
    String expectedDraftText, {
    String? attachmentSignature,
    String? inlineReferenceSignature,
  }) {
    for (final conversation in state) {
      if (conversation.id != conversationId ||
          conversation.draftText != expectedDraftText) {
        continue;
      }
      if (attachmentSignature != null &&
          _draftAttachmentSignature(conversation.draftAttachments) !=
              attachmentSignature) {
        return false;
      }
      if (inlineReferenceSignature != null &&
          _draftInlineReferenceSignature(
                conversation.draftInlineReferences,
              ) !=
              inlineReferenceSignature) {
        return false;
      }
      return true;
    }
    return false;
  }

  String _draftAttachmentSignature(List<Attachment> attachments) =>
      attachments
          .map((attachment) => jsonEncode([
            attachment.id,
            attachment.hash,
            attachment.fileType,
            attachment.base64Data?.length,
            attachment.fileName,
            attachment.mimeType,
            attachment.storagePath,
            attachment.fileSize,
            attachment.createdAt.toIso8601String(),
            attachment.thumbnailPath,
            attachment.missingOriginal,
            attachment.conversationId,
          ]))
          .toList()
          .toString();

  String _draftInlineReferenceSignature(
    List<InlineMessageReference> references,
  ) =>
      jsonEncode(references.map((reference) => reference.toMap()).toList());

  /// Applies a staged snapshot after widget teardown and starts the normal
  /// serialized persistence path. A newer draft mutation invalidates the token.
  Future<void> flushStagedDraft(String conversationId, int token) async {
    if (!mounted) return;
    final staged = _teardownDrafts[conversationId];
    if (staged == null || staged.token != token) return;
    _teardownDrafts.remove(conversationId);
    _updateDraft(
      conversationId,
      staged.text,
      staged.attachments,
      staged.references,
    );
    final saved = await _persistNowChecked();
    final currentMatchesStaged = draftSnapshotMatches(
      conversationId,
      staged.text,
      attachmentSignature: staged.attachments == null
          ? null
          : _draftAttachmentSignature(staged.attachments!),
      inlineReferenceSignature: staged.references != null
          ? _draftInlineReferenceSignature(staged.references!)
          : staged.text.isEmpty
          ? '[]'
          : null,
    );
    if (!saved && mounted && currentMatchesStaged) {
      _teardownDrafts.putIfAbsent(conversationId, () => staged);
      _persist();
    }
  }

  /// Whether the initial async _load has completed at least once.
  /// Used to skip a no-op persist triggered before any data has loaded.
  bool _loadHasRun = false;

  /// 临时对话的每秒 tick 计时器：存在任意临时对话时运行——刷新
  /// [temporaryCountdownTickProvider]（倒计时 UI）并检查到期自动删除。
  Timer? _temporaryTimer;

  @visibleForTesting
  bool get hasTemporaryTimerForTesting => _temporaryTimer != null;

  @override
  void dispose() {
    _temporaryTimer?.cancel();
    _temporaryTimer = null;
    // Merge only while the conversation still exists. This mutates the
    // notifier-owned model before its final snapshot, without notifying
    // Riverpod during provider teardown.
    for (final entry in _teardownDrafts.entries) {
      final index = state.indexWhere((c) => c.id == entry.key);
      if (index < 0) continue;
      final staged = entry.value;
      final conversation = state[index];
      conversation.draftText = staged.text;
      conversation.draftInlineReferences = staged.references ??
          (staged.text.isEmpty ? const [] : conversation.draftInlineReferences);
      if (staged.attachments != null) {
        conversation.draftAttachments = staged.attachments!;
      }
    }
    _teardownDrafts.clear();
    _persistNow();
    super.dispose();
  }

  /// 存在临时对话时启动每秒 tick，全部消失后停止。
  void _syncTemporaryTimer() {
    final hasTemporary = state.any(
      (c) =>
          c.isTemporary &&
          (c.temporaryExpiresAt != null ||
              c.temporaryPausedRemainingMilliseconds != null),
    );
    if (hasTemporary) {
      if (_temporaryTimer != null) return;
      _temporaryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        // 防止已入队的回调在 dispose 之后重挂计时器。
        if (!mounted) return;
        _ref.read(temporaryCountdownTickProvider.notifier).state++;
        unawaited(_checkTemporaryExpiry());
      });
    } else {
      _temporaryTimer?.cancel();
      _temporaryTimer = null;
    }
  }

  /// Deletes every temporary conversation whose retention countdown elapsed.
  /// Exposed for tests; the 1s timer calls it periodically at runtime.
  @visibleForTesting
  Future<void> checkTemporaryExpiryNow() => _checkTemporaryExpiry();

  Future<void> _checkTemporaryExpiry() async {
    final now = DateTime.now();
    final original = List<Conversation>.from(state);
    final streamingIds = _ref.read(streamingConversationsProvider);
    final expired = state
        .where(
          (c) =>
              c.isTemporary &&
              !streamingIds.contains(c.id) &&
              (_temporaryGenerationHoldsById[c.id] ?? 0) == 0 &&
              c.temporaryPausedRemainingMilliseconds == null &&
              c.temporaryExpiresAt != null &&
              !c.temporaryExpiresAt!.isAfter(now),
        )
        .toList();
    if (expired.isEmpty) {
      _syncTemporaryTimer();
      return;
    }
    final expiredIds = expired.map((c) => c.id).toSet();
    state = state.where((c) => !expiredIds.contains(c.id)).toList();
    try {
      await _appendJournalBarrier({
        'kind': 'conversationsDeleted',
        'conversationIds': expired
            .map((conversation) => conversation.id)
            .toList(),
        'deletedAt': DateTime.now().toIso8601String(),
      });
    } catch (error) {
      if (!mounted) return;
      state = _restoreDeletedConversationOrder(original, expired);
      _syncTemporaryTimer();
      debugPrint('Failed to record expired conversation deletion: $error');
      return;
    }
    if (!mounted) return;
    if (expiredIds.contains(_ref.read(activeConversationIdProvider))) {
      _ref.read(activeConversationIdProvider.notifier).state = null;
    }
    if (!await _persistNowChecked() || !mounted) {
      if (mounted) _syncTemporaryTimer();
      return;
    }
    for (final conv in expired) {
      await _cleanupConversationFiles(conv);
    }
    // 文件清理后有异步间隙：notifier 可能已被 dispose（应用退出），
    // 此时 _persistNow/_persistActiveId 会因 Ref 失效抛错。
    if (mounted) {
      unawaited(_persistActiveId());
    }
    if (mounted) _syncTemporaryTimer();
  }

  Future<void> recoverAttachments() async {
    final session = AttachmentRecovery();
    try {
      await ready;
      if (!mounted || !_loadHasRun || _unparsedConversationRecords.isNotEmpty) {
        return;
      }
      final entries = <RecoveryEntry>[];
      final originals =
          <
            AttachmentJson,
            ({Conversation chat, String? message, int index, Attachment file})
          >{};
      void capture(
        Conversation c,
        String? message,
        int index,
        Attachment file,
      ) {
        final json = file.toMap(includeBase64Data: true);
        entries.add((file: json, conversation: c.id));
        originals[json] = (chat: c, message: message, index: index, file: file);
      }

      for (final c in [...state]) {
        var count = 0;
        for (final m in c.messages) {
          for (final file in m.attachments) {
            capture(c, m.id, count, file);
          }
          if (++count % 256 == 0) await Future<void>.delayed(Duration.zero);
        }
        for (final file in c.draftAttachments) {
          capture(c, null, -1, file);
        }
      }
      if (entries.isEmpty || !mounted || !session.current) return;
      await AttachmentRecovery.run(
          session: session,
          live: entries,
          apply: (changes) {
            // Serialize only the selected fields into the latest on-disk
            // snapshot. Do not invoke the normal stripped-history fallback.
            final write = _persistQueue.then((_) async {
              final prefs = await SharedPreferences.getInstance();
              final source = prefs.getString('conversations');
              if (!mounted || !session.current || source == null) return;
              final generation = _persistRequestGeneration;
              final edits = <RecoveryKey, RecoveryEdit>{};
              var currentChats = state.toSet();
              bool stillCurrent(AttachmentJson before) {
                final original = originals[before]!;
                final c = original.chat;
                if (!mounted ||
                    !currentChats.contains(c) ||
                    original.file.base64Data != before['base64Data']) {
                  return false;
                }
                return original.message == null
                    ? c.draftAttachments.contains(original.file)
                    : original.index < c.messages.length &&
                        c.messages[original.index].id == original.message &&
                        c.messages[original.index].attachments.contains(
                          original.file,
                        );
              }

              changes.removeWhere((a, _) => !stillCurrent(a));
              for (final change in changes.entries) {
                final o = originals[change.key]!;
              edits[(o.chat.id, o.message, o.file.id)] = (
                before: change.key,
                after: change.value,
              );
              }
              if (edits.isEmpty || edits.length != changes.length) return;
            final (next, matched) = await session.patchSnapshot(source, edits);
              changes.removeWhere((a, _) {
                final o = originals[a]!;
                return !matched.contains((o.chat.id, o.message, o.file.id));
              });
              if (changes.isEmpty) return;
              await session.revalidate(changes.values);
              if (!mounted) return;
              currentChats = state.toSet();
              if (!mounted ||
                  !session.current ||
                  generation != _persistRequestGeneration ||
                  prefs.getString('conversations') != source ||
                !changes.keys.every(stillCurrent))
              return;
              try {
                if (!await prefs.setString('conversations', next)) {
                  throw StateError('Recovery save failed');
                }
              } catch (_) {
                // The legacy plugin updates its memory cache before writing.
                if (prefs.getString('conversations') == next) {
                  await prefs.reload();
                }
                rethrow;
              }
              if (!mounted || generation != _persistRequestGeneration) return;
              currentChats = state.toSet();
              final copied = <Conversation>{};
              final events = <AttachmentRelink>[];
              for (final change in changes.entries) {
                if (!stillCurrent(change.key)) continue;
                final o = originals[change.key]!;
                final c = o.chat;
                final i = o.index;
                final updated = [
                ...(i < 0 ? c.draftAttachments : c.messages[i].attachments),
                ];
                final after = change.value == null
                    ? null
                    : (Attachment.fromMap(change.value!)
                      ..compressedCachePersisted =
                          o.file.compressedCachePersisted);
                if (after == null) {
                  updated.remove(o.file);
                } else {
                  updated[updated.indexOf(o.file)] = after;
                }
                if (i < 0) {
                  c.draftAttachments = updated;
                } else {
                  if (copied.add(c)) c.messages = [...c.messages];
                c.messages[i] = c.messages[i].withRecoveredAttachments(updated);
                }
                events.add((
                  conversationId: c.id,
                  messageId: o.message,
                  before: o.file,
                after: after,
                ));
              }
              for (final event in events) {
                _ref.read(attachmentRelinkProvider.notifier).state = event;
              }
              if (mounted) state = [...state];
            });
            _persistQueue = write.catchError((Object _) {});
            return write;
        },
      );
    } catch (error) {
      debugPrint('Attachment recovery deferred: ${error.runtimeType}');
    }
  }

  /// Replace only the exact object inspected before the asynchronous picker.
  /// A concurrent edit or removal must not be resurrected.
  Future<bool> relinkAttachment(Attachment old, String verifiedPath) async {
    final replacement = old.copyWith(
      storagePath: verifiedPath,
      missingOriginal: false,
    );
    bool replace(Attachment from, Attachment to) {
      if (!mounted) return false;
      for (final c in state) {
        final draft = c.draftAttachments.indexOf(from);
        if (draft >= 0) {
          c.draftAttachments = [...c.draftAttachments]..[draft] = to;
          _ref.read(attachmentRelinkProvider.notifier).state = (
            conversationId: c.id,
            messageId: null,
            before: from,
            after: to,
          );
          state = [...state];
          return true;
        }
        for (var i = 0; i < c.messages.length; ++i) {
          final message = c.messages[i];
          final index = message.attachments.indexOf(from);
          if (index < 0) continue;
          final updated = [...message.attachments]..[index] = to;
          c.messages = [...c.messages]
            ..[i] = message.copyWith(attachments: updated);
          _ref.read(attachmentRelinkProvider.notifier).state = (
            conversationId: c.id,
            messageId: message.id,
            before: from,
            after: to,
          );
          state = [...state];
          return true;
        }
      }
      return false;
    }

    if (!replace(old, replacement)) return false;
    var committed = false;
    try {
      committed = await _persistNowChecked();
      return committed;
    } finally {
      if (!committed) replace(replacement, old);
    }
  }

  Iterable<Attachment> _filesOf(Conversation c) sync* {
    yield* c.draftAttachments;
    for (final message in c.messages) {
      yield* message.attachments;
    }
  }

  Future<void> _cleanupConversationFiles(Conversation conv) async {
    for (final att in _filesOf(conv)) {
      if (!mounted || _unparsedConversationRecords.isNotEmpty) return;
      final deleted = AttachmentStorage.deletionIdentities(att.storagePath);
      bool overlaps(String path) =>
          AttachmentStorage.deletionIdentities(path).any(deleted.contains);
      if (state
          .expand(_filesOf)
          .any(
            (live) =>
          overlaps(live.storagePath) ||
                (live.thumbnailPath != null && overlaps(live.thumbnailPath!)),
          )) {
        continue;
      }
      try {
        await AttachmentStorage.deleteFile(att.storagePath);
      } catch (_) {
        // Retain the orphan on storage errors.
      }
    }
    if (!mounted || state.any((c) => c.id == conv.id)) return;
    try {
      await AttachmentStorage.deleteConversationCompressedImages(conv.id);
    } catch (_) {
      // 非关键清理
    }
  }
}

// ============================================================================
// Legacy: one-time conversation migration (left for test compatibility)
// ============================================================================

/// One-time migration that assigns [assistantId] to all conversations
/// lacking one, guarded by a [migrated_old_conversations] flag.
///
/// Returns the migrated conversation list, or `null` if already done.
Future<List<Conversation>?> migrateConversationsFromPrefs(
  SharedPreferences prefs,
) async {
  try {
    if (prefs.getBool('migrated_old_conversations') == true) return null;

    final assistantsJson = prefs.getString('assistants');
    if (assistantsJson == null || assistantsJson.isEmpty) {
      final localizations = appLocalizationsForLocale(
        localeFromCode(prefs.getString(localePreferenceKey)),
      );
      final defaultAssistant = Assistant(
        name: localizations.builtInPromptGeneralName,
        prompt: localizations.assistantDefaultPrompt,
        emoji: '🤖',
      );
      await prefs.setString(
        'assistants',
        jsonEncode([defaultAssistant.toMap()]),
      );
    }

    final refreshedJson = prefs.getString('assistants');
    if (refreshedJson == null || refreshedJson.isEmpty) return null;
    final tempList = jsonDecode(refreshedJson);
    if (tempList is! List) return null;
    final assistants = tempList.cast<Map<String, dynamic>>();
    if (assistants.isEmpty) return null;
    final defaultId = assistants.first['id'];
    if (defaultId is! String) return null;

    final conversationsJson = prefs.getString('conversations');
    if (conversationsJson == null || conversationsJson.isEmpty) return null;

    final tempConv = jsonDecode(conversationsJson);
    if (tempConv is! List) return null;
    final conversations = tempConv.cast<Map<String, dynamic>>();

    bool changed = false;
    for (final conv in conversations) {
      if (conv['assistantId'] == null) {
        conv['assistantId'] = defaultId;
        changed = true;
      }
    }

    if (changed) {
      await prefs.setString('conversations', jsonEncode(conversations));
    }

    await prefs.setBool('migrated_old_conversations', true);

    return conversations.map((e) => Conversation.fromMap(e)).toList();
  } catch (e) {
    debugPrint('migrateConversationsFromPrefs failed: $e');
    return null;
  }
}
