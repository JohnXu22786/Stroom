import '../../../utils/video_preview.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../../utils/file_record.dart';

import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/utils/video_manifest.dart';
import 'package:stroom/widgets/app_media_picker_dialog.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// Result from the video picker containing both the record and its data bytes.
class VideoPickerResult {
  final VideoRecord record;
  final Uint8List bytes;

  const VideoPickerResult({required this.record, required this.bytes});
}

/// Shows a dialog for selecting videos from the app's internal album.
///
/// Supports folder navigation. When [multiSelect] is true (default), allows
/// selecting multiple videos and returns a list of [VideoPickerResult].
/// When false, returns a list with at most one entry.
/// Returns null if the user cancels.
///
/// This is now a thin wrapper over the unified [showMediaPickerDialog].
Future<List<VideoPickerResult>?> showAppVideoPickerDialog(
  BuildContext context, {
  bool multiSelect = true,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final selectedRecords = <VideoRecord>[];
  final result = await showMediaPickerDialog<VideoRecord>(
    context,
    MediaPickerConfig<VideoRecord>(
      title: l10n.chatVideoPickerTitle,
      emptyIcon: Icons.video_library_outlined,
      emptyText: l10n.chatVideoPickerEmpty,
      fileIcon: Icons.videocam,
      fileIconColor: Colors.indigo,
      multiSelect: multiSelect,
      loadRecords: () async {
        return VideoManifest.loadRecords();
      },
      loadFolders: () => VideoManifest.getAllFolders(),
      readFile: (record) => VideoManifest.library.readSelected(record),
      displayName: (record) => record.name,
      onRecordPicked: (record) async {
        selectedRecords
          ..clear()
          ..add(record);
      },
      onRecordsPicked: (records) async {
        selectedRecords
          ..clear()
          ..addAll(records);
      },
      subtitleBuilder: (record) => FutureBuilder<int>(
        key: ValueKey((record.id, record.fileVersion)),
        future: kIsWeb ? VideoPreview.webDuration(record) : null,
        initialData: record.duration,
        builder: (context, snapshot) => Row(
          children: [
            Flexible(
              child: ConstrainedText(
                record.format.toUpperCase(),
                style: const TextStyle(fontSize: 12, color: Colors.grey),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              width: 3,
              height: 3,
              decoration: BoxDecoration(
                color: Colors.grey[400]!,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: ConstrainedText(
                _formatSize(record.size),
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if ((snapshot.data ?? 0) > 0) ...[
              const SizedBox(width: 6),
              Container(
                width: 3,
                height: 3,
                decoration: BoxDecoration(
                  color: Colors.grey[400]!,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: ConstrainedText(
                  _formatDuration(context, snapshot.data!),
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      ),
      thumbnailBuilder: (record) => FutureBuilder<Uint8List?>(
        future: VideoPreview.load(record),
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data != null && data.isNotEmpty) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                data,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.videocam, size: 22, color: Colors.indigo),
              ),
            );
          }
          return const Icon(Icons.videocam, size: 22, color: Colors.indigo);
        },
      ),
    ),
  );

  if (result == null || result.isEmpty) return null;

  return [
    for (var i = 0; i < result.length; i++)
      VideoPickerResult(record: selectedRecords[i], bytes: result[i].value),
  ];
}

String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
}

String _formatDuration(BuildContext context, int milliseconds) {
  final l10n = AppLocalizations.of(context)!;
  final seconds = milliseconds ~/ 1000;
  if (seconds < 60) return l10n.unifiedDurationSeconds(seconds);
  if (seconds < 3600) {
    return l10n.unifiedDurationMinutesSeconds(seconds ~/ 60, seconds % 60);
  }
  return l10n.unifiedDurationHoursMinutes(
    seconds ~/ 3600,
    (seconds % 3600) ~/ 60,
  );
}
