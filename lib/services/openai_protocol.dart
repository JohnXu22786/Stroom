import 'dart:convert';

import '../models/chat_message.dart';
import '../models/tool_call.dart';
import 'attachment_storage.dart';
import 'chat_protocol.dart';
import 'chat_service_shared.dart' show audioFormatFromMimeType, imageExtension;

// ============================================================================
// OpenAI 协议（官方 Chat Completions 兼容格式）
// ============================================================================

class OpenAIProtocol implements ChatProtocol {
  const OpenAIProtocol();

  @override
  String get name => 'openai';

  @override
  Future<ProtocolRequest> buildRequest({
    required List<ChatMessage> history,
    String? assistantPrompt,
    String? contextSummary,
    int? toolOutputMaxChars,
    int? maxImageInputBytes,
    int? maxImageUrlLength,
    int? maxRequestBodyBytes,
    RequestContentCache? contentCache,
  }) async {
    final result = <Map<String, dynamic>>[];
    final attachmentBudget = RequestAttachmentBudget(maxRequestBodyBytes);

    // 合并 system 内容为单条消息：assistantPrompt + 压缩摘要。
    // 部分严格 OpenAI 兼容端点拒绝多条 system 消息。
    final systemParts = <String>[];
    if (assistantPrompt != null && assistantPrompt.trim().isNotEmpty) {
      systemParts.add(assistantPrompt);
    }
    if (contextSummary != null && contextSummary.trim().isNotEmpty) {
      systemParts.add('以下是此前对话的摘要（对话曾被压缩）:\n${contextSummary.trim()}');
    }
    if (systemParts.isNotEmpty) {
      result.add({'role': 'system', 'content': systemParts.join('\n\n')});
    }

    for (final msg in history) {
      final messageContent = contentCache?.contentFor(msg) ?? msg.content;
      final toolCalls = msg.toolCalls;
      final hasToolCalls = toolCalls != null && toolCalls.isNotEmpty;

      if (msg.attachments.isEmpty && !hasToolCalls) {
        result.add({'role': msg.role, 'content': messageContent});
        continue;
      }

      // 组装内容（文本 + 附件 parts；无附件时保持字符串形式）
      Object content;
      if (msg.attachments.isEmpty) {
        content = messageContent;
      } else {
        final parts = <Map<String, dynamic>>[];
        for (final part in orderedMessageParts(
          msg,
          messageContent: messageContent,
        )) {
          if (part.isText) {
            if (part.text!.isNotEmpty) {
              parts.add({'type': 'text', 'text': part.text});
            }
            continue;
          }
          final att = attachmentForMessagePart(msg, part);
          if (att == null) {
            throw FormatException('附件 ${part.attachmentName ?? ''} 不存在');
          }
          if (msg.role == 'assistant' && att.fileType == 'image') {
            parts.add({
              'type': 'text',
              'text': '[此前生成的图片已省略: ${att.fileName}]',
            });
            continue;
          }
          if (att.fileType == 'image') {
            final outcome = await readAttachmentBase64(
              att,
              maxAllowedBytes: maxImageInputBytes,
            );
            switch (outcome.status) {
              case AttachmentReadStatus.tooLarge:
                throw FormatException('图片附件 ${att.fileName} 超过所选服务端限制');
              case AttachmentReadStatus.unreadable:
                throw FormatException('图片附件 ${att.fileName} 无法读取');
              case AttachmentReadStatus.ok:
                break;
            }
            final mimeType = outcome.mimeType ?? att.mimeType;
            final normalizedMimeType =
                mimeType.split(';').first.trim().toLowerCase();
            if (!const {
              'image/png',
              'image/jpeg',
              'image/gif',
              'image/webp',
            }.contains(normalizedMimeType)) {
              throw FormatException(
                'OpenAI 不支持图片附件 ${att.fileName} 的格式 $mimeType',
              );
            }
            final ext = imageExtension(mimeType);
            if (ext == null) {
              throw FormatException('图片附件 ${att.fileName} 的格式 $mimeType 不受支持');
            }
            final imageUrl = 'data:image/$ext;base64,${outcome.base64}';
            if (!attachmentBudget.reserveJsonString(imageUrl)) {
              throw FormatException(
                '图片附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
              );
            }
            parts.add({
              'type': 'image_url',
              'image_url': {'url': imageUrl},
            });
          } else if (att.fileType == 'audio') {
            // ── Audio files: use input_audio format ──
            final normalizedAudioMimeType =
                att.mimeType.split(';').first.trim().toLowerCase();
            if (!const {
              'audio/mpeg',
              'audio/mp3',
              'audio/wav',
              'audio/x-wav',
              'audio/wave',
            }.contains(normalizedAudioMimeType)) {
              throw FormatException(
                  'OpenAI 格式不支持音频附件 ${att.fileName} (${att.mimeType})');
            }
            final outcome = await readAttachmentBase64(
              att,
              maxAllowedBytes: attachmentBudget.maxRawBytes,
            );
            switch (outcome.status) {
              case AttachmentReadStatus.tooLarge:
                throw FormatException('音频附件 ${att.fileName} 超过所选服务端限制');
              case AttachmentReadStatus.unreadable:
                throw FormatException('音频附件 ${att.fileName} 无法读取');
              case AttachmentReadStatus.ok:
                break;
            }
            final audioFormat =
                audioFormatFromMimeType(normalizedAudioMimeType);
            if (!attachmentBudget.reserveBase64(outcome.base64!)) {
              throw FormatException(
                '音频附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
              );
            }
            parts.add({
              'type': 'input_audio',
              'input_audio': {
                'data': outcome.base64,
                'format': audioFormat,
              },
            });
          } else if (att.fileType == 'video') {
            // ── Video files: send as video_url with base64 data URI ──
            // OpenRouter supports the `video_url` content type for video files.
            final outcome = await readAttachmentBase64(
              att,
              maxAllowedBytes: attachmentBudget.maxRawBytes,
            );
            switch (outcome.status) {
              case AttachmentReadStatus.tooLarge:
                throw FormatException('视频附件 ${att.fileName} 超过所选服务端限制');
              case AttachmentReadStatus.unreadable:
                throw FormatException('视频附件 ${att.fileName} 无法读取');
              case AttachmentReadStatus.ok:
                break;
            }
            final videoData = 'data:${att.mimeType};base64,${outcome.base64}';
            if (!attachmentBudget.reserveJsonString(videoData)) {
              throw FormatException(
                '视频附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
              );
            }
            parts.add({
              'type': 'video_url',
              'video_url': {'url': videoData},
            });
          } else {
            if (isTextAttachment(att)) {
              final String? textContent;
              try {
                textContent = await readTextAttachmentContent(
                  att.fileName,
                  att.storagePath,
                  att.fileSize,
                  maxBytes: attachmentBudget.maxTextBytes,
                );
              } on AttachmentTooLargeException {
                throw FormatException(
                  '文本附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                );
              }
              if (textContent != null) {
                final fileText = '以下为文件 ${att.fileName} 的内容:\n$textContent';
                if (!attachmentBudget.reserveJsonString(fileText)) {
                  throw FormatException(
                    '文本附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                  );
                }
                parts.add({
                  'type': 'text',
                  'text': fileText,
                });
              } else {
                throw FormatException('文本附件 ${att.fileName} 无法读取或不是有效 UTF-8');
              }
            } else {
              // ── Non-text document files: send as file content part ──
              // OpenRouter supports the `file` content type for PDFs and other
              // documents. Format: { type: "file", file: { filename: "...",
              // file_data: "data:application/pdf;base64,..." } }
              final outcome = await readRawAttachmentBytesBounded(
                att,
                maxBytes: attachmentBudget.maxRawBytes,
              );
              final bytes = outcome.bytes;
              if (bytes != null && bytes.isNotEmpty) {
                final b64 = base64Encode(bytes);
                final dataUri = 'data:${att.mimeType};base64,$b64';
                if (!attachmentBudget.reserveJsonString(dataUri)) {
                  throw FormatException(
                    '文件附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                  );
                }
                parts.add({
                  'type': 'file',
                  'file': {
                    'filename': att.fileName,
                    'file_data': dataUri,
                  },
                });
              } else {
                final status = outcome.status == AttachmentReadStatus.tooLarge
                    ? '超过所选服务端限制'
                    : '无法读取';
                throw FormatException('文件附件 ${att.fileName} $status');
              }
            }
          }
        }
        content = parts;
      }

      if (!hasToolCalls) {
        result.add({'role': msg.role, 'content': content});
        continue;
      }

      // ── 工具链重建（历史跨轮次保留工具调用与结果）──
      // assistant 消息携带 tool_calls，紧跟 N 条 tool 结果消息
      // （OpenAI 规格：tool 消息必须紧跟在对应 assistant 之后）。
      // 结果缺失/未完成/已压缩时用占位文本保证配对完整性。
      final assistantMsg = <String, dynamic>{
        'role': 'assistant',
        'content': content,
        'tool_calls': [
          for (final tc in toolCalls)
            {
              'id': tc.id,
              'type': 'function',
              'function': {
                'name': tc.name,
                'arguments': jsonEncode(tc.arguments),
              },
            },
        ],
      };
      // DeepSeek 兼容：重建时保留推理内容
      final reasoningContent =
          msg.reasoningContent ?? msg.reasoningSections?.join('\n');
      if (reasoningContent != null && reasoningContent.isNotEmpty) {
        assistantMsg['reasoning_content'] = reasoningContent;
      }
      result.add(assistantMsg);
      for (final tc in toolCalls) {
        result.add({
          'role': 'tool',
          'tool_call_id': tc.id,
          'content': rebuildToolResultText(tc, maxChars: toolOutputMaxChars),
        });
      }
    }
    return ProtocolRequest(messages: result);
  }

  @override
  List<Map<String, dynamic>> toolDefsToJson(List<ToolDefinition> tools) {
    return tools.map((t) => t.toJson()).toList(growable: false);
  }

  @override
  List<Map<String, dynamic>> buildAssistantChainMessage({
    required String content,
    required List<NeutralToolCall> toolCalls,
    String? roundReasoning,
    String? thinkingSignature,
  }) {
    // Per DeepSeek Tool Calls guide: messages.append(message)
    // preserves the COMPLETE assistant message (including
    // reasoning_content) when sending subsequent requests
    // in the same tool call chain.
    final assistantMsg = <String, dynamic>{
      'role': 'assistant',
      'tool_calls': [
        for (final tc in toolCalls)
          {
            'id': tc.id,
            'type': 'function',
            'function': {'name': tc.name, 'arguments': tc.argumentsJson},
          },
      ],
      'content': content.isNotEmpty ? content : null,
    };
    // Preserve reasoning content so the model retains full context
    // across tool call chain rounds.
    if (roundReasoning != null && roundReasoning.isNotEmpty) {
      assistantMsg['reasoning_content'] = roundReasoning;
    }
    return [assistantMsg];
  }

  @override
  List<Map<String, dynamic>> buildToolResultMessages(
    List<ToolCallResult> results, {
    int? toolOutputMaxChars,
  }) {
    return [
      for (final r in results)
        {
          'role': 'tool',
          'tool_call_id': r.toolCallId,
          // 发送给模型时渲染截断（存储完整；上限由助手设置决定）
          'content': truncateToolOutput(r.result, maxChars: toolOutputMaxChars),
        },
    ];
  }
}
