import 'dart:async';

/// Serializes overlapping gallery name reservations.
class DirectoryNameLock {
  final Map<String, Future<void>> _tails = {};
  final Object _zoneKey = Object();

  Future<T> withLock<T>(String path, Future<T> Function() action) async {
    final held = Zone.current[_zoneKey] as Set<String>? ?? const {};
    if (held.contains(path)) return action();

    final previous = _tails[path] ?? Future<void>.value();
    final release = Completer<void>();
    final pending = previous.then((_) => release.future);
    _tails[path] = pending;
    await previous;
    try {
      return await runZoned<Future<T>>(
        action,
        zoneValues: {
          _zoneKey: {...held, path},
        },
      );
    } finally {
      release.complete();
      if (identical(_tails[path], pending)) _tails.remove(path);
    }
  }

  Future<T> withLocks<T>(Iterable<String> paths, Future<T> Function() action) {
    final ordered = paths.toSet().toList()..sort();

    Future<T> acquire(int index) {
      if (index == ordered.length) return action();
      return withLock(ordered[index], () => acquire(index + 1));
    }

    return acquire(0);
  }
}
