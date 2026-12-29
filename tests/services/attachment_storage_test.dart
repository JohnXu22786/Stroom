import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/services/storage_service.dart';

/// 测试用 PathProvider：把"应用文档目录"指向临时目录，让
/// AttachmentStorage 的磁盘读写落到真实临时文件上（无需平台通道）。
class _FakePathProviderPlatform extends PathProviderPlatform {
  _FakePathProviderPlatform(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => root;

  @override
  Future<String> getTemporaryPath() async => root;
}

void main() {
  late Directory tmpRoot;

  setUp(() {
    AppStorage.resetCache();
    AttachmentStorage.directoryMode = false;
    tmpRoot = Directory.systemTemp.createTempSync('stroom_att_storage_test_');
    PathProviderPlatform.instance = _FakePathProviderPlatform(tmpRoot.path);
  });

  tearDown(() {
    AppStorage.resetCache();
    try {
      tmpRoot.deleteSync(recursive: true);
    } catch (_) {
      // 非关键清理
    }
  });

  group('AttachmentStorage 保存路径唯一性', () {
    test('同一毫秒保存相同内容仍生成独立路径', () async {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);
      AttachmentStorage.nowForTesting =
          () => DateTime.fromMillisecondsSinceEpoch(123456789);
      try {
        final normalPaths = await Future.wait(List.generate(
          8,
          (_) => AttachmentStorage.saveFile('photo.png', bytes),
        ));
        final editedPaths = await Future.wait(List.generate(
          8,
          (_) => AttachmentStorage.saveEditedFile('photo.png', bytes),
        ));

        expect(normalPaths.toSet(), hasLength(normalPaths.length));
        expect(editedPaths.toSet(), hasLength(editedPaths.length));

        await AttachmentStorage.deleteFile(normalPaths.first);
        expect(await AttachmentStorage.readFile(normalPaths.last), bytes,
            reason: '删除一个普通附件不能删除另一个相同内容附件');
        await AttachmentStorage.deleteFile(editedPaths.first);
        expect(await AttachmentStorage.readFile(editedPaths.last), bytes,
            reason: '删除一个编辑后附件不能删除另一个相同内容附件');
      } finally {
        AttachmentStorage.resetNowForTesting();
      }
    });
  });

  group('AttachmentStorage 编辑后附件存储', () {
    test('saveEditedFile stores in the attachment root and reads back',
        () async {
      final edited = Uint8List.fromList(List.generate(1024, (i) => i % 251));

      final path = await AttachmentStorage.saveEditedFile('photo.jpg', edited);

      expect(path.startsWith('attachments/'), isTrue,
          reason: 'edited attachments use the ordinary attachment directory');
      final onDisk =
          File(p.join(tmpRoot.path, 'attachments', p.basename(path)));
      expect(await onDisk.exists(), isTrue, reason: '文件必须落在附件存储目录（而非系统临时目录）');

      final readBack = await AttachmentStorage.readFile(path);
      expect(readBack, isNotNull);
      expect(readBack, edited);
    });

    test('saveEditedFile 路径与普通附件同目录（可被统一 readFile/deleteFile 处理）', () async {
      final normal = await AttachmentStorage.saveFile(
          'a.png', Uint8List.fromList([1, 2, 3]));
      final edited = await AttachmentStorage.saveEditedFile(
          'a.png', Uint8List.fromList([4, 5, 6]));

      expect(p.dirname(normal), 'attachments');
      expect(p.dirname(edited), 'attachments');
      // 两者都通过 basename 解析到附件目录
      final normalFile =
          File(p.join(tmpRoot.path, 'attachments', p.basename(normal)));
      final editedFile =
          File(p.join(tmpRoot.path, 'attachments', p.basename(edited)));
      expect(await normalFile.exists(), isTrue);
      expect(await editedFile.exists(), isTrue);
    });

    test('deleteFile 删除编辑后附件（消息删除时的清理路径）', () async {
      final path = await AttachmentStorage.saveEditedFile(
          'photo.png', Uint8List.fromList([9, 9, 9]));

      expect(await AttachmentStorage.readFile(path), isNotNull);

      final deleted = await AttachmentStorage.deleteFile(path);

      expect(deleted, isTrue);
      expect(await AttachmentStorage.readFile(path), isNull);
    });

    test('readFile 对不存在的 temp_edited 路径返回 null', () async {
      final result = await AttachmentStorage.readFile('temp_edited/ghost.png');
      expect(result, isNull);
    });
  });

  group('AttachmentStorage 压缩缓存操作', () {
    test('compressed image cache operations are no-ops in directory storage',
        () async {
      final bytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      for (final conversationId in ['conv-a', 'conv-b']) {
        expect(
          await AttachmentStorage.saveCompressedImage(
            conversationId: conversationId,
            hash: 'same-hash',
            bytes: bytes,
            mimeType: 'image/jpeg',
          ),
          isNull,
        );
        expect(
          await AttachmentStorage.readCompressedImage(
            conversationId: conversationId,
            hash: 'same-hash',
          ),
          isNull,
        );
        expect(
          await AttachmentStorage.deleteCompressedImage(
            conversationId: conversationId,
            hash: 'same-hash',
          ),
          isFalse,
        );
      }
      expect(
        await Directory(p.join(tmpRoot.path, 'attachments', 'temp_compressed'))
            .exists(),
        isFalse,
        reason: 'ordinary attachment storage does not materialize cache trees',
      );
    });

    test('路径遍历 conversationId 不能保存、读取或删除缓存根目录外文件', () async {
      final outsideDir = Directory(p.join(tmpRoot.path, 'outside'));
      await outsideDir.create(recursive: true);
      final outsideFile = File(p.join(outsideDir.path, 'hash.jpg'));
      final originalBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      await outsideFile.writeAsBytes(originalBytes);

      final savedPath = await AttachmentStorage.saveCompressedImage(
        conversationId: '../../outside',
        hash: 'hash',
        bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1]),
        mimeType: 'image/jpeg',
      );
      final read = await AttachmentStorage.readCompressedImage(
          conversationId: '../../outside', hash: 'hash');
      final deleted = await AttachmentStorage.deleteCompressedImage(
          conversationId: '../../outside', hash: 'hash');

      expect(savedPath, isNull);
      expect(read, isNull);
      expect(deleted, isFalse);
      expect(await outsideFile.readAsBytes(), originalBytes,
          reason: '缓存操作不能覆盖或删除缓存根目录外的文件');
    });

    test('路径遍历 hash 不能保存、读取或删除对话缓存目录外文件', () async {
      final outsideDir = Directory(p.join(tmpRoot.path, 'attachments'));
      await outsideDir.create(recursive: true);
      final outsideFile = File(p.join(outsideDir.path, 'outside.jpg'));
      final originalBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      await outsideFile.writeAsBytes(originalBytes);
      const traversalHash = '../../outside';

      final savedPath = await AttachmentStorage.saveCompressedImage(
        conversationId: 'conv-1',
        hash: traversalHash,
        bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1]),
        mimeType: 'image/jpeg',
      );
      final read = await AttachmentStorage.readCompressedImage(
          conversationId: 'conv-1', hash: traversalHash);
      final deleted = await AttachmentStorage.deleteCompressedImage(
          conversationId: 'conv-1', hash: traversalHash);

      expect(savedPath, isNull);
      expect(read, isNull);
      expect(deleted, isFalse);
      expect(await outsideFile.readAsBytes(), originalBytes,
          reason: 'hash 不能覆盖或删除对话缓存目录外的文件');
    });

    test('路径遍历 conversationId 不能递归删除缓存根目录外目录', () async {
      final outsideDir = Directory(p.join(tmpRoot.path, 'outside'));
      await outsideDir.create(recursive: true);
      final marker = File(p.join(outsideDir.path, 'keep.txt'));
      await marker.writeAsString('keep');

      await AttachmentStorage.deleteConversationCompressedImages(
          '../../outside');

      expect(await marker.exists(), isTrue, reason: '删除对话缓存不能递归删除缓存根目录外目录');
    });

    test('conversationId / hash 缺失时保存与删除均为 no-op', () async {
      final path = await AttachmentStorage.saveCompressedImage(
        conversationId: null,
        hash: 'h',
        bytes: Uint8List.fromList([1, 2, 3]),
        mimeType: 'image/jpeg',
      );
      expect(path, isNull);
      expect(
          await AttachmentStorage.readCompressedImage(
              conversationId: null, hash: 'h'),
          isNull);
      expect(
          await AttachmentStorage.deleteCompressedImage(
              conversationId: null, hash: 'h'),
          isFalse);
    });
  });
}
