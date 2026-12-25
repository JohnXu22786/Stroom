import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;

import '../../services/directory_mode.dart';
import '../../models/assistant.dart';
import '../../providers/provider_config.dart';
import '../../services/attachment_storage.dart';
import '../../utils/file_manifest.dart';
import '../../utils/image_manifest.dart';
import '../../utils/provider_models.dart';
import '../../utils/video_manifest.dart';
import '../../utils/web_file_store.dart';
import '../models/block_type_definition.dart';
import '../models/flow_payload.dart';
import '../models/io_type.dart';
import '../models/task_flow_definition.dart';
import '../models/task_flow_execution.dart';
import 'block_executors/chat_executor.dart'
    show
        flowChatEndpointType,
        flowChatInputError,
        flowChatIsTextFileName,
        flowChatTextFileError;

/// User-actionable failure, shared by launch, batch launch and history retry.
class TaskFlowValidationException implements Exception {
  final String message;
  final String flowId;
  final String? blockId;
  final int? blockIndex;
  final int? inputIndex;
  final bool isInputError;
  final bool isStorageError;

  const TaskFlowValidationException(
    this.message, {
    required this.flowId,
    this.blockId,
    this.blockIndex,
    this.inputIndex,
    this.isInputError = false,
    this.isStorageError = false,
  });

  @override
  String toString() =>
      blockIndex == null ? message : '步骤 ${blockIndex! + 1}：$message';
}

Future<String?> taskFlowInputVersion(FlowRunInput input) async {
  final path = input.manifestStoragePath;
  if (path != null && path.isEmpty) throw const FileSystemException();
  if (path != null && input.manifestType != null && DirectoryMode.enabled) {
    final root = switch (input.manifestType!) {
      FlowInputManifestType.audio => 'tts_audio',
      FlowInputManifestType.image => 'pictures',
      FlowInputManifestType.video => 'videos',
    };
    return (await DirectoryMode.store(root)).version(path);
  }
  if (input.ownedStoragePath != null && AttachmentStorage.directoryMode) {
    final relative = AttachmentStorage.relativePath(input.ownedStoragePath!);
    if (relative != null)
      return (await AttachmentStorage.directory).version(relative);
  }
  return null;
}

/// Resolve a picked file's durable storage reference for this runtime.
/// Native execution records may outlive the app-container path that was
/// current when the picker first selected the file.
Future<String> resolveTaskFlowInputReference(FlowRunInput input) async {
  if (input.fileVersion != null &&
      await taskFlowInputVersion(input) != input.fileVersion) {
    throw const FileSystemException();
  }
  final manifestPath = input.manifestStoragePath;
  final manifestType = input.manifestType;
  if (manifestPath != null && (manifestPath.isEmpty || manifestType == null)) {
    throw FileSystemException('Manifest input is missing', manifestPath);
  }
  if (manifestPath != null && manifestType != null) {
    final path = switch (manifestType) {
      FlowInputManifestType.image => await ImageManifest.readFilePath(
          manifestPath,
        ),
      FlowInputManifestType.audio => await FileManifest.readFilePath(
          manifestPath,
        ),
      FlowInputManifestType.video => await VideoManifest.readFilePath(
          manifestPath,
        ),
    };
    if (path == null || path.isEmpty) {
      throw FileSystemException('Manifest input is missing', manifestPath);
    }
    return path;
  }
  final storagePath = input.ownedStoragePath;
  if (storagePath == null) return input.text;
  if (AttachmentStorage.directoryMode) {
    if (kIsWeb) {
      if (await AttachmentStorage.directoryFileSize(storagePath) != null)
        return storagePath;
    } else {
      final path = await AttachmentStorage.nativeFilePath(storagePath);
      if (path != null) return path;
    }
    throw FileSystemException('Picked input is missing', storagePath);
  }
  if (kIsWeb) return storagePath;
  return p.join(
    await AttachmentStorage.getStorageDirPath(),
    p.basename(storagePath),
  );
}

/// Validate the entire chain and every input before creating execution records.
Future<void> validateTaskFlow(
  TaskFlowDefinition flow,
  List<FlowRunInput> inputs, {
  required ProviderEntriesState providers,
  required List<Assistant> assistants,
  String fallbackChatEndpointType = 'openai',
}) async {
  if (flow.blocks.isEmpty) {
    throw TaskFlowValidationException('任务流没有步骤，请先添加功能块', flowId: flow.id);
  }
  var previousOutputs = <IOType>[flow.inputType];
  String? initialChatEndpointType;
  for (var i = 0; i < flow.blocks.length; i++) {
    final block = flow.blocks[i];
    final def = block.getDefinition();
    Never fail(String message) => throw TaskFlowValidationException(
          message,
          flowId: flow.id,
          blockId: block.id,
          blockIndex: i,
        );
    if (def == null) fail('功能块已不受支持，请替换此步骤');
    final previousBlock = i == 0 ? null : flow.blocks[i - 1];
    final constrainedOutputs = previousBlock == null
        ? previousOutputs
        : previousBlock.outputTypesForNext(def.inputType);
    final canUseOutput = def.acceptsAnyOutput(constrainedOutputs);
    if (!canUseOutput) {
      if (previousBlock?.followsDownstreamOutput == true) {
        fail('下游需要${def.inputType.label}，下载资源可输出音频或视频；请修改下游步骤或输出策略');
      }
      fail(
        '${i == 0 ? '初始输入' : '上一步输出'}为${previousOutputs.map((type) => type.label).join('或')}，'
        '「${def.label}」需要${def.inputType.label}，请修改输入类型或替换此步骤',
      );
    }
    for (final param in def.params) {
      if (param.type == BlockParamType.modelSelector) {
        final selected = resolveProviderModel(
          providers,
          param.configType,
          block.params['modelRef'],
        );
        if (selected == null || selected.model.modelId.trim().isEmpty) {
          fail(
            block.params['modelSelectionRequired'] == true ||
                    block.params.containsKey('modelIndex')
                ? '旧版模型选择需要确认，请在「${def.label}」设置中重新选择模型'
                : '模型未选择、已删除或供应商配置不可用，请在「${def.label}」设置中重新选择模型并检查供应商地址和密钥',
          );
        }
      } else if (param.type == BlockParamType.assistantSelector) {
        final id = block.params[param.key];
        if (id is! String ||
            id.isEmpty ||
            !assistants.any((a) => a.id == id) ||
            id.startsWith('builtin:')) {
          fail('助手未选择或已删除，请在「${def.label}」设置中重新选择助手');
        }
        final assistant = assistants.firstWhere(
          (assistant) => assistant.id == id,
        );
        final available = flattenProviderModels(providers, 'llm');
        final modelId = assistant.modelId?.trim();
        final defaultId = assistant.defaultModelId?.trim();
        final providerName = assistant.defaultProviderName?.trim();
        final displayName = assistant.defaultModelName?.trim();
        final modelAvailable = modelId != null && modelId.isNotEmpty
            ? available.any((item) => item.model.modelId == modelId)
            : defaultId != null && defaultId.isNotEmpty
                ? available.any(
                    (item) =>
                        item.model.modelId == defaultId &&
                        (providerName == null ||
                            providerName.isEmpty ||
                            item.config.providerName == providerName),
                  )
                : displayName != null && displayName.isNotEmpty
                    ? available.any(
                        (item) =>
                            '${item.model.name.isEmpty ? item.model.modelId : item.model.name} | ${item.config.providerName}' ==
                            displayName,
                      )
                    : true; // An unbound assistant uses the current chat model.
        if (!modelAvailable) {
          fail('助手绑定的模型已删除或供应商配置不可用，请在助手设置中重新选择模型');
        }
        final endpointType = flowChatEndpointType(
          assistant,
          providers,
          fallback: fallbackChatEndpointType,
        );
        final chatInputTypes = previousBlock == null
            ? previousOutputs
            : previousBlock.outputTypesForNext(def.inputType);
        final unsupported = chatInputTypes
            .map((type) => flowChatInputError(type, endpointType))
            .whereType<String>()
            .firstOrNull;
        // For initial media, defer protocol checks until each input's MIME
        // and path are known so the error points to the exact batch item.
        if (unsupported != null &&
            (i != 0 || !FlowPayload.isFileType(flow.inputType))) {
          fail(unsupported);
        }
        if (i == 0) initialChatEndpointType = endpointType;
      } else if (param.required &&
          (block.params[param.key]?.toString().trim().isEmpty ?? true)) {
        fail('「${param.label}」为必填项，请在「${def.label}」设置中配置');
      }
    }
    if (block.typeKey == BlockType.catcatch) {
      for (final key in ['automaticResourceSelection', 'audioOutput']) {
        if (block.params.containsKey(key) && block.params[key] is! bool) {
          fail('资源选择策略或输出类型无效，请在「${def.label}」设置中重新选择');
        }
      }
      if (block.params.containsKey('outputPolicy') &&
          !const [
            'video',
            'audio',
            'followDownstream',
          ].contains(block.params['outputPolicy'])) {
        fail('输出类型无效，请在「${def.label}」设置中重新选择');
      }
      if (block.params.containsKey('resourceSelectionPolicy') &&
          !const [
            'manual',
            'automatic',
            'automaticWithPrompt',
          ].contains(block.params['resourceSelectionPolicy'])) {
        fail('资源选择策略无效，请在「${def.label}」设置中重新选择');
      }
    }
    previousOutputs = def.possibleOutputTypes;
  }
  if (inputs.isEmpty) {
    throw TaskFlowValidationException(
      '请添加运行输入',
      flowId: flow.id,
      isInputError: true,
    );
  }
  final firstType = flow.blocks.first.getDefinition()!.inputType;
  final inputType = firstType == IOType.any ? flow.inputType : firstType;
  for (var i = 0; i < inputs.length; i++) {
    final sourceIndex = inputs[i].sourceIndex ?? i;
    String? error;
    var storageError = false;
    late final String text;
    try {
      text = await resolveTaskFlowInputReference(inputs[i]);
    } catch (_) {
      storageError = true;
      error = '文件不存在、为空或无法读取，请重新选择文件';
      text = inputs[i].text;
    }
    var checkTextEncoding = false;
    final inputName = inputs[i].fileName ?? text;
    void checkFile(List<int> header, int length) {
      final mimeType = flowFileMimeType(
        text,
        headerBytes: header,
        mimeType: inputs[i].mimeType,
      );
      final actualType = flowMimeType(mimeType);
      if (initialChatEndpointType != null &&
          actualType == IOType.image &&
          length > maxFlowImageInputBytes) {
        error = '助手对话图片超过 20 MB，请选择较小图片';
        return;
      }
      if (inputType != IOType.file && actualType != inputType) {
        error = '文件实际类型为${actualType.label}，需要${inputType.label}，请重新选择文件';
      } else if (initialChatEndpointType != null) {
        // A generic file may contain audio/video. The attachment pipeline
        // checks the detected MIME and file signature, not only the declared
        // flow input type (which can be IOType.file) or filename.
        error = flowChatInputError(
          actualType,
          initialChatEndpointType,
          mimeType: mimeType,
          headerBytes: header,
        );
        checkTextEncoding = error == null &&
            actualType == IOType.file &&
            initialChatEndpointType != 'anthropic' &&
            flowChatIsTextFileName(inputName);
      }
    }

    if (error == null && text.trim().isEmpty) {
      error = '输入为空，请重新输入或选择文件';
    } else if (error == null &&
        [
          IOType.audio,
          IOType.image,
          IOType.video,
          IOType.file,
        ].contains(inputType)) {
      try {
        final webStoreReference = kIsWeb ||
            (WebFileStore.isTestMode && await WebFileStore.exists(text));
        if (webStoreReference) {
          final header = await WebFileStore.readPrefix(text, maxBytes: 32);
          final length = await WebFileStore.attachmentLength(text);
          if (header == null || header.isEmpty || length == null)
            throw const FileSystemException();
          checkFile(header, length);
          if (checkTextEncoding) {
            final bytes = await WebFileStore.read(text);
            if (bytes == null || bytes.isEmpty)
              throw const FileSystemException();
            error = flowChatTextFileError(inputName, bytes);
          }
        } else {
          final file = await File(text).open();
          try {
            final header = await file.read(32);
            if (header.isEmpty) throw const FileSystemException();
            checkFile(header, await file.length());
          } finally {
            await file.close();
          }
          if (checkTextEncoding) {
            error = flowChatTextFileError(
              inputName,
              await File(text).readAsBytes(),
            );
          }
        }
      } catch (_) {
        storageError = true;
        error = '文件不存在、为空或无法读取，请重新选择文件';
      }
    } else if (error == null &&
        flow.blocks.first.typeKey == BlockType.catcatch) {
      final uri = Uri.tryParse(text.trim());
      if (uri == null ||
          !['http', 'https'].contains(uri.scheme.toLowerCase()) ||
          uri.host.isEmpty) {
        error = '请输入有效的 HTTP 或 HTTPS 链接';
      }
    }
    if (error != null) {
      throw TaskFlowValidationException(
        '第 ${sourceIndex + 1} 个输入：$error',
        flowId: flow.id,
        blockId: flow.blocks.first.id,
        blockIndex: 0,
        inputIndex: sourceIndex,
        isInputError: true,
        isStorageError: storageError,
      );
    }
  }
}
