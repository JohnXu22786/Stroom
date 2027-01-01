import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:uuid/uuid.dart';

import '../../../models/ocr_batch_execution.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers/locale_provider.dart';
import '../../../providers/background_task_provider.dart';
import '../../../providers/provider_config.dart';
import '../../../ai_gateway/ai_gateway.dart';
import '../../../services/llm_model_group_provider.dart';
import '../../../providers/task_provider_shared.dart';
import '../../../services/ocr_service.dart';
import '../../../utils/http_timeout.dart';
import '../../../utils/ocr_image_payload.dart';
import '../../../utils/ocr_diagnostics.dart';
import '../../../utils/provider_models.dart';
import '../../../utils/web_file_store.dart';
import '../../models/flow_payload.dart';
import '../../models/block_type_definition.dart';
import '../../models/task_flow_execution.dart';
import '../../models/task_flow_definition.dart';
import '../../models/task_flow_exception.dart';
import '../../providers/task_flow_execution_provider.dart';
import 'shared_helpers.dart';

Future<Uint8List> _readInputBytesUpTo(File file, int maxBytes) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.openRead(0, maxBytes + 1)) {
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

String _localizedSafeOcrTaskError(
  Object error, {
  required AppLocalizations localizations,
  Iterable<String> excludedValues = const [],
}) {
  var safeSummaryCandidate = error.toString();
  while (safeSummaryCandidate.startsWith('Exception: ')) {
    safeSummaryCandidate = safeSummaryCandidate.substring('Exception: '.length);
  }
  final sanitized = OcrDiagnosticSnapshot.sanitizeStoredTaskError(
    error.toString(),
    excludedValues: excludedValues,
  );
  if (sanitized == null) {
    return OcrDiagnosticSnapshot.safeTaskError(
      error,
      excludedValues: excludedValues,
      localizations: localizations,
    );
  }

  final hiddenPrefixes = <String>{
    'OCR 错误详情已隐藏',
    'OCR error details were hidden',
    'Los detalles del error de OCR estaban ocultos',
    'OCR エラーの詳細は非表示になりました',
    '错误详情已隐藏',
    'Error details were hidden',
    'Los detalles del error estaban ocultos',
    'エラーの詳細は非表示になりました',
    '请求失败',
    '请重试',
    for (final locale in AppLocalizations.supportedLocales)
      lookupAppLocalizations(locale).bgTaskOcrErrorDetailsHidden,
  };
  var isHiddenSummary = false;
  String? details;
  for (final prefix in hiddenPrefixes) {
    if (sanitized == prefix) {
      isHiddenSummary = true;
      break;
    }
    if (sanitized.startsWith('$prefix（') && sanitized.endsWith('）')) {
      isHiddenSummary = true;
      details = sanitized.substring(prefix.length + 1, sanitized.length - 1);
      break;
    }
  }
  if (isHiddenSummary) {
    final localizedError = details == null
        ? localizations.bgTaskOcrErrorDetailsHidden
        : '${localizations.bgTaskOcrErrorDetailsHidden}（$details）';
    if (!OcrDiagnosticSnapshot.containsCredential(
      localizedError,
      excludedValues: excludedValues,
    )) {
      return localizedError;
    }
  }

  const safeFinishReasons = {
    'unknown',
    'stop',
    'length',
    'max_tokens',
    'content_filter',
    'function_call',
    'tool_calls',
  };
  for (final locale in AppLocalizations.supportedLocales) {
    final source = lookupAppLocalizations(locale);
    for (final finishReason in safeFinishReasons) {
      final summary = source.bgTaskOcrResultIncomplete(finishReason);
      if (safeSummaryCandidate != summary && sanitized != summary) {
        continue;
      }
      final localizedError = localizations.bgTaskOcrResultIncomplete(
        finishReason,
      );
      if (!OcrDiagnosticSnapshot.containsCredential(
        localizedError,
        excludedValues: excludedValues,
      )) {
        return localizedError;
      }
    }
  }

  if (sanitized == localizations.ocrProcessingOcrFailed ||
      sanitized == localizations.bgTaskOcrErrorDetailsHidden) {
    return sanitized;
  }
  final httpStatus = RegExp(r'^HTTP\s+[1-5]\d{2}$').firstMatch(sanitized);
  if (httpStatus != null) {
    final localizedError =
        '${localizations.bgTaskOcrErrorDetailsHidden}（${httpStatus.group(0)}）';
    if (!OcrDiagnosticSnapshot.containsCredential(
      localizedError,
      excludedValues: excludedValues,
    )) {
      return localizedError;
    }
  }
  return OcrDiagnosticSnapshot.safeTaskError(
    error,
    excludedValues: excludedValues,
    localizations: localizations,
  );
}

String _safeOcrFinishReason(
  String? reason, {
  Iterable<String> excludedValues = const [],
}) {
  const knownReasons = {
    'stop',
    'length',
    'max_tokens',
    'content_filter',
    'function_call',
    'tool_calls',
  };
  if (reason == null || reason.length > 48 || !knownReasons.contains(reason)) {
    return 'unknown';
  }
  return OcrDiagnosticSnapshot.containsCredential(
    reason,
    excludedValues: excludedValues,
  )
      ? 'unknown'
      : reason;
}

Future<String> executeOcrBlock({
  required TaskFlowBlock block,
  required BlockTypeDefinition def,
  required String input,
  String? inputFileName,
  required String execId,
  required TaskFlowExecutionNotifier execNotifier,
  required FlowSubTask flowSubTask,
  required BackgroundTaskNotifier bgNotifier,
  required ProviderEntriesState providerEntries,
  AppLocalizations? localizations,
  CancelToken? cancelToken,

  /// Allows the response to be held and released in cancellation tests.
  Future<String> Function(Uint8List, String)? requestOcr,

  /// Allows bounded reads to be observed in preflight limit tests.
  Future<Uint8List> Function(File, int)? readInputBytes,

  /// Allows WebFileStore reads to be held and released in cancellation tests.
  Future<Uint8List?> Function(String, {int? maxBytes})? readWebFileBytes,

  /// Allows the input-existence check to be held in cancellation tests.
  Future<bool> Function(String)? checkInputExists,

  /// Allows payload preparation to be held and released in cancellation tests.
  Future<OcrImagePayload> Function(Uint8List)? prepareImagePayload,

  /// Shared Dio client for this request. The executor does not own or close it.
  Dio? ocrDio,
  Future<AiGatewayFacade>? routingRuntime,
}) async {
  final strings = localizations ?? appLocalizationsForLocale(null);
  final readableInputName = readableFlowInputName(
    input,
    fileName: inputFileName,
    fallbackName: strings.taskFlowIoTypeImage,
  );
  final title =
      '${strings.taskFlowBlockOcr}_${readableInputName.isEmpty ? strings.taskFlowIoTypeImage : readableInputName}';
  final saveFolder = asStringParam(block.params, 'saveFolder', '');

  final taskId = const Uuid().v4();
  execNotifier.updateSubTaskId(execId, flowSubTask.id, taskId);
  execNotifier.updateSubTaskStatus(execId, flowSubTask.id, TaskStatus.running);
  bgNotifier.addTask(
    type: BackgroundTaskType.ocr,
    title: title,
    taskId: taskId,
    flowExecutionId: execId,
  );

  Uint8List imageBytes;
  String imageFormat;
  final file = File(input);
  late final bool usesWebFileStore;
  late final bool inputExists;
  try {
    if (kIsWeb) {
      usesWebFileStore = true;
      inputExists = await (checkInputExists ?? WebFileStore.exists)(input);
    } else {
      final existsInWebFileStore =
          WebFileStore.isTestMode && await WebFileStore.exists(input);
      usesWebFileStore = existsInWebFileStore;
      inputExists = existsInWebFileStore ||
          await (checkInputExists ?? ((_) => file.exists()))(input);
    }
    if (!isFlowExecutionActive(execNotifier, execId)) {
      bgNotifier.removeTask(taskId);
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    if (!inputExists) {
      failSubTask(
        bgNotifier,
        taskId,
        execNotifier,
        execId,
        flowSubTask.id,
        strings.taskFlowOcrInputMissing,
        localizations: strings,
      );
      throw BlockExecutionException(
        strings.taskFlowOcrInputMissing,
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
  } catch (e) {
    if (!isFlowExecutionActive(execNotifier, execId)) {
      bgNotifier.removeTask(taskId);
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    if (e is BlockExecutionException) rethrow;
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      strings.taskFlowOcrInputReadFailed,
      localizations: strings,
    );
    throw BlockExecutionException(
      strings.taskFlowOcrInputReadFailed,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  // Resolve the configured OCR budget before reading bytes. Estimate the
  // request with the actual JSON envelope, then apply the flow image ceiling.
  final selected =
      resolveProviderModel(providerEntries, 'ocr', block.params['modelRef']);
  if (selected == null) {
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      strings.taskFlowOcrModelUnavailable,
      localizations: strings,
    );
    throw BlockExecutionException(
      strings.taskFlowOcrModelUnavailable,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
  final config = selected.config;
  final model = selected.model;
  final requestSizeBudgetBytes = effectiveOcrRequestSizeBudgetBytes(
    modelValue: model.typeConfig['requestSizeBudgetBytes'],
    providerValue: config.typeConfig['requestSizeBudgetBytes'],
  );
  final selectedGroupId = llmModelGroupIdForConfig(config);
  final isLegacyOcrConfig = selectedGroupId == null;
  final ocrConfig = OcrConfig(
    host: config.host,
    apiKey: config.key,
    credentialRef: config.credentialRef,
    credentialOrigin: config.typeConfig['credentialOrigin'] as String?,
    credentialConnector:
        config.typeConfig['credentialConnector'] as String?,
    credentialOwnerType:
        config.typeConfig['credentialOwnerType'] as String?,
    model: model.modelId,
    systemPrompt: strings.ocrDefaultSystemPrompt,
    requestSizeBudgetBytes: requestSizeBudgetBytes,
    // An explicitly supplied Dio client is the caller's transport override.
    // Keep it on the direct request path instead of routing around it through
    // the shared connector runtime.
    routingGroupId: ocrDio == null
        ? selectedGroupId ?? llmOcrModelGroupIdForConfig(config.id, model.id)
        : null,
    routingLocalModelId: ocrDio == null ? model.id : null,
    routingAccountId: ocrDio == null && isLegacyOcrConfig
        ? llmOcrAccountIdForConfig(config.id)
        : null,
    routingDisplayName: '${config.providerName} · ${model.name}',
    typeConfig: model.typeConfig,
    customParams: model.customParams,
  );
  final sizeEstimator = OcrService(config: ocrConfig);
  late final int maxRequestImageBytes;
  late final int maxReencodedPngBytes;
  try {
    maxRequestImageBytes = sizeEstimator.maxRawImageBytesWithinRequestBudget();
    maxReencodedPngBytes = sizeEstimator.maxRawImageBytesWithinRequestBudget(
      imageFormat: 'png',
    );
  } catch (e) {
    final safeError = _localizedSafeOcrTaskError(
      e,
      localizations: strings,
      excludedValues: [config.key],
    );
    bgNotifier.updateStep(
      taskId,
      0,
      failed: true,
      error: safeError,
    );
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      '${strings.unifiedTaskOcrFailed}: $safeError',
      ocrCredentialValuesForSanitization: [config.key],
      localizations: strings,
    );
    throw BlockExecutionException(
      safeError,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  } finally {
    sizeEstimator.close();
  }
  final maxInputBytes = maxRequestImageBytes < maxFlowImageInputBytes
      ? maxRequestImageBytes
      : maxFlowImageInputBytes;

  String safePreflightError(String error) {
    if (!OcrDiagnosticSnapshot.containsCredential(
      error,
      excludedValues: [config.key],
    )) {
      return error;
    }
    return _localizedSafeOcrTaskError(
      error,
      localizations: strings,
      excludedValues: [config.key],
    );
  }

  BlockExecutionException oversizedInputException() {
    final limitLabel = maxRequestImageBytes < maxFlowImageInputBytes
        ? strings.taskFlowOcrRequestSizeLimit(
            ocrRequestSizeBudgetMib(requestSizeBudgetBytes),
          )
        : strings.taskFlowImageInputSizeLimit(
            ocrRequestSizeBudgetMib(maxFlowImageInputBytes),
          );
    final error = safePreflightError(
      strings.taskFlowOcrInputTooLarge(limitLabel),
    );
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      error,
      ocrCredentialValuesForSanitization: [config.key],
      localizations: strings,
    );
    return BlockExecutionException(
      error,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  try {
    if (usesWebFileStore) {
      final readWebFile = readWebFileBytes ?? WebFileStore.read;
      final storedBytes = await readWebFile(input, maxBytes: maxInputBytes);
      if (storedBytes == null) {
        if (!isFlowExecutionActive(execNotifier, execId)) {
          throw BlockExecutionException(
            '任务流已结束或删除',
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
        }
        failSubTask(
          bgNotifier,
          taskId,
          execNotifier,
          execId,
          flowSubTask.id,
          strings.taskFlowOcrInputMissing,
          localizations: strings,
        );
        throw BlockExecutionException(
          strings.taskFlowOcrInputMissing,
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );
      }
      imageBytes = storedBytes;
    } else {
      final inputLength = await file.length();
      if (inputLength > maxInputBytes) {
        throw oversizedInputException();
      }
      imageBytes =
          await (readInputBytes ?? _readInputBytesUpTo)(file, maxInputBytes);
    }
    if (imageBytes.length > maxInputBytes) {
      throw oversizedInputException();
    }
  } on WebFileStoreReadLimitExceededException {
    if (!isFlowExecutionActive(execNotifier, execId)) {
      bgNotifier.removeTask(taskId);
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    throw oversizedInputException();
  } catch (e) {
    if (!isFlowExecutionActive(execNotifier, execId)) {
      bgNotifier.removeTask(taskId);
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    if (e is BlockExecutionException) rethrow;
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      strings.taskFlowOcrInputReadFailed,
      localizations: strings,
    );
    throw BlockExecutionException(
      strings.taskFlowOcrInputReadFailed,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  late final OcrImagePayload payload;
  try {
    payload = await (prepareImagePayload ??
        (bytes) => prepareOcrImagePayload(
              bytes,
              maxReencodedPngBytes: maxReencodedPngBytes,
            ))(imageBytes);
  } on OcrImagePayloadException catch (error) {
    if (!isFlowExecutionActive(execNotifier, execId)) {
      bgNotifier.removeTask(taskId);
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    final localizedError = switch (error.failure) {
      OcrImagePayloadFailure.empty => strings.ocrImageEmpty,
      OcrImagePayloadFailure.unsupportedFormat =>
        strings.ocrImageUnsupportedFormat,
      OcrImagePayloadFailure.unsupportedSpecialFormat =>
        strings.ocrImageUnsupportedSpecialFormat,
      OcrImagePayloadFailure.decodeFailed => strings.ocrImageDecodeFailed,
      OcrImagePayloadFailure.dimensionsTooLarge =>
        strings.ocrImageDimensionsTooLarge,
      OcrImagePayloadFailure.orientationPngTooLarge =>
        strings.ocrImageOrientationPngTooLarge,
      OcrImagePayloadFailure.orientationFailed =>
        strings.ocrImageOrientationFailed,
    };
    final safeError = safePreflightError(localizedError);
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      safeError,
      ocrCredentialValuesForSanitization: [config.key],
      localizations: strings,
    );
    throw BlockExecutionException(
      safeError,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
  imageBytes = payload.bytes;
  imageFormat = payload.format;

  if (!isFlowExecutionActive(execNotifier, execId)) {
    bgNotifier.removeTask(taskId);
    throw BlockExecutionException(
      '任务流已结束或删除',
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }

  try {
    bgNotifier.updateStep(taskId, 0, running: true);
    final String result;
    if (requestOcr != null) {
      result = await requestOcr(imageBytes, imageFormat);
    } else {
      final service = OcrService(
        config: ocrConfig,
        dio: ocrDio,
        routingRuntime: routingRuntime,
        connectTimeout: connectTimeoutDefault,
        sendTimeout: sendTimeoutForBytes(
          sizeEstimator.encodedRequestSizeBytes(
            imageBytesList: [(imageBytes, imageFormat)],
          ),
        ),
        receiveTimeout: receiveTimeoutFallback,
      );
      late final OcrResult ocrResult;
      try {
        ocrResult = await service.recognize(
          imageBytes: imageBytes,
          imageFormat: imageFormat,
          cancelToken: cancelToken,
        );
      } finally {
        if (ocrDio == null) service.close();
      }
      if (!ocrResult.isComplete) {
        if (!isFlowExecutionActive(execNotifier, execId)) {
          throw BlockExecutionException(
            '任务流已结束或删除',
            blockType: def.typeKey.name,
            blockTitle: def.label,
          );
        }
        bgNotifier.setResult(taskId, ocrResult.text, isComplete: false);
        final error = strings.bgTaskOcrResultIncomplete(
          _safeOcrFinishReason(
            ocrResult.finishReason,
            excludedValues: [config.key],
          ),
        );
        bgNotifier.updateStep(
          taskId,
          0,
          failed: true,
          error: error,
        );
        failSubTask(
          bgNotifier,
          taskId,
          execNotifier,
          execId,
          flowSubTask.id,
          error,
          localizations: strings,
        );
        throw BlockExecutionException(
          error,
          blockType: def.typeKey.name,
          blockTitle: def.label,
        );
      }
      result = ocrResult.text;
    }
    // The flow may have ended while the request was in flight — don't
    // save an orphaned text record.
    if (!isFlowExecutionActive(execNotifier, execId)) {
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    bgNotifier.updateStep(taskId, 0, completed: true);
    bgNotifier.setResult(taskId, result);

    final textPath = await saveTextForFlow(
      result,
      saveFolder: saveFolder,
      title: title,
      // Guard against a flow cancelled or deleted mid-save.
      shouldCommit: () => isFlowExecutionActive(execNotifier, execId),
    );
    if (!isFlowExecutionActive(execNotifier, execId)) {
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    bgNotifier.completeTask(taskId, downloadedFilePath: textPath);
    execNotifier.updateSubTaskStatus(
      execId,
      flowSubTask.id,
      TaskStatus.completed,
    );
    return result;
  } catch (e) {
    if (!isFlowExecutionActive(execNotifier, execId)) {
      bgNotifier.removeTask(taskId);
      if (e is BlockExecutionException) rethrow;
      throw BlockExecutionException(
        '任务流已结束或删除',
        blockType: def.typeKey.name,
        blockTitle: def.label,
      );
    }
    if (e is BlockExecutionException) rethrow;
    final safeError = _localizedSafeOcrTaskError(
      e,
      localizations: strings,
      excludedValues: [config.key],
    );
    bgNotifier.updateStep(
      taskId,
      0,
      failed: true,
      error: safeError,
    );
    failSubTask(
      bgNotifier,
      taskId,
      execNotifier,
      execId,
      flowSubTask.id,
      '${strings.unifiedTaskOcrFailed}: $safeError',
      ocrCredentialValuesForSanitization: [config.key],
      localizations: strings,
    );
    throw BlockExecutionException(
      safeError,
      blockType: def.typeKey.name,
      blockTitle: def.label,
    );
  }
}
