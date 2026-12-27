import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../l10n/app_localizations.dart';
import '../services/directory_mode.dart';
import '../utils/directory_store.dart';

/// Re-entering the file area invalidates every active library view.
final filesRefreshSignalProvider = StateProvider<int>((ref) => 0);

/// Provider that tracks the currently-active folder path in the Files page.
final filesPageCurrentFolderProvider = StateProvider<String>((ref) => '');

final filesPageNavigateToParentSignalProvider = StateProvider<int>((ref) => 0);
final fileTabFolderResetSignalProvider = StateProvider.family<int, int>(
  (ref, tabIndex) => 0,
);

/// Keeps a visible library current from app writes, native filesystem events,
/// lifecycle resumes and a slow reconciliation timer for lost/unavailable
/// events (including Web). Bursts and scans that overlap are coalesced.
class LibraryRefreshController with WidgetsBindingObserver {
  LibraryRefreshController(
    this.context,
    this.ref,
    this.load, {
    required Set<String> roots,
    required bool active,
  }) {
    this.roots = roots.map(DirectoryMode.canonicalRoot).toSet();
    WidgetsBinding.instance.addObserver(this);
    _active = active;
    _entrySubscription = ref.listenManual(filesRefreshSignalProvider, (
      previous,
      next,
    ) {
      if (_active && _foreground) refresh();
    });
    if (_active) _start();
  }

  final BuildContext context;
  final WidgetRef ref;
  final Future<void> Function() load;
  late final Set<String> roots;
  late bool _active;
  bool _foreground = true;
  bool _started = false;
  bool _disposed = false;
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _refreshErrorShown = false;
  int _refreshErrorGeneration = 0;
  int _changeGeneration = 0;
  int _internalChangeGeneration = 0;
  int _externalChangeGeneration = 0;
  int _nativeChangeGeneration = 0;
  int _loadedNativeChangeGeneration = 0;
  int _metadataSnapshotNativeChangeGeneration = 0;
  int _successfulLoadGeneration = 0;
  int _loadedInternalChangeGeneration = 0;
  int _loadedExternalChangeGeneration = 0;
  int _nativeNoticeGeneration = 0;
  int _acknowledgedNativeNoticeGeneration = 0;
  int _monitorGeneration = 0;
  DirectorySnapshot? _metadataSnapshot;
  DirectorySnapshotScanCursor? _metadataScanCursor;
  bool _metadataReconcileInFlight = false;
  Timer? _debounce;
  Timer? _metadataDebounce;
  Timer? _reconcile;
  final Set<String> _nativeWatchRoots = {};
  bool _pendingNativeChange = false;
  StreamSubscription<DirectoryChange>? _internalChanges;
  final List<StreamSubscription<dynamic>> _nativeWatchers = [];
  late final ProviderSubscription<int> _entrySubscription;

  void _setActive(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    if (active) {
      _start();
    } else {
      _stop();
    }
  }

  void setTabActive(bool active) {
    _setActive(active);
  }

  int get changeGeneration => _changeGeneration;

  void _start() {
    if (!_active || !_foreground || _started || _disposed) return;
    _started = true;
    final generation = ++_monitorGeneration;
    _internalChanges = DirectoryMode.changes.listen((change) {
      if (generation != _monitorGeneration) return;
      if (change.root == '*' ||
          roots.contains(DirectoryMode.canonicalRoot(change.root))) {
        _internalChangeGeneration++;
        _scheduleRefresh();
      }
    });
    _reconcile = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_reconcileMetadata(generation)),
    );
    for (final root in roots) {
      unawaited(_watch(root, generation));
    }
    unawaited(_captureMetadataSnapshot(generation));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_active &&
          _foreground &&
          _started &&
          !_disposed &&
          generation == _monitorGeneration) {
        unawaited(refresh());
      }
    });
  }

  Future<void> _watch(String root, int generation) async {
    try {
      final stream = (await DirectoryMode.store(root)).watch();
      if (!_active ||
          !_foreground ||
          _disposed ||
          generation != _monitorGeneration ||
          stream == null) {
        return;
      }
      _nativeWatchers.add(
        stream.listen(
          (event) => _queueNativeEvent(event, generation),
          onError: (_) => _queueNativeReconcile(generation),
          onDone: () => _queueNativeReconcile(generation),
        ),
      );
      _nativeWatchRoots.add(root);
    } catch (_) {
      // The reconciliation timer remains active if a platform cannot watch.
    }
  }

  void _queueNativeReconcile(int generation) {
    if (!_active ||
        !_foreground ||
        !_started ||
        _disposed ||
        generation != _monitorGeneration) {
      return;
    }
    _nativeNoticeGeneration++;
    _metadataDebounce?.cancel();
    _metadataDebounce = Timer(const Duration(milliseconds: 250), () {
      _metadataDebounce = null;
      unawaited(_reconcileMetadata(generation));
    });
  }

  void _queueNativeEvent(dynamic event, int generation) {
    if (!_active ||
        !_foreground ||
        !_started ||
        _disposed ||
        generation != _monitorGeneration) {
      return;
    }
    final String? path = event.path as String?;
    if (path != null &&
        path
            .replaceAll('\\', '/')
            .split('/')
            .any((segment) => segment.startsWith('.stroom-tmp-'))) {
      return;
    }
    _nativeNoticeGeneration++;
    _pendingNativeChange = true;
    _metadataDebounce?.cancel();
    _metadataDebounce = Timer(const Duration(milliseconds: 300), () {
      _metadataDebounce = null;
      final hasChange = _pendingNativeChange;
      _pendingNativeChange = false;
      _processNativeEvents(
        hasExternalChange: hasChange,
        generation: generation,
      );
    });
  }

  void _processNativeEvents({
    required bool hasExternalChange,
    required int generation,
  }) {
    if (!_active ||
        !_foreground ||
        !_started ||
        _disposed ||
        generation != _monitorGeneration) {
      return;
    }
    if (hasExternalChange) {
      _nativeChangeGeneration++;
      _scheduleRefresh(external: true);
    }
  }

  void _scheduleRefresh({bool external = false}) {
    if (!_active || !_foreground || !_started || _disposed) return;
    _changeGeneration++;
    if (external) _externalChangeGeneration++;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _debounce = null;
      if (_hasUnloadedChanges) unawaited(refresh());
    });
  }

  Future<void> _reconcileMetadata(
    int generation, {
    bool notifyDifference = true,
  }) async {
    if (!_active ||
        !_foreground ||
        !_started ||
        _disposed ||
        generation != _monitorGeneration ||
        roots.length != 1) {
      return;
    }
    if (_metadataReconcileInFlight) return;
    _metadataReconcileInFlight = true;
    try {
      final page = await (await DirectoryMode.store(roots.single))
          .scanSnapshotPage(cursor: _metadataScanCursor, maxEntries: 256);
      if (!_active ||
          !_foreground ||
          !_started ||
          _disposed ||
          generation != _monitorGeneration) {
        await page.cursor?.dispose();
        return;
      }
      _metadataScanCursor = page.cursor;
      if (page.cursor != null) return;
      final previous = _metadataSnapshot;
      final previousNativeGeneration = _metadataSnapshotNativeChangeGeneration;
      final current = page.snapshot;
      _metadataSnapshot = current;
      _metadataSnapshotNativeChangeGeneration = _nativeChangeGeneration;
      final nativeDifferenceWasLoaded =
          _nativeChangeGeneration > previousNativeGeneration &&
          _loadedNativeChangeGeneration >= _nativeChangeGeneration;
      if (previous != null &&
          (!mapEquals(previous.files, current.files) ||
              !setEquals(previous.folders, current.folders)) &&
          !nativeDifferenceWasLoaded) {
        if (notifyDifference) _scheduleRefresh(external: true);
      } else if (previous == null &&
          (_successfulLoadGeneration > 0 || _refreshing)) {
        // The initial provider load may have finished before this first full
        // baseline. Load again so changes encountered late in a large scan are
        // not silently adopted as the baseline on Web.
        unawaited(refresh());
      }
    } catch (error) {
      final cursor = _metadataScanCursor;
      _metadataScanCursor = null;
      await cursor?.dispose();
      _showRefreshFailure(error);
    } finally {
      _metadataReconcileInFlight = false;
    }
  }

  Future<void> refresh() async {
    if (_disposed || !_active || !_foreground || !context.mounted) return;
    _debounce?.cancel();
    _debounce = null;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshAgain = false;
        _debounce?.cancel();
        _debounce = null;
        final internalGeneration = _internalChangeGeneration;
        final externalGeneration = _externalChangeGeneration;
        final nativeGeneration = _nativeChangeGeneration;
        try {
          await load();
          _loadedInternalChangeGeneration = internalGeneration;
          _loadedExternalChangeGeneration = externalGeneration;
          _loadedNativeChangeGeneration = nativeGeneration;
          _successfulLoadGeneration++;
          _refreshErrorShown = false;
          if (_hasUnloadedChanges) {
            _refreshAgain = true;
            _debounce?.cancel();
            _debounce = null;
          }
        } catch (error) {
          _showRefreshFailure(error);
          break;
        }
      } while (_refreshAgain &&
          _active &&
          _foreground &&
          _started &&
          !_disposed);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> refreshOnReturn(int afterGeneration) async {
    if (_changeGeneration > afterGeneration && !_hasUnloadedChanges) {
      return;
    }
    await refresh();
  }

  /// Mark a provider reload performed by a mutation callback as covering all
  /// change events received before it completed.
  void acknowledgeChanges() {
    _loadedInternalChangeGeneration = _internalChangeGeneration;
    // A pending native notification may represent an external write that a
    // provider reload did not include. Let reconciliation compare it against
    // the old baseline instead of adopting it here.
    if (_nativeWatchRoots.containsAll(roots) &&
        _nativeNoticeGeneration == _acknowledgedNativeNoticeGeneration) {
      unawaited(_captureMetadataSnapshot(_monitorGeneration));
    }
    _acknowledgedNativeNoticeGeneration = _nativeNoticeGeneration;
  }

  Future<void> _captureMetadataSnapshot(int generation) async {
    if (!_active ||
        !_foreground ||
        !_started ||
        _disposed ||
        generation != _monitorGeneration ||
        roots.length != 1) {
      return;
    }
    await _reconcileMetadata(generation, notifyDifference: false);
  }

  bool get _hasUnloadedChanges =>
      _loadedInternalChangeGeneration < _internalChangeGeneration ||
      _loadedExternalChangeGeneration < _externalChangeGeneration;

  void _showRefreshFailure(Object error) {
    if (_disposed || !_active || !context.mounted || _refreshErrorShown) return;
    _refreshErrorShown = true;
    final labels = AppLocalizations.of(context)!;
    final generation = ++_refreshErrorGeneration;
    final notice = ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(labels.fileManagerRefreshFailed(error.toString())),
        action: SnackBarAction(label: labels.actionRetry, onPressed: _retry),
      ),
    );
    unawaited(
      notice.closed.then((_) {
        if (!_disposed && generation == _refreshErrorGeneration) {
          _refreshErrorShown = false;
        }
      }),
    );
  }

  Future<void> _retry() async {
    _refreshErrorShown = false;
    await refresh();
    if (_active && _foreground && _started && !_disposed) {
      await _reconcileMetadata(_monitorGeneration);
    }
  }

  void _stop() {
    if (!_started) return;
    _started = false;
    _monitorGeneration++;
    _debounce?.cancel();
    _metadataDebounce?.cancel();
    _pendingNativeChange = false;
    final scanCursor = _metadataScanCursor;
    _metadataScanCursor = null;
    if (scanCursor != null) unawaited(scanCursor.dispose());
    _reconcile?.cancel();
    _internalChanges?.cancel();
    for (final watcher in _nativeWatchers) {
      unawaited(watcher.cancel());
    }
    _nativeWatchers.clear();
    _nativeWatchRoots.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      if (_active) {
        _start();
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _stop();
    }
  }

  void dispose() {
    _disposed = true;
    _stop();
    WidgetsBinding.instance.removeObserver(this);
    _entrySubscription.close();
  }
}

LibraryRefreshController listenForLibraryRefresh(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() load, {
  required Set<String> roots,
  required bool isActiveTab,
}) => LibraryRefreshController(
  context,
  ref,
  load,
  roots: roots,
  active: isActiveTab,
);
