import 'dart:convert';
import 'dart:typed_data';

const int maxTtsTextImportBytes = 10 * 1024 * 1024;

enum TtsTextImportError {
  unsupportedFile,
  emptyFile,
  invalidEncoding,
  tooLarge,
  readFailed,
}

class TtsTextImportException implements Exception {
  final TtsTextImportError reason;

  const TtsTextImportException(this.reason);
}

class TtsTextImportSource {
  final String name;
  final Stream<List<int>> bytes;

  const TtsTextImportSource({required this.name, required this.bytes});
}

class TtsImportedTextFile {
  final String name;
  final String text;

  const TtsImportedTextFile({required this.name, required this.text});
}

TtsImportedTextFile decodeTtsTextFile(String name, Uint8List bytes) {
  final extension = name.split('.').last.toLowerCase();
  if (extension != 'txt' && extension != 'md') {
    throw const TtsTextImportException(TtsTextImportError.unsupportedFile);
  }
  if (bytes.length > maxTtsTextImportBytes) {
    throw const TtsTextImportException(TtsTextImportError.tooLarge);
  }
  if (bytes.isEmpty) {
    throw const TtsTextImportException(TtsTextImportError.emptyFile);
  }
  late final String text;
  try {
    text = utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    throw const TtsTextImportException(TtsTextImportError.invalidEncoding);
  }
  if (text.trim().isEmpty) {
    throw const TtsTextImportException(TtsTextImportError.emptyFile);
  }
  return TtsImportedTextFile(name: name, text: text);
}

Future<TtsImportedTextFile> readTtsTextImportSource(
  TtsTextImportSource source, {
  int maxBytes = maxTtsTextImportBytes,
}) async {
  final builder = BytesBuilder(copy: false);
  var length = 0;
  try {
    await for (final chunk in source.bytes) {
      length += chunk.length;
      if (length > maxBytes) {
        throw const TtsTextImportException(TtsTextImportError.tooLarge);
      }
      builder.add(chunk);
    }
  } on TtsTextImportException {
    rethrow;
  } catch (_) {
    throw const TtsTextImportException(TtsTextImportError.readFailed);
  }
  return decodeTtsTextFile(source.name, builder.takeBytes());
}

Future<List<TtsImportedTextFile>> readTtsTextImportSources(
  List<TtsTextImportSource> sources,
) async {
  final files = <TtsImportedTextFile>[];
  var remainingBytes = maxTtsTextImportBytes;
  for (final source in sources) {
    final file = await readTtsTextImportSource(
      source,
      maxBytes: remainingBytes,
    );
    remainingBytes -= utf8.encode(file.text).length;
    files.add(file);
  }
  return files;
}

String mergeTtsImportedText(
  List<TtsImportedTextFile> files, {
  String existingText = '',
  bool replaceExisting = false,
}) {
  final importedText = files.map((file) => file.text).join('\n\n');
  if (replaceExisting || existingText.trim().isEmpty) return importedText;
  return '$existingText\n\n$importedText';
}
