import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;

import '../l10n/app_localizations.dart';
import '../services/directory_mode.dart';
import '../services/directory_library.dart';
import '../utils/directory_store.dart';
import '../utils/audio_utils.dart';
import '../utils/audio_source_text_saver.dart';
import '../utils/directory_file_kind.dart';
import '../utils/file_record.dart';
import '../utils/image_manifest.dart';
import '../utils/system_pick_utils.dart';
import '../utils/text_manifest.dart';
import '../utils/video_manifest.dart';
import '../utils/file_manifest.dart';
import '../widgets/file_manager_utils.dart';
import '../widgets/constrained_text.dart';
import 'audio_player_page.dart';
import 'audio_recording_page.dart';
import 'gallery_viewer_page.dart';
import 'mermaid_chart_page.dart';
import 'ocr_page.dart';
import 'text_preview_edit_page.dart';
import 'text_storage_shared.dart';
import 'tts_create_page.dart';
import 'video_gallery_shared.dart';

/// A typed action for the unified Files page's single anchored New popup.
/// The owning page supplies the popup surface and may interleave its own
/// Create Folder and generic Import Files entries with these actions.
class UnifiedFileAction {
  const UnifiedFileAction({
    required this.label,
    required this.icon,
    required this.invoke,
    this.destructive = false,
    this.semanticsLabel,
  });

  final String label;
  final IconData icon;
  final Future<void> Function() invoke;
  final bool destructive;
  final String? semanticsLabel;
}

/// Production media and document actions shared by the unified file browser.
/// All paths passed here are relative to the live `files` store.
abstract final class UnifiedFileActions {
  static const _supportedImageFormats = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'wbmp',
    'svg',
  };

  static Future<List<UnifiedFileAction>> createActions(
    BuildContext context,
    WidgetRef ref, {
    required String currentFolder,
    required Future<void> Function() onChanged,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    return [
      UnifiedFileAction(
        label: l10n.textStorageCreateNew,
        icon: Icons.note_add_outlined,
        invoke: () => _guardAction(context, () async {
          final result = await Navigator.of(context).push<String>(
            MaterialPageRoute(
              builder: (_) => TextCreatePage(initialFolder: currentFolder),
            ),
          );
          if (result != null && context.mounted) await onChanged();
        }, (strings, error) => strings.textStorageImportFailed(error)),
      ),
      UnifiedFileAction(
        label: l10n.ttsCreateTitle,
        icon: Icons.record_voice_over_outlined,
        invoke: () => _guardAction(context, () async {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => TTSCreatePage(initialFolder: currentFolder),
            ),
          );
          if (context.mounted) await onChanged();
        }, (strings, error) => strings.ttsImportFailed(error)),
      ),
      UnifiedFileAction(
        label: l10n.ttsRecord,
        icon: Icons.mic_none,
        invoke: () => _guardAction(context, () async {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => AudioRecordingPage(initialFolder: currentFolder),
            ),
          );
          if (context.mounted) await onChanged();
        }, (strings, error) => strings.ttsImportFailed(error)),
      ),
      UnifiedFileAction(
        label: l10n.galleryTakePhoto,
        icon: Icons.photo_camera_outlined,
        invoke: () => _guardAction(
          context,
          () => _captureImage(context, currentFolder, onChanged),
          (strings, error) => strings.galleryImportFailed(error),
        ),
      ),
      UnifiedFileAction(
        label: l10n.galleryImport,
        icon: Icons.add_photo_alternate_outlined,
        semanticsLabel: '${l10n.fileManagerImport} ${l10n.filesTabImages}',
        invoke: () => _guardAction(
          context,
          () => _importImages(context, currentFolder, onChanged),
          (strings, error) => strings.galleryImportFailed(error),
        ),
      ),
      UnifiedFileAction(
        label: l10n.galleryRecordVideo,
        icon: Icons.videocam_outlined,
        invoke: () => _guardAction(
          context,
          () => _captureVideo(context, currentFolder, onChanged),
          (strings, error) => strings.galleryImportFailed(error),
        ),
      ),
      UnifiedFileAction(
        label: l10n.galleryVideoPageTitle,
        icon: Icons.video_file_outlined,
        invoke: () => _guardAction(
          context,
          () => _importVideos(context, currentFolder, onChanged),
          (strings, error) => strings.galleryImportFailed(error),
        ),
      ),
      UnifiedFileAction(
        label: l10n.ttsImport,
        icon: Icons.audio_file_outlined,
        semanticsLabel: '${l10n.fileManagerImport} ${l10n.filesTabAudio}',
        invoke: () => _guardAction(
          context,
          () => _importAudio(context, currentFolder, onChanged),
          (strings, error) => strings.ttsImportFailed(error),
        ),
      ),
      UnifiedFileAction(
        label: l10n.textStorageImport,
        icon: Icons.note_add_outlined,
        semanticsLabel: '${l10n.fileManagerImport} ${l10n.filesTabText}',
        invoke: () => _guardAction(
          context,
          () => _importText(context, currentFolder, onChanged),
          (strings, error) => strings.textStorageImportFailed(error),
        ),
      ),
    ];
  }

  /// Whether the typed open path recognizes the selected file's format.
  /// Unsupported formats stay eligible for the browser's system-open fallback.
  static bool supportsOpen(String relativePath) =>
      _kindForPath(relativePath) != null;

  /// Opens a selected relative path with the production typed viewer/editor.
  /// The caller owns the row tap, generic Open command, and refresh lifecycle.
  static Future<void> open(
    BuildContext context,
    WidgetRef ref, {
    required String relativePath,
    required Future<void> Function() onChanged,
    String? expectedVersion,
    String? expectedAudioVersion,
    bool requireSnapshotVersions = false,
    bool Function()? canOpen,
  }) async {
    final store = await DirectoryMode.store('files');
    final version = await _selectedVersion(store, relativePath);
    if (version == null ||
        (expectedVersion != null && version != expectedVersion)) {
      if (expectedVersion != null &&
          context.mounted &&
          (canOpen?.call() ?? true)) {
        _showUnavailable(context);
        await onChanged();
      }
      return;
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) {
      return;
    }
    try {
      await store.stat(relativePath);
    } on DirectoryEntryUnavailable {
      if (expectedVersion != null &&
          context.mounted &&
          (canOpen?.call() ?? true)) {
        _showUnavailable(context);
        await onChanged();
      }
      return;
    }
    if (!await _isCurrent(store, relativePath, version) ||
        !(context.mounted && (canOpen?.call() ?? true))) {
      if (expectedVersion != null &&
          context.mounted &&
          (canOpen?.call() ?? true)) {
        _showUnavailable(context);
        await onChanged();
      }
      return;
    }
    final companion = await _audioCompanionForPath(relativePath);
    if (!context.mounted || !(canOpen?.call() ?? true)) return;
    if (companion == null && expectedAudioVersion != null) {
      _showUnavailable(context);
      await onChanged();
      return;
    }
    if (companion != null) {
      try {
        if (requireSnapshotVersions &&
            (expectedVersion == null || expectedAudioVersion == null)) {
          throw DirectoryEntryUnavailable(relativePath);
        }
        final primaryVersion =
            expectedAudioVersion ?? await _selectedVersion(store, companion.id);
        if (primaryVersion == null) {
          throw DirectoryEntryUnavailable(companion.id);
        }
        if (!context.mounted || !(canOpen?.call() ?? true)) return;
        await _openAudioSourceCompanion(
          context,
          companion,
          companionPath: relativePath,
          expectedCompanionVersion: expectedVersion ?? version,
          expectedPrimaryVersion: primaryVersion,
          canOpen: canOpen,
        );
      } on DirectoryEntryUnavailable {
        if (context.mounted && (canOpen?.call() ?? true)) {
          _showUnavailable(context);
        }
      }
      if (context.mounted && (canOpen?.call() ?? true)) await onChanged();
      return;
    }
    if (!context.mounted || !(canOpen?.call() ?? true)) return;
    switch (_kindForPath(relativePath)) {
      case _EntryKind.text:
        await _openText(
          context,
          relativePath,
          expectedVersion: version,
          canOpen: canOpen,
        );
        break;
      case _EntryKind.image:
        await _openImage(
          context,
          relativePath,
          expectedVersion: version,
          canOpen: canOpen,
        );
        break;
      case _EntryKind.video:
        await _openVideo(
          context,
          relativePath,
          expectedVersion: version,
          canOpen: canOpen,
        );
        break;
      case _EntryKind.audio:
        await _openAudio(
          context,
          relativePath,
          expectedVersion: version,
          canOpen: canOpen,
        );
        break;
      case null:
        return;
    }
    if ((context.mounted && (canOpen?.call() ?? true))) await onChanged();
  }

  static void _showUnavailable(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)!.taskFlowUiSelectedFilesUnavailable(1),
        ),
      ),
    );
  }

  static Future<AudioRecord?> _audioCompanionForPath(String path) async {
    if (!path.toLowerCase().endsWith('.txt')) return null;
    final audioPath = path.substring(0, path.length - '.txt'.length);
    if (!canStoreAudioSource(audioPath)) return null;
    final store = await DirectoryMode.store('files');
    final audioPaths = DirectoryFileKindClassifier.matches(
      audioPath,
      DirectoryFileKind.audio,
    )
        ? {audioPath}
        : await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
            store,
            [audioPath],
          );
    if (!audioPaths.contains(audioPath)) return null;
    return FileManifest.library.recordAt(audioPath);
  }

  static Future<void> _openAudioSourceCompanion(
    BuildContext context,
    AudioRecord record, {
    required String companionPath,
    required String expectedCompanionVersion,
    required String expectedPrimaryVersion,
    bool Function()? canOpen,
  }) async {
    final store = await DirectoryMode.store('files');
    final primaryVersion = await _selectedVersion(store, record.id);
    final companionVersion = await _selectedVersion(store, companionPath);
    if (primaryVersion != expectedPrimaryVersion ||
        companionVersion != expectedCompanionVersion) {
      throw DirectoryEntryUnavailable(companionPath);
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) return;
    // The audio page owns the source editor, version checks, and persistence.
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AudioPlayerPage(
          filePath: record.id,
          displayName: p.posix.basenameWithoutExtension(record.id),
          expectedVersion: primaryVersion,
          expectedSourceVersion: expectedCompanionVersion,
          sourceTextPath: companionPath,
        ),
      ),
    );
  }

  /// Typed open and the specialized tools historically exposed by each
  /// library's row menu. Returns no actions for a stale selection.
  static Future<List<UnifiedFileAction>> fileActions(
    BuildContext context,
    WidgetRef ref, {
    required String relativePath,
    required String expectedVersion,
    required Future<void> Function() onChanged,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final store = await DirectoryMode.store('files');
    final version = await _selectedVersion(store, relativePath);
    if (version == null || version != expectedVersion) {
      if (context.mounted) {
        _showUnavailable(context);
        await onChanged();
      }
      return const [];
    }
    try {
      await store.stat(relativePath);
    } on DirectoryEntryUnavailable {
      if (context.mounted) {
        _showUnavailable(context);
        await onChanged();
      }
      return const [];
    }
    if (!await _isCurrent(store, relativePath, version) || !context.mounted) {
      if (context.mounted) {
        _showUnavailable(context);
        await onChanged();
      }
      return const [];
    }
    final currentAudioPaths =
        await DirectoryLibrary.audioOnlySharedContainerPathsForPaths(
      store,
      [relativePath],
    );
    if (!context.mounted || !await _isCurrent(store, relativePath, version)) {
      if (context.mounted) {
        _showUnavailable(context);
        await onChanged();
      }
      return const [];
    }
    final kind = _kindForPath(relativePath, audioPaths: currentAudioPaths);
    if (kind == _EntryKind.text) return const [];
    if (kind == _EntryKind.image) {
      return [
        _action(context, l10n.imagePreviewEdit, Icons.edit_outlined, () async {
          if (await _isCurrentOrReport(
                  context, store, relativePath, version, onChanged) &&
              context.mounted) {
            await _openImage(
              context,
              relativePath,
              expectedVersion: version,
              onStale: () => _showUnavailable(context),
            );
            if (context.mounted) await onChanged();
          }
        }),
        _action(
          context,
          l10n.ocrPageTitle,
          Icons.document_scanner_outlined,
          () async {
            if (await _isCurrentOrReport(
                    context, store, relativePath, version, onChanged) &&
                context.mounted) {
              await _recognizeImage(
                context,
                relativePath,
                expectedVersion: version,
                onStale: () => _showUnavailable(context),
              );
              if (context.mounted) await onChanged();
            }
          },
        ),
      ];
    }
    if (kind == _EntryKind.video) {
      return const [];
    }
    if (kind == _EntryKind.audio) {
      final audioRecord = await FileManifest.library.recordAt(relativePath);
      final sourceText =
          audioRecord == null || !canStoreAudioSource(relativePath)
              ? ''
              : await readRegenerationText(audioRecord);
      final hasSourceText = sourceText.isNotEmpty;
      if (!context.mounted) return const [];
      return [
        if (hasSourceText)
          _action(context, l10n.ttsRegenerate, Icons.refresh, () async {
            if (await _isCurrentOrReport(
                    context, store, relativePath, version, onChanged) &&
                context.mounted) {
              final started = await _regenerateAudio(
                context,
                relativePath,
                expectedVersion: version,
              );
              if (started && context.mounted) await onChanged();
            }
          }),
      ];
    }
    return const [];
  }

  static Future<bool> _isCurrentOrReport(
    BuildContext context,
    DirectoryStore store,
    String path,
    String expectedVersion,
    Future<void> Function() onChanged,
  ) async {
    if (!context.mounted) return false;
    if (await _isCurrent(store, path, expectedVersion) && context.mounted) {
      return true;
    }
    if (context.mounted) {
      _showUnavailable(context);
      await onChanged();
    }
    return false;
  }

  static UnifiedFileAction _action(
    BuildContext context,
    String label,
    IconData icon,
    Future<void> Function() invoke,
  ) =>
      UnifiedFileAction(label: label, icon: icon, invoke: invoke);

  static Future<String?> _selectedVersion(
    DirectoryStore store,
    String path,
  ) async {
    try {
      return await store.version(path);
    } on DirectoryEntryUnavailable {
      return null;
    }
  }

  static Future<bool> _isCurrent(
    DirectoryStore store,
    String path,
    String expected,
  ) async =>
      await _selectedVersion(store, path) == expected;

  static Future<void> _openText(
    BuildContext context,
    String path, {
    String? expectedVersion,
    bool Function()? canOpen,
  }) async {
    if (_kindForPath(path) != _EntryKind.text) return;
    final record = await TextManifest.library.recordAt(path);
    if (record == null ||
        !(context.mounted && (canOpen?.call() ?? true)) ||
        (expectedVersion != null && record.fileVersion != expectedVersion)) {
      return;
    }
    final bytes = await TextManifest.library.readSelected(record);
    if (bytes == null) return;
    late final String content;
    try {
      content = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      return;
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) return;
    if (record.format == 'mmd') {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              MermaidChartPage(initialCode: content, existingRecord: record),
        ),
      );
    } else {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              TextPreviewEditPage(file: record, initialContent: content),
        ),
      );
    }
  }

  static Future<void> _openImage(
    BuildContext context,
    String path, {
    String? expectedVersion,
    bool Function()? canOpen,
    VoidCallback? onStale,
  }) async {
    if (_kindForPath(path) != _EntryKind.image) return;
    final record = await ImageManifest.library.recordAt(path);
    if (record == null ||
        (expectedVersion != null && record.fileVersion != expectedVersion)) {
      if (context.mounted) onStale?.call();
      return;
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) return;
    if (await ImageManifest.library.readSelected(record) == null) {
      if (context.mounted) onStale?.call();
      return;
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => GalleryViewerPage(images: [record])),
    );
  }

  static Future<void> _recognizeImage(
    BuildContext context,
    String path, {
    String? expectedVersion,
    VoidCallback? onStale,
  }) async {
    if (_kindForPath(path) != _EntryKind.image) return;
    final record = await ImageManifest.library.recordAt(path);
    if (record == null ||
        (expectedVersion != null && record.fileVersion != expectedVersion)) {
      if (context.mounted) onStale?.call();
      return;
    }
    final bytes = await ImageManifest.library.readSelected(record);
    if (bytes == null) {
      if (context.mounted) onStale?.call();
      return;
    }
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OcrPage(
          initialImages: [
            SelectedImage(
              bytes: bytes,
              format: record.format,
              sourceName: p.posix.basename(path),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _openVideo(
    BuildContext context,
    String path, {
    String? expectedVersion,
    bool Function()? canOpen,
  }) async {
    final store = await DirectoryMode.store('files');
    final version = await _selectedVersion(store, path);
    if (version == null ||
        !(context.mounted && (canOpen?.call() ?? true)) ||
        (expectedVersion != null && version != expectedVersion)) {
      return;
    }
    late final String? resolved;
    try {
      resolved = await store.nativePath(path);
    } on DirectoryEntryUnavailable {
      return;
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => VideoPlayerPage(
          filePath: resolved ?? (kIsWeb ? 'files/$path' : path),
          displayName: p.posix.basename(path),
          isCurrent: () async => await store.version(path) == version,
        ),
      ),
    );
  }

  static Future<void> _openAudio(
    BuildContext context,
    String path, {
    String? expectedVersion,
    bool Function()? canOpen,
  }) async {
    final store = await DirectoryMode.store('files');
    final version = await _selectedVersion(store, path);
    if (version == null ||
        !(context.mounted && (canOpen?.call() ?? true)) ||
        (expectedVersion != null && version != expectedVersion)) {
      return;
    }
    if (!(context.mounted && (canOpen?.call() ?? true))) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AudioPlayerPage(
          filePath: path,
          displayName: p.posix.basenameWithoutExtension(path),
          expectedVersion: version,
        ),
      ),
    );
  }

  static Future<bool> _regenerateAudio(
    BuildContext context,
    String path, {
    required String expectedVersion,
  }) async {
    final record = await FileManifest.library.recordAt(path);
    if (record == null ||
        !context.mounted ||
        record.fileVersion != expectedVersion) {
      if (context.mounted) _showUnavailable(context);
      return false;
    }
    final l10n = AppLocalizations.of(context)!;
    final choice = await showDialog<_RegenerationChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: ConstrainedText(
          l10n.ttsConfirmRegenerate,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.ttsRegenerateConfirmFile(record.name)),
            const SizedBox(height: 12),
            Text(l10n.ttsRegenerateOverwrite),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: ConstrainedText(l10n.cancel, maxLines: 1),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _RegenerationChoice.saveAs),
            child: ConstrainedText(l10n.imageEditorSaveAs, maxLines: 1),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, _RegenerationChoice.overwrite),
            child: ConstrainedText(l10n.ttsRegenerate, maxLines: 1),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return false;
    late final String version;
    late final String sourceText;
    try {
      version = await FileManifest.library.replacementVersion(record);
      sourceText = await readRegenerationText(record);
      if (await FileManifest.library.replacementVersion(record) != version) {
        throw StateError('Stale regeneration source');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.taskFlowUiSelectedFilesUnavailable(1))),
        );
      }
      return false;
    }
    if (sourceText.isEmpty || !context.mounted) return false;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TTSCreatePage(
          initialText: sourceText,
          isOverwrite: choice == _RegenerationChoice.overwrite,
          originalTitle: record.name,
          replaceRecordId:
              choice == _RegenerationChoice.overwrite ? record.id : null,
          replaceVersion:
              choice == _RegenerationChoice.overwrite ? version : null,
          initialFolder: record.folder,
        ),
      ),
    );
    return true;
  }

  static Future<void> _captureImage(
    BuildContext context,
    String folder,
    Future<void> Function() changed,
  ) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.camera);
    if (picked == null) return;
    if (!context.mounted) return;
    if (!await _requireDestinationFolder(context, folder)) return;
    if (!context.mounted) return;
    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) return;
    final ext = p.extension(picked.name).replaceFirst('.', '').toLowerCase();
    final format = ext.isEmpty ? 'jpg' : ext;
    if (!_supportedImageFormats.contains(format)) {
      if (!context.mounted) return;
      final message =
          AppLocalizations.of(context)!.galleryUnsupportedImportFormat(format);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await ImageManifest.library.save(
      folder,
      p.basenameWithoutExtension(sanitizeFileName(picked.name)),
      format,
      bytes,
    );
    if (context.mounted) await changed();
  }

  static Future<void> _captureVideo(
    BuildContext context,
    String folder,
    Future<void> Function() changed,
  ) async {
    final picked = await ImagePicker().pickVideo(source: ImageSource.camera);
    if (picked == null) return;
    if (!context.mounted) return;
    if (!await _requireDestinationFolder(context, folder)) return;
    if (!context.mounted) return;
    await _saveVideoBytes(picked.name, await picked.readAsBytes(), folder);
    if (context.mounted) await changed();
  }

  static Future<void> _importImages(
    BuildContext context,
    String folder,
    Future<void> Function() changed,
  ) async {
    final files = await pickGalleryMedia(
      GalleryMediaKind.image,
      context: context,
    );
    if (files.isEmpty) return;
    if (!context.mounted) return;
    if (!await _requireDestinationFolder(context, folder)) return;
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context)!;
    var savedAny = false;
    String? failure;
    for (final item in files) {
      try {
        final bytes = await item.readAsBytes();
        if (bytes.isEmpty) continue;
        final name = sanitizeFileName(item.name);
        final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
        final format = ext.isEmpty ? 'jpg' : ext;
        if (!_supportedImageFormats.contains(format)) {
          failure ??= l10n.galleryUnsupportedImportFormat(format);
          continue;
        }
        await ImageManifest.library.save(
          folder,
          p.basenameWithoutExtension(name),
          format,
          bytes,
        );
        savedAny = true;
      } catch (error) {
        failure ??= error.toString();
      }
    }
    if (!context.mounted) return;
    await _finishImport(
      context,
      savedAny: savedAny,
      failure: failure,
      changed: changed,
      failureText: (l10n, error) => l10n.galleryImportFailed(error),
    );
  }

  static Future<void> _importVideos(
    BuildContext context,
    String folder,
    Future<void> Function() changed,
  ) async {
    final files = await pickGalleryMedia(
      GalleryMediaKind.video,
      context: context,
    );
    if (files.isEmpty) return;
    if (!context.mounted) return;
    if (!await _requireDestinationFolder(context, folder)) return;
    if (!context.mounted) return;
    var savedAny = false;
    String? failure;
    for (final item in files) {
      try {
        final bytes = await item.readAsBytes();
        if (bytes.isEmpty) continue;
        await _saveVideoBytes(item.name, bytes, folder);
        savedAny = true;
      } catch (error) {
        failure ??= error.toString();
      }
    }
    if (!context.mounted) return;
    await _finishImport(
      context,
      savedAny: savedAny,
      failure: failure,
      changed: changed,
      failureText: (l10n, error) => l10n.galleryImportFailed(error),
    );
  }

  static Future<void> _saveVideoBytes(
    String fileName,
    Uint8List bytes,
    String folder,
  ) async {
    if (bytes.isEmpty) return;
    final name = sanitizeFileName(fileName);
    final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
    await VideoManifest.library.save(
      folder,
      p.basenameWithoutExtension(name),
      ext.isEmpty ? 'mp4' : ext,
      bytes,
    );
  }

  static Future<void> _importAudio(
    BuildContext context,
    String folder,
    Future<void> Function() changed,
  ) async {
    final files = await FilePicker.pickFiles(type: FileType.audio);
    if (files.isEmpty) return;
    if (!context.mounted) return;
    if (!await _requireDestinationFolder(context, folder)) return;
    if (!context.mounted) return;
    var savedAny = false;
    String? failure;
    for (final item in files) {
      try {
        final bytes = await item.readAsBytes();
        if (bytes.isEmpty) continue;
        final name = sanitizeFileName(item.name);
        final detected = detectAudioFormat(bytes);
        final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
        final format = detected == 'pcm'
            ? (ext.isEmpty ? 'wav' : ext)
            : normalizeAudioFormat(detected);
        await FileManifest.library.save(
          folder,
          p.basenameWithoutExtension(name),
          format,
          bytes,
        );
        savedAny = true;
      } catch (error) {
        failure ??= error.toString();
      }
    }
    if (!context.mounted) return;
    await _finishImport(
      context,
      savedAny: savedAny,
      failure: failure,
      changed: changed,
      failureText: (l10n, error) => l10n.ttsImportFailed(error),
    );
  }

  static Future<void> _importText(
    BuildContext context,
    String folder,
    Future<void> Function() changed,
  ) async {
    const formats = [
      'txt',
      'md',
      'mmd',
      'html',
      'json',
      'xml',
      'csv',
      'yaml',
      'yml',
      'toml',
      'ini',
      'cfg',
      'log',
      'env',
    ];
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: formats,
    );
    if (files.isEmpty) return;
    if (!context.mounted) return;
    if (!await _requireDestinationFolder(context, folder)) return;
    if (!context.mounted) return;
    var savedAny = false;
    String? failure;
    for (final item in files) {
      try {
        final bytes = await item.readAsBytes();
        utf8.decode(bytes);
        final name = sanitizeFileName(item.name);
        final ext = p.extension(name).replaceFirst('.', '').toLowerCase();
        await TextManifest.library.save(
          folder,
          p.basenameWithoutExtension(name),
          ext,
          bytes,
        );
        savedAny = true;
      } catch (error) {
        failure ??= error.toString();
      }
    }
    if (!context.mounted) return;
    if (savedAny) await changed();
    if (failure != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.textStorageImportFailed(failure),
          ),
        ),
      );
    }
  }

  static Future<void> _finishImport(
    BuildContext context, {
    required bool savedAny,
    required String? failure,
    required Future<void> Function() changed,
    required String Function(AppLocalizations, String) failureText,
  }) async {
    if (!context.mounted) return;
    if (savedAny) await changed();
    if (failure != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failureText(AppLocalizations.of(context)!, failure)),
        ),
      );
    }
  }

  static Future<void> _guardAction(
    BuildContext context,
    Future<void> Function() action,
    String Function(AppLocalizations, String) failureText,
  ) async {
    try {
      await action();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failureText(AppLocalizations.of(context)!, error.toString()),
          ),
        ),
      );
    }
  }

  static _EntryKind? _kindForPath(
    String path, {
    Set<String> audioPaths = const {},
  }) {
    if (audioPaths.contains(path)) return _EntryKind.audio;
    if (DirectoryFileKindClassifier.matches(path, DirectoryFileKind.text)) {
      return _EntryKind.text;
    }
    if (DirectoryFileKindClassifier.matches(path, DirectoryFileKind.image)) {
      final format = p.extension(path).replaceFirst('.', '').toLowerCase();
      if (_supportedImageFormats.contains(format)) return _EntryKind.image;
    }
    if (DirectoryFileKindClassifier.matches(path, DirectoryFileKind.video)) {
      return _EntryKind.video;
    }
    if (DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio)) {
      return _EntryKind.audio;
    }
    return null;
  }

  static Future<bool> _folderExists(String folder) async {
    if (folder.isEmpty) return true;
    if (!DirectoryStore.isValidPath(folder)) return false;
    try {
      final store = await DirectoryMode.store('files');
      var parent = '';
      for (final segment in folder.split('/')) {
        final target = parent.isEmpty ? segment : '$parent/$segment';
        final entries = await store.list(parent);
        if (!entries.any((entry) => entry.path == target && entry.isFolder)) {
          return false;
        }
        parent = target;
      }
      return true;
    } on DirectoryEntryUnavailable {
      return false;
    }
  }

  static Future<bool> _requireDestinationFolder(
    BuildContext context,
    String folder,
  ) async {
    if (await _folderExists(folder)) return true;
    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)!.taskFlowUiSelectedFilesUnavailable(1),
        ),
      ),
    );
    return false;
  }
}

enum _EntryKind { text, image, video, audio }

enum _RegenerationChoice { overwrite, saveAs }
