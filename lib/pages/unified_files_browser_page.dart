import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

import '../l10n/app_localizations.dart';
import '../services/directory_library.dart';
import '../services/directory_mode.dart';
import '../utils/directory_file_kind.dart';
import '../utils/directory_store.dart';
import '../utils/folder_path_utils.dart';
import '../utils/natural_sort.dart';
import '../utils/audio_playback.dart';
import '../utils/audio_utils.dart';
import '../utils/video_preview.dart';
import '../utils/video_player_cleanup.dart';
import '../widgets/browser_context_menu_guard.dart';
import '../widgets/constrained_text.dart';
import '../widgets/file_manager_utils.dart';
import '../widgets/stroom_menu_style.dart';
import '../services/unified_file_operations.dart';
import '../widgets/unified_destination_panel.dart';
import '../widgets/unified_rename.dart';
import '../widgets/unified_transfer.dart';
import '../widgets/unified_file_exchange.dart';
import 'files_page_shared.dart';
import 'text_storage_shared.dart' show kTextFileFormats;
import 'unified_file_actions.dart' as media_actions;
import 'unified_task_list/file_opener.dart';
import 'video_gallery_shared.dart' show formatDuration;

class _MouseDraggable extends Draggable<String> {
  const _MouseDraggable({
    required super.data,
    required super.child,
    required super.feedback,
    super.childWhenDragging,
    super.onDragStarted,
    super.onDragEnd,
  }) : super(dragAnchorStrategy: pointerDragAnchorStrategy);

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) =>
      ImmediateMultiDragGestureRecognizer(
        supportedDevices: const {PointerDeviceKind.mouse},
      )..onStart = onStart;
}

/// A filesystem-backed, type-filtered browser over the ordinary `files` tree.
/// This page owns unified location, category filtering, preview, typed file
/// actions, and refresh for the application's shared files library.
class UnifiedFilesBrowserPage extends ConsumerStatefulWidget {
  const UnifiedFilesBrowserPage({
    super.key,
    this.initialFolder,
    this.legacyTabOrder,
    this.initialSelection,
    this.isVisible = true,
    this.onClose,
    this.handleSystemBack = true,
    this.testMiniAudioPlayerFactory,
  });

  final String? initialFolder;
  final List<int>? legacyTabOrder;
  final String? initialSelection;
  final bool isVisible;
  final VoidCallback? onClose;
  final bool handleSystemBack;
  @visibleForTesting
  final AudioPlayerAdapter Function()? testMiniAudioPlayerFactory;

  @override
  ConsumerState<UnifiedFilesBrowserPage> createState() =>
      _UnifiedFilesBrowserPageState();
}

enum _FilesFilter { all, images, videos, audio, text, other }

enum _FilesSort { name, modified, size }

class _TransferCapture {
  final folders = <String, Map<String, DirectoryFileStat?>>{};
  final companions = <String, (String, DirectoryFileStat)?>{};
  late final Future<Map<String, String>> fingerprints;

  Future<Map<String, String>> readFingerprints() async {
    final result = <String, String>{};
    // Snapshot this mutable map before the first await. Clipboard pruning can
    // otherwise change the iterator while a store lookup is in flight.
    final pending = companions.entries.toList(growable: false);
    DirectoryStore? store;
    final preflight = DirectoryPreflight();
    for (final entry in pending) {
      final companion = entry.value;
      if (companion == null) continue;
      try {
        store ??= await DirectoryMode.store('files');
        final current = store;
        result[entry.key] =
            await preflight.read(() => current.fingerprint(companion.$1));
      } catch (_) {
        // Keep checking other roots. A missing digest for an active companion
        // makes the later transfer validation fail closed.
      }
    }
    return result;
  }
}

class _TransferPrunes {
  final paths = <String>[];
  bool restored = false;
  int checked = 0;

  void refresh(DirectorySnapshot snapshot) {
    restored |= paths.any((path) =>
        snapshot.files.containsKey(path) || snapshot.folders.contains(path));
  }

  bool accepts(bool Function(String) wasMoved) {
    if (restored) return false;
    while (checked < paths.length) {
      if (!wasMoved(paths[checked])) return false;
      checked++;
    }
    return true;
  }
}

class _UnifiedFilesBrowserPageState
    extends ConsumerState<UnifiedFilesBrowserPage> {
  DirectorySnapshot _snapshot = (files: {}, folders: {});
  Map<String, List<String>> _treeChildrenByParent = {};
  Map<String, int> _directFilesByFolder = {};
  Set<String> _audioPaths = {};
  late final LibraryRefreshController _refresh;
  final _treeScroll = ScrollController();
  final _treeHorizontalScroll = ScrollController();
  final _contentScroll = ScrollController();
  final _search = TextEditingController();
  final _previewRevision = ValueNotifier(0);
  final Set<String> _expanded = {''};
  final Map<String, Future<Uint8List?>> _thumbnailLoads = {};
  final Map<String, Future<int>> _videoDurationLoads = {};
  final Map<String, Future<String?>> _textPreviewLoads = {};
  AudioPlayerAdapter? _miniAudioPlayer;
  String? _miniAudioPath;
  String? _miniAudioVersion;
  DirectoryFileStat? _miniAudioStat;
  bool _miniAudioLoading = false;
  bool _miniAudioPlaying = false;
  int _miniAudioGeneration = 0;
  int _miniAudioRequestGeneration = 0;
  Duration _miniAudioPosition = Duration.zero;
  Duration _miniAudioDuration = Duration.zero;
  StreamSubscription<Duration>? _miniAudioPositionSubscription;
  StreamSubscription<Duration?>? _miniAudioDurationSubscription;
  StreamSubscription<void>? _miniAudioStateSubscription;
  String _folder = '';
  String? _error;
  String? _query;
  bool _searchEverywhere = false;
  bool _showTree = true;
  bool _showPreview = true;
  bool _grid = false;
  double _treeWidth = 232;
  double _treeIndentStep = 8;
  double _treeRowHeight = 40;
  Size? _lastAvailableSize;
  String? _pendingReveal;
  _FilesFilter _filter = _FilesFilter.all;
  _FilesSort _sort = _FilesSort.name;
  bool _descending = false;
  bool _isLoading = true;
  bool _hasLoadedSnapshot = false;
  List<_FilesFilter> _filterOrder = _FilesFilter.values.toList();
  final Set<String> _userEditedPreferences = <String>{};
  int _scan = 0;
  int _openRequest = 0;
  int _navigationRevision = 0;
  final Stopwatch _filterTapClock = Stopwatch()..start();
  _FilesFilter? _lastFilterTap;
  Duration? _lastFilterTapAt;
  bool _preferencesRestored = false;
  bool _hasNavigatedBeforePreferences = false;
  bool _previewPreferenceExists = false;
  bool _previewDefaultPending = false;
  String? _selected;
  String? _pendingFileTapPath;
  String? _pendingFileTapFolder;
  int? _pendingFileTapNavigationRevision;
  DirectoryFileStat? _pendingFileTapStat;
  int _fileTapGeneration = 0;
  Timer? _fileTapTimer;
  final Set<String> _selection = <String>{};
  // Explicit changes invalidate pending transfers. Refresh pruning is
  // checked against each transfer's committed paths on its next step.
  int _selectionRevision = 0;
  final _transferPrunes = <_TransferPrunes>{};
  bool _selectionMode = false;
  _TransferCapture? _clipboardCapture;
  _TransferCapture? _dragCapture;
  Map<String, (bool, String?)>? _dragRoots;
  int? _dragRevision;
  Map<String, (bool, String?)> _clipboard = {};
  bool _clipboardMoves = false;

  final Set<String> _pendingRenameTargets = <String>{};
  UnifiedRenameSession? _renameSession;
  bool _renameRunning = false;
  bool _renameValidating = false;
  bool _exchangeRunning = false;
  OverlayEntry? _exchangeProgressOverlay;
  ModalRoute<dynamic>? _exchangeRoute;
  ({String title, int? completed, int? total})? _exchangeProgressInfo;
  final _hoveredFolder = ValueNotifier<String?>(null);
  String? _requestedFolder;
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _entriesContextMenuArea = GlobalKey();
  final _treeContextMenuArea = GlobalKey();
  final _contextMenuGuardToken = Object();
  late final ProviderSubscription<int> _parentNavigationSubscription;
  late final ProviderSubscription<int> _filesResetSubscription;

  @override
  void initState() {
    super.initState();
    BrowserContextMenuGuard.register(
      _contextMenuGuardToken,
      _containsContextMenuArea,
    );
    final selection = widget.initialSelection;
    _requestedFolder = widget.initialFolder ??
        (selection == null ? null : p.posix.dirname(selection));
    if (_requestedFolder == '.' || p.posix.isAbsolute(_requestedFolder ?? '')) {
      _requestedFolder = '';
    }
    _folder = _requestedFolder ?? ref.read(filesPageCurrentFolderProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(filesPageCurrentFolderProvider.notifier).state = _folder;
      }
    });
    _parentNavigationSubscription = ref.listenManual(
      filesPageNavigateToParentSignalProvider,
      (previous, next) {
        if (previous != next && _folder.isNotEmpty) _backOneLevel();
      },
    );
    _filesResetSubscription = ref.listenManual(
      fileTabFolderResetSignalProvider(0),
      (previous, next) {
        if (previous != next) {
          _requestedFolder = null;
          _navigate('');
        }
      },
    );
    _refresh = listenForLibraryRefresh(
      context,
      ref,
      _load,
      roots: const {'files'},
      isActiveTab: widget.isVisible,
      handlesLoadErrors: true,
    );
    unawaited(_restorePreferences());
  }

  bool _containsContextMenuArea(Offset position) {
    if (!mounted ||
        !widget.isVisible ||
        !(ModalRoute.of(context)?.isCurrent ?? true) ||
        FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return false;
    }
    for (final key in [_entriesContextMenuArea, _treeContextMenuArea]) {
      final renderObject = key.currentContext?.findRenderObject();
      if (renderObject is RenderBox && renderObject.hasSize) {
        final origin = renderObject.localToGlobal(Offset.zero);
        if ((origin & renderObject.size).contains(position)) return true;
      }
    }
    return false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) {
      _cancelPendingFileActivation();
      _finishExchangeProgress();
    }
    if (identical(route, _exchangeRoute)) return;
    _exchangeRoute?.secondaryAnimation?.removeListener(
      _handleExchangeRouteChange,
    );
    _exchangeRoute = route;
    route?.secondaryAnimation?.addListener(_handleExchangeRouteChange);
  }

  void _handleExchangeRouteChange() {
    if (_exchangeRoute?.isCurrent != true) {
      _cancelPendingFileActivation();
      _finishExchangeProgress();
    }
  }

  @override
  void didUpdateWidget(covariant UnifiedFilesBrowserPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      _cancelPendingFileActivation();
      _openRequest++;
      _refresh.setTabActive(widget.isVisible);
      if (!widget.isVisible) {
        _finishExchangeProgress();
        unawaited(_disposeMiniAudio());
      }
    }
  }

  @override
  void dispose() {
    _cancelPendingFileActivation();
    unawaited(_disposeMiniAudio(notify: false));
    BrowserContextMenuGuard.unregister(_contextMenuGuardToken);
    _hoveredFolder.dispose();
    _refresh.dispose();
    _parentNavigationSubscription.close();
    _filesResetSubscription.close();
    _treeScroll.dispose();
    _treeHorizontalScroll.dispose();
    _contentScroll.dispose();
    _search.dispose();
    _previewRevision.dispose();
    _exchangeRoute?.secondaryAnimation?.removeListener(
      _handleExchangeRouteChange,
    );
    _exchangeRoute = null;
    _exchangeProgressOverlay?.remove();
    _exchangeProgressOverlay = null;
    super.dispose();
  }

  Future<void> _load() async {
    _cancelPendingFileActivation();
    final scan = ++_scan;
    try {
      final store = await DirectoryMode.store('files');
      final snapshot = await store.scanSnapshot();
      if (!mounted || scan != _scan) return;
      final miniPath = _miniAudioPath;
      final miniPlayer = _miniAudioPlayer;
      final miniVersion = _miniAudioVersion;
      var miniAudioChanged = miniPath != null &&
          (snapshot.files[miniPath] == null ||
              snapshot.files[miniPath] != _miniAudioStat);
      if (miniPath != null && !miniAudioChanged) {
        try {
          miniAudioChanged = await store.version(miniPath) != miniVersion;
        } catch (_) {
          miniAudioChanged = true;
        }
      }
      if (!mounted || scan != _scan) return;
      if (miniAudioChanged &&
          miniPath == _miniAudioPath &&
          identical(miniPlayer, _miniAudioPlayer) &&
          miniVersion == _miniAudioVersion) {
        unawaited(_disposeMiniAudio());
      }
      final audioOnlyPaths =
          await DirectoryLibrary.audioOnlySharedContainerPaths(store, snapshot);
      if (!mounted || scan != _scan) return;
      bool isPendingRenameTarget(String path) => _pendingRenameTargets.any(
            (target) => path == target || path.startsWith('$target/'),
          );
      final firstLoad = !_hasLoadedSnapshot;
      final previousFolder = _folder;
      setState(() {
        final previousSelection = _selected;
        if (previousSelection != null &&
            !_renameRunning &&
            !isPendingRenameTarget(previousSelection) &&
            (_snapshot.files.containsKey(previousSelection) !=
                    snapshot.files.containsKey(previousSelection) ||
                _snapshot.folders.contains(previousSelection) !=
                    snapshot.folders.contains(previousSelection))) {
          _selected = null;
          _pendingReveal = null;
        }
        _selection.removeWhere((path) {
          final prune = !_renameRunning &&
              !isPendingRenameTarget(path) &&
              (_snapshot.files.containsKey(path) !=
                      snapshot.files.containsKey(path) ||
                  _snapshot.folders.contains(path) !=
                      snapshot.folders.contains(path));
          if (prune) {
            for (final transfer in _transferPrunes) {
              transfer.paths.add(path);
            }
          }
          return prune;
        });
        if (_selection.isEmpty) _selectionMode = false;
        for (final transfer in _transferPrunes) {
          transfer.refresh(snapshot);
        }
        _snapshot = snapshot;
        _treeChildrenByParent = _indexTreeFolders(snapshot.folders);
        _directFilesByFolder = _indexDirectFiles(snapshot.files.keys);
        _audioPaths = snapshot.files.keys
            .where(
              (path) => DirectoryFileKindClassifier.matches(
                path,
                DirectoryFileKind.audio,
              ),
            )
            .toSet()
          ..addAll(audioOnlyPaths);
        _hasLoadedSnapshot = true;
        _isLoading = false;
        _thumbnailLoads.clear();
        _textPreviewLoads.clear();
        _error = null;
        if (_requestedFolder != null) {
          _folder = _nearestExistingFolder(_requestedFolder!, snapshot.folders);
          _requestedFolder = null;
          _expandAncestors(_folder);
        }
        if (_folder.isNotEmpty &&
            !_renameRunning &&
            !isPendingRenameTarget(_folder) &&
            !snapshot.folders.contains(_folder)) {
          _folder = _nearestExistingFolder(_folder, snapshot.folders);
        }
        ref.read(filesPageCurrentFolderProvider.notifier).state = _folder;
        final selected = widget.initialSelection;
        if (firstLoad &&
            _navigationRevision == 0 &&
            selected != null &&
            (snapshot.files.containsKey(selected) ||
                snapshot.folders.contains(selected)) &&
            p.posix.dirname(selected) == (_folder.isEmpty ? '.' : _folder)) {
          if (!_matches(selected)) _filter = _FilesFilter.all;
          _pendingReveal = selected;
          _selected = selected;
          _selectionRevision++;
          _selection.add(selected);
        }
      });
      _pendingRenameTargets.clear();
      _previewRevision.value++;
      if (firstLoad || previousFolder != _folder) {
        _expandAncestors(_folder);
        _revealCurrentFolder();
      }
    } catch (error) {
      if (!mounted || scan != _scan) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
      rethrow;
    }
  }

  Future<void> _restorePreferences() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final rawOrder = preferences.getStringList('unifiedFiles.filterOrder');
      final preview = preferences.getBool('unifiedFiles.preview');
      if (!mounted) return;
      setState(() {
        if (!_userEditedPreferences.contains('treeWidth')) {
          _treeWidth = (preferences.getDouble('unifiedFiles.treeWidth') ?? 232)
              .clamp(200, 280);
        }
        if (!_userEditedPreferences.contains('tree')) {
          _showTree = preferences.getBool('unifiedFiles.tree') ?? true;
        }
        const legacy = [
          _FilesFilter.text,
          _FilesFilter.audio,
          _FilesFilter.images,
          _FilesFilter.videos,
        ];
        final order = widget.legacyTabOrder ?? const [0, 1, 2, 3];
        if (!_userEditedPreferences.contains('filterOrder') &&
            rawOrder == null &&
            order.asMap().entries.any((entry) => entry.key != entry.value)) {
          _filterOrder = [
            _FilesFilter.all,
            for (final index in order) legacy[index],
            _FilesFilter.other,
          ];
        }
        const keys = [
          'text_view_mode',
          null,
          'image_view_mode',
          'video_view_mode',
        ];
        if (!_userEditedPreferences.contains('grid')) {
          _grid = preferences.getBool('unifiedFiles.grid') ??
              order
                  .map((index) => keys[index])
                  .whereType<String>()
                  .map(preferences.getBool)
                  .whereType<bool>()
                  .firstOrNull ??
              false;
        }
        if (!_userEditedPreferences.contains('preview')) {
          _showPreview = preview ?? false;
          _previewPreferenceExists = preview != null;
        }
        if (!_userEditedPreferences.contains('searchEverywhere')) {
          _searchEverywhere =
              preferences.getBool('unifiedFiles.searchEverywhere') ?? false;
        }
        if (widget.initialFolder == null &&
            widget.initialSelection == null &&
            !_hasNavigatedBeforePreferences) {
          final storedFolder = preferences.getString('unifiedFiles.folder');
          if (storedFolder != null) {
            _folder = _hasLoadedSnapshot
                ? _nearestExistingFolder(storedFolder, _snapshot.folders)
                : storedFolder;
          } else if (_hasLoadedSnapshot) {
            _folder = _nearestExistingFolder(_folder, _snapshot.folders);
          }
          _expandAncestors(_folder);
        }
        final filterWasUntouched = !_userEditedPreferences.contains('filter');
        if (filterWasUntouched) {
          _filter = _FilesFilter.values[(_readInt(
                    preferences,
                    'unifiedFiles.filter',
                  ) ??
                  0)
              .clamp(0, _FilesFilter.values.length - 1)];
        }
        final selection = _selected;
        if (selection != null &&
            selection == widget.initialSelection &&
            filterWasUntouched &&
            !_matches(selection)) {
          _filter = _FilesFilter.all;
        }
        if (!_userEditedPreferences.contains('sort')) {
          _sort = _FilesSort.values[
              (_readInt(preferences, 'unifiedFiles.sort') ?? 0)
                  .clamp(0, _FilesSort.values.length - 1)];
        }
        if (!_userEditedPreferences.contains('descending')) {
          _descending = preferences.getBool('unifiedFiles.descending') ?? false;
        }
        if (!_userEditedPreferences.contains('filterOrder') &&
            rawOrder != null) {
          final decoded = rawOrder
              .map((name) => _FilesFilter.values.where((e) => e.name == name))
              .where((matches) => matches.isNotEmpty)
              .map((matches) => matches.first)
              .toSet();
          if (decoded.length == _FilesFilter.values.length) {
            _filterOrder = rawOrder
                .map(
                  (name) =>
                      _FilesFilter.values.firstWhere((e) => e.name == name),
                )
                .toList();
          }
        }
        _preferencesRestored = true;
      });
      if (widget.legacyTabOrder != null &&
          (rawOrder == null || !preferences.containsKey('unifiedFiles.grid'))) {
        _savePreferences();
      }
      ref.read(filesPageCurrentFolderProvider.notifier).state = _folder;
      _revealCurrentFolder();
    } catch (_) {
      // The browser remains usable without a platform preference store.
    }
  }

  void _syncAdaptivePreview(double width) {
    if (!_preferencesRestored ||
        _previewPreferenceExists ||
        _previewDefaultPending) {
      return;
    }
    final shouldShow = width >= 1400;
    if (_showPreview == shouldShow) return;
    _previewDefaultPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _previewDefaultPending = false;
      if (!mounted || _previewPreferenceExists || _showPreview == shouldShow) {
        return;
      }
      setState(() => _showPreview = shouldShow);
    });
  }

  int? _readInt(SharedPreferences preferences, String key) =>
      preferences.getInt(key);

  Future<void> _saveTreeWidth() async {
    final width = _treeWidth;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setDouble('unifiedFiles.treeWidth', width);
    } catch (_) {
      // Keep the live width even if the preference store is unavailable.
    }
  }

  void _savePreferences() {
    unawaited(() async {
      try {
        final preferences = await SharedPreferences.getInstance();
        await preferences.setBool('unifiedFiles.tree', _showTree);
        await preferences.setBool('unifiedFiles.grid', _grid);
        if (_previewPreferenceExists) {
          await preferences.setBool('unifiedFiles.preview', _showPreview);
        }
        await preferences.setBool(
          'unifiedFiles.searchEverywhere',
          _searchEverywhere,
        );
        await preferences.setString('unifiedFiles.folder', _folder);
        await preferences.setInt('unifiedFiles.filter', _filter.index);
        await preferences.setInt('unifiedFiles.sort', _sort.index);
        await preferences.setBool('unifiedFiles.descending', _descending);
        await preferences.setStringList(
          'unifiedFiles.filterOrder',
          _filterOrder.map((filter) => filter.name).toList(),
        );
      } catch (_) {
        // A preference write must not interrupt browsing.
      }
    }());
  }

  String _nearestExistingFolder(String path, Set<String> folders) {
    if (p.posix.isAbsolute(path)) return '';
    var parent = path;
    while (parent.isNotEmpty && !folders.contains(parent)) {
      final next = p.posix.dirname(parent);
      if (next == '.' || next == parent) return '';
      parent = next;
    }
    return parent;
  }

  bool _matches(String path) {
    switch (_filter) {
      case _FilesFilter.all:
        return true;
      case _FilesFilter.images:
        return DirectoryFileKindClassifier.matches(
          path,
          DirectoryFileKind.image,
        );
      case _FilesFilter.videos:
        return _matchesKind(path, DirectoryFileKind.video);
      case _FilesFilter.audio:
        return _matchesKind(path, DirectoryFileKind.audio);
      case _FilesFilter.text:
        return DirectoryFileKindClassifier.matches(
              path,
              DirectoryFileKind.text,
            ) &&
            !DirectoryFileKindClassifier.isAudioCompanion(path, _audioPaths);
      case _FilesFilter.other:
        return !DirectoryFileKindClassifier.matches(
              path,
              DirectoryFileKind.image,
            ) &&
            !_matchesKind(path, DirectoryFileKind.video) &&
            !_matchesKind(path, DirectoryFileKind.audio) &&
            !DirectoryFileKindClassifier.matches(path, DirectoryFileKind.text);
    }
  }

  bool _matchesKind(String path, DirectoryFileKind kind) {
    return DirectoryFileKindClassifier.matches(
      path,
      kind,
      audioPaths: _audioPaths,
    );
  }

  int _compareNames(String a, String b) {
    final order = compareNatural(p.posix.basename(a), p.posix.basename(b));
    return order == 0 ? a.compareTo(b) : order;
  }

  bool _isVisibleFile(String path, String query) {
    if (!_snapshot.files.containsKey(path) || !_matches(path)) return false;
    if (query.isNotEmpty) {
      if (!p.posix.basename(path).toLowerCase().contains(query)) return false;
      if (!_searchEverywhere &&
          _folder.isNotEmpty &&
          path != _folder &&
          !path.startsWith('$_folder/')) {
        return false;
      }
    } else if (p.posix.dirname(path) != (_folder.isEmpty ? '.' : _folder)) {
      return false;
    }
    return true;
  }

  List<String> get _visibleFiles {
    final query = _query?.trim().toLowerCase() ?? '';
    return _snapshot.files.keys
        .where((path) => _isVisibleFile(path, query))
        .toList()
      ..sort((a, b) {
        final left = _snapshot.files[a]!;
        final right = _snapshot.files[b]!;
        final order = switch (_sort) {
          _FilesSort.name => _compareNames(a, b),
          _FilesSort.modified => left.modified.compareTo(right.modified),
          _FilesSort.size => left.size.compareTo(right.size),
        };
        return _descending ? -order : order;
      });
  }

  List<String> get _visibleFolders {
    final query = _query?.trim().toLowerCase() ?? '';
    return _snapshot.folders.where((path) {
      if (query.isNotEmpty) {
        if (!p.posix.basename(path).toLowerCase().contains(query)) return false;
        return _searchEverywhere ||
            _folder.isEmpty ||
            path == _folder ||
            path.startsWith('$_folder/');
      }
      return p.posix.dirname(path) == (_folder.isEmpty ? '.' : _folder);
    }).toList()
      ..sort(
        (a, b) => _descending ? _compareNames(b, a) : _compareNames(a, b),
      );
  }

  List<String> get _treeFolders {
    if (!_expanded.contains('')) return const [];
    final result = <String>[];
    final pending = <String>[
      ...(_treeChildrenByParent[''] ?? const <String>[]).reversed,
    ];
    while (pending.isNotEmpty) {
      final path = pending.removeLast();
      result.add(path);
      if (_expanded.contains(path)) {
        pending.addAll(
          (_treeChildrenByParent[path] ?? const <String>[]).reversed,
        );
      }
    }
    return result;
  }

  Map<String, List<String>> _indexTreeFolders(Set<String> folders) {
    final childrenByParent = <String, List<String>>{};
    for (final path in folders) {
      final parent = p.posix.dirname(path);
      childrenByParent
          .putIfAbsent(parent == '.' ? '' : parent, () => [])
          .add(path);
    }
    for (final children in childrenByParent.values) {
      children.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    return childrenByParent;
  }

  Map<String, int> _indexDirectFiles(Iterable<String> files) {
    final counts = <String, int>{};
    for (final path in files) {
      final parent = p.posix.dirname(path);
      final folder = parent == '.' ? '' : parent;
      counts.update(folder, (count) => count + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  void _navigate(String path, {String? locate}) {
    _cancelPendingFileActivation();
    _navigationRevision++;
    _hasNavigatedBeforePreferences = true;
    _requestedFolder = null;
    setState(() {
      _folder = path;
      _query = null;
      _search.clear();
      _pendingReveal = _selected = locate;
      _selectionRevision++;
      _selection
        ..clear()
        ..addAll(locate == null ? const <String>[] : <String>[locate]);
      _selectionMode = false;
    });
    ref.read(filesPageCurrentFolderProvider.notifier).state = path;
    _expandAncestors(path);
    _savePreferences();
    if (_contentScroll.hasClients) _contentScroll.jumpTo(0);
    _revealCurrentFolder();
  }

  void _expandAncestors(String path) {
    _expanded.add('');
    if (path.isEmpty) return;
    final parts = path.split('/');
    for (var i = 1; i <= parts.length; i++) {
      _expanded.add(parts.take(i).join('/'));
    }
  }

  void _revealCurrentFolder() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final paths = ['', ..._treeFolders];
      final index = paths.indexOf(_folder);
      final rowHeight = _treeRowHeight;
      if (index >= 0 && _treeScroll.hasClients) {
        final offset = index * rowHeight;
        _treeScroll.jumpTo(
          offset.clamp(0, _treeScroll.position.maxScrollExtent),
        );
      }
      if (_treeHorizontalScroll.hasClients) {
        final horizontal = math.max(
          0,
          _folder.split('/').length * _treeIndentStep + 40 - _treeWidth * .6,
        );
        _treeHorizontalScroll.jumpTo(
          horizontal
              .clamp(0, _treeHorizontalScroll.position.maxScrollExtent)
              .toDouble(),
        );
      }
    });
  }

  void _backOneLevel() {
    if (_folder.isEmpty) return;
    final parent = p.posix.dirname(_folder);
    _navigate(parent == '.' ? '' : parent);
  }

  void _selectFilter(_FilesFilter filter) {
    _cancelPendingFileActivation();
    final now = _filterTapClock.elapsed;
    if (_lastFilterTap == filter &&
        _lastFilterTapAt != null &&
        now - _lastFilterTapAt! <= const Duration(milliseconds: 300)) {
      _navigate('');
    }
    if (_filter != filter) {
      setState(() {
        _navigationRevision++;
        _filter = filter;
        _userEditedPreferences.add('filter');
        _clearExcludedSelection();
      });
      if (_contentScroll.hasClients) _contentScroll.jumpTo(0);
      _savePreferences();
    }
    _lastFilterTap = filter;
    _lastFilterTapAt = now;
  }

  void _clearExcludedSelection() {
    if (_selection.isEmpty && _selected == null) return;
    final visible = {..._visibleFiles, ..._visibleFolders};
    final previousLength = _selection.length;
    _selection.retainAll(visible);
    if (_selection.length != previousLength) _selectionRevision++;
    final path = _selected;
    if (path != null && !visible.contains(path)) {
      _selected = null;
      _pendingReveal = null;
    }
    if (_selection.isEmpty) _selectionMode = false;
  }

  Future<void> _createFolder() async {
    final destination = _folder;
    final strings = AppLocalizations.of(context)!;
    var draft = '';
    final form = GlobalKey<FormState>();
    void submit(BuildContext dialogContext) {
      if (form.currentState!.validate()) {
        Navigator.pop(dialogContext, draft.trim());
      }
    }

    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        title: ConstrainedText(
          strings.fileManagerCreateFolder,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        content: Form(
          key: form,
          child: TextFormField(
            onChanged: (value) => draft = value,
            autofocus: true,
            decoration: InputDecoration(
              label: ConstrainedText(strings.fileManagerFolderNameHint),
              errorMaxLines: 4,
            ),
            validator: (value) {
              final name = value?.trim() ?? '';
              final kind = strings.batchDlgFolderName;
              if (name.isEmpty) return strings.batchDlgNameEmpty(kind);
              if (name.endsWith('.')) {
                return strings.batchDlgNameTrailingDot(kind);
              }
              if (name.contains('/') || !DirectoryStore.isValidPath(name)) {
                return strings.filesInvalidFolderName;
              }
              return null;
            },
            onFieldSubmitted: (_) => submit(dialogContext),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: ConstrainedText(
              strings.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          FilledButton(
            onPressed: () => submit(dialogContext),
            child: ConstrainedText(
              strings.fileManagerCreate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      if (_folder != destination ||
          (destination.isNotEmpty &&
              !_snapshot.folders.contains(destination))) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.fileManagerCreateFolderFailed(
                destination.isEmpty ? strings.fileManagerRoot : destination,
              ),
            ),
          ),
        );
        return;
      }
      final revision = _navigationRevision;
      final openRequest = _openRequest;
      final requested = destination.isEmpty ? name : '$destination/$name';
      final path =
          await (await DirectoryMode.store('files')).createFolder(requested);
      final generation = _refresh.changeGeneration;
      try {
        await _load();
      } catch (_) {
        // The mutation succeeded. The load banner offers a retry.
        return;
      }
      if (!mounted || !_snapshot.folders.contains(path)) return;
      if (_refresh.changeGeneration == generation) {
        _refresh.acknowledgeChanges();
      }
      if (revision == _navigationRevision &&
          openRequest == _openRequest &&
          _folder == destination) {
        _navigate(path);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.fileManagerCreateFolderFailed(error.toString()),
          ),
        ),
      );
    }
  }

  void _setExchangeProgress(
    AppLocalizations strings, {
    required String title,
    int? completed,
    int? total,
  }) {
    if (!mounted ||
        !widget.isVisible ||
        (ModalRoute.of(context)?.isCurrent ?? true) == false) {
      return;
    }
    _exchangeProgressInfo = (title: title, completed: completed, total: total);
    final existing = _exchangeProgressOverlay;
    if (existing != null) {
      existing.markNeedsBuild();
      return;
    }
    final entry = OverlayEntry(
      builder: (overlayContext) {
        final progress = _exchangeProgressInfo;
        if (progress == null) return const SizedBox.shrink();
        final hasCounts = progress.completed != null && progress.total != null;
        final statusLabel = hasCounts
            ? '${progress.title} · ${progress.completed}/${progress.total}'
            : progress.title == strings.statusInProgress
                ? progress.title
                : '${progress.title} · ${strings.statusInProgress}';
        final scheme = Theme.of(overlayContext).colorScheme;
        return Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Material(
                  color: scheme.inverseSurface,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Semantics(
                      liveRegion: true,
                      container: true,
                      label: statusLabel,
                      child: ExcludeSemantics(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ConstrainedText(
                              statusLabel,
                              maxLines: 1,
                              style: TextStyle(color: scheme.onInverseSurface),
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: hasCounts && progress.total! > 0
                                  ? progress.completed! / progress.total!
                                  : null,
                              backgroundColor: scheme.onInverseSurface
                                  .withValues(alpha: 0.2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    _exchangeProgressOverlay = entry;
    Overlay.of(context).insert(entry);
  }

  void _finishExchangeProgress() {
    if (!mounted) return;
    final entry = _exchangeProgressOverlay;
    if (entry == null) return;
    _exchangeProgressOverlay = null;
    _exchangeProgressInfo = null;
    entry.remove();
  }

  void _reportExchangeAlreadyRunning() {
    if (!mounted) return;
    _setExchangeProgress(
      AppLocalizations.of(context)!,
      title: AppLocalizations.of(context)!.statusInProgress,
    );
  }

  List<String> _importFailureDetails(
    UnifiedImportResult result,
    Iterable<String> collectionFailures,
  ) =>
      [
        ...result.failures.map(
          (failure) => failure.path.isEmpty
              ? failure.message
              : '${failure.path}: ${failure.message}',
        ),
        ...collectionFailures,
      ];

  String _importSummary(
    AppLocalizations strings,
    UnifiedImportResult result, {
    Iterable<String> collectionFailures = const <String>[],
    Object? refreshError,
  }) {
    final summary = strings.fileManagerFolderAndFilesCount(
      result.importedFiles,
      result.importedFolders,
    );
    final failures = _importFailureDetails(result, collectionFailures);
    final details = failures.isEmpty
        ? summary
        : '$summary · ${strings.fileManagerImportFailed(failures.length)}';
    if (refreshError == null) return details;
    return '$details · ${strings.fileManagerRefreshFailed(refreshError)}';
  }

  void _showImportFailureDetails(
    AppLocalizations strings,
    UnifiedImportResult result, {
    Iterable<String> collectionFailures = const <String>[],
    Object? refreshError,
  }) {
    final failures = _importFailureDetails(result, collectionFailures);
    if (!mounted || failures.isEmpty) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.fileManagerImportFailed(failures.length)),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.55,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.fileManagerFolderAndFilesCount(
                    result.importedFiles,
                    result.importedFolders,
                  ),
                ),
                if (refreshError != null) ...[
                  const SizedBox(height: 8),
                  Text(strings.fileManagerRefreshFailed(refreshError)),
                ],
                const SizedBox(height: 12),
                SelectableText(failures.join('\n\n')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(strings.actionClose),
          ),
        ],
      ),
    );
  }

  Future<void> _importFiles({String? destination}) async {
    if (_exchangeRunning) {
      _reportExchangeAlreadyRunning();
      return;
    }
    final route = ModalRoute.of(context);
    if (!widget.isVisible || !(route?.isCurrent ?? true)) return;
    final target = destination ?? _folder;
    final generation = _navigationRevision;
    final strings = AppLocalizations.of(context)!;
    setState(() => _exchangeRunning = true);
    bool active() =>
        mounted &&
        widget.isVisible &&
        (route?.isCurrent ?? true) &&
        generation == _navigationRevision &&
        _folder == target;
    try {
      final result = await UnifiedFileExchange.pickAndImport(
        destinationFolder: target,
        shouldContinue: active,
        onProgress: (completed, total, _) => _setExchangeProgress(
          strings,
          title: strings.fileManagerImport,
          completed: completed,
          total: total,
        ),
      );
      if (!mounted || !active()) return;
      final cleanCancel = result.cancelled &&
          result.importedFiles == 0 &&
          result.importedFolders == 0 &&
          result.failures.isEmpty;
      if (cleanCancel) return;
      Object? refreshError;
      try {
        await _load();
      } catch (error) {
        refreshError = error;
      }
      if (!mounted || !active()) return;
      if (result.importedFiles == 0 &&
          result.importedFolders == 0 &&
          result.failures.isEmpty &&
          refreshError == null) {
        return;
      }
      _finishExchangeProgress();
      if (result.failures.isNotEmpty) {
        _showImportFailureDetails(strings, result, refreshError: refreshError);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _importSummary(strings, result, refreshError: refreshError),
            ),
          ),
        );
      }
    } catch (error) {
      _finishExchangeProgress();
      if (mounted && active()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.fileManagerImportError(error.toString())),
          ),
        );
      }
    } finally {
      _finishExchangeProgress();
      if (mounted) setState(() => _exchangeRunning = false);
    }
  }

  Future<void> _importDroppedEntries(
    List<UnifiedImportEntry> entries,
    bool Function() shouldContinue, {
    required String destination,
    List<String> collectionFailures = const <String>[],
  }) async {
    if (!shouldContinue()) return;
    if (_exchangeRunning) {
      _reportExchangeAlreadyRunning();
      return;
    }
    if (entries.isEmpty && collectionFailures.isEmpty) return;
    final strings = AppLocalizations.of(context)!;
    setState(() => _exchangeRunning = true);
    try {
      final result = await UnifiedFileExchange.importEntries(
        destinationFolder: destination,
        entries: entries,
        shouldContinue: shouldContinue,
        onProgress: (completed, total, _) => _setExchangeProgress(
          strings,
          title: strings.fileManagerImport,
          completed: completed,
          total: total,
        ),
      );
      if (!mounted || !shouldContinue()) return;
      final cleanCancel = result.cancelled &&
          result.importedFiles == 0 &&
          result.importedFolders == 0 &&
          result.failures.isEmpty &&
          collectionFailures.isEmpty;
      if (cleanCancel) return;
      Object? refreshError;
      try {
        await _load();
      } catch (error) {
        refreshError = error;
      }
      if (!mounted ||
          !shouldContinue() ||
          !widget.isVisible ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      if (result.importedFiles == 0 &&
          result.importedFolders == 0 &&
          result.failures.isEmpty &&
          collectionFailures.isEmpty &&
          refreshError == null) {
        return;
      }
      _finishExchangeProgress();
      if (result.failures.isNotEmpty || collectionFailures.isNotEmpty) {
        _showImportFailureDetails(
          strings,
          result,
          collectionFailures: collectionFailures,
          refreshError: refreshError,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _importSummary(strings, result, refreshError: refreshError),
            ),
          ),
        );
      }
    } finally {
      _finishExchangeProgress();
      if (mounted) setState(() => _exchangeRunning = false);
    }
  }

  Future<void> _exportSelection({Iterable<String>? paths}) async {
    final route = ModalRoute.of(context);
    final messenger = ScaffoldMessenger.of(context);
    bool active() => mounted && widget.isVisible && (route?.isCurrent ?? true);
    if (!active()) return;
    if (_exchangeRunning) {
      _reportExchangeAlreadyRunning();
      return;
    }
    final selected = _actionableSelection(paths ?? _activeSelection)
        .where(
          (path) =>
              _snapshot.files.containsKey(path) ||
              _snapshot.folders.contains(path),
        )
        .toSet();
    final strings = AppLocalizations.of(context)!;
    setState(() => _exchangeRunning = true);
    _setExchangeProgress(strings, title: strings.fileManagerExport);
    try {
      final store = await DirectoryMode.store('files');
      if (!active()) return;
      final single = selected.length == 1 ? selected.single : null;
      if (single != null &&
          _snapshot.files.containsKey(single) &&
          !(_audioPaths.contains(single) &&
              _snapshot.files.keys.any(
                (candidate) => DirectoryFileKindClassifier.isAudioCompanion(
                  candidate,
                  {single},
                ),
              ))) {
        final path = single;
        final bytes = await store.read(path);
        if (!active()) return;
        final extension = p.posix.extension(path).replaceFirst('.', '');
        final result = await UnifiedFileExchange.exportSingleFile(
          fileName: p.posix.basename(path),
          bytes: bytes,
          extension: extension,
          dialogTitle: strings.fileManagerExport,
        );
        _finishExchangeProgress();
        if (active() && result.error != null) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                strings.fileManagerExportError(result.error.toString()),
              ),
            ),
          );
        } else if (active() && !result.cancelled) {
          messenger.showSnackBar(
            SnackBar(content: Text(strings.fileManagerFilesCount(1))),
          );
        }
        return;
      }
      final selection = await UnifiedFileExchange.collectSelectionForExport(
        store: store,
        snapshot: _snapshot,
        selectedPaths: selected,
        audioPaths: _audioPaths,
      );
      if (!active()) return;
      final result = await UnifiedFileExchange.exportSelection(
        files: selection.files,
        audioPaths: selection.audioPaths,
        folders: selection.folders,
        archiveFileName: 'files-export.zip',
        dialogTitle: strings.fileManagerExport,
      );
      _finishExchangeProgress();
      if (!active() || result.cancelled) return;
      final message = result.error == null
          ? strings.fileManagerFolderAndFilesCount(
              result.exportedFiles,
              result.exportedFolders,
            )
          : strings.fileManagerExportError(result.error.toString());
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      _finishExchangeProgress();
      if (active()) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.fileManagerExportError(error.toString())),
          ),
        );
      }
    } finally {
      _finishExchangeProgress();
      if (mounted) setState(() => _exchangeRunning = false);
    }
  }

  Future<void> _showNewMenu(BuildContext anchorContext) async {
    _cancelPendingFileActivation();
    final actions = await media_actions.UnifiedFileActions.createActions(
      context,
      ref,
      currentFolder: _folder,
      onChanged: _refresh.refresh,
    );
    if (!mounted || !anchorContext.mounted || !widget.isVisible) return;
    final box = anchorContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    );
    final selection = await showMenu<int>(
      context: context,
      color: StroomMenuStyle.surface(context),
      shape: StroomMenuStyle.popupMenu(Theme.of(context).colorScheme).shape,
      position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
      items: [
        PopupMenuItem(
          value: 0,
          child: ConstrainedText(
            AppLocalizations.of(context)!.fileManagerCreateFolder,
            maxLines: 1,
          ),
        ),
        PopupMenuItem(
          value: 1,
          child: ConstrainedText(
            AppLocalizations.of(context)!.fileManagerImport,
            maxLines: 1,
          ),
        ),
        const PopupMenuDivider(),
        for (var i = 0; i < actions.length; i++)
          PopupMenuItem(
            value: i + 2,
            child: Semantics(
              label: actions[i].semanticsLabel,
              excludeSemantics: actions[i].semanticsLabel != null,
              child: Row(
                children: [
                  Icon(actions[i].icon, size: 20),
                  const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedText(actions[i].label, maxLines: 1),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    if (!mounted || selection == null) return;
    if (selection == 0) {
      await _createFolder();
    } else if (selection == 1) {
      await _importFiles();
    } else {
      await actions[selection - 2].invoke();
    }
  }

  Widget _newMenuButton(
    AppLocalizations strings, {
    bool compact = false,
    bool floating = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final corner = BorderRadius.circular(12);
    return Builder(
      builder: (anchorContext) => Tooltip(
        message: strings.filesNew,
        child: InkWell(
          borderRadius: floating ? BorderRadius.circular(28) : corner,
          onTap: () => unawaited(_showNewMenu(anchorContext)),
          child: compact
              ? const SizedBox(width: 48, height: 48, child: Icon(Icons.add))
              : Ink(
                  decoration: ShapeDecoration(
                    color: floating ? scheme.primaryContainer : scheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          floating ? BorderRadius.circular(28) : corner,
                    ),
                    shadows: floating
                        ? [
                            BoxShadow(
                              color: scheme.shadow.withValues(alpha: 0.24),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : const [],
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: floating ? 56 : 48,
                      minWidth: floating ? 56 : 0,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: floating ? 20 : 16,
                        vertical: floating ? 16 : 12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add,
                            color: floating
                                ? scheme.onPrimaryContainer
                                : scheme.onPrimary,
                          ),
                          const SizedBox(width: 8),
                          ConstrainedText(
                            strings.filesNew,
                            maxLines: 1,
                            style: TextStyle(
                              color: floating
                                  ? scheme.onPrimaryContainer
                                  : scheme.onPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Future<void> _open(String relative) async {
    _cancelPendingFileActivation();
    final request = ++_openRequest;
    final folder = _folder;
    final file = _snapshot.files[relative];
    final isAudioPrimary = _audioPaths.contains(relative);
    final isAudioCompanion = _isAudioCompanion(relative);
    // Every open is tied to what the user actually saw in this snapshot. A
    // path can be replaced between refresh and activation, including ordinary
    // text and files routed through the system opener.
    final expectedVersion = _versionForStat(file);
    final audioPath = isAudioCompanion
        ? relative.substring(0, relative.length - '.txt'.length)
        : null;
    final expectedAudioVersion =
        audioPath == null ? null : _versionForStat(_snapshot.files[audioPath]);
    final revision = _navigationRevision;
    bool active() =>
        mounted &&
        widget.isVisible &&
        request == _openRequest &&
        folder == _folder &&
        file != null &&
        file == _snapshot.files[relative] &&
        revision == _navigationRevision;
    if (_miniAudioPath != null) {
      await _disposeMiniAudio();
      if (!active()) return;
    }
    try {
      final store = await DirectoryMode.store('files');
      if (!mounted || !active()) return;
      String? currentVersion;
      try {
        currentVersion = await store.version(relative);
      } on DirectoryEntryUnavailable {
        // Treat a removed selection like any other stale snapshot.
      }
      if (expectedVersion == null || currentVersion != expectedVersion) {
        if (!mounted || !active()) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .taskFlowUiSelectedFilesUnavailable(1),
            ),
          ),
        );
        await _refresh.refresh();
        return;
      }
      if (!mounted || !active()) return;
      final path = await store.nativePath(relative) ?? 'files/$relative';
      if (!mounted || !active()) return;
      final extension = p.extension(relative).toLowerCase();
      if (const {'.mov', '.avi', '.flv', '.mpeg', '.mpg'}.contains(extension)) {
        // These containers can hold audio as well as video. Keep the existing
        // content probe so audio-only files still reach the audio player.
        final before = _refresh.changeGeneration;
        await openFile(
          path,
          context,
          expectedVersion: expectedVersion,
          canOpen: active,
        );
        if (mounted) await _refresh.refreshOnReturn(before);
        return;
      }
      final typedOpen = media_actions.UnifiedFileActions.supportsOpen(relative);
      if (typedOpen) {
        await media_actions.UnifiedFileActions.open(
          context,
          ref,
          relativePath: relative,
          onChanged: _refresh.refresh,
          expectedVersion: expectedVersion,
          expectedAudioVersion: expectedAudioVersion,
          requireSnapshotVersions: true,
          canOpen: active,
        );
        return;
      }
      final before = _refresh.changeGeneration;
      await openSystemFile(path, context);
      if (mounted) await _refresh.refreshOnReturn(before);
    } catch (error) {
      if (!mounted || !active()) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!
                .fileManagerOpenFailed(error.toString()),
          ),
        ),
      );
      await _refresh.refresh();
    }
  }

  String? _versionForStat(DirectoryFileStat? stat) => stat == null
      ? null
      : '${stat.size}:${stat.modified.microsecondsSinceEpoch}';

  Map<String, (bool, String?)>? _captureSelectionRoots(Iterable<String> paths) {
    final roots = paths.toSet();
    if (roots.isEmpty) return null;
    final result = <String, (bool, String?)>{};
    for (final path in roots) {
      final isFolder = _snapshot.folders.contains(path);
      final stat = _snapshot.files[path];
      if (isFolder == (stat != null)) return null;
      final version = isFolder ? null : _versionForStat(stat);
      result[path] = (isFolder, version);
    }
    return result;
  }

  Future<bool> _selectionRootsMatch(
    Map<String, (bool, String?)> expected, {
    required bool Function() reportStale,
  }) async {
    try {
      final store = await DirectoryMode.store('files');
      final preflight = DirectoryPreflight();
      final foldersByParent = <String, Set<String>>{};
      for (final entry in expected.entries) {
        if (entry.value.$1) {
          final parent = FolderPathUtils.getParentFolderPath(entry.key);
          (foldersByParent[parent] ??= {}).add(entry.key);
        } else {
          if (entry.value.$2 == null ||
              await preflight.read(() => store.version(entry.key)) !=
                  entry.value.$2) {
            throw DirectoryEntryUnavailable(entry.key);
          }
        }
      }
      for (final group in foldersByParent.entries) {
        for (final child in await preflight.read(() => store.list(group.key))) {
          if (child.isFolder) group.value.remove(child.path);
        }
        if (group.value.isNotEmpty) {
          throw DirectoryEntryUnavailable(group.value.first);
        }
      }
      return mounted;
    } on DirectoryEntryUnavailable {
      if (reportStale()) _reportUnavailableSelection(expected.length);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                AppLocalizations.of(context)!.fileManagerRefreshFailed(error)),
          ),
        );
      }
    }
    return false;
  }

  void _reportUnavailableSelection(int count, {bool refresh = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          AppLocalizations.of(context)!
              .taskFlowUiSelectedFilesUnavailable(count),
        ),
      ),
    );
    if (refresh) unawaited(_refresh.refresh());
  }

  bool _selectionMatches(Set<String> expected) {
    final current = _activeSelection.toSet();
    return mounted &&
        current.length == expected.length &&
        expected.containsAll(current);
  }

  Future<void> _toggleMiniAudio(String path) async {
    _cancelPendingFileActivation();
    if (!widget.isVisible || !mounted) return;
    final current = _miniAudioPlayer;
    if (current != null && _miniAudioPath == path) {
      if (_miniAudioLoading) return;
      if (current.playing) {
        current.pause();
      } else {
        await current.play();
      }
      if (mounted && identical(current, _miniAudioPlayer)) {
        setState(() => _miniAudioPlaying = current.playing);
      }
      return;
    }
    final requestGeneration = ++_miniAudioRequestGeneration;
    await _disposeMiniAudio(invalidateRequest: false);
    final expectedStat = _snapshot.files[path];
    if (expectedStat == null ||
        requestGeneration != _miniAudioRequestGeneration ||
        !mounted ||
        !widget.isVisible) {
      return;
    }
    final strings = AppLocalizations.of(context)!;
    final messenger = ScaffoldMessenger.of(context);
    late final DirectoryStore store;
    late final String version;
    try {
      store = await DirectoryMode.store('files');
      if (requestGeneration != _miniAudioRequestGeneration ||
          !mounted ||
          !widget.isVisible) {
        return;
      }
      version = await store.version(path);
    } catch (error) {
      if (requestGeneration == _miniAudioRequestGeneration && mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.fileManagerOpenFailed(error.toString())),
          ),
        );
      }
      return;
    }
    if (requestGeneration != _miniAudioRequestGeneration ||
        !mounted ||
        !widget.isVisible ||
        _snapshot.files[path] != expectedStat) {
      return;
    }
    final player =
        widget.testMiniAudioPlayerFactory?.call() ?? AudioPlayerAdapter();
    final playerGeneration = ++_miniAudioGeneration;
    setState(() {
      _miniAudioPlayer = player;
      _miniAudioPath = path;
      _miniAudioVersion = version;
      _miniAudioStat = expectedStat;
      _miniAudioLoading = true;
      _miniAudioPlaying = false;
      _miniAudioPosition = Duration.zero;
      _miniAudioDuration = Duration.zero;
    });
    _miniAudioPositionSubscription = player.positionStream.listen((position) {
      if (mounted && identical(_miniAudioPlayer, player)) {
        setState(() => _miniAudioPosition = position);
      }
    });
    _miniAudioDurationSubscription = player.durationStream.listen((duration) {
      if (mounted && identical(_miniAudioPlayer, player) && duration != null) {
        setState(() => _miniAudioDuration = duration);
      }
    });
    _miniAudioStateSubscription = player.stateStream.listen((_) {
      if (mounted && identical(_miniAudioPlayer, player)) {
        setState(() => _miniAudioPlaying = player.playing);
      }
    });
    try {
      if (kIsWeb) {
        final bytes = await store.read(path);
        final extension = p.extension(path).replaceFirst('.', '').toLowerCase();
        await player.load(createAudioUrl(bytes, getMimeType(extension)));
      } else {
        final nativePath = await store.nativePath(path);
        if (nativePath == null) throw StateError('Audio file is unavailable');
        await player.load(nativePath);
      }
      if (playerGeneration != _miniAudioGeneration ||
          !identical(_miniAudioPlayer, player)) {
        await player.dispose();
        return;
      }
      final currentVersion = await store.version(path);
      if (playerGeneration != _miniAudioGeneration ||
          requestGeneration != _miniAudioRequestGeneration ||
          !identical(_miniAudioPlayer, player)) {
        await player.dispose();
        return;
      }
      if (!mounted || !widget.isVisible || currentVersion != version) {
        await _disposeMiniAudio();
        return;
      }
      unawaited(_startMiniAudio(player, strings, messenger));
    } catch (error) {
      if (mounted && identical(_miniAudioPlayer, player)) {
        await _disposeMiniAudio();
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.fileManagerOpenFailed(error.toString())),
          ),
        );
      } else {
        await player.dispose();
      }
    } finally {
      if (mounted && identical(_miniAudioPlayer, player)) {
        setState(() => _miniAudioLoading = false);
      }
    }
  }

  Future<void> _startMiniAudio(
    AudioPlayerAdapter player,
    AppLocalizations strings,
    ScaffoldMessengerState messenger,
  ) async {
    try {
      await player.play();
    } catch (error) {
      if (mounted && identical(_miniAudioPlayer, player)) {
        await _disposeMiniAudio();
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.fileManagerOpenFailed(error.toString())),
          ),
        );
      }
    }
  }

  Future<void> _disposeMiniAudio({
    bool notify = true,
    bool invalidateRequest = true,
  }) async {
    if (invalidateRequest) _miniAudioRequestGeneration++;
    final generation = ++_miniAudioGeneration;
    final player = _miniAudioPlayer;
    final positionSubscription = _miniAudioPositionSubscription;
    final durationSubscription = _miniAudioDurationSubscription;
    final stateSubscription = _miniAudioStateSubscription;
    _miniAudioPlayer = null;
    _miniAudioPositionSubscription = null;
    _miniAudioDurationSubscription = null;
    _miniAudioStateSubscription = null;
    await positionSubscription?.cancel();
    await durationSubscription?.cancel();
    await stateSubscription?.cancel();
    await player?.dispose();
    if (generation != _miniAudioGeneration) return;
    if (notify && mounted) {
      setState(() {
        _miniAudioPath = null;
        _miniAudioVersion = null;
        _miniAudioStat = null;
        _miniAudioLoading = false;
        _miniAudioPlaying = false;
        _miniAudioPosition = Duration.zero;
        _miniAudioDuration = Duration.zero;
      });
    } else {
      _miniAudioPath = null;
      _miniAudioVersion = null;
      _miniAudioStat = null;
      _miniAudioLoading = false;
      _miniAudioPlaying = false;
      _miniAudioPosition = Duration.zero;
      _miniAudioDuration = Duration.zero;
    }
  }

  void _selectPreview(String path) {
    _openRequest++;
    setState(() {
      _selected = path;
      _selectionMode = false;
      _selectionRevision++;
      _selection
        ..clear()
        ..add(path);
    });
  }

  void _cancelPendingFileActivation() {
    _fileTapGeneration++;
    _fileTapTimer?.cancel();
    _fileTapTimer = null;
    _pendingFileTapPath = null;
    _pendingFileTapFolder = null;
    _pendingFileTapNavigationRevision = null;
    _pendingFileTapStat = null;
  }

  bool _pendingFileActivationIsCurrent(String path, int generation) {
    final stat = _pendingFileTapStat;
    final keyboard = HardwareKeyboard.instance;
    return mounted &&
        widget.isVisible &&
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        generation == _fileTapGeneration &&
        _pendingFileTapPath == path &&
        _pendingFileTapFolder == _folder &&
        _pendingFileTapNavigationRevision == _navigationRevision &&
        stat != null &&
        _snapshot.files[path] == stat &&
        _isVisibleFile(path, _query?.trim().toLowerCase() ?? '') &&
        !_selectionMode &&
        !keyboard.isShiftPressed &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed;
  }

  void _activateFileRow(String path, bool compact) {
    final keyboard = HardwareKeyboard.instance;
    if (_selectionMode ||
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed) {
      _cancelPendingFileActivation();
      _activateEntry(path, () {});
      return;
    }

    final pendingGeneration = _fileTapGeneration;
    if (_pendingFileTapPath == path &&
        _pendingFileActivationIsCurrent(path, pendingGeneration)) {
      _cancelPendingFileActivation();
      unawaited(_open(path));
      return;
    }

    _cancelPendingFileActivation();
    final stat = _snapshot.files[path];
    if (stat == null) return;
    final generation = _fileTapGeneration;
    final folder = _folder;
    final navigationRevision = _navigationRevision;
    _pendingFileTapPath = path;
    _pendingFileTapFolder = folder;
    _pendingFileTapNavigationRevision = navigationRevision;
    _pendingFileTapStat = stat;
    _activateEntry(path, () => _selectPreview(path));
    _fileTapTimer = Timer(kDoubleTapTimeout, () {
      final isCurrent = _pendingFileActivationIsCurrent(path, generation);
      _cancelPendingFileActivation();
      if (compact && isCurrent) unawaited(_showCompactPreview(path));
    });
  }

  void _toggleSelection(String path) {
    _cancelPendingFileActivation();
    setState(() {
      _selected = path;
      _selectionMode = true;
      _selectionRevision++;
      if (!_selection.add(path)) _selection.remove(path);
      if (_selection.isEmpty) _selectionMode = false;
    });
  }

  Set<String> get _activeSelection => Set<String>.of(_selection);

  Set<String> _actionableSelection(Iterable<String> paths) {
    final selected = paths.toSet();
    return selected.where((path) {
      if (_isAudioCompanion(path)) {
        return false;
      }
      return !hasTransferAncestor(
          path,
          (folder) =>
              selected.contains(folder) && _snapshot.folders.contains(folder));
    }).toSet();
  }

  bool _isAudioCompanion(String path) =>
      _snapshot.files.containsKey(path) &&
      DirectoryFileKindClassifier.isAudioCompanion(path, _audioPaths);

  bool _canDropOn(String source, String target) {
    if (target.isNotEmpty && !_snapshot.folders.contains(target)) return false;
    final sources = _selection.contains(source)
        ? _actionableSelection(_selection)
        : <String>{source};
    final movable = sources.where(
      (path) => FolderPathUtils.getParentFolderPath(path) != target,
    );
    return movable.isNotEmpty &&
        movable.every(
          (path) =>
              !_isAudioCompanion(path) &&
              path != target &&
              (!_snapshot.folders.contains(path) ||
                  !target.startsWith('$path/')),
        );
  }

  void _moveDraggedItem(String source, String target) {
    if (_dragCapture == null ||
        _dragRevision != _selectionRevision ||
        !_selection.contains(source)) {
      return;
    }
    unawaited(
      _transferSelection(
        UnifiedDestinationOperation.move,
        paths: _activeSelection,
        destinationFolder: target,
        capture: _dragCapture,
        expectedRoots: _dragRoots,
      ),
    );
  }

  Widget _dropTarget(String target, Widget child) => DragTarget<String>(
        onWillAcceptWithDetails: (details) => _canDropOn(details.data, target),
        onAcceptWithDetails: (details) =>
            _moveDraggedItem(details.data, target),
        builder: (context, candidates, rejected) => DecoratedBox(
          decoration: BoxDecoration(
            color: candidates.isEmpty
                ? null
                : Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: child,
        ),
      );

  Widget _mouseDragHandle(String path, Widget child) => _MouseDraggable(
        data: path,
        onDragStarted: () {
          _cancelPendingFileActivation();
          if (!_selection.contains(path)) {
            setState(() {
              _selectionMode = true;
              _selected = path;
              _selectionRevision++;
              _selection
                ..clear()
                ..add(path);
            });
          }
          _dragRevision = _selectionRevision;
          _dragRoots = _captureSelectionRoots(_actionableSelection(_selection));
          _dragCapture =
              _dragRoots == null ? null : _captureTransfer(_dragRoots!);
        },
        onDragEnd: (_) {
          _dragRoots = null;
          _dragCapture = null;
        },
        feedback: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ConstrainedText(p.posix.basename(path), maxLines: 1),
          ),
        ),
        childWhenDragging: Opacity(opacity: .4, child: child),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Stack(
            alignment: AlignmentDirectional.bottomEnd,
            clipBehavior: Clip.none,
            children: [
              child,
              Icon(
                Icons.drag_indicator,
                size: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      );

  void _captureClipboard(bool move) {
    _clipboardMoves = move;
    _clipboard = _captureSelectionRoots(_actionableSelection(_selection)) ?? {};
    _clipboardCapture = _captureTransfer(_clipboard);
    if (_clipboardCapture == null) _clipboard = {};
  }

  _TransferCapture? _captureTransfer(Map<String, (bool, String?)> roots) {
    final captureState = _TransferCapture();
    for (final entry in roots.entries) {
      if (entry.value.$1) {
        captureState.folders[entry.key] = {};
      } else if (_audioPaths.contains(entry.key)) {
        // A present key with a null value records absence at copy time.
        captureState.companions[entry.key] = null;
      }
    }
    if (captureState.companions.isNotEmpty) {
      for (final path in _snapshot.files.keys) {
        if (!_isAudioCompanion(path)) continue;
        final audio = path.substring(0, path.length - 4);
        if (!captureState.companions.containsKey(audio)) continue;
        if (captureState.companions[audio] != null) {
          _reportUnavailableSelection(roots.length);
          return null;
        }
        captureState.companions[audio] = (path, _snapshot.files[path]!);
      }
    }
    captureState.fingerprints = captureState.readFingerprints();
    if (captureState.folders.isEmpty) return captureState;

    // Actionable roots are disjoint. Index each entry under its selected
    // ancestor once and retain no metadata from the rest of the library.
    void capture(String path, DirectoryFileStat? stat) {
      var ancestor = path;
      while (ancestor.isNotEmpty) {
        final tree = captureState.folders[ancestor];
        if (tree != null) {
          tree[path] = stat;
          return;
        }
        ancestor = FolderPathUtils.getParentFolderPath(ancestor);
      }
    }

    for (final path in _snapshot.folders) {
      capture(path, null);
    }
    _snapshot.files.forEach(capture);
    return captureState;
  }

  void _removeClipboardRoots(bool Function(String) remove) {
    _clipboard = Map.of(_clipboard)..removeWhere((path, _) => remove(path));
    _clipboardCapture?.companions
        .removeWhere((path, _) => !_clipboard.containsKey(path));
    _clipboardCapture?.folders
        .removeWhere((path, _) => !_clipboard.containsKey(path));
  }

  Future<void> _transferSelection(
    UnifiedDestinationOperation operation, {
    Set<String>? paths,
    String? destinationFolder,
    Map<String, (bool, String?)>? expectedRoots,
    Map<String, (bool, String?)>? clipboard,
    _TransferCapture? capture,
  }) async {
    final selectionAtStart = paths ?? _activeSelection;
    final sources =
        clipboard?.keys.toSet() ?? _actionableSelection(selectionAtStart);
    if (sources.isEmpty) return;
    final moved = <String>{};
    final pruned = _TransferPrunes();
    final revision = _selectionRevision;
    if (clipboard == null && !_selectionMatches(selectionAtStart)) return;
    bool wasMoved(String path) =>
        moved.contains(path) || hasTransferAncestor(path, moved.contains);
    bool isCurrent() {
      if (!mounted) return false;
      if (clipboard != null) return identical(clipboard, _clipboard);
      return _selectionRevision == revision && pruned.accepts(wasMoved);
    }

    final expected =
        clipboard ?? expectedRoots ?? _captureSelectionRoots(sources);
    if (expected == null) {
      if (isCurrent()) _reportUnavailableSelection(sources.length);
      return;
    }
    if (capture != null && sources.length != expected.length ||
        !sources.every(expected.containsKey)) {
      return;
    }
    // Keep the complete selection map for stale checks, while only capturing
    // disjoint actionable roots for the actual transfer. A selected child of
    // a selected folder remains validated but is covered by its parent tree.
    final state = clipboard != null
        ? _clipboardCapture
        : capture ??
            _captureTransfer(
                {for (final path in sources) path: expected[path]!});
    if (state == null) return;
    if (clipboard == null) _transferPrunes.add(pruned);
    final UnifiedTransferResult result;
    try {
      if (!await _selectionRootsMatch(expected, reportStale: isCurrent)) return;
      if (!mounted || !isCurrent()) return;
      final fingerprints = await state.fingerprints;
      if (!mounted || !isCurrent()) return;
      if (state.companions.entries.any((entry) =>
          entry.value != null && !fingerprints.containsKey(entry.key))) {
        _reportUnavailableSelection(expected.length);
        return;
      }
      result = await showUnifiedTransfer(
        context,
        initialFolder: _folder,
        operation: operation,
        sourceFolders: sources.where((path) => expected[path]!.$1),
        sourceFiles: sources.where((path) => !expected[path]!.$1),
        expectedFolderTrees: state.folders,
        expectedCompanions: state.companions,
        onMoved: moved.add,
        destinationFolder: destinationFolder,
        currentAudioPaths: () => _audioPaths,
        expectedFingerprints: fingerprints,
        expectedSources: expected,
        canContinue: isCurrent,
      );
    } finally {
      _transferPrunes.remove(pruned);
    }
    if (!mounted || (result.cancelled && result.completed.isEmpty)) return;
    if (result.error != null) {
      final strings = AppLocalizations.of(context)!;
      if (result.error is DirectoryEntryUnavailable) {
        if (isCurrent()) {
          _reportUnavailableSelection(
            expected.length,
            refresh: result.completed.isEmpty,
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              operation == UnifiedDestinationOperation.copy
                  ? strings.fileManagerCopyFailed(result.error!)
                  : strings.fileManagerMoveFailed(result.error!),
            ),
          ),
        );
      }
    }
    if (result.completed.isNotEmpty) {
      if (operation == UnifiedDestinationOperation.move) {
        setState(() {
          _selectionRevision++;
          _selection.removeWhere(wasMoved);
          if (_selected != null && wasMoved(_selected!)) _selected = null;
          if (_clipboard.keys.any(wasMoved) &&
              (clipboard == null || identical(clipboard, _clipboard))) {
            _removeClipboardRoots(wasMoved);
          }
          if (_selection.isEmpty) _selectionMode = false;
        });
      } else if (identical(clipboard, _clipboard) &&
          (result.error != null || result.cancelled)) {
        // A failed paste retries only pending roots. Successful copies remain
        // available for repeat paste.
        _removeClipboardRoots(result.completed.containsKey);
      }
      await _refresh.refresh();
    }
  }

  String _remapRenamedPath(
    String path,
    Iterable<UnifiedRenameChange> changes, {
    required bool reverse,
  }) {
    var result = path;
    final ordered = reverse ? changes.toList().reversed : changes;
    for (final change in ordered) {
      final source = reverse ? change.newPath : change.oldPath;
      final target = reverse ? change.oldPath : change.newPath;
      if (result == source || result.startsWith('$source/')) {
        result = '$target${result.substring(source.length)}';
      }
    }
    return result;
  }

  void _applyRenamePathChanges(
    Iterable<UnifiedRenameChange> changes, {
    required bool reverse,
  }) {
    final changeList = changes.toList();
    if (changeList.isEmpty) return;
    _pendingRenameTargets.addAll(
      changeList.map((change) => reverse ? change.oldPath : change.newPath),
    );
    String remap(String path) =>
        _remapRenamedPath(path, changeList, reverse: reverse);
    final selection = _selection.map(remap).toSet();
    // Renames can change versions. Invalidate affected entries instead of
    // attaching an old snapshot to the new path.
    final invalidated =
        _clipboard.keys.where((path) => remap(path) != path).toSet();
    final expanded = _expanded.map(remap).toSet();
    setState(() {
      _folder = remap(_folder);
      _selected = _selected == null ? null : remap(_selected!);
      _pendingReveal = _pendingReveal == null ? null : remap(_pendingReveal!);
      _selectionRevision++;
      _selection
        ..clear()
        ..addAll(selection);
      if (invalidated.isNotEmpty) {
        _removeClipboardRoots(invalidated.contains);
      }
      _expanded
        ..clear()
        ..addAll(expanded);
    });
    ref.read(filesPageCurrentFolderProvider.notifier).state = _folder;
  }

  Future<void> _renameSelection({
    Set<String>? paths,
    bool forceBatch = false,
    Map<String, (bool, String?)>? expectedRoots,
  }) async {
    final selectionAtStart = (paths ?? _activeSelection).toSet();
    final sources = _actionableSelection(selectionAtStart);
    if (sources.isEmpty || _renameRunning || _renameValidating) return;
    final validSources = sources
        .where(
          (path) =>
              _snapshot.files.containsKey(path) ||
              _snapshot.folders.contains(path),
        )
        .toList();
    if (validSources.isEmpty) return;
    final expected = expectedRoots ?? _captureSelectionRoots(validSources);
    if (expected == null) {
      _reportUnavailableSelection(validSources.length);
      return;
    }
    // Guard repeated F2 while allowing refresh to prune stale selections.
    _renameValidating = true;
    try {
      if (!await _selectionRootsMatch(expected,
          reportStale: () => _selectionMatches(selectionAtStart))) {
        return;
      }
    } finally {
      _renameValidating = false;
    }
    if (!mounted || _renameRunning || !_selectionMatches(selectionAtStart)) {
      return;
    }
    final beforeRename = _snapshot;
    setState(() => _renameRunning = true);
    try {
      final session = await UnifiedRenameAdapter.show(
        context,
        validSources,
        renameFormatOptions: kTextFileFormats,
        forceBatch: forceBatch,
        expectedSources: expected,
        canContinue: () => _selectionMatches(selectionAtStart),
      );
      if (!mounted || session == null) return;
      _applyRenamePathChanges(session.changes, reverse: false);
      _renameSession = session.canUndo ? session : null;
      final generation = _refresh.changeGeneration;
      await _load();
      if (mounted && _refresh.changeGeneration == generation) {
        _refresh.acknowledgeChanges();
      }
    } on UnifiedRenamePartialFailure catch (error) {
      if (!mounted) return;
      _applyRenamePathChanges(error.completed.changes, reverse: false);
      _renameSession = error.completed.canUndo ? error.completed : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!
                .fileManagerBatchRenameFailed(error.cause.toString()),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      if (error is DirectoryEntryUnavailable) {
        if (_selectionMatches(selectionAtStart)) {
          _reportUnavailableSelection(expected.length, refresh: false);
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              AppLocalizations.of(context)!.fileManagerRenameFailed(error)),
        ),
      );
    } finally {
      if (mounted) {
        _finishRename(beforeRename);
        try {
          await _load();
        } catch (_) {}
      }
    }
  }

  void _finishRename(DirectorySnapshot before) {
    // Refresh can already have replaced _snapshot while the dialog was open.
    bool stale(String path) =>
        (before.files.containsKey(path) &&
            !_snapshot.files.containsKey(path)) ||
        (before.folders.contains(path) && !_snapshot.folders.contains(path));
    setState(() {
      _renameRunning = false;
      _selection.removeWhere(stale);
      if (_selected != null && stale(_selected!)) {
        _selected = null;
        _pendingReveal = null;
      }
      if (_selection.isEmpty) _selectionMode = false;
    });
  }

  Future<void> _undoRename() async {
    final session = _renameSession;
    if (session == null || !session.canUndo || _renameRunning) return;
    final before = List<UnifiedRenameChange>.of(session.changes);
    final beforeRename = _snapshot;
    setState(() => _renameRunning = true);
    try {
      await session.undo(context);
      if (!mounted) return;
      final remaining = session.changes.toSet();
      final reversed = before.where((change) => !remaining.contains(change));
      _applyRenamePathChanges(reversed, reverse: true);
      _renameSession = session.canUndo ? session : null;
      final generation = _refresh.changeGeneration;
      await _load();
      if (mounted && _refresh.changeGeneration == generation) {
        _refresh.acknowledgeChanges();
      }
    } catch (error) {
      if (!mounted) return;
      final remaining = session.changes.toSet();
      final reversed = before.where((change) => !remaining.contains(change));
      _applyRenamePathChanges(reversed, reverse: true);
      _renameSession = session.canUndo ? session : null;
      final cause = error is UnifiedRenamePartialFailure ? error.cause : error;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.fileManagerRenameFailed(cause),
          ),
        ),
      );
    } finally {
      if (mounted) {
        _finishRename(beforeRename);
        try {
          await _load();
        } catch (_) {}
      }
    }
  }

  Future<void> _deleteSelection({
    Set<String>? paths,
    Map<String, (bool, String?)>? expectedRoots,
  }) async {
    final selectionAtStart = (paths ?? _activeSelection).toSet();
    final sources = _actionableSelection(selectionAtStart);
    if (sources.isEmpty) return;
    final strings = AppLocalizations.of(context)!;
    final expected = expectedRoots ?? _captureSelectionRoots(sources);
    if (expected == null ||
        sources.any((source) => !expected.containsKey(source))) {
      _reportUnavailableSelection(sources.length);
      return;
    }
    final plans = <(String, UnifiedFilePlan)>[];
    final preflight = DirectoryPreflight();
    try {
      for (final source in sources) {
        final plan = await UnifiedFileOperations.plan(
          UnifiedFileAction.delete,
          source,
          preflight: preflight,
          audioPaths: _audioPaths,
        );
        if (plan.isFolder != expected[source]!.$1 ||
            plan.sourceVersion != expected[source]!.$2) {
          throw DirectoryEntryUnavailable(source);
        }
        plans.add((source, plan));
      }
    } catch (error) {
      if (!mounted) return;
      if (error is DirectoryEntryUnavailable) {
        if (_selectionMatches(selectionAtStart)) {
          _reportUnavailableSelection(expected.length);
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.fileManagerDeleteFailed(error))),
        );
        unawaited(_refresh.refresh());
      }
      return;
    }
    if (!mounted || !_selectionMatches(selectionAtStart)) return;
    bool isCurrent() => _selectionMatches(selectionAtStart);
    if (!await _selectionRootsMatch(expected, reportStale: isCurrent)) return;
    if (!mounted || !isCurrent()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: ConstrainedText(
          strings.fileManagerDeleteConfirmTitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        content: ConstrainedText(
          sources.length == 1 && _snapshot.folders.contains(sources.first)
              ? strings.fileManagerDeleteDirectoryConfirm(
                  p.posix.basename(sources.first),
                )
              : strings.fileManagerDeleteSelectedConfirm(sources.length),
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: ConstrainedText(strings.fileManagerCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: ConstrainedText(strings.fileManagerDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !_selectionMatches(selectionAtStart)) {
      return;
    }
    if (!await _selectionRootsMatch(expected, reportStale: isCurrent)) return;
    if (!mounted || !_selectionMatches(selectionAtStart)) return;
    Object? error;
    final completed = <String>{};
    final generation = _refresh.changeGeneration;
    for (final (source, plan) in plans) {
      try {
        await plan.commit();
        completed.add(source);
      } catch (caught) {
        error = caught;
        break;
      }
    }
    if (!mounted) return;
    final selectionWasCurrent = _selectionMatches(selectionAtStart);
    setState(() {
      _selectionRevision++;
      _selection.removeAll(completed);
      if (completed.contains(_selected)) _selected = null;
      if (_selection.isEmpty) _selectionMode = false;
    });
    try {
      await _load();
      if (_refresh.changeGeneration == generation) {
        _refresh.acknowledgeChanges();
      }
    } catch (_) {}
    if (error != null && mounted) {
      if (error is DirectoryEntryUnavailable) {
        if (selectionWasCurrent) {
          _reportUnavailableSelection(expected.length, refresh: false);
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.fileManagerDeleteFailed(error))),
        );
      }
    }
  }

  Future<void> _showItemMenu(String path, Offset position) async {
    _cancelPendingFileActivation();
    if (_isAudioCompanion(path)) return;
    final strings = AppLocalizations.of(context)!;
    void showUnavailable(int count) => _reportUnavailableSelection(count);

    final isFolder = _snapshot.folders.contains(path);
    final displayedVersion =
        isFolder ? null : _versionForStat(_snapshot.files[path]);
    if (!isFolder && displayedVersion == null) {
      showUnavailable(1);
      return;
    }
    _prepareItemSelection(path);
    final selectedAtOpen = _activeSelection.toSet();
    bool selectionIsCurrent() {
      final selectedNow = _activeSelection.toSet();
      return mounted &&
          widget.isVisible &&
          selectedAtOpen.length == selectedNow.length &&
          selectedAtOpen.containsAll(selectedNow);
    }

    final expectedRoots = _captureSelectionRoots(selectedAtOpen);
    if (expectedRoots == null) {
      if (selectionIsCurrent()) showUnavailable(selectedAtOpen.length);
      return;
    }

    var toolActions = const <media_actions.UnifiedFileAction>[];
    var specializedRefreshNotified = false;
    if (!isFolder) {
      try {
        toolActions = await media_actions.UnifiedFileActions.fileActions(
          context,
          ref,
          relativePath: path,
          expectedVersion: displayedVersion!,
          onChanged: () async {
            specializedRefreshNotified = true;
            await _refresh.refresh();
          },
        );
      } catch (_) {
        // Keep the core file operations available if a specialized tool cannot
        // resolve stale or legacy media metadata for this selection.
      }
    }
    if (!selectionIsCurrent()) return;
    if (!await _selectionRootsMatch(expectedRoots,
        reportStale: () =>
            selectionIsCurrent() && !specializedRefreshNotified)) {
      return;
    }
    if (!mounted || !selectionIsCurrent()) return;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final local = overlay.globalToLocal(position);
    final result = await showMenu<String>(
      context: context,
      color: StroomMenuStyle.surface(context),
      shape: StroomMenuStyle.popupMenu(Theme.of(context).colorScheme).shape,
      position: RelativeRect.fromRect(
        local & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem(value: 'open', child: Text(strings.fileManagerOpen)),
        PopupMenuItem(value: 'rename', child: Text(strings.fileManagerRename)),
        PopupMenuItem(value: 'copy', child: Text(strings.fileManagerCopy)),
        PopupMenuItem(value: 'move', child: Text(strings.fileManagerMove)),
        PopupMenuItem(value: 'export', child: Text(strings.fileManagerExport)),
        if (toolActions.isNotEmpty) const PopupMenuDivider(),
        for (var i = 0; i < toolActions.length; i++)
          PopupMenuItem(
            value: 'tool_$i',
            child: Semantics(
              label: toolActions[i].semanticsLabel,
              excludeSemantics: toolActions[i].semanticsLabel != null,
              child: Row(
                children: [
                  Icon(toolActions[i].icon, size: 20),
                  const SizedBox(width: 12),
                  Flexible(
                    child: ConstrainedText(toolActions[i].label, maxLines: 1),
                  ),
                ],
              ),
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            strings.fileManagerDelete,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
    if (!selectionIsCurrent()) return;
    if (result != null) {
      if (!await _selectionRootsMatch(expectedRoots,
          reportStale: selectionIsCurrent)) {
        return;
      }
      if (!selectionIsCurrent()) return;
      if (!mounted) return;
    }
    if (result != null && result.startsWith('tool_')) {
      final index = int.tryParse(result.substring(5));
      if (index != null && index >= 0 && index < toolActions.length) {
        await toolActions[index].invoke();
      }
      return;
    }
    await _runItemMenuAction(
      result,
      itemPath: path,
      selectionPaths: selectedAtOpen,
      expectedRoots: expectedRoots,
    );
  }

  void _prepareItemSelection(String path) {
    _selectionMode = true;
    if (_selection.contains(path)) return;
    setState(() {
      _selected = path;
      _selectionRevision++;
      _selection
        ..clear()
        ..add(path);
    });
  }

  Future<void> _runItemMenuAction(
    String? result, {
    String? itemPath,
    Set<String>? selectionPaths,
    Map<String, (bool, String?)>? expectedRoots,
  }) async {
    final selected = selectionPaths ?? _activeSelection;
    switch (result) {
      case 'open':
        final path = itemPath ?? (selected.isEmpty ? null : selected.first);
        if (path != null) {
          if (_snapshot.folders.contains(path)) {
            _navigate(path);
          } else {
            await _open(path);
          }
        }
      case 'rename':
        await _renameSelection(paths: selected, expectedRoots: expectedRoots);
      case 'copy':
        await _transferSelection(
          UnifiedDestinationOperation.copy,
          paths: selected,
          expectedRoots: expectedRoots,
        );
      case 'move':
        await _transferSelection(
          UnifiedDestinationOperation.move,
          paths: selected,
          expectedRoots: expectedRoots,
        );
      case 'export':
        await _exportSelection(paths: selected);
      case 'delete':
        await _deleteSelection(paths: selected, expectedRoots: expectedRoots);
    }
  }

  Widget _itemMenuButton(String path) {
    if (_isAudioCompanion(path)) return const SizedBox.shrink();
    return Builder(
      builder: (buttonContext) => IconButton(
        tooltip: AppLocalizations.of(context)!.assistantMoreActions,
        onPressed: () {
          final box = buttonContext.findRenderObject() as RenderBox;
          unawaited(
            _showItemMenu(
              path,
              box.localToGlobal(box.size.center(Offset.zero)),
            ),
          );
        },
        icon: const Icon(Icons.more_vert),
      ),
    );
  }

  KeyEventResult _handleBrowserKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!widget.isVisible || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.ignored;
    }
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return KeyEventResult.ignored;
    }
    _cancelPendingFileActivation();
    final key = event.logicalKey;
    final hardware = HardwareKeyboard.instance;
    if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.space) &&
        !_selectionMode &&
        !hardware.isShiftPressed &&
        !hardware.isControlPressed &&
        !hardware.isMetaPressed &&
        _selected != null &&
        _snapshot.files.containsKey(_selected)) {
      unawaited(_open(_selected!));
      return KeyEventResult.handled;
    }
    final command = hardware.isControlPressed || hardware.isMetaPressed;
    if (key == LogicalKeyboardKey.escape &&
        (_selectionMode || _selection.isNotEmpty)) {
      setState(() {
        _selectionMode = false;
        _selectionRevision++;
        _selection.clear();
        _selected = null;
      });
      return KeyEventResult.handled;
    }
    if (command && key == LogicalKeyboardKey.keyA) {
      setState(() {
        _selectionMode = true;
        _selectionRevision++;
        _selection
          ..clear()
          ..addAll(_visibleFolders)
          ..addAll(_visibleFiles);
        _selected = _selection.isEmpty ? null : _selection.first;
      });
      return KeyEventResult.handled;
    }
    if (command &&
        (key == LogicalKeyboardKey.keyC || key == LogicalKeyboardKey.keyX)) {
      _captureClipboard(key == LogicalKeyboardKey.keyX);
      return KeyEventResult.handled;
    }
    if (command && key == LogicalKeyboardKey.keyV && _clipboard.isNotEmpty) {
      unawaited(
        _transferSelection(
          _clipboardMoves
              ? UnifiedDestinationOperation.move
              : UnifiedDestinationOperation.copy,
          clipboard: _clipboard,
          destinationFolder: _folder,
        ),
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && _activeSelection.isNotEmpty) {
      unawaited(_deleteSelection());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f2 && !_renameRunning) {
      final targets = _activeSelection.where(
        (path) =>
            _snapshot.files.containsKey(path) ||
            _snapshot.folders.contains(path),
      );
      if (targets.isNotEmpty) {
        unawaited(_renameSelection(paths: targets.toSet()));
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  Widget _selectionToolbar(AppLocalizations strings) {
    if (_selection.isEmpty) return const SizedBox.shrink();
    final actionable = _actionableSelection(_selection).isNotEmpty;
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 4),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            ConstrainedText(
              strings.fileManagerFolderAndFilesCount(
                _selection.where(_snapshot.files.containsKey).length,
                _selection.where(_snapshot.folders.contains).length,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            IconButton(
              tooltip: strings.fileManagerCopy,
              onPressed: !actionable
                  ? null
                  : () => _transferSelection(UnifiedDestinationOperation.copy),
              icon: const Icon(Icons.content_copy),
            ),
            IconButton(
              key: const Key('unified-selection-rename'),
              tooltip: strings.fileManagerRename,
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: actionable && !_renameRunning
                  ? () => _renameSelection(forceBatch: true)
                  : null,
              icon: const Icon(Icons.drive_file_rename_outline),
            ),
            IconButton(
              tooltip: strings.fileManagerMove,
              onPressed: !actionable
                  ? null
                  : () => _transferSelection(UnifiedDestinationOperation.move),
              icon: const Icon(Icons.drive_file_move_outlined),
            ),
            IconButton(
              tooltip: strings.fileManagerExport,
              onPressed: actionable ? () => _exportSelection() : null,
              icon: const Icon(Icons.ios_share),
            ),
            IconButton(
              tooltip: strings.fileManagerDelete,
              onPressed: actionable ? _deleteSelection : null,
              icon: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            IconButton(
              tooltip: strings.fileManagerCancel,
              onPressed: () {
                _cancelPendingFileActivation();
                setState(() {
                  _selectionMode = false;
                  _selectionRevision++;
                  _selection.clear();
                  _selected = null;
                });
              },
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }

  void _activateEntry(String path, VoidCallback normal) {
    final keyboard = HardwareKeyboard.instance;
    if (_selectionMode ||
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isMetaPressed) {
      _cancelPendingFileActivation();
      _toggleSelection(path);
    } else {
      normal();
    }
  }

  Future<void> _showCompactPreview(String path) async {
    _selectPreview(path);
    final before = _refresh.changeGeneration;
    final open = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final viewport = MediaQuery.sizeOf(context);
        final strings = AppLocalizations.of(context)!;
        return Material(
          key: const Key('unified-compact-preview-panel'),
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: math.min(640, viewport.width - 48),
            height: math.min(640, viewport.height * .8),
            child: SafeArea(
              top: false,
              left: false,
              right: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: ConstrainedText(
                            strings.fileManagerPreview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const CloseButton(),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ValueListenableBuilder<int>(
                      valueListenable: _previewRevision,
                      builder: (_, _, _) => mounted && _selected == path
                          ? _buildPreview(
                              strings,
                              onOpen: () => Navigator.pop(context, true),
                            )
                          : Center(
                              child: ConstrainedText(
                                strings.taskFlowUiSelectedFilesUnavailable(1),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (open == true && mounted) {
      await _open(path);
    } else if (mounted) {
      await _refresh.refreshOnReturn(before);
    }
  }

  void _clearSearch() {
    _cancelPendingFileActivation();
    setState(() {
      _navigationRevision++;
      _query = null;
      _search.clear();
      _clearExcludedSelection();
    });
    if (_contentScroll.hasClients) _contentScroll.jumpTo(0);
  }

  Widget _browserTitle(AppLocalizations strings) {
    final query = _query;
    if (query == null) {
      return ConstrainedText(
        strings.navFiles,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    final scope = _searchEverywhere
        ? strings.fileManagerSearchAll
        : strings.folderPickerCurrentFolder;
    final style =
        Theme.of(context).textTheme.labelMedium?.copyWith(height: 1.15);
    return Tooltip(
      message: '$scope · $query',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedText(
            scope,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          ConstrainedText(
            '“$query”',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Future<void> _searchDialog() async {
    _cancelPendingFileActivation();
    final strings = AppLocalizations.of(context)!;
    var all = _searchEverywhere;
    final previousText = _search.text;
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          title: ConstrainedText(
            strings.fileManagerSearchTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _search,
                  autofocus: true,
                  decoration: InputDecoration(
                    label: ConstrainedText(strings.fileManagerSearchName),
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: ConstrainedText(
                    strings.fileManagerSearchAll,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  value: all,
                  onChanged: (value) => setDialogState(() => all = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: ConstrainedText(
                strings.fileManagerCancel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, _search.text.trim()),
              child: ConstrainedText(
                strings.fileManagerSearch,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
    if (value == null || !mounted) {
      if (mounted && value == null) {
        _search.value = TextEditingValue(
          text: previousText,
          selection: TextSelection.collapsed(offset: previousText.length),
        );
      }
      return;
    }
    _search.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    setState(() {
      _navigationRevision++;
      _searchEverywhere = all;
      _userEditedPreferences.add('searchEverywhere');
      _query = value.isEmpty ? null : value;
      _clearExcludedSelection();
    });
    if (_contentScroll.hasClients) _contentScroll.jumpTo(0);
    _savePreferences();
  }

  Future<void> _reorderFilters() async {
    final order = List<_FilesFilter>.from(_filterOrder);
    final strings = AppLocalizations.of(context)!;
    final result = await showDialog<List<_FilesFilter>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          title: ConstrainedText(
            strings.filesReorderTabs,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 320,
            height: math.min(320, MediaQuery.sizeOf(context).height * .45),
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              onReorderItem: (oldIndex, newIndex) => setDialogState(() {
                final item = order.removeAt(oldIndex);
                order.insert(newIndex, item);
              }),
              children: [
                for (final (index, filter) in order.indexed)
                  Row(
                    key: ValueKey(filter),
                    children: [
                      ReorderableDragStartListener(
                        index: index,
                        child: const SizedBox.square(
                          dimension: 48,
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                      Expanded(
                        child: ConstrainedText(
                          _filterLabel(strings, filter),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: strings.taskFlowUiMoveUp,
                        onPressed: index == 0
                            ? null
                            : () => setDialogState(
                                  () => order.insert(
                                    index - 1,
                                    order.removeAt(index),
                                  ),
                                ),
                        icon: const Icon(Icons.arrow_upward),
                      ),
                      IconButton(
                        tooltip: strings.taskFlowUiMoveDown,
                        onPressed: index == order.length - 1
                            ? null
                            : () => setDialogState(
                                  () => order.insert(
                                    index + 1,
                                    order.removeAt(index),
                                  ),
                                ),
                        icon: const Icon(Icons.arrow_downward),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: ConstrainedText(
                strings.fileManagerCancel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, order),
              child: ConstrainedText(
                strings.filesReorderDone,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _filterOrder = result;
      _userEditedPreferences.add('filterOrder');
    });
    _savePreferences();
  }

  String _filterLabel(AppLocalizations strings, _FilesFilter filter) =>
      switch (filter) {
        _FilesFilter.all => strings.filesFilterAll,
        _FilesFilter.images => strings.filesTabImages,
        _FilesFilter.videos => strings.filesTabVideos,
        _FilesFilter.audio => strings.filesTabAudio,
        _FilesFilter.text => strings.filesTabText,
        _FilesFilter.other => strings.fileManagerOther,
      };

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false, // The app bar handles the status bar.
        child: _browser(context),
      );

  Widget _browser(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, pageConstraints) {
        final width = pageConstraints.maxWidth;
        final height = pageConstraints.maxHeight;
        final files = _visibleFiles;
        final folders = _visibleFolders;
        return PopScope(
          canPop: _folder.isEmpty &&
              (widget.onClose == null || widget.handleSystemBack),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            // The Home shell owns Back for its embedded Files page and emits
            // a shared parent-navigation signal. Standalone routes handle it
            // here so folder Back stays in the browser and root Back pops the
            // route through PopScope.
            if (!widget.handleSystemBack) return;
            final scaffold = _scaffoldKey.currentState;
            if (scaffold != null &&
                scaffold.hasDrawer &&
                scaffold.isDrawerOpen) {
              scaffold.closeDrawer();
              return;
            }
            if (_folder.isNotEmpty) {
              _backOneLevel();
            } else {
              widget.onClose?.call();
            }
          },
          child: Scaffold(
            key: _scaffoldKey,
            resizeToAvoidBottomInset: false,
            onDrawerChanged: (open) {
              if (open) _revealCurrentFolder();
            },
            drawer: width < 840
                ? Drawer(
                    child: SafeArea(
                      child: KeyedSubtree(
                        key: _treeContextMenuArea,
                        child: _buildTree(strings),
                      ),
                    ),
                  )
                : null,
            appBar: AppBar(
              backgroundColor: Theme.of(context).colorScheme.surface,
              scrolledUnderElevation: 0,
              toolbarHeight: _query == null
                  ? null
                  : math.max(
                      kToolbarHeight,
                      2 *
                              (Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.fontSize ??
                                  12) *
                              MediaQuery.textScalerOf(context).scale(1) *
                              1.15 +
                          12,
                    ),
              leading: widget.onClose != null
                  ? IconButton(
                      key: const Key('unified-browser-back'),
                      tooltip:
                          MaterialLocalizations.of(context).backButtonTooltip,
                      onPressed: () {
                        if (_folder.isNotEmpty) {
                          _backOneLevel();
                        } else {
                          widget.onClose?.call();
                        }
                      },
                      icon: const Icon(Icons.arrow_back),
                    )
                  : width < 840
                      ? IconButton(
                          tooltip: strings.fileManagerFolders,
                          onPressed: () =>
                              _scaffoldKey.currentState?.openDrawer(),
                          icon: const Icon(Icons.folder_outlined),
                        )
                      : null,
              titleSpacing: _query == null ? null : 8,
              title: _browserTitle(strings),
              actions: [
                if (_renameSession?.canUndo == true)
                  IconButton(
                    tooltip: strings.fileManagerRenameUndo,
                    onPressed: _renameRunning ? null : _undoRename,
                    icon: const Icon(Icons.undo),
                  ),
                if (_query != null)
                  IconButton(
                    key: const Key('unified-clear-search'),
                    tooltip:
                        MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: _clearSearch,
                    icon: const Icon(Icons.close),
                  ),
                IconButton(
                  tooltip: strings.fileManagerSearch,
                  onPressed: _searchDialog,
                  icon: const Icon(Icons.search),
                ),
                if (height < 500 || width >= 840)
                  _newMenuButton(strings, compact: height < 500),
                PopupMenuButton<String>(
                  key: const Key('unified-toolbar-menu'),
                  tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
                  onOpened: _cancelPendingFileActivation,
                  onSelected: (value) {
                    if (value == 'drawer') {
                      _scaffoldKey.currentState?.openDrawer();
                    } else if (value == 'reorder') {
                      unawaited(_reorderFilters());
                    } else if (value == 'view') {
                      setState(() {
                        _grid = !_grid;
                        _userEditedPreferences.add('grid');
                      });
                      _savePreferences();
                    } else if (value == 'direction') {
                      setState(() {
                        _descending = !_descending;
                        _userEditedPreferences.add('descending');
                      });
                      _savePreferences();
                    } else if (value == 'tree') {
                      setState(() {
                        _showTree = !_showTree;
                        _userEditedPreferences.add('tree');
                        if (width < 1100) {
                          _showPreview = false;
                          _previewPreferenceExists = true;
                          _userEditedPreferences.add('preview');
                        }
                      });
                      _revealCurrentFolder();
                      _savePreferences();
                    } else if (value == 'preview') {
                      setState(() {
                        if (width < 1100) {
                          _showPreview = _showTree || !_showPreview;
                          _showTree = false;
                          _userEditedPreferences.add('tree');
                        } else {
                          _showPreview = !_showPreview;
                        }
                        _userEditedPreferences.add('preview');
                        _previewPreferenceExists = true;
                      });
                      _savePreferences();
                    } else {
                      setState(() {
                        _sort = _FilesSort.values.byName(value);
                        _userEditedPreferences.add('sort');
                      });
                      _savePreferences();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'view',
                      child: ConstrainedText(
                        _grid
                            ? strings.fileManagerListView
                            : strings.fileManagerThumbnailView,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    CheckedPopupMenuItem<String>(
                      checked: _sort == _FilesSort.name,
                      value: 'name',
                      child: ConstrainedText(
                        strings.fileManagerSortFieldName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    CheckedPopupMenuItem<String>(
                      checked: _sort == _FilesSort.modified,
                      value: 'modified',
                      child: ConstrainedText(
                        strings.fileManagerSortFieldModified,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    CheckedPopupMenuItem<String>(
                      checked: _sort == _FilesSort.size,
                      value: 'size',
                      child: ConstrainedText(
                        strings.fileManagerSortFieldSize,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'direction',
                      child: ConstrainedText(
                        _descending
                            ? strings.batchDlgAscending
                            : strings.batchDlgDescending,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuItem(
                      value: 'reorder',
                      child: ConstrainedText(
                        strings.filesReorderTabs,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (width >= 840)
                      PopupMenuItem(
                        value: 'tree',
                        child: ConstrainedText(
                          strings.fileManagerFolders,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (width >= 840)
                      PopupMenuItem(
                        value: 'preview',
                        child: ConstrainedText(
                          strings.fileManagerPreview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (width < 840)
                      PopupMenuItem(
                        value: 'drawer',
                        child: ConstrainedText(
                          strings.fileManagerFolders,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ),
            body: UnifiedFileDropTarget(
              enabled: widget.isVisible &&
                  (ModalRoute.of(context)?.isCurrent ?? true),
              onDrop: (entries) async {
                final destination = _folder;
                await _importDroppedEntries(
                  entries,
                  () => mounted && widget.isVisible,
                  destination: destination,
                );
              },
              captureDropHandlerWithCancellation: () {
                final destination = _folder;
                final navigationRevision = _navigationRevision;
                bool active() =>
                    mounted &&
                    widget.isVisible &&
                    (ModalRoute.of(context)?.isCurrent ?? true) &&
                    navigationRevision == _navigationRevision &&
                    _folder == destination;
                return (entries, shouldContinue, collectionFailures) =>
                    _importDroppedEntries(
                      entries,
                      () => active() && shouldContinue(),
                      destination: destination,
                      collectionFailures: collectionFailures,
                    );
              },
              onDropError: (error) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        AppLocalizations.of(context)!
                            .fileManagerImportError(error.toString()),
                      ),
                    ),
                  );
                }
              },
              child: Focus(
                autofocus: true,
                onKeyEvent: _handleBrowserKey,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _syncAdaptivePreview(constraints.maxWidth);
                    if (_lastAvailableSize != constraints.biggest) {
                      _lastAvailableSize = constraints.biggest;
                      _revealCurrentFolder();
                    }
                    final content = Column(
                      children: [
                        _buildFilters(strings),
                        _buildBreadcrumbs(strings),
                        _selectionToolbar(strings),
                        Expanded(
                          child: Row(
                            children: [
                              if (_showTree && constraints.maxWidth >= 840) ...[
                                SizedBox(
                                  width: _treeWidth.clamp(200, 280),
                                  child: KeyedSubtree(
                                    key: _treeContextMenuArea,
                                    child: _buildTree(strings),
                                  ),
                                ),
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeColumn,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onHorizontalDragUpdate: (details) {
                                      final direction = Directionality.of(
                                        context,
                                      );
                                      final delta =
                                          direction == TextDirection.rtl
                                              ? -details.delta.dx
                                              : details.delta.dx;
                                      setState(() {
                                        _treeWidth = (_treeWidth + delta).clamp(
                                          200,
                                          280,
                                        );
                                        _userEditedPreferences.add('treeWidth');
                                      });
                                      _revealCurrentFolder();
                                    },
                                    onHorizontalDragEnd: (_) =>
                                        unawaited(_saveTreeWidth()),
                                    onHorizontalDragCancel: () =>
                                        unawaited(_saveTreeWidth()),
                                    child: const SizedBox(
                                      width: 8,
                                      child: Center(
                                        child: VerticalDivider(width: 1),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              Expanded(
                                child: KeyedSubtree(
                                  key: _entriesContextMenuArea,
                                  child: _buildEntries(
                                    strings,
                                    folders,
                                    files,
                                    compact: constraints.maxWidth < 840,
                                  ),
                                ),
                              ),
                              if (_showPreview &&
                                  constraints.maxWidth >= 840 &&
                                  (!_showTree || constraints.maxWidth >= 1100))
                                SizedBox(
                                  key: const Key('unified-preview-panel'),
                                  width: 280,
                                  child: _buildPreview(strings),
                                ),
                            ],
                          ),
                        ),
                        if (_miniAudioPath != null) _miniAudioBar(strings),
                      ],
                    );
                    // An outer scaffold can shrink this area beneath a keyboard.
                    // Keep the browser usable at very short window heights too.
                    if (constraints.maxHeight < 240) {
                      return SingleChildScrollView(
                        primary: false,
                        child: SizedBox(height: 240, child: content),
                      );
                    }
                    return content;
                  },
                ),
              ),
            ),
            floatingActionButton: width < 840 && height >= 500
                ? _newMenuButton(strings, floating: true)
                : null,
          ),
        );
      },
    );
  }

  Widget _buildFilters(AppLocalizations strings) {
    return DefaultTabController(
      key: ValueKey(
        '${_filterOrder.map((filter) => filter.name).join(',')}:${_filter.name}',
      ),
      length: _filterOrder.length,
      initialIndex: _filterOrder.indexOf(_filter),
      child: TabBar(
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        onTap: (index) => _selectFilter(_filterOrder[index]),
        tabs: [
          for (final filter in _filterOrder)
            Tab(
              child: GestureDetector(
                onLongPress: _reorderFilters,
                child: ConstrainedText(
                  _filterLabel(strings, filter),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumbs(AppLocalizations strings) {
    final parts = _folder.isEmpty ? <String>[] : _folder.split('/');
    return LayoutBuilder(
      builder: (context, constraints) {
        final keepCount = constraints.maxWidth < 420 ? 1 : 2;
        final firstKept = math.max(0, parts.length - keepCount);
        final rootWidth = (constraints.maxWidth * .28).clamp(48.0, 96.0);
        final scale = MediaQuery.textScalerOf(context).scale(1);
        return SizedBox(
          height: math.max(44, 40 * scale),
          child: Row(
            children: [
              SizedBox(
                width: rootWidth,
                child: _dropTarget(
                  '',
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () => _navigate(''),
                    child: ConstrainedText(
                      strings.fileManagerRoot,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              if (firstKept > 0) ...[
                const Icon(Icons.chevron_right, size: 18),
                PopupMenuButton<String>(
                  tooltip: strings.fileManagerAncestorFolders,
                  onOpened: _cancelPendingFileActivation,
                  onSelected: (path) => _navigate(
                    _nearestExistingFolder(path, _snapshot.folders),
                  ),
                  itemBuilder: (context) => [
                    for (var i = 0; i < firstKept; i++)
                      PopupMenuItem(
                        value: parts.take(i + 1).join('/'),
                        child: SizedBox(
                          width: 240,
                          child: Tooltip(
                            message: parts[i],
                            child: ConstrainedText(
                              parts[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                    child: Text('…'),
                  ),
                ),
              ],
              for (var i = firstKept; i < parts.length; i++) ...[
                const Icon(Icons.chevron_right, size: 18),
                Flexible(
                  child: _dropTarget(
                    parts.take(i + 1).join('/'),
                    Tooltip(
                      message: parts[i],
                      child: TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          minimumSize: Size.zero,
                        ),
                        onPressed: () => _navigate(parts.take(i + 1).join('/')),
                        child: ConstrainedText(
                          parts[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              if (_folder.isNotEmpty)
                IconButton(
                  tooltip: strings.fileManagerCopyPath,
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: _folder)),
                  icon: const Icon(Icons.content_copy, size: 18),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTree(AppLocalizations strings) {
    final rows = <String>['', ..._treeFolders];
    final maxDepth = rows.fold<int>(
      1,
      (depth, path) =>
          math.max(depth, path.isEmpty ? 0 : path.split('/').length),
    );
    final touch = !RendererBinding.instance.mouseTracker.mouseIsConnected;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final rowHeight = math.max(touch ? 40.0 : 32.0, 13.5 * scale * 1.3 + 8);
    _treeRowHeight = rowHeight;
    final arrowWidth = touch ? 32.0 : 24.0;
    final reserve = arrowWidth + 40 + 14 * 4.5;
    final availableWidth = _treeWidth.clamp(200, 280);
    final step = ((availableWidth - reserve) / maxDepth).clamp(6.0, 12.0);
    _treeIndentStep = step.toDouble();
    final span = math.max(availableWidth, reserve + maxDepth * step).toDouble();
    final scheme = Theme.of(context).colorScheme;
    final paths = rows;
    final levels =
        rows.map((path) => path.isEmpty ? 0 : path.split('/').length).toList();

    return Material(
      color: scheme.surfaceContainerLow,
      child: Column(
        children: [
          SizedBox(
            height: math.max(
              44,
              (Theme.of(context).textTheme.labelLarge?.fontSize ?? 14) *
                      scale *
                      1.3 +
                  16,
            ),
            child: Row(
              children: [
                const SizedBox(width: 14),
                Expanded(
                  child: ConstrainedText(
                    strings.fileManagerFolders,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Scrollbar(
              controller: _treeHorizontalScroll,
              thumbVisibility: true,
              notificationPredicate: (notification) =>
                  notification.metrics.axis == Axis.horizontal,
              child: SingleChildScrollView(
                key: const Key('unified-tree-horizontal-scroll'),
                controller: _treeHorizontalScroll,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: span,
                  child: Scrollbar(
                    controller: _treeScroll,
                    thumbVisibility: true,
                    notificationPredicate: (notification) =>
                        notification.metrics.axis == Axis.vertical,
                    child: SingleChildScrollView(
                      key: const Key('unified-tree-scroll'),
                      controller: _treeScroll,
                      child: CustomPaint(
                        painter: _DirectoryGuidePainter(
                          paths: paths,
                          levels: levels,
                          current: _folder,
                          hovered: _hoveredFolder,
                          step: step,
                          rowHeight: rowHeight,
                          faint: scheme.onSurfaceVariant.withValues(alpha: .12),
                          active: scheme.primary,
                          textDirection: Directionality.of(context),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final path in rows)
                              _treeRow(
                                path,
                                depth:
                                    path.isEmpty ? 0 : path.split('/').length,
                                rowHeight: rowHeight,
                                arrowWidth: arrowWidth,
                                step: step,
                                strings: strings,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _treeRow(
    String path, {
    required int depth,
    required double rowHeight,
    required double arrowWidth,
    required double step,
    required AppLocalizations strings,
  }) {
    final hasChildren = _treeChildrenByParent[path]?.isNotEmpty ?? false;
    final expanded = _expanded.contains(path);
    final selected = path == _folder;
    final selectedForOperation = _selection.contains(path);
    final visibleLabel =
        path.isEmpty ? strings.fileManagerRoot : p.posix.basename(path);
    final semanticLabel = path.isEmpty ? strings.fileManagerRoot : path;
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      key: Key('unified-folder-tree:$path'),
      onEnter: (_) => _hoveredFolder.value = path,
      onExit: (_) => _hoveredFolder.value = null,
      child: _dropTarget(
        path,
        Material(
          color: selected
              ? scheme.primary.withValues(alpha: .105)
              : selectedForOperation
                  ? scheme.secondaryContainer
                  : Colors.transparent,
          child: Semantics(
            button: true,
            selected: selected || selectedForOperation,
            label: semanticLabel,
            child: GestureDetector(
              onLongPressStart: path.isEmpty
                  ? null
                  : (details) =>
                      unawaited(_showItemMenu(path, details.globalPosition)),
              onSecondaryTapDown: path.isEmpty
                  ? null
                  : (details) =>
                      unawaited(_showItemMenu(path, details.globalPosition)),
              child: InkWell(
                onTap: () {
                  if (path.isNotEmpty &&
                      (_selectionMode ||
                          HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isMetaPressed ||
                          HardwareKeyboard.instance.isShiftPressed)) {
                    _toggleSelection(path);
                  } else {
                    _navigate(path);
                    _scaffoldKey.currentState?.closeDrawer();
                  }
                },
                child: SizedBox(
                  height: rowHeight,
                  child: Row(
                    children: [
                      SizedBox(width: 4 + depth * step),
                      SizedBox(
                        width: arrowWidth,
                        height: rowHeight,
                        child: hasChildren
                            ? IconButton(
                                padding: EdgeInsets.zero,
                                tooltip: expanded
                                    ? strings.fileManagerCollapse
                                    : strings.fileManagerExpand,
                                onPressed: () {
                                  setState(() {
                                    if (!_expanded.add(path)) {
                                      _expanded.remove(path);
                                    }
                                  });
                                  if (!expanded &&
                                      _folder.isNotEmpty &&
                                      (path.isEmpty ||
                                          _folder.startsWith('$path/'))) {
                                    _revealCurrentFolder();
                                  }
                                },
                                icon: Icon(
                                  expanded
                                      ? Icons.expand_more
                                      : Icons.chevron_right,
                                  size: 18,
                                ),
                              )
                            : null,
                      ),
                      path.isEmpty
                          ? Icon(
                              expanded && hasChildren
                                  ? Icons.folder_open_rounded
                                  : Icons.folder_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            )
                          : _mouseDragHandle(
                              path,
                              Icon(
                                expanded && hasChildren
                                    ? Icons.folder_open_rounded
                                    : Icons.folder_rounded,
                                size: 18,
                                color: selected
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Tooltip(
                          message: visibleLabel,
                          child: ConstrainedText(
                            visibleLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      fontSize: 13.5,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: selected
                                          ? scheme.primary
                                          : scheme.onSurface,
                                    ),
                          ),
                        ),
                      ),
                      if (path.isNotEmpty) const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEntries(
    AppLocalizations strings,
    List<String> folders,
    List<String> files, {
    required bool compact,
  }) {
    if (_error != null && !_hasLoadedSnapshot) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedText(
              strings.fileManagerRefreshFailed(_error!),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => unawaited(_refresh.refresh()),
              child: ConstrainedText(
                strings.fileManagerRefresh,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }
    if (_isLoading && _snapshot.files.isEmpty && _snapshot.folders.isEmpty) {
      return Center(
        child: ConstrainedText(
          strings.filesLoading,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    final entryCount = folders.length + files.length;
    final scale = MediaQuery.textScalerOf(context);
    final folderTextHeight = _query == null ? 24.0 : 48.0;
    final folderHeight = (_query == null ? 56.0 : 80.0) +
        math.max(0, scale.scale(folderTextHeight) - folderTextHeight);
    final fileHeight = 72.0 + math.max(0, scale.scale(44) - 44);

    void revealSelection(double Function(int index) offset, double extent) {
      final path = _pendingReveal;
      if (path == null) return;
      final isFolder = _snapshot.folders.contains(path);
      final item = isFolder ? folders.indexOf(path) : files.indexOf(path);
      if (item < 0) return;
      final index = isFolder ? item : folders.length + item;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pendingReveal != path || !_contentScroll.hasClients) {
          return;
        }
        _pendingReveal = null;
        final position = _contentScroll.position;
        final top = offset(index) + 8;
        final bottom = top + (isFolder && !_grid ? folderHeight : extent);
        if (top < position.pixels ||
            bottom > position.pixels + position.viewportDimension) {
          _contentScroll.jumpTo(
            (top - position.viewportDimension * .3).clamp(
              0,
              position.maxScrollExtent,
            ),
          );
        }
      });
    }

    final errorBanner = _error == null
        ? null
        : MaterialBanner(
            content: ConstrainedText(
              strings.fileManagerRefreshFailed(_error!),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              TextButton(
                onPressed: () => unawaited(_refresh.refresh()),
                child: ConstrainedText(
                  strings.fileManagerRefresh,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
    if (entryCount == 0) {
      final hasNoMatches =
          (_query?.trim().isNotEmpty ?? false) || _filter != _FilesFilter.all;
      return Column(
        children: [
          if (errorBanner != null) errorBanner,
          Expanded(
            child: Center(
              child: ConstrainedText(
                hasNoMatches
                    ? strings.filesNoMatchingItems
                    : strings.fileManagerEmptyFolder,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      );
    }
    final count = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: ConstrainedText(
        strings.fileManagerFolderAndFilesCount(files.length, folders.length),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
    if (_grid) {
      return Column(
        children: [
          if (errorBanner != null) errorBanner,
          count,
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final columns = (constraints.maxWidth / 220).floor().clamp(
                      1,
                      5,
                    );
                final extent = math.max(
                  constraints.maxWidth / columns / 1.35,
                  160 + scale.scale(48),
                );
                revealSelection((index) => (index ~/ columns) * extent, extent);
                return GridView.builder(
                  controller: _contentScroll,
                  padding: EdgeInsets.only(top: 8, bottom: compact ? 96 : 16),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisExtent: extent,
                  ),
                  itemCount: entryCount,
                  itemBuilder: (context, index) => index < folders.length
                      ? _gridFolderCard(folders[index])
                      : _gridFileCard(
                          strings,
                          files[index - folders.length],
                          compact,
                        ),
                );
              },
            ),
          ),
        ],
      );
    }
    revealSelection(
      (index) =>
          math.min(index, folders.length) * folderHeight +
          math.max(0, index - folders.length) * fileHeight,
      fileHeight,
    );
    return Column(
      children: [
        if (errorBanner != null) errorBanner,
        count,
        Expanded(
          child: Scrollbar(
            controller: _contentScroll,
            child: ListView.builder(
              itemExtentBuilder: _query != null
                  ? null
                  : (index, _) =>
                      index < folders.length ? folderHeight : fileHeight,
              controller: _contentScroll,
              padding: EdgeInsets.only(top: 8, bottom: compact ? 96 : 16),
              itemCount: entryCount,
              itemBuilder: (context, index) => index < folders.length
                  ? _folderRow(folders[index])
                  : _fileRow(strings, files[index - folders.length], compact),
            ),
          ),
        ),
      ],
    );
  }

  Widget? _folderAction(String path) {
    if (_query != null) {
      return IconButton(
        tooltip: AppLocalizations.of(context)!.fileManagerLocate,
        icon: const Icon(Icons.location_searching),
        onPressed: () {
          final parent = p.posix.dirname(path);
          _navigate(parent == '.' ? '' : parent, locate: path);
        },
      );
    }
    return _selection.contains(path)
        ? Icon(Icons.check_circle, color: Theme.of(context).colorScheme.primary)
        : null;
  }

  Widget _gridFolderCard(String path) => _dropTarget(
        path,
        Card(
          child: GestureDetector(
            onLongPressStart: (details) =>
                unawaited(_showItemMenu(path, details.globalPosition)),
            onSecondaryTapDown: (details) =>
                unawaited(_showItemMenu(path, details.globalPosition)),
            child: InkWell(
              key: Key('unified-grid-folder:$path'),
              onTap: () => _activateEntry(path, () => _navigate(path)),
              child: Semantics(
                selected: _selection.contains(path),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _mouseDragHandle(
                            path,
                            const Icon(
                              Icons.folder_rounded,
                              size: 48,
                              color: Colors.amber,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ConstrainedText(
                            _query == null ? p.posix.basename(path) : path,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 4),
                          ConstrainedText(
                            _folderDetailText(path),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    if (_query != null && _selection.contains(path))
                      PositionedDirectional(
                          bottom: 4,
                          end: 4,
                          child: Icon(Icons.check_circle,
                              color: Theme.of(context).colorScheme.primary)),
                    if (_folderAction(path) case final action?)
                      PositionedDirectional(top: 0, end: 0, child: action),
                    PositionedDirectional(
                      top: 0,
                      start: 0,
                      child: _itemMenuButton(path),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _folderRow(String path) => GestureDetector(
        onLongPressStart: (details) =>
            unawaited(_showItemMenu(path, details.globalPosition)),
        onSecondaryTapDown: (details) =>
            unawaited(_showItemMenu(path, details.globalPosition)),
        child: _dropTarget(
          path,
          ListTile(
            key: Key('unified-folder-row:$path'),
            dense: true,
            minVerticalPadding: 0,
            selected: _selection.contains(path),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_folderAction(path) != null) _folderAction(path)!,
                _itemMenuButton(path),
              ],
            ),
            leading: _mouseDragHandle(
              path,
              const Icon(Icons.folder, color: Colors.amber),
            ),
            title: ConstrainedText(
              p.posix.basename(path),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_query != null)
                  ConstrainedText(
                    path,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ConstrainedText(
                  _folderDetailText(path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
            onTap: () => _activateEntry(path, () => _navigate(path)),
          ),
        ),
      );

  String _folderDetailText(String path) {
    final strings = AppLocalizations.of(context)!;
    final fileCount = _directFilesByFolder[path] ?? 0;
    final folderCount = _treeChildrenByParent[path]?.length ?? 0;
    if (fileCount > 0 && folderCount > 0) {
      return strings.fileManagerFolderAndFilesCount(fileCount, folderCount);
    }
    if (folderCount > 0) return strings.fileManagerSubfoldersCount(folderCount);
    if (fileCount > 0) return strings.fileManagerFilesCount(fileCount);
    return strings.fileManagerEmptyFolderLabel;
  }

  Widget _fileRow(
    AppLocalizations strings,
    String path,
    bool compact,
  ) =>
      GestureDetector(
        onLongPressStart: (details) =>
            unawaited(_showItemMenu(path, details.globalPosition)),
        onSecondaryTapDown: (details) =>
            unawaited(_showItemMenu(path, details.globalPosition)),
        child: _dropTarget(
          path,
          ListTile(
            selected: _selection.contains(path),
            leading: _selection.contains(path)
                ? Badge(
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    label: Icon(
                      Icons.check_circle,
                      size: 16,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    child: _mouseDragHandle(path, _thumbnail(path)),
                  )
                : _mouseDragHandle(path, _thumbnail(path)),
            title: ConstrainedText(
              p.posix.basename(path),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: ConstrainedText(
              _query == null
                  ? '${formatFileSize(_snapshot.files[path]!.size)} · ${formatDate(_snapshot.files[path]!.modified.toLocal(), strings)}'
                  : '$path · ${formatFileSize(_snapshot.files[path]!.size)} · ${formatDate(_snapshot.files[path]!.modified.toLocal(), strings)}',
              maxLines: _query == null ? 1 : 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _itemMenuButton(path),
                IconButton(
                  tooltip: _query == null
                      ? strings.fileManagerOpen
                      : strings.fileManagerLocate,
                  onPressed: () {
                    if (_query == null) {
                      unawaited(_open(path));
                    } else {
                      final parent = p.posix.dirname(path);
                      _navigate(parent == '.' ? '' : parent, locate: path);
                      if (compact) unawaited(_showCompactPreview(path));
                    }
                  },
                  icon: Icon(
                    _query == null
                        ? Icons.open_in_new
                        : Icons.location_searching,
                  ),
                ),
              ],
            ),
            onTap: () => _activateFileRow(path, compact),
          ),
        ),
      );

  Widget _gridFileCard(AppLocalizations strings, String path, bool compact) {
    final isSelected = _selection.contains(path);
    final scheme = Theme.of(context).colorScheme;
    return _dropTarget(
      path,
      Semantics(
        container: true,
        selected: isSelected,
        label: path,
        child: Card(
          color: isSelected ? scheme.secondaryContainer : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: isSelected
                ? BorderSide(color: scheme.primary, width: 2)
                : BorderSide.none,
          ),
          child: GestureDetector(
            onLongPressStart: (details) =>
                unawaited(_showItemMenu(path, details.globalPosition)),
            onSecondaryTapDown: (details) =>
                unawaited(_showItemMenu(path, details.globalPosition)),
            child: Stack(
              children: [
                InkWell(
                  key: Key('unified-grid-file:$path'),
                  onTap: () {
                    if (_selectionMode ||
                        HardwareKeyboard.instance.isControlPressed ||
                        HardwareKeyboard.instance.isMetaPressed ||
                        HardwareKeyboard.instance.isShiftPressed) {
                      _toggleSelection(path);
                    } else {
                      _activateFileRow(path, compact);
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: Center(child: _gridThumbnail(path))),
                        const SizedBox(height: 8),
                        ConstrainedText(
                          _query == null ? p.posix.basename(path) : path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        ConstrainedText(
                          '${formatFileSize(_snapshot.files[path]!.size)} · ${formatDate(_snapshot.files[path]!.modified.toLocal(), strings)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 0,
                  end: 0,
                  child: IconButton(
                    tooltip: _query == null
                        ? strings.fileManagerOpen
                        : strings.fileManagerLocate,
                    onPressed: () {
                      if (_query == null) {
                        unawaited(_open(path));
                        return;
                      }
                      final parent = p.posix.dirname(path);
                      _navigate(parent == '.' ? '' : parent, locate: path);
                      if (compact) {
                        unawaited(_showCompactPreview(path));
                      }
                    },
                    icon: Icon(
                      _query == null
                          ? Icons.open_in_new
                          : Icons.location_searching,
                      size: 18,
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 0,
                  start: 0,
                  child: _itemMenuButton(path),
                ),
                PositionedDirectional(
                  top: 48,
                  start: 0,
                  child: _mouseDragHandle(
                    path,
                    const Icon(Icons.drag_indicator),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _gridThumbnail(String path) {
    final kind = _kind(path);
    if ((kind != DirectoryFileKind.image && kind != DirectoryFileKind.video) ||
        path.toLowerCase().endsWith('.svg')) {
      return Icon(_icon(path), size: 56);
    }
    return _withVideoDuration(
      path,
      FutureBuilder<Uint8List?>(
        future: _thumbnailBytes(path),
        builder: (context, snapshot) =>
            snapshot.connectionState != ConnectionState.done ||
                    snapshot.data == null
                ? Icon(_icon(path), size: 56)
                : Image(
                    image: ResizeImage(
                      MemoryImage(snapshot.data!),
                      width: 256,
                      height: 192,
                      policy: ResizeImagePolicy.fit,
                    ),
                    width: 112,
                    height: 84,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        Icon(_icon(path), size: 56),
                  ),
      ),
    );
  }

  Widget _buildPreview(AppLocalizations strings, {VoidCallback? onOpen}) {
    final path = _selected;
    if (path == null || !_snapshot.files.containsKey(path)) {
      return Center(
        child: ConstrainedText(
          strings.fileManagerPreview,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    final stat = _snapshot.files[path]!;
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if ((_kind(path) == DirectoryFileKind.image &&
                    !path.toLowerCase().endsWith('.svg')) ||
                _kind(path) == DirectoryFileKind.video)
              SizedBox(
                height: 190,
                width: double.infinity,
                child: _withVideoDuration(
                  path,
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: FutureBuilder<Uint8List?>(
                      future: _thumbnailBytes(path),
                      builder: (context, snapshot) => snapshot
                                      .connectionState !=
                                  ConnectionState.done ||
                              snapshot.data == null
                          ? Center(child: Icon(_icon(path), size: 40))
                          : Image(
                              image: ResizeImage(
                                MemoryImage(snapshot.data!),
                                width: 560,
                                height: 380,
                                policy: ResizeImagePolicy.fit,
                              ),
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) =>
                                  Center(child: Icon(_icon(path), size: 40)),
                            ),
                    ),
                  ),
                ),
              )
            else if (_kind(path) == DirectoryFileKind.text)
              FutureBuilder<String?>(
                future: _textPreview(path),
                builder: (context, snapshot) => Container(
                  constraints: const BoxConstraints(maxHeight: 220),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      snapshot.connectionState == ConnectionState.done
                          ? snapshot.data ?? strings.fileManagerPreview
                          : strings.fileManagerPreview,
                    ),
                  ),
                ),
              )
            else
              Icon(
                _icon(path),
                size: 40,
                color: Theme.of(context).colorScheme.primary,
              ),
            const SizedBox(height: 12),
            ConstrainedText(
              p.posix.basename(path),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: path,
                    child: ConstrainedText(
                      path,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: strings.fileManagerCopyPath,
                  onPressed: () => Clipboard.setData(ClipboardData(text: path)),
                  icon: const Icon(Icons.content_copy, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(formatFileSize(stat.size)),
            Text(formatDate(stat.modified.toLocal(), strings)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (_kind(path) == DirectoryFileKind.audio)
                  IconButton.filledTonal(
                    tooltip: _miniAudioPath == path && _miniAudioPlaying
                        ? strings.audioPlayerPauseSelection
                        : strings.audioPlayerPlaySelection,
                    onPressed: _miniAudioLoading
                        ? null
                        : () => unawaited(_toggleMiniAudio(path)),
                    icon: Icon(
                      _miniAudioPath == path && _miniAudioPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                  ),
                FilledButton.icon(
                  onPressed: onOpen ?? () => unawaited(_open(path)),
                  icon: const Icon(Icons.open_in_new),
                  label: ConstrainedText(
                    strings.fileManagerOpen,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniAudioBar(AppLocalizations strings) {
    final path = _miniAudioPath;
    final player = _miniAudioPlayer;
    if (path == null || player == null) return const SizedBox.shrink();
    final maximum = _miniAudioDuration.inMilliseconds.toDouble();
    final position = _miniAudioPosition.inMilliseconds.toDouble().clamp(
          0,
          maximum > 0 ? maximum : 1,
        );
    return Material(
      key: const Key('unified-mini-audio-bar'),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (maximum > 0)
            Slider(
              min: 0,
              max: maximum,
              value: position.toDouble(),
              onChanged: (value) {
                player.seek(Duration(milliseconds: value.round()));
              },
            )
          else
            const LinearProgressIndicator(minHeight: 2),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 4, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: _miniAudioPlaying
                      ? strings.audioPlayerPauseSelection
                      : strings.audioPlayerPlaySelection,
                  onPressed: _miniAudioLoading
                      ? null
                      : () => unawaited(_toggleMiniAudio(path)),
                  icon: Icon(
                    _miniAudioLoading
                        ? Icons.hourglass_top
                        : _miniAudioPlaying
                            ? Icons.pause
                            : Icons.play_arrow,
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => unawaited(_open(path)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ConstrainedText(
                            p.posix.basename(path),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          ConstrainedText(
                            maximum > 0
                                ? '${formatDuration(_miniAudioPosition.inMilliseconds)} / ${formatDuration(_miniAudioDuration.inMilliseconds)}'
                                : strings.audioPlayerLoading,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => unawaited(_disposeMiniAudio()),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _icon(String path) {
    return switch (_kind(path)) {
      DirectoryFileKind.image => Icons.image_outlined,
      DirectoryFileKind.video => Icons.movie_outlined,
      DirectoryFileKind.audio => Icons.graphic_eq,
      DirectoryFileKind.text => Icons.description_outlined,
      null => Icons.insert_drive_file_outlined,
    };
  }

  DirectoryFileKind? _kind(String path) {
    for (final kind in DirectoryFileKind.values) {
      if (_matchesKind(path, kind)) return kind;
    }
    return null;
  }

  Widget _thumbnail(String path) {
    final kind = _kind(path);
    if ((kind != DirectoryFileKind.image && kind != DirectoryFileKind.video) ||
        path.toLowerCase().endsWith('.svg')) {
      return Icon(_icon(path));
    }
    return _withVideoDuration(
      path,
      FutureBuilder<Uint8List?>(
        future: _thumbnailBytes(path),
        builder: (context, snapshot) =>
            snapshot.connectionState != ConnectionState.done ||
                    snapshot.data == null
                ? Icon(_icon(path))
                : ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image(
                      image: ResizeImage(
                        MemoryImage(snapshot.data!),
                        width: 96,
                        height: 96,
                        policy: ResizeImagePolicy.fit,
                      ),
                      width: 44,
                      height: 44,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          Icon(_icon(path)),
                    ),
                  ),
      ),
    );
  }

  Future<Uint8List?> _thumbnailBytes(String path) =>
      _thumbnailLoads.putIfAbsent(path, () async {
        if (_thumbnailLoads.length > 32) {
          _thumbnailLoads.remove(_thumbnailLoads.keys.first);
        }
        try {
          final stat = _snapshot.files[path];
          if (stat == null) return null;
          if (_kind(path) == DirectoryFileKind.image) {
            if (stat.size > 2 * 1024 * 1024 ||
                path.toLowerCase().endsWith('.svg')) {
              return null;
            }
            return await (await DirectoryMode.store('files'))
                .read(path, maxBytes: 2 * 1024 * 1024);
          }
          final store = await DirectoryMode.store('files');
          return await VideoPreview.loadFromStore(store, path);
        } catch (_) {
          return null;
        }
      });

  Future<int> _videoDuration(String path) {
    final stat = _snapshot.files[path];
    if (stat == null) return Future<int>.value(0);
    final key =
        '$path\u0000${stat.size}\u0000${stat.modified.microsecondsSinceEpoch}';
    if (_videoDurationLoads.length > 128 &&
        !_videoDurationLoads.containsKey(key)) {
      _videoDurationLoads.remove(_videoDurationLoads.keys.first);
    }
    return _videoDurationLoads.putIfAbsent(key, () async {
      VideoPlayerController? controller;
      var initialized = false;
      try {
        final store = await DirectoryMode.store('files');
        if (kIsWeb) return await store.webVideoDuration(path);
        final nativePath = await store.nativePath(path);
        if (nativePath == null) return 0;
        controller = VideoPlayerController.file(
          File(nativePath),
          videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: true),
        );
        await controller.initialize();
        initialized = true;
        return controller.value.duration.inMilliseconds;
      } catch (_) {
        return 0;
      } finally {
        try {
          if (controller != null) {
            if (initialized) {
              await controller.dispose();
            } else {
              await disposeVideoPlayerAfterInitializationFailure(controller);
            }
          }
        } catch (_) {}
      }
    });
  }

  Widget _withVideoDuration(String path, Widget child) {
    if (_kind(path) != DirectoryFileKind.video) return child;
    return Stack(
      children: [
        child,
        FutureBuilder<int>(
          future: _videoDuration(path),
          builder: (context, snapshot) {
            final milliseconds = snapshot.data ?? 0;
            if (milliseconds <= 0) return const SizedBox.shrink();
            final label = formatDuration(milliseconds);
            return PositionedDirectional(
              end: 4,
              bottom: 4,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: ConstrainedText(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    semanticsLabel: label,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Future<String?> _textPreview(String path) =>
      _textPreviewLoads.putIfAbsent(path, () async {
        if (_textPreviewLoads.length > 16) {
          _textPreviewLoads.remove(_textPreviewLoads.keys.first);
        }
        try {
          final bytes = await (await DirectoryMode.store('files'))
              .readPrefix(path, 16 * 1024);
          return utf8.decode(bytes, allowMalformed: true);
        } catch (_) {
          return null;
        }
      });
}

class _DirectoryGuidePainter extends CustomPainter {
  const _DirectoryGuidePainter({
    required this.paths,
    required this.levels,
    required this.current,
    required this.hovered,
    required this.step,
    required this.rowHeight,
    required this.faint,
    required this.active,
    required this.textDirection,
  }) : super(repaint: hovered);

  final List<String> paths;
  final List<int> levels;
  final String current;
  final ValueNotifier<String?> hovered;
  final double step;
  final double rowHeight;
  final Color faint;
  final Color active;
  final TextDirection textDirection;

  String _parent(String path) {
    final separator = path.lastIndexOf('/');
    return separator < 0 ? '' : path.substring(0, separator);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final hoveredPath = hovered.value;
    final hoveredParent = hoveredPath == null ? null : _parent(hoveredPath);
    final rowForPath = <String, int>{
      for (var index = 0; index < paths.length; index++) paths[index]: index,
    };
    final lastChild = <String, int>{
      for (var index = 1; index < paths.length; index++)
        _parent(paths[index]): index,
    };
    for (var index = 0; index < paths.length; index++) {
      final depth = levels[index];
      if (depth == 0) {
        continue;
      }
      final branch = _parent(paths[index]);
      final parentIndex = rowForPath[branch];
      if (parentIndex == null) continue;
      final isHovered = hoveredParent == branch;
      final isActive = branch.isEmpty
          ? current.isNotEmpty
          : current == branch || current.startsWith('$branch/');
      final paint = Paint()
        ..color = isHovered
            ? active.withValues(alpha: .42)
            : isActive
                ? active.withValues(alpha: .25)
                : faint
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke;
      final fromLeft = 4 + (depth - 1) * step + 12;
      final isRtl = textDirection == TextDirection.rtl;
      final x = isRtl ? size.width - fromLeft : fromLeft;
      final elbow = isRtl ? x - 2 : x + 2;
      final endpoint = isRtl ? x - step - 1 : x + step + 1;
      final fromY = parentIndex * rowHeight + rowHeight / 2;
      final toY = index * rowHeight + rowHeight / 2;
      if (lastChild[branch] != index) {
        canvas.drawLine(Offset(x, toY), Offset(endpoint, toY), paint);
        continue;
      }
      canvas.drawPath(
        Path()
          ..moveTo(x, fromY)
          ..lineTo(x, toY - 2)
          ..quadraticBezierTo(x, toY, elbow, toY)
          ..lineTo(endpoint, toY),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DirectoryGuidePainter oldDelegate) =>
      oldDelegate.paths != paths ||
      oldDelegate.levels != levels ||
      oldDelegate.current != current ||
      oldDelegate.hovered != hovered ||
      oldDelegate.textDirection != textDirection ||
      oldDelegate.step != step ||
      oldDelegate.rowHeight != rowHeight ||
      oldDelegate.faint != faint ||
      oldDelegate.active != active;
}
