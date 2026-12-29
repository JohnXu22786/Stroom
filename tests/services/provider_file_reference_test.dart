import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/models/ai_stream_event.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/services/anthropic_protocol.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/openai_protocol.dart';
import 'package:stroom/services/provider_file_reference_cache.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/responses_protocol.dart';
import 'package:stroom/providers/chat_api_shared.dart';

Uint8List _pdfFixture(int size) =>
    Uint8List(size)..setRange(0, 5, '%PDF-'.codeUnits);

class _TestPathProvider extends PathProviderPlatform {
  _TestPathProvider(this.root);
  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;
}

class _TestProvider extends BaseChatProvider {
  _TestProvider({this.namespace = 'test-provider'});

  final String namespace;
  int uploads = 0;

  @override
  String get name => 'OpenAI';
  @override
  String get fileUploadCacheNamespace => namespace;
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
  }) async =>
      '';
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
  }) =>
      const Stream.empty();
  @override
  Future<String?> uploadPdfFile(
    String path,
    String fileName, {
    CancelToken? cancelToken,
  }) async =>
      'file-${++uploads}';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'file uploads require exact first-party hosts and matching protocol',
    () {
      expect(
        ProviderFileReferenceCache.supportsEndpoint(
          'https://api.openai.com/v1/responses',
          'responses',
        ),
        isTrue,
      );
      expect(
        ProviderFileReferenceCache.supportsEndpoint(
          'https://api.openai.com.evil.example/v1',
          'openai',
        ),
        isFalse,
      );
      expect(
        ProviderFileReferenceCache.supportsEndpoint(
          'https://openrouter.ai/api/v1',
          'openai',
        ),
        isFalse,
      );
      expect(
        ProviderFileReferenceCache.supportsEndpoint(
          'https://api.anthropic.com/v1/messages',
          'anthropic',
        ),
        isTrue,
      );
      expect(
        ProviderFileReferenceCache.supportsEndpoint(
          'https://openrouter.ai/api/v1',
          'anthropic',
        ),
        isFalse,
      );
    },
  );

  test('a missing PDF cannot reuse a different file with the same ID',
      () async {
    final available = Attachment(
        id: 'same',
        fileName: 'ok.pdf',
        mimeType: 'application/pdf',
        fileType: 'document',
        hash: 'hash',
        storagePath: 'ok.pdf',
        fileSize: 10);
    final missing = available.copyWith(
        fileName: 'gone.pdf', storagePath: 'gone.pdf', missingOriginal: true);
    final history = [
      ChatMessage(role: 'user', content: 'earlier', attachments: [missing]),
      ChatMessage(role: 'assistant', content: 'reply'),
      ChatMessage(role: 'user', content: 'now', attachments: [available]),
    ];
    for (final protocol in [
      const OpenAIProtocol(),
      const ResponsesProtocol(),
      const AnthropicProtocol()
    ]) {
      final result = await protocol.buildRequest(
          history: history,
          providerFileReferences: const {'same': 'provider-file-id'});
      expect('provider-file-id'.allMatches(result.messages.toString()),
          hasLength(1));
    }
  });

  test(
    'large PDF references use provider file_id blocks across protocols',
    () async {
      var sourceReads = 0;
      AttachmentStorage.readFileBoundedOverrideForTesting =
          (path, {required maxBytes}) async {
        sourceReads++;
        return null;
      };
      final attachment = Attachment(
        id: 'local-attachment-id',
        fileName: 'large.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'hash',
        storagePath: 'missing.pdf',
        fileSize: 9 * 1024 * 1024,
      );
      final message = ChatMessage(
        role: 'user',
        content: 'Review this PDF',
        attachments: [attachment],
      );
      final refs = {attachment.id: 'provider-file-id'};
      expect(attachment.toMap().values, isNot(contains('provider-file-id')));

      final openAi = await const OpenAIProtocol().buildRequest(
        history: [message],
        providerFileReferences: refs,
      );
      final openAiContent = openAi.messages.single['content'] as List;
      expect((openAiContent.last as Map)['file'], {
        'file_id': 'provider-file-id',
      });
      expect(sourceReads, 0, reason: 'OpenAI should not read cached PDFs');

      final responses = await const ResponsesProtocol().buildRequest(
        history: [message],
        providerFileReferences: refs,
      );
      final responseContent = responses.messages.single['content'] as List;
      expect(responseContent.last, {
        'type': 'input_file',
        'file_id': 'provider-file-id',
      });
      expect(sourceReads, 0, reason: 'Responses should not read cached PDFs');

      final anthropic = await const AnthropicProtocol().buildRequest(
        history: [message],
        providerFileReferences: refs,
      );
      final anthropicContent = anthropic.messages.single['content'] as List;
      expect(anthropicContent.last, {
        'type': 'document',
        'source': {'type': 'file', 'file_id': 'provider-file-id'},
        'title': 'large.pdf',
      });
      expect(sourceReads, 0, reason: 'Anthropic should not read cached PDFs');
      expect(sourceReads, 0);
      AttachmentStorage.readFileBoundedOverrideForTesting = null;
    },
  );

  test('directory PDF replacement cannot reuse a previous upload', () async {
    final temp = await Directory.systemTemp.createTemp();
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPathProvider(temp.path);
    AppStorage.resetCache();
    AttachmentStorage.directoryMode = true;
    addTearDown(() async {
      AttachmentStorage.directoryMode = false;
      PathProviderPlatform.instance = previous;
      AppStorage.resetCache();
      ProviderFileReferenceCache.clearForTesting();
      await temp.delete(recursive: true);
    });
    final header = ascii.encode('%PDF-1.7');
    final bytes = Uint8List(8 * 1024 * 1024 + 1)..setAll(0, header);
    final path = await AttachmentStorage.saveFile('report.pdf', bytes);
    final item = Attachment(
        fileName: 'report.pdf',
        fileType: 'document',
        mimeType: 'application/pdf',
        storagePath: path,
        hash: 'same',
        fileSize: bytes.length);
    final provider = _TestProvider();
    Future<Map<String, String>> prepare() => ProviderFileReferenceCache.prepare(
        provider: provider,
        history: [
          ChatMessage(role: 'user', content: '', attachments: [item])
        ],
        endpoint: 'https://api.openai.com',
        protocol: 'responses',
        cancelToken: null);
    expect(await prepare(), {item.id: 'file-1'});
    bytes[header.length] = 42;
    await File((await AttachmentStorage.nativeFilePath(path))!)
        .writeAsBytes(bytes);
    expect(await prepare(), {item.id: 'file-2'});

    final restored = item.copyWith(missingOriginal: true);
    final flagged = [
      ChatMessage(role: 'user', content: 'old', attachments: [
        restored.copyWith(storagePath: 'attachments/gone.pdf')
      ]),
      ChatMessage(role: 'assistant', content: 'ok'),
      ChatMessage(role: 'user', content: 'retry', attachments: [restored]),
    ];
    final uploaded = await ProviderFileReferenceCache.prepare(
        provider: provider,
        history: flagged,
        endpoint: 'https://api.openai.com',
        protocol: 'responses',
        cancelToken: null);
    expect(uploaded, {item.id: 'file-3'});
    for (final protocol in [
      const OpenAIProtocol(),
      const ResponsesProtocol(),
      const AnthropicProtocol()
    ]) {
      final result = await protocol.buildRequest(
          history: flagged, providerFileReferences: uploaded);
      expect('file-3'.allMatches(result.messages.toString()), hasLength(1));
    }

    // A smaller replacement leaves room for an inline file in both budgets.
    final inline = item.copyWith(
        id: 'inline',
        fileName: 'inline.pdf',
        fileSize: header.length,
        storagePath: await AttachmentStorage.saveFile('inline.pdf', header));
    final history = [
      ChatMessage(
          role: 'user',
          content: '',
          attachments: [item.copyWith(fileSize: 48000000), inline])
    ];
    final refs = await prepare();
    for (final protocol in [
      const OpenAIProtocol(),
      const ResponsesProtocol()
    ]) {
      final result = await protocol.buildRequest(
          history: history,
          providerFileReferences: refs,
          maxFileInputBytes: bytes.length + header.length);
      expect(result.messages.toString(), contains('inline.pdf'));
    }
    bytes.setAll(0, [137, 80, 78, 71, 13, 10, 26, 10]);
    await File((await AttachmentStorage.nativeFilePath(path))!)
        .writeAsBytes(bytes);
    expect(await prepare(), isEmpty);
  });

  test(
    'file references cache within expiry and upload again after expiry',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'stroom-file-cache-',
      );
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPathProvider(temporary.path);
      AppStorage.resetCache();
      final attachmentDirectory = Directory('${temporary.path}/attachments')
        ..createSync(recursive: true);
      final source = File('${attachmentDirectory.path}/large.pdf');
      final otherSource = File('${attachmentDirectory.path}/other.pdf');
      const size = 8 * 1024 * 1024 + 1;
      await source.writeAsBytes(_pdfFixture(size));
      await otherSource.writeAsBytes(_pdfFixture(size));
      final attachment = Attachment(
        id: 'cached-attachment',
        fileName: 'large.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: '',
        storagePath: 'attachments/large.pdf',
        fileSize: size,
      );
      final otherAttachment = Attachment(
        id: 'other-cached-attachment',
        fileName: 'other.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: '',
        storagePath: 'attachments/other.pdf',
        fileSize: size,
      );
      final history = [
        ChatMessage(
          role: 'user',
          content: '',
          attachments: [attachment, otherAttachment],
        ),
      ];
      final provider = _TestProvider();
      var now = DateTime.utc(2026, 1, 1);
      ProviderFileReferenceCache.nowForTesting = () => now;
      ProviderFileReferenceCache.clearForTesting();
      // clearForTesting restores the clock, so set the test clock after reset.
      ProviderFileReferenceCache.nowForTesting = () => now;
      try {
        final first = await ProviderFileReferenceCache.prepare(
          provider: provider,
          history: history,
          endpoint: 'https://api.openai.com/v1/responses',
          protocol: 'responses',
          cancelToken: null,
        );
        final reused = await ProviderFileReferenceCache.prepare(
          provider: provider,
          history: history,
          endpoint: 'https://api.openai.com/v1/responses',
          protocol: 'responses',
          cancelToken: null,
        );
        expect(first[attachment.id], 'file-1');
        expect(first[otherAttachment.id], 'file-2');
        expect(reused[attachment.id], 'file-1');
        expect(reused[otherAttachment.id], 'file-2');
        expect(provider.uploads, 2);

        final otherProvider = _TestProvider(namespace: 'other-account');
        final isolated = await ProviderFileReferenceCache.prepare(
          provider: otherProvider,
          history: history,
          endpoint: 'https://api.openai.com/v1/responses',
          protocol: 'responses',
          cancelToken: null,
        );
        expect(isolated[attachment.id], 'file-1');
        expect(isolated[otherAttachment.id], 'file-2');
        expect(otherProvider.uploads, 2);

        now = now.add(const Duration(days: 7));
        final refreshed = await ProviderFileReferenceCache.prepare(
          provider: provider,
          history: history,
          endpoint: 'https://api.openai.com/v1/responses',
          protocol: 'responses',
          cancelToken: null,
        );
        expect(refreshed[attachment.id], 'file-3');
        expect(refreshed[otherAttachment.id], 'file-4');
        expect(provider.uploads, 4);
      } finally {
        ProviderFileReferenceCache.clearForTesting();
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
        await temporary.delete(recursive: true);
      }
    },
  );

  test(
    'missing historical PDFs do not consume the current upload allowance',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'stroom-current-pdf-',
      );
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _TestPathProvider(temporary.path);
      AppStorage.resetCache();
      final attachmentDirectory = Directory('${temporary.path}/attachments')
        ..createSync(recursive: true);
      const currentSize = 8 * 1024 * 1024 + 1;
      final currentFile = File('${attachmentDirectory.path}/current.pdf');
      await currentFile.writeAsBytes(_pdfFixture(currentSize));
      final oldMessages = List.generate(8, (index) {
        return ChatMessage(
          role: 'user',
          content: '',
          attachments: [
            Attachment(
              id: 'missing-$index',
              fileName: 'missing-$index.pdf',
              mimeType: 'application/pdf',
              fileType: 'file',
              hash: 'missing-$index',
              storagePath: 'attachments/missing-$index.pdf',
              fileSize: 7 * 1024 * 1024,
            ),
          ],
        );
      });
      final current = Attachment(
        id: 'current-pdf',
        fileName: 'current.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'current-hash',
        storagePath: 'attachments/current.pdf',
        fileSize: currentSize,
      );
      final provider = _TestProvider();
      ProviderFileReferenceCache.clearForTesting();
      try {
        final refs = await ProviderFileReferenceCache.prepare(
          provider: provider,
          history: [
            ...oldMessages,
            ChatMessage(role: 'user', content: '', attachments: [current]),
          ],
          endpoint: 'https://api.openai.com/v1/responses',
          protocol: 'responses',
          cancelToken: null,
        );
        expect(refs, {current.id: 'file-1'});
        expect(provider.uploads, 1);
      } finally {
        ProviderFileReferenceCache.clearForTesting();
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
        await temporary.delete(recursive: true);
      }
    },
  );
}
