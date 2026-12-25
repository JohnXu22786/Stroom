import 'dart:convert';

import '../models/chat_message.dart';
import '../models/tool_call.dart';
import 'attachment_storage.dart';
import 'chat_protocol.dart';
import 'chat_service_shared.dart' show audioFormatFromMimeType, imageExtension;

// ============================================================================
// OpenAI 协议（官方 Chat Completions 兼容格式）
// ============================================================================

bool _isSupportedOpenAiAudioMimeType(String mimeType) => const {
      'audio/mpeg',
      'audio/mp3',
      'audio/wav',
      'audio/x-wav',
      'audio/wave',
    }.contains(mimeType.split(';').first.trim().toLowerCase());

bool _isPdfAttachment(Attachment attachment) =>
    attachment.mimeType.split(';').first.trim().toLowerCase() ==
        'application/pdf' ||
    attachment.fileName.toLowerCase().endsWith('.pdf');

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
    int? maxFileInputBytes,
    int reservedAdditionalBodyBytes = 0,
    RequestContentCache? contentCache,
    Map<String, String> providerFileReferences = const {},
  }) async {
    final result = <Map<String, dynamic>>[];
    final fileInputLimit = (maxFileInputBytes ?? maxUnconfiguredFileInputBytes)
        .clamp(0, maxUnconfiguredFileInputBytes);
    final availableFileInputBytes = (fileInputLimit -
            providerFileReferenceBytes(history, providerFileReferences))
        .clamp(0, fileInputLimit);
    final inlineAttachmentBodyLimit =
        inlineAttachmentRequestBodyLimit(maxRequestBodyBytes);
    var remainingFileInputBytes = availableFileInputBytes;
    final currentUserMessageIndex = latestUserMessageIndex(history);
    final currentFileInputs = await preloadCurrentMessageFileInputs(
      history,
      currentUserMessageIndex,
      availableFileInputBytes,
      inlineAttachmentBodyLimit,
      currentMessageText: currentUserMessageIndex < 0
          ? null
          : contentCache?.contentFor(history[currentUserMessageIndex]) ??
              history[currentUserMessageIndex].content,
      reservedFixedBodyBytes: fixedRequestTextBodyReserve(
        history,
        currentUserMessageIndex: currentUserMessageIndex,
        assistantPrompt: assistantPrompt,
        contextSummary: contextSummary,
        toolOutputMaxChars: toolOutputMaxChars,
        additionalBodyBytes: reservedAdditionalBodyBytes,
        contentCache: contentCache,
      ),
      maxImageInputBytes: maxImageInputBytes,
      includeAttachment: (attachment) =>
          providerFileReference(attachment, providerFileReferences) == null &&
          (AttachmentStorage.directoryMode ||
              attachment.fileType != 'audio' ||
              _isSupportedOpenAiAudioMimeType(attachment.mimeType)) &&
          (attachment.fileType != 'image' ||
              canReadImageAttachment(attachment.mimeType)),
    );
    final currentFileInputReserve = currentFileInputs.reservedBytes;
    final attachmentBudget = RequestAttachmentBudget(inlineAttachmentBodyLimit)
      ..reserveCurrentBytes(
        currentFileInputs.reservedBodyBytes,
        currentPayloadBytes:
            currentFileInputs.reservedCurrentAttachmentBodyBytes,
      );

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

    for (var messageIndex = 0; messageIndex < history.length; messageIndex++) {
      final msg = history[messageIndex];
      final isCurrentUserMessage = messageIndex == currentUserMessageIndex;
      if (isCurrentUserMessage) attachmentBudget.allowCurrentBytes();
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
            final fileName = part.attachmentName ?? '';
            if (isCurrentUserMessage) {
              throw FormatException('附件 $fileName 不存在');
            }
            parts.add({
              'type': 'text',
              'text': unavailableAttachmentPlaceholder(fileName),
            });
            continue;
          }
          if (msg.role == 'assistant' && att.fileType == 'image') {
            parts.add({
              'type': 'text',
              'text': '[此前生成的图片已省略: ${att.fileName}]',
            });
            continue;
          }
          if (att.fileType == 'image') {
            if (!canReadImageAttachment(att.mimeType)) {
              if (isCurrentUserMessage) {
                throw FormatException(
                  'OpenAI 不支持图片附件 ${att.fileName} 的格式 ${att.mimeType}',
                );
              }
              parts.add({
                'type': 'text',
                'text': '[OpenAI 不支持图片格式: ${att.fileName}]',
              });
              continue;
            }
            final outcome = currentFileInputs.imageOutcomes[att] ??
                await readInlineImageAttachmentBase64(
                  att,
                  attachmentBudget,
                  maxImageInputBytes: maxImageInputBytes,
                );
            switch (outcome.status) {
              case AttachmentReadStatus.tooLarge:
                if (isCurrentUserMessage) {
                  throw FormatException('图片附件 ${att.fileName} 超过所选服务端限制');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              case AttachmentReadStatus.unreadable:
                if (isCurrentUserMessage) {
                  throw FormatException('图片附件 ${att.fileName} 无法读取');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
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
              if (isCurrentUserMessage) {
                throw FormatException(
                  'OpenAI 不支持图片附件 ${att.fileName} 的格式 $mimeType',
                );
              }
              parts.add({
                'type': 'text',
                'text': '[OpenAI 不支持图片格式: ${att.fileName}]',
              });
              continue;
            }
            final ext = imageExtension(mimeType);
            if (ext == null) {
              if (isCurrentUserMessage) {
                throw FormatException(
                  '图片附件 ${att.fileName} 的格式 $mimeType 不受支持',
                );
              }
              parts.add({
                'type': 'text',
                'text': '[OpenAI 不支持图片格式: ${att.fileName}]',
              });
              continue;
            }
            final imageUrl = 'data:image/$ext;base64,${outcome.base64}';
            if (!attachmentBudget.reserveJsonString(
              imageUrl,
              overheadBytes: 64,
            )) {
              if (isCurrentUserMessage) {
                throw FormatException(
                  '图片附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                );
              }
              parts.add({
                'type': 'text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            }
            parts.add({
              'type': 'image_url',
              'image_url': {'url': imageUrl},
            });
          } else if (att.fileType == 'audio') {
            // ── Audio files: use input_audio format ──
            final outcome = AttachmentStorage.directoryMode ||
                    _isSupportedOpenAiAudioMimeType(att.mimeType)
                ? await readPreloadedAttachmentBase64(
                    currentFileInputs,
                    att,
                    maxAllowedBytes: localAttachmentReadLimit(
                      attachmentBudget.maxRawBytes,
                    ),
                  )
                : null;
            final normalizedAudioMimeType = (outcome?.mimeType ?? att.mimeType)
                .split(';')
                .first
                .trim()
                .toLowerCase();
            if (outcome == null ||
                !_isSupportedOpenAiAudioMimeType(normalizedAudioMimeType)) {
              if (!isCurrentUserMessage) {
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              }
              throw FormatException(
                'OpenAI 格式不支持音频附件 ${att.fileName} ($normalizedAudioMimeType)',
              );
            }
            switch (outcome.status) {
              case AttachmentReadStatus.tooLarge:
                if (isCurrentUserMessage) {
                  throw FormatException('音频附件 ${att.fileName} 超过所选服务端限制');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              case AttachmentReadStatus.unreadable:
                if (isCurrentUserMessage) {
                  throw FormatException('音频附件 ${att.fileName} 无法读取');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              case AttachmentReadStatus.ok:
                break;
            }
            final audioFormat = audioFormatFromMimeType(
              normalizedAudioMimeType,
            );
            if (!attachmentBudget.reserveBase64(outcome.base64!)) {
              if (isCurrentUserMessage) {
                throw FormatException(
                  '音频附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                );
              }
              parts.add({
                'type': 'text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            }
            parts.add({
              'type': 'input_audio',
              'input_audio': {'data': outcome.base64, 'format': audioFormat},
            });
          } else if (att.fileType == 'video') {
            // ── Video files: send as video_url with base64 data URI ──
            // OpenRouter supports the `video_url` content type for video files.
            final outcome = await readPreloadedAttachmentBase64(
              currentFileInputs,
              att,
              maxAllowedBytes: localAttachmentReadLimit(
                attachmentBudget.maxRawBytes,
              ),
            );
            switch (outcome.status) {
              case AttachmentReadStatus.tooLarge:
                if (isCurrentUserMessage) {
                  throw FormatException('视频附件 ${att.fileName} 超过所选服务端限制');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              case AttachmentReadStatus.unreadable:
                if (isCurrentUserMessage) {
                  throw FormatException('视频附件 ${att.fileName} 无法读取');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              case AttachmentReadStatus.ok:
                break;
            }
            final videoData =
                'data:${outcome.mimeType ?? att.mimeType};base64,${outcome.base64}';
            if (!attachmentBudget.reserveJsonString(
              videoData,
              overheadBytes: 64,
            )) {
              if (isCurrentUserMessage) {
                throw FormatException(
                  '视频附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                );
              }
              parts.add({
                'type': 'text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            }
            parts.add({
              'type': 'video_url',
              'video_url': {'url': videoData},
            });
          } else {
            if (isTextAttachment(att)) {
              final textOutcome = await readPreloadedTextAttachmentContent(
                currentFileInputs,
                att,
                maxBytes: minNonNull(
                  attachmentBudget.maxTextBytes,
                  maxAttachmentSourceBytes,
                ),
              );
              if (textOutcome.status == AttachmentReadStatus.tooLarge) {
                if (isCurrentUserMessage) {
                  throw FormatException(
                    '文本附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                  );
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
                continue;
              }
              final textContent = textOutcome.content;
              if (textContent != null) {
                final fileText = '以下为文件 ${att.fileName} 的内容:\n$textContent';
                if (!attachmentBudget.reserveJsonString(fileText)) {
                  if (isCurrentUserMessage) {
                    throw FormatException(
                      '文本附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                    );
                  }
                  parts.add({
                    'type': 'text',
                    'text': unavailableAttachmentPlaceholder(att.fileName),
                  });
                  continue;
                }
                parts.add({'type': 'text', 'text': fileText});
              } else {
                if (isCurrentUserMessage) {
                  throw FormatException('文本附件 ${att.fileName} 无法读取或不是有效 UTF-8');
                }
                parts.add({
                  'type': 'text',
                  'text': unavailableAttachmentPlaceholder(att.fileName),
                });
              }
            } else {
              // ── Non-text document files: send as file content part ──
              final providerFileId =
                  providerFileReference(att, providerFileReferences)?.id;
              if (providerFileId != null && _isPdfAttachment(att)) {
                parts.add({
                  'type': 'file',
                  'file': {'file_id': providerFileId},
                });
                continue;
              }
              // OpenRouter supports the `file` content type for PDFs and other
              // documents. Format: { type: "file", file: { filename: "...",
              // file_data: "data:application/pdf;base64,..." } }
              final remaining = remainingFileInputBytes;
              final historyFileBudget = remaining > currentFileInputReserve
                  ? remaining - currentFileInputReserve
                  : 0;
              final outcome = currentFileInputs.takeRawAttachmentOutcome(att) ??
                  await readRawAttachmentBytesBounded(
                    att,
                    maxBytes: minNonNull(
                      attachmentBudget.maxRawBytes,
                      isCurrentUserMessage ? remaining : historyFileBudget,
                    ),
                  );
              final bytes = outcome.bytes;
              if (bytes != null && bytes.isNotEmpty) {
                final remaining = remainingFileInputBytes;
                if (bytes.length > remaining) {
                  throw FormatException(
                    '文件附件 ${att.fileName} 超过 OpenAI 文件输入总限制',
                  );
                }
                final b64 = base64Encode(bytes);
                final dataUri = 'data:${att.mimeType};base64,$b64';
                if (!attachmentBudget.reserveAttachmentString(
                  dataUri,
                  fileName: att.fileName,
                )) {
                  if (isCurrentUserMessage) {
                    throw FormatException(
                      '文件附件 ${att.fileName} 超过 OpenAI 服务端请求体限制',
                    );
                  }
                  parts.add({
                    'type': 'text',
                    'text': unavailableAttachmentPlaceholder(att.fileName),
                  });
                  continue;
                }
                remainingFileInputBytes = remaining - bytes.length;
                parts.add({
                  'type': 'file',
                  'file': {'filename': att.fileName, 'file_data': dataUri},
                });
              } else {
                if (!isCurrentUserMessage) {
                  parts.add({
                    'type': 'text',
                    'text': unavailableAttachmentPlaceholder(att.fileName),
                  });
                  continue;
                }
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
