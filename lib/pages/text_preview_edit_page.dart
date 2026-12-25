import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/pages/chat/dialogs/html_preview_dialog.dart';
import 'package:stroom/pages/mermaid_chart_page.dart';
import 'package:stroom/utils/text_manifest.dart';

import '../services/directory_mode.dart';
import '../utils/directory_store.dart';
import '../utils/file_record.dart';
import '../l10n/app_localizations.dart';
import '../widgets/markdown_extensions.dart';

import '../widgets/constrained_text.dart';

/// 文本预览/编辑页面 - 查看和编辑文本内容
///
/// 查看模式：展示只读文本，右上角显示「编辑」图标按钮
/// 编辑模式：展示可编辑文本，右上角显示「撤销」「重做」「保存」「放弃」图标按钮
/// 未产生修改时直接返回，有修改才弹出二次确认对话框
class TextPreviewEditPage extends StatefulWidget {
  final TextRecord file;
  final String? initialContent;
  final bool registerRecordOnSave;

  const TextPreviewEditPage({
    super.key,
    required this.file,
    this.initialContent,
    this.registerRecordOnSave = false,
  });

  @override
  State<TextPreviewEditPage> createState() => _TextPreviewEditPageState();
}

class _TextPreviewEditPageState extends State<TextPreviewEditPage> {
  bool _isEditMode = false;
  bool _isSaving = false;
  late TextEditingController _contentController;
  late TextRecord _currentFile;
  late String _originalContent;
  bool _hasChanges = false;

  // 撤销/重做栈
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  bool _isUndoingOrRedoing = false;

  // 字号设置（全局持久化，查看/编辑模式共用，跨页面与重启保持）
  static const double _defaultFontSize = 14;
  static const String _fontSizePrefKey = 'text_preview_font_size';
  double _fontSize = _defaultFontSize;
  static const double _minFontSize = 10;
  static const double _maxFontSize = 28;

  /// 用户是否已手动调整过字号；若持久化值加载完成前用户已调整，则跳过加载，
  /// 避免异步加载结果覆盖用户刚做的调整
  bool _fontSizeAdjustedByUser = false;

  @override
  void initState() {
    super.initState();
    _currentFile = widget.file;
    _originalContent = widget.initialContent ?? '';
    _contentController = TextEditingController(text: _originalContent);
    _contentController.addListener(_onContentChanged);
    _loadPersistedFontSize();
    if (_currentFile.format == 'html') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openHtmlPreview());
    }
  }

  Future<void> _openHtmlPreview() async {
    if (!mounted) return;
    final editSource = await showHtmlPreviewDialog(
      context: context,
      htmlCode: _contentController.text,
      showEditSourceAction: true,
    );
    if (!mounted) return;
    if (editSource == true) {
      _enterEditMode();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _contentController.removeListener(_onContentChanged);
    _contentController.dispose();
    super.dispose();
  }

  /// 文本内容变化监听
  void _onContentChanged() {
    if (_isUndoingOrRedoing) return;

    final currentText = _contentController.text;
    // 仅在文本实际发生变化时记录到撤销栈
    if (_isEditMode && (_undoStack.isEmpty || currentText != _undoStack.last)) {
      _undoStack.add(currentText);
      _redoStack.clear();
    }
    _updateHasChanges();
  }

  /// 更新是否有未保存的更改
  void _updateHasChanges() {
    final changed = _contentController.text != _originalContent;
    if (changed != _hasChanges) {
      setState(() => _hasChanges = changed);
    }
  }

  /// 进入编辑模式，保存当前内容作为原始备份
  void _enterEditMode() {
    setState(() {
      _originalContent = _contentController.text;
      _isEditMode = true;
      _hasChanges = false;
      _undoStack.clear();
      _redoStack.clear();
      // 将初始状态推入撤销栈
      _undoStack.add(_originalContent);
    });
  }

  /// 撤销：回到上一个文本状态
  void _undo() {
    if (_undoStack.length <= 1) return;

    _isUndoingOrRedoing = true;
    // 当前状态出栈，推入重做栈
    final currentState = _undoStack.removeLast();
    _redoStack.add(currentState);
    // 恢复到上一个状态
    _contentController.text = _undoStack.last;
    _contentController.selection = TextSelection.fromPosition(
      TextPosition(offset: _contentController.text.length),
    );
    _isUndoingOrRedoing = false;

    setState(() {
      _hasChanges = _contentController.text != _originalContent;
    });
  }

  /// 重做：恢复被撤销的文本状态
  void _redo() {
    if (_redoStack.isEmpty) return;

    _isUndoingOrRedoing = true;
    // 从重做栈取出，推入撤销栈
    final nextState = _redoStack.removeLast();
    _undoStack.add(nextState);
    _contentController.text = nextState;
    _contentController.selection = TextSelection.fromPosition(
      TextPosition(offset: _contentController.text.length),
    );
    _isUndoingOrRedoing = false;

    setState(() {
      _hasChanges = _contentController.text != _originalContent;
    });
  }

  /// 放弃更改，恢复原始内容并退出编辑模式
  void _discardChanges() {
    setState(() {
      _contentController.text = _originalContent;
      _isEditMode = false;
      _hasChanges = false;
      _undoStack.clear();
      _redoStack.clear();
    });
  }

  /// 处理关闭按钮点击
  /// 若有修改则弹出确认对话框，否则直接放弃
  Future<void> _handleClose() async {
    if (!_hasChanges) {
      _discardChanges();
      return;
    }

    final shouldDiscard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: ConstrainedText(
          AppLocalizations.of(context)!.textPreviewDiscardEditsTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        content: Text(
          AppLocalizations.of(context)!.textPreviewUnsavedChangesConfirm,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: ConstrainedText(
              AppLocalizations.of(context)!.textPreviewCancel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: ConstrainedText(
              AppLocalizations.of(context)!.textPreviewDiscard,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    if (shouldDiscard == true && mounted) {
      _discardChanges();
    }
  }

  /// 从 SharedPreferences 加载上次使用的字号（限幅到合法范围）
  Future<void> _loadPersistedFontSize() async {
    double loaded;
    try {
      final prefs = await SharedPreferences.getInstance();
      loaded = prefs.getDouble(_fontSizePrefKey) ?? _defaultFontSize;
    } catch (_) {
      return;
    }
    // 加载完成前用户已手动调整过字号，则不覆盖用户的操作
    if (!mounted || _fontSizeAdjustedByUser) return;
    setState(() {
      // 持久化值可能被外部写入非整数/非有限值，四舍五入并限幅到合法范围；
      // 非法值回退到默认字号
      _fontSize = loaded.isFinite
          ? loaded.roundToDouble().clamp(_minFontSize, _maxFontSize).toDouble()
          : _defaultFontSize;
    });
  }

  /// 将当前字号写入 SharedPreferences
  Future<void> _persistFontSize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_fontSizePrefKey, _fontSize);
    } catch (_) {}
  }

  /// 字号调节弹窗（数字在上，滑块在下，支持恢复默认）
  void _showFontSizePopup() {
    double temp = _fontSize;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: ConstrainedText(
            AppLocalizations.of(context)!.textPreviewFontSize,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 260,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${temp.toInt()}',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Slider(
                  value: temp,
                  min: _minFontSize,
                  max: _maxFontSize,
                  divisions: (_maxFontSize - _minFontSize).toInt(),
                  label: '${temp.toInt()}',
                  onChanged: (v) {
                    temp = v.roundToDouble();
                    _fontSizeAdjustedByUser = true;
                    setDialogState(() {});
                    setState(() => _fontSize = temp);
                  },
                  // 拖动结束时才持久化一次，避免拖动过程中频繁写盘
                  onChangeEnd: (_) => _persistFontSize(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                temp = _defaultFontSize;
                _fontSizeAdjustedByUser = true;
                setDialogState(() {});
                setState(() => _fontSize = temp);
                _persistFontSize();
              },
              child: ConstrainedText(
                AppLocalizations.of(context)!.textPreviewRestoreDefault,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: ConstrainedText(
                AppLocalizations.of(context)!.textPreviewClose,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      // 弹窗关闭时再兜底持久化一次：若在拖动过程中弹窗被
      // 点外部/返回键关闭，onChangeEnd 不会触发，避免丢失调整；
      // 仅在用户实际调整过时写入，避免覆盖尚未加载完的持久化值
    ).whenComplete(() {
      if (_fontSizeAdjustedByUser) _persistFontSize();
    });
  }

  /// 保存内容到文本文件
  Future<void> _save() async {
    setState(() => _isSaving = true);

    try {
      final newContent = _contentController.text;
      final bytes = Uint8List.fromList(utf8.encode(newContent));
      final newHash = DirectoryMode.enabled ? '' : computeTextHash(bytes);
      final oldStorageFileName = _currentFile.storageFileName;
      var updatedRecord = TextRecord(
        id: _currentFile.id,
        name: _currentFile.name,
        hash: newHash,
        format: _currentFile.format,
        createdAt: _currentFile.createdAt,
        modifiedAt: newHash == _currentFile.hash
            ? _currentFile.modifiedAt
            : DateTime.now(),
        size: bytes.length,
        folder: _currentFile.folder,
        textLength: newContent.length,
      );
      final newStorageFileName = updatedRecord.storageFileName;

      // 更新 manifest 记录为新 hash；内容未变化时保留原修改时间，
      // 内容变化时把修改时间更新为当前时间（按修改时间排序的依据）
      if (DirectoryMode.enabled) {
        updatedRecord = widget.registerRecordOnSave
            ? await TextManifest.library.save(_currentFile.folder,
                _currentFile.name, _currentFile.format, bytes)
            : await TextManifest.library.replace(
                _currentFile.id,
                _currentFile.folder,
                _currentFile.name,
                _currentFile.format,
                bytes,
                expectedVersion: _currentFile.fileVersion);
      } else if (widget.registerRecordOnSave) {
        await TextManifest.saveTextRecord(updatedRecord, newContent);
      } else {
        await TextManifest.updateTextRecord(updatedRecord, newContent);
      }

      // Recheck all persisted references under the old hash lock. The same
      // record ID may have been repointed to the old content by a stale save.
      if (oldStorageFileName != newStorageFileName) {
        await TextManifest.deleteFileIfUnreferenced(
          _currentFile.hash,
          oldStorageFileName,
        );
      }

      if (mounted) {
        if (_currentFile.format == 'html') {
          setState(() {
            _isSaving = false;
            _currentFile = updatedRecord;
            _originalContent = newContent;
            _isEditMode = false;
            _hasChanges = false;
            _undoStack.clear();
            _redoStack.clear();
          });
          _openHtmlPreview();
        } else {
          setState(() => _isSaving = false);
          Navigator.pop(context, 'saved');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is DirectoryEntryUnavailable
                  ? AppLocalizations.of(context)!
                      .taskFlowUiSelectedFilesUnavailable(1)
                  : AppLocalizations.of(context)!
                      .textPreviewSaveFailed(e.toString()),
            ),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 构建 AppBar 操作按钮（仅图标）
  List<Widget> _buildAppBarActions() {
    // Markdown 渲染不随字号设置变化，不显示字号调整按钮
    final isMarkdown = _currentFile.format == 'md';
    if (_isEditMode) {
      return [
        // 字号调整按钮（Markdown 不显示）
        if (!isMarkdown)
          IconButton(
            icon: const Icon(Icons.format_size, size: 20),
            tooltip: AppLocalizations.of(context)!.textPreviewFontSize,
            onPressed: _showFontSizePopup,
          ),
        // 撤销按钮
        IconButton(
          icon: const Icon(Icons.undo, size: 20),
          tooltip: AppLocalizations.of(context)!.textPreviewUndo,
          onPressed: (_undoStack.length > 1) && !_isSaving ? _undo : null,
        ),
        // 重做按钮
        IconButton(
          icon: const Icon(Icons.redo, size: 20),
          tooltip: AppLocalizations.of(context)!.textPreviewRedo,
          onPressed: _redoStack.isNotEmpty && !_isSaving ? _redo : null,
        ),
        // 保存按钮（仅图标）
        if (_isSaving)
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          IconButton(
            icon: const Icon(Icons.save, size: 20),
            tooltip: AppLocalizations.of(context)!.textPreviewSave,
            onPressed: _save,
          ),
        // 放弃按钮（仅图标）
        IconButton(
          icon: const Icon(Icons.close, size: 20),
          tooltip: AppLocalizations.of(context)!.textPreviewDiscard,
          onPressed: !_isSaving ? _handleClose : null,
        ),
      ];
    }
    // 查看模式：字号 + 编辑按钮（仅图标）+ mmd格式额外显示图表编辑按钮
    return [
      // 字号调整按钮（查看模式下也可用，Markdown 不显示）
      if (!isMarkdown)
        IconButton(
          icon: const Icon(Icons.format_size, size: 20),
          tooltip: AppLocalizations.of(context)!.textPreviewFontSize,
          onPressed: _showFontSizePopup,
        ),
      if (_currentFile.format == 'mmd')
        IconButton(
          icon: const Icon(Icons.account_tree, size: 20),
          tooltip: AppLocalizations.of(context)!.textPreviewChartEdit,
          onPressed: () async {
            final result = await Navigator.push<String>(
              context,
              MaterialPageRoute<String>(
                builder: (_) => MermaidChartPage(
                  initialCode: _contentController.text,
                  existingRecord: _currentFile,
                ),
              ),
            );
            if (result != 'saved' || !mounted) return;

            final records = await TextManifest.loadRecords();
            for (final record in records) {
              if (record.id != _currentFile.id) continue;
              final content = await TextManifest.readText(record.storagePath);
              if (content == null || !mounted) return;

              _originalContent = content;
              _contentController.value = TextEditingValue(
                text: content,
                selection: TextSelection.collapsed(offset: content.length),
              );
              setState(() {
                _currentFile = record;
                _hasChanges = false;
                _undoStack.clear();
                _redoStack.clear();
              });
              return;
            }
          },
        ),
      IconButton(
        icon: const Icon(Icons.edit, size: 20),
        tooltip: AppLocalizations.of(context)!.textPreviewEdit,
        onPressed: _enterEditMode,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final title = _currentFile.visibleFileName;

    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        // 有未保存的更改，询问用户
        final navigator = Navigator.of(context);
        final shouldDiscard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: ConstrainedText(
              AppLocalizations.of(context)!.textPreviewDiscardEditsTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            content: Text(
              AppLocalizations.of(context)!.textPreviewUnsavedChangesConfirm,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: ConstrainedText(
                  AppLocalizations.of(context)!.textPreviewCancel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: TextButton.styleFrom(foregroundColor: Colors.red),
                child: ConstrainedText(
                  AppLocalizations.of(context)!.textPreviewDiscard,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
        if (shouldDiscard == true && mounted) {
          setState(() {
            _isEditMode = false;
            _contentController.text = _originalContent;
            _undoStack.clear();
            _redoStack.clear();
          });
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: ConstrainedText(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: _buildAppBarActions(),
        ),
        body: _isEditMode
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  controller: _contentController,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.all(12),
                  ),
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: TextStyle(fontSize: _fontSize, height: 1.5),
                ),
              )
            : _currentFile.format == 'md'
                ? SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: MarkdownWidget(
                      data: _contentController.text,
                      markdownGenerator: markdownGenerator,
                      config: buildMarkdownConfig(
                        isDark: Theme.of(context).brightness == Brightness.dark,
                      ),
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    // 用 SelectionArea 而不是 SelectableText：SelectableText 在
                    // 桌面平台注册全方向的 TapAndPanGestureRecognizer（接受触摸
                    // 指针），快速拖动时会在手势竞技场中胜过外层滚动视图，导致
                    // 在文本上/末尾空行（空白区域）拖动时变成文本选择而不是
                    // 滚动。SelectionArea 对触摸指针只注册水平拖拽识别器，垂直
                    // 拖动交给外层滚动视图；鼠标拖动仍可选中文本。
                    child: SelectionArea(
                      child: Text(
                        _contentController.text,
                        style: TextStyle(fontSize: _fontSize, height: 1.5),
                      ),
                    ),
                  ),
      ),
    );
  }
}
