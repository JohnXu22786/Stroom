import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:stroom/widgets/stroom_menu_style.dart';

import '../l10n/app_localizations.dart';

import '../utils/batch_rename.dart';
import '../utils/batch_rename_execution.dart';
import '../utils/file_picker_utils.dart';
import '../utils/file_record.dart';
import '../utils/manifest_bridge.dart';
import '../utils/natural_sort.dart';
import '../utils/sort_config.dart';
import 'batch_rename_dialog.dart';
import 'batch_rename_run_dialog.dart';
import 'file_manager_config.dart';
import 'file_manager_utils.dart';
import 'folder_picker_dialog.dart';

import 'constrained_text.dart';

export 'file_manager_config.dart';

// ====================================================================
// FileManagerView — reusable file-manager stateful widget
// ====================================================================

class FileManagerView<T extends FileRecord> extends StatefulWidget {
  final List<T> sortedRecords;

  /// Remap an existing selection when a save publishes a new record id.
  final String Function(String)? publishedId;

  /// Capture writes affecting the entire selection before a copy or export
  /// can open a destination dialog or process the first item.
  final Future<bool> Function(List<String> ids, List<String> folders)?
      waitForWrites;
  final Set<String> folders;
  final SortConfig sortConfig;
  final FileManagerConfig<T> config;

  // Mutation callbacks
  final Future<void> Function() onRefresh;

  /// Invalidate storage caches before checking a batch's persisted result.
  final VoidCallback? invalidateRenameCache;
  final Future<void> Function(String id, String newName) onRenameFile;

  /// 重命名时同时修改文件格式（文本文件 txt/md/mmd 下拉框切换）。
  /// 仅在重命名对话框显示了格式下拉框时被调用；为 null 时格式变更
  /// 会被忽略（回退到 [onRenameFile] 的纯改名路径）。
  final Future<void> Function(String id, String newName, String format)?
      onRenameFileWithFormat;
  final Future<void> Function(String id, String targetFolder) onMoveFile;
  final Future<void> Function(String id, String selectedFolder) onCopyFile;
  final Future<void> Function(String id) onDeleteFile;
  final Future<void> Function(List<String> ids) onDeleteFiles;
  final Future<void> Function(List<String> names) onDeleteFolders;
  final Future<void> Function(List<String> ids, String targetFolder)
      onMoveFiles;
  final Future<void> Function(List<String> names, String targetFolder)
      onMoveFolders;
  final Future<void> Function(String id) onExportFile;

  /// 批量导出文件/文件夹。返回用户最终使用的导出目录
  /// （用户取消目录选择或导出失败时返回 null；Web 端返回 ''）。
  /// 返回非 null 的目录会被传递给后续导出，避免混合选择时弹出两次目录选择。
  final Future<String?> Function(List<String> ids, String targetDirectory)?
      onExportFiles;
  final Future<String?> Function(
    List<String> ids,
    String targetDirectory,
    List<String> selectedFolders,
  )? onExportFilesWithFolders;
  final Future<String?> Function(List<String> names, String targetDirectory)?
      onExportFolders;

  /// Builds the exported logical path when it differs from the stored record
  /// name, such as audio whose actual format is detected from its bytes.
  final Future<String> Function(T record)? userVisibleExportPathBuilder;

  /// 单个文件夹导出。返回用户最终使用的导出目录
  /// （用户取消目录选择或导出失败时返回 null；Web 端返回 ''）。
  final Future<String?> Function(String name)? onExportFolder;
  final Future<void> Function(String oldName, String newName) onRenameFolder;
  final Future<void> Function(String name, String targetParent) onMoveFolder;
  final Future<void> Function(String name, String targetParent) onCopyFolder;
  final Future<void> Function(String name) onDeleteFolder;
  final Future<void> Function(String name) onCreateFolder;
  final void Function(SortField) onToggleSort;
  final Future<void> Function()? onImport;

  // Manifest helper statics
  final ManifestBridge manifestBridge;

  /// External signal from the outer PopScope in [HomePage].
  /// When this counter changes and [FileManagerView] is in a subfolder,
  /// it navigates to the parent folder.
  /// This replaces the inner PopScope that previously handled back navigation.
  final int navigateToParentSignal;

  /// Whether this [FileManagerView] is the currently active tab in [TabBarView].
  /// When false, the widget ignores [navigateToParentSignal] changes to prevent
  /// silent navigation in inactive tabs that were left in a subfolder.
  final bool isActiveTab;

  /// External signal for "double-tap current tab → reset to root".
  /// When this value changes, [_FileManagerViewState] resets [_currentFolder]
  /// to an empty string (root), unless it is already at root.
  final int tabResetSignal;

  const FileManagerView({
    super.key,
    required this.sortedRecords,
    this.publishedId,
    this.waitForWrites,
    required this.folders,
    required this.sortConfig,
    required this.config,
    required this.onRefresh,
    this.invalidateRenameCache,
    required this.onRenameFile,
    this.onRenameFileWithFormat,
    required this.onMoveFile,
    required this.onCopyFile,
    required this.onDeleteFile,
    required this.onDeleteFiles,
    required this.onDeleteFolders,
    required this.onMoveFiles,
    required this.onMoveFolders,
    required this.onExportFile,
    this.onExportFiles,
    this.onExportFilesWithFolders,
    this.onExportFolders,
    this.userVisibleExportPathBuilder,
    this.onExportFolder,
    required this.onRenameFolder,
    required this.onMoveFolder,
    required this.onCopyFolder,
    required this.onDeleteFolder,
    required this.onCreateFolder,
    required this.onToggleSort,
    this.onImport,
    required this.manifestBridge,
    this.navigateToParentSignal = 0,
    this.isActiveTab = true,
    this.tabResetSignal = 0,
  });

  @override
  State<FileManagerView<T>> createState() => _FileManagerViewState<T>();
}

class _FileManagerViewState<T extends FileRecord>
    extends State<FileManagerView<T>> {
  final _folderNameController = TextEditingController();
  final _renameController = TextEditingController();
  final _folderNameHintStates = MaterialStatesController();
  final _renameHintStates = MaterialStatesController();

  bool _selectionMode = false;
  final Set<String> _selectedIds = {};
  String _currentFolder = '';
  bool _showGridView = false;
  bool _batchRenameActive = false;
  BatchRenameExecution? _lastBatchRename;

  /// 缓存缩略图 Widget，避免勾选等操作触发 setState 时重新从磁盘读取
  static const int _maxThumbnailCache = 200;
  final LinkedHashMap<String, Widget> _thumbnailCache = LinkedHashMap();

  /// 缩略图缓存的记录集合指纹（排序后的 id 列表）。
  /// 记录是不可变的：内容变化总是产生新 id 的新记录，
  /// 因此 id 集合不变时缓存可安全复用，避免父级每次重建
  /// （如切换排序/视图模式）时误清缓存导致反复读盘。
  /// 注意：缩略图生成失败被缓存后不会自动重试，可通过刷新按钮清缓存。
  String _cacheFingerprint = '';

  String _recordsFingerprint(List<T> records) {
    final ids = records.map((r) => r.id).toList()..sort();
    return ids.join('\u0001');
  }

  @override
  void initState() {
    super.initState();
    _showGridView = widget.config.initialGridView;
    _cacheFingerprint = _recordsFingerprint(widget.sortedRecords);
    // 同步初始文件夹状态到外部 Provider，确保 filesPageCurrentFolderProvider
    // 在新标签页首次创建时正确地反映当前文件夹
    widget.config.onCurrentFolderChanged?.call(_currentFolder);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Both the Files tabs and the app shell retain hidden pages in stacks.
    if (!Visibility.of(context)) _invalidateSelectionRequests();
  }

  @override
  void didUpdateWidget(covariant FileManagerView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActiveTab && !widget.isActiveTab) {
      _invalidateSelectionRequests();
    }
    if (_selectedIds.isNotEmpty) {
      // A deletion may finish after the user extends the selection. Drop
      // only missing entries, following replacement ids when available.
      final listed = widget.sortedRecords.map((record) => record.id).toSet();
      final current = <String>{};
      for (final id in _selectedIds) {
        final published = widget.publishedId?.call(id) ?? id;
        if (widget.folders.contains(id)) {
          current.add(id);
        } else if (listed.contains(published)) {
          current.add(published);
        } else if (listed.contains(id)) {
          current.add(id);
        }
      }
      _selectedIds
        ..clear()
        ..addAll(current);
    }
    // 标签页从不活动变为活动时，把当前文件夹同步到外部 Provider。
    // 否则 HomePage 的返回逻辑可能读到其他标签页留下的过期路径，
    // 导致系统返回键被消费却没有任何导航（用户被困在文件页）。
    if (widget.isActiveTab && !oldWidget.isActiveTab) {
      widget.config.onCurrentFolderChanged?.call(_currentFolder);
    }
    // 数据记录引用变化时清空缩略图缓存（按 id 集合指纹判断，
    // 记录内容不变则不清理）
    final fingerprint = _recordsFingerprint(widget.sortedRecords);
    if (fingerprint != _cacheFingerprint) {
      _thumbnailCache.clear();
      _cacheFingerprint = fingerprint;
    }
    // 检测外部导航到父文件夹的信号（仅活动标签页响应）
    if (widget.isActiveTab &&
        widget.navigateToParentSignal != oldWidget.navigateToParentSignal &&
        _currentFolder.isNotEmpty) {
      // 计算信号差值，处理快速连续点击导致的信号合并
      final signalDiff =
          widget.navigateToParentSignal - oldWidget.navigateToParentSignal;
      for (int i = 0; i < signalDiff && _currentFolder.isNotEmpty; i++) {
        _setCurrentFolder(
          widget.manifestBridge.getParentFolderPath(_currentFolder),
        );
      }
    }
    // 检测同标签页双击重置信号 — _currentFolder非空时重置到根目录
    if (widget.tabResetSignal != oldWidget.tabResetSignal &&
        _currentFolder.isNotEmpty) {
      _setCurrentFolder('');
    }
  }

  @override
  void dispose() {
    _folderNameController.dispose();
    _renameController.dispose();
    _folderNameHintStates.dispose();
    _renameHintStates.dispose();
    super.dispose();
  }

  /// 通知缩略图缓存失效（在数据刷新后调用）
  void _invalidateThumbnailCache() {
    _thumbnailCache.clear();
  }

  /// 向缩略图缓存中添加条目，达到 [_maxThumbnailCache] 上限时淘汰最旧的条目。
  Widget _putThumbnailCache(String key, Widget Function() builder) {
    if (_thumbnailCache.containsKey(key)) {
      return _thumbnailCache[key]!;
    }
    if (_thumbnailCache.length >= _maxThumbnailCache) {
      _thumbnailCache.remove(_thumbnailCache.keys.first);
    }
    return _thumbnailCache.putIfAbsent(key, builder);
  }

  // ====================================================================
  // Selection mode
  // ====================================================================

  // Automatic id remapping preserves the selection. Only user actions
  // and tab changes should invalidate outstanding requests.
  int _selectionGeneration = 0;
  int? _pendingRenameGeneration;
  Object? _exportRequest;

  void _invalidateSelectionRequests() {
    _selectionGeneration++;
    _exportRequest = null;
  }

  void _exitSelectionMode() {
    if (!mounted) return;
    setState(() {
      _selectionMode = false;
      _invalidateSelectionRequests();
      _selectedIds.clear();
    });
  }

  void _toggleSelection(String id) {
    setState(() {
      _invalidateSelectionRequests();
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _enterSelectionMode(String id) {
    setState(() {
      _invalidateSelectionRequests();
      _selectionMode = true;
      _selectedIds.add(id);
    });
  }

  void _toggleFolderSelection(String folderPath) =>
      _toggleSelection(folderPath);

  /// Subfolder paths visible in the current folder
  List<String> _currentFolderSubfolders() {
    return _getDirectSubFolders(_currentFolder, widget.folders);
  }

  /// All visible items in the current folder (files + subfolder paths combined)
  Set<String> _allVisibleItemIds() {
    final isInFolder = _currentFolder.isNotEmpty;
    final fileIds = widget.sortedRecords
        .where(
          (r) => isInFolder ? r.folder == _currentFolder : r.folder.isEmpty,
        )
        .map((r) => r.id)
        .toSet();
    final folderPaths = _currentFolderSubfolders().toSet();
    return {...fileIds, ...folderPaths};
  }

  void _selectAll() {
    setState(() {
      _invalidateSelectionRequests();
      _selectedIds.addAll(_allVisibleItemIds());
    });
  }

  void _setCurrentFolder(String folder) {
    setState(() => _currentFolder = folder);
    widget.config.onCurrentFolderChanged?.call(folder);
  }

  // ====================================================================
  // Build
  // ====================================================================

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<T>>{};
    for (final r in widget.sortedRecords) {
      final folder = r.folder.isEmpty ? '' : r.folder;
      grouped.putIfAbsent(folder, () => []).add(r);
    }

    final showGrid =
        widget.config.fileThumbnailBuilder != null && _showGridView;

    return Scaffold(
      key: const Key('fm_scaffold'),
      appBar: _buildAppBar(grouped),
      body: Column(
        children: [
          if (widget.config.topActionBar != null) widget.config.topActionBar!,
          // 「返回上级」行固定在顶部按钮下方，不随列表/网格滚动
          if (_currentFolder.isNotEmpty) _buildBackItem(),
          Expanded(
            child: showGrid
                ? _buildGridView(grouped)
                : _buildFileListView(grouped),
          ),
        ],
      ),
      bottomNavigationBar: _selectionMode
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  border: Border(top: BorderSide(color: Colors.grey[300]!)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildSelectionActionButton(
                        key: const Key('fm_selection_copy_btn'),
                        onPressed: _copySelected,
                        icon: const Icon(Icons.copy, size: 20),
                        label: AppLocalizations.of(context)!.fileManagerCopy,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildSelectionActionButton(
                        key: const Key('fm_selection_move_btn'),
                        onPressed: _moveSelected,
                        icon: const Icon(
                          Icons.drive_file_move_outline,
                          size: 20,
                        ),
                        label: AppLocalizations.of(context)!.fileManagerMove,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildSelectionActionButton(
                        key: const Key('fm_selection_rename_btn'),
                        onPressed: _renameSelected,
                        icon: const Icon(
                          Icons.drive_file_rename_outline,
                          size: 20,
                        ),
                        label: AppLocalizations.of(context)!.fileManagerRename,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildSelectionActionButton(
                        key: const Key('fm_selection_export_btn'),
                        onPressed: _exportSelected,
                        icon: const Icon(
                          Icons.file_download_outlined,
                          size: 20,
                        ),
                        label: AppLocalizations.of(context)!.fileManagerExport,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _buildSelectionActionButton(
                        key: const Key('fm_selection_delete_btn'),
                        onPressed: _deleteSelected,
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.red,
                          size: 20,
                        ),
                        label: AppLocalizations.of(context)!.fileManagerDelete,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  /// 选择模式操作按钮：仅图标 + 长按提示，不显示文字标签。
  /// 图标按钮在窄屏（手机）与宽屏（桌面）上都保持一致的紧凑布局。
  Widget _buildSelectionActionButton({
    required Key key,
    required VoidCallback? onPressed,
    required Widget icon,
    required String label,
  }) {
    return IconButton(
      key: key,
      onPressed: onPressed,
      tooltip: label,
      icon: icon,
      style: IconButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        minimumSize: const Size(0, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  /// 当前文件夹的祖先链（含根目录），按「根目录 → 当前文件夹」排序。
  /// 只包含各级父文件夹，不包含与父级并列的文件夹。
  /// 返回的路径列表可用于面包屑跳转（如 ['', 'a', 'a/b', 'a/b/c']）。
  List<String> _ancestorFolderChain() {
    final chain = <String>[''];
    if (_currentFolder.isEmpty) return chain;
    final reversed = <String>[];
    var folder = _currentFolder;
    // 防呆：最多迭代 64 层，避免异常桥接实现产生死循环
    for (var i = 0; folder.isNotEmpty && i < 64; i++) {
      reversed.add(folder);
      final parent = widget.manifestBridge.getParentFolderPath(folder);
      if (parent == folder) break; // 异常实现自环保护
      folder = parent;
    }
    chain.addAll(reversed.reversed);
    return chain;
  }

  /// 顶部标题：显示当前文件夹名字（而非完整路径）+ 下拉箭头。
  /// 点击后弹出按顺序排列的祖先文件夹（根目录 → 当前），
  /// 选择任意一级即可跳转。
  Widget _buildFolderBreadcrumbTitle() {
    final chain = _ancestorFolderChain();
    return PopupMenuButton<String>(
      key: const Key('fm_folder_breadcrumb_btn'),
      tooltip: AppLocalizations.of(context)!.fileManagerAncestorFolders,
      onSelected: (value) => _setCurrentFolder(value),
      itemBuilder: (context) => [
        for (final folderPath in chain)
          PopupMenuItem<String>(
            value: folderPath,
            // 当前文件夹已是所在位置，禁用以避免无意义跳转
            enabled: folderPath != _currentFolder,
            child: Row(
              children: [
                Icon(
                  folderPath.isEmpty
                      ? Icons.home_outlined
                      : folderPath == _currentFolder
                          ? Icons.check
                          : Icons.folder_outlined,
                  size: 18,
                  color: Colors.grey[600],
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ConstrainedText(
                    folderPath.isEmpty
                        ? AppLocalizations.of(context)!.fileManagerRoot
                        : widget.manifestBridge.getFolderBaseName(folderPath),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: folderPath == _currentFolder
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: ConstrainedText(
              widget.manifestBridge.getFolderBaseName(_currentFolder),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(Map<String, List<T>> grouped) {
    final strings = AppLocalizations.of(context)!;
    final sortFieldLabel = switch (widget.sortConfig.field) {
      SortField.createdAt => strings.fileManagerSortFieldCreated,
      SortField.modifiedAt => strings.fileManagerSortFieldModified,
      SortField.name => strings.fileManagerSortFieldName,
      SortField.size => strings.fileManagerSortFieldSize,
    };
    final sortOrderLabel = switch (widget.sortConfig.field) {
      SortField.createdAt ||
      SortField.modifiedAt =>
        widget.sortConfig.order == SortOrder.descending
            ? strings.fileManagerSortDateNewest
            : strings.fileManagerSortDateOldest,
      SortField.name => widget.sortConfig.order == SortOrder.descending
          ? strings.fileManagerSortNameDescending
          : strings.fileManagerSortNameAscending,
      SortField.size => widget.sortConfig.order == SortOrder.descending
          ? strings.fileManagerSortSizeLargest
          : strings.fileManagerSortSizeSmallest,
    };
    return AppBar(
      primary: false,
      // 固定标题栏背景色并禁用 scrolled-under 抬升：Material 3 默认在内容
      // 滚动到标题栏下方（WidgetState.scrolledUnder）时，会把背景从
      // colorScheme.surface 切换成 surfaceContainer，导致标题栏颜色轻微
      // 变化。这里显式固定为 colorScheme.surface，并把 scrolledUnderElevation
      // 设为 0，保证滚动时标题栏颜色完全不变。
      backgroundColor: Theme.of(context).colorScheme.surface,
      scrolledUnderElevation: 0,
      title: _selectionMode
          ? ConstrainedText(
              AppLocalizations.of(context)!
                  .fileManagerSelectedItems(_selectedIds.length),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            )
          : _currentFolder.isNotEmpty
              ? _buildFolderBreadcrumbTitle()
              : ConstrainedText(
                  widget.config.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
      centerTitle: true,
      leading: _selectionMode
          ? IconButton(
              key: const Key('fm_close_selection_btn'),
              icon: const Icon(Icons.close),
              onPressed: _exitSelectionMode,
            )
          : (_currentFolder.isNotEmpty
              ? IconButton(
                  key: const Key('fm_back_btn'),
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () {
                    _setCurrentFolder(
                      widget.manifestBridge.getParentFolderPath(
                        _currentFolder,
                      ),
                    );
                  },
                )
              : null),
      actions: [
        if (_selectionMode) ...[
          IconButton(
            key: const Key('fm_select_all_btn'),
            icon: const Icon(Icons.select_all),
            tooltip: AppLocalizations.of(context)!.fileManagerSelectAll,
            onPressed: () {
              final allVisible = _allVisibleItemIds();
              // 以「当前可见项是否全部选中」为切换依据：
              // 选择模式支持跨文件夹导航，用总数比较会被其他文件夹
              // 的旧选择干扰，导致取消全选时误清全部选择
              final allVisibleSelected = allVisible.isNotEmpty &&
                  allVisible.every(_selectedIds.contains);
              if (allVisibleSelected) {
                setState(() {
                  _invalidateSelectionRequests();
                  _selectedIds.removeAll(allVisible);
                });
              } else {
                _selectAll();
              }
            },
          ),
        ] else ...[
          if (_lastBatchRename != null)
            IconButton(
              key: const Key('fm_batch_rename_history'),
              tooltip: AppLocalizations.of(context)!.fileManagerRenameUndo,
              icon: const Icon(Icons.history),
              onPressed:
                  _batchRenameActive ? null : () => _applyBatchRenamePlan(null),
            ),
          // Extra app bar actions (e.g. task list button)
          if (widget.config.extraAppBarActions != null)
            ...widget.config.extraAppBarActions!(),
          // Sort button
          PopupMenuButton<SortField>(
            key: const Key('fm_sort_btn'),
            icon: const Icon(Icons.sort),
            tooltip: strings.fileManagerSortBy(
              '$sortFieldLabel · $sortOrderLabel',
            ),
            onSelected: widget.onToggleSort,
            itemBuilder: (_) => [
              _buildSortMenuItem(
                SortField.createdAt,
                AppLocalizations.of(context)!.fileManagerSortCreated,
              ),
              _buildSortMenuItem(
                SortField.modifiedAt,
                AppLocalizations.of(context)!.fileManagerSortModified,
              ),
              _buildSortMenuItem(
                SortField.name,
                AppLocalizations.of(context)!.fileManagerSortName,
              ),
              _buildSortMenuItem(
                SortField.size,
                AppLocalizations.of(context)!.fileManagerSortSize,
              ),
            ],
          ),
          // Thumbnail toggle
          if (widget.config.showThumbnailToggle)
            IconButton(
              key: const Key('fm_grid_toggle_btn'),
              icon: Icon(_showGridView ? Icons.view_list : Icons.grid_view),
              tooltip: _showGridView
                  ? AppLocalizations.of(context)!.fileManagerListView
                  : AppLocalizations.of(context)!.fileManagerThumbnailView,
              onPressed: () {
                final newValue = !_showGridView;
                setState(() => _showGridView = newValue);
                widget.config.onGridViewChanged?.call(newValue);
              },
            ),
          // Create folder
          IconButton(
            key: const Key('fm_create_folder_btn'),
            icon: const Icon(Icons.create_new_folder),
            tooltip: AppLocalizations.of(context)!.fileManagerCreateFolder,
            onPressed: _createFolder,
          ),
          // Refresh
          IconButton(
            key: const Key('fm_refresh_btn'),
            icon: const Icon(Icons.refresh),
            tooltip: AppLocalizations.of(context)!.fileManagerRefresh,
            onPressed: _refreshFileList,
          ),
        ],
      ],
    );
  }

  PopupMenuEntry<SortField> _buildSortMenuItem(SortField field, String label) {
    final isSelected = widget.sortConfig.field == field;
    return CheckedPopupMenuItem(
      value: field,
      checked: isSelected,
      child: Row(
        children: [
          Expanded(child: Text(label)),
          if (isSelected)
            Icon(
              widget.sortConfig.order == SortOrder.descending
                  ? Icons.arrow_downward
                  : Icons.arrow_upward,
              size: 16,
              color: Colors.grey,
            ),
        ],
      ),
    );
  }

  // ====================================================================
  // List view
  // ====================================================================

  Widget _buildFileListView(Map<String, List<T>> grouped) {
    final isInFolder = _currentFolder.isNotEmpty;

    // 使用 widget.folders（来自 provider 的全量合并集）而非 getChildFolderPaths（只读 _folderCache）
    final subFolders = _getDirectSubFolders(_currentFolder, widget.folders);
    subFolders.sort((a, b) {
      final nameA = widget.manifestBridge.getFolderBaseName(a);
      final nameB = widget.manifestBridge.getFolderBaseName(b);
      final cmp = compareNatural(nameA, nameB);
      return widget.sortConfig.order == SortOrder.descending ? -cmp : cmp;
    });

    final currentFiles =
        isInFolder ? (grouped[_currentFolder] ?? []) : (grouped[''] ?? []);

    final hasContent = subFolders.isNotEmpty || currentFiles.isNotEmpty;

    if (!hasContent) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isInFolder ? Icons.folder_open_outlined : Icons.folder_outlined,
              size: 48,
              color: Colors.grey,
            ),
            const SizedBox(height: 16),
            Text(
              isInFolder
                  ? AppLocalizations.of(context)!.fileManagerEmptyFolder
                  : AppLocalizations.of(context)!.fileManagerNoFiles,
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    final allItems = <dynamic>[for (final f in subFolders) f, ...currentFiles];

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: allItems.length,
      itemBuilder: (context, index) {
        final item = allItems[index];
        if (item is String) {
          // folder name
          return _buildFolderItem(item, grouped[item]?.length ?? 0);
        } else {
          // file record
          return _buildFileItem(item as T);
        }
      },
    );
  }

  /// 固定在顶部的「返回上级」行（列表与网格共用，不随内容滚动）。
  Widget _buildBackItem() {
    final parentFolder = widget.manifestBridge.getParentFolderPath(
      _currentFolder,
    );
    return Card(
      key: const Key('fm_back_item'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _setCurrentFolder(parentFolder),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.arrow_back, size: 20, color: Colors.blue),
              const SizedBox(width: 12),
              Flexible(
                child: ConstrainedText(
                  parentFolder.isEmpty
                      ? AppLocalizations.of(context)!.fileManagerBackRoot
                      : AppLocalizations.of(context)!.fileManagerBackFolder(
                          widget.manifestBridge.getFolderBaseName(parentFolder),
                        ),
                  style: TextStyle(fontSize: 15, color: Colors.blue[700]),
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                ),
              ),
              const SizedBox(width: 8),
              // Keep the full current path available and reveal it when clipped.
              Expanded(
                child: ConstrainedText(
                  _currentFolder,
                  style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                  maxLines: 1,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.clip,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ====================================================================
  // Grid view
  // ====================================================================

  Widget _buildGridView(Map<String, List<T>> grouped) {
    final isInFolder = _currentFolder.isNotEmpty;

    // 使用 widget.folders（来自 provider 的全量合并集）
    final subFolders = _getDirectSubFolders(_currentFolder, widget.folders);
    subFolders.sort((a, b) {
      final nameA = widget.manifestBridge.getFolderBaseName(a);
      final nameB = widget.manifestBridge.getFolderBaseName(b);
      final cmp = compareNatural(nameA, nameB);
      return widget.sortConfig.order == SortOrder.descending ? -cmp : cmp;
    });

    final currentFiles =
        isInFolder ? (grouped[_currentFolder] ?? []) : (grouped[''] ?? []);

    final hasContent = subFolders.isNotEmpty || currentFiles.isNotEmpty;

    if (!hasContent) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isInFolder ? Icons.folder_open_outlined : Icons.folder_outlined,
              size: 48,
              color: Colors.grey,
            ),
            const SizedBox(height: 16),
            Text(
              isInFolder
                  ? AppLocalizations.of(context)!.fileManagerEmptyFolder
                  : AppLocalizations.of(context)!.fileManagerNoFiles,
              style: const TextStyle(fontSize: 16, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    final allItems = <dynamic>[for (final f in subFolders) f, ...currentFiles];

    return LayoutBuilder(
      builder: (context, constraints) {
        const maxCrossAxisExtent = 130.0;
        const spacing = 4.0;
        const padding = 8.0;
        final availableWidth = constraints.maxWidth - padding * 2;
        final columnCount = math.max(
          1,
          (availableWidth / (maxCrossAxisExtent + spacing)).ceil(),
        );
        final tileWidth =
            (availableWidth - spacing * (columnCount - 1)) / columnCount;
        final contentWidth = math.max(0.0, tileWidth - 10);
        final textScaler = MediaQuery.textScalerOf(context);
        final textDirection = Directionality.of(context);
        final locale = Localizations.localeOf(context);
        final defaultTextStyle = DefaultTextStyle.of(context).style;

        double textHeight(
          String text,
          TextStyle style, {
          int? maxLines,
          double? maxWidth,
        }) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: textDirection,
            textScaler: textScaler,
            locale: locale,
            maxLines: maxLines,
            ellipsis: maxLines == null ? null : '…',
          )..layout(maxWidth: maxWidth ?? contentWidth);
          return painter.height;
        }

        var tileHeight = tileWidth;
        for (final folder in subFolders) {
          final folderName = widget.manifestBridge.getFolderBaseName(folder);
          final folderLabelHeight = textHeight(
            folderName,
            defaultTextStyle.merge(
              const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
            ),
            maxLines: 2,
          );
          final fileCount = grouped[folder]?.length ?? 0;
          final countHeight = fileCount > 0
              ? textHeight(
                  '$fileCount',
                  defaultTextStyle.merge(const TextStyle(fontSize: 10)),
                  maxWidth: math.max(0.0, tileWidth - 2),
                )
              : 0.0;
          tileHeight = math.max(
            tileHeight,
            2 + 40 + 4 + folderLabelHeight + countHeight,
          );
        }

        // Keep the file footer and its selection checkbox inside the grid row
        // when the active text scale makes them taller than a square cell.
        final fileLabelHeight = textHeight(
          'file.format',
          defaultTextStyle.merge(const TextStyle(fontSize: 10)),
          maxLines: 1,
        );
        tileHeight =
            math.max(tileHeight, math.max(20.0, fileLabelHeight) + 4 + 2);

        return GridView.builder(
          padding: const EdgeInsets.all(padding),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: maxCrossAxisExtent,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
            mainAxisExtent: tileHeight,
          ),
          itemCount: allItems.length,
          itemBuilder: (context, index) {
            final item = allItems[index];
            if (item is String) {
              return _buildGridFolderItem(item, grouped[item]?.length ?? 0);
            } else {
              return _buildGridFileItem(item as T);
            }
          },
        );
      },
    );
  }

  Widget _buildGridFolderItem(String folderName, int fileCount) {
    final isSelected = _selectedIds.contains(folderName);
    return GestureDetector(
      key: Key('fm_grid_folder_$folderName'),
      onTap: () {
        if (_selectionMode) {
          _toggleFolderSelection(folderName);
        } else {
          _setCurrentFolder(folderName);
        }
      },
      onLongPress: () {
        if (!_selectionMode) {
          _enterSelectionMode(folderName);
        }
      },
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.amber.withValues(alpha: 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Center(
                  child: Icon(
                    Icons.folder_outlined,
                    size: 40,
                    color: Colors.amber,
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ConstrainedText(
                    widget.manifestBridge.getFolderBaseName(folderName),
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (fileCount > 0)
                  Center(
                    child: Text(
                      '$fileCount',
                      style: TextStyle(fontSize: 10, color: Colors.grey[500]),
                    ),
                  ),
              ],
            ),
          ),
          if (_selectionMode)
            Positioned(
              top: 2,
              right: 2,
              child: SizedBox(
                width: 20,
                height: 20,
                child: Checkbox(
                  value: isSelected,
                  onChanged: (_) => _toggleFolderSelection(folderName),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          // 弹出菜单（与列表视图一致），选择模式下隐藏
          if (!_selectionMode)
            Positioned(
              top: 0,
              right: 0,
              child: PopupMenuButton<String>(
                key: Key('fm_grid_folder_popup_$folderName'),
                icon: const Icon(Icons.more_vert, size: 18),
                onSelected: (value) => _onFolderPopupAction(value, folderName),
                itemBuilder: (_) => _buildFolderPopupMenu(),
                padding: EdgeInsets.zero,
                iconSize: 18,
                // 网格单元较小（约 114-130dp），收窄点击区域，
                // 避免 48dp 的默认按钮遮挡单元格内容
                style: IconButton.styleFrom(
                  minimumSize: const Size(36, 36),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGridFileItem(T file) {
    final isSelected = _selectedIds.contains(file.id);
    final hasThumbnailBuilder = widget.config.fileThumbnailBuilder != null;
    return GestureDetector(
      key: Key('fm_grid_file_${file.id}'),
      onTap: () {
        if (_selectionMode) {
          _toggleSelection(file.id);
        } else {
          widget.config.onFileTap(file);
        }
      },
      onLongPress: () {
        if (!_selectionMode) {
          _enterSelectionMode(file.id);
          widget.config.onLongPress?.call(file);
        }
      },
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey[300]!),
            ),
            child: Column(
              children: [
                // Thumbnail area
                Expanded(
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(15),
                    ),
                    child: hasThumbnailBuilder
                        ? _putThumbnailCache(
                            file.id,
                            () =>
                                widget.config.fileThumbnailBuilder!.call(file),
                          )
                        : widget.config.fileIconBuilder(file),
                  ),
                ),
                // Name + checkbox
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(15),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ConstrainedText(
                          '${file.name}.${file.format}',
                          style: const TextStyle(fontSize: 10),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_selectionMode)
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Checkbox(
                            value: isSelected,
                            onChanged: (_) => _toggleSelection(file.id),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // 弹出菜单（与列表视图一致），选择模式下隐藏
          if (!_selectionMode)
            Positioned(
              top: 0,
              right: 0,
              child: PopupMenuButton<String>(
                key: Key('fm_grid_file_popup_${file.id}'),
                icon: const Icon(Icons.more_vert, size: 18),
                onSelected: widget.publishedId == null
                    ? (value) => _onFilePopupAction(value, file)
                    : null,
                itemBuilder: (_) => _buildFilePopupMenu(file),
                padding: EdgeInsets.zero,
                iconSize: 18,
                // 网格单元较小（约 114-130dp），收窄点击区域，
                // 避免 48dp 的默认按钮遮挡单元格内容
                style: IconButton.styleFrom(
                  minimumSize: const Size(36, 36),
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ====================================================================
  // Folder item
  // ====================================================================

  Widget _buildFolderItem(String folderName, int fileCount) {
    final isSelected = _selectedIds.contains(folderName);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Card(
        key: Key('fm_folder_$folderName'),
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        child: InkWell(
          onTap: () {
            if (_selectionMode) {
              _toggleFolderSelection(folderName);
            } else {
              _setCurrentFolder(folderName);
            }
          },
          onLongPress: () {
            if (!_selectionMode) {
              _enterSelectionMode(folderName);
            }
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: [
                if (_selectionMode)
                  Checkbox(
                    value: isSelected,
                    onChanged: (_) => _toggleFolderSelection(folderName),
                  ),
                // Folder icon
                Container(
                  width: 44,
                  height: 44,
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.folder_outlined,
                      size: 22,
                      color: Colors.amber,
                    ),
                  ),
                ),
                // Folder info
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedText(
                        widget.manifestBridge.getFolderBaseName(folderName),
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          fontSize: 15,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _folderDetailText(folderName, fileCount),
                        style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                      ),
                    ],
                  ),
                ),
                // Popup menu
                if (!_selectionMode)
                  PopupMenuButton<String>(
                    key: Key('fm_folder_popup_$folderName'),
                    icon: const Icon(Icons.more_vert, size: 20),
                    onSelected: (value) =>
                        _onFolderPopupAction(value, folderName),
                    itemBuilder: (_) => _buildFolderPopupMenu(),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 文件夹弹出菜单项（列表与网格视图共用）
  List<PopupMenuEntry<String>> _buildFolderPopupMenu() {
    return [
      PopupMenuItem(
        value: 'multiSelect',
        child: ListTile(
          key: Key('fm_folder_menu_multi_select'),
          leading: Icon(Icons.checklist, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerMultiSelect),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'open',
        child: ListTile(
          key: Key('fm_folder_menu_open'),
          leading: Icon(Icons.folder_open, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerOpen),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'rename',
        child: ListTile(
          key: Key('fm_folder_menu_rename'),
          leading: Icon(Icons.edit, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerRename),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'move',
        child: ListTile(
          key: Key('fm_folder_menu_move'),
          leading: Icon(Icons.drive_file_move, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerMove),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'copy',
        child: ListTile(
          key: Key('fm_folder_menu_copy'),
          leading: Icon(Icons.copy, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerCopy),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'export',
        child: ListTile(
          key: Key('fm_folder_menu_export'),
          leading: Icon(Icons.file_download_outlined, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerExport),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuDivider(),
      PopupMenuItem(
        value: 'delete',
        child: ListTile(
          key: Key('fm_folder_menu_delete'),
          leading: Icon(Icons.delete, size: 20, color: Colors.red),
          title: Text(
            AppLocalizations.of(context)!.fileManagerDelete,
            style: TextStyle(color: Colors.red),
          ),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ];
  }

  /// 文件夹弹出菜单动作（列表与网格视图共用）
  void _onFolderPopupAction(String value, String folderName) {
    switch (value) {
      case 'multiSelect':
        _toggleFolderSelection(folderName);
        if (!_selectionMode) {
          setState(() => _selectionMode = true);
        }
      case 'open':
        _setCurrentFolder(folderName);
      case 'rename':
        _renameFolder(folderName);
      case 'move':
        _moveFolder(folderName);
      case 'copy':
        _copyFolder(folderName);
      case 'delete':
        _deleteFolder(folderName);
      case 'export':
        _exportItem(folderName, folder: true);
    }
  }

  String _folderDetailText(String folderName, int fileCount) {
    // 使用 widget.folders（全量合并集）而非 getChildFolderPaths（只读 _folderCache）
    final subFolderCount = _getDirectSubFolders(
      folderName,
      widget.folders,
    ).length;
    if (subFolderCount > 0 && fileCount > 0) {
      return AppLocalizations.of(context)!
          .fileManagerFolderAndFilesCount(fileCount, subFolderCount);
    } else if (subFolderCount > 0) {
      return AppLocalizations.of(context)!
          .fileManagerSubfoldersCount(subFolderCount);
    } else if (fileCount > 0) {
      return AppLocalizations.of(context)!.fileManagerFilesCount(fileCount);
    } else {
      return AppLocalizations.of(context)!.fileManagerEmptyFolderLabel;
    }
  }

  // ====================================================================
  // File item
  // ====================================================================

  Widget _buildFileItem(T file) {
    final isSelected = _selectedIds.contains(file.id);
    final fileSizeStr = formatFileSize(file.size);
    final dateStr = formatDate(file.createdAt, AppLocalizations.of(context)!);
    final hasThumbnailBuilder = widget.config.fileThumbnailBuilder != null;

    return Card(
      key: Key('fm_file_${file.id}'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          if (_selectionMode) {
            _toggleSelection(file.id);
          } else {
            widget.config.onFileTap(file);
          }
        },
        onLongPress: () {
          if (!_selectionMode) {
            _enterSelectionMode(file.id);
            widget.config.onLongPress?.call(file);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              if (_selectionMode)
                Checkbox(
                  value: isSelected,
                  onChanged: (_) => _toggleSelection(file.id),
                ),
              // File icon / thumbnail (cached)
              if (!hasThumbnailBuilder && widget.config.allowFileIconExpansion)
                widget.config.fileIconBuilder(file)
              else
                Container(
                  width: 44,
                  height: 44,
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: hasThumbnailBuilder
                        ? null
                        : Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  clipBehavior:
                      hasThumbnailBuilder ? Clip.antiAlias : Clip.none,
                  child: hasThumbnailBuilder
                      ? _putThumbnailCache(
                          file.id,
                          () => widget.config.fileThumbnailBuilder!.call(file),
                        )
                      : widget.config.fileIconBuilder(file),
                ),
              // File info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConstrainedText(
                      '${file.name}.${file.format}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        // Only show folder path when different from current browsing folder
                        if (file.folder.isNotEmpty &&
                            file.folder != _currentFolder) ...[
                          Icon(Icons.folder, size: 12, color: Colors.grey[400]),
                          const SizedBox(width: 3),
                          Flexible(
                            child: ConstrainedText(
                              file.folder,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[400],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.clip,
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
                        ],
                        Flexible(
                          child: ConstrainedText(
                            dateStr,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.clip,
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
                            fileSizeStr,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[600],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Popup menu
              if (!_selectionMode)
                PopupMenuButton<String>(
                  key: Key('fm_file_popup_${file.id}'),
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: widget.publishedId == null
                      ? (value) => _onFilePopupAction(value, file)
                      : null,
                  itemBuilder: (_) => _buildFilePopupMenu(file),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<PopupMenuEntry<String>> _buildFilePopupMenu(T file) {
    final items = <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'multiSelect',
        child: ListTile(
          key: Key('fm_file_menu_multi_select'),
          leading: Icon(Icons.checklist, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerMultiSelect),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'open',
        child: ListTile(
          key: Key('fm_file_menu_open'),
          leading: Icon(Icons.open_in_new, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerOpen),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'rename',
        child: ListTile(
          key: Key('fm_file_menu_rename'),
          leading: Icon(Icons.edit, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerRename),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'move',
        child: ListTile(
          key: Key('fm_file_menu_move'),
          leading: Icon(Icons.drive_file_move, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerMove),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'copy',
        child: ListTile(
          key: Key('fm_file_menu_copy'),
          leading: Icon(Icons.copy, size: 20),
          title: Text(AppLocalizations.of(context)!.fileManagerCopy),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: ListTile(
          key: Key('fm_file_menu_delete'),
          leading: Icon(Icons.delete, size: 20, color: Colors.red),
          title: Text(
            AppLocalizations.of(context)!.fileManagerDelete,
            style: TextStyle(color: Colors.red),
          ),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ];

    // Insert extra items from config before delete
    final extraItems = widget.config.extraPopupMenuItems(file);
    if (extraItems.isNotEmpty) {
      items.insertAll(items.length - 1, extraItems);
    }
    items.insert(items.length - 1, const PopupMenuDivider());

    if (widget.publishedId != null) {
      // An overwrite may dispose the button while its menu is open.
      // Dispatch from the menu route itself using the current record.
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        if (item is! PopupMenuItem<String> || item.value == null) continue;
        items[i] = PopupMenuItem<String>(
          value: item.value,
          enabled: item.enabled,
          onTap: () {
            item.onTap?.call();
            if (!mounted) return;
            final id = _visibleFileId(file.id);
            for (final current in widget.sortedRecords) {
              if (current.id == id) {
                _onFilePopupAction(item.value!, current);
                return;
              }
            }
          },
          child: item.child,
        );
      }
    }
    return items;
  }

  void _onFilePopupAction(String value, T file) {
    switch (value) {
      case 'multiSelect':
        _enterSelectionMode(file.id);
      case 'open':
        widget.config.onFileTap(file);
      case 'rename':
        _renameFile(file.id, file.name, file.format);
      case 'move':
        _moveFile(file.id);
      case 'copy':
        _copyFile(file.id);
      case 'export':
        _exportItem(file.id, folder: false);
      case 'delete':
        _deleteFile(file.id);
      default:
        widget.config.onExtraMenuAction?.call(file, value);
        break;
    }
  }

  // ====================================================================
  // File operations
  // ====================================================================

  Future<void> _renameFile(
    String fileId,
    String currentName,
    String format,
  ) async {
    final generation = _selectionGeneration;
    final writes = widget.waitForWrites?.call([fileId], const []);
    _renameController.text = currentName;

    // 文本类型文件（格式在可切换列表中）在重命名时显示格式下拉框，
    // 与创建页一致，仅限那几种格式之间切换。页面未提供
    // onRenameFileWithFormat 时不显示（否则格式变更会被静默丢弃）
    final formatOptions = widget.config.renameFormatOptions;
    final showFormatDropdown = formatOptions != null &&
        formatOptions.contains(format) &&
        widget.onRenameFileWithFormat != null;

    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => _RenameFileDialog(
        controller: _renameController,
        showFormatDropdown: showFormatDropdown,
        initialFormat: format,
        formatOptions: formatOptions ?? const [],
      ),
    );
    // 无论成功与否都清理输入，避免残留到下次打开对话框
    _renameController.clear();

    if (result == null) return;
    if (writes != null && !await writes) return;
    if (!mounted || generation != _selectionGeneration) return;
    fileId = _visibleFileId(fileId);
    final published =
        widget.sortedRecords.where((r) => r.id == fileId).firstOrNull;
    final rawName = result.$1.trim();
    final newFormat =
        showFormatDropdown ? result.$2 : published?.format ?? format;
    // 名称与格式都未修改时视为无操作。
    // 注意：存储名可能以 .$format 结尾（如导入 report.txt.txt 时
    // 存储名为 report.txt），此时必须在剥离扩展名之前判断，
    // 否则「确认未修改」会被误判为真正的重命名
    if (rawName == currentName && (!showFormatDropdown || newFormat == format))
      return;
    var newName = rawName;
    // 用户输入了带扩展名的名称（如把 report.txt 改成 report.md 时
    // 显示名会变成 report.md.txt）→ 剥离与当前格式重复的扩展名；
    // 同时剥离与下拉框新选的格式重复的扩展名（输入 report.md 并选
    // 择 md 时显示名不应变成 report.md.md）。
    // 仅在名称确实被修改时剥离：存储名本身以 .$format 结尾（导入
    // 场景）且只切换格式时，名称中的 .txt 是名字的一部分，不能剥掉
    if (rawName != currentName) {
      if (newName.endsWith('.$format')) {
        newName = newName.substring(0, newName.length - format.length - 1);
      }
      if (newFormat != format && newName.endsWith('.$newFormat')) {
        newName = newName.substring(0, newName.length - newFormat.length - 1);
      }
    }
    // 输入完整显示名（含扩展名）且剥离后与原名相同 → 无操作
    if (newName == currentName && (!showFormatDropdown || newFormat == format))
      return;

    // 文件名校验：拒绝空名/超长/路径分隔符与 Windows 非法字符，
    // 否则非法文件名会在导出时引发路径错误
    final nameError = widget.manifestBridge.validateFileName(newName);
    if (nameError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(nameError),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    // Conflict check：显示名是 name.format，因此同文件夹下
    // 名称与格式都相同才算冲突（同名不同格式可共存，如 report.txt 与
    // report.md）。重命名时通过下拉框切换格式的场景尤其依赖此判断。
    final conflict = widget.sortedRecords.any(
      (r) =>
          r.name == newName &&
          r.format == newFormat &&
          r.folder == _currentFolder &&
          r.id != fileId,
    );
    if (conflict) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!
                .fileManagerFileExists(newFormat, newName),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    try {
      final onRenameWithFormat = widget.onRenameFileWithFormat;
      if (showFormatDropdown && onRenameWithFormat != null) {
        await onRenameWithFormat(fileId, newName, newFormat);
      } else {
        await widget.onRenameFile(fileId, newName);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .fileManagerRenameFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }
  }

  Future<void> _moveFile(String fileId) async {
    final generation = _selectionGeneration;
    final writes = widget.waitForWrites?.call([fileId], const []);
    final (selectedFolder, _) = await _showFolderPickerDialog(
      widget.folders,
      title: AppLocalizations.of(context)!.fileManagerChooseTargetFolder,
    );
    if (selectedFolder != null) {
      if (writes != null && !await writes) return;
      if (!mounted || generation != _selectionGeneration) return;
      fileId = _visibleFileId(fileId);
      final source = widget.sortedRecords.where((r) => r.id == fileId);
      // 目标为文件当前所在文件夹 → 无操作，提示用户
      if (source.isNotEmpty && source.first.folder == selectedFolder) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.fileManagerAlreadyAtDestination,
              ),
              duration: Duration(seconds: 2),
            ),
          );
        }
        if (mounted) setState(() {});
        return;
      }
      // 目标文件夹已存在同名文件 → 拒绝移动，避免产生
      // 无法通过重命名解决的永久重复记录
      if (source.isNotEmpty &&
          widget.sortedRecords.any(
            (r) =>
                r.id != fileId &&
                r.folder == selectedFolder &&
                r.name == source.first.name &&
                r.format == source.first.format,
          )) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.fileManagerMoveNameConflict,
              ),
              duration: Duration(seconds: 2),
            ),
          );
        }
        if (mounted) setState(() {});
        return;
      }
      try {
        await widget.onMoveFile(fileId, selectedFolder);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerMoveFailed(e.toString()),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        if (mounted) setState(() {});
        return;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _copyFile(String fileId) async {
    final generation = _selectionGeneration;
    final writes = widget.waitForWrites?.call([fileId], const []);
    final (selectedFolder, _) = await _showFolderPickerDialog(
      widget.folders,
      title: AppLocalizations.of(context)!.fileManagerChooseCopyDestination,
    );
    if (selectedFolder == null) {
      if (mounted) setState(() {});
      return;
    }
    if (writes != null && !await writes) return;
    if (!mounted || generation != _selectionGeneration) return;
    try {
      await widget.onCopyFile(fileId, selectedFolder);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerCopyFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      if (mounted) setState(() {});
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _deleteFile(String fileId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('fm_delete_file_dialog'),
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerDeleteConfirmTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!.fileManagerDeleteFileConfirm,
        ),
        actions: [
          TextButton(
            key: const Key('fm_delete_cancel_btn'),
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            key: const Key('fm_delete_confirm_btn'),
            onPressed: () => Navigator.pop(ctx, true),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerDelete,
              style: TextStyle(color: Colors.red),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (!mounted) return;
      try {
        await widget.onDeleteFile(fileId);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerDeleteFailed(e.toString()),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return;
      }
    }
  }

  // The save can finish just before the refreshed listing arrives. Match
  // the id that is actually visible when filtering or validating a selection.
  String _visibleFileId(String id) {
    final published = widget.publishedId?.call(id);
    if (published == null || published == id) return id;
    return widget.sortedRecords.any((record) => record.id == published)
        ? published
        : id;
  }

  List<String> _fileIdsExcludingFolderFiles(
    List<String> fileIds,
    List<String> folderNames,
  ) {
    final current = widget.publishedId == null
        ? fileIds
        : fileIds.map(_visibleFileId).toSet();
    return current.where((id) {
      final matches = widget.sortedRecords.where((r) => r.id == id);
      if (matches.isEmpty) return true;
      final file = matches.first;
      return !folderNames.any(
        (fn) => file.folder == fn || file.folder.startsWith('$fn/'),
      );
    }).toList();
  }

  /// 从批量操作列表中移除“包含在其他已选文件夹内”的文件夹。
  /// 避免同一子树被重复移动/复制/删除（例如同时选中 a 和 a/b 时
  /// 只处理 a，a/b 随 a 一并处理）。
  List<String> _topLevelFolders(List<String> folderNames) {
    return folderNames
        .where(
          (name) => !folderNames.any(
            (other) => other != name && name.startsWith('$other/'),
          ),
        )
        .toList();
  }

  /// 校验批量移动/复制后各文件夹的新路径：
  /// - 目标位置位于源文件夹自身或其子树内（如内嵌面板中新建了同名文件夹）
  /// - 目标位置（或其下）已存在同名文件夹（会造成静默合并/重复复制）
  /// - 所选文件夹之间同名冲突（如 a/x 与 b/x 同时移入 t）
  /// - 原地不动（新路径 == 源路径）
  /// 命中任一情况时提示用户并返回 false。
  /// [liveFolders] 是文件夹选择面板会话结束时的实时集合
  /// （包含面板内新建的文件夹），[widget.folders] 可能已过期。
  bool _validateFolderTargets(
    List<String> folderNames,
    String targetFolder,
    Set<String> liveFolders,
  ) {
    final seen = <String>{};
    for (final name in folderNames) {
      final base = widget.manifestBridge.getFolderBaseName(name);
      final newPath = targetFolder.isEmpty ? base : '$targetFolder/$base';
      final invalid = newPath == name ||
          targetFolder == name ||
          targetFolder.startsWith('$name/') ||
          liveFolders.any((f) => f == newPath || f.startsWith('$newPath/')) ||
          !seen.add(newPath);
      if (invalid) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                newPath == name
                    ? AppLocalizations.of(context)!
                        .fileManagerFolderAlreadyThere
                    : AppLocalizations.of(context)!.fileManagerFolderConflict,
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return false;
      }
    }
    return true;
  }

  Future<void> _deleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final generation = _selectionGeneration;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('fm_delete_selected_dialog'),
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerBatchDeleteTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!
              .fileManagerDeleteSelectedConfirm(_selectedIds.length),
        ),
        actions: [
          TextButton(
            key: const Key('fm_batch_delete_cancel_btn'),
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            key: const Key('fm_batch_delete_confirm_btn'),
            onPressed: () => Navigator.pop(ctx, true),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerDelete,
              style: TextStyle(color: Colors.red),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (!mounted) return;
      final fileIds = <String>[];
      final folderNames = <String>[];
      for (final id in _selectedIds) {
        if (widget.folders.contains(id)) {
          folderNames.add(id);
        } else {
          fileIds.add(id);
        }
      }
      // 只处理顶层已选文件夹，避免子树被重复删除
      final topLevelFolders = _topLevelFolders(folderNames);
      final adjustedFileIds = _fileIdsExcludingFolderFiles(
        fileIds,
        topLevelFolders,
      );
      try {
        // Gallery file deletion can wait for a render. Remove the confirmed
        // folders before that wait so new arrivals are not swept up later.
        final foldersFirst = widget.waitForWrites != null;
        if (foldersFirst && topLevelFolders.isNotEmpty) {
          await widget.onDeleteFolders(topLevelFolders);
        }
        if (adjustedFileIds.isNotEmpty) {
          await widget.onDeleteFiles(adjustedFileIds);
        }
        if (!foldersFirst && topLevelFolders.isNotEmpty) {
          await widget.onDeleteFolders(topLevelFolders);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerBatchDeleteFailed(e.toString()),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return;
      }
      if (_selectionGeneration == generation) _exitSelectionMode();
    }
  }

  Future<void> _exportSelected() async {
    if (_exportRequest != null || _selectedIds.isEmpty || !mounted) return;
    final request = _exportRequest = Object();
    try {
      await _exportSelection(request);
    } finally {
      if (_exportRequest == request) _exportRequest = null;
    }
  }

  Future<void> _exportSelection(Object request) async {
    // Separate files and folders
    final fileIds = <String>[];
    final folderNames = <String>[];
    for (final id in _selectedIds) {
      if (widget.folders.contains(id)) {
        folderNames.add(id);
      } else {
        fileIds.add(id);
      }
    }
    // 只导出顶层已选文件夹（其子文件夹内容由递归导出覆盖）
    final topLevelFolders = _topLevelFolders(folderNames);
    final writes = widget.waitForWrites?.call(fileIds, topLevelFolders);
    if (writes != null && !await writes) return;
    if (!mounted || _exportRequest != request) return;
    final adjustedFileIds = _fileIdsExcludingFolderFiles(
      fileIds,
      topLevelFolders,
    );

    if (!kIsWeb && adjustedFileIds.isNotEmpty && topLevelFolders.isNotEmpty) {
      final selectedFiles = widget.sortedRecords
          .where((record) => adjustedFileIds.contains(record.id))
          .toList();
      final filePaths = <String>[];
      for (final file in selectedFiles) {
        filePaths.add(
          await widget.userVisibleExportPathBuilder?.call(file) ??
              (file.folder.isEmpty
                  ? '${file.name}.${file.format}'
                  : '${file.folder}/${file.name}.${file.format}'),
        );
      }
      try {
        validateUserVisibleExportPaths(
          files: filePaths,
          folders: topLevelFolders,
        );
      } on StateError {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerExportConflict,
            ),
          ),
        );
        return;
      }
    }

    // 第一次导出选择的目录会传递给后续导出，
    // 避免混合选择（文件+文件夹）时弹出两次目录选择
    String? chosenDir;

    if (!mounted || _exportRequest != request) return;
    // Export files
    if (adjustedFileIds.isNotEmpty &&
        (widget.onExportFilesWithFolders != null ||
            widget.onExportFiles != null)) {
      chosenDir = widget.onExportFilesWithFolders != null
          ? await widget.onExportFilesWithFolders!(
              adjustedFileIds,
              '',
              topLevelFolders,
            )
          : await widget.onExportFiles!(adjustedFileIds, '');
      if (chosenDir == null || !mounted || _exportRequest != request) return;
    }

    // Export folders — prefer the batch callback, fall back to per-folder
    if (topLevelFolders.isNotEmpty && widget.onExportFolders != null) {
      final foldersDir = await widget.onExportFolders!(
        topLevelFolders,
        chosenDir ?? '',
      );
      chosenDir = chosenDir ?? foldersDir;
    } else {
      for (final name in topLevelFolders) {
        if (widget.onExportFolder != null) {
          final folderDir = await widget.onExportFolder!(name);
          chosenDir = chosenDir ?? folderDir;
        }
      }
    }

    // 仅在确实导出过内容时退出选择模式；取消目录选择时保留选择
    if (chosenDir != null && _exportRequest == request) {
      _exitSelectionMode();
    }
    if (mounted) setState(() {});
  }

  final _exportingItems = <(int, bool, String)>{};

  Future<void> _exportItem(String id, {required bool folder}) async {
    final generation = _selectionGeneration;
    final target = (generation, folder, id);
    if (!_exportingItems.add(target)) return;
    try {
      final writes = widget.waitForWrites
          ?.call(folder ? const [] : [id], folder ? [id] : const []);
      if (writes != null && !await writes) return;
      if (!mounted || generation != _selectionGeneration) return;
      if (folder) {
        await widget.onExportFolder?.call(id);
      } else {
        await widget.onExportFile(id);
      }
    } finally {
      _exportingItems.remove(target);
    }
  }

  Future<void> _moveSelected() async {
    if (_selectedIds.isEmpty) return;

    final generation = _selectionGeneration;
    final fileIds = <String>[];
    final folderNames = <String>[];
    for (final id in _selectedIds) {
      if (widget.folders.contains(id)) {
        folderNames.add(id);
      } else {
        fileIds.add(id);
      }
    }
    // 只处理顶层已选文件夹，避免子树被重复移动
    final topLevelFolders = _topLevelFolders(folderNames);

    // 排除已选文件夹及其后代，防止把文件夹移入自身/子文件夹造成循环
    final excluded = <String>{};
    for (final name in topLevelFolders) {
      excluded.add(name);
      excluded.addAll(
        widget.manifestBridge.getAllDescendantFolderPaths(name, widget.folders),
      );
    }
    final targetFolders =
        widget.folders.where((f) => !excluded.contains(f)).toSet();

    final writes = widget.waitForWrites?.call(fileIds, topLevelFolders);
    final (selectedFolder, liveFolders) = await _showFolderPickerDialog(
      targetFolders,
      title: AppLocalizations.of(context)!.fileManagerChooseTargetFolder,
    );

    if (selectedFolder != null) {
      if (writes != null && !await writes) return;
      if (!mounted || _selectionGeneration != generation) return;
      // 同名冲突或原地不动时取消整批操作
      if (!_validateFolderTargets(
        topLevelFolders,
        selectedFolder,
        liveFolders,
      )) {
        return;
      }
      final adjustedFileIds = _fileIdsExcludingFolderFiles(
        fileIds,
        topLevelFolders,
      );
      // 部分文件已位于目标文件夹 → 无操作，提示用户
      final alreadyThere = adjustedFileIds.any((id) {
        final matches = widget.sortedRecords.where((r) => r.id == id);
        return matches.isNotEmpty && matches.first.folder == selectedFolder;
      });
      if (alreadyThere) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.fileManagerSelectedAlreadyThere,
              ),
              duration: Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      // 目标文件夹已存在同名同格式文件、或批内两个被移动文件同名同格式
      // （选择模式支持跨文件夹选择，不同文件夹允许同名文件）→ 拒绝，
      // 避免产生无法通过重命名解决的永久重复记录
      final movedNames = <(String, String)>{};
      final nameConflict = adjustedFileIds.any((id) {
        final matches = widget.sortedRecords.where((r) => r.id == id);
        if (matches.isEmpty) return false;
        final record = matches.first;
        final identity = (record.name, record.format);
        if (!movedNames.add(identity)) return true; // 批内同名同格式冲突
        return widget.sortedRecords.any(
          (r) =>
              r.id != id &&
              r.folder == selectedFolder &&
              r.name == record.name &&
              r.format == record.format,
        );
      });
      if (nameConflict) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.fileManagerMoveNameConflict,
              ),
              duration: Duration(seconds: 3),
            ),
          );
        }
        return;
      }
      // 先移动文件夹再移动文件：文件夹操作被拒绝/失败时
      // 文件尚未移动，避免出现部分执行
      try {
        if (topLevelFolders.isNotEmpty) {
          await widget.onMoveFolders(topLevelFolders, selectedFolder);
        }
        if (adjustedFileIds.isNotEmpty) {
          await widget.onMoveFiles(adjustedFileIds, selectedFolder);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerBatchMoveFailed(e.toString()),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return;
      }
      if (_selectionGeneration == generation) _exitSelectionMode();
    }
    if (mounted) setState(() {});
  }

  Future<void> _copySelected() async {
    if (_selectedIds.isEmpty) return;

    final generation = _selectionGeneration;
    final fileIds = <String>[];
    final folderNames = <String>[];
    for (final id in _selectedIds) {
      if (widget.folders.contains(id)) {
        folderNames.add(id);
      } else {
        fileIds.add(id);
      }
    }
    // 只处理顶层已选文件夹，避免子树被重复复制
    final topLevelFolders = _topLevelFolders(folderNames);

    // 排除已选文件夹及其后代，防止把文件夹复制到自身/子文件夹中
    final excluded = <String>{};
    for (final name in topLevelFolders) {
      excluded.add(name);
      excluded.addAll(
        widget.manifestBridge.getAllDescendantFolderPaths(name, widget.folders),
      );
    }
    final targetFolders =
        widget.folders.where((f) => !excluded.contains(f)).toSet();

    final writes = widget.waitForWrites?.call(fileIds, topLevelFolders);
    final (selectedFolder, liveFolders) = await _showFolderPickerDialog(
      targetFolders,
      title: AppLocalizations.of(context)!.fileManagerChooseTargetFolder,
    );

    if (selectedFolder == null) {
      if (mounted) setState(() {});
      return;
    }
    if (writes != null && !await writes) return;
    if (!mounted || _selectionGeneration != generation) return;

    // 同名冲突或原地不动时取消整批操作
    if (!_validateFolderTargets(topLevelFolders, selectedFolder, liveFolders)) {
      return;
    }
    final adjustedFileIds = _fileIdsExcludingFolderFiles(
      fileIds,
      topLevelFolders,
    );
    // 批内两个被复制文件同名同格式（选择模式支持跨文件夹选择，
    // 不同文件夹允许同名文件）时，各页面的 _副本 去重基于
    // 快照并发计算，会生成同名副本 → 拒绝整批复制
    final copiedNames = <(String, String)>{};
    final nameConflict = adjustedFileIds.any((id) {
      final matches = widget.sortedRecords.where((r) => r.id == id);
      if (matches.isEmpty) return false;
      final record = matches.first;
      return !copiedNames.add((record.name, record.format));
    });
    if (nameConflict) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerCopyConflict,
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    // 先复制文件夹再复制文件。文件夹逐个顺序复制：
    // 失败时中止，避免文件夹失败后文件仍被复制（已完成的文件夹保留）
    try {
      for (final name in topLevelFolders) {
        await widget.onCopyFolder(name, selectedFolder);
      }
      await Future.wait(
        adjustedFileIds.map((id) => widget.onCopyFile(id, selectedFolder)),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .fileManagerBatchCopyFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    if (_selectionGeneration == generation) _exitSelectionMode();
    if (mounted) setState(() {});
  }

  Future<void> _renameSelected() async {
    if (_selectedIds.isEmpty || _batchRenameActive) return;

    final fileIds = <String>[];
    final folderNames = <String>[];
    for (final id in _selectedIds) {
      if (widget.folders.contains(id)) {
        folderNames.add(id);
      } else {
        fileIds.add(id);
      }
    }
    final generation = _selectionGeneration;
    if (_pendingRenameGeneration == generation) return;
    final writes = widget.waitForWrites?.call(fileIds, folderNames);
    if (writes != null) {
      _pendingRenameGeneration = generation;
      try {
        if (!await writes ||
            !mounted ||
            generation != _selectionGeneration ||
            ModalRoute.of(context)?.isCurrent != true) return;
      } finally {
        if (_pendingRenameGeneration == generation)
          _pendingRenameGeneration = null;
      }
    }
    final currentIds = fileIds.map(_visibleFileId).toSet();
    final selectedFiles =
        widget.sortedRecords.where((r) => currentIds.contains(r.id)).toList();
    if (selectedFiles.length != currentIds.length ||
        !widget.folders.containsAll(folderNames)) return;

    final plan = await showBatchRenameDialog<T>(
      context: context,
      selectedFiles: selectedFiles,
      selectedFolders: folderNames,
      allRecords: widget.sortedRecords,
      allFolders: widget.folders,
      bridge: widget.manifestBridge,
      initialSort: widget.sortConfig,
    );
    if (plan == null || !mounted) return;
    await _applyBatchRenamePlan(plan);
  }

  Future<BatchRenameSnapshot> _renameSnapshot() async {
    final closedError = AppLocalizations.of(context)!.fileManagerClosedError;
    // A folder callback can throw after persisting some moves but before
    // publishing provider state. Reload storage, then wait for the rebuilt view.
    widget.invalidateRenameCache?.call();
    await widget.onRefresh();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) throw StateError(closedError);
    return BatchRenameSnapshot([
      for (final r in widget.sortedRecords)
        BatchRenameItem(
          id: r.id,
          isFolder: false,
          name: r.name,
          format: r.format,
          folder: r.folder,
          createdAt: r.createdAt,
          modifiedAt: r.modifiedAt,
          size: r.size,
        ),
    ], widget.folders);
  }

  Future<void> _applyBatchRenamePlan(BatchRenamePlan? plan) async {
    if (_batchRenameActive) return;
    setState(() => _batchRenameActive = true);
    try {
      await widget.onRefresh();
      if (!mounted) return;
      final result = await showBatchRenameRunDialog(
        context: context,
        plan: plan,
        history: plan == null ? _lastBatchRename : null,
        bridge: widget.manifestBridge,
        readSnapshot: _renameSnapshot,
        renameFile: widget.onRenameFile,
        renameFolder: widget.onRenameFolder,
        onChangesApplied: _followBatchRenameFolders,
      );
      if (!mounted) return;
      setState(() => _lastBatchRename = result);
      _exitSelectionMode();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .fileManagerBatchRenameFailed(e.toString()),
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _batchRenameActive = false);
    }
  }

  void _followBatchRenameFolders(List<BatchRenameChange> changes) {
    if (!mounted) return;
    var folder = _currentFolder;
    for (final change in changes) {
      if (!change.forward.isFolder) continue;
      final source = change.sourcePath;
      if (folder == source || folder.startsWith('$source/')) {
        folder = '${change.targetPath}${folder.substring(source.length)}';
      }
    }
    if (folder != _currentFolder) _setCurrentFolder(folder);
  }

  // ====================================================================
  // Folder operations
  // ====================================================================

  Future<void> _createFolder() async {
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('fm_create_folder_dialog'),
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerCreateFolder,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Semantics(
          hint: AppLocalizations.of(context)!.fileManagerFolderNameHint,
          child: TextField(
            key: const Key('fm_create_folder_input'),
            controller: _folderNameController,
            statesController: _folderNameHintStates,
            decoration: InputDecoration(
              hint: ExcludeSemantics(
                child: ConstrainedInputHint(
                  AppLocalizations.of(context)!.fileManagerFolderNameHint,
                  statesController: _folderNameHintStates,
                ),
              ),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('fm_create_folder_cancel_btn'),
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ElevatedButton(
            key: const Key('fm_create_folder_confirm_btn'),
            onPressed: () {
              // 总是弹出对话框：名称校验在关闭后进行（SnackBar 提示），
              // 避免按钮无响应让用户困惑（含空名称）
              Navigator.pop(ctx, _folderNameController.text.trim());
            },
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCreate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    // 无论成功与否都清空输入，避免上次的文本残留到下次打开对话框
    _folderNameController.clear();

    if (result != null) {
      // 空名称（含纯空白）由 validateFolderName 统一提示
      final error = widget.manifestBridge.validateFolderName(result);
      if (error != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(error),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      // Prepend the current folder path to create subfolder hierarchy
      final fullPath =
          _currentFolder.isEmpty ? result : '$_currentFolder/$result';
      // 重名检查：与内嵌文件夹选择面板行为保持一致
      if (widget.folders.contains(fullPath)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.fileManagerFolderExists,
              ),
              duration: Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      try {
        await widget.onCreateFolder(fullPath);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerCreateFolderFailed(e.toString()),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      // If we're at root, navigate into the newly created folder
      if (!mounted) return;
      if (_currentFolder.isEmpty) {
        _setCurrentFolder(result);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerFolderCreated(result),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _renameFolder(String folderName) async {
    final generation = _selectionGeneration;
    final writes = widget.waitForWrites?.call(const [], [folderName]);
    // 预填基础名而不是完整路径，避免用户手动删除路径前缀
    _renameController.text = widget.manifestBridge.getFolderBaseName(
      folderName,
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('fm_rename_folder_dialog'),
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerRenameFolderTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Semantics(
          hint: AppLocalizations.of(context)!.fileManagerNewNameHint,
          child: TextField(
            key: const Key('fm_rename_folder_input'),
            controller: _renameController,
            statesController: _renameHintStates,
            decoration: InputDecoration(
              hint: ExcludeSemantics(
                child: ConstrainedInputHint(
                  AppLocalizations.of(context)!.fileManagerNewNameHint,
                  statesController: _renameHintStates,
                ),
              ),
              border: OutlineInputBorder(),
            ),
            autofocus: true,
          ),
        ),
        actions: [
          TextButton(
            key: const Key('fm_rename_folder_cancel_btn'),
            onPressed: () => Navigator.pop(ctx),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          ElevatedButton(
            key: const Key('fm_rename_folder_confirm_btn'),
            onPressed: () {
              // 总是弹出对话框：名称校验在关闭后进行（SnackBar 提示），
              // 避免按钮无响应让用户困惑（含空名称）
              Navigator.pop(ctx, _renameController.text.trim());
            },
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerRename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    _renameController.clear();

    // 与预填的基础名比较（或用户直接输入了完整旧路径）：
    // 未修改名称时视为无操作，否则会把 baseName 当作完整路径传给
    // provider 触发重命名，而无操作重命名会触发
    // removeFolder/removeFolderFromCache 导致数据丢失
    if (result != null &&
        result != widget.manifestBridge.getFolderBaseName(folderName) &&
        result != folderName) {
      if (writes != null && !await writes) return;
      if (!mounted || generation != _selectionGeneration) return;
      final error = widget.manifestBridge.validateFolderName(result);
      if (error != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(error),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      // 目标位置（或其下）已存在同名文件夹：拒绝，避免静默合并两个文件夹
      final parentPath = widget.manifestBridge.getParentFolderPath(folderName);
      final newFullPath = parentPath.isEmpty ? result : '$parentPath/$result';
      if (widget.folders.any(
        (f) => f == newFullPath || f.startsWith('$newFullPath/'),
      )) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!.fileManagerTargetFolderConflict,
              ),
              duration: Duration(seconds: 3),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      try {
        await widget.onRenameFolder(folderName, result);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerRenameFailed(e.toString()),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return;
      }
      // 注：弹出菜单只能作用于当前文件夹的直接子文件夹，
      // 因此无需处理「重命名的文件夹包含当前浏览位置」的情况
    }
  }

  Future<void> _moveFolder(String folderName) async {
    final generation = _selectionGeneration;
    final writes = widget.waitForWrites?.call(const [], [folderName]);
    final descendants = widget.manifestBridge.getAllDescendantFolderPaths(
      folderName,
      widget.folders,
    );
    final excluded = {folderName, ...descendants};
    final targetFolders =
        widget.folders.where((f) => !excluded.contains(f)).toSet();

    final (selectedFolder, liveFolders) = await _showFolderPickerDialog(
      targetFolders,
      title: AppLocalizations.of(context)!.fileManagerMoveFolderTitle,
    );
    if (selectedFolder == null) {
      if (mounted) setState(() {});
      return;
    }

    if (writes != null && !await writes) return;
    if (!mounted || generation != _selectionGeneration) return;
    // 目标为当前位置（父目录/根目录）时属于无操作，提示用户
    if (widget.manifestBridge.getParentFolderPath(folderName) ==
        selectedFolder) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerFolderAtDestination,
            ),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    // 目标位于自身/子树内（如内嵌面板中新建了同名文件夹），
    // 或目标位置已存在同名文件夹（会静默合并），均拒绝执行
    final base = widget.manifestBridge.getFolderBaseName(folderName);
    final prospectivePath =
        selectedFolder.isEmpty ? base : '$selectedFolder/$base';
    if (selectedFolder == folderName ||
        selectedFolder.startsWith('$folderName/') ||
        liveFolders.any(
          (f) => f == prospectivePath || f.startsWith('$prospectivePath/'),
        )) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerFolderSelfConflict,
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    try {
      await widget.onMoveFolder(folderName, selectedFolder);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerMoveFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    if (!mounted) return;
    if (_currentFolder == folderName) {
      _setCurrentFolder(widget.manifestBridge.getParentFolderPath(folderName));
    }
  }

  Future<void> _copyFolder(String folderName) async {
    final generation = _selectionGeneration;
    final descendants = widget.manifestBridge.getAllDescendantFolderPaths(
      folderName,
      widget.folders,
    );
    final excluded = {folderName, ...descendants};
    final targetFolders =
        widget.folders.where((f) => !excluded.contains(f)).toSet();

    final writes = widget.waitForWrites?.call(const [], [folderName]);
    final (selectedFolder, liveFolders) = await _showFolderPickerDialog(
      targetFolders,
      title: AppLocalizations.of(context)!.fileManagerCopyFolderTitle,
    );
    if (selectedFolder == null) {
      if (mounted) setState(() {});
      return;
    }
    if (writes != null && !await writes) return;
    if (!mounted || generation != _selectionGeneration) return;

    // 目标为当前位置（父目录/根目录）时属于无操作，提示用户
    if (widget.manifestBridge.getParentFolderPath(folderName) ==
        selectedFolder) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerFolderAtDestination,
            ),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    // 目标位于自身/子树内（如内嵌面板中新建了同名文件夹），
    // 或目标位置已存在同名文件夹（会造成重复复制），均拒绝执行
    final base = widget.manifestBridge.getFolderBaseName(folderName);
    final prospectivePath =
        selectedFolder.isEmpty ? base : '$selectedFolder/$base';
    if (selectedFolder == folderName ||
        selectedFolder.startsWith('$folderName/') ||
        liveFolders.any(
          (f) => f == prospectivePath || f.startsWith('$prospectivePath/'),
        )) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerFolderSelfConflict,
            ),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    try {
      await widget.onCopyFolder(folderName, selectedFolder);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!.fileManagerCopyFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }
  }

  Future<void> _deleteFolder(String folderName) async {
    final directCount =
        widget.sortedRecords.where((r) => r.folder == folderName).length;
    final descendants = widget.manifestBridge.getAllDescendantFolderPaths(
      folderName,
      widget.folders,
    );
    int subFileCount = 0;
    for (final desc in descendants) {
      subFileCount +=
          widget.sortedRecords.where((r) => r.folder == desc).length;
    }
    final fileCount = directCount + subFileCount;
    final message = fileCount > 0
        ? AppLocalizations.of(context)!
            .fileManagerDeleteFolderConfirm(fileCount, folderName)
        : descendants.isNotEmpty
            ? AppLocalizations.of(context)!
                .fileManagerDeleteEmptyFolderWithSubfoldersConfirm(
                descendants.length,
                folderName,
              )
            : AppLocalizations.of(context)!
                .fileManagerDeleteEmptyFolderConfirm(folderName);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('fm_delete_folder_dialog'),
        scrollable: true,
        title: ConstrainedText(
          AppLocalizations.of(context)!.fileManagerDeleteFolderTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(message),
        actions: [
          TextButton(
            key: const Key('fm_delete_folder_cancel_btn'),
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            key: const Key('fm_delete_folder_confirm_btn'),
            onPressed: () => Navigator.pop(ctx, true),
            child: ConstrainedText(
              AppLocalizations.of(context)!.fileManagerDelete,
              style: TextStyle(color: Colors.red),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (!mounted) return;
      try {
        await widget.onDeleteFolder(folderName);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context)!
                    .fileManagerDeleteFailed(e.toString()),
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      if (_currentFolder == folderName) {
        _setCurrentFolder(
          widget.manifestBridge.getParentFolderPath(folderName),
        );
      }
    }
  }

  Future<void> _refreshFileList() async {
    try {
      await widget.onRefresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppLocalizations.of(context)!
                  .fileManagerRefreshFailed(e.toString()),
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }
    _invalidateThumbnailCache();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.fileManagerRefreshed),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  // ====================================================================
  // Folder picker dialog (shared [FolderPickerDialog], same as OCR page)
  // ====================================================================

  /// 显示统一的目标文件夹选择面板（与文字识别页共用的 [FolderPickerDialog]）。
  /// 返回 (选中的文件夹路径, 面板会话结束时的实时文件夹集合)。实时集合包含
  /// 面板内新建的文件夹 —— 调用方需要用它对目标冲突做校验，因为
  /// [widget.folders] 是构建时冻结的集合。
  Future<(String?, Set<String>)> _showFolderPickerDialog(
    Set<String> folders, {
    String? title,
  }) async {
    // 面板会话内新建的文件夹路径（用于返回实时集合做冲突校验）
    final createdFolders = <String>{};

    final selectedFolder = await FolderPickerDialog.show(
      context,
      availableFolders: folders,
      title:
          title ?? AppLocalizations.of(context)!.fileManagerChooseTargetFolder,
      onCreateFolder: (name) async {
        try {
          await widget.onCreateFolder(name);
          createdFolders.add(name);
          return null;
        } catch (e) {
          return AppLocalizations.of(context)!
              .fileManagerCreateFolderFailed(e.toString());
        }
      },
      onRefreshFolders: () async => {...folders, ...createdFolders},
    );

    if (selectedFolder == null) return (null, Set<String>.from(folders));
    return (selectedFolder, {...folders, ...createdFolders});
  }

  /// Compute direct subfolders from a set of all folder paths
  List<String> _getDirectSubFolders(String parentPath, Set<String> allFolders) {
    final prefix = parentPath.isEmpty ? '' : '$parentPath/';
    return allFolders.where((f) {
      if (f == parentPath) return false;
      if (parentPath.isEmpty) return !f.contains('/');
      if (!f.startsWith(prefix)) return false;
      final suffix = f.substring(prefix.length);
      return !suffix.contains('/');
    }).toList();
  }
}

// ====================================================================
// 文件重命名对话框
//
// 文本类型文件（txt/md/mmd）额外显示格式下拉框，与创建页一致，
// 让用户可以在那几种格式之间切换后缀。
// ====================================================================

class _RenameFileDialog extends StatefulWidget {
  final TextEditingController controller;
  final bool showFormatDropdown;
  final String initialFormat;
  final List<String> formatOptions;

  const _RenameFileDialog({
    required this.controller,
    required this.showFormatDropdown,
    required this.initialFormat,
    this.formatOptions = const [],
  });

  @override
  State<_RenameFileDialog> createState() => _RenameFileDialogState();
}

class _RenameFileDialogState extends State<_RenameFileDialog> {
  late String _selectedFormat = widget.initialFormat;
  final _renameHintStates = MaterialStatesController();

  @override
  void dispose() {
    _renameHintStates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('fm_rename_file_dialog'),
      title: ConstrainedText(
        AppLocalizations.of(context)!.fileManagerRenameFileTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              hint: AppLocalizations.of(context)!.fileManagerNewNameHint,
              child: TextField(
                key: const Key('fm_rename_file_input'),
                controller: widget.controller,
                statesController: _renameHintStates,
                decoration: InputDecoration(
                  hint: ExcludeSemantics(
                    child: ConstrainedInputHint(
                      AppLocalizations.of(context)!.fileManagerNewNameHint,
                      statesController: _renameHintStates,
                    ),
                  ),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (widget.showFormatDropdown) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                dropdownColor: StroomMenuStyle.surface(context),
                borderRadius: StroomMenuStyle.borderRadius,
                key: const Key('fm_rename_file_format_dropdown'),
                isExpanded: true,
                initialValue: _selectedFormat,
                decoration: InputDecoration(
                  label: ConstrainedText(
                    AppLocalizations.of(context)!.fileManagerFormat,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                items: widget.formatOptions
                    .map(
                      (f) => DropdownMenuItem(
                        value: f,
                        child: ConstrainedText(
                          f,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedFormat = value);
                  }
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('fm_rename_cancel_btn'),
          onPressed: () => Navigator.pop(context),
          child: ConstrainedText(
            AppLocalizations.of(context)!.fileManagerCancel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ElevatedButton(
          key: const Key('fm_rename_confirm_btn'),
          onPressed: () {
            // 总是弹出对话框：名称校验在关闭后进行（SnackBar 提示），
            // 避免按钮无响应让用户困惑（含空名称）
            Navigator.pop(context, (
              widget.controller.text.trim(),
              _selectedFormat,
            ));
          },
          child: ConstrainedText(
            AppLocalizations.of(context)!.fileManagerRename,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
