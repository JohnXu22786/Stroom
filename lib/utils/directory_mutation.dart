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
    Set<String> protectedKeys = const {},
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
          final index = await session.siblings(parent);
          final siblings = index.entries;
          // Ordinary text must never become a hidden companion.
          final reservedNotes =
              !folder && destination.toLowerCase().endsWith('.txt')
                  ? index.audioNotes(audioPaths)
                  : const <String>{};
          available = await session.destination(
            destination,
            folder: folder,
            reserveCompanion: audio,
            index: index,
            reservedNotes: reservedNotes,
            reserved: reserved,
            protectedKeys: protectedKeys,
          );
          if (companion != null &&
              !DirectoryStore.isValidPath('$available.txt')) {
            throw ArgumentError.value(destination);
          }
          final key = directoryPathKey(destination);
          final occupied = index.aliases;
          bool protected(String name) {
            while (name.isNotEmpty) {
              if (reserved.contains(name) ||
                  reservedNotes.contains(name) ||
                  protectedKeys.contains(name)) {
                return true;
              }
              name = _parent(name);
            }
            return false;
          }

          // Replacement displaces only one file. A native movie may own
          // adjacent notes even when an earlier scan classified it as video.
          final protectVictim = audio ||
              (session.web == null &&
                  _ambiguousAudioVideoContainer(destination));
          if (!folder &&
              companion == null &&
              siblings[destination] == _Kind.file &&
              key != directoryPathKey(source) &&
              !protected(key) &&
              occupied[key]?.length == 1 &&
              !(protectVictim && occupied.containsKey('$key.TXT'))) {
            await session.require(destination, folder: false);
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
    bool reserveCompanion = false,
    Set<String> audioPaths = const {}}) {
  final key = directoryPathKey(target);
  for (final entry in siblings.entries) {
    final name = directoryPathKey(entry.key);
    if (name == key && entry.key != target) throw DirectoryConflict(target);
    if (folder) continue;
    if (_audio(target, audioPaths) &&
        name == '$key.TXT' &&
        (entry.value != _Kind.folder ||
            reserveCompanion ||
            companion != null) &&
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

  Future<void> commit(
          {required bool replace,
          String? companionFingerprint,
          bool guardCompanionAbsence = false,
          Future<CatCatchMediaKind> Function(String)? probeMedia,
          Set<String>? latestAudioPaths}) =>
      _store._run((session) async {
        if (replace && !canReplace) {
          throw DirectoryConflict(destination ?? source);
        }
        final target = replace ? destination : keepBothPath;
        final family = {source: target};
        if (companion != null) family[companion!] = targetCompanion(target);
        // A refresh during conflict confirmation can identify new audio
        // neighbors. Recheck both sides under the mutation lock.
        if (probeMedia != null &&
            latestAudioPaths != null &&
            _ambiguousAudioVideoContainer(source) &&
            latestAudioPaths.contains(source) != _sourceIsAudio) {
          throw DirectoryEntryUnavailable(source);
        }
        final knownAudioPaths = <String>{...(latestAudioPaths ?? _audioPaths)};
        // An unprobed container may move alone only while both companion
        // slots remain empty, including during staging and publication.
        if (replace &&
            session.web == null &&
            target != null &&
            _ambiguousAudioVideoContainer(target)) {
          knownAudioPaths.add(target);
        }
        if (_sourceIsAudio || guardCompanionAbsence) {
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
            if (!current.containsKey(key) ||
                current[key] != entry.value ||
                (entry.key == companion &&
                    companionFingerprint != null &&
                    !await _store._matchesFingerprint(
                        location, key, companionFingerprint))) {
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
            reserveCompanion: companion != null,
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

        // Standalone notes can become paired while copies are staging or
        // a destination is being replaced. Inspect the locked session directly.
        Future<void> checkMedia(String path) async {
          if (probeMedia == null || session.web != null || target == null) {
            return;
          }
          if (_ambiguousAudioVideoContainer(source)) {
            await session.require(path, folder: false);
            final kind = await probeMedia(session.local(path));
            if (kind == CatCatchMediaKind.other
                ? !guardCompanionAbsence
                : (kind == CatCatchMediaKind.audio) != _sourceIsAudio) {
              throw DirectoryEntryUnavailable(path);
            }
            return;
          }
          for (final text in [source, target]) {
            final key = directoryPathKey(text);
            final siblings = await session.children(_parent(text));
            for (final entry in siblings.entries) {
              if (entry.value == _Kind.file &&
                  directoryPathKey('${entry.key}.txt') == key &&
                  _ambiguousAudioVideoContainer(entry.key) &&
                  await probeMedia(session.local(entry.key)) !=
                      CatCatchMediaKind.video) {
                throw DirectoryEntryUnavailable(text);
              }
            }
          }
        }

        Future<void> check() async {
          await checkDestination();
          if (probeMedia != null) await checkMedia(source);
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
        Future<void> checkPublished(String path) async {
          if (probeMedia != null) await checkMedia(path);
          if (_copy && (guardCompanionAbsence || _sourceIsAudio)) {
            // The source still exists on copy. A new sidecar can arrive
            // after staging while the published target is being probed.
            await verifySource(session, source);
          }
          final text = targetCompanion(path);
          if (_copy && text != null && companionFingerprint != null) {
            await session.require(text, folder: false);
            if (!await _store._matchesFingerprint(
                session, text, companionFingerprint)) {
              throw DirectoryEntryUnavailable(text);
            }
          }
        }

        await session.publishFamily(
          family,
          approved: _snapshot,
          companionFingerprint: companionFingerprint,
          copy: _copy,
          folder: isFolder,
          victim: replace ? _victim : null,
          check: check,
          checkPublished: probeMedia != null || (_copy && _sourceIsAudio)
              ? checkPublished
              : null,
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
    bool strict = true,
    Set<String> audioPaths = const {},
  }) async {
    await require(source, folder: folder);
    final result = <String, DirectoryFileStat?>{};
    if (!folder) {
      result[source] = await stat(source);
      final index = await siblings(_parent(source));
      if (source.toLowerCase().endsWith('.txt')) {
        final primary = source.substring(0, source.length - 4);
        if (index.entries[primary] == _Kind.file &&
            _audio(primary, audioPaths)) {
          throw DirectoryConflict(source);
        }
      }
      if (_audio(source, audioPaths)) {
        for (final note in index.notes[source] ?? const <String>[]) {
          if (result.length > 1) throw DirectoryConflict(source);
          await require(note, folder: false);
          result[note] = await stat(note);
        }
      }
      return result;
    }

    final pending = [source];
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      result[path] = null;
      for (final entry in (await children(path, strict: strict)).entries) {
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

  // Copies may get new timestamps. Compare exact relative names, entry
  // types and lengths, including empty directories and audio companions.
  Future<void> verifyCopies(Map<String, String> staged,
      Map<String, DirectoryFileStat?> approved) async {
    final pending = staged.entries.toList();
    var seen = 0;
    while (pending.isNotEmpty) {
      final entry = pending.removeLast();
      final source = entry.key;
      final path = entry.value;
      final expected = approved[source];
      if (!approved.containsKey(source)) {
        throw DirectoryEntryUnavailable(source);
      }
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (expected == null) {
        if (type != FileSystemEntityType.directory) {
          throw DirectoryEntryUnavailable(source);
        }
        await for (final child in Directory(path).list(followLinks: false)) {
          pending
              .add(MapEntry('$source/${p.basename(child.path)}', child.path));
        }
      } else if (type != FileSystemEntityType.file ||
          await File(path).length() != expected.size) {
        throw DirectoryEntryUnavailable(source);
      }
      seen++;
    }
    if (seen != approved.length) {
      throw DirectoryEntryUnavailable(staged.keys.first);
    }
  }

  // Only rollback reads large files. Hash the source first so an edit to
  // the quarantined entry during that read is included in the comparison.
  Future<bool> discardCopy(String source, String displaced,
      DirectoryFileStat? approved, String? fingerprint,
      {required String temp}) async {
    // A failed folder publication can contain unapproved descendants.
    // Preserve the tree intact instead of partially deleting it.
    if (approved == null) return false;
    if (fingerprint == null) {
      await require(source, folder: false);
      if (await stat(source) != approved) return false;
      fingerprint =
          (await crypto.sha256.bind(File(local(source)).openRead()).single)
              .toString();
    }
    final file = File(displaced);
    if (FileSystemEntity.typeSync(displaced, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    final info = await file.stat();
    if (info.type != FileSystemEntityType.file || info.size != approved.size) {
      return false;
    }
    if ((await crypto.sha256.bind(file.openRead()).single).toString() !=
        fingerprint) {
      return false;
    }
    // The open stream may still read the original inode after the staged
    // pathname has been replaced. Do not unlink the new entry in that case.
    final latest = await file.stat();
    if (latest.type != FileSystemEntityType.file ||
        latest.size != info.size ||
        latest.changed.microsecondsSinceEpoch !=
            info.changed.microsecondsSinceEpoch ||
        latest.modified.microsecondsSinceEpoch !=
            info.modified.microsecondsSinceEpoch ||
        p.dirname(displaced) != temp ||
        FileSystemEntity.typeSync(temp, followLinks: false) !=
            FileSystemEntityType.directory ||
        FileSystemEntity.typeSync(displaced, followLinks: false) !=
            FileSystemEntityType.file) {
      return false;
    }
    file.deleteSync();
    return true;
  }

  // Stage copies beside the target. For moves use exclusive rename (including
  // files) so a concurrent creator wins. Hold deletions and replaced files in
  // a private directory until all changes have succeeded.
  Future<void> publishFamily(
    Map<String, String?> family, {
    required Map<String, DirectoryFileStat?> approved,
    required String? companionFingerprint,
    required bool copy,
    required bool folder,
    required DirectoryFileStat? victim,
    required Future<void> Function() check,
    required Future<void> Function(String)? checkPublished,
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
    var failedCopy = false;
    try {
      if (copy) {
        for (final path in family.keys) {
          final payload = p.join(temp.path, 'copy-${staged.length}');
          staged[path] = payload;
          await copyTree(path, payload, folder);
        }
      }
      await check();
      if (copy) {
        if (staged.length == 2 && companionFingerprint != null) {
          final text = File(staged.values.last);
          if (FileSystemEntity.typeSync(text.path, followLinks: false) !=
                  FileSystemEntityType.file ||
              (await crypto.sha256.bind(text.openRead()).single).toString() !=
                  companionFingerprint) {
            throw DirectoryEntryUnavailable(text.path);
          }
        }
        await verifyCopies(staged, approved);
      }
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
      // Validate the actual publication while every displaced entry can
      // still be restored, even for same-length copies.
      if (target != null && checkPublished != null) {
        await checkPublished(target);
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
      failedCopy = copy;
      // Never erase a backup when an outside writer blocked restoration.
      for (final step in undo.reversed) {
        try {
          native_publish.moveDirectoryWithoutReplacement(step.from, step.to);
          if (copy && staged.containsValue(step.to)) {
            // Quarantine first. Checking the live path before renaming it
            // leaves a window for a different file to enter cleanup.
            final source =
                staged.entries.firstWhere((e) => e.value == step.to).key;
            var owned = false;
            try {
              owned = await discardCopy(source, step.to, approved[source],
                  source == family.keys.first ? null : companionFingerprint,
                  temp: temp.path);
            } finally {
              if (!owned) {
                native_publish.moveDirectoryWithoutReplacement(
                    step.to, step.from);
              }
            }
          }
        } catch (_) {
          retain = true;
        }
      }
      if (retain) throw FileSystemException('Recovery required', temp.path);
      // Staging itself or the live source check can fail before publication.
      // Never sweep an unverified payload into recursive cleanup.
      for (final entry in staged.entries) {
        if (undo.any((step) => step.to == entry.value)) continue;
        try {
          if (await discardCopy(entry.key, entry.value, approved[entry.key],
              entry.key == family.keys.first ? null : companionFingerprint,
              temp: temp.path)) {
            continue;
          }
        } catch (_) {
          // Missing or unreadable entries also leave ownership uncertain.
        }
        retain = true;
        throw DirectoryEntryUnavailable('Recovery required: ${temp.path}');
      }
      rethrow;
    } finally {
      if (!retain) {
        try {
          await temp.delete(recursive: !failedCopy);
        } on FileSystemException {
          // Publication has committed. A cleanup failure must not roll back
          // the references to an entry already moved into place.
        }
      }
    }
  }
}
