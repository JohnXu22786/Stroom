import 'dart:typed_data';
import '../../utils/directory_store.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:mime/mime.dart';

import '../../services/directory_mode.dart';
import 'io_type.dart';

class FlowFileChanged extends FormatException {
  const FlowFileChanged();
}

/// Identifies a temporary file created by one task-flow block in one
/// execution. The reference is persisted with the result so cleanup can prove
/// ownership before deleting anything.
@immutable
class FlowTemporaryArtifact {
  final String executionId;
  final String blockId;
  final String reference;

  const FlowTemporaryArtifact({
    required this.executionId,
    required this.blockId,
    required this.reference,
  });

  Map<String, dynamic> toMap() => {
        'executionId': executionId,
        'blockId': blockId,
        'reference': reference,
      };

  factory FlowTemporaryArtifact.fromMap(Map<String, dynamic> map) =>
      FlowTemporaryArtifact(
        executionId: map['executionId'] as String,
        blockId: map['blockId'] as String,
        reference: map['reference'] as String,
      );
}

/// Upper bound for image inputs before the chat attachment pipeline reads
/// their full bytes. Images above the document limit may be compressed, but
/// still need a bound on the initial allocation.
const int maxFlowImageInputBytes = 20 * 1024 * 1024;

/// A block's value with its media kind preserved across the flow chain.
/// File references are local paths (or WebFileStore keys), never chat text.
@immutable
class FlowPayload {
  final IOType type;
  final String text;
  final String? fileVersion;
  final String? fileReference;
  final String? fileName;

  /// Media metadata from an upstream block. For shared containers such as MP4,
  /// this preserves the track kind that filename/header MIME cannot establish.
  final String? mimeType;

  /// Present only when [fileReference] is owned by a temporary flow step.
  final FlowTemporaryArtifact? temporaryArtifact;

  /// Ordered outputs produced by a grouped step.
  final List<FlowPayload>? items;

  const FlowPayload.text(this.text, {this.type = IOType.text})
      : fileReference = null,
        fileVersion = null,
        fileName = null,
        mimeType = null,
        temporaryArtifact = null,
        items = null;

  const FlowPayload.file({
    required this.fileReference,
    this.fileVersion,
    required this.type,
    this.text = '',
    this.fileName,
    this.mimeType,
    this.temporaryArtifact,
  }) : items = null;

  FlowPayload.collection(List<FlowPayload> items, {this.type = IOType.any})
      : items = List.unmodifiable(items),
        text = '',
        fileReference = null,
        fileVersion = null,
        fileName = null,
        mimeType = null,
        temporaryArtifact = null;

  factory FlowPayload.fromValue(
    String value,
    IOType type, {
    String? fileVersion,
    String? mimeType,
    String? fileName,
    FlowTemporaryArtifact? temporaryArtifact,
  }) =>
      isFileType(type)
          ? FlowPayload.file(
              fileReference: value,
              fileVersion: fileVersion,
              type: type,
              mimeType: mimeType,
              fileName: fileName,
              temporaryArtifact: temporaryArtifact,
            )
          : FlowPayload.text(value, type: type);

  bool get isFile => fileReference != null;
  bool get isCollection => items != null;
  String get value => fileReference ?? text;

  static bool isFileType(IOType type) => const [
        IOType.audio,
        IOType.image,
        IOType.video,
        IOType.file,
      ].contains(type);

  Map<String, dynamic> toMap() => {
        'type': type.name,
        'text': text,
        if (fileVersion != null) 'fileVersion': fileVersion,
        if (fileReference != null) 'fileReference': fileReference,
        if (fileName != null) 'fileName': fileName,
        if (mimeType != null) 'mimeType': mimeType,
        if (temporaryArtifact != null)
          'temporaryArtifact': temporaryArtifact!.toMap(),
        if (items != null) 'items': items!.map((item) => item.toMap()).toList(),
      };

  Future<FlowPayload> captureVersions() async {
    if (!DirectoryMode.enabled || temporaryArtifact != null) return this;
    if (fileVersion != null) {
      if (!await versionMatches()) throw const FlowFileChanged();
      return this;
    }
    if (items != null)
      return FlowPayload.collection(
          await Future.wait(items!.map((item) => item.captureVersions())),
          type: type);
    if (fileReference == null) return this;
    final version = await DirectoryMode.version(fileReference!);
    if (version == null) return this;
    return FlowPayload.file(
        fileReference: fileReference,
        fileVersion: version,
        type: type,
        text: text,
        fileName: fileName,
        mimeType: mimeType);
  }

  // Re-resolve the input after asynchronous preflight. Keep moves out until
  // the read and both stat checks finish, without holding the queue during
  // network requests or media decoding.
  Future<Uint8List> readCurrent(Future<FlowPayload> Function() current,
          {int? maxBytes}) =>
      DirectoryMode.output(() async {
        final latest = await current();
        if (fileVersion == null ||
            latest.fileVersion != fileVersion ||
            latest.fileReference == null) throw const FlowFileChanged();
        final entry = await DirectoryMode.locate(latest.fileReference!);
        if (entry == null) throw const FlowFileChanged();
        final store = await DirectoryMode.store(entry.root);
        try {
          if (await store.version(entry.relative) != fileVersion)
            throw const FlowFileChanged();
          final data = await store.read(entry.relative, maxBytes: maxBytes);
          if (await store.version(entry.relative) != fileVersion)
            throw const FlowFileChanged();
          return data;
        } on DirectoryEntryUnavailable {
          throw const FlowFileChanged();
        }
      });

  Future<bool> versionMatches() async {
    if (fileVersion == null) return true;
    return fileReference != null &&
        fileVersion == await DirectoryMode.version(fileReference!);
  }

  FlowPayload withTemporaryArtifact(FlowTemporaryArtifact? artifact) =>
      FlowPayload.file(
        fileReference: fileReference!,
        type: type,
        text: text,
        fileName: fileName,
        mimeType: mimeType,
        temporaryArtifact: artifact,
      );

  factory FlowPayload.fromMap(Map<String, dynamic> map) {
    final type = IOType.fromJson(map['type'] as String? ?? 'text');
    final text = map['text'] as String? ?? '';
    final reference = map['fileReference'] as String?;
    final items = (map['items'] as List?)
        ?.whereType<Map>()
        .map((item) => FlowPayload.fromMap(Map<String, dynamic>.from(item)))
        .toList(growable: false);
    if (items != null) return FlowPayload.collection(items, type: type);
    return reference == null
        ? FlowPayload.text(text, type: type)
        : FlowPayload.file(
            fileReference: reference,
            fileVersion: map['fileVersion'] as String?,
            type: type,
            text: text,
            fileName: map['fileName'] as String?,
            mimeType: map['mimeType'] as String?,
            temporaryArtifact: map['temporaryArtifact'] is Map
                ? FlowTemporaryArtifact.fromMap(
                    Map<String, dynamic>.from(map['temporaryArtifact'] as Map),
                  )
                : null,
          );
  }
}

/// Preserve verified track metadata only within the detected container family.
/// Shared container magic cannot distinguish audio from video; strongly
/// different headers, such as PNG, WAV or MP3, still take precedence.
String flowFileMimeType(
  String reference, {
  List<int>? headerBytes,
  String? mimeType,
}) {
  final detected = lookupMimeType(reference, headerBytes: headerBytes) ??
      'application/octet-stream';
  String normalized(String mime) => mime.split(';').first.trim().toLowerCase();
  String? containerFamily(String mime) => switch (normalized(mime)) {
        'audio/mp4' ||
        'audio/x-m4a' ||
        'video/mp4' ||
        'audio/quicktime' ||
        'video/quicktime' =>
          'iso',
        'audio/webm' ||
        'audio/weba' ||
        'video/webm' ||
        'audio/x-matroska' ||
        'video/x-matroska' =>
          'ebml',
        'audio/x-msvideo' || 'video/x-msvideo' => 'avi',
        'audio/x-flv' || 'video/x-flv' => 'flv',
        'audio/ogg' || 'video/ogg' || 'application/ogg' => 'ogg',
        'audio/x-mpeg-program-stream' || 'video/mpeg' => 'mpeg',
        _ => null,
      };
  final family = containerFamily(detected);
  if (family != null &&
      mimeType != null &&
      containerFamily(mimeType) == family &&
      (flowMimeType(mimeType) == IOType.audio ||
          flowMimeType(mimeType) == IOType.video)) {
    final supplied = normalized(mimeType);
    return supplied == 'audio/x-m4a' ? 'audio/mp4' : supplied;
  }
  if (family == 'iso') {
    final named = lookupMimeType(reference);
    if (named != null &&
        containerFamily(named) == 'iso' &&
        flowMimeType(named) == IOType.audio) {
      return 'audio/mp4';
    }
  }
  return detected;
}

IOType flowFileType(String reference, {List<int>? headerBytes}) =>
    flowMimeType(flowFileMimeType(reference, headerBytes: headerBytes));

IOType flowMimeType(String? mimeType) {
  final mime = mimeType?.toLowerCase() ?? '';
  if (mime.startsWith('image/')) return IOType.image;
  if (mime.startsWith('audio/')) return IOType.audio;
  if (mime.startsWith('video/')) return IOType.video;
  return IOType.file;
}
