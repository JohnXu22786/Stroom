import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;

import '../utils/web_file_store.dart';
import 'directory_mode.dart';

enum AttachmentSource { rooted, legacyEdit }

/// One exact, root-scoped substitution, also usable on decoded migration rows.
/// Only schema fields identifying actual files and output folders are touched.
class TaskReferences {
  TaskReferences(
    this.root,
    this.from,
    this.to, {
    this.documentsPath,
    this.destinationRoot,
    this.edit,
    this.attachmentSource,
    this.isFolder = false,
    this.isRecordId = false,
  }) : _index = null;

  /// Resolve each original field once, preferring the deepest ancestor.
  TaskReferences.indexed(Iterable<TaskReferences> mappings,
      {this.documentsPath})
      : root = '',
        from = '',
        to = null,
        destinationRoot = null,
        edit = null,
        attachmentSource = null,
        isFolder = false,
        isRecordId = false,
        _index = {} {
    final folderIndex = <String, Map<String, TaskReferences>>{};
    final recordIdIndex = <String, Map<String, TaskReferences>>{};
    for (final mapping in mappings) {
      if (mapping.root == 'attachments' &&
          mapping.attachmentSource != AttachmentSource.rooted &&
          (mapping.from == 'temp_edited' ||
              mapping.from.startsWith('temp_edited/'))) {
        _index!
            .putIfAbsent('temp_edited', () => {})
            .putIfAbsent(mapping.from, () => mapping);
        continue;
      }
      for (final library in mapping._resolvedRoots) {
        (mapping.isFolder
                ? folderIndex
                : mapping.isRecordId
                    ? recordIdIndex
                    : _index!)
            .putIfAbsent(library, () => {})
            .putIfAbsent(mapping.from, () => mapping);
      }
    }
    _folderIndex = folderIndex;
    _recordIdIndex = recordIdIndex;
  }

  final Map<String, Map<String, TaskReferences>>? _index;
  late final Map<String, Map<String, TaskReferences>>? _folderIndex;
  late final Map<String, Map<String, TaskReferences>>? _recordIdIndex;

  TaskReferences? _select(String library, String path,
      {bool folder = false, bool recordId = false}) {
    if (_index == null) return this;
    final source = folder
        ? _folderIndex
        : recordId
            ? _recordIdIndex
            : _index;
    final entries = source?[library];
    if (entries == null) return null;
    final original = path;
    while (true) {
      final match = entries[path];
      if (match != null &&
          (path == original || match.attachmentSource == null)) {
        return match;
      }
      final slash = path.lastIndexOf('/');
      if (slash < 0) return null;
      path = path.substring(0, slash);
    }
  }

  final ({String before, String after})? edit;
  final AttachmentSource? attachmentSource;
  final bool isFolder;
  final bool isRecordId;
  final String root;
  final String from;
  final String? to;
  final String? documentsPath;

  /// Optional storage root used when a migration moves a library into another
  /// root. Relative schema fields still contain paths relative to [root].
  final String? destinationRoot;
  final _undo = <Future<void> Function()>[];

  static const _unifiedLibraries = {'texts', 'tts_audio', 'videos', 'pictures'};
  List<String> get _resolvedRoots =>
      root == 'files' ? [root, ..._unifiedLibraries] : [root];

  /// Applies only the most specific matching mapping to one schema path.
  /// This keeps a parent folder mapping from consuming a more precise mapping
  /// for one of its descendants.
  static String? remapRelative(
      String library, String? value, Iterable<TaskReferences> mappings,
      {bool folder = false}) {
    if (value == null) return null;
    TaskReferences? selected;
    for (final mapping in mappings) {
      final applies = library == mapping.root ||
          (mapping.root == 'files' && _unifiedLibraries.contains(library));
      if (!applies ||
          mapping.isFolder != folder ||
          mapping.isRecordId ||
          !mapping._matches(value)) {
        continue;
      }
      if (selected == null || mapping.from.length > selected.from.length) {
        selected = mapping;
      }
    }
    return selected == null ? value : selected.relative(library, value);
  }

  /// Keep a picker selection current until a notifier owns the task.
  static StreamSubscription<DirectoryChange>? watchFolder(
    String library,
    String Function() read,
    void Function(String) update,
  ) {
    return DirectoryMode.changes.listen((event) {
      final previous = read();
      final next = TaskReferences(
            event.root,
            event.from,
            event.to,
          ).relative(library, previous) ??
          '';
      if (previous != next) update(next);
    });
  }

  String? relative(String library, String? value,
      {bool folder = false, bool recordId = false}) {
    if (value == null) return null;
    if (_index != null) {
      final match = _select(library, value, folder: folder, recordId: recordId);
      return match == null ? value : match.relative(library, value);
    }
    final applies = library == root ||
        (root == 'files' && _unifiedLibraries.contains(library));
    if (!applies || !_matches(value)) return value;
    return to == null ? null : '$to${value.substring(from.length)}';
  }

  bool _matches(String value) => value == from || value.startsWith('$from/');

  String? resolved(String? value, {bool attachmentsOnly = false}) {
    if (value == null) return null;
    if (_index != null) {
      final native = documentsPath != null && p.isWithin(documentsPath!, value);
      final key = native
          ? p.relative(value, from: documentsPath!).replaceAll(p.separator, '/')
          : value;
      final slash = key.indexOf('/');
      if (slash < 0) return value;
      final alias = !native && key.startsWith('temp_edited/');
      final match = _select(
          key.substring(0, slash), alias ? key : key.substring(slash + 1));
      if (match == null || (attachmentsOnly && match.root != 'attachments')) {
        return value;
      }
      return match.resolved(value);
    }
    if (root == 'attachments' &&
        value.startsWith('temp_edited/') &&
        _matches(value)) {
      final path = relative(root, value);
      return path == null ? null : '$root/$path';
    }
    for (final pathRoot in _resolvedRoots) {
      if (!value.startsWith('$pathRoot/')) continue;
      final oldPath = value.substring(pathRoot.length + 1);
      if (!_matches(oldPath)) continue;
      final path = relative(pathRoot, oldPath);
      if (path == null) return null;
      return '${destinationRoot ?? pathRoot}/$path';
    }
    if (documentsPath != null) {
      for (final pathRoot in _resolvedRoots) {
        final prefix = '${p.join(documentsPath!, pathRoot)}${p.separator}';
        if (!value.startsWith(prefix)) continue;
        final oldPath =
            value.substring(prefix.length).replaceAll(p.separator, '/');
        if (!_matches(oldPath)) continue;
        final path = relative(root, oldPath);
        if (path == null) return null;
        final targetRoot = destinationRoot ?? pathRoot;
        final targetPrefix =
            '${p.join(documentsPath!, targetRoot)}${p.separator}';
        return '$targetPrefix${path.replaceAll('/', p.separator)}';
      }
    }
    return value;
  }

  bool _field(
    Map map,
    String key,
    String? Function(String) convert, {
    bool required = false,
  }) {
    final old = map[key];
    if (old is! String) return false;
    final next = convert(old);
    if (next == old) return false;
    // An empty required key remains invalid even if the filename is reused.
    if (next == null && !required) {
      map.remove(key);
    } else {
      map[key] = next ?? '';
    }
    return true;
  }

  bool _relative(
    Map map,
    String key,
    String library, {
    bool required = false,
    bool folder = false,
    bool recordId = false,
  }) =>
      _field(map, key,
          (v) => relative(library, v, folder: folder, recordId: recordId),
          required: required);

  bool synthesis(Map map) {
    var changed = _field(map, 'downloadedFilePath', resolved);
    changed |= _relative(map, 'replaceRecordId', 'tts_audio', recordId: true);
    changed |=
        _relative(map, 'folder', 'tts_audio', required: true, folder: true);
    if (map['customParams'] is Map)
      changed |= _relative(
        map['customParams'],
        'saveFolder',
        'tts_audio',
        required: true,
        folder: true,
      );
    return changed;
  }

  bool background(Map map) {
    final version = edit;
    if (version != null) {
      final path = map['downloadedFilePath'];
      final relativePath = from.replaceAll('/', p.separator);
      final legacyPath = 'texts/$from';
      final unifiedPath = DirectoryMode.unified &&
          (path == 'files/$from' ||
              (documentsPath != null &&
                  path == p.join(documentsPath!, 'files', relativePath)));
      final nativeLegacyPath = documentsPath != null &&
          path == p.join(documentsPath!, 'texts', relativePath);
      if (map['outputVersion'] != version.before ||
          (path != legacyPath && !unifiedPath && !nativeLegacyPath)) {
        return false;
      }
      map['outputVersion'] = version.after;
      return true;
    }
    var changed = _field(map, 'downloadedFilePath', resolved);
    changed |=
        _relative(map, 'resultFolder', 'texts', required: true, folder: true);
    if (map['retryData'] is Map)
      changed |= _relative(
        map['retryData'],
        'saveFolder',
        map['type'] == 'audioSeparation' ? 'tts_audio' : 'texts',
        required: true,
        folder: true,
      );
    return changed;
  }

  bool _mediaFolders(Map map) =>
      _relative(map, 'videoFolder', 'videos', required: true, folder: true) |
      _relative(map, 'audioFolder', 'tts_audio', required: true, folder: true);

  bool catcatch(Map map) {
    var changed = _field(map, 'downloadedFilePath', resolved);
    if (map['metadata'] is Map) {
      changed |= _mediaFolders(map['metadata']);
      changed |= _field(map['metadata'], 'nativeRegisteredPath', resolved);
    }
    return changed;
  }

  bool flow(Map map) {
    var changed = false;
    for (final block in (map['blocks'] as List? ?? const []).whereType<Map>()) {
      final params = block['params'];
      if (params is! Map) continue;
      final type = block['typeKey'];
      if (type == 'catcatch') changed |= _mediaFolders(params);
      if (type == 'tts' || type == 'audioSeparation')
        changed |= _relative(params, 'saveFolder', 'tts_audio',
            required: true, folder: true);
      if (type == 'ocr' || type == 'asr')
        changed |= _relative(params, 'saveFolder', 'texts',
            required: true, folder: true);
    }
    return changed;
  }

  bool input(Map map, {bool top = false}) {
    final type = map[top ? 'inputManifestType' : 'manifestType'];
    final library = const {
      'audio': 'tts_audio',
      'image': 'pictures',
      'video': 'videos',
    }[type];
    final text = top ? 'inputText' : 'text';
    var changed = false;
    if (library != null) {
      final key = top ? 'inputManifestStoragePath' : 'manifestStoragePath';
      final oldPath = map[key];
      final match = oldPath is String ? _select(library, oldPath) : null;
      final rootChanged = match != null &&
          match.destinationRoot != null &&
          library == match.root &&
          match._matches(oldPath);
      if (_relative(map, key, library, required: true) || rootChanged) {
        changed = true;
        final path = map[key] as String;
        final targetRoot = match!.destinationRoot ?? match.root;
        map[text] = path.isEmpty
            ? ''
            : documentsPath == null
                ? '$targetRoot/$path'
                : p.joinAll([documentsPath!, targetRoot, ...path.split('/')]);
        if (path.isNotEmpty)
          map[top ? 'inputFileName' : 'fileName'] = p.posix.basename(path);
      }
    } else if (root == 'attachments' ||
        _index?.containsKey('attachments') == true ||
        _index?.containsKey('temp_edited') == true) {
      final key = top ? 'inputStoragePath' : 'ownedStoragePath';
      if (_field(map, key, (value) => resolved(value, attachmentsOnly: true),
          required: true)) {
        changed = true;
        map[text] = map[key];
      }
    }
    for (final child
        in (map[top ? 'initialInputs' : 'childInputs'] as List? ?? const [])
            .whereType<Map>()) {
      changed |= input(child);
    }
    return changed;
  }

  bool _result(Map map) {
    if (map['temporaryArtifact'] != null) return false;
    var changed = _field(map, 'fileReference', resolved, required: true);
    if (changed && map['fileReference'] != '')
      map['fileName'] = p.basename(map['fileReference']);
    for (final item in (map['items'] as List? ?? const []).whereType<Map>()) {
      changed |= _result(item);
    }
    return changed;
  }

  bool execution(Map map) {
    var changed = input(map, top: true);
    final snapshot = map['snapshot'];
    if (snapshot is Map && snapshot['flow'] is Map)
      changed |= flow(snapshot['flow']);
    List? sources;
    for (final step
        in (map['subTasks'] as List? ?? const []).whereType<Map>()) {
      for (final child
          in (step['childOperations'] as List? ?? const []).whereType<Map>()) {
        final index = child['sourceIndex'];
        if (sources == null ||
            index is! int ||
            index < 0 ||
            index >= sources.length) continue;
        final source = sources[index];
        if (source is Map &&
            source['fileReference'] is String &&
            source['fileReference'] != child['input']) {
          child['input'] = source['fileReference'];
          changed = true;
        }
      }
      for (final item in [
        step,
        ...(step['childOperations'] as List? ?? const []).whereType<Map>(),
      ]) {
        if (item['result'] is Map) changed |= _result(item['result']);
      }
      final result = step['result'];
      sources = result is Map ? result['items'] as List? : null;
    }
    return changed;
  }

  /// Rewrite only stored file identities in decoded conversation and draft
  /// attachment JSON. Message text and display names are opaque.
  bool attachment(Map map) {
    var changed = _field(map, 'storagePath', resolved);
    changed |= _field(map, 'thumbnailPath', resolved);
    return changed;
  }

  bool conversation(Map map) {
    var changed = false;
    for (final message
        in (map['messages'] as List? ?? const []).whereType<Map>()) {
      for (final item
          in (message['attachments'] as List? ?? const []).whereType<Map>()) {
        changed |= attachment(item);
      }
    }
    for (final item
        in (map['draftAttachments'] as List? ?? const []).whereType<Map>()) {
      changed |= attachment(item);
    }
    return changed;
  }

  // Restore only fields written by this change. A progress callback can
  // publish a newer snapshot of the same task while persistence is pending.
  static void _restore(Map current, Map before, Map after) {
    for (final key in {...before.keys, ...after.keys}) {
      final old = before[key], next = after[key], value = current[key];
      if (old == next) continue;
      if (old is Map && next is Map && value is Map) {
        _restore(value, old, next);
      } else if (old is List && next is List && value is List) {
        for (var i = 0;
            i < old.length && i < next.length && i < value.length;
            i++) {
          if (old[i] is Map &&
              next[i] is Map &&
              value[i] is Map &&
              old[i]['id'] == value[i]['id'] &&
              old[i]['sourceIndex'] == value[i]['sourceIndex']) {
            _restore(value[i], old[i], next[i]);
          }
        }
      } else if (value == next) {
        if (before.containsKey(key)) {
          current[key] = old;
        } else {
          current.remove(key);
        }
      }
    }
  }

  Future<void> update<T>({
    required List<T> Function() read,
    required void Function(List<T>) publish,
    required Object Function(T) identity,
    required Map<String, dynamic> Function(T) fields,
    required bool Function(Map) rewrite,
    required T Function(T, Map<String, dynamic>) apply,
    required Future<bool> Function() persist,
  }) async {
    final journal = <Object, ({T old, T next})>{};
    final next = read().map((item) {
      final row = fields(item);
      if (!(rewrite(row))) return item;
      final result = apply(item, row);
      journal[identity(item)] = (old: item, next: result);
      return result;
    }).toList();
    if (journal.isEmpty) return;
    _undo.add(() async {
      publish(
        read().map((item) {
          final pair = journal[identity(item)];
          if (pair == null) return item;
          if (identical(item, pair.next)) return pair.old;
          final current = fields(item);
          _restore(current, fields(pair.old), fields(pair.next));
          return apply(item, current);
        }).toList(),
      );
      if (!(await persist()))
        throw StateError('Task reference rollback failed');
    });
    publish(next);
    if (!(await persist()))
      throw StateError('Task reference persistence failed');
  }

  Future<void> rollback() async {
    await Future.wait([for (final undo in _undo.reversed) undo()]);
  }
}

/// Web has no dart:io task files. Keep the same JSON snapshots separate from
/// directory entries and retry cache data.
abstract final class WebTaskSnapshots {
  static bool get enabled => kIsWeb && DirectoryMode.enabled;
  static Future<void> save(String key, String value) =>
      WebFileStore.write(key, utf8.encode(value));
  static Future<String?> load(String key) async {
    final bytes = await WebFileStore.read(key);
    return bytes == null ? null : utf8.decode(bytes);
  }
}
