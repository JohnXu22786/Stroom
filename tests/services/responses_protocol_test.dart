import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'attachment_storage_test_support.dart';

void main() {
  setUpAll(useInlineAttachmentBytesForTests);
  tearDownAll(resetInlineAttachmentBytesForTests);
  group('ResponsesProtocol', () {
    test('reuses preloaded current PDF bytes during request assembly',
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
      final request = await ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: 'current',
            attachments: [
              Attachment(
                fileName: 'current.pdf',
                mimeType: 'application/pdf',
                fileType: 'document',
                hash: 'current-pdf',
                storagePath: '/unused/current.pdf',
                fileSize: payload.length,
              ),
            ],
          ),
        ],
        maxRequestBodyBytes: 512 * 1000 * 1000,
      );

      expect(reads, 1);
      expect(
        requestedMaxBytes,
        lessThanOrEqualTo(10 * 1024 * 1024 * 3 ~/ 4),
      );
      expect(jsonEncode(request.messages), contains('current.pdf'));
    });

    test('reuses preloaded current text attachment during request assembly',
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
      final request = await ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(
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
          ),
        ],
      );

      expect(reads, 1);
      expect(jsonEncode(request.messages), contains('attached text'));
    });

    test('reserves historical filenames with the file payload', () async {
      final oldName = 'old-${'n' * 120}.pdf';
      final oldFile = Attachment(
        fileName: oldName,
        mimeType: 'application/pdf',
        fileType: 'document',
        hash: 'long-name-responses',
        storagePath: '/unused',
        fileSize: 50,
        base64Data: base64Encode(Uint8List(50)),
      );
      final request = await ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [oldFile]),
          ChatMessage(role: 'user', content: 'x' * 650),
        ],
        maxRequestBodyBytes: 980,
      );
      final body = jsonEncode(request.messages);
      expect(body, contains(unavailableAttachmentPlaceholder(oldName)));
      expect(utf8.encode(body).length, lessThanOrEqualTo(980));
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
        final request = await ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [oldFile]),
            ChatMessage(role: 'user', content: currentText),
          ],
          maxRequestBodyBytes: 850,
        );
        final body = jsonEncode(request.messages);
        expect(body, contains(currentText));
        expect(body, contains(unavailableAttachmentPlaceholder('old.pdf')));
        expect(utf8.encode(body).length, lessThanOrEqualTo(850));
      },
    );
    test('enforces aggregate OpenAI file input limit', () async {
      Attachment file(String name) => Attachment(
            fileName: name,
            mimeType: 'application/pdf',
            fileType: 'document',
            hash: name,
            storagePath: '/unused',
            fileSize: 6,
            base64Data: base64Encode(Uint8List(6)),
          );
      await expectLater(
        const ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: '',
              attachments: [file('a.pdf'), file('b.pdf')],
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
          fileType: 'document',
          hash: 'old',
          storagePath: '/unused',
          fileSize: 20,
          base64Data: base64Encode(Uint8List(20)),
        );
        final currentFile = Attachment(
          fileName: 'current.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: 'current',
          storagePath: '/unused',
          fileSize: 25,
          base64Data: base64Encode(Uint8List(25)),
        );
        final request = await const ResponsesProtocol().buildRequest(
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
          'input_file',
        );
      },
    );

    test(
      'reserves aggregate file capacity for the current Responses turn',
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
        final request = await const ResponsesProtocol().buildRequest(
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
                  fileType: 'document',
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
          'input_file',
        );
      },
    );

    test(
      'reserves request-body capacity for the current Responses attachment',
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
        final request = await const ResponsesProtocol().buildRequest(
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
          'input_file',
        );
      },
    );

    test('preserves interleaved text and attachment order', () async {
      final imageBytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 1, height: 1)),
      );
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
      final request = await const ResponsesProtocol().buildRequest(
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
      final parts = request.messages.first['content'] as List;
      expect(parts.map((part) => (part as Map)['type']), [
        'input_text',
        'input_image',
        'input_text',
      ]);
      expect((parts.first as Map)['text'], 'before');
      expect((parts.last as Map)['text'], 'after');
    });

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
        final request = await const ResponsesProtocol().buildRequest(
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
        expect(request.messages.last['content'], [
          {'type': 'input_text', 'text': 'Follow-up'},
        ]);
      },
    );

    test('current unreadable attachment still fails', () async {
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
        const ResponsesProtocol().buildRequest(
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

    test(
      'maps instructions, image input, and tool call/result history',
      () async {
        final imageBytes = Uint8List.fromList(
          img.encodePng(img.Image(width: 1, height: 1)),
        );
        final image = Attachment(
          fileName: 'cat.png',
          mimeType: 'image/png',
          fileType: 'image',
          hash: 'cat',
          storagePath: '/unused',
          fileSize: imageBytes.length,
          base64Data: base64Encode(imageBytes),
        );
        final request = await ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'Describe this',
              attachments: [image],
            ),
            ChatMessage(
              role: 'assistant',
              content: 'Checking weather.',
              reasoningSections: ['Need weather data'],
              toolCalls: [
                ToolCallData(
                  id: 'call_1',
                  name: 'weather',
                  arguments: {'city': 'Oslo'},
                  status: ToolCallStatus.completed,
                  result: 'snow',
                ),
              ],
            ),
          ],
          assistantPrompt: 'Be concise',
          contextSummary: 'Earlier context',
        );

        expect(
          request.system,
          'Be concise\n\n以下是此前对话的摘要（对话曾被压缩）:\nEarlier context',
        );
        expect(request.messages[0], {
          'type': 'message',
          'role': 'user',
          'content': [
            {'type': 'input_text', 'text': 'Describe this'},
            {
              'type': 'input_image',
              'image_url': 'data:image/png;base64,${base64Encode(imageBytes)}',
            },
          ],
        });
        expect(request.messages[1], {
          'type': 'reasoning',
          'summary': [
            {'type': 'summary_text', 'text': 'Need weather data'},
          ],
        });
        expect(request.messages[2], {
          'type': 'message',
          'role': 'assistant',
          'content': [
            {'type': 'input_text', 'text': 'Checking weather.'},
          ],
        });
        expect(request.messages[3], {
          'type': 'function_call',
          'call_id': 'call_1',
          'name': 'weather',
          'arguments': '{"city":"Oslo"}',
        });
        expect(request.messages[4], {
          'type': 'function_call_output',
          'call_id': 'call_1',
          'output': 'snow',
        });
      },
    );

    test(
      'replays assistant images as text instead of user-only input images',
      () async {
        final generatedImage = Attachment(
          fileName: 'generated.png',
          mimeType: 'image/png',
          fileType: 'image',
          hash: 'generated-image',
          storagePath: '/unused',
          fileSize: 3,
        )..base64Data = 'AQID';

        final request = await ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'assistant',
              content: 'Here is the picture.',
              attachments: [generatedImage],
            ),
          ],
        );

        expect(request.messages.single, {
          'type': 'message',
          'role': 'assistant',
          'content': [
            {'type': 'input_text', 'text': 'Here is the picture.'},
            {'type': 'input_text', 'text': '[此前回复包含图片: generated.png]'},
          ],
        });
      },
    );

    test('maps function tools and response tool-loop messages', () {
      const definition = ToolDefinition(
        name: 'lookup',
        description: 'Look it up',
        parameters: {'type': 'object'},
      );
      final protocol = ResponsesProtocol();
      expect(createChatProtocol('responses'), isA<ResponsesProtocol>());
      expect(protocol.toolDefsToJson([definition]), [
        {
          'type': 'function',
          'name': 'lookup',
          'description': 'Look it up',
          'parameters': {'type': 'object'},
        },
      ]);
      expect(
        protocol.buildAssistantChainMessage(
          content: 'I will check',
          toolCalls: const [
            NeutralToolCall(
              id: 'call_2',
              name: 'lookup',
              argumentsJson: '{"q":"x"}',
            ),
          ],
          roundReasoning: 'Searching',
        ),
        [
          {
            'type': 'reasoning',
            'summary': [
              {'type': 'summary_text', 'text': 'Searching'},
            ],
          },
          {
            'type': 'message',
            'role': 'assistant',
            'content': [
              {'type': 'input_text', 'text': 'I will check'},
            ],
          },
          {
            'type': 'function_call',
            'call_id': 'call_2',
            'name': 'lookup',
            'arguments': '{"q":"x"}',
          },
        ],
      );
      expect(
        protocol.buildToolResultMessages(const [
          ToolCallResult(toolCallId: 'call_2', result: 'found'),
        ]),
        [
          {
            'type': 'function_call_output',
            'call_id': 'call_2',
            'output': 'found',
          },
        ],
      );
    });

    test('replays parallel calls and outputs in each recorded round', () async {
      final request = await ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'assistant',
            content: 'step one\nstep two\nfinal answer',
            contentFromTextSections: true,
            textSections: ['step one', 'step two', 'final answer'],
            reasoningSections: ['plan one', 'plan two'],
            toolCallRoundStarts: [0, 2],
            toolCalls: [
              ToolCallData(
                id: 'call-a',
                name: 'first',
                arguments: {},
                status: ToolCallStatus.completed,
                result: 'first result',
              ),
              ToolCallData(
                id: 'call-b',
                name: 'parallel',
                arguments: {},
                status: ToolCallStatus.completed,
                result: 'parallel result',
              ),
              ToolCallData(
                id: 'call-c',
                name: 'second round',
                arguments: {},
                status: ToolCallStatus.completed,
                result: 'second result',
              ),
            ],
          ),
        ],
      );

      expect(request.messages, [
        {
          'type': 'reasoning',
          'summary': [
            {'type': 'summary_text', 'text': 'plan one'},
          ],
        },
        {
          'type': 'message',
          'role': 'assistant',
          'content': [
            {'type': 'input_text', 'text': 'step one'},
          ],
        },
        {
          'type': 'function_call',
          'call_id': 'call-a',
          'name': 'first',
          'arguments': '{}',
        },
        {
          'type': 'function_call',
          'call_id': 'call-b',
          'name': 'parallel',
          'arguments': '{}',
        },
        {
          'type': 'function_call_output',
          'call_id': 'call-a',
          'output': 'first result',
        },
        {
          'type': 'function_call_output',
          'call_id': 'call-b',
          'output': 'parallel result',
        },
        {
          'type': 'reasoning',
          'summary': [
            {'type': 'summary_text', 'text': 'plan two'},
          ],
        },
        {
          'type': 'message',
          'role': 'assistant',
          'content': [
            {'type': 'input_text', 'text': 'step two'},
          ],
        },
        {
          'type': 'function_call',
          'call_id': 'call-c',
          'name': 'second round',
          'arguments': '{}',
        },
        {
          'type': 'function_call_output',
          'call_id': 'call-c',
          'output': 'second result',
        },
        {
          'type': 'message',
          'role': 'assistant',
          'content': [
            {'type': 'input_text', 'text': 'final answer'},
          ],
        },
      ]);
    });

    test('maps supported audio and file inputs', () async {
      final audioBytes = Uint8List.fromList([0xff, 0xfb, 0x90, 0x64]);
      final audio = Attachment(
        fileName: 'voice.mp3',
        mimeType: 'audio/mpeg',
        fileType: 'audio',
        hash: 'audio',
        storagePath: '/unused',
        fileSize: audioBytes.length,
        base64Data: base64Encode(audioBytes),
      );
      final pdf = Attachment(
        fileName: 'notes.pdf',
        mimeType: 'application/pdf',
        fileType: 'document',
        hash: 'pdf',
        storagePath: '/unused',
        fileSize: 3,
      )..base64Data = 'AQID';
      final request = await ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [audio, pdf]),
        ],
      );
      expect(request.messages.single['content'], [
        {
          'type': 'input_audio',
          'input_audio': {
            'data': base64Encode(audioBytes),
            'format': 'mp3',
          },
        },
        {
          'type': 'input_file',
          'filename': 'notes.pdf',
          'file_data': 'data:application/pdf;base64,AQID',
        },
      ]);
    });

    test(
      'rejects unsupported current video before reading its bytes',
      () async {
        var reads = 0;
        AttachmentStorage.readFileBoundedOverrideForTesting =
            (path, {required maxBytes}) async {
          reads++;
          return Uint8List(1024);
        };
        try {
          final video = Attachment(
            fileName: 'clip.mp4',
            mimeType: 'video/mp4',
            fileType: 'video',
            hash: 'unsupported-current-video',
            storagePath: '/unused',
            fileSize: 50 * 1000 * 1000,
          );
          await expectLater(
            ResponsesProtocol().buildRequest(
              history: [
                ChatMessage(role: 'user', content: '', attachments: [video]),
              ],
            ),
            throwsFormatException,
          );
          expect(reads, 0);
        } finally {
          AttachmentStorage.readFileBoundedOverrideForTesting = null;
        }
      },
    );

    test('fails current unsupported video input explicitly', () async {
      final video = Attachment(
        fileName: 'clip.mp4',
        mimeType: 'video/mp4',
        fileType: 'video',
        hash: 'video',
        storagePath: '/unused',
        fileSize: 3,
        base64Data: 'AQID',
      );
      await expectLater(
        ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [video]),
          ],
        ),
        throwsFormatException,
      );
    });

    test('does not apply the removed generic document size limit', () async {
      final pdf = Attachment(
        fileName: 'large.pdf',
        mimeType: 'application/pdf',
        fileType: 'document',
        hash: 'large-pdf',
        storagePath: '/unused',
        fileSize: 0,
      )..base64Data = base64Encode(Uint8List(maxAttachmentBytes + 1));

      final request = await ResponsesProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [pdf]),
        ],
      );

      expect(
        (request.messages.single['content'] as List).single['type'],
        'input_file',
      );
    });

    test(
      'stale oversized document metadata uses the small cached payload',
      () async {
        final pdf = Attachment(
          fileName: 'small.pdf',
          mimeType: 'application/pdf',
          fileType: 'document',
          hash: 'small-pdf',
          storagePath: '/unused',
          fileSize: maxAttachmentBytes + 1,
        )..base64Data = 'AQID';

        final request = await ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [pdf]),
          ],
        );

        expect(request.messages.single['content'], [
          {
            'type': 'input_file',
            'filename': 'small.pdf',
            'file_data': 'data:application/pdf;base64,AQID',
          },
        ]);
      },
    );

    test('makes unsupported audio input formats explicit', () async {
      final audio = Attachment(
        fileName: 'voice.ogg',
        mimeType: 'audio/ogg',
        fileType: 'audio',
        hash: 'audio-ogg',
        storagePath: '/unused',
        fileSize: 3,
      )..base64Data = 'AQID';

      await expectLater(
        ResponsesProtocol().buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [audio]),
          ],
        ),
        throwsFormatException,
      );
    });
  });
}
