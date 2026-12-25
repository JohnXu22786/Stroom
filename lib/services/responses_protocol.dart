import 'dart:convert';

import '../models/chat_message.dart';
import '../models/tool_call.dart';
import 'attachment_storage.dart';
import 'chat_protocol.dart';
import 'chat_service_shared.dart' show audioFormatFromMimeType;

bool _isPdfAttachment(Attachment attachment) =>
    attachment.mimeType.split(';').first.trim().toLowerCase() ==
        'application/pdf' ||
    attachment.fileName.toLowerCase().endsWith('.pdf');

/// Protocol-neutral conversation history encoded for OpenAI's Responses API.
///
/// Responses uses an `input` item stream rather than Chat Completions' role
/// messages. Function calls and their outputs are separate items and must stay
/// adjacent in history so Stroom can replay local tool loops without server
/// response state.
class ResponsesProtocol implements ChatProtocol {
  const ResponsesProtocol();

  @override
  String get name => 'responses';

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
    final instructions = <String>[];
    if (assistantPrompt != null && assistantPrompt.trim().isNotEmpty) {
      instructions.add(assistantPrompt.trim());
    }
    if (contextSummary != null && contextSummary.trim().isNotEmpty) {
      instructions.add('以下是此前对话的摘要（对话曾被压缩）:\n${contextSummary.trim()}');
    }

    final input = <Map<String, dynamic>>[];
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
          attachment.fileType != 'video' &&
          (attachment.fileType != 'image' ||
              canReadImageAttachment(attachment.mimeType)) &&
          (AttachmentStorage.directoryMode ||
              attachment.fileType != 'audio' ||
              _responsesAudioFormat(attachment.mimeType) != null),
    );
    final currentFileInputReserve = currentFileInputs.reservedBytes;
    final attachmentBudget = RequestAttachmentBudget(inlineAttachmentBodyLimit)
      ..reserveCurrentBytes(
        currentFileInputs.reservedBodyBytes,
        currentPayloadBytes:
            currentFileInputs.reservedCurrentAttachmentBodyBytes,
      );
    for (var messageIndex = 0; messageIndex < history.length; messageIndex++) {
      final msg = history[messageIndex];
      final isCurrentUserMessage = messageIndex == currentUserMessageIndex;
      if (isCurrentUserMessage) attachmentBudget.allowCurrentBytes();
      final messageContent = contentCache?.contentFor(msg) ?? msg.content;
      final calls = msg.toolCalls;
      final hasToolCalls = calls != null && calls.isNotEmpty;
      final parts = <Map<String, dynamic>>[];
      for (final part in orderedMessageParts(
        msg,
        messageContent: hasToolCalls ? '' : messageContent,
      )) {
        if (part.isText) {
          if (part.text!.isNotEmpty) {
            parts.add({'type': 'input_text', 'text': part.text});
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
            'type': 'input_text',
            'text': unavailableAttachmentPlaceholder(fileName),
          });
          continue;
        }
        if (att.fileType == 'image') {
          if (msg.role == 'assistant') {
            parts.add({
              'type': 'input_text',
              'text': '[此前回复包含图片: ${att.fileName}]',
            });
            continue;
          }
          if (!canReadImageAttachment(att.mimeType)) {
            if (isCurrentUserMessage) {
              throw FormatException(
                'Responses 不支持图片附件 ${att.fileName} 的格式 ${att.mimeType}',
              );
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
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
                throw FormatException(
                  '图片附件 ${att.fileName} 超过 Responses 服务端限制',
                );
              }
              parts.add({
                'type': 'input_text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            case AttachmentReadStatus.unreadable:
              if (isCurrentUserMessage) {
                throw FormatException('图片附件 ${att.fileName} 无法读取');
              }
              parts.add({
                'type': 'input_text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            case AttachmentReadStatus.ok:
              break;
          }
          final mime = outcome.mimeType ?? att.mimeType;
          final normalizedMime = mime.split(';').first.trim().toLowerCase();
          if (!const {
            'image/png',
            'image/jpeg',
            'image/gif',
            'image/webp',
          }.contains(normalizedMime)) {
            if (isCurrentUserMessage) {
              throw FormatException(
                'Responses 不支持图片附件 ${att.fileName} 的格式 $mime',
              );
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          final imageUrl = 'data:$mime;base64,${outcome.base64}';
          if (maxImageUrlLength != null &&
              imageUrl.length > maxImageUrlLength) {
            if (isCurrentUserMessage) {
              throw FormatException(
                '图片附件 ${att.fileName} 超过 Responses image_url 字段长度限制',
              );
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          if (!attachmentBudget.reserveJsonString(
            imageUrl,
            overheadBytes: 64,
          )) {
            if (isCurrentUserMessage) {
              throw FormatException('图片附件 ${att.fileName} 超过 OpenAI 服务端请求体限制');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          parts.add({'type': 'input_image', 'image_url': imageUrl});
        } else if (att.fileType == 'audio') {
          final outcome = AttachmentStorage.directoryMode ||
                  _responsesAudioFormat(att.mimeType) != null
              ? await readPreloadedAttachmentBase64(
                  currentFileInputs,
                  att,
                  maxAllowedBytes: localAttachmentReadLimit(
                    attachmentBudget.maxRawBytes,
                  ),
                )
              : null;
          final format =
              _responsesAudioFormat(outcome?.mimeType ?? att.mimeType);
          if (outcome == null || format == null) {
            if (!isCurrentUserMessage) {
              parts.add({
                'type': 'input_text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            }
            throw FormatException(
              'Responses 格式不支持音频附件 ${att.fileName} (${outcome?.mimeType ?? att.mimeType})',
            );
          }
          switch (outcome.status) {
            case AttachmentReadStatus.tooLarge:
              if (isCurrentUserMessage) {
                throw FormatException(
                  '音频附件 ${att.fileName} 超过 Responses 服务端限制',
                );
              }
              parts.add({
                'type': 'input_text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            case AttachmentReadStatus.unreadable:
              if (isCurrentUserMessage) {
                throw FormatException('音频附件 ${att.fileName} 无法读取');
              }
              parts.add({
                'type': 'input_text',
                'text': unavailableAttachmentPlaceholder(att.fileName),
              });
              continue;
            case AttachmentReadStatus.ok:
              break;
          }
          if (!attachmentBudget.reserveBase64(outcome.base64!)) {
            if (isCurrentUserMessage) {
              throw FormatException('音频附件 ${att.fileName} 超过 OpenAI 服务端请求体限制');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          parts.add({
            'type': 'input_audio',
            'input_audio': {'data': outcome.base64, 'format': format},
          });
        } else if (att.fileType == 'video') {
          if (isCurrentUserMessage) {
            throw FormatException('Responses 格式不支持视频附件 ${att.fileName}');
          }
          parts.add({
            'type': 'input_text',
            'text': unavailableAttachmentPlaceholder(att.fileName),
          });
        } else if (isTextAttachment(att)) {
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
              throw FormatException('文本附件 ${att.fileName} 超过 OpenAI 服务端请求体限制');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          final text = textOutcome.content;
          if (text == null) {
            if (isCurrentUserMessage) {
              throw FormatException('文本附件 ${att.fileName} 无法读取或不是有效 UTF-8');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          final fileText = '以下为文件 ${att.fileName} 的内容:\n$text';
          if (!attachmentBudget.reserveJsonString(fileText)) {
            if (isCurrentUserMessage) {
              throw FormatException('文本附件 ${att.fileName} 超过 OpenAI 服务端请求体限制');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          parts.add({'type': 'input_text', 'text': fileText});
        } else {
          final providerFileId =
              providerFileReference(att, providerFileReferences)?.id;
          if (providerFileId != null && _isPdfAttachment(att)) {
            parts.add({'type': 'input_file', 'file_id': providerFileId});
            continue;
          }
          final availableFileBytes = remainingFileInputBytes;
          final historyFileBudget = availableFileBytes > currentFileInputReserve
              ? availableFileBytes - currentFileInputReserve
              : 0;
          final outcome = currentFileInputs.takeRawAttachmentOutcome(att) ??
              await readRawAttachmentBytesBounded(
                att,
                maxBytes: minNonNull(
                  attachmentBudget.maxRawBytes,
                  isCurrentUserMessage ? availableFileBytes : historyFileBudget,
                ),
              );
          if (outcome.status == AttachmentReadStatus.tooLarge) {
            if (isCurrentUserMessage) {
              throw FormatException('文件附件 ${att.fileName} 超过 Responses 服务端限制');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          final bytes = outcome.bytes;
          if (bytes == null || bytes.isEmpty) {
            if (isCurrentUserMessage) {
              throw FormatException('文件附件 ${att.fileName} 无法读取');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          final remaining = remainingFileInputBytes;
          if (bytes.length > remaining) {
            throw FormatException('文件附件 ${att.fileName} 超过 OpenAI 文件输入总限制');
          }
          final fileData = 'data:${att.mimeType};base64,${base64Encode(bytes)}';
          if (!attachmentBudget.reserveAttachmentString(
            fileData,
            fileName: att.fileName,
          )) {
            if (isCurrentUserMessage) {
              throw FormatException('文件附件 ${att.fileName} 超过 OpenAI 服务端请求体限制');
            }
            parts.add({
              'type': 'input_text',
              'text': unavailableAttachmentPlaceholder(att.fileName),
            });
            continue;
          }
          remainingFileInputBytes = remaining - bytes.length;
          parts.add({
            'type': 'input_file',
            'filename': att.fileName,
            'file_data': fileData,
          });
        }
      }

      if (hasToolCalls) {
        final toolCalls = calls;
        final textSections = msg.textSections;
        final reasoningSections = msg.reasoningSections;
        final starts = _roundStarts(toolCalls.length, msg.toolCallRoundStarts);

        for (var round = 0; round < starts.length; round++) {
          final start = starts[round];
          final end =
              round + 1 < starts.length ? starts[round + 1] : toolCalls.length;
          final reasoning = round < (reasoningSections?.length ?? 0)
              ? reasoningSections![round]
              : round == 0
                  ? msg.reasoningContent
                  : null;
          if (reasoning != null && reasoning.isNotEmpty) {
            input.add({
              'type': 'reasoning',
              'summary': [
                {'type': 'summary_text', 'text': reasoning},
              ],
            });
          }

          final text = textSections == null || textSections.isEmpty
              ? (round == 0 ? messageContent : null)
              : round < textSections.length
                  ? textSections[round]
                  : null;
          final messageParts = <Map<String, dynamic>>[
            if (text != null && text.isNotEmpty)
              {'type': 'input_text', 'text': text},
            if (round == 0) ...parts,
          ];
          if (messageParts.isNotEmpty) {
            input.add({
              'type': 'message',
              'role': 'assistant',
              'content': messageParts,
            });
          }

          for (final call in toolCalls.sublist(start, end)) {
            input.add({
              'type': 'function_call',
              'call_id': call.id,
              'name': call.name,
              'arguments': jsonEncode(call.arguments),
            });
          }
          for (final call in toolCalls.sublist(start, end)) {
            input.add({
              'type': 'function_call_output',
              'call_id': call.id,
              'output': rebuildToolResultText(
                call,
                maxChars: toolOutputMaxChars,
              ),
            });
          }
        }

        final trailingSectionCount = [
          textSections?.length ?? 0,
          reasoningSections?.length ?? 0,
        ].reduce((a, b) => a > b ? a : b);
        for (var section = starts.length;
            section < trailingSectionCount;
            section++) {
          final reasoning = section < (reasoningSections?.length ?? 0)
              ? reasoningSections![section]
              : null;
          if (reasoning != null && reasoning.isNotEmpty) {
            input.add({
              'type': 'reasoning',
              'summary': [
                {'type': 'summary_text', 'text': reasoning},
              ],
            });
          }
          final text = section < (textSections?.length ?? 0)
              ? textSections![section]
              : null;
          if (text != null && text.isNotEmpty) {
            input.add({
              'type': 'message',
              'role': 'assistant',
              'content': [
                {'type': 'input_text', 'text': text},
              ],
            });
          }
        }
      } else if (parts.isNotEmpty) {
        input.add({'type': 'message', 'role': msg.role, 'content': parts});
      }
    }
    return ProtocolRequest(
      messages: input,
      system: instructions.isEmpty ? null : instructions.join('\n\n'),
    );
  }

  @override
  List<Map<String, dynamic>> toolDefsToJson(List<ToolDefinition> tools) => [
        for (final tool in tools)
          {
            'type': 'function',
            'name': tool.name,
            'description': tool.description.isEmpty ? 'Tool' : tool.description,
            'parameters': tool.parameters,
          },
      ];

  @override
  List<Map<String, dynamic>> buildAssistantChainMessage({
    required String content,
    required List<NeutralToolCall> toolCalls,
    String? roundReasoning,
    String? thinkingSignature,
  }) =>
      [
        if (roundReasoning != null && roundReasoning.isNotEmpty)
          {
            'type': 'reasoning',
            'summary': [
              {'type': 'summary_text', 'text': roundReasoning},
            ],
          },
        if (content.isNotEmpty)
          {
            'type': 'message',
            'role': 'assistant',
            'content': [
              {'type': 'input_text', 'text': content},
            ],
          },
        for (final call in toolCalls)
          {
            'type': 'function_call',
            'call_id': call.id,
            'name': call.name,
            'arguments': call.argumentsJson,
          },
      ];

  @override
  List<Map<String, dynamic>> buildToolResultMessages(
    List<ToolCallResult> results, {
    int? toolOutputMaxChars,
  }) =>
      [
        for (final result in results)
          {
            'type': 'function_call_output',
            'call_id': result.toolCallId,
            'output': truncateToolOutput(
              result.result,
              maxChars: toolOutputMaxChars,
            ),
          },
      ];

  List<int> _roundStarts(int callCount, List<int>? storedStarts) {
    final starts = storedStarts
        ?.where((start) => start >= 0 && start < callCount)
        .toSet()
        .toList()
      ?..sort();
    if (starts == null || starts.isEmpty || starts.first != 0) {
      starts?.insert(0, 0);
    }
    return starts ?? [0];
  }

  String? _responsesAudioFormat(String mimeType) {
    final normalizedMimeType = mimeType.split(';').first.trim().toLowerCase();
    return switch (normalizedMimeType) {
      'audio/mpeg' ||
      'audio/mp3' =>
        audioFormatFromMimeType(normalizedMimeType),
      'audio/wav' ||
      'audio/x-wav' ||
      'audio/wave' =>
        audioFormatFromMimeType(normalizedMimeType),
      _ => null,
    };
  }
}
