part of 'directory_store.dart';

const _ambiguousAudioVideoExtensions = {'avi', 'flv', 'mov', 'mpeg', 'mpg'};

bool _audio(String path, [Set<String> audioPaths = const {}]) =>
    audioPaths.contains(path) ||
    DirectoryFileKindClassifier.matches(path, DirectoryFileKind.audio);

bool _ambiguousAudioVideoContainer(String path) =>
    _ambiguousAudioVideoExtensions.contains(
      DirectoryFileKindClassifier.extension(path),
    );

String _parent(String path) => FolderPathUtils.getParentFolderPath(path);

extension DirectoryMutationPlanning on DirectoryStore {
  /// Capture the exact family and subtree under the same lock used by writes.
  Future<DirectoryMutation> planMutation(
    String source,
    String? destination, {
    required bool copy,
    required Set<String> protectedSources,
    Set<String> audioPaths = const {},
  }) =>
      _run((session) async {
        if (root != 'files' ||
            (copy && destination == null) ||
            (!copy && destination == source)) {
          throw ArgumentError.value(destination);
        }
        final folder = await session.require(source);
        if (destination != null &&
            folder &&
            directoryPathKey(destination)
                .startsWith('${directoryPathKey(source)}/')) {
          throw ArgumentError.value(destination);
        }
        final sourceIsAudio = !folder && _audio(source, audioPaths);
        final snapshot = await session.capture(
          source,
          folder,
          audioPaths: audioPaths,
        );
        final sourceVersion = _version(snapshot[source]);
        final companion =
            !folder && snapshot.length > 1 ? snapshot.keys.last : null;
        String? available;
        DirectoryFileStat? victim;
        if (destination != null) {
          _Session._validate(destination);
          final audio = !folder &&
              (_audio(destination, audioPaths) ||
                  (sourceIsAudio &&
                      _ambiguousAudioVideoContainer(destination)));
          if (companion != null && !audio) {
            throw ArgumentError.value(destination);
          }
          final reserved = <String>{
            for (final path in protectedSources) directoryPathKey(path),
          };
          final parent = _parent(destination);
          if (parent.isNotEmpty) await session.require(parent, folder: true);
          final siblings = await session.children(parent);
          // Ordinary text must never become a hidden companion by being moved
          // beside an existing recording (even on case-insensitive volumes).
          if (!folder && destination.toLowerCase().endsWith('.txt')) {
            for (final entry in siblings.entries) {
              if (entry.value == _Kind.file && _audio(entry.key, audioPaths)) {
                reserved.add(directoryPathKey('${entry.key}.txt'));
              }
            }
          }
          available = await session.destination(
            destination,
            folder: folder,
            reserveCompanion: audio,
            reserved: reserved,
          );
          if (companion != null &&
              !DirectoryStore.isValidPath('$available.txt')) {
            throw ArgumentError.value(destination);
          }
          final key = directoryPathKey(destination);
          final occupied = siblings.keys.map(directoryPathKey);
          if (!folder &&
              companion == null &&
              siblings[destination] == _Kind.file &&
              key != directoryPathKey(source) &&
              !reserved.contains(key) &&
              !protectedSources.any(
                (path) => key.startsWith('${directoryPathKey(path)}/'),
              ) &&
              occupied.where((name) => name == key).length == 1 &&
              !(audio && occupied.contains('$key.TXT'))) {
            victim = await session.stat(destination);
          }
        }
        return DirectoryMutation._(
          this,
          source,
          destination,
          copy,
          folder,
          companion,
          available,
          snapshot,
          sourceVersion,
          victim,
          audioPaths,
          sourceIsAudio,
        );
      });
}

String? _version(DirectoryFileStat? stat) => stat == null
    ? null
    : '${stat.size}:${stat.modified.microsecondsSinceEpoch}';

// A concurrent creator may add an alias or a companion during publication.
// Apply the same rule to the planned target and the actual published family.
void _checkFamilyNames(Map<String, _Kind> siblings, String target,
    {required bool folder,
    String? companion,
    Set<String> audioPaths = const {}}) {
  final key = directoryPathKey(target);
  for (final entry in siblings.entries) {
    final name = directoryPathKey(entry.key);
    if (name == key && entry.key != target) throw DirectoryConflict(target);
    if (folder) continue;
    if (_audio(target, audioPaths) &&
        name == '$key.TXT' &&
        entry.key != companion) {
      throw DirectoryConflict(target);
    }
    if (entry.value == _Kind.file &&
        '$name.TXT' == key &&
        _audio(entry.key, audioPaths)) {
      throw DirectoryConflict(target);
    }
  }
}

class DirectoryMutation {
  DirectoryMutation._(
    this._store,
    this.source,
    this.destination,
    this._copy,
    this.isFolder,
    this.companion,
    this.keepBothPath,
    this._snapshot,
    this.sourceVersion,
    this._victim,
    this._audioPaths,
    this._sourceIsAudio,
  );

  final DirectoryStore _store;
  final String source;
  final String? destination;
  final bool _copy;
  final bool isFolder;
  final String? sourceVersion;
  final String? companion;
  final String? keepBothPath;
  final Map<String, DirectoryFileStat?> _snapshot;
  final DirectoryFileStat? _victim;
  final Set<String> _audioPaths;
  final bool _sourceIsAudio;
  (String, DirectoryFileStat)? get companionSnapshot {
    final path = companion;
    return path == null ? null : (path, _snapshot[path]!);
  }

  bool get canReplace => _victim != null;

  /// Compare the tree already captured under the mutation lock. A null
  /// stat denotes a folder, so a missing key must be checked separately.
  bool matchesFolderSnapshot(Map<String, DirectoryFileStat?> expected) =>
      isFolder &&
      expected.length == _snapshot.length &&
      expected.entries.every((entry) =>
          _snapshot.containsKey(entry.key) &&
          _snapshot[entry.key] == entry.value);

  String? targetCompanion(String? target) => companion == null || target == null
      ? null
      : '$target${companion!.substring(source.length)}';

  Future<void> commit({required bool replace}) => _store._run((session) async {
        if (replace && !canReplace) {
          throw DirectoryConflict(destination ?? source);
        }
        final target = replace ? destination : keepBothPath;
        final family = {source: target};
        if (companion != null) family[companion!] = targetCompanion(target);
        final knownAudioPaths = <String>{..._audioPaths};
        if (_sourceIsAudio) {
          knownAudioPaths.add(source);
          if (target != null && _ambiguousAudioVideoContainer(target)) {
            knownAudioPaths.add(target);
          }
        }

        Set<String> audioPathsAt(String path) {
          final result = <String>{...knownAudioPaths};
          if (!isFolder &&
              _sourceIsAudio &&
              _ambiguousAudioVideoContainer(path)) {
            result.add(path);
          }
          if (isFolder && path != source) {
            for (final audioPath in _audioPaths) {
              if (audioPath == source || audioPath.startsWith('$source/')) {
                result.add('$path${audioPath.substring(source.length)}');
              }
            }
          }
          return result;
        }

        Future<void> verifySource(_Session location, String path) async {
          final current = await location.capture(
            path,
            isFolder,
            audioPaths: audioPathsAt(path),
          );
          if (current.length != _snapshot.length) {
            throw DirectoryEntryUnavailable(source);
          }
          for (final entry in _snapshot.entries) {
            final key = entry.key == companion && path == target
                ? targetCompanion(target)!
                : '$path${entry.key.substring(source.length)}';
            if (!current.containsKey(key) || current[key] != entry.value) {
              throw DirectoryEntryUnavailable(source);
            }
          }
        }

        Future<void> checkDestination() async {
          if (target == null) return;
          final parent = _parent(target);
          if (parent.isNotEmpty) await session.require(parent, folder: true);
          final siblings = await session.children(parent);
          _checkFamilyNames(
            siblings,
            target,
            folder: isFolder,
            audioPaths: audioPathsAt(target),
          );
          if (replace) {
            if (siblings[target] != _Kind.file ||
                await session.stat(target) != _victim) {
              throw DirectoryConflict(target);
            }
          } else {
            await session.destination(target, folder: isFolder, exact: true);
          }
        }

        Future<void> check() async {
          await checkDestination();
          await verifySource(session, source);
        }

        await check();
        if (session.web != null) {
          // One read/write IndexedDB transaction covers all keys and both files.
          if (replace) await session.web!.delete('${session.root}/$target');
          for (final entry in family.entries) {
            await session.changeKeys(entry.key, entry.value, remove: !_copy);
          }
          return;
        }
        await session.publishFamily(
          family,
          copy: _copy,
          folder: isFolder,
          victim: replace ? _victim : null,
          check: check,
          verifySource: verifySource,
          audioPaths: knownAudioPaths,
        );
      },
          write: true,
          changedPath: (replace ? destination : keepBothPath) ?? source,
          movedFrom: _copy ? null : source);
}

extension on _Session {
  Future<Map<String, DirectoryFileStat?>> capture(
    String source,
    bool folder, {
    Set<String> audioPaths = const {},
  }) async {
    await require(source, folder: folder);
    final result = <String, DirectoryFileStat?>{};
    if (!folder) {
      result[source] = await stat(source);
      final siblings = await children(_parent(source));
      final audio = {
        for (final e in siblings.entries)
          if (e.value == _Kind.file && _audio(e.key, audioPaths)) e.key,
      };
      if (DirectoryFileKindClassifier.isAudioCompanion(source, audio)) {
        throw DirectoryConflict(source);
      }
      if (_audio(source, audioPaths)) {
        for (final entry in siblings.entries) {
          if (entry.value == _Kind.file &&
              DirectoryFileKindClassifier.isAudioCompanion(entry.key, {
                source,
              })) {
            if (result.length > 1) throw DirectoryConflict(source);
            result[entry.key] = await stat(entry.key);
          }
        }
      }
      return result;
    }

    final pending = [source];
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      result[path] = null;
      for (final entry in (await children(path, strict: true)).entries) {
        switch (entry.value) {
          case _Kind.folder:
            pending.add(entry.key);
          case _Kind.file:
            result[entry.key] = await stat(entry.key);
          case _Kind.unsafe:
            throw DirectoryEntryUnavailable(entry.key);
        }
      }
    }
    return result;
  }

  // Stage copies beside the target. For moves use exclusive rename (including
  // files) so a concurrent creator wins. Hold deletions and replaced files in
  // a private directory until all changes have succeeded.
  Future<void> publishFamily(
    Map<String, String?> family, {
    required bool copy,
    required bool folder,
    required DirectoryFileStat? victim,
    required Future<void> Function() check,
    required Future<void> Function(_Session, String) verifySource,
    required Set<String> audioPaths,
  }) async {
    final target = family.values.first;
    final parent = p.dirname(local(target ?? family.keys.first));
    final temp = await Directory(parent).createTemp(_Session._temporary);
    final undo = <({String from, String to})>[];
    final staged = <String, String>{};
    void move(String from, String to) {
      native_publish.moveDirectoryWithoutReplacement(from, to);
      undo.add((from: to, to: from));
    }

    var retain = false;
    try {
      if (copy) {
        for (final path in family.keys) {
          final payload = p.join(temp.path, 'copy-${staged.length}');
          await copyTree(path, payload, folder);
          staged[path] = payload;
        }
      }
      await check();
      if (victim != null) {
        final backup = p.join(temp.path, 'previous');
        move(local(target!), backup);
        // Verify the entry actually displaced before discarding it. An
        // outside writer could have swapped it since the last async check.
        final info = FileStat.statSync(backup);
        if (FileSystemEntity.typeSync(backup, followLinks: false) !=
                FileSystemEntityType.file ||
            info.size != victim.size ||
            info.modified != victim.modified) {
          throw DirectoryConflict(target);
        }
      }
      for (final entry in family.entries) {
        final to = entry.value;
        move(
          staged[entry.key] ?? local(entry.key),
          to == null
              ? p.join(temp.path, p.posix.basename(entry.key))
              : local(to),
        );
      }
      if (target == null) {
        // A late edit can race the live scan. Check the exact displaced
        // subtree or audio family while it can still be restored.
        await verifySource(
          _Session(temp.path, null),
          p.posix.basename(family.keys.first),
        );
      } else if (!copy) {
        // The source can change while checking the destination. Verify the
        // entry actually moved before releasing a replacement backup.
        await verifySource(this, target);
      }
      final source = family.keys.first;
      if (!copy && !folder && _audio(source, audioPaths)) {
        // A companion can arrive after the last live scan. Do not leave
        // newly paired text behind when displacing the primary.
        final previous = await children(_parent(source));
        if (previous.entries.any((entry) =>
            entry.value == _Kind.file &&
            DirectoryFileKindClassifier.isAudioCompanion(
                entry.key, {source}))) {
          throw DirectoryEntryUnavailable(source);
        }
      }
      if (target != null) {
        _checkFamilyNames(await children(_parent(target)), target,
            folder: folder,
            companion: family.length == 2 ? family.values.last : null,
            audioPaths: audioPaths);
      }
    } catch (_) {
      // Never erase a backup when an outside writer blocked restoration.
      for (final step in undo.reversed) {
        try {
          native_publish.moveDirectoryWithoutReplacement(step.from, step.to);
        } catch (_) {
          retain = true;
        }
      }
      if (retain) throw FileSystemException('Recovery required', temp.path);
      rethrow;
    } finally {
      if (!retain) {
        try {
          await temp.delete(recursive: true);
        } on FileSystemException {
          // Publication has committed. A cleanup failure must not roll back
          // the references to an entry already moved into place.
        }
      }
    }
  }
}
