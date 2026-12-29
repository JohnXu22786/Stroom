import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_browser.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/services/attachment_recovery.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/storage_service.dart';
import 'package:stroom/services/chat_protocol.dart';
import 'package:stroom/utils/directory_store.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.directory);
  final Directory directory;
  @override
  Future<String> getApplicationDocumentsPath() async {
    reads++;
    return directory.path;
  }

  int reads = 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs;
  late DirectoryStore store;
  final bytes = Uint8List.fromList([1, 2, 3]);
  final changed = Uint8List.fromList([4, 5, 6]);
  setUp(() async {
    AppStorage.resetCache();
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    AttachmentStorage.directoryMode = true;
    if (kIsWeb) {
      store = DirectoryStore.web('attachments');
    } else {
      docs = await Directory.systemTemp.createTemp();
      final previous = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(docs);
      addTearDown(() => PathProviderPlatform.instance = previous);
      store = DirectoryStore.native('attachments', documentsPath: docs.path);
    }
  });

  tearDown(() async {
    AppStorage.resetCache();
    AttachmentStorage.directoryMode = false;
    if (kIsWeb) {
      await idbFactoryBrowser.deleteDatabase('stroom_directories');
    } else {
      await docs.delete(recursive: true);
    }
  });

  test('same-name imports and edits own independent named files', () async {
    final paths = await Future.wait([
      AttachmentStorage.saveFile('照片.png', bytes),
      AttachmentStorage.saveEditedFile('照片.png', bytes),
    ]);
    expect(paths.toSet(), hasLength(2));
    for (final path in paths) {
      expect(path, startsWith('attachments/照片'));
      expect(path, endsWith('.png'));
    }
    expect(AttachmentStorage.deletionIdentities(paths.first), {paths.first});
    await AttachmentStorage.deleteFile(paths.first);
    expect(await AttachmentStorage.readFile(paths.first), isNull);
    expect(await AttachmentStorage.readFile(paths.last), bytes);
  });

  test(
    'a new chat cannot claim an older missing file with the same name',
    () async {
      final name = '${'图' * 80}.png';
      final old = await AttachmentStorage.saveFile(name, bytes);
      await store.delete(AttachmentStorage.relativePath(old)!);
      final next = await AttachmentStorage.saveFile(name, changed);
      expect(next, isNot(old));
      expect(next, endsWith('.png'));
      expect(await AttachmentStorage.readFile(old), isNull);
      expect(await AttachmentStorage.deleteFile(old), isFalse);
      expect(await AttachmentStorage.readFile(next), changed);
    },
  );

  test(
    'bounded reads and cleanup never follow aliases or delete folders',
    () async {
      final path = await AttachmentStorage.saveFile('a.txt', bytes);
      await expectLater(
        AttachmentStorage.readFile(path, maxBytes: 2),
        throwsA(isA<AttachmentTooLargeException>()),
      );
      expect(await AttachmentStorage.readFile(path, maxBytes: 3), bytes);
      await store.write('a.txt', bytes);
      await store.createFolder('folder');
      await store.write('folder/a.txt', changed);
      for (final alias in [
        'temp_edited/a.txt',
        'attachments/../a.txt',
        'attachments/folder',
      ]) {
        expect(await AttachmentStorage.deleteFile(alias), isFalse);
      }
      expect(await store.read('folder/a.txt'), changed);
      expect(await store.read('a.txt'), bytes);
    },
  );

  test(
    'exact rollback never overwrites another file or creates a suffix',
    () async {
      final path = await AttachmentStorage.saveFile('a.txt', bytes);
      await AttachmentStorage.deleteFile(path);
      await AttachmentStorage.restoreFile(path, bytes);
      final name = AttachmentStorage.relativePath(path)!;
      expect(await store.read(name), bytes);
      await store.write(name, changed, replace: true);
      await expectLater(
        AttachmentStorage.restoreFile(path, bytes),
        throwsA(isA<DirectoryConflict>()),
      );
      expect(await store.read(name), changed);
      expect(await store.list(), hasLength(1));
    },
  );

  test(
    'sends read current bytes and ignore cached payloads and legacy disk cache',
    () async {
      final path = await AttachmentStorage.saveFile('a.png', bytes);
      final item = Attachment(
        fileName: 'a.png',
        mimeType: 'image/png',
        fileType: 'image',
        hash: 'old',
        storagePath: path,
        fileSize: 3,
        base64Data: base64Encode(bytes),
      );
      final replacement = img.encodePng(img.Image(width: 1, height: 1));
      await store.write(
        AttachmentStorage.relativePath(path)!,
        replacement,
        replace: true,
      );
      expect(
        (await readAttachmentBase64(item)).base64,
        base64Encode(replacement),
      );
      await AttachmentStorage.deleteFile(path);
      expect(
        (await readAttachmentBase64(item)).status,
        AttachmentReadStatus.unreadable,
      );
      expect(
        await AttachmentStorage.saveCompressedImage(
          conversationId: 'chat',
          hash: 'old',
          bytes: bytes,
          mimeType: 'image/png',
        ),
        isNull,
      );
      expect(await store.list(), isEmpty);
    },
  );

  test('history and retry pick up restored files without a restart', () async {
    final text = utf8.encode('restored contents');
    final path = await AttachmentStorage.saveFile('draft.txt', text);
    final item = Attachment(
      fileName: 'draft.txt',
      fileType: 'document',
      mimeType: 'text/plain',
      storagePath: path,
      fileSize: text.length,
      hash: '',
      missingOriginal: true,
    );
    final message = ChatMessage(
      role: 'user',
      content: 'first',
      attachments: [item],
    );
    await AttachmentStorage.deleteFile(path);
    expect(
      (await readRawAttachmentBytesBounded(item)).status,
      AttachmentReadStatus.unreadable,
    );
    await AttachmentStorage.restoreFile(path, text);
    for (final history in [
      [message],
      [
        message,
        ChatMessage(role: 'assistant', content: 'ok'),
        ChatMessage(role: 'user', content: 'again'),
      ],
    ]) {
      final result = await const OpenAIProtocol().buildRequest(
        history: history,
      );
      expect(result.messages.toString(), contains('restored contents'));
    }
    expect((await readAttachmentBase64(item)).base64, base64Encode(text));
  });

  Future<void> expectUnavailable(Attachment item) async {
    final message = ChatMessage(
      role: 'user',
      content: 'first',
      attachments: [item],
    );
    for (final protocol in [
      const OpenAIProtocol(),
      if (item.fileType != 'video') const ResponsesProtocol(),
      if (item.fileType == 'image' || item.fileType == 'document')
        const AnthropicProtocol(),
    ]) {
      await expectLater(
        protocol.buildRequest(history: [message]),
        throwsA(isA<FormatException>()),
      );
      final request = await protocol.buildRequest(
        history: [
          message,
          ChatMessage(role: 'assistant', content: 'ok'),
          ChatMessage(role: 'user', content: 'again'),
        ],
      );
      expect(
        request.messages.toString(),
        contains(unavailableAttachmentPlaceholder(item.fileName)),
      );
    }
  }

  test(
    'empty restored images block retries and use placeholders in history',
    () async {
      final path = await AttachmentStorage.saveFile('image.png', Uint8List(0));
      final image = Attachment(
        fileName: 'image.png',
        fileType: 'image',
        mimeType: 'image/png',
        storagePath: path,
        fileSize: 3,
        hash: '',
        missingOriginal: true,
      );
      await expectUnavailable(image);
    },
  );

  test('incompatible replacements are never sent as image or video', () async {
    for (final (kind, ext) in [('image', 'png'), ('video', 'mp4')]) {
      final name = 'file.$ext';
      final path = await AttachmentStorage.saveFile(name, bytes);
      await store.write(
        AttachmentStorage.relativePath(path)!,
        utf8.encode('%PDF-1.7'),
        replace: true,
      );
      await expectUnavailable(
        Attachment(
          fileName: name,
          fileType: kind,
          mimeType: '$kind/$ext',
          storagePath: path,
          fileSize: bytes.length,
          hash: '',
        ),
      );
    }
  });

  test('BMP replacement never inherits the original PNG format', () async {
    final path = await AttachmentStorage.saveFile('file.png', bytes);
    await store.write(
      AttachmentStorage.relativePath(path)!,
      img.encodeBmp(img.Image(width: 1, height: 1)),
      replace: true,
    );
    await expectUnavailable(
      Attachment(
        fileName: 'file.png',
        fileType: 'image',
        mimeType: 'image/png',
        storagePath: path,
        fileSize: bytes.length,
        hash: '',
      ),
    );
  });

  test('incompatible PDF replacements are never sent inline', () async {
    final pdf = ascii.encode('%PDF-1.7');
    final path = await AttachmentStorage.saveFile('old.pdf', pdf);
    await store.write(
      AttachmentStorage.relativePath(path)!,
      img.encodePng(img.Image(width: 1, height: 1)),
      replace: true,
    );
    await expectUnavailable(
      Attachment(
        fileName: 'old.pdf',
        fileType: 'document',
        mimeType: 'application/pdf',
        storagePath: path,
        fileSize: pdf.length,
        hash: '',
      ),
    );
  });

  test('historical TIFF does not consume the PDF request budget', () async {
    final tiff = Uint8List(100000)..setAll(0, [73, 73, 42, 0]);
    final pdf = Uint8List(80000)..setAll(0, ascii.encode('%PDF-1.7'));
    final request = await const AnthropicProtocol().buildRequest(
      history: [
        ChatMessage(
          role: 'user',
          content: 'files',
          attachments: [
            Attachment(
              fileName: 'old.tiff',
              fileType: 'image',
              mimeType: 'image/tiff',
              storagePath: await AttachmentStorage.saveFile('old.tiff', tiff),
              fileSize: tiff.length,
              hash: '',
            ),
            Attachment(
              fileName: 'old.pdf',
              fileType: 'document',
              mimeType: 'application/pdf',
              storagePath: await AttachmentStorage.saveFile('old.pdf', pdf),
              fileSize: pdf.length,
              hash: '',
            ),
          ],
        ),
        ChatMessage(role: 'assistant', content: 'ok'),
        ChatMessage(role: 'user', content: 'continue'),
      ],
      maxRequestBodyBytes: 200000,
    );
    final body = jsonEncode(request.messages);
    expect(body, contains(unavailableAttachmentPlaceholder('old.tiff')));
    expect(body.contains('"type":"document"'), isTrue);
  });

  test('current image bytes can replace unsupported image metadata', () async {
    final path = await AttachmentStorage.saveFile('image.bmp', bytes);
    final image = Attachment(
      fileName: 'image.bmp',
      fileType: 'image',
      mimeType: 'image/bmp',
      storagePath: path,
      fileSize: bytes.length,
      hash: '',
    );
    final current = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
    );
    await store.write(
      AttachmentStorage.relativePath(path)!,
      current,
      replace: true,
    );
    for (final protocol in [
      const OpenAIProtocol(),
      const ResponsesProtocol(),
      const AnthropicProtocol(),
    ]) {
      final request = await protocol.buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [image]),
        ],
      );
      expect(request.messages.toString(), contains('image/png'));
      expect(request.messages.toString(), contains(base64Encode(current)));
    }
  });

  test('UTF-16 text cannot be sent as an MPEG Layer III audio frame', () async {
    final path = await AttachmentStorage.saveFile('audio.mp3', bytes);
    await store.write(
      AttachmentStorage.relativePath(path)!,
      Uint8List.fromList([0xff, 0xfe, 0x41, 0]),
      replace: true,
    );
    await expectUnavailable(
      Attachment(
        fileName: 'audio.mp3',
        fileType: 'audio',
        mimeType: 'audio/mpeg',
        storagePath: path,
        fileSize: bytes.length,
        hash: '',
      ),
    );
  });

  test('PNG replacement cannot be sent as a Word document', () async {
    final path = await AttachmentStorage.saveFile('report.docx', bytes);
    await store.write(
      AttachmentStorage.relativePath(path)!,
      img.encodePng(img.Image(width: 1, height: 1)),
      replace: true,
    );
    await expectUnavailable(
      Attachment(
        fileName: 'report.docx',
        fileType: 'document',
        mimeType:
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        storagePath: path,
        fileSize: bytes.length,
        hash: '',
      ),
    );
  });

  test('unrecognized media replacements cannot inherit old formats', () async {
    for (final (kind, ext) in [('audio', 'wav'), ('video', 'mp4')]) {
      final name = 'file.$ext';
      final path = await AttachmentStorage.saveFile(name, bytes);
      for (final payload in ['txt', 'OggS']) {
        await store.write(
          AttachmentStorage.relativePath(path)!,
          utf8.encode(payload),
          replace: true,
        );
        await expectUnavailable(
          Attachment(
            fileName: name,
            fileType: kind,
            mimeType: '$kind/$ext',
            storagePath: path,
            fileSize: bytes.length,
            hash: AttachmentStorage.computeHash(bytes),
          ),
        );
      }
    }
  });

  Future<String> videoRequest(String name, String type, Uint8List data) async {
    final video = Attachment(
      fileName: name,
      fileType: 'video',
      mimeType: type,
      storagePath: await AttachmentStorage.saveFile(name, data),
      fileSize: data.length,
      hash: AttachmentStorage.computeHash(data),
    );
    final request = await const OpenAIProtocol().buildRequest(
      history: [
        ChatMessage(role: 'user', content: '', attachments: [video]),
      ],
    );
    return jsonEncode(request.messages);
  }

  test('video EBML DocType distinguishes WebM and Matroska', () async {
    for (final (doctype, mime) in [
      ('matroska', 'video/x-matroska'),
      ('webm', 'video/webm'),
    ]) {
      final header = Uint8List.fromList([
        0x1a,
        0x45,
        0xdf,
        0xa3,
        0x83 + doctype.length,
        0x42,
        0x82,
        0x80 + doctype.length,
        ...ascii.encode(doctype),
      ]);
      final body = await videoRequest('file.mkv', 'video/x-matroska', header);
      expect(body, contains('data:$mime;base64,'));
    }
  });

  test('unknown video signature preserves an unchanged original', () async {
    final header = utf8.encode('RIFF0000AVI ');
    final body = await videoRequest('file.avi', 'video/x-msvideo', header);
    expect(body, contains('data:video/x-msvideo;base64,'));
  });

  test('audio requests use the current MP3 and WAV formats', () async {
    final path = await AttachmentStorage.saveFile('audio.wav', bytes);
    final audio = Attachment(
      fileName: 'audio.wav',
      fileType: 'audio',
      mimeType: 'audio/wav',
      storagePath: path,
      fileSize: bytes.length,
      hash: '',
    );
    for (final (signature, format) in [
      ('ID3voice', 'mp3'),
      ('RIFF0000WAVE', 'wav'),
    ]) {
      final current = Uint8List.fromList(ascii.encode(signature));
      await store.write(
        AttachmentStorage.relativePath(path)!,
        current,
        replace: true,
      );
      for (final protocol in [
        const OpenAIProtocol(),
        const ResponsesProtocol(),
      ]) {
        final request = await protocol.buildRequest(
          history: [
            ChatMessage(role: 'user', content: '', attachments: [audio]),
          ],
        );
        final part = (request.messages.single['content'] as List).last as Map;
        expect(part['input_audio'], {
          'format': format,
          'data': base64Encode(current),
        });
      }
    }
  });

  test('request media types reflect GIF and WebP replacements', () async {
    final path = await AttachmentStorage.saveFile('photo.png', bytes);
    final item = Attachment(
      fileName: 'photo.png',
      fileType: 'image',
      mimeType: 'image/png',
      fileSize: bytes.length,
      storagePath: path,
      hash: '',
    );
    for (final (signature, mime) in [
      ('GIF89a', 'image/gif'),
      ('RIFF0000WEBPVP8 ', 'image/webp'),
    ]) {
      final current = Uint8List.fromList(ascii.encode(signature));
      await store.write(
        AttachmentStorage.relativePath(path)!,
        current,
        replace: true,
      );
      final request = await const AnthropicProtocol().buildRequest(
        history: [
          ChatMessage(role: 'user', content: '', attachments: [item]),
        ],
      );
      final image = (request.messages.single['content'] as List).last as Map;
      expect(image['source'], {
        'type': 'base64',
        'media_type': mime,
        'data': base64Encode(current),
      });
    }
  });

  test(
    'batch availability shares folder scans and rechecks before publishing',
    () async {
      await store.createFolder('child');
      final paths = [
        for (var i = 0; i < 12; i++) 'item$i.txt',
        'child/real.txt',
      ];
      for (final name in paths) {
        await store.write(name, bytes);
      }
      final live = [
        for (final name in [
          ...paths,
          'absent.txt',
          'child/REAL.txt',
          'child',
          'gone/file.txt',
          '../item0.txt',
        ])
          (
            file: <String, dynamic>{'storagePath': 'attachments/$name'},
            conversation: 'chat',
          ),
      ];
      final updates = <AttachmentJson, AttachmentJson?>{};
      await AttachmentRecovery.run(
        live: live,
        apply: (changes) async => updates.addAll(changes),
      );
      expect(
        updates.keys.map((file) => file['storagePath']),
        unorderedEquals([
          'attachments/absent.txt',
          'attachments/child/REAL.txt',
          'attachments/child',
          'attachments/gone/file.txt',
          'attachments/../item0.txt',
        ]),
      );
      if (!kIsWeb) {
        expect((PathProviderPlatform.instance as _Paths).reads, lessThan(5));
      }
      await store.write('absent.txt', bytes);
      await expectLater(
        AttachmentRecovery().revalidate(updates.values),
        throwsStateError,
      );
    },
  );

  test(
    'manual recovery skips unrelated sizes before reading a candidate',
    () async {
      for (var i = 0; i < 12; i++) {
        await store.write('item$i.txt', Uint8List(10));
      }
      await store.createFolder('child');
      await store.write('child/real.txt', bytes);
      final result = await AttachmentRecovery().findCopy({
        'hash': AttachmentStorage.computeHash(bytes),
        'fileSize': bytes.length,
      });
      expect(result, bytes);
      if (!kIsWeb) {
        expect((PathProviderPlatform.instance as _Paths).reads, lessThan(5));
      }
    },
  );

  test(
      'recovery marks exact missing paths without an index and verifies repair copies',
      () async {
    final reference = <String, dynamic>{
      'storagePath': 'attachments/a.txt',
      'fileName': 'a.txt',
      'fileSize': 3,
      'hash': AttachmentStorage.computeHash(bytes),
    };
    await store.write('b.txt', bytes);
    AttachmentJson? update;
    await AttachmentRecovery.run(
      live: [(file: reference, conversation: 'chat')],
      apply: (changes) async {
        update = changes[reference];
      },
    );
    expect(update?['missingOriginal'], isTrue);
    expect(
      (await SharedPreferences.getInstance()).containsKey(
        AttachmentRecovery.indexKey,
      ),
      isFalse,
    );
    expect(await AttachmentRecovery().findCopy(reference), bytes);
    await expectLater(
      AttachmentRecovery.saveVerified(reference, changed),
      throwsFormatException,
    );
    final restored = await AttachmentRecovery.saveVerified(reference, bytes);
    expect(restored, startsWith('attachments/a'));
    reference['storagePath'] = restored;
    expect(await AttachmentRecovery.intact(reference), isTrue);
    await AttachmentStorage.deleteFile('attachments/b.txt');
    expect(await AttachmentStorage.readFile(restored), bytes);
  });
}
