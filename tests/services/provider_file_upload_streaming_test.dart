import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/providers/chat_api_provider.dart';

class _UploadAdapter implements HttpClientAdapter {
  Uint8List? body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    body = Uint8List.fromList(bytes);
    return ResponseBody.fromString(
      '{"id":"file-test"}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('OpenAI PDF upload streams a path-backed multipart file', () async {
    final directory = await Directory.systemTemp.createTemp('stroom-upload-');
    final file = File('${directory.path}/large.pdf');
    final contents = Uint8List.fromList(
      List<int>.generate(400000, (i) => i % 251),
    );
    await file.writeAsBytes(contents);
    final adapter = _UploadAdapter();
    final dio = Dio()..httpClientAdapter = adapter;
    final provider = OpenAICompatibleChatProvider(
      baseUrl: 'https://api.openai.com/v1/chat/completions',
      apiKey: 'test-key',
      dio: dio,
    );

    expect(await provider.uploadPdfFile(file.path, 'large.pdf'), 'file-test');
    final request = latin1.decode(adapter.body!);
    expect(request, contains('purpose'));
    expect(request, contains('expires_after[seconds]'));
    expect(
      adapter.body,
      contains(0x25),
    ); // PDF file bytes traveled in multipart.
    await directory.delete(recursive: true);
  });
}
