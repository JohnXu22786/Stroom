import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stroom/l10n/app_localizations.dart';

import '../services/directory_mode.dart';
import '../services/task_references.dart';
import '../catcatch/providers/catcatch_provider.dart';
import '../utils/duration_parser.dart';
import '../utils/file_manifest.dart';
import '../utils/video_manifest.dart';
import '../widgets/folder_picker_dialog.dart';
import 'browser_page.dart';
import 'unified_task_list_page.dart';

import '../widgets/constrained_text.dart';

// =============================================================================
// 单个任务卡片数据
// =============================================================================

/// 每个任务卡片拥有独立的输入控制器。
class _TaskEntry {
  final TextEditingController urlController;
  final TextEditingController hourController;
  final TextEditingController minuteController;
  final TextEditingController secondController;
  final MaterialStatesController urlHintStates = MaterialStatesController();

  _TaskEntry({String? initialUrl, int? initialDurationSec})
    : urlController = TextEditingController(text: initialUrl ?? ''),
      hourController = TextEditingController(),
      minuteController = TextEditingController(),
      secondController = TextEditingController() {
    if (initialDurationSec != null && initialDurationSec > 0) {
      final h = initialDurationSec ~/ 3600;
      final m = (initialDurationSec % 3600) ~/ 60;
      final s = initialDurationSec % 60;
      hourController.text = h.toString();
      minuteController.text = m.toString();
      secondController.text = s.toString();
    }
  }

  void dispose() {
    urlController.dispose();
    hourController.dispose();
    minuteController.dispose();
    secondController.dispose();
    urlHintStates.dispose();
  }
}

// =============================================================================
// 主页面
// =============================================================================

class CatCatchPage extends ConsumerStatefulWidget {
  final String? initialUrl;
  final int? initialDurationSec;

  /// Builder for the built-in browser page pushed from the app bar.
  /// Overridable in tests to exercise the capture hand-off without a
  /// platform WebView.
  final WidgetBuilder? browserPageBuilder;

  const CatCatchPage({
    super.key,
    this.initialUrl,
    this.initialDurationSec,
    this.browserPageBuilder,
  });

  @override
  ConsumerState<CatCatchPage> createState() => _CatCatchPageState();
}

class _CatCatchPageState extends ConsumerState<CatCatchPage> {
  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  final List<_TaskEntry> _tasks = [];
  String _videoFolder = '';
  String _audioFolder = '';
  bool _isSubmitting = false;

  StreamSubscription<DirectoryChange>? _videoFolderChanges;
  StreamSubscription<DirectoryChange>? _audioFolderChanges;

  @override
  void initState() {
    super.initState();
    _videoFolderChanges = TaskReferences.watchFolder(
      'videos',
      () => _videoFolder,
      (value) => setState(() => _videoFolder = value),
    );
    _audioFolderChanges = TaskReferences.watchFolder(
      'tts_audio',
      () => _audioFolder,
      (value) => setState(() => _audioFolder = value),
    );
    // 仅当带有初始参数时预填充第一个卡片
    if (widget.initialUrl != null || widget.initialDurationSec != null) {
      _addTaskEntry(
        initialUrl: widget.initialUrl,
        initialDurationSec: widget.initialDurationSec,
      );
    }
  }

  @override
  void dispose() {
    for (final task in _tasks) {
      task.dispose();
    }
    _videoFolderChanges?.cancel();
    _audioFolderChanges?.cancel();
    super.dispose();
  }

  // ====================================================================
  // 任务卡片管理
  // ====================================================================

  void _addTaskEntry({String? initialUrl, int? initialDurationSec}) {
    final entry = _TaskEntry(
      initialUrl: initialUrl,
      initialDurationSec: initialDurationSec,
    );
    // 监听时长输入变化以更新预览
    entry.hourController.addListener(_triggerRebuild);
    entry.minuteController.addListener(_triggerRebuild);
    entry.secondController.addListener(_triggerRebuild);
    setState(() {
      _tasks.add(entry);
    });
  }

  void _removeTaskEntry(int index) {
    _tasks[index].dispose();
    setState(() {
      _tasks.removeAt(index);
    });
  }

  // ====================================================================
  // 内置浏览器捕获回传
  // ====================================================================

  /// 打开内置浏览器并等待捕获结果。
  ///
  /// 用户在内置浏览器中确认捕获时，BrowserPage 会以选中的 URL 作为
  /// pop 结果返回（见 BrowserPage._onConfirmCapture 的契约注释）；
  /// 普通返回时结果为 null，不产生任何任务卡片。
  Future<void> _openBrowser() async {
    final captured = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder:
            widget.browserPageBuilder ??
            (_) => const BrowserPage(initialUrl: 'https://www.google.com'),
      ),
    );
    handleBrowserCapture(captured);
  }

  /// 将浏览器捕获到的 URL 预填到新的任务卡片。
  /// [captured] 为 null/空（普通返回）时不做任何事；无法解析的 URL
  /// 提示无效而不预填。
  void handleBrowserCapture(String? captured) {
    if (!mounted || captured == null || captured.isEmpty) return;
    final trimmed = captured.trim();
    if (!(_isValidUrl(trimmed))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_l10n.catCatchInvalidCapturedUrl),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    _addTaskEntry(initialUrl: trimmed);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_l10n.catCatchCapturedFromBrowser(_shortName(trimmed))),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// URL 的最后一段路径；空（如尾部带斜杠）时回退为 URL 本身。
  static String _shortName(String url) {
    final last = url.split('/').last;
    return last.isEmpty ? url : last;
  }

  void _triggerRebuild() {
    setState(() {});
  }

  // ====================================================================
  // 工具方法
  // ====================================================================

  int _parseInt(String text) => int.tryParse(text.trim()) ?? 0;

  String _computePreview(
    TextEditingController hour,
    TextEditingController minute,
    TextEditingController second,
  ) {
    final h = _parseInt(hour.text);
    final m = _parseInt(minute.text);
    final s = _parseInt(second.text);
    final total = totalSeconds(hours: h, minutes: m, seconds: s);
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    return formatHms(
      DurationResult(hours: hours, minutes: minutes, seconds: seconds),
    );
  }

  bool _isValidUrl(String trimmed) {
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        uri.hasAuthority &&
        uri.host.isNotEmpty &&
        const {'http', 'https'}.contains(uri.scheme.toLowerCase());
  }

  // ====================================================================
  // 启动任务
  // ====================================================================

  Future<void> _startTask() async {
    if (_isSubmitting) return;
    final validEntries = <({String url, int expectedDurationSec})>[];
    for (var i = 0; i < _tasks.length; i++) {
      final task = _tasks[i];
      final url = task.urlController.text.trim();
      if (url.isEmpty) continue;
      if (!(_isValidUrl(url))) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${_l10n.catCatchInvalidCapturedUrl} (card ${i + 1})',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      validEntries.add((
        url: url,
        expectedDurationSec: totalSeconds(
          hours: _parseInt(task.hourController.text),
          minutes: _parseInt(task.minuteController.text),
          seconds: _parseInt(task.secondController.text),
        ),
      ));
    }

    if (validEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_l10n.catCatchEnterValidUrl),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      while (DirectoryMode.activeChange != null) {
        await DirectoryMode.activeChange;
      }
      if (!(mounted)) return;
      await ref
          .read(catcatchTasksProvider.notifier)
          .addTaskGroup(
            validEntries,
            videoFolder: _videoFolder,
            audioFolder: _audioFolder,
          );
      if (!(mounted)) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_l10n.catCatchTaskAdded),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: _l10n.catCatchViewTaskList,
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const UnifiedTaskListPage()),
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  // ====================================================================
  // Build
  // ====================================================================

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: ConstrainedText(
          _l10n.catCatchPageTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        actions: [
          IconButton(
            key: const Key('catcatch_add_task'),
            icon: const Icon(Icons.add, size: 22),
            tooltip: _l10n.catCatchAddTask,
            onPressed: () => _addTaskEntry(),
          ),
          IconButton(
            icon: const Icon(Icons.language, size: 20),
            tooltip: _l10n.catCatchOpenBrowser,
            onPressed: _openBrowser,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _tasks.isEmpty
                ? _buildEmptyState(colorScheme)
                : _buildTaskList(colorScheme),
          ),
          _buildBottomBar(colorScheme),
        ],
      ),
    );
  }

  // ====================================================================
  // 空状态
  // ====================================================================

  Widget _buildEmptyState(ColorScheme colorScheme) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        key: const Key('catcatch_empty_state_scroll'),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Column(
              key: const Key('catcatch_empty_state_content'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_circle_outline,
                  size: 64,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  _l10n.catCatchEmptyState,
                  style: TextStyle(
                    fontSize: 16,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _l10n.catCatchEmptyStateHint,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ====================================================================
  // 任务卡片列表
  // ====================================================================

  Widget _buildTaskList(ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: SingleChildScrollView(
        child: Column(
          children: [
            for (int i = 0; i < _tasks.length; i++)
              _buildTaskCard(colorScheme, i),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard(ColorScheme colorScheme, int index) {
    final task = _tasks[index];
    final previewText = _computePreview(
      task.hourController,
      task.minuteController,
      task.secondController,
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ============================================================
              // 第1行：URL 输入 + 删除按钮
              // ============================================================
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      hint: _l10n.catCatchUrlHint,
                      child: TextFormField(
                        controller: task.urlController,
                        statesController: task.urlHintStates,
                        decoration: InputDecoration(
                          hint: ExcludeSemantics(
                            child: ConstrainedInputHint(
                              _l10n.catCatchUrlHint,
                              statesController: task.urlHintStates,
                            ),
                          ),
                          prefixIcon: const Icon(Icons.link, size: 20),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                          fillColor: colorScheme.surface,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: IconButton(
                      icon: Icon(
                        Icons.close,
                        size: 18,
                        color: colorScheme.error,
                      ),
                      onPressed: () => _removeTaskEntry(index),
                      tooltip: _l10n.catCatchDeleteTask,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // ============================================================
              // 第2行：时长输入 (时/分/秒)
              // ============================================================
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: task.hourController,
                      decoration: InputDecoration(
                        label: ConstrainedText(_l10n.catCatchHour, maxLines: 1),
                        hintText: '0',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                        fillColor: colorScheme.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.next,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: task.minuteController,
                      decoration: InputDecoration(
                        label: ConstrainedText(
                          _l10n.catCatchMinute,
                          maxLines: 1,
                        ),
                        hintText: '0',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                        fillColor: colorScheme.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.next,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: task.secondController,
                      decoration: InputDecoration(
                        label: ConstrainedText(
                          _l10n.catCatchSecond,
                          maxLines: 1,
                        ),
                        hintText: '0',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                        fillColor: colorScheme.surface,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textInputAction: TextInputAction.done,
                    ),
                  ),
                ],
              ),

              // ============================================================
              // 第3行：预览提示
              // ============================================================
              Padding(
                padding: const EdgeInsets.only(top: 8, left: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      flex: 3,
                      child: Row(
                        children: [
                          Expanded(
                            child: ConstrainedText(
                              _l10n.catCatchDurationPreview,
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Expanded(
                            child: ConstrainedText(
                              previewText,
                              style: TextStyle(
                                fontSize: 13,
                                color: colorScheme.primary,
                                fontWeight: FontWeight.w600,
                                fontFamily: 'monospace',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: ConstrainedText(
                        _l10n.catCatchDurationFormat,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2, left: 4),
                child: Text(
                  _l10n.catCatchDurationFilterHint,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ====================================================================
  // 底部操作栏
  // ====================================================================

  Widget _buildBottomBar(ColorScheme colorScheme) {
    final taskCount = _tasks.length;
    final hasValidUrl = _tasks.any((t) {
      final url = t.urlController.text.trim();
      return _isValidUrl(url);
    });

    return SafeArea(
      top: false,
      child: Container(
        key: const Key('catcatch_bottom_bar'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(
            top: BorderSide(color: colorScheme.outlineVariant, width: 0.5),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 视频保存文件夹
            _buildFolderSelector(
              colorScheme: colorScheme,
              icon: Icons.videocam,
              label: _l10n.catCatchVideoSaveTo,
              currentFolder: _videoFolder,
              onTap: () => _pickVideoFolder(),
            ),
            const SizedBox(height: 4),
            // 音频保存文件夹
            _buildFolderSelector(
              colorScheme: colorScheme,
              icon: Icons.audio_file,
              label: _l10n.catCatchAudioSaveTo,
              currentFolder: _audioFolder,
              onTap: () => _pickAudioFolder(),
            ),
            const SizedBox(height: 4),
            // 任务计数
            if (taskCount > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 4, left: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.task_alt,
                      size: 14,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: ConstrainedText(
                        _l10n.catCatchTaskCount(taskCount),
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            // 开始按钮
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: hasValidUrl && !_isSubmitting ? _startTask : null,
                icon: const Icon(Icons.search, size: 20),
                label: ConstrainedText(
                  _l10n.catCatchStartAnalysis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ====================================================================
  // 文件夹选择
  // ====================================================================

  Future<void> _pickVideoFolder() async {
    final folders = await VideoManifest.getAllFolders();
    if (!(mounted)) return;
    final result = await FolderPickerDialog.show(
      context,
      currentFolder: _videoFolder,
      availableFolders: folders,
      title: _l10n.catCatchVideoFolderTitle,
      onCreateFolder: (name) async {
        await VideoManifest.addFolder(name);
        return null;
      },
      onRefreshFolders: () async => VideoManifest.getAllFolders(),
    );
    if (result != null && mounted) {
      setState(() => _videoFolder = result);
    }
  }

  Future<void> _pickAudioFolder() async {
    final folders = await FileManifest.getAllFolders();
    if (!(mounted)) return;
    final result = await FolderPickerDialog.show(
      context,
      currentFolder: _audioFolder,
      availableFolders: folders,
      title: _l10n.catCatchAudioFolderTitle,
      onCreateFolder: (name) async {
        await FileManifest.addFolder(name);
        return null;
      },
      onRefreshFolders: () async => FileManifest.getAllFolders(),
    );
    if (result != null && mounted) {
      setState(() => _audioFolder = result);
    }
  }

  Widget _buildFolderSelector({
    required ColorScheme colorScheme,
    required IconData icon,
    required String label,
    required String currentFolder,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(icon, size: 16, color: colorScheme.primary),
              const SizedBox(width: 8),
              Flexible(
                child: ConstrainedText(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 2,
                child: ConstrainedText(
                  currentFolder.isEmpty
                      ? _l10n.catCatchRootFolder
                      : currentFolder,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.primary,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
