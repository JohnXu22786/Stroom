import 'package:path/path.dart' as p;

/// The typed views exposed over the shared ordinary-files directory.
enum DirectoryFileKind { image, video, audio, text }

abstract final class DirectoryFileKindClassifier {
  static const _extensions = <DirectoryFileKind, Set<String>>{
    DirectoryFileKind.image: {
      'avif',
      'bmp',
      'gif',
      'heic',
      'heif',
      'jpeg',
      'jpg',
      'png',
      'svg',
      'tif',
      'tiff',
      'webp',
      'wbmp',
    },
    DirectoryFileKind.video: {
      '3gp',
      '3gpp',
      'avi',
      'divx',
      'flv',
      'm2ts',
      'm4v',
      'mkv',
      'mov',
      'mp4',
      'mpeg',
      'mpg',
      'mts',
      'ogv',
      'ts',
      'vob',
      'webm',
      'wmv',
    },
    DirectoryFileKind.audio: {
      'aac',
      'aif',
      'aiff',
      'caf',
      'flac',
      'm4a',
      'mka',
      'mp3',
      'midi',
      'mid',
      'oga',
      'ogg',
      'opus',
      'pcm',
      'ra',
      'wav',
      'weba',
      'wma',
      'wv',
    },
    DirectoryFileKind.text: {
      'bat',
      'c',
      'cfg',
      'clj',
      'cmake',
      'conf',
      'cpp',
      'css',
      'csv',
      'dart',
      'dockerfile',
      'env',
      'erl',
      'ex',
      'exs',
      'gitignore',
      'go',
      'h',
      'hcl',
      'hpp',
      'hs',
      'htm',
      'html',
      'ini',
      'java',
      'js',
      'json',
      'jsx',
      'kt',
      'less',
      'lock',
      'log',
      'lua',
      'makefile',
      'm',
      'markdown',
      'md',
      'mm',
      'mmd',
      'php',
      'pl',
      'properties',
      'ps1',
      'py',
      'r',
      'rb',
      'rs',
      'sass',
      'scala',
      'scss',
      'sh',
      'sql',
      'srt',
      'svelte',
      'swift',
      'terraform',
      'tf',
      'toml',
      'tsx',
      'txt',
      'vtt',
      'vue',
      'xml',
      'yaml',
      'yml',
      'astro',
    },
  };

  static const _textFileNames = {
    '.env',
    '.gitignore',
    'dockerfile',
    'makefile',
  };

  static String extension(String path) =>
      p.posix.extension(path).replaceFirst('.', '').toLowerCase();

  static bool matches(
    String path,
    DirectoryFileKind kind, {
    Set<String> audioPaths = const {},
  }) {
    if (audioPaths.contains(path)) return kind == DirectoryFileKind.audio;
    return _extensions[kind]!.contains(extension(path)) ||
        (kind == DirectoryFileKind.text &&
            _textFileNames.contains(p.posix.basename(path).toLowerCase()));
  }

  static bool isAudioCompanion(String path, Set<String> audioPaths) =>
      path.toLowerCase().endsWith('.txt') &&
      audioPaths.contains(path.substring(0, path.length - 4));
}
