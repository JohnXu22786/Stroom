import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../widgets/constrained_text.dart';
import '../../services/directory_mode.dart';
import '../../task_flow/models/flow_payload.dart';
import '../../task_flow/services/flow_temporary_artifact_storage.dart';
import '../../catcatch/models/media_kind.dart';
import '../../utils/text_manifest.dart';
import '../../utils/file_record.dart';
import '../audio_player_page.dart';
import '../text_preview_edit_page.dart';
import '../video_gallery_shared.dart';

final Set<String> _textExtensions = {
  'txt',
  'md',
  'json',
  'xml',
  'csv',
  'log',
  'yaml',
  'yml',
  'ini',
  'cfg',
  'bat',
  'sh',
  'ps1',
  'py',
  'js',
  'jsx',
  'tsx',
  'html',
  'htm',
  'css',
  'scss',
  'sass',
  'less',
  'dart',
  'java',
  'cpp',
  'h',
  'hpp',
  'c',
  'sql',
  'rb',
  'php',
  'pl',
  'rs',
  'go',
  'swift',
  'kt',
  'toml',
  'lock',
  'env',
  'gitignore',
  'makefile',
  'cmake',
  'dockerfile',
  'conf',
  'properties',
  'm',
  'mm',
  'r',
  'scala',
  'clj',
  'lua',
  'hs',
  'erl',
  'ex',
  'exs',
  'vue',
  'svelte',
  'astro',
  'terraform',
  'tf',
  'hcl',
};

final Set<String> _textFileNames = {
  '.env',
  '.gitignore',
  'dockerfile',
  'makefile',
};

final Set<String> _videoExtensions = {
  'mp4',
  'mkv',
  'avi',
  'mov',
  'wmv',
  'flv',
  'webm',
  'm4v',
  '3gp',
  '3gpp',
  'ogv',
  'ts',
  'mts',
  'm2ts',
  'vob',
  'divx',
};

final Set<String> _audioExtensions = {
  'mp3',
  'wav',
  'm4a',
  'mka',
  'aac',
  'opus',
  'ogg',
  'oga',
  'weba',
  'flac',
  'wma',
  'aiff',
  'aif',
  'pcm',
  'wv',
  'caf',
  'ra',
  'mid',
  'midi',
};

enum FileOpenKind { text, video, audio, system }

bool shouldAbortFileOpenForMissingFile({
  required bool isWeb,
  required bool Function() existsSync,
}) {
  if (isWeb) return false;
  return !existsSync();
}

Future<Uint8List?> readFileBytesForOpen(
  String filePath, {
  required bool isWeb,
}) =>
    isWeb
        ? TextManifest.readFile(_textManifestFileName(filePath))
        : File(filePath).readAsBytes();

String _textManifestFileName(String filePath) {
  const webTextPrefix = 'texts/';
  return filePath.startsWith(webTextPrefix)
      ? filePath.substring(webTextPrefix.length)
      : filePath;
}

/// Some containers can contain either audio or video. Probe their saved bytes
/// instead of treating their extensions as a media kind.
Future<FileOpenKind> fileOpenKind(String filePath, {bool? isWeb}) async {
  final isWebPlatform = isWeb ?? kIsWeb;
  if (_textFileNames.contains(p.basename(filePath).toLowerCase())) {
    return FileOpenKind.text;
  }
  final ext = p.extension(filePath).replaceAll('.', '').toLowerCase();
  if (_textExtensions.contains(ext)) return FileOpenKind.text;
  if (const {'mov', 'flv', 'avi', 'mpeg', 'mpg'}.contains(ext)) {
    // The native probe reads the saved file with dart:io. On web, route these
    // ambiguous containers to the browser video player instead.
    if (isWebPlatform) return FileOpenKind.video;
    try {
      final kind = await catCatchMediaKindFromPath(filePath);
      if (kind == CatCatchMediaKind.audio) return FileOpenKind.audio;
    } catch (_) {
      // Keep the extension-based video fallback when probing is unavailable.
    }
    return FileOpenKind.video;
  }
  if (_videoExtensions.contains(ext)) return FileOpenKind.video;
  if (_audioExtensions.contains(ext)) return FileOpenKind.audio;
  return FileOpenKind.system;
}

/// Open a file with the appropriate built-in viewer based on file extension.
///
/// - Text files → [TextPreviewEditPage]
/// - Video files → [VideoPlayerPage]
/// - Audio files → [AudioPlayerPage]
/// - Other files → OS default application
Future<void> openFile(
  String filePath,
  BuildContext context, {
  String? expectedVersion,
  FlowTemporaryArtifact? checkpoint,
  bool Function()? canOpen,
  Future<void> Function(String filePath, BuildContext context)? systemOpener,
}) async {
  FileOpenKind? kind;
  try {
    if (checkpoint != null && checkpoint.reference != filePath) {
      throw const FileSystemException();
    }
    String? library;
    String? relative;

    final entry = await DirectoryMode.locate(filePath);
    library = entry?.root;
    relative = entry?.relative;
    if (filePath.isEmpty ||
        (expectedVersion != null &&
            await DirectoryMode.version(filePath) != expectedVersion)) {
      throw const FileSystemException();
    }
    if (entry != null) {
      expectedVersion ??=
          await (await DirectoryMode.store(entry.root)).version(entry.relative);
    }

    if (shouldAbortFileOpenForMissingFile(
      isWeb: kIsWeb,
      existsSync: () => File(filePath).existsSync(),
    )) {
      throw const FileSystemException();
    }

    kind = switch (library) {
      'tts_audio' => FileOpenKind.audio,
      'videos' => FileOpenKind.video,
      'texts' => FileOpenKind.text,
      _ => await fileOpenKind(filePath),
    };
    if (!context.mounted || !(canOpen?.call() ?? true)) return;
    switch (kind) {
      case FileOpenKind.text:
        await _openTextFile(
          filePath,
          context,
          library == 'texts' ? relative : null,
          expectedVersion,
          checkpoint,
        );
      case FileOpenKind.video:
        await _openVideoFile(filePath, context, expectedVersion);
      case FileOpenKind.audio:
        await _openAudioFile(
          checkpoint == null &&
                  (library == 'tts_audio' ||
                      (DirectoryMode.unified && library == 'files'))
              ? relative!
              : filePath,
          context,
          checkpoint,
          expectedVersion,
        );
      case FileOpenKind.system:
        await (systemOpener ?? openSystemFile)(filePath, context);
    }
  } catch (e) {
    if (context.mounted && (canOpen?.call() ?? true)) {
      final strings = AppLocalizations.of(context);
      if (strings != null) {
        final message = kind == FileOpenKind.system
            ? strings.fileManagerOpenFailed(e.toString())
            : strings.taskFlowUiSelectedFilesUnavailable(1);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
    debugPrint('Failed to open file: $e');
  }
}

Future<void> _openTextFile(
  String filePath,
  BuildContext context,
  String? relative,
  String? expectedVersion,
  FlowTemporaryArtifact? checkpoint,
) async {
  try {
    final stat = relative == null
        ? null
        : await (await TextManifest.library.store).stat(relative);
    // Async read — a multi-MB transcript must not block the UI thread.
    final bytes = checkpoint != null
        ? await FlowTemporaryArtifactStorage.read(checkpoint)
        : relative == null
            ? await readFileBytesForOpen(filePath, isWeb: kIsWeb)
            : await TextManifest.readFile(relative);
    if (bytes == null) throw FileSystemException('File not found', filePath);
    if (!(context.mounted)) return;
    final content = utf8.decode(bytes);
    final name = p.basenameWithoutExtension(filePath);
    final hash = '';
    final record = TextRecord(
      id: relative,
      folder: relative != null && relative.contains('/')
          ? p.posix.dirname(relative)
          : '',
      name: name,
      hash: hash,
      format: p.extension(filePath).replaceAll('.', ''),
      createdAt: stat?.modified ??
          (kIsWeb ? DateTime.now() : File(filePath).statSync().changed),
      size: bytes.length,
      textLength: content.length,
    );
    if (relative != null &&
        ((expectedVersion != null && expectedVersion != record.fileVersion) ||
            await (await TextManifest.library.store).version(relative) !=
                record.fileVersion)) {
      throw FileSystemException('File changed', filePath);
    }
    if (!(context.mounted)) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TextPreviewEditPage(
          file: record,
          initialContent: content,
          registerRecordOnSave: relative == null,
        ),
      ),
    );
  } catch (e) {
    if (relative != null || checkpoint != null) rethrow;
    debugPrint('Failed to open text file: $e');
    if (!(kIsWeb)) await openWithOsDefault(filePath);
  }
}

Future<void> _openVideoFile(
  String filePath,
  BuildContext context,
  String? expectedVersion,
) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => VideoPlayerPage(
        filePath: filePath,
        displayName: p.basename(filePath),
        isCurrent: expectedVersion == null
            ? null
            : () async =>
                await DirectoryMode.version(filePath) == expectedVersion,
      ),
    ),
  );
}

Future<void> _openAudioFile(
  String filePath,
  BuildContext context,
  FlowTemporaryArtifact? checkpoint,
  String? expectedVersion,
) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AudioPlayerPage(
        checkpoint: checkpoint,
        expectedVersion: expectedVersion,
        filePath: filePath,
        displayName: p.basenameWithoutExtension(filePath),
      ),
    ),
  );
}

Future<void> openSystemFile(String filePath, BuildContext context) async {
  if (kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    final strings = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: ConstrainedText(
          strings.fileManagerUnsupportedOpen,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    return;
  }
  await openWithOsDefault(filePath, rethrowOnFailure: true);
}

// The Windows url_launcher plugin decodes file URI escapes
// before calling ShellExecuteW. Never send filenames through a command shell.
Future<void> openWindowsFile(
  String path, {
  Future<bool> Function(Uri) launch = launchUrl,
}) async {
  if (!await launch(Uri.file(path, windows: true))) {
    throw FileSystemException('Could not open file', path);
  }
}

Future<void> openWithOsDefault(
  String filePath, {
  Future<void> Function(String filePath)? launch,
  bool rethrowOnFailure = false,
}) async {
  try {
    if (launch != null) {
      await launch(filePath);
    } else if (Platform.isWindows) {
      await openWindowsFile(filePath);
    } else if (Platform.isMacOS && !rethrowOnFailure) {
      await Process.start('open', [filePath], mode: ProcessStartMode.detached);
    } else if (Platform.isMacOS) {
      final result = await Process.run('open', [filePath]);
      if (result.exitCode != 0) {
        throw ProcessException(
          'open',
          [filePath],
          'OS opener exited with code ${result.exitCode}: ${result.stderr}',
          result.exitCode,
        );
      }
    } else if (!rethrowOnFailure) {
      await Process.start(
          'xdg-open',
          [
            filePath,
          ],
          mode: ProcessStartMode.detached);
    } else {
      final result = await Process.run('xdg-open', [filePath]);
      if (result.exitCode != 0) {
        throw ProcessException(
          'xdg-open',
          [filePath],
          'OS opener exited with code ${result.exitCode}: ${result.stderr}',
          result.exitCode,
        );
      }
    }
  } catch (e) {
    debugPrint('Failed to open file with OS default: $e');
    if (rethrowOnFailure) rethrow;
  }
}
