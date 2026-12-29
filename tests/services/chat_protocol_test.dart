import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'package:stroom/services/context_manager.dart'
    show
        kCompactedToolResultPlaceholder,
        kInterruptedToolResultPlaceholder,
        kToolOutputTruncatedSuffix;
import 'package:stroom/services/storage_service.dart';
import 'attachment_storage_test_support.dart';

/// 测试用 PathProvider：把"应用文档目录"指向临时目录，让
/// AttachmentStorage 的磁盘读写（含压缩缓存）落到真实临时文件上。
class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}

Uint8List _imageFixtureBytes(String mimeType) => switch (mimeType) {
      'image/jpeg' => Uint8List.fromList(
          img.encodeJpg(img.Image(width: 1, height: 1)),
        ),
      'image/gif' => Uint8List.fromList([
          ...ascii.encode('GIF89a'),
          1,
          0,
          1,
          0,
          0x80,
          0,
          0,
          0,
          0,
          0,
          0xff,
          0xff,
          0xff,
          0x2c,
          0,
          0,
          0,
          0,
          1,
          0,
          1,
          0,
          0,
          2,
          2,
          0x44,
          1,
          0x3b,
        ]),
      'image/webp' => Uint8List.fromList([
          ...ascii.encode('RIFF'),
          12,
          0,
          0,
          0,
          ...ascii.encode('WEBPVP8 '),
          4,
          0,
          0,
          0,
        ]),
      _ => Uint8List.fromList(
          img.encodePng(img.Image(width: 1, height: 1)),
        ),
    };

// ============================================================================
// ChatProtocol 协议层测试
// ============================================================================
//
// 覆盖行为：
// 1. OpenAI 协议请求体与既有行为逐字节一致（system 消息前置、附件格式）
// 2. Anthropic 协议：system 顶层字段、内容块、官方 image/document 块、
//    audio/video 占位
// 3. 工具链构建：OpenAI assistant(tool_calls)+tool 消息 /
//    Anthropic thinking/text/tool_use 块 + tool_result 配对
// 4. normalizeToolCall / effectiveEndpointType

void main() {
  setUpAll(useInlineAttachmentBytesForTests);
  tearDownAll(resetInlineAttachmentBytesForTests);
  test('missing originals never send stale bytes or cached payloads', () async {
    final file = Attachment(
        fileName: 'private.txt',
        mimeType: 'text/plain',
        fileType: 'document',
        hash: 'hash',
        storagePath: 'attachments/old.txt',
        fileSize: 3,
        missingOriginal: true,
        base64Data: 'YWJj');
    expect((await readRawAttachmentBytesBounded(file)).status,
        AttachmentReadStatus.unreadable);
    expect((await readAttachmentBase64(file)).status,
        AttachmentReadStatus.unreadable);
    final inputs = await preloadCurrentMessageFileInputs([
      ChatMessage(role: 'user', content: '', attachments: [file])
    ], 0, null, null);
    expect((await readPreloadedTextAttachmentContent(inputs, file)).status,
        AttachmentReadStatus.unreadable);
  });

  group('current attachment pre-reservation', () {
    test('fixed body reservation includes each attachment part envelope', () {
      final attachments = List.generate(
        5,
        (index) => Attachment(
          fileName: 'history-$index.txt',
          mimeType: 'text/plain',
          fileType: 'file',
          hash: 'history-$index',
          storagePath: '/unused',
          fileSize: 1,
        ),
      );
      final withoutAttachments = fixedRequestTextBodyReserve([
        ChatMessage(role: 'user', content: 'later turn'),
      ]);
      final withAttachments = fixedRequestTextBodyReserve([
        ChatMessage(
          role: 'user',
          content: 'later turn',
          attachments: attachments,
        ),
      ]);

      expect(
          withAttachments - withoutAttachments, greaterThanOrEqualTo(5 * 128));
    });

    test(
      'reuses the preloaded current PDF and leaves room for its encoded payload',
      () async {
        addTearDown(
          () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
        );
        const fileBytes = 5 * 1024 * 1024;
        final payload = Uint8List(fileBytes)
          ..setRange(0, 5, ascii.encode('%PDF-'));
        var reads = 0;
        final requestedLimits = <int?>[];
        AttachmentStorage.readFileBoundedOverrideForTesting = (
          storagePath, {
          required maxBytes,
        }) async {
          reads++;
          requestedLimits.add(maxBytes);
          if (maxBytes != null && maxBytes < payload.length) {
            throw AttachmentTooLargeException(maxBytes);
          }
          return payload;
        };
        Attachment file(String name) => Attachment(
              fileName: name,
              mimeType: 'application/pdf',
              fileType: 'document',
              hash: name,
              storagePath: '/unused/$name',
              fileSize: fileBytes,
            );

        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'earlier',
              attachments: [file('old.pdf')],
            ),
            ChatMessage(
              role: 'user',
              content: 'current',
              attachments: [file('current.pdf')],
            ),
          ],
          maxRequestBodyBytes: 512 * 1000 * 1000,
          maxFileInputBytes: 50 * 1000 * 1000,
        );
        final body = jsonEncode(request.messages);
        final content = (request.messages.last['content'] as List).cast<Map>();

        expect(reads, 2, reason: 'each source file should be read only once');
        expect(
          requestedLimits.first,
          lessThanOrEqualTo(10 * 1024 * 1024 * 3 ~/ 4),
        );
        expect(body, contains(unavailableAttachmentPlaceholder('old.pdf')));
        expect(content.any((part) => part['type'] == 'file'), isTrue);
        expect(body.contains('current.pdf'), isTrue);
        expect(utf8.encode(body).length, lessThanOrEqualTo(10 * 1024 * 1024));
      },
    );

    test('rejects a current PDF before reading beyond the local budget',
        () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      int? requestedMaxBytes;
      AttachmentStorage.readFileBoundedOverrideForTesting = (
        storagePath, {
        required maxBytes,
      }) async {
        requestedMaxBytes = maxBytes;
        throw AttachmentTooLargeException(maxBytes!);
      };

      await expectLater(
        OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'current',
              attachments: [
                Attachment(
                  fileName: 'large.pdf',
                  mimeType: 'application/pdf',
                  fileType: 'document',
                  hash: 'large-current-pdf',
                  storagePath: '/unused/large.pdf',
                  fileSize: 50 * 1024 * 1024,
                ),
              ],
            ),
          ],
          maxRequestBodyBytes: 512 * 1000 * 1000,
          maxFileInputBytes: 50 * 1000 * 1000,
        ),
        throwsFormatException,
      );
      expect(
        requestedMaxBytes,
        lessThanOrEqualTo(10 * 1024 * 1024 * 3 ~/ 4),
      );
    });

    test('skips historical image reads after fixed content exhausts budget',
        () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      var reads = 0;
      AttachmentStorage.readFileBoundedOverrideForTesting = (
        storagePath, {
        required maxBytes,
      }) async {
        reads++;
        return Uint8List(1024);
      };
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: '',
            attachments: [
              Attachment(
                fileName: 'old.jpg',
                mimeType: 'image/jpeg',
                fileType: 'image',
                hash: 'old-image',
                storagePath: '/unused/old.jpg',
                fileSize: 1024,
              ),
            ],
          ),
          ChatMessage(role: 'user', content: 'x' * 1200),
        ],
        maxRequestBodyBytes: 1000,
        maxImageInputBytes: 500 * 1000 * 1000,
      );

      expect(reads, 0);
      expect(jsonEncode(request.messages),
          contains(unavailableAttachmentPlaceholder('old.jpg')));
    });

    test('directory image compression also applies to subsequent turns',
        () async {
      AttachmentStorage.directoryMode = true;
      addTearDown(() {
        AttachmentStorage.directoryMode = false;
        AttachmentStorage.readFileBoundedOverrideForTesting = null;
      });
      // Pad a small valid image to exercise the encoded input bound without
      // needing a multi-megapixel decoder fixture.
      final png = img.encodePng(img.Image(width: 4, height: 4));
      final bytes = Uint8List(8 * 1024 * 1024)..setAll(0, png);
      AttachmentStorage.readFileBoundedOverrideForTesting =
          (path, {required maxBytes}) async => bytes;
      final first = ChatMessage(role: 'user', content: 'photo', attachments: [
        Attachment(
            fileName: 'large.png',
            mimeType: 'image/png',
            fileType: 'image',
            hash: '',
            storagePath: 'attachments/large.png',
            fileSize: bytes.length)
      ]);
      for (final history in [
        [first],
        [
          first,
          ChatMessage(role: 'assistant', content: 'ok'),
          ChatMessage(role: 'user', content: 'again')
        ]
      ]) {
        final request =
            await const OpenAIProtocol().buildRequest(history: history);
        expect(
            jsonEncode(request.messages), contains('data:image/png;base64,'));
      }
    });

    test('bounds historical image source reads with compression headroom',
        () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      const imageBytes = 1024;
      int? requestedMaxBytes;
      AttachmentStorage.readFileBoundedOverrideForTesting = (
        storagePath, {
        required maxBytes,
      }) async {
        requestedMaxBytes = maxBytes;
        if (maxBytes != null && maxBytes < imageBytes) {
          throw AttachmentTooLargeException(maxBytes);
        }
        return Uint8List(imageBytes);
      };
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: '',
            attachments: [
              Attachment(
                fileName: 'old.jpg',
                mimeType: 'image/jpeg',
                fileType: 'image',
                hash: 'old-image-positive-budget',
                storagePath: '/unused/old.jpg',
                fileSize: imageBytes,
              ),
            ],
          ),
          ChatMessage(role: 'user', content: 'x' * 600),
        ],
        maxRequestBodyBytes: 1000,
        maxImageInputBytes: 500 * 1000 * 1000,
      );

      expect(
        requestedMaxBytes,
        lessThanOrEqualTo(4 * 1024 * 1024 + imageBytes),
      );
      expect(jsonEncode(request.messages),
          contains(unavailableAttachmentPlaceholder('old.jpg')));
    });

    test('bounds current image source reads by remaining budget and headroom',
        () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      int? requestedMaxBytes;
      AttachmentStorage.readFileBoundedOverrideForTesting = (
        storagePath, {
        required maxBytes,
      }) async {
        requestedMaxBytes = maxBytes;
        throw AttachmentTooLargeException(maxBytes!);
      };

      await expectLater(
        OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'x' * 600,
              attachments: [
                Attachment(
                  fileName: 'large-current.jpg',
                  mimeType: 'image/jpeg',
                  fileType: 'image',
                  hash: 'large-current-image',
                  storagePath: '/unused/large-current.jpg',
                  fileSize: 50 * 1024 * 1024,
                ),
              ],
            ),
          ],
          maxRequestBodyBytes: 1000,
          maxImageInputBytes: 500 * 1000 * 1000,
        ),
        throwsFormatException,
      );

      expect(requestedMaxBytes, lessThan(5 * 1024 * 1024));
    });

    test('Anthropic reuses preloaded PDF bytes instead of reading twice',
        () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      final payload = Uint8List(1024);
      var reads = 0;
      int? requestedMaxBytes;
      AttachmentStorage.readFileBoundedOverrideForTesting = (
        storagePath, {
        required maxBytes,
      }) async {
        reads++;
        requestedMaxBytes = maxBytes;
        return payload;
      };
      final request = await AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: 'current',
            attachments: [
              Attachment(
                fileName: 'current.pdf',
                mimeType: 'application/pdf',
                fileType: 'other',
                hash: 'current-pdf',
                storagePath: '/unused/current.pdf',
                fileSize: payload.length,
              ),
            ],
          ),
        ],
        maxRequestBodyBytes: maxAnthropicRequestBodyBytes,
      );

      expect(reads, 1);
      expect(
        requestedMaxBytes,
        lessThanOrEqualTo(10 * 1024 * 1024 * 3 ~/ 4),
      );
      expect(jsonEncode(request.messages), contains('current.pdf'));
    });

    test('OpenAI and Anthropic reuse preloaded current text attachment',
        () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      var reads = 0;
      AttachmentStorage.readFileBoundedOverrideForTesting = (
        storagePath, {
        required maxBytes,
      }) async {
        reads++;
        return Uint8List.fromList(utf8.encode('attached text'));
      };
      final message = ChatMessage(
        role: 'user',
        content: 'current',
        attachments: [
          Attachment(
            fileName: 'notes.txt',
            mimeType: 'text/plain',
            fileType: 'text',
            hash: 'current-text',
            storagePath: '/unused/notes.txt',
            fileSize: 13,
          ),
        ],
      );

      final openAiRequest = await OpenAIProtocol().buildRequest(
        history: [message],
      );
      expect(reads, 1);
      expect(jsonEncode(openAiRequest.messages), contains('attached text'));

      final anthropicRequest = await AnthropicProtocol().buildRequest(
        history: [message],
      );
      expect(reads, 2);
      expect(jsonEncode(anthropicRequest.messages), contains('attached text'));
    });

    test(
      'Anthropic reserves supported PDFs but ignores unsupported binaries',
      () async {
        Attachment attachment(String name, int size) => Attachment(
              fileName: name,
              mimeType: 'application/octet-stream',
              fileType: 'file',
              hash: name,
              storagePath: '/unused',
              fileSize: size,
              base64Data: base64Encode(Uint8List(size)),
            );
        final pdf = attachment('history.pdf', 1024 * 1024);
        final unsupported = attachment('current.docx', 2 * 1024 * 1024);
        final message = ChatMessage(
          role: 'user',
          content: '',
          attachments: [pdf, unsupported],
        );
        final reserved = await preloadCurrentMessageFileInputs(
          [message],
          0,
          10 * 1024 * 1024,
          20 * 1024 * 1024,
          includeAttachment: (att) =>
              att.fileType == 'image' ||
              att.fileName.toLowerCase().endsWith('.pdf'),
        );
        expect(reserved.reservedBytes, 1024 * 1024);
        expect(reserved.reservedBodyBytes, lessThan(2 * 1024 * 1024));
      },
    );
  });

  group('provider attachment limits', () {
    test('uses only documented endpoint caps', () {
      expect(
        anthropicRequestBodyBytesForEndpoint('api.anthropic.com'),
        maxAnthropicRequestBodyBytes,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint(
          'bedrock-runtime.us-east-1.amazonaws.com',
        ),
        20 * 1000 * 1000,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint(
          'bedrock-runtime-fips.us-gov-west-1.amazonaws.com',
        ),
        20 * 1000 * 1000,
      );
      expect(
        anthropicImageInputBytesForEndpoint('bedrock-mantle.us-east-1.api.aws'),
        3750000,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint(
          'us-east5-aiplatform.googleapis.com',
        ),
        30 * 1000 * 1000,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint(
          'aiplatform.googleapis.com.attacker.example',
        ),
        isNull,
      );
      expect(
        anthropicImageInputBytesForEndpoint(
          'aiplatform.googleapis.com.attacker.example',
        ),
        isNull,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint('claude.googleapis.com'),
        32 * 1000 * 1000,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint(
          'aws-external-anthropic.us-west-2.api.aws',
        ),
        32 * 1000 * 1000,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint('resource.services.ai.azure.com'),
        32 * 1000 * 1000,
      );
      expect(
        anthropicRequestBodyBytesForEndpoint('custom.proxy.amazonaws.com'),
        isNull,
      );
      expect(
        anthropicImageInputBytesForEndpoint('custom.proxy.amazonaws.com'),
        isNull,
      );
      expect(
        openAiRequestBodyBytesForEndpoint('api.openai.com'),
        512 * 1000 * 1000,
      );
      expect(
        openAiFileInputBytesForEndpoint('api.openai.com'),
        50 * 1000 * 1000,
      );
      expect(openAiFileInputBytesForEndpoint('openrouter.ai'), isNull);
      expect(RequestAttachmentBudget(null).maxRawBytes, 60 * 1000 * 1000);
      expect(requestBodyLimitBytes(null), maxUnconfiguredRequestBodyBytes);
      expect(localAttachmentReadLimit(60 * 1000 * 1000), 50 * 1000 * 1000);
      expect(localAttachmentReadLimit(128 * 1000 * 1000), 50 * 1000 * 1000);
    });
  });

  group('OpenAIProtocol.buildRequest', () {
    test(
      'current text exhaustion leaves no budget for current attachments',
      () async {
        final png = img.encodePng(
          img.Image(width: 8, height: 8, numChannels: 3),
        );
        final image = Attachment(
          fileName: 'current.png',
          mimeType: 'image/png',
          fileType: 'image',
          hash: 'current-image-over-budget',
          storagePath: '/unused',
          fileSize: png.length,
          base64Data: base64Encode(png),
        );
        await expectLater(
          OpenAIProtocol().buildRequest(
            history: [
              ChatMessage(
                role: 'user',
                content: 'x' * 900,
                attachments: [image],
              ),
            ],
            maxRequestBodyBytes: 800,
          ),
          throwsFormatException,
        );
      },
    );

    test(
      'unsupported current audio is rejected without reading its file',
      () async {
        var reads = 0;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (path, {required maxBytes}) async {
          reads++;
          return Uint8List.fromList([1, 2, 3]);
        };
        try {
          final audio = Attachment(
            fileName: 'current.ogg',
            mimeType: 'audio/ogg',
            fileType: 'audio',
            hash: 'unsupported-current-audio',
            storagePath: '/unused',
            fileSize: 3,
          );
          await expectLater(
            OpenAIProtocol().buildRequest(
              history: [
                ChatMessage(role: 'user', content: '', attachments: [audio]),
              ],
            ),
            throwsFormatException,
          );
          expect(
            reads,
            1,
            reason:
                'actual attachment bytes are inspected to determine support',
          );
        } finally {
          AttachmentStorage.readFileBoundedOverrideForTesting = null;
        }
      },
    );

    test(
      'unsupported current image is rejected without reading its file',
      () async {
        var reads = 0;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (path, {required maxBytes}) async {
          reads++;
          return Uint8List.fromList([1, 2, 3]);
        };
        try {
          final image = Attachment(
            fileName: 'current.tiff',
            mimeType: 'image/tiff',
            fileType: 'image',
            hash: 'unsupported-current-image',
            storagePath: '/unused',
            fileSize: 3,
          );
          await expectLater(
            OpenAIProtocol().buildRequest(
              history: [
                ChatMessage(role: 'user', content: '', attachments: [image]),
              ],
            ),
            throwsFormatException,
          );
          expect(
            reads,
            1,
            reason:
                'actual attachment bytes are inspected to determine support',
          );
        } finally {
          AttachmentStorage.readFileBoundedOverrideForTesting = null;
        }
      },
    );

    test(
      'reuses the preloaded current image payload during assembly',
      () async {
        final png = img.encodePng(
          img.Image(width: 8, height: 8, numChannels: 3),
        );
        var reads = 0;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (path, {required maxBytes}) async {
          reads++;
          return png;
        };
        try {
          final image = Attachment(
            fileName: 'current.png',
            mimeType: 'image/png',
            fileType: 'image',
            hash: 'current-image-read-once',
            storagePath: '/unused',
            fileSize: png.length,
          );
          final request = await OpenAIProtocol().buildRequest(
            history: [
              ChatMessage(role: 'user', content: '', attachments: [image]),
            ],
          );
          expect(reads, 1);
          expect(
            ((request.messages.single['content'] as List).single
                as Map)['type'],
            'image_url',
          );
        } finally {
          AttachmentStorage.readFileBoundedOverrideForTesting = null;
        }
      },
    );

    test(
      'current image preloading stops when aggregate body capacity is spent',
      () async {
        final png = img.encodePng(
          img.Image(width: 8, height: 8, numChannels: 3),
        );
        var reads = 0;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (path, {required maxBytes}) async {
          reads++;
          return png;
        };
        try {
          Attachment image(String name) => Attachment(
                fileName: name,
                mimeType: 'image/png',
                fileType: 'image',
                hash: name,
                storagePath: '/unused',
                fileSize: png.length,
              );
          await expectLater(
            OpenAIProtocol().buildRequest(
              history: [
                ChatMessage(
                  role: 'user',
                  content: '',
                  attachments: [image('one.png'), image('two.png')],
                ),
              ],
              maxRequestBodyBytes: 550,
            ),
            throwsFormatException,
          );
          expect(reads, 1);
        } finally {
          AttachmentStorage.readFileBoundedOverrideForTesting = null;
        }
      },
    );

    test('reserves historical filenames with the file payload', () async {
      final oldName = 'old-${'n' * 120}.pdf';
      final oldFile = Attachment(
        fileName: oldName,
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'long-name-openai',
        storagePath: '/unused',
        fileSize: 50,
        base64Data: base64Encode(Uint8List(50)),
      );
      final currentText = 'x' * 650;
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [oldFile]),
          ChatMessage(role: 'user', content: currentText),
        ],
        maxRequestBodyBytes: 980,
      );
      final body = jsonEncode(request.messages);
      expect(body, contains(unavailableAttachmentPlaceholder(oldName)));
      expect(utf8.encode(body).length, lessThanOrEqualTo(980));
    });

    test('historical attachment cannot crowd out a previous tool result',
        () async {
      final oldFile = Attachment(
        fileName: 'old.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'old-file-with-tool-result',
        storagePath: '/unused',
        fileSize: 200,
        base64Data: base64Encode(Uint8List(200)),
      );
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [oldFile]),
          ChatMessage(
            role: 'assistant',
            content: '',
            toolCalls: [
              ToolCallData(
                id: 'tool-1',
                name: 'lookup',
                arguments: const {},
                status: ToolCallStatus.completed,
                result: 'r' * 500,
              ),
            ],
          ),
          ChatMessage(role: 'user', content: 'follow up'),
        ],
        maxRequestBodyBytes: 900,
      );
      final body = jsonEncode(request.messages);
      expect(body, contains(unavailableAttachmentPlaceholder('old.pdf')));
      expect(body, contains('r' * 500));
      expect(utf8.encode(body).length, lessThanOrEqualTo(900));
    });

    test('fixed request reservation uses the rendered truncated tool result',
        () async {
      final oldFile = Attachment(
        fileName: 'old.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'old-file-with-truncated-tool-result',
        storagePath: '/unused',
        fileSize: 200,
        base64Data: base64Encode(Uint8List(200)),
      );
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [oldFile]),
          ChatMessage(
            role: 'assistant',
            content: '',
            toolCalls: [
              ToolCallData(
                id: 'tool-1',
                name: 'lookup',
                arguments: const {},
                status: ToolCallStatus.completed,
                result: 'r' * 1000,
              ),
            ],
          ),
          ChatMessage(role: 'user', content: 'follow up'),
        ],
        maxRequestBodyBytes: 1500,
        toolOutputMaxChars: 20,
      );
      final body = jsonEncode(request.messages);
      expect(body, contains('"type":"file"'));
      expect(
        body,
        contains(kToolOutputTruncatedSuffix.replaceAll('\n', r'\n')),
      );
      expect(body, isNot(contains('r' * 1000)));
      expect(utf8.encode(body).length, lessThanOrEqualTo(1500));
    });

    test('fixed request reservation accounts for tool definitions', () async {
      final oldFile = Attachment(
        fileName: 'old.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'old-file-with-tool-definitions',
        storagePath: '/unused',
        fileSize: 100,
        base64Data: base64Encode(Uint8List(100)),
      );
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [oldFile]),
          ChatMessage(role: 'user', content: 'follow up'),
        ],
        maxRequestBodyBytes: 700,
        reservedAdditionalBodyBytes: 400,
      );
      final body = jsonEncode(request.messages);
      expect(body, contains(unavailableAttachmentPlaceholder('old.pdf')));
      expect(utf8.encode(body).length, lessThanOrEqualTo(700));
    });

    test(
      'preserves current text by replacing an older file when over budget',
      () async {
        final oldFile = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'old',
          storagePath: '/unused',
          fileSize: 100,
          base64Data: base64Encode(Uint8List(100)),
        );
        final currentText = 'x' * 650;
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [oldFile]),
            ChatMessage(role: 'user', content: currentText),
          ],
          maxRequestBodyBytes: 800,
        );
        final body = jsonEncode(request.messages);
        expect(body, contains(currentText));
        expect(body, contains(unavailableAttachmentPlaceholder('old.pdf')));
        expect(utf8.encode(body).length, lessThanOrEqualTo(800));
      },
    );
    test('enforces the aggregate OpenAI file input limit', () async {
      Attachment attachment(String name) => Attachment(
            fileName: name,
            mimeType: 'application/pdf',
            fileType: 'file',
            hash: name,
            storagePath: '/unused',
            fileSize: 6,
            base64Data: base64Encode(Uint8List(6)),
          );
      await expectLater(
        OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [attachment('a.pdf'), attachment('b.pdf')],
            ),
          ],
          maxFileInputBytes: 10,
        ),
        throwsFormatException,
      );
    });

    test(
      'does not charge omitted historical files to the file budget',
      () async {
        final oldFile = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/${'x' * 100}',
          fileType: 'file',
          hash: 'old',
          storagePath: '/unused',
          fileSize: 20,
          base64Data: base64Encode(Uint8List(20)),
        );
        final currentFile = Attachment(
          fileName: 'current.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'current',
          storagePath: '/unused',
          fileSize: 25,
          base64Data: base64Encode(Uint8List(25)),
        );
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [oldFile]),
            ChatMessage(role: 'assistant', content: 'Earlier'),
            ChatMessage(role: 'user', content: '', attachments: [currentFile]),
          ],
          maxRequestBodyBytes: 500,
          maxFileInputBytes: 50,
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().first['text'],
          contains('old.pdf'),
        );
        expect(
          (request.messages.last['content'] as List).cast<Map>().single['type'],
          'file',
        );
      },
    );

    test(
      'reserves aggregate file capacity for the current OpenAI turn',
      () async {
        Attachment file(String name, int size) => Attachment(
              fileName: name,
              mimeType: 'application/pdf',
              fileType: 'file',
              hash: name,
              storagePath: '/unused',
              fileSize: size,
              base64Data: base64Encode(Uint8List(size)),
            );
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [file('old.pdf', 49)],
            ),
            ChatMessage(role: 'assistant', content: 'Earlier'),
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [
                Attachment(
                  fileName: 'current.pdf',
                  mimeType: 'application/pdf',
                  fileType: 'file',
                  hash: 'current',
                  storagePath: '/unused',
                  fileSize: 0,
                  base64Data: base64Encode(Uint8List(2)),
                ),
              ],
            ),
          ],
          maxFileInputBytes: 50,
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().first['text'],
          contains('old.pdf'),
        );
        expect(
          (request.messages.last['content'] as List).cast<Map>().single['type'],
          'file',
        );
      },
    );

    test(
      'reserves request-body capacity for the current OpenAI attachment',
      () async {
        Attachment file(String name, int size) => Attachment(
              fileName: name,
              mimeType: 'application/pdf',
              fileType: 'file',
              hash: name,
              storagePath: '/unused',
              fileSize: size,
              base64Data: base64Encode(Uint8List(size)),
            );
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [file('old.pdf', 90)],
            ),
            ChatMessage(role: 'assistant', content: 'Earlier'),
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [file('current.pdf', 25)],
            ),
          ],
          maxRequestBodyBytes: 500,
          maxFileInputBytes: 200,
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().first['text'],
          contains('old.pdf'),
        );
        expect(
          (request.messages.last['content'] as List).cast<Map>().single['type'],
          'file',
        );
      },
    );

    test(
      'caps configured-endpoint text reads at the local memory budget',
      () async {
        addTearDown(
          () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
        );
        int? requestedMaxBytes;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (storagePath, {required maxBytes}) async {
          requestedMaxBytes = maxBytes;
          return Uint8List.fromList(utf8.encode('small text'));
        };
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [
                Attachment(
                  fileName: 'notes.txt',
                  mimeType: 'text/plain',
                  fileType: 'document',
                  hash: 'notes',
                  storagePath: '/unused',
                  fileSize: 1,
                ),
              ],
            ),
          ],
          maxRequestBodyBytes: 512 * 1000 * 1000,
        );
        expect(requestedMaxBytes, lessThanOrEqualTo(10 * 1024 * 1024));
        expect(
          (request.messages.single['content'] as List)
              .cast<Map>()
              .single['text'],
          contains('small text'),
        );
      },
    );

    test(
      'reserves JSON-escaped current text before historical attachments',
      () async {
        addTearDown(
          () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
        );
        const escapedText = 'quotes "" and slashes \\\\ plus newline\n';
        AttachmentStorage.readFileBoundedOverrideForTesting = (
          storagePath, {
          required maxBytes,
        }) async =>
            Uint8List.fromList(utf8.encode(escapedText));
        final oldFile = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'old-json-budget',
          storagePath: '/unused',
          fileSize: 24,
          base64Data: base64Encode(Uint8List(24)),
        );
        final currentText = Attachment(
          fileName: 'notes.txt',
          mimeType: 'text/plain',
          fileType: 'document',
          hash: 'current-json-budget',
          storagePath: '/unused',
          fileSize: 0,
        );
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [oldFile]),
            ChatMessage(role: 'assistant', content: 'Earlier'),
            ChatMessage(role: 'user', content: '', attachments: [currentText]),
          ],
          maxRequestBodyBytes: 370,
          maxFileInputBytes: 100,
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().first['text'],
          contains('old.pdf'),
        );
        expect(
          (request.messages.last['content'] as List).cast<Map>().single['text'],
          contains(escapedText),
        );
      },
    );

    test(
      'keeps follow-up usable when a historical attachment is missing',
      () async {
        addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);
        AttachmentStorage.readFileOverrideForTesting = (_) async => null;
        final missing = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: 'missing-old',
          storagePath: '/missing/old.pdf',
          fileSize: 100,
        );
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'Old turn',
              attachments: [missing],
            ),
            ChatMessage(role: 'assistant', content: 'Earlier answer'),
            ChatMessage(role: 'user', content: 'Follow-up'),
          ],
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().any(
                (part) =>
                    (part['text'] as String?)?.contains('old.pdf') == true,
              ),
          isTrue,
        );
        expect(request.messages.last['content'], 'Follow-up');
      },
    );

    test('still fails when the current OpenAI attachment is missing', () async {
      addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);
      AttachmentStorage.readFileOverrideForTesting = (_) async => null;
      final missing = Attachment(
        fileName: 'new.pdf',
        mimeType: 'application/pdf',
        fileType: 'document',
        hash: 'missing-new',
        storagePath: '/missing/new.pdf',
        fileSize: 100,
      );
      await expectLater(
        OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'Current',
              attachments: [missing],
            ),
          ],
        ),
        throwsFormatException,
      );
    });

    test('preserves interleaved text and attachment order', () async {
      final imageBytes = _imageFixtureBytes('image/png');
      final image = Attachment(
        id: 'ordered-image',
        fileName: 'image.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'ordered-image',
        storagePath: '/unused',
        fileSize: imageBytes.length,
        base64Data: base64Encode(imageBytes),
      );
      final request = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: 'beforeafter',
            attachments: [image],
            orderedParts: const [
              ChatMessagePart.text('before'),
              ChatMessagePart.attachment(
                attachmentId: 'ordered-image',
                attachmentName: 'image.png',
              ),
              ChatMessagePart.text('after'),
            ],
          ),
        ],
      );
      final parts = request.messages.single['content'] as List;
      expect(parts.map((part) => (part as Map)['type']), [
        'text',
        'image_url',
        'text',
      ]);
      expect((parts.first as Map)['text'], 'before');
      expect((parts.last as Map)['text'], 'after');
    });

    test(
      'omits assistant history images while retaining a text placeholder',
      () async {
        final attachment = Attachment(
          fileName: 'generated.png',
          mimeType: 'image/png',
          fileType: 'image',
          hash: 'assistant-image',
          storagePath: '/nonexistent',
          fileSize: 100,
        )..base64Data = 'cGhvdG8=';
        final req = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'assistant',
              content: 'Here is the image.',
              attachments: [attachment],
            ),
          ],
        );

        final content = req.messages.single['content'] as List;
        expect(
          content.where((part) => (part as Map)['type'] == 'image_url'),
          isEmpty,
        );
        expect(
          content.cast<Map>().any(
                (part) =>
                    part['type'] == 'text' &&
                    (part['text'] as String).contains('generated.png'),
              ),
          isTrue,
        );
      },
    );

    test('only emits image data URIs for supported image MIME types', () async {
      const supportedMimeTypes = {
        'image/png',
        'image/jpeg',
        'image/gif',
        'image/webp',
      };
      const unsupportedMimeTypes = {
        'image/bmp',
        'image/tiff',
        'image/avif',
        'image/unknown',
        'application/octet-stream',
      };
      final attachmentsFor = (Iterable<String> mimeTypes) => [
            for (final mimeType in mimeTypes)
              () {
                final payload = isSupportedImageAttachmentMimeType(mimeType)
                    ? _imageFixtureBytes(mimeType)
                    : Uint8List.fromList([0x01]);
                return Attachment(
                  fileName: '$mimeType.bin',
                  mimeType: mimeType,
                  fileType: 'image',
                  hash: mimeType,
                  storagePath: '/unused',
                  fileSize: payload.length,
                  base64Data: base64Encode(payload),
                );
              }(),
          ];

      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: 'Earlier',
            attachments: attachmentsFor(unsupportedMimeTypes),
          ),
          ChatMessage(role: 'assistant', content: 'Earlier answer'),
          ChatMessage(
            role: 'user',
            content: 'Inspect',
            attachments: attachmentsFor(supportedMimeTypes),
          ),
        ],
      );
      final historyParts = req.messages.first['content'] as List;
      final parts = req.messages.last['content'] as List;
      final imageParts = parts
          .where((part) => (part as Map)['type'] == 'image_url')
          .cast<Map>()
          .toList();
      final skippedParts = historyParts
          .where((part) => (part as Map)['type'] == 'text')
          .cast<Map>()
          .skip(1)
          .toList();

      expect(imageParts, hasLength(supportedMimeTypes.length));
      for (final mimeType in supportedMimeTypes) {
        expect(
          imageParts.any((part) {
            final url = (part['image_url'] as Map)['url'] as String;
            return url.startsWith('data:$mimeType;base64,');
          }),
          isTrue,
          reason: 'Supported MIME type should be preserved: $mimeType',
        );
      }
      expect(skippedParts, hasLength(unsupportedMimeTypes.length));
      for (final mimeType in unsupportedMimeTypes) {
        expect(
          skippedParts.any(
            (part) => (part['text'] as String).contains(mimeType),
          ),
          isTrue,
          reason: 'Unsupported MIME type should be explained: $mimeType',
        );
      }
    });

    test('前置 system 消息，历史逐条转换为 role/content', () async {
      final protocol = OpenAIProtocol();
      final req = await protocol.buildRequest(
        history: [
          ChatMessage(role: 'user', content: '你好'),
          ChatMessage(role: 'assistant', content: '你好！'),
        ],
        assistantPrompt: '你是一个助手',
      );
      expect(req.system, isNull);
      expect(req.messages, hasLength(3));
      expect(req.messages[0], {'role': 'system', 'content': '你是一个助手'});
      expect(req.messages[1], {'role': 'user', 'content': '你好'});
      expect(req.messages[2], {'role': 'assistant', 'content': '你好！'});
    });

    test('空提示词不产生 system 消息', () async {
      final req = await OpenAIProtocol().buildRequest(
        history: [ChatMessage(role: 'user', content: 'hi')],
        assistantPrompt: '   ',
      );
      expect(req.messages, hasLength(1));
    });

    test('不应用旧的通用附件大小限制', () async {
      final tmpRoot = Directory.systemTemp.createTempSync(
        'stroom_openai_raw_attachment_',
      );
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
      AppStorage.resetCache();
      final oversizedBytes = Uint8List(maxAttachmentBytes + 1);
      try {
        final storagePath = await AttachmentStorage.saveFile(
          'document.pdf',
          oversizedBytes,
        );
        final attachment = Attachment(
          fileName: 'document.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'oversized',
          storagePath: storagePath,
          fileSize: 1,
        );
        final req = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [attachment]),
          ],
        );
        final parts = req.messages.single['content'] as List;
        expect(parts.cast<Map>().single['type'], 'file');
      } finally {
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
        tmpRoot.deleteSync(recursive: true);
      }
    });

    test('不应用旧的通用附件大小限制到内联文档', () async {
      final oversizedBytes = Uint8List(maxAttachmentBytes + 1);
      final attachment = Attachment(
        fileName: 'inline.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'oversized-inline',
        storagePath: '/nonexistent',
        fileSize: 1,
      )..base64Data = base64Encode(oversizedBytes);
      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [attachment]),
        ],
      );
      final parts = req.messages.single['content'] as List;
      expect(parts.cast<Map>().single['type'], 'file');
    });

    test('超长损坏的内联缓存回退到可读的文档文件', () async {
      final tmpRoot = Directory.systemTemp.createTempSync(
        'stroom_openai_raw_attachment_fallback_',
      );
      final previousPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
      AppStorage.resetCache();
      try {
        final storagePath = await AttachmentStorage.saveFile(
          'cached.pdf',
          Uint8List.fromList(utf8.encode('persisted pdf bytes')),
        );
        final oversizedValidBase64Prefix =
            'A' * (4 * ((maxAttachmentBytes + 2) ~/ 3));
        final attachment = Attachment(
          fileName: 'cached.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'cached',
          storagePath: storagePath,
          fileSize: 1,
        )..base64Data = '$oversizedValidBase64Prefix!';
        final req = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [attachment]),
          ],
        );
        final parts = req.messages.single['content'] as List;
        final filePart = parts.cast<Map>().single;
        expect(filePart['type'], 'file');
        expect(
          (filePart['file'] as Map)['file_data'],
          'data:application/pdf;base64,${base64Encode(utf8.encode('persisted pdf bytes'))}',
        );
      } finally {
        PathProviderPlatform.instance = previousPathProvider;
        AppStorage.resetCache();
        tmpRoot.deleteSync(recursive: true);
      }
    });

    test('文档附件实际内容在限制内时仍作为文件块发送', () async {
      final attachment = Attachment(
        fileName: 'small.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'small',
        storagePath: '/nonexistent',
        fileSize: 1,
        base64Data: base64Encode(utf8.encode('pdf bytes')),
      );
      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [attachment]),
        ],
      );
      final parts = req.messages.single['content'] as List;
      expect(parts.cast<Map>().single['type'], 'file');
      expect(
        (parts.cast<Map>().single['file'] as Map)['file_data'],
        'data:application/pdf;base64,${base64Encode(utf8.encode('pdf bytes'))}',
      );
    });

    test('文档附件元数据过大但实际内容在限制内时仍发送', () async {
      final bytes = utf8.encode('pdf bytes');
      final attachment = Attachment(
        fileName: 'stale-size.pdf',
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'stale-size',
        storagePath: '/nonexistent',
        fileSize: maxAttachmentBytes + 1,
        base64Data: base64Encode(bytes),
      );
      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [attachment]),
        ],
      );
      final parts = req.messages.single['content'] as List;
      expect(parts.cast<Map>().single['type'], 'file');
      expect(
        (parts.cast<Map>().single['file'] as Map)['file_data'],
        'data:application/pdf;base64,${base64Encode(bytes)}',
      );
    });
  });

  group('AnthropicProtocol.buildRequest', () {
    test(
      'preserves current text by replacing an older document when over budget',
      () async {
        final oldFile = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'old',
          storagePath: '/unused',
          fileSize: 100,
          base64Data: base64Encode(Uint8List(100)),
        );
        final currentText = 'x' * 500;
        final request = await AnthropicProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [oldFile]),
            ChatMessage(role: 'user', content: currentText),
          ],
          maxRequestBodyBytes: 800,
        );
        final body = jsonEncode({'messages': request.messages});
        expect(body, contains(currentText));
        expect(body, contains(unavailableAttachmentPlaceholder('old.pdf')));
        expect(utf8.encode(body).length, lessThanOrEqualTo(680));
      },
    );
    test('reserves historical PDF titles with the document payload', () async {
      final oldName = 'old-${'n' * 120}.pdf';
      final oldFile = Attachment(
        fileName: oldName,
        mimeType: 'application/pdf',
        fileType: 'file',
        hash: 'long-name-anthropic',
        storagePath: '/unused',
        fileSize: 50,
        base64Data: base64Encode(Uint8List(50)),
      );
      final request = await AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [oldFile]),
          ChatMessage(role: 'user', content: 'x' * 650),
        ],
        maxRequestBodyBytes: 979,
      );
      final body = jsonEncode({'messages': request.messages});
      expect(body, contains(unavailableAttachmentPlaceholder(oldName)));
      expect(utf8.encode(body).length, lessThanOrEqualTo(979));
    });

    test(
      'unsupported historical binaries do not crowd out a historical PDF',
      () async {
        Attachment binary(String name, int size) => Attachment(
              fileName: name,
              mimeType: 'application/octet-stream',
              fileType: 'file',
              hash: name,
              storagePath: '/unused',
              fileSize: size,
              base64Data: base64Encode(Uint8List(size)),
            );
        final request = await AnthropicProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [binary('old.docx', 120)],
            ),
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [binary('old.pdf', 30)],
            ),
            ChatMessage(role: 'user', content: 'continue'),
          ],
          maxRequestBodyBytes: 350,
        );
        final body = jsonEncode(request.messages);
        expect(body, contains(unavailableAttachmentPlaceholder('old.docx')));
        expect(body, contains('old.pdf'));
        expect(body, contains('"type":"document"'));
      },
    );

    test(
      'reserves request-body capacity for the current Anthropic attachment',
      () async {
        Attachment file(String name, int size) => Attachment(
              fileName: name,
              mimeType: 'application/pdf',
              fileType: 'document',
              hash: name,
              storagePath: '/unused',
              fileSize: size,
              base64Data: base64Encode(Uint8List(size)),
            );
        final request = await const AnthropicProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [file('old.pdf', 90)],
            ),
            ChatMessage(role: 'assistant', content: 'Earlier'),
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [file('current.pdf', 25)],
            ),
          ],
          maxRequestBodyBytes: 500,
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().first['text'],
          contains('old.pdf'),
        );
        expect(
          (request.messages.last['content'] as List).cast<Map>().single['type'],
          'document',
        );
      },
    );

    test(
      'keeps follow-up usable when a historical attachment is missing',
      () async {
        addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);
        AttachmentStorage.readFileOverrideForTesting = (_) async => null;
        final missing = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: 'missing-old-anthropic',
          storagePath: '/missing/old.pdf',
          fileSize: 100,
        );
        final request = await const AnthropicProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'Old turn',
              attachments: [missing],
            ),
            ChatMessage(role: 'assistant', content: 'Earlier answer'),
            ChatMessage(role: 'user', content: 'Follow-up'),
          ],
        );
        expect(
          (request.messages.first['content'] as List).cast<Map>().any(
                (part) =>
                    (part['text'] as String?)?.contains('old.pdf') == true,
              ),
          isTrue,
        );
        expect(request.messages.last['content'], 'Follow-up');
      },
    );

    test(
      'still fails when the current Anthropic attachment is missing',
      () async {
        addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);
        AttachmentStorage.readFileOverrideForTesting = (_) async => null;
        final missing = Attachment(
          fileName: 'new.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: 'missing-new-anthropic',
          storagePath: '/missing/new.pdf',
          fileSize: 100,
        );
        await expectLater(
          const AnthropicProtocol().buildRequest(
            history: [
              ChatMessage(
                role: 'user',
                content: 'Current',
                attachments: [missing],
              ),
            ],
          ),
          throwsFormatException,
        );
      },
    );

    test('system 走顶层字段，历史保持 role/content 字符串', () async {
      final req = await AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '你好'),
          ChatMessage(role: 'assistant', content: '你好！'),
        ],
        assistantPrompt: '你是一个助手',
      );
      expect(req.system, '你是一个助手');
      expect(req.messages, hasLength(2));
      expect(req.messages[0], {'role': 'user', 'content': '你好'});
      expect(req.messages[1], {'role': 'assistant', 'content': '你好！'});
    });

    test('无提示词时 system 为 null', () async {
      final req = await AnthropicProtocol().buildRequest(
        history: [ChatMessage(role: 'user', content: 'hi')],
        assistantPrompt: null,
      );
      expect(req.system, isNull);
    });

    test('图片附件转换为官方 image base64 块', () async {
      final imageBytes = _imageFixtureBytes('image/png');
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: '/nonexistent',
        fileSize: imageBytes.length,
        base64Data: base64Encode(imageBytes),
      );
      final req = await AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '看图', attachments: [att]),
        ],
      );
      final content = req.messages[0]['content'] as List;
      expect(content, hasLength(2));
      expect(content[0], {'type': 'text', 'text': '看图'});
      expect(content[1], {
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': 'image/png',
          'data': base64Encode(imageBytes),
        },
      });
    });

    test('assistant 历史图片作为文本上下文保留而不生成 image 块', () async {
      final att = Attachment(
        fileName: 'generated.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'assistant-image',
        storagePath: '/nonexistent',
        fileSize: 100,
      )..base64Data = 'cGhvdG8=';
      final req = await AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'assistant',
            content: 'Here is the image.',
            attachments: [att],
          ),
        ],
      );

      final content = req.messages.single['content'] as List;
      expect(content, hasLength(2));
      expect(content.first, {'type': 'text', 'text': 'Here is the image.'});
      expect(content.last, {'type': 'text', 'text': contains('generated.png')});
      expect(
        content.where((part) => (part as Map)['type'] == 'image'),
        isEmpty,
      );
    });

    test(
      'Anthropic unsupported current audio attachment reports an error',
      () async {
        final audio = Attachment(
          fileName: 'a.mp3',
          mimeType: 'audio/mpeg',
          fileType: 'audio',
          hash: 'h',
          storagePath: '/nonexistent',
          fileSize: 100,
        )..base64Data = 'YXVkaW8=';
        await expectLater(
          AnthropicProtocol().buildRequest(
            history: [
              ChatMessage(role: 'user', content: '', attachments: [audio]),
            ],
          ),
          throwsFormatException,
        );
      },
    );
  });

  group('toolDefsToJson', () {
    const def = ToolDefinition(
      name: 'get_weather',
      description: '获取天气',
      parameters: {
        'type': 'object',
        'properties': {
          'city': {'type': 'string'},
        },
      },
    );

    test('OpenAI 协议保持 function 包装格式', () {
      final json = OpenAIProtocol().toolDefsToJson([def]);
      expect(json, [
        {
          'type': 'function',
          'function': {
            'name': 'get_weather',
            'description': '获取天气',
            'parameters': {
              'type': 'object',
              'properties': {
                'city': {'type': 'string'},
              },
            },
          },
        },
      ]);
    });

    test('Anthropic 协议使用 name/description/input_schema', () {
      final json = AnthropicProtocol().toolDefsToJson([def]);
      expect(json, [
        {
          'name': 'get_weather',
          'description': '获取天气',
          'input_schema': {
            'type': 'object',
            'properties': {
              'city': {'type': 'string'},
            },
          },
        },
      ]);
    });

    test('Anthropic 协议空 description 有兜底', () {
      final json = AnthropicProtocol().toolDefsToJson([
        const ToolDefinition(name: 't', description: '', parameters: {}),
      ]);
      expect((json[0] as Map)['description'], 'Tool');
    });
  });

  group('buildAssistantChainMessage', () {
    const calls = [
      NeutralToolCall(
        id: 'call_1',
        name: 'get_weather',
        argumentsJson: '{"city":"Hangzhou"}',
      ),
    ];

    test(
      'OpenAI：单条 assistant 消息含 tool_calls + content + reasoning_content',
      () {
        final msgs = OpenAIProtocol().buildAssistantChainMessage(
          content: '我来查一下',
          toolCalls: calls,
          roundReasoning: '思考中',
        );
        expect(msgs, hasLength(1));
        final m = msgs[0];
        expect(m['role'], 'assistant');
        expect(m['content'], '我来查一下');
        expect(m['reasoning_content'], '思考中');
        final tcs = m['tool_calls'] as List;
        expect(tcs, hasLength(1));
        expect((tcs[0] as Map)['function'], {
          'name': 'get_weather',
          'arguments': '{"city":"Hangzhou"}',
        });
      },
    );

    test('Anthropic：无签名时省略 thinking 块（官方要求签名才可续接）', () {
      final msgs = AnthropicProtocol().buildAssistantChainMessage(
        content: '我来查一下',
        toolCalls: calls,
        roundReasoning: '思考中',
        thinkingSignature: null,
      );
      final blocks = (msgs[0]['content'] as List).cast<Map>();
      expect(blocks, hasLength(2)); // text + tool_use，无 thinking
      expect(blocks[0]['type'], 'text');
      expect(blocks[1]['type'], 'tool_use');
      expect(blocks[1]['id'], 'call_1');
      expect(blocks[1]['name'], 'get_weather');
      expect(blocks[1]['input'], {'city': 'Hangzhou'});
    });

    test('Anthropic：有签名时产出 thinking 块', () {
      final msgs = AnthropicProtocol().buildAssistantChainMessage(
        content: '',
        toolCalls: calls,
        roundReasoning: '思考中',
        thinkingSignature: 'sig123',
      );
      final blocks = (msgs[0]['content'] as List).cast<Map>();
      expect(blocks, hasLength(2));
      expect(blocks[0]['type'], 'thinking');
      expect(blocks[0]['thinking'], '思考中');
      expect(blocks[0]['signature'], 'sig123');
      expect(blocks[1]['type'], 'tool_use');
    });

    test('Anthropic：空文本空推理时只有 tool_use 块（content 数组非空）', () {
      final msgs = AnthropicProtocol().buildAssistantChainMessage(
        content: '',
        toolCalls: calls,
      );
      final blocks = (msgs[0]['content'] as List).cast<Map>();
      expect(blocks, hasLength(1));
      expect(blocks[0]['type'], 'tool_use');
    });
  });

  group('buildToolResultMessages', () {
    const results = [ToolCallResult(toolCallId: 'call_1', result: '24°C')];

    test('OpenAI：N 条 tool 角色消息，紧跟在 assistant 后', () {
      final msgs = OpenAIProtocol().buildToolResultMessages(results);
      expect(msgs, hasLength(1));
      expect(msgs[0], {
        'role': 'tool',
        'tool_call_id': 'call_1',
        'content': '24°C',
      });
    });

    test('Anthropic：单条 user 消息含全部 tool_result 块（配对完整）', () {
      final msgs = AnthropicProtocol().buildToolResultMessages([
        ...results,
        const ToolCallResult(toolCallId: 'call_2', result: '下雨'),
      ]);
      expect(msgs, hasLength(1));
      expect(msgs[0]['role'], 'user');
      final blocks = (msgs[0]['content'] as List).cast<Map>();
      expect(blocks, hasLength(2));
      expect(blocks[0], {
        'type': 'tool_result',
        'tool_use_id': 'call_1',
        'content': '24°C',
      });
      expect(blocks[1]['tool_use_id'], 'call_2');
    });

    test('toolOutputMaxChars 参数控制实时工具循环的渲染截断', () {
      final big = ToolCallResult(toolCallId: 'call_big', result: 'x' * 6000);
      // OpenAI：截断至 1000 字符 + 后缀
      final openAi = OpenAIProtocol().buildToolResultMessages([
        big,
      ], toolOutputMaxChars: 1000);
      final openAiContent = openAi.single['content'] as String;
      expect(openAiContent, startsWith('x' * 1000));
      expect(openAiContent, contains('[已截断]'));
      // Anthropic：同样受参数控制
      final anthropic = AnthropicProtocol().buildToolResultMessages([
        big,
      ], toolOutputMaxChars: 1000);
      final blocks = (anthropic.single['content'] as List).cast<Map>();
      final blockContent = blocks.single['content'] as String;
      expect(blockContent, startsWith('x' * 1000));
      expect(blockContent, contains('[已截断]'));
    });

    test('toolOutputMaxChars<=0 关闭截断：完整发送', () {
      final big = ToolCallResult(toolCallId: 'call_big', result: 'x' * 6000);
      final msgs = OpenAIProtocol().buildToolResultMessages([
        big,
      ], toolOutputMaxChars: 0);
      expect(msgs.single['content'], 'x' * 6000);
    });
  });

  group('truncateToolOutput / truncateByChars（字符数语义）', () {
    test('默认上限 5000 字符：超长截断 + 后缀，短文本原样', () {
      expect(truncateToolOutput('short'), 'short');
      expect(truncateToolOutput('x' * 5000), 'x' * 5000, reason: '恰好等于上限不截断');
      final truncated = truncateToolOutput('x' * 5001);
      final expected = '${'x' * 5000}$kToolOutputTruncatedSuffix';
      expect(truncated, expected);
    });
    test('按字符而非字节计：4000 个中文字符（12000 字节）在 5000 字符内不截断', () {
      final r = truncateToolOutput('中' * 4000);
      expect(r, '中' * 4000, reason: 'CJK 按字符计数：4000 个字符低于 5000 字符上限');
    });

    test('CJK 超长按字符截断，不劈代理对/多字节字符', () {
      final r = truncateToolOutput('中' * 6000, maxChars: 1000);
      expect(r, startsWith('中' * 1000));
      expect(r, contains('[已截断]'));
      // 截断后内容全部是可解码的完整字符
      expect(utf8.decode(utf8.encode(r)), r);
    });

    test('代理对（emoji）不被劈开', () {
      // 😀 为 U+1F600（代理对，String.length==2）：截断边界必须
      // 落在完整字符上。
      final text = 'a😀b😀c😀';
      final r = truncateToolOutput(text, maxChars: 3);
      expect(r, 'a😀b$kToolOutputTruncatedSuffix');
      expect(r, isNot(contains('\uFFFD')));
    });

    test('maxChars<=0 关闭截断：完整返回', () {
      expect(truncateToolOutput('x' * 6000, maxChars: 0), 'x' * 6000);
      expect(truncateToolOutput('x' * 6000, maxChars: -1), 'x' * 6000);
    });
  });

  group('normalizeToolCall', () {
    test('OpenAI 形状', () {
      final n = normalizeToolCall({
        'id': 'call_1',
        'type': 'function',
        'function': {'name': 'get_weather', 'arguments': '{"city":"HZ"}'},
      });
      expect(n.id, 'call_1');
      expect(n.name, 'get_weather');
      expect(n.argumentsJson, '{"city":"HZ"}');
    });

    test('Anthropic 形状（input 为 map）', () {
      final n = normalizeToolCall({
        'id': 'toolu_1',
        'name': 'get_weather',
        'input': {'city': 'HZ'},
      });
      expect(n.id, 'toolu_1');
      expect(n.name, 'get_weather');
      expect(n.argumentsJson, '{"city":"HZ"}');
    });

    test('Anthropic 形状（input 缺失时兜底 {}）', () {
      final n = normalizeToolCall({'id': 'toolu_2', 'name': 't'});
      expect(n.argumentsJson, '{}');
    });
  });

  group('effectiveEndpointType', () {
    test('模型覆盖优先于供应商', () {
      expect(effectiveEndpointType('anthropic', 'openai'), 'anthropic');
      expect(effectiveEndpointType('openai', 'anthropic'), 'openai');
    });

    test('模型未设置时用供应商', () {
      expect(effectiveEndpointType(null, 'anthropic'), 'anthropic');
    });

    test('都未设置时默认 openai（旧数据迁移路径）', () {
      expect(effectiveEndpointType(null, null), 'openai');
    });
  });

  group('历史工具链重建（跨轮次保留工具调用与结果）', () {
    ChatMessage assistantWithTools(
      List<ToolCallData> tools, {
      String content = '查了一下',
    }) {
      return ChatMessage(role: 'assistant', content: content, toolCalls: tools);
    }

    test('OpenAI：assistant(tool_calls) 紧跟 tool 结果消息', () async {
      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '查天气'),
          assistantWithTools([
            const ToolCallData(
              id: 'call_1',
              name: 'get_weather',
              arguments: {'city': 'HZ'},
              status: ToolCallStatus.completed,
              result: '24°C',
            ),
            const ToolCallData(
              id: 'call_2',
              name: 'get_time',
              arguments: {'city': 'HZ'},
              status: ToolCallStatus.completed,
              result: '12:00',
            ),
          ]),
          ChatMessage(role: 'user', content: '谢谢'),
        ],
      );

      expect(req.messages, hasLength(5));
      final assistant = req.messages[1];
      expect(assistant['role'], 'assistant');
      expect(assistant['content'], '查了一下');
      final tcs = (assistant['tool_calls'] as List).cast<Map>();
      expect(tcs, hasLength(2));
      expect(tcs[0]['id'], 'call_1');
      expect((tcs[0]['function'] as Map)['name'], 'get_weather');
      expect((tcs[0]['function'] as Map)['arguments'], '{"city":"HZ"}');
      // tool 消息紧跟 assistant
      expect(req.messages[2], {
        'role': 'tool',
        'tool_call_id': 'call_1',
        'content': '24°C',
      });
      expect(req.messages[3], {
        'role': 'tool',
        'tool_call_id': 'call_2',
        'content': '12:00',
      });
      expect(req.messages[4]['role'], 'user');
    });

    test('Anthropic：assistant(tool_use 块) + user(tool_result 块) 配对', () async {
      final req = await AnthropicProtocol().buildRequest(
        history: [
          assistantWithTools([
            const ToolCallData(
              id: 'toolu_1',
              name: 'get_weather',
              arguments: {'city': 'HZ'},
              status: ToolCallStatus.completed,
              result: '24°C',
            ),
          ]),
        ],
      );

      expect(req.messages, hasLength(2));
      final assistant = req.messages[0];
      expect(assistant['role'], 'assistant');
      final blocks = (assistant['content'] as List).cast<Map>();
      expect(blocks, hasLength(2)); // text + tool_use
      expect(blocks[0]['type'], 'text');
      expect(blocks[1], {
        'type': 'tool_use',
        'id': 'toolu_1',
        'name': 'get_weather',
        'input': {'city': 'HZ'},
      });
      // tool_result 在独立 user 消息
      final resultMsg = req.messages[1];
      expect(resultMsg['role'], 'user');
      final resultBlocks = (resultMsg['content'] as List).cast<Map>();
      expect(resultBlocks, hasLength(1));
      expect(resultBlocks[0], {
        'type': 'tool_result',
        'tool_use_id': 'toolu_1',
        'content': '24°C',
      });
    });

    test('未完成/结果缺失的工具用中断占位（配对完整性）', () async {
      final req = await OpenAIProtocol().buildRequest(
        history: [
          assistantWithTools([
            const ToolCallData(
              id: 'call_x',
              name: 'slow_tool',
              arguments: {},
              status: ToolCallStatus.running,
            ),
          ]),
        ],
      );
      expect(req.messages[1]['content'], kInterruptedToolResultPlaceholder);
    });

    test('已压缩的工具结果用占位符（prune 语义，体积最小）', () async {
      final req = await AnthropicProtocol().buildRequest(
        history: [
          assistantWithTools([
            ToolCallData(
              id: 'toolu_c',
              name: 'web_search',
              arguments: const {},
              status: ToolCallStatus.completed,
              result: kCompactedToolResultPlaceholder,
              compactedAt: DateTime(2026),
            ),
          ]),
        ],
      );
      final blocks =
          ((req.messages[1]['content'] as List).first as Map)['content'];
      expect(blocks, kCompactedToolResultPlaceholder);
    });

    test('历史重建受 toolOutputMaxChars 控制（与实时循环同上限）', () async {
      final req = await OpenAIProtocol().buildRequest(
        history: [
          assistantWithTools([
            ToolCallData(
              id: 'call_big',
              name: 'web_search',
              arguments: const {},
              status: ToolCallStatus.completed,
              result: 'x' * 6000,
            ),
          ]),
        ],
        toolOutputMaxChars: 1000,
      );
      final content = req.messages[1]['content'] as String;
      expect(content, startsWith('x' * 1000));
      expect(content, contains('[已截断]'));
    });

    test('历史重建 toolOutputMaxChars<=0：完整发送存储结果', () async {
      final req = await OpenAIProtocol().buildRequest(
        history: [
          assistantWithTools([
            ToolCallData(
              id: 'call_big',
              name: 'web_search',
              arguments: const {},
              status: ToolCallStatus.completed,
              result: 'x' * 6000,
            ),
          ]),
        ],
        toolOutputMaxChars: 0,
      );
      expect(req.messages[1]['content'], 'x' * 6000);
    });

    test('Anthropic 历史重建同样受 toolOutputMaxChars 控制', () async {
      final req = await AnthropicProtocol().buildRequest(
        history: [
          assistantWithTools([
            ToolCallData(
              id: 'toolu_big',
              name: 'web_search',
              arguments: const {},
              status: ToolCallStatus.completed,
              result: 'x' * 6000,
            ),
          ]),
        ],
        toolOutputMaxChars: 1000,
      );
      final blocks = ((req.messages[1]['content'] as List).first as Map);
      final content = blocks['content'] as String;
      expect(content, startsWith('x' * 1000));
      expect(content, contains('[已截断]'));
    });

    test('附件与工具链并存（content parts + tool_calls）', () async {
      final att = Attachment(
        fileName: 'p.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: '/nonexistent',
        fileSize: 100,
      )..base64Data = 'cGhvdG8=';
      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'assistant',
            content: '看图',
            attachments: [att],
            toolCalls: [
              const ToolCallData(
                id: 'call_1',
                name: 't',
                arguments: {},
                status: ToolCallStatus.completed,
                result: 'ok',
              ),
            ],
          ),
        ],
      );
      final assistant = req.messages[0];
      final parts = (assistant['content'] as List).cast<Map>();
      expect(parts, hasLength(2)); // text + image
      expect(assistant['tool_calls'], hasLength(1));
      expect(req.messages[1]['role'], 'tool');
    });

    test('OpenAI 重建时保留 reasoning_content（DeepSeek 兼容）', () async {
      final req = await OpenAIProtocol().buildRequest(
        history: [
          assistantWithTools([
            const ToolCallData(
              id: 'call_1',
              name: 't',
              arguments: {},
              status: ToolCallStatus.completed,
              result: 'ok',
            ),
          ], content: '回答')
              .copyWith(reasoningContent: '思考过程'),
        ],
      );
      expect(req.messages[0]['reasoning_content'], '思考过程');
    });
  });

  group('createChatProtocol', () {
    test('按端点类型返回对应协议', () {
      expect(createChatProtocol('anthropic'), isA<AnthropicProtocol>());
      expect(createChatProtocol('openai'), isA<OpenAIProtocol>());
      expect(createChatProtocol('unknown'), isA<OpenAIProtocol>());
    });
  });

  // ═════════════════════════════════════════════════════════════════════
  // readAttachmentBase64 —— 超限图片自动压缩（用户已选择就必须发送）
  // ═════════════════════════════════════════════════════════════════════
  group('readAttachmentBase64 bounded non-image reads', () {
    test('bounds image source reads before compression', () async {
      addTearDown(
        () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
      );
      int? requestedMaxBytes;
      AttachmentStorage.readFileBoundedOverrideForTesting =
          (storagePath, {required maxBytes}) async {
        requestedMaxBytes = maxBytes;
        throw AttachmentTooLargeException(maxBytes!);
      };
      final attachment = Attachment(
        fileName: 'huge.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'huge-image',
        storagePath: '/large/huge.png',
        fileSize: 0,
      );

      final outcome = await readAttachmentBase64(
        attachment,
        maxAllowedBytes: 20,
      );

      expect(requestedMaxBytes, maxUnconfiguredAttachmentBytes);
      expect(outcome.status, AttachmentReadStatus.tooLarge);
    });

    test(
      'caps known-provider non-image reads at the local source limit',
      () async {
        addTearDown(
          () => AttachmentStorage.readFileBoundedOverrideForTesting = null,
        );
        int? requestedMaxBytes;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (storagePath, {required maxBytes}) async {
          requestedMaxBytes = maxBytes;
          return Uint8List.fromList([0xff, 0xfb, 0x90, 0x64]);
        };
        final audio = Attachment(
          fileName: 'long-audio.wav',
          mimeType: 'audio/wav',
          fileType: 'audio',
          hash: 'large-audio',
          storagePath: '/large/audio.wav',
          fileSize: 512 * 1000 * 1000,
        );
        final outcome = await readAttachmentBase64(
          audio,
          maxAllowedBytes: 512 * 1000 * 1000,
        );
        expect(outcome.status, AttachmentReadStatus.ok);
        expect(requestedMaxBytes, maxAttachmentSourceBytes);
      },
    );

    test(
      'stale oversized metadata allows a small persisted document',
      () async {
        final tmpRoot = Directory.systemTemp.createTempSync(
          'stroom_openai_stale_attachment_',
        );
        final previousPathProvider = PathProviderPlatform.instance;
        PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
        AppStorage.resetCache();
        try {
          final bytes = Uint8List.fromList([1, 2, 3]);
          final storagePath = await AttachmentStorage.saveFile(
            'stale.pdf',
            bytes,
          );
          final att = Attachment(
            fileName: 'stale.pdf',
            mimeType: 'application/pdf',
            fileType: 'document',
            hash: 'stale-hash',
            storagePath: storagePath,
            fileSize: maxAttachmentBytes + 1,
          );

          final outcome = await readAttachmentBase64(
            att,
            maxAllowedBytes: maxAttachmentBytes,
          );

          expect(outcome.status, AttachmentReadStatus.ok);
          expect(base64Decode(outcome.base64!), bytes);
        } finally {
          PathProviderPlatform.instance = previousPathProvider;
          AppStorage.resetCache();
          tmpRoot.deleteSync(recursive: true);
        }
      },
    );

    test(
      'actual oversized persisted bytes use the bounded read result',
      () async {
        int? requestedMaxBytes;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (storagePath, {required maxBytes}) async {
          requestedMaxBytes = maxBytes;
          throw AttachmentTooLargeException(maxBytes!);
        };
        try {
          final att = Attachment(
            fileName: 'oversized.mp4',
            mimeType: 'video/mp4',
            fileType: 'video',
            hash: 'oversized-hash',
            storagePath: 'attachments/oversized.mp4',
            fileSize: 0,
          );

          final outcome = await readAttachmentBase64(
            att,
            maxAllowedBytes: maxAttachmentBytes,
          );

          expect(requestedMaxBytes, maxAttachmentBytes);
          expect(outcome.status, AttachmentReadStatus.tooLarge);
          expect(outcome.base64, isNull);
        } finally {
          AttachmentStorage.readFileBoundedOverrideForTesting = null;
        }
      },
    );
  });

  group('readAttachmentBase64 图片超限自动压缩', () {
    /// 照片风格大 PNG 夹具（约 3.6MB），全组共享只生成一次。
    late Uint8List bigPng;

    setUpAll(() {
      final rng = Random(7);
      final im = img.Image(width: 1600, height: 1200, numChannels: 3);
      for (final p in im) {
        final dx = p.x - 800;
        final dy = p.y - 600;
        final d = (dx * dx + dy * dy) / (1600 * 1200);
        p
          ..r = (128 + 50 * (d % 1) + rng.nextInt(18)).round().clamp(0, 255)
          ..g = (100 + 80 * (p.x / 1600) + rng.nextInt(18)).round().clamp(
                0,
                255,
              )
          ..b = (150 + 60 * (p.y / 1200) + rng.nextInt(18)).round().clamp(
                0,
                255,
              );
      }
      bigPng = img.encodePng(im, level: 6);
    });

    test('超限图片压缩后返回 ok，且带格式覆盖（PNG→JPEG）', () async {
      expect(
        bigPng.length,
        greaterThan(2 * 1024 * 1024),
        reason: '夹具 PNG 应显著大于测试上限',
      );
      const maxBytes = 1024 * 1024;
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: 'attachments/h_photo.png',
        fileSize: bigPng.length,
      )..base64Data = base64Encode(bigPng);

      final outcome = await readAttachmentBase64(att, maxBytes: maxBytes);

      expect(outcome.status, AttachmentReadStatus.ok);
      expect(outcome.base64, isNotNull);
      final payload = base64Decode(outcome.base64!);
      expect(payload.length, lessThan(maxBytes));
      expect(payload.length, lessThan(bigPng.length));
      // PNG 无损重编码无法达标 → 降级 JPEG，必须告知协议层格式已变
      expect(outcome.mimeType, 'image/jpeg');
      expect(img.decodeImage(payload), isNotNull);
    });

    test(
      'current image reserves compressed payload size so history remains',
      () async {
        final oldFile = Attachment(
          fileName: 'old.pdf',
          mimeType: 'application/pdf',
          fileType: 'file',
          hash: 'old-image-budget',
          storagePath: '/unused',
          fileSize: 10 * 1000,
          base64Data: base64Encode(Uint8List(10 * 1000)),
        );
        final currentImage = Attachment(
          fileName: 'current.tiff',
          mimeType: 'image/tiff',
          fileType: 'image',
          hash: 'current-image-budget',
          storagePath: '/unused',
          fileSize: bigPng.length,
          base64Data: base64Encode(bigPng),
        );
        final request = await OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [oldFile]),
            ChatMessage(role: 'assistant', content: 'Earlier'),
            ChatMessage(role: 'user', content: '', attachments: [currentImage]),
          ],
          maxRequestBodyBytes: 4 * 1000 * 1000,
          maxFileInputBytes: 50 * 1000 * 1000,
        );
        expect(
          (request.messages.first['content'] as List)
              .cast<Map>()
              .single['type'],
          'file',
        );
        expect(
          (request.messages.last['content'] as List).cast<Map>().single['type'],
          'image_url',
        );
        expect(
          currentImage.base64Data!.length,
          base64Encode(bigPng).length,
          reason: 'directory-backed attachment bytes stay out of draft state',
        );
      },
    );

    test('未超限图片原样返回（字节不变，格式按魔数检测）', () async {
      final tinyPng = img.encodePng(
        img.Image(width: 8, height: 8, numChannels: 3),
      );
      final b64 = base64Encode(tinyPng);
      final att = Attachment(
        fileName: 'small.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: 'attachments/h_small.png',
        fileSize: tinyPng.length,
      )..base64Data = b64;

      final outcome = await readAttachmentBase64(att);

      expect(outcome.status, AttachmentReadStatus.ok);
      expect(outcome.base64, b64, reason: '阈值以内的图片字节必须原样保留');
      expect(outcome.mimeType, 'image/png', reason: '载荷格式按魔数检测（与声明一致时结果相同）');
    });
    test('actual oversized cached non-image bytes return tooLarge', () async {
      final fakeAudio = Uint8List(11 * 1024 * 1024)
        ..setRange(0, 4, [0xff, 0xfb, 0x90, 0x64]);
      final att = Attachment(
        fileName: 'big.wav',
        mimeType: 'audio/wav',
        fileType: 'audio',
        hash: 'h',
        storagePath: 'attachments/h_big.wav',
        fileSize: 0,
      )..base64Data = base64Encode(fakeAudio);

      final outcome = await readAttachmentBase64(
        att,
        maxAllowedBytes: maxAttachmentBytes,
      );

      expect(outcome.status, AttachmentReadStatus.tooLarge);
      expect(outcome.base64, isNull);
    });

    test('超限但无法解码的图片返回 unreadable，不发送垃圾载荷', () async {
      // 可解码但压缩无收益的图片才"必须发送"；无法解码（如 HEIC/损坏
      // 文件）的图片即使发送 API 也无法读取 → 保持跳过占位。
      final garbage = Uint8List.fromList(List.filled(11 * 1024 * 1024, 0xAB));
      final att = Attachment(
        fileName: 'broken.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: 'attachments/h_broken.png',
        fileSize: garbage.length,
      )..base64Data = base64Encode(garbage);

      final outcome = await readAttachmentBase64(
        att,
        maxAllowedBytes: maxAttachmentBytes,
      );

      expect(outcome.status, AttachmentReadStatus.unreadable);
      expect(outcome.base64, isNull);
    });

    test('2~10MB 之间的图片在默认通用阈值下也会被压缩（所有图片都压缩）', () async {
      // 回归：旧行为只压缩 >10MB 的图片，3.6MB 的照片原样 base64
      // （约 4.8MB）发送，多张图 + 多轮历史重发很容易顶爆
      // Anthropic 32MB / Gemini 20MB 的请求体上限。
      // 现在默认阈值 2MB：3.6MB 的图压缩到 2MB 以内。
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: 'attachments/h_photo.png',
        fileSize: bigPng.length,
      )..base64Data = base64Encode(bigPng);

      final outcome = await readAttachmentBase64(att); // 默认 maxBytes=2MB

      expect(outcome.status, AttachmentReadStatus.ok);
      expect(outcome.base64, isNotNull);
      final payload = base64Decode(outcome.base64!);
      expect(
        payload.length,
        lessThanOrEqualTo(2 * 1024 * 1024),
        reason: '超过通用阈值的图片必须压缩到阈值以内',
      );
      expect(payload.length, lessThan(bigPng.length));
      expect(outcome.mimeType, 'image/jpeg');
      expect(img.decodeImage(payload), isNotNull);
    });

    test('低于 2MB 通用阈值的图片原样保留（真正无损，零开销）', () async {
      final rng = Random(21);
      final im = img.Image(width: 1024, height: 768, numChannels: 3);
      for (final p in im) {
        final dx = p.x - 512;
        final dy = p.y - 384;
        final d = (dx * dx + dy * dy) / (1024 * 768);
        p
          ..r = (128 + 50 * (d % 1) + rng.nextInt(14)).round().clamp(0, 255)
          ..g = (100 + 80 * (p.x / 1024) + rng.nextInt(14)).round().clamp(
                0,
                255,
              )
          ..b = (150 + 60 * (p.y / 768) + rng.nextInt(14)).round().clamp(
                0,
                255,
              );
      }
      final midPng = img.encodePng(im, level: 6);
      expect(midPng.length, lessThan(2 * 1024 * 1024));
      expect(
        midPng.length,
        greaterThan(512 * 1024),
        reason: '夹具应处于 0.5~2MB 之间才有区分度',
      );
      final b64 = base64Encode(midPng);
      final att = Attachment(
        fileName: 'mid.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: 'attachments/h_mid.png',
        fileSize: midPng.length,
      )..base64Data = b64;
      final outcome = await readAttachmentBase64(att);

      expect(outcome.status, AttachmentReadStatus.ok);
      expect(outcome.base64, b64, reason: '阈值以内的图片必须字节原样保留（无损优先）');
      expect(outcome.mimeType, 'image/png', reason: '载荷格式按魔数检测');
    });

    test('压缩结果缓存复用（下一轮发送）时格式覆盖不丢失', () async {
      // 回归：第一轮把 PNG 压缩成 JPEG 并回写缓存后，第二轮命中缓存
      // （压缩后载荷 ≤ 阈值，不再压缩）——若格式覆盖在此路径丢失，
      // JPEG 载荷会被声明成 image/png，Anthropic 会整条 400。
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'h',
        storagePath: 'attachments/h_photo.png',
        fileSize: bigPng.length,
      )..base64Data = base64Encode(bigPng);

      final first = await readAttachmentBase64(att);
      expect(first.status, AttachmentReadStatus.ok);
      expect(first.mimeType, 'image/jpeg');
      final firstPayload = base64Decode(first.base64!);
      expect(firstPayload.length, lessThanOrEqualTo(2 * 1024 * 1024));

      // 第二轮：命中缓存，载荷不变
      final second = await readAttachmentBase64(att);
      expect(second.status, AttachmentReadStatus.ok);
      expect(second.base64, first.base64, reason: '缓存应直接复用压缩结果');
      final secondPayload = base64Decode(second.base64!);
      expect(secondPayload[0], 0xFF);
      expect(secondPayload[1], 0xD8, reason: '载荷仍是 JPEG');
      expect(
        second.mimeType,
        'image/jpeg',
        reason: '缓存复用路径不得丢失格式覆盖（否则 Anthropic 整条 400）',
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════
  // 协议层：超限图片必须作为图片发送，而不是占位文本
  // ═════════════════════════════════════════════════════════════════════
  group('协议层超限图片自动压缩发送', () {
    test('OpenAI 协议：>10MB 图片压缩后以 image_url 发送', () async {
      // 2800x2100 照片风格 PNG ≈ 11MB，超过 10MB 上限
      final rng = Random(11);
      final im = img.Image(width: 2800, height: 2100, numChannels: 3);
      for (final p in im) {
        final dx = p.x - 1400;
        final dy = p.y - 1050;
        final d = (dx * dx + dy * dy) / (2800 * 2100);
        p
          ..r = (128 + 50 * (d % 1) + rng.nextInt(18)).round().clamp(0, 255)
          ..g = (100 + 80 * (p.x / 2800) + rng.nextInt(18)).round().clamp(
                0,
                255,
              )
          ..b = (150 + 60 * (p.y / 2100) + rng.nextInt(18)).round().clamp(
                0,
                255,
              );
      }
      final hugePng = img.encodePng(im, level: 6);
      expect(
        hugePng.length,
        greaterThan(10 * 1024 * 1024),
        reason: '夹具必须超过 10MB 上限才能触发压缩',
      );

      final att = Attachment(
        fileName: 'huge_photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'huge',
        storagePath: 'attachments/huge_photo.png',
        fileSize: hugePng.length,
      )..base64Data = base64Encode(hugePng);

      final req = await OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '看这张图', attachments: [att]),
        ],
      );
      final content = req.messages[0]['content'] as List;
      expect(content, hasLength(2));
      expect(content[0], {'type': 'text', 'text': '看这张图'});
      final part = content[1] as Map;
      expect(
        part['type'],
        'image_url',
        reason: '超限图片必须发送，不能退化为“[图片过大已跳过]”占位文本',
      );
      final url = ((part['image_url'] as Map)['url'] as String);
      expect(
        url.startsWith('data:image/jpeg;base64,'),
        isTrue,
        reason: '压缩后格式为 JPEG，data URI 必须声明新格式',
      );
      final payload = base64Decode(
        url.substring('data:image/jpeg;base64,'.length),
      );
      expect(payload.length, lessThan(10 * 1024 * 1024));
      expect(payload.length, lessThan(hugePng.length));
    });

    test('Anthropic 协议：超限图片压缩后 media_type 与内容一致', () async {
      final rng = Random(13);
      final im = img.Image(width: 2800, height: 2100, numChannels: 3);
      for (final p in im) {
        final dx = p.x - 1400;
        final dy = p.y - 1050;
        final d = (dx * dx + dy * dy) / (2800 * 2100);
        p
          ..r = (128 + 50 * (d % 1) + rng.nextInt(18)).round().clamp(0, 255)
          ..g = (100 + 80 * (p.x / 2800) + rng.nextInt(18)).round().clamp(
                0,
                255,
              )
          ..b = (150 + 60 * (p.y / 2100) + rng.nextInt(18)).round().clamp(
                0,
                255,
              );
      }
      final hugePng = img.encodePng(im, level: 6);
      expect(hugePng.length, greaterThan(10 * 1024 * 1024));

      final att = Attachment(
        fileName: 'huge_photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'huge',
        storagePath: 'attachments/huge_photo.png',
        fileSize: hugePng.length,
      )..base64Data = base64Encode(hugePng);

      final req = await AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '看这张图', attachments: [att]),
        ],
      );
      final content = req.messages[0]['content'] as List;
      final imagePart = content.cast<Map>().firstWhere(
            (p) => p['type'] == 'image',
          );
      final source = imagePart['source'] as Map;
      expect(
        source['media_type'],
        'image/jpeg',
        reason: 'PNG→JPEG 压缩后 media_type 必须与真实内容一致',
      );
      final payload = base64Decode(source['data'] as String);
      expect(payload.length, lessThan(10 * 1024 * 1024));
    });
  });

  // ═════════════════════════════════════════════════════════════════════
  // 图片压缩磁盘缓存（temp_compressed/<convId>/<hash>）
  // —— 选中即后台预压缩 + 重启后零等待复用
  // ═════════════════════════════════════════════════════════════════════
  group('图片压缩磁盘缓存', () {
    late Directory tmpRoot;

    /// 照片风格大 PNG 夹具（约 3.6MB），全组共享只生成一次。
    late Uint8List bigPng;

    setUpAll(() {
      final rng = Random(7);
      final im = img.Image(width: 1600, height: 1200, numChannels: 3);
      for (final p in im) {
        final dx = p.x - 800;
        final dy = p.y - 600;
        final d = (dx * dx + dy * dy) / (1600 * 1200);
        p
          ..r = (128 + 50 * (d % 1) + rng.nextInt(18)).round().clamp(0, 255)
          ..g = (100 + 80 * (p.x / 1600) + rng.nextInt(18)).round().clamp(
                0,
                255,
              )
          ..b = (150 + 60 * (p.y / 1200) + rng.nextInt(18)).round().clamp(
                0,
                255,
              );
      }
      bigPng = img.encodePng(im, level: 6);
      expect(
        bigPng.length,
        greaterThan(2 * 1024 * 1024),
        reason: '夹具 PNG 应显著大于测试上限',
      );
    });

    setUp(() {
      tmpRoot = Directory.systemTemp.createTempSync('stroom_chat_proto_test_');
      PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
      AppStorage.resetCache();
    });

    tearDown(() {
      try {
        tmpRoot.deleteSync(recursive: true);
        AppStorage.resetCache();
      } catch (_) {
        // 非关键清理
      }
    });

    /// 把 [bytes] 落盘为普通附件并返回其 storagePath（模拟"附件已在
    /// 磁盘上，内存缓存 base64Data 丢失"的重启场景）。
    Future<String> saveOriginalFile(String fileName, Uint8List bytes) async {
      return AttachmentStorage.saveFile(fileName, bytes);
    }

    test(
        'preCompressImageForPendingAttachment leaves directory files unchanged',
        () async {
      const maxBytes = 500 * 1024;
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'pre-hash',
        storagePath: '/nonexistent',
        fileSize: bigPng.length,
      );

      final done = await preCompressImageForPendingAttachment(
        att,
        bigPng,
        maxBytes: maxBytes,
        conversationId: 'conv-1',
      );

      expect(done, isFalse);
      expect(att.base64Data, isNull);
      expect(
        await AttachmentStorage.readCompressedImage(
          conversationId: 'conv-1',
          hash: 'pre-hash',
        ),
        isNull,
      );
    });

    test('preCompressImageForPendingAttachment：阈值内/无法解码为 no-op', () async {
      // 阈值内：不压缩，base64Data 保持 null
      final small = img.encodePng(
        img.Image(width: 8, height: 8, numChannels: 3),
      );
      final smallAtt = Attachment(
        fileName: 'small.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'small-hash',
        storagePath: '/nonexistent',
        fileSize: small.length,
      );
      final smallDone = await preCompressImageForPendingAttachment(
        smallAtt,
        small,
        maxBytes: 10 * 1024 * 1024,
        conversationId: 'conv-1',
      );
      expect(smallDone, isFalse);
      expect(smallAtt.base64Data, isNull);

      // 无法解码：不写入任何缓存
      final garbage = Uint8List.fromList(
        List.generate(256, (i) => i * 7 % 256),
      );
      final garbageAtt = Attachment(
        fileName: 'broken.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'garbage-hash',
        storagePath: '/nonexistent',
        fileSize: garbage.length,
      );
      final garbageDone = await preCompressImageForPendingAttachment(
        garbageAtt,
        garbage,
        maxBytes: 128,
        conversationId: 'conv-1',
      );
      expect(garbageDone, isFalse);
      expect(garbageAtt.base64Data, isNull);
      expect(
        await AttachmentStorage.readCompressedImage(
          conversationId: 'conv-1',
          hash: 'garbage-hash',
        ),
        isNull,
      );
    });

    test('preCompressImageForPendingAttachment：附件已失效（移除/编辑）时跳过写入', () async {
      // 回归：压缩耗时期间附件被移除/编辑（isStillRelevant 返回 false），
      // 不得写入任何缓存——否则会把已被清理的磁盘缓存"复活"
      // （对话已删除时成为永久孤儿目录）。
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'stale-hash',
        storagePath: '/nonexistent',
        fileSize: bigPng.length,
      );

      final done = await preCompressImageForPendingAttachment(
        att,
        bigPng,
        maxBytes: 500 * 1024,
        conversationId: 'conv-1',
        isStillRelevant: () => false,
      );

      expect(done, isFalse);
      expect(att.base64Data, isNull, reason: '失效后不得写入内存缓存');
      expect(
        await AttachmentStorage.readCompressedImage(
          conversationId: 'conv-1',
          hash: 'stale-hash',
        ),
        isNull,
        reason: '失效后不得写入磁盘缓存（否则复活已被清理的文件）',
      );
    });

    test('readAttachmentBase64 ignores stale compressed disk cache', () async {
      final decoded = img.decodeImage(bigPng)!;
      final seeded = img.encodeJpg(
        decoded,
        quality: 30,
        chroma: img.JpegChroma.yuv420,
      );
      expect(seeded.length, lessThan(500 * 1024));
      await AttachmentStorage.saveCompressedImage(
        conversationId: 'conv-1',
        hash: 'restart-hash',
        bytes: seeded,
        mimeType: 'image/jpeg',
      );
      final storagePath = await saveOriginalFile('photo.png', bigPng);

      // 模拟重启：新 Attachment 无 base64Data，原始文件在磁盘上
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'restart-hash',
        storagePath: storagePath,
        fileSize: bigPng.length,
        conversationId: 'conv-1',
      );

      final outcome = await readAttachmentBase64(att, maxBytes: 500 * 1024);

      expect(outcome.status, AttachmentReadStatus.ok);
      expect(base64Decode(outcome.base64!), isNot(seeded));
      expect(outcome.mimeType, 'image/jpeg');
    });

    test('readAttachmentBase64 does not persist a compressed file cache',
        () async {
      const maxBytes = 500 * 1024;
      final storagePath = await saveOriginalFile('photo.png', bigPng);
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'send-hash',
        storagePath: storagePath,
        fileSize: bigPng.length,
        conversationId: 'conv-1',
      );

      final first = await readAttachmentBase64(att, maxBytes: maxBytes);
      expect(first.status, AttachmentReadStatus.ok);
      final firstPayload = base64Decode(first.base64!);
      expect(firstPayload.length, lessThanOrEqualTo(maxBytes));

      final cached = await AttachmentStorage.readCompressedImage(
        conversationId: 'conv-1',
        hash: 'send-hash',
      );
      expect(cached, isNull);

      // 模拟重启：同一附件的新实例（无 base64Data），原始文件在盘上
      final fresh = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'send-hash',
        storagePath: storagePath,
        fileSize: bigPng.length,
        conversationId: 'conv-1',
      );

      final second = await readAttachmentBase64(fresh, maxBytes: maxBytes);
      expect(second.status, AttachmentReadStatus.ok);
      expect(second.base64, first.base64);
    });

    test('缓存按对话隔离：convA 的缓存不泄露给 convB', () async {
      // 只为 convA 写入缓存
      final decoded = img.decodeImage(bigPng)!;
      final seeded = img.encodeJpg(
        decoded,
        quality: 30,
        chroma: img.JpegChroma.yuv420,
      );
      await AttachmentStorage.saveCompressedImage(
        conversationId: 'conv-a',
        hash: 'shared-hash',
        bytes: seeded,
        mimeType: 'image/jpeg',
      );

      // 同一 hash 在 convB：磁盘未命中 → 回退到发送时压缩（q90 输出）
      final storagePath = await saveOriginalFile('conv-b-photo.png', bigPng);
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'shared-hash',
        storagePath: storagePath,
        fileSize: bigPng.length,
        conversationId: 'conv-b',
      );

      final outcome = await readAttachmentBase64(att, maxBytes: 500 * 1024);

      expect(outcome.status, AttachmentReadStatus.ok);
      final payload = base64Decode(outcome.base64!);
      expect(payload, isNot(equals(seeded)), reason: '对话 B 不得复用对话 A 的缓存，应重新压缩');
      expect(payload.length, lessThanOrEqualTo(500 * 1024));
      final cacheB = await AttachmentStorage.readCompressedImage(
        conversationId: 'conv-b',
        hash: 'shared-hash',
      );
      expect(cacheB, isNull);
    });

    test('readAttachmentBase64 ignores a stale in-memory compressed payload',
        () async {
      // 场景：选中时对话尚未创建（conversationId=null），预压缩只写了
      // 内存缓存；发送时对话已解析，首次经过发送路径应把压缩产物落盘。
      const maxBytes = 500 * 1024;
      final decoded = img.decodeImage(bigPng)!;
      final preCompressed = img.encodeJpg(
        decoded,
        quality: 80,
        chroma: img.JpegChroma.yuv420,
      );
      expect(preCompressed.length, lessThanOrEqualTo(maxBytes));

      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'mem-hash',
        storagePath: await saveOriginalFile('mem-cache.png', bigPng),
        fileSize: bigPng.length, // 原始文件仍超阈值 → 内存字节必为压缩产物
        conversationId: 'conv-1',
      )..base64Data = base64Encode(preCompressed);

      AttachmentStorage.readAttachmentBytesOverrideForTesting = null;
      addTearDown(useInlineAttachmentBytesForTests);

      final outcome = await readAttachmentBase64(att, maxBytes: maxBytes);

      expect(outcome.status, AttachmentReadStatus.ok);
      expect(
        outcome.base64,
        isNot(base64Encode(preCompressed)),
        reason: 'directory-backed sends must use the current file bytes',
      );
      // 分支 2 自身不设置 mimeTypeOverride，格式覆盖来自共享的魔数
      // 检测兜底：JPEG 载荷必须声明 image/jpeg（否则 Anthropic 400）
      expect(outcome.mimeType, 'image/jpeg');
      final cached = await AttachmentStorage.readCompressedImage(
        conversationId: 'conv-1',
        hash: 'mem-hash',
      );
      expect(cached, isNull,
          reason: 'directory-backed sends do not cache stale bytes');
    });
  });

  // ═════════════════════════════════════════════════════════════════════
  // Directory-backed drafts never trust cached attachment bytes.
  // ═════════════════════════════════════════════════════════════════════
  group('attachmentHasReadyPayload', () {
    const maxBytes = 1024;
    // 512 字节 JPEG 魔数开头的内容（≤ 阈值 → 可直接发送）
    final smallPayload = base64Encode(List<int>.generate(512, (i) => i % 251));

    Attachment att({String? b64, String fileType = 'image'}) => Attachment(
          fileName: 'f.bin',
          mimeType: fileType == 'image' ? 'image/jpeg' : 'application/pdf',
          fileType: fileType,
          hash: 'h',
          storagePath: 'attachments/h_1.bin',
          fileSize: 2048,
          base64Data: b64,
        );

    test('图片压缩缓存仍需读取当前文件', () {
      expect(
        attachmentHasReadyPayload(att(b64: smallPayload), maxBytes: maxBytes),
        isFalse,
      );
    });

    test('图片 + 未压缩完成的原始大 base64（> 阈值）→ false', () {
      final big = base64Encode(
        List<int>.generate(maxBytes * 2, (i) => i % 251),
      );
      expect(
        attachmentHasReadyPayload(att(b64: big), maxBytes: maxBytes),
        isFalse,
      );
    });

    test('图片 + 无 base64Data → false', () {
      expect(attachmentHasReadyPayload(att(), maxBytes: maxBytes), isFalse);
    });

    test('non-image cached bytes do not replace the current file', () {
      expect(
        attachmentHasReadyPayload(
          att(b64: smallPayload, fileType: 'document'),
          maxBytes: maxBytes,
        ),
        isFalse,
      );
    });

    test('损坏的 base64 → false（不误判为可发送载荷）', () {
      expect(
        attachmentHasReadyPayload(
          att(b64: '!!!not-base64!!!'),
          maxBytes: maxBytes,
        ),
        isFalse,
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════
  // readTextAttachmentContent —— 文本附件发送内容读取
  // ═════════════════════════════════════════════════════════════════════
  group('readTextAttachmentContent', () {
    late Directory tmpRoot;

    setUp(() {
      tmpRoot = Directory.systemTemp.createTempSync('stroom_txt_att_test_');
      PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
      AppStorage.resetCache();
    });

    tearDown(() {
      AttachmentStorage.readFileBoundedOverrideForTesting = null;
      try {
        tmpRoot.deleteSync(recursive: true);
        AppStorage.resetCache();
      } catch (_) {
        // 非关键清理
      }
    });

    test('超过 4000 字节的文本附件完整返回、不截断（回归）', () async {
      // 回归：发送前曾把文本附件截断到 4000 字节并追加
      // "... [truncated]"，模型只能看到文件开头——现在任何文本
      // 都必须完整发送。
      final content = List.generate(8000, (i) => 'a${i % 10}').join();
      expect(utf8.encode(content).length, greaterThan(4000));
      final bytes = Uint8List.fromList(utf8.encode(content));
      final path = await AttachmentStorage.saveFile('big.txt', bytes);

      final result = await readTextAttachmentContent(
        'big.txt',
        path,
        bytes.length,
      );

      expect(result, content, reason: '文本附件内容必须逐字节完整返回，不得截断');
      expect(result, isNot(contains('[truncated]')));
    });

    test('4000 字节以内的文本附件原样返回', () async {
      final content = '短文本内容';
      final bytes = Uint8List.fromList(utf8.encode(content));
      final path = await AttachmentStorage.saveFile('short.txt', bytes);

      final result = await readTextAttachmentContent(
        'short.txt',
        path,
        bytes.length,
      );

      expect(result, content);
    });

    test('显式设置 endpoint 字节预算时拒绝超限文本', () async {
      // 与视频/音频/文档等其余附件类型一致：内容要么完整发送、
      // 要么明确提示跳过，绝不发送被悄悄切掉的部分。
      final content = 'x' * (10 * 1024 * 1024 + 1);
      final bytes = Uint8List.fromList(utf8.encode(content));
      final path = await AttachmentStorage.saveFile('huge.txt', bytes);

      await expectLater(
        readTextAttachmentContent(
          'huge.txt',
          path,
          bytes.length,
          maxBytes: 10 * 1024 * 1024,
        ),
        throwsA(isA<AttachmentTooLargeException>()),
      );
    });

    test(
      'stale oversized metadata allows small text stored under the limit',
      () async {
        final bytes = Uint8List.fromList(utf8.encode('小文件'));
        final path = await AttachmentStorage.saveFile('tiny.txt', bytes);

        final result = await readTextAttachmentContent(
          'tiny.txt',
          path,
          maxAttachmentBytes + 1,
        );

        expect(result, '小文件');
      },
    );

    test('fileSize 元数据滞后时按 endpoint 预算拦截实际字节', () async {
      final content = 'x' * (10 * 1024 * 1024 + 1);
      final bytes = Uint8List.fromList(utf8.encode(content));
      final path = await AttachmentStorage.saveFile('stale.txt', bytes);

      await expectLater(
        readTextAttachmentContent(
          'stale.txt',
          path,
          0,
          maxBytes: 10 * 1024 * 1024,
        ),
        throwsA(isA<AttachmentTooLargeException>()),
      );
    });

    test(
      'stale text metadata passes the size limit to the bounded read',
      () async {
        final path = await AttachmentStorage.saveFile(
          'stale-bounded.txt',
          Uint8List.fromList([1]),
        );
        int? requestedMaxBytes;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (storagePath, {required maxBytes}) async {
          requestedMaxBytes = maxBytes;
          throw AttachmentTooLargeException(maxBytes!);
        };

        await expectLater(
          readTextAttachmentContent(
            'stale-bounded.txt',
            path,
            0,
            maxBytes: maxAttachmentBytes,
          ),
          throwsA(isA<AttachmentTooLargeException>()),
        );

        expect(requestedMaxBytes, maxAttachmentBytes);
      },
    );

    test('文件不存在返回 null（调用方渲染"无法读取"占位）', () async {
      final result = await readTextAttachmentContent(
        'ghost.txt',
        'attachments/ghost_1.txt',
        1024,
      );

      expect(result, isNull);
    });
  });
}
