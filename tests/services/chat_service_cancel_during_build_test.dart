import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/models/tts_models.dart'
    show ModelConfig, ProviderConfigItem;
import 'package:stroom/providers/chat_api_shared.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'package:stroom/services/chat_service.dart';
import 'package:stroom/services/provider_file_reference_cache.dart';
import 'package:stroom/services/storage_service.dart';

Uint8List _pdfFixture(int size) =>
    Uint8List(size)..setRange(0, 5, '%PDF-'.codeUnits);

void main() {
  group('ChatService cancellation during protocol construction', () {
    test(
      'sendStream does not start a cancelled build after a replacement starts',
      () async {
        final protocol = _DelayedFirstBuildProtocol();
        final provider = _CountingProvider();
        final service = ChatService(
          provider: provider,
          modelConfig: _modelConfig,
          protocol: protocol,
        );

        final cancelledStream = service.sendStream('cancelled', history: []);
        final cancelledDone = cancelledStream.drain<void>();
        await protocol.firstBuildStarted.future;

        service.cancel();
        final replacementDone =
            service.sendStream('replacement', history: []).drain<void>();
        await provider.firstCall.future;

        protocol.firstBuild.complete(_request);
        await cancelledDone;
        await replacementDone;

        expect(provider.callCount, 1);
      },
    );

    test(
      'sendStream stops after cancellation during provider file upload',
      () async {
        final temporary = await Directory.systemTemp.createTemp(
          'stroom-cancel-upload-',
        );
        final previousPathProvider = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _TestPathProvider(temporary.path);
        AppStorage.resetCache();
        final attachmentDirectory = Directory('${temporary.path}/attachments')
          ..createSync(recursive: true);
        const size = 8 * 1024 * 1024 + 1;
        await File('${attachmentDirectory.path}/large.pdf')
            .writeAsBytes(_pdfFixture(size));
        final protocol = _DelayedFirstBuildProtocol();
        final provider = _UploadBlockedProvider();
        final service = ChatService(
          provider: provider,
          modelConfig: _modelConfig,
          providerConfig: ProviderConfigItem(
            host: 'https://api.openai.com/v1/chat/completions',
          ),
          protocol: protocol,
        );
        final attachment = Attachment(
          id: 'large-current-pdf',
          fileName: 'large.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'large-hash',
          storagePath: 'attachments/large.pdf',
          fileSize: size,
        );

        ProviderFileReferenceCache.clearForTesting();
        try {
          final stream = service.sendStream(
            'cancel me',
            history: [
              ChatMessage(role: 'user', content: '', attachments: [attachment]),
            ],
          );
          final done = stream.drain<void>();
          await provider.uploadStarted.future;
          service.cancel();
          await done;
          expect(protocol.firstBuildStarted.isCompleted, isFalse);
        } finally {
          ProviderFileReferenceCache.clearForTesting();
          PathProviderPlatform.instance = previousPathProvider;
          AppStorage.resetCache();
          await temporary.delete(recursive: true);
        }
      },
    );

    test(
        'sendStreamWithTools does not start a cancelled build after a replacement starts',
        () async {
      final protocol = _DelayedFirstBuildProtocol();
      final provider = _CountingProvider();
      final service = ChatService(
        provider: provider,
        modelConfig: _modelConfig,
        protocol: protocol,
      );

      final cancelledStream = service.sendStreamWithTools(
        'cancelled',
        history: [],
      );
      final cancelledDone = cancelledStream.drain<void>();
      await protocol.firstBuildStarted.future;

      service.cancel();
      final replacementDone =
          service.sendStreamWithTools('replacement', history: []).drain<void>();
      await provider.firstCall.future;

      protocol.firstBuild.complete(_request);
      await cancelledDone;
      await replacementDone;

      expect(provider.callCount, 1);
    });

    test(
      'sendPrompt does not start a request when canceled during protocol build',
      () async {
        final protocol = _DelayedFirstBuildProtocol();
        final provider = _CountingProvider();
        final service = ChatService(
          provider: provider,
          modelConfig: _modelConfig,
          protocol: protocol,
        );

        final response = service.sendPrompt(
          systemPrompt: 'system',
          history: const [],
        );
        await protocol.firstBuildStarted.future;

        service.cancel();
        protocol.firstBuild.complete(_request);

        expect(await response, isEmpty);
        expect(provider.callCount, 0);
      },
    );
  });
}

final _modelConfig = ModelConfig(name: 'test', modelId: 'test-model');
const _request = ProtocolRequest(messages: []);

class _DelayedFirstBuildProtocol implements ChatProtocol {
  final firstBuild = Completer<ProtocolRequest>();
  final firstBuildStarted = Completer<void>();
  var _buildCount = 0;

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
  }) {
    _buildCount++;
    if (_buildCount == 1) {
      firstBuildStarted.complete();
      return firstBuild.future;
    }
    return Future.value(_request);
  }

  @override
  List<Map<String, dynamic>> toolDefsToJson(List<ToolDefinition> tools) => [];

  @override
  List<Map<String, dynamic>> buildAssistantChainMessage({
    required String content,
    required List<NeutralToolCall> toolCalls,
    String? roundReasoning,
    String? thinkingSignature,
  }) =>
      [];

  @override
  List<Map<String, dynamic>> buildToolResultMessages(
    List<ToolCallResult> results, {
    int? toolOutputMaxChars,
  }) =>
      [];
}

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.root);
  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;
}

class _CountingProvider extends BaseChatProvider {
  var callCount = 0;
  final firstCall = Completer<void>();

  @override
  String get name => 'Counting';

  @override
  List<String> get supportedModelIds => const [];

  @override
  Map<String, dynamic> get defaultParams => const {};

  @override
  Future<String> chat(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    CancelToken? cancelToken,
    Map<String, dynamic>? extraParams,
    String? system,
  }) =>
      throw UnimplementedError();

  @override
  Stream<AIStreamEvent> chatStream(
    List<Map<String, dynamic>> messages, {
    String? model,
    int? maxTokens,
    double? temperature,
    bool reasoning = false,
    String reasoningEffort = 'medium',
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? extraParams,
    CancelToken? cancelToken,
    String? system,
  }) {
    callCount++;
    if (!firstCall.isCompleted) firstCall.complete();
    return Stream.value(AIStreamEvent('reply'));
  }
}

class _UploadBlockedProvider extends _CountingProvider {
  final uploadStarted = Completer<void>();

  @override
  Future<String?> uploadPdfFile(
    String path,
    String fileName, {
    CancelToken? cancelToken,
  }) async {
    uploadStarted.complete();
    await cancelToken!.whenCancel;
    throw DioException(
      requestOptions: RequestOptions(path: '/v1/files'),
      type: DioExceptionType.cancel,
    );
  }
}
