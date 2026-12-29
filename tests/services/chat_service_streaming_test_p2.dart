part of 'chat_service_streaming_test.dart';

void chatServiceStreamingGroup2() {
  // ====================================================================
  // From chat_service_attachment_content_test.dart
  // ====================================================================

  group('ChatService - attachment content in API messages', () {
    late _MessageCaptureProvider provider;
    late ModelConfig modelConfig;

    setUp(() {
      provider = _MessageCaptureProvider();
      modelConfig = ModelConfig(
        modelId: 'test-model',
        name: 'Test',
        typeConfig: {'context': 8192},
      );
    });

    test('image attachment with cached base64 produces image_url content part',
        () async {
      final imageBytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 1, height: 1)),
      );
      final b64 = base64Encode(imageBytes);
      final att = Attachment(
        fileName: 'photo.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'imghash123',
        storagePath: 'attachments/imghash123_photo.png',
        fileSize: imageBytes.length,
      )..base64Data = b64;

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Check this image',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Check this image', history: history).listen((_) {});

      await provider.waitForCall();
      final messages = provider.lastMessages!;

      // Find the user message with attachments
      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[0]['type'], 'text');
      expect(parts[0]['text'], 'Check this image');
      expect(parts[1]['type'], 'image_url');
      expect(
        (parts[1]['image_url'] as Map)['url'],
        'data:image/png;base64,$b64',
      );
    });

    test(
        'audio attachment with cached base64 produces input_audio content part',
        () async {
      final audioBytes = Uint8List.fromList([0xff, 0xfb, 0x90, 0x64]);
      final b64 = base64Encode(audioBytes);
      final att = Attachment(
        fileName: 'audio.mp3',
        mimeType: 'audio/mpeg',
        fileType: 'audio',
        hash: 'audiohash456',
        storagePath: 'attachments/audiohash456_audio.mp3',
        fileSize: audioBytes.length,
      )..base64Data = b64;

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Transcribe this',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Transcribe this', history: history).listen((_) {});

      await provider.waitForCall();
      final messages = provider.lastMessages!;

      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[0]['type'], 'text');
      expect(parts[1]['type'], 'input_audio');
      expect(
        (parts[1]['input_audio'] as Map)['data'],
        b64,
      );
      expect(
        (parts[1]['input_audio'] as Map)['format'],
        'mp3',
      );
    });

    test('video attachment produces video_url content part', () async {
      final videoBytes = Uint8List.fromList([
        0,
        0,
        0,
        24,
        ...utf8.encode('ftypisom'),
        0,
        0,
        2,
        0,
        ...utf8.encode('isomiso2'),
      ]);
      final b64 = base64Encode(videoBytes);
      final att = Attachment(
        fileName: 'video.mp4',
        mimeType: 'video/mp4',
        fileType: 'video',
        hash: 'videohash789',
        storagePath: 'attachments/videohash789_video.mp4',
        fileSize: videoBytes.length,
      )..base64Data = b64;

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Analyze this video',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Analyze this video', history: history).listen((_) {});

      await provider.waitForCall();
      final messages = provider.lastMessages!;

      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[0]['type'], 'text');
      // Should be video_url (correct format), not image_url (broken), not text
      expect(parts[1]['type'], 'video_url');
      expect(parts[1]['type'], isNot('image_url'));
      expect(parts[1]['type'], isNot('text'));
      final videoUrl = parts[1]['video_url'] as Map;
      expect(
        videoUrl['url'],
        'data:video/mp4;base64,$b64',
      );
    });

    test('unreadable text document fails the request with its filename',
        () async {
      // Keep this protocol test independent of path_provider's platform
      // directory lookup; the scenario under test is an unreadable text file.
      AttachmentStorage.readFileOverrideForTesting = (_) async => null;
      addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);

      final textContent = 'Hello, this is a test document.';
      final textBytes = Uint8List.fromList(utf8.encode(textContent));
      final att = Attachment(
        fileName: 'notes.txt',
        mimeType: 'text/plain',
        fileType: 'document',
        hash: 'texthash111',
        storagePath: 'attachments/texthash111_notes.txt',
        fileSize: textBytes.length,
      );

      // Text documents don't have base64Data cached in _addPendingAttachment.
      // The read override simulates the missing backing file so the protocol
      // error can be checked without relying on platform storage plugins.
      final history = [
        ChatMessage(
          role: 'user',
          content: 'Read this',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      await expectLater(
        service.sendStream('Read this', history: history),
        emitsError(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('notes.txt'),
          ),
        ),
      );
    });

    test('non-text document with cached base64 produces file content part',
        () async {
      final docBytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04]);
      final b64 = base64Encode(docBytes);
      final att = Attachment(
        fileName: 'document.pdf',
        mimeType: 'application/pdf',
        fileType: 'document',
        hash: 'pdfhash444',
        storagePath: 'attachments/pdfhash444_document.pdf',
        fileSize: docBytes.length,
      )..base64Data = b64;

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Read this PDF',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Read this PDF', history: history).listen((_) {});

      await provider.waitForCall();
      final messages = provider.lastMessages!;

      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[0]['type'], 'text');
      expect(parts[1]['type'], 'file');
      final fileObj = parts[1]['file'] as Map;
      expect(fileObj['filename'], 'document.pdf');
      expect(fileObj['file_data'], 'data:application/pdf;base64,$b64');
    });

    test('non-text document with stale large metadata sends small actual bytes',
        () async {
      final docBytes = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04]);
      final b64 = base64Encode(docBytes);
      final att = Attachment(
        fileName: 'big_doc.bin',
        mimeType: 'application/octet-stream',
        fileType: 'document',
        hash: 'bighash555',
        storagePath: 'attachments/bighash555_big.bin',
        fileSize: 11 * 1024 * 1024, // 11MB
      )..base64Data = b64;

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Read this',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Read this', history: history).listen((_) {});

      await provider.waitForCall();
      final messages = provider.lastMessages!;

      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[1]['type'], 'file');
      expect(
        (parts[1]['file'] as Map)['file_data'],
        'data:application/octet-stream;base64,$b64',
      );
    });

    test('known text extensions are sent inline as text', () async {
      // Test with a .css file which was missing from the old textExts list
      // and return its content without relying on platform storage plugins.
      final textContent = 'body { color: red; }';
      final textBytes = Uint8List.fromList(utf8.encode(textContent));
      AttachmentStorage.readFileOverrideForTesting = (_) async => textBytes;
      addTearDown(() => AttachmentStorage.readFileOverrideForTesting = null);

      final att = Attachment(
        fileName: 'style.css',
        mimeType: 'text/css',
        fileType: 'document',
        hash: 'csshash333',
        storagePath: 'attachments/csshash333_style.css',
        fileSize: textBytes.length,
      );

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Style',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Style', history: history).listen((_) {});

      await provider.waitForCall();
      final messages = provider.lastMessages!;

      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[1]['type'], 'text');
      expect(parts[1]['text'], contains(textContent));
    });

    test('large image (>10MB) is auto-compressed and sent as image part',
        () async {
      // 2800x2100 照片风格 PNG ≈ 11MB，超过通用压缩阈值（2MB）。
      // 修复前：readAttachmentBase64 直接返回 tooLarge，请求中出现
      // “[图片过大已跳过]”占位文本，API 只能收到后一张图。
      // 修复后：所有用户选择的图片都会在发送前压缩到 2MB 通用阈值
      // 以内（无损优先、JPEG 降级），payload 以 image_url 形式出现。
      final rng = Random(11);
      final im = img.Image(width: 2800, height: 2100, numChannels: 3);
      for (final p in im) {
        final dx = p.x - 1400;
        final dy = p.y - 1050;
        final d = (dx * dx + dy * dy) / (2800 * 2100);
        p
          ..r = (128 + 50 * (d % 1) + rng.nextInt(18)).round().clamp(0, 255)
          ..g =
              (100 + 80 * (p.x / 2800) + rng.nextInt(18)).round().clamp(0, 255)
          ..b =
              (150 + 60 * (p.y / 2100) + rng.nextInt(18)).round().clamp(0, 255);
      }
      final hugePng = img.encodePng(im, level: 6);
      expect(hugePng.length, greaterThan(2 * 1024 * 1024),
          reason: '夹具必须超过通用压缩阈值（2MB）才能触发压缩');

      final att = Attachment(
        fileName: 'big_image.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'bigimghash',
        storagePath: 'attachments/bigimghash_big.png',
        fileSize: hugePng.length,
      )..base64Data = base64Encode(hugePng);

      final history = [
        ChatMessage(
          role: 'user',
          content: 'Look',
          attachments: [att],
        ),
      ];

      final service = ChatService(provider: provider, modelConfig: modelConfig);
      service.sendStream('Look', history: history).listen((_) {});

      // 压缩（解码 + 无损重试 + JPEG 编码）耗时数秒，放宽等待上限。
      await provider.waitForCall(
        timeout: const Duration(seconds: 60),
      );
      final messages = provider.lastMessages!;

      final userMsg = messages.firstWhere((m) => m['role'] == 'user');
      final parts = userMsg['content'] as List;

      expect(parts.length, 2);
      expect(parts[1]['type'], 'image_url',
          reason: '超限图片必须被压缩发送，而不是“[图片过大已跳过]”占位文本');
      final url = ((parts[1]['image_url'] as Map)['url'] as String);
      expect(url.startsWith('data:image/jpeg;base64,'), isTrue);
      final payload =
          base64Decode(url.substring('data:image/jpeg;base64,'.length));
      expect(payload.length, lessThanOrEqualTo(2 * 1024 * 1024),
          reason: '图片必须压缩到 2MB 通用阈值以内（各家 API 总量上限有限）');
      expect(payload.length, lessThan(hugePng.length));
    });
  });

  // ====================================================================
  // Tests for shared helper functions
  // ====================================================================

  group('audioFormatFromMimeType', () {
    test('returns correct format for common audio MIME types', () {
      expect(audioFormatFromMimeType('audio/mpeg'), 'mp3');
      expect(audioFormatFromMimeType('audio/mp3'), 'mp3');
      expect(audioFormatFromMimeType('audio/wav'), 'wav');
      expect(audioFormatFromMimeType('audio/ogg'), 'ogg');
      expect(audioFormatFromMimeType('audio/aac'), 'aac');
      expect(audioFormatFromMimeType('audio/flac'), 'flac');
      expect(audioFormatFromMimeType('audio/webm'), 'webm');
      expect(audioFormatFromMimeType('audio/mp4'), 'm4a');
    });

    test('falls back to mp3 for unknown MIME types', () {
      expect(audioFormatFromMimeType('audio/unknown'), 'mp3');
      expect(audioFormatFromMimeType('application/octet-stream'), 'mp3');
    });
  });

  group('OpenAI audio attachment formats', () {
    test('sends MP3 and WAV as input_audio parts', () async {
      final mp3 = base64Encode([0xff, 0xfb, 0x90, 0x64]);
      final wav = base64Encode([
        ...utf8.encode('RIFF'),
        36,
        0,
        0,
        0,
        ...utf8.encode('WAVEfmt '),
        16,
        0,
        0,
        0,
        1,
        0,
        1,
        0,
        0x80,
        0x3e,
        0,
        0,
        0,
        0x7d,
        0,
        0,
        2,
        0,
        16,
        0,
        ...utf8.encode('data'),
        0,
        0,
        0,
        0,
      ]);
      final attachments = [
        Attachment(
          fileName: 'sample.mp3',
          mimeType: 'audio/mpeg',
          fileType: 'audio',
          hash: 'mp3',
          storagePath: '/nonexistent',
          fileSize: 4,
          base64Data: mp3,
        ),
        Attachment(
          fileName: 'sample.wav',
          mimeType: 'Audio/WAV; codecs=pcm',
          fileType: 'audio',
          hash: 'wav',
          storagePath: '/nonexistent',
          fileSize: base64Decode(wav).length,
          base64Data: wav,
        ),
      ];
      final request = await const OpenAIProtocol().buildRequest(
        history: [
          ChatMessage(
            role: 'user',
            content: 'Listen',
            attachments: attachments,
          ),
        ],
      );

      final parts = request.messages.single['content'] as List;
      final audioParts = parts
          .where((part) => (part as Map)['type'] == 'input_audio')
          .cast<Map>()
          .toList();
      expect(audioParts, hasLength(2));
      expect(audioParts.map((part) => (part['input_audio'] as Map)['format']), [
        'mp3',
        'wav',
      ]);
    });

    test('rejects unsupported audio formats before sending a partial request',
        () async {
      for (final mimeType in [
        'audio/ogg',
        'audio/aac',
        'audio/flac',
        'audio/webm',
        'audio/mp4',
      ]) {
        final request = const OpenAIProtocol().buildRequest(
          history: [
            ChatMessage(
              role: 'user',
              content: 'Listen',
              attachments: [
                Attachment(
                  fileName: 'sample.${mimeType.split('/').last}',
                  mimeType: mimeType,
                  fileType: 'audio',
                  hash: mimeType,
                  storagePath: '/nonexistent',
                  fileSize: 4,
                )..base64Data = 'AQIDBA==',
              ],
            ),
          ],
        );
        await expectLater(
          request,
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains(mimeType),
            ),
          ),
        );
      }
    });
  });

  group('imageExtension', () {
    test('returns correct extension for known MIME types', () {
      expect(imageExtension('image/png'), 'png');
      expect(imageExtension('image/jpeg'), 'jpeg');
      expect(imageExtension('image/gif'), 'gif');
      expect(imageExtension('image/webp'), 'webp');
      expect(imageExtension('image/bmp'), 'bmp');
    });

    test('returns null for unsupported image MIME types', () {
      expect(imageExtension('image/tiff'), isNull);
      expect(imageExtension('image/avif'), isNull);
      expect(imageExtension('application/octet-stream'), isNull);
    });
  });
}
