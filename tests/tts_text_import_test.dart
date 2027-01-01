import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/utils/tts_text_import.dart';

void main() {
  test('decodes supported UTF-8 files and rejects invalid inputs', () {
    final txt = decodeTtsTextFile(
      'one.txt',
      Uint8List.fromList(utf8.encode('你好')),
    );
    final markdown = decodeTtsTextFile(
      'two.MD',
      Uint8List.fromList(utf8.encode('# title')),
    );
    expect((txt.name, txt.text), ('one.txt', '你好'));
    expect((markdown.name, markdown.text), ('two.MD', '# title'));
    expect(
      () => decodeTtsTextFile('audio.wav', Uint8List.fromList([1])),
      throwsA(
        isA<TtsTextImportException>().having(
          (error) => error.reason,
          'reason',
          TtsTextImportError.unsupportedFile,
        ),
      ),
    );
    expect(
      () => decodeTtsTextFile('empty.txt', Uint8List(0)),
      throwsA(
        isA<TtsTextImportException>().having(
          (error) => error.reason,
          'reason',
          TtsTextImportError.emptyFile,
        ),
      ),
    );
    expect(
      () => decodeTtsTextFile('bad.txt', Uint8List.fromList([0xc3, 0x28])),
      throwsA(
        isA<TtsTextImportException>().having(
          (error) => error.reason,
          'reason',
          TtsTextImportError.invalidEncoding,
        ),
      ),
    );
  });

  test(
    'merges files in current order and preserves append or replace intent',
    () {
      const files = [
        TtsImportedTextFile(name: 'first.txt', text: 'first'),
        TtsImportedTextFile(name: 'second.md', text: 'second'),
      ];
      expect(
        mergeTtsImportedText(files, existingText: 'draft'),
        'draft\n\nfirst\n\nsecond',
      );
      expect(
        mergeTtsImportedText(files, replaceExisting: true),
        'first\n\nsecond',
      );
      expect(
        mergeTtsImportedText(const [
          TtsImportedTextFile(
            name: 'notes.md',
            text: '# title\n\n  - item  \n',
          ),
        ], existingText: 'existing\n'),
        'existing\n\n\n# title\n\n  - item  \n',
      );
    },
  );

  test('bounds streamed file reads before collecting the full file', () async {
    final chunks = Stream<List<int>>.fromIterable([
      List<int>.filled(maxTtsTextImportBytes, 0x61),
      [0x62],
    ]);

    await expectLater(
      readTtsTextImportSource(
        TtsTextImportSource(name: 'large.txt', bytes: chunks),
      ),
      throwsA(
        isA<TtsTextImportException>().having(
          (error) => error.reason,
          'reason',
          TtsTextImportError.tooLarge,
        ),
      ),
    );
  });
}
