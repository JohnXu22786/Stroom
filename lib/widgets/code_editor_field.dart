import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';

import 'constrained_text.dart';

// ============================================================================
// 代码编辑辅助（自定义参数 JSON 值编辑器共享组件）
// ============================================================================
//
// 模型页 / 供应商面板 / 助手页面等多处存在完全相同的「行号 + 等宽字体
// 多行输入」编辑器与全屏 JSON 编辑器对话框。本文件将其收敛为共享实现，
// 并补上此前缺失的编辑辅助：
//   - 括号/引号自动补全（()[]{}""''），输入闭合符时自动跳过；
//   - 回车自动缩进（行首空白继承，{ [ ( : 后加一级；换行前是闭合符时对齐父级）；
//   - 在仅含空白的行上输入闭合符时自动减缩进；
//   - 退格删除成对的括号/引号；
//   - 选中文本后输入括号时包裹选区；
//   - 行号随输入实时更新（此前全屏编辑器行号不刷新）；
//   - JSON 实时校验（此前全屏编辑器输入时不更新错误与保存按钮状态）；
//   - JSON 一键格式化按钮。
// 所有智能行为在 IME 组合输入（中文输入法）期间自动停用。

/// 参数名点号分段是否为合法嵌套路径（不能有空段、分段内不能有首尾
/// 空白）：
/// `provider.only` 合法；`provider..only`、`.only`、`provider.`、
/// `provider .only`（分段带空白，请求键会与展示不一致）不合法。
bool isValidParamName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return false;
  return trimmed
      .split('.')
      .every((part) => part.isNotEmpty && part == part.trim());
}

/// 把 JSON 解析异常格式化为「第 X 行第 Y 列」的人类可读信息。
String formatJsonError(
  String source,
  dynamic error, {
  AppLocalizations? strings,
}) {
  if (error is FormatException) {
    final offset = error.offset;
    final msg = error.message;
    if (offset != null && offset >= 0 && offset <= source.length) {
      final before = source.substring(0, offset);
      final lines = before.split('\n');
      final line = lines.length;
      final col = lines.last.length + 1;
      return strings?.codeEditorErrorPosition(
            line.toString(),
            col.toString(),
            msg,
          ) ??
          '第 $line 行第 $col 列: $msg';
    }
    return strings?.codeEditorJsonError(msg) ?? 'JSON 格式错误: $msg';
  }
  return strings?.codeEditorInvalidFormat ?? 'JSON 格式不正确';
}

/// 智能输入格式化器：括号/引号自动补全、闭合符跳过、选区包裹、
/// 回车自动缩进、闭合符自动减缩进、成对退格删除。
///
/// 通过 [TextInputFormatter] 接入任意 TextField/TextFormField，
/// 不依赖具体编辑控件；修改文本的同时返回新的光标位置。
class CodeSmartInputFormatter extends TextInputFormatter {
  const CodeSmartInputFormatter();

  static const String _indentUnit = '  ';
  static const Map<String, String> _openers = {
    '(': ')',
    '[': ']',
    '{': '}',
    '"': '"',
    "'": "'",
  };
  static const Set<String> _bracketClosers = {')', ']', '}'};
  static const Set<String> _allClosers = {')', ']', '}', '"', "'"};
  static const Set<String> _indentOpeners = {'{', '[', '(', ':'};
  static const Set<String> _quoteStarters = {'(', '[', '{', ',', ':', '='};

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    // IME 组合输入（中文等输入法上屏中）期间不做任何智能改写，
    // 避免破坏候选词与拼音输入。
    if (newValue.composing.isValid) return newValue;

    final oldText = oldValue.text;
    final newText = newValue.text;
    final oldSel = oldValue.selection;
    final newSel = newValue.selection;

    // ---------------- 选区被单字符替换：开括号包裹选区 ----------------
    if (oldSel.isValid && !oldSel.isCollapsed) {
      final selLen = oldSel.end - oldSel.start;
      if (newText.length == oldText.length - selLen + 1 &&
          newSel.isValid &&
          newSel.isCollapsed &&
          newText.substring(0, oldSel.start) ==
              oldText.substring(0, oldSel.start) &&
          newText.substring(oldSel.start + 1) ==
              oldText.substring(oldSel.end)) {
        final inserted = newText[oldSel.start];
        final closing = _openers[inserted];
        if (closing != null) {
          // `ab` + 选中 `b` + `{` → `a{b}`，保持选区包裹内容。
          final inner = oldText.substring(oldSel.start, oldSel.end);
          final text =
              newText.substring(0, oldSel.start + 1) +
              inner +
              closing +
              newText.substring(oldSel.start + 1);
          final start = oldSel.start + 1;
          return TextEditingValue(
            text: text,
            selection: TextSelection(
              baseOffset: start,
              extentOffset: start + inner.length,
            ),
          );
        }
      }
      return newValue;
    }

    // ---------------- 单字符插入（以光标位置为准） ----------------
    if (newText.length == oldText.length + 1 &&
        newSel.isValid &&
        newSel.isCollapsed) {
      final insertPos = newSel.baseOffset - 1;
      if (insertPos < 0 || insertPos >= newText.length) return newValue;
      // 确认插入确实发生在光标处（防御程序化的非光标文本变化）。
      if (oldText.substring(0, insertPos) != newText.substring(0, insertPos)) {
        return newValue;
      }
      final inserted = newText[insertPos];

      // 回车自动缩进。
      if (inserted == '\n' || inserted == '\r') {
        return _handleNewline(oldText, newText, insertPos);
      }

      final closing = _openers[inserted];
      if (closing != null) {
        final next = insertPos + 1 < newText.length
            ? newText[insertPos + 1]
            : null;
        final isQuote = inserted == '"' || inserted == "'";
        if (isQuote) {
          // 下一个字符已是引号：视为输入闭合引号 → 跳过（不重复插入）。
          if (next == inserted) {
            return TextEditingValue(
              text: oldText,
              selection: TextSelection.collapsed(offset: insertPos + 1),
            );
          }
          // 引号只在「起始符/空白/行首」后自动补全，避免在单词中间
          // 输入闭合引号时意外多出一个引号。
          if (!_isQuoteStarter(oldText, insertPos)) {
            return newValue;
          }
        } else if (next == closing) {
          // 下一个字符已是本开括号的闭合符：只插入开括号，不再补一个。
          return newValue;
        }
        final text =
            newText.substring(0, insertPos + 1) +
            closing +
            newText.substring(insertPos + 1);
        return TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: insertPos + 1),
        );
      }

      if (_allClosers.contains(inserted)) {
        // 输入闭合符且下一个字符就是它 → 跳过不重复插入。
        if (insertPos + 1 < newText.length &&
            newText[insertPos + 1] == inserted) {
          return TextEditingValue(
            text: oldText,
            selection: TextSelection.collapsed(offset: insertPos + 1),
          );
        }
        // 在仅含空白的行上输入闭合符 → 自动减一级缩进。
        if (_bracketClosers.contains(inserted)) {
          final unindented = _handleCloserOnWhitespaceLine(
            oldText,
            insertPos,
            inserted,
          );
          if (unindented != null) return unindented;
        }
      }
      return newValue;
    }

    // ---------------- 单字符删除（退格删除光标前一字符） ----------------
    if (newText.length == oldText.length - 1 &&
        oldSel.isValid &&
        oldSel.isCollapsed &&
        newSel.isValid &&
        newSel.isCollapsed) {
      final deletePos = oldSel.baseOffset - 1;
      if (deletePos < 0 || deletePos >= oldText.length) return newValue;
      // 仅退格触发成对删除：退格后光标停在删除位置（deletePos），
      // Del 键（向前删除）光标停在 deletePos + 1，不应触发。
      if (newSel.baseOffset != deletePos) return newValue;
      if (newText.substring(0, deletePos) != oldText.substring(0, deletePos)) {
        return newValue;
      }
      final deleted = oldText[deletePos];
      final next = deletePos + 1 < oldText.length
          ? oldText[deletePos + 1]
          : null;
      if (next != null && _openers[deleted] == next) {
        // 光标在成对括号中间退格 → 成对删除。
        return TextEditingValue(
          text:
              oldText.substring(0, deletePos) +
              oldText.substring(deletePos + 2),
          selection: TextSelection.collapsed(offset: deletePos),
        );
      }
    }

    return newValue;
  }

  /// 插入位置 [diff] 之前（跳过空白）是否属于适合补全引号的位置。
  /// 行首/文本开头、或前一个有效字符为起始符（`( [ { , : =`）时补全。
  static bool _isQuoteStarter(String text, int diff) {
    var i = diff - 1;
    while (i >= 0 && (text[i] == ' ' || text[i] == '\t')) {
      i--;
    }
    if (i < 0) return true; // 行首/文本开头
    return _quoteStarters.contains(text[i]) ||
        text[i] == '\n' ||
        text[i] == '\r';
  }

  /// 回车缩进：新行继承当前行缩进；当前行以 `{ [ ( :` 结尾则加一级；
  /// 换行后紧跟闭合符（`} ] )`）则对齐父级缩进。
  static TextEditingValue _handleNewline(
    String oldText,
    String newText,
    int diff,
  ) {
    final lineStart = oldText.lastIndexOf('\n', diff - 1) + 1;
    final lineText = oldText.substring(lineStart, diff);
    var indent = _leadingWhitespace(lineText);
    final trimmed = lineText.trimRight();
    if (trimmed.isNotEmpty &&
        _indentOpeners.contains(trimmed[trimmed.length - 1])) {
      indent += _indentUnit;
    }
    var j = diff + 1;
    while (j < newText.length && (newText[j] == ' ' || newText[j] == '\t')) {
      j++;
    }
    if (j < newText.length && _bracketClosers.contains(newText[j])) {
      indent = indent.length >= _indentUnit.length
          ? indent.substring(0, indent.length - _indentUnit.length)
          : '';
    }
    final text =
        '${newText.substring(0, diff)}\n$indent${newText.substring(diff + 1)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: diff + 1 + indent.length),
    );
  }

  static String _leadingWhitespace(String line) {
    var i = 0;
    while (i < line.length && (line[i] == ' ' || line[i] == '\t')) {
      i++;
    }
    return line.substring(0, i);
  }

  /// 在仅含空白（且缩进至少一级）的行上输入闭合符 → 整行减一级缩进。
  /// 非空白行返回 null（调用方保持普通插入）。
  static TextEditingValue? _handleCloserOnWhitespaceLine(
    String oldText,
    int diff,
    String closer,
  ) {
    final lineStart = oldText.lastIndexOf('\n', diff - 1) + 1;
    final lineBefore = oldText.substring(lineStart, diff);
    if (lineBefore.trim().isEmpty && lineBefore.length >= _indentUnit.length) {
      final newIndent = lineBefore.substring(
        0,
        lineBefore.length - _indentUnit.length,
      );
      final text =
          oldText.substring(0, lineStart) +
          newIndent +
          closer +
          oldText.substring(diff);
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(
          offset: lineStart + newIndent.length + 1,
        ),
      );
    }
    return null;
  }
}

/// 带行号与智能编辑辅助的代码输入框（等宽字体、多行、随输入实时刷新行号）。
class CodeEditorField extends StatefulWidget {
  const CodeEditorField({
    super.key,
    required this.controller,
    this.hintText,
    this.onChanged,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String? hintText;
  final ValueChanged<String>? onChanged;
  final bool autofocus;

  @override
  State<CodeEditorField> createState() => _CodeEditorFieldState();
}

class _CodeEditorFieldState extends State<CodeEditorField> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _textFieldKey = GlobalKey();
  double _scrollOffset = 0;
  bool _actualLineMeasurementPending = false;
  String? _actualLineMeasurementText;
  String? _lineHeightText;
  double? _lineHeightWidth;
  double? _lineHeightFontScale;
  TextDirection? _lineHeightTextDirection;
  Locale? _lineHeightLocale;
  List<double> _lineHeights = const [];
  double _totalLineHeight = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _scrollController.addListener(_onScrolled);
  }

  @override
  void didUpdateWidget(covariant CodeEditorField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _scrollController.removeListener(_onScrolled);
    _scrollController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    // 行号列随输入实时刷新（修复旧版全屏编辑器行号不更新的问题）。
    if (mounted) setState(() {});
  }

  void _scheduleActualLineMeasurement(List<String> lines, String text) {
    if (_actualLineMeasurementPending || _actualLineMeasurementText == text) {
      return;
    }
    _actualLineMeasurementPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _actualLineMeasurementPending = false;
      if (!mounted || widget.controller.text != text) return;
      final context = _textFieldKey.currentContext;
      if (context == null) return;
      RenderEditable? editable;
      void visit(RenderObject object) {
        if (object is RenderEditable) {
          editable = object;
          return;
        }
        object.visitChildren((child) {
          if (editable == null && child is RenderObject) visit(child);
        });
      }

      final renderObject = context.findRenderObject();
      if (renderObject is RenderObject) visit(renderObject);
      final renderEditable = editable;
      if (renderEditable == null || !renderEditable.hasSize) return;

      final measured = <double>[];
      var textOffset = 0;
      for (final line in lines) {
        if (line.isEmpty) {
          measured.add(renderEditable.preferredLineHeight);
        } else {
          final lineEnd = textOffset + line.length;
          var visualOffset = textOffset;
          var visualLines = 0;
          while (visualOffset <= lineEnd) {
            final boundary = renderEditable.getLineAtOffset(
              TextPosition(offset: visualOffset),
            );
            visualLines++;
            if (boundary.extentOffset >= lineEnd ||
                boundary.extentOffset <= visualOffset) {
              break;
            }
            visualOffset = boundary.extentOffset;
          }
          measured.add(visualLines * renderEditable.preferredLineHeight);
        }
        textOffset += line.length + 1;
      }
      _actualLineMeasurementText = text;
      if (measured.length != _lineHeights.length ||
          measured.asMap().entries.any(
            (entry) => (entry.value - _lineHeights[entry.key]).abs() > 0.5,
          )) {
        setState(() {
          _lineHeights = measured;
          _totalLineHeight = measured.fold<double>(
            0,
            (sum, height) => sum + height,
          );
        });
      }
    });
  }

  void _onScrolled() {
    if (!mounted) return;
    final offset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    if (offset != _scrollOffset) {
      setState(() => _scrollOffset = offset);
    }
  }

  List<double> _measureLineHeights(
    List<String> lines, {
    required String text,
    required double width,
    required TextScaler textScaler,
    required TextDirection textDirection,
    Locale? locale,
  }) {
    final fontScale = textScaler.scale(13);
    if (_lineHeightText == text &&
        _lineHeightWidth == width &&
        _lineHeightFontScale == fontScale &&
        _lineHeightTextDirection == textDirection &&
        _lineHeightLocale == locale) {
      return _lineHeights;
    }

    _lineHeightText = text;
    _lineHeightWidth = width;
    _lineHeightFontScale = fontScale;
    _lineHeightTextDirection = textDirection;
    _lineHeightLocale = locale;
    _lineHeights = lines.map((line) {
      final painter = TextPainter(
        text: TextSpan(
          text: line.isEmpty ? ' ' : line,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            height: 1.3,
          ),
        ),
        textDirection: textDirection,
        textScaler: textScaler,
        locale: locale,
      )..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }).toList();
    _totalLineHeight = _lineHeights.fold<double>(
      0,
      (sum, height) => sum + height,
    );
    return _lineHeights;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final lines = widget.controller.text.split('\n');
    final lineCount = lines.length;
    final digitCount = lineCount.toString().length;
    const textTopPadding = 11.0; // 与 contentPadding 顶部一致
    const editorStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13,
      height: 1.3,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Match TextField's available text width, including its horizontal
        // padding and the caret's reserved margin, so soft wraps consume the
        // same number of visual rows in the gutter and editor.
        final textScaler = MediaQuery.textScalerOf(context);
        final textDirection = Directionality.of(context);
        final lineNumberPainter = TextPainter(
          text: TextSpan(
            text: List<String>.filled(digitCount, '8').join(),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.3,
            ),
          ),
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout();
        final lineNumWidth = (lineNumberPainter.width + 12)
            .clamp(52.0, 220.0)
            .toDouble();
        lineNumberPainter.dispose();
        final textWidth =
            (constraints.maxWidth - lineNumWidth - 1.0 - 16.0 - 3.0).clamp(
              1.0,
              double.infinity,
            );
        _scheduleActualLineMeasurement(lines, widget.controller.text);
        final lineHeights = _measureLineHeights(
          lines,
          text: widget.controller.text,
          width: textWidth,
          textScaler: textScaler,
          textDirection: textDirection,
          locale: Localizations.maybeLocaleOf(context),
        );

        // 行号列与文本区同高，随滚动偏移平移，避免长内容滚动时行号
        // 溢出或与文本错位。
        final height = constraints.maxHeight;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 行号列
            SizedBox(
              key: const ValueKey('code-editor-line-number-gutter'),
              width: lineNumWidth,
              height: height,
              child: ClipRect(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: textTopPadding + _totalLineHeight,
                      child: Transform.translate(
                        offset: Offset(0, -_scrollOffset),
                        child: Padding(
                          padding: const EdgeInsets.only(
                            top: textTopPadding,
                            right: 4,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: List.generate(lineCount, (i) {
                              return SizedBox(
                                height: lineHeights[i],
                                child: Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: colorScheme.onSurfaceVariant,
                                    height: 1.3,
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: height,
              child: Container(width: 1, color: colorScheme.outlineVariant),
            ),
            // 可编辑文本区
            Expanded(
              child: TextField(
                key: _textFieldKey,
                controller: widget.controller,
                scrollController: _scrollController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                autofocus: widget.autofocus,
                style: editorStyle,
                inputFormatters: const [CodeSmartInputFormatter()],
                decoration: InputDecoration(
                  hintText: widget.hintText,
                  hintStyle: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.fromLTRB(8, 11, 8, 12),
                  isCollapsed: true,
                ),
                onChanged: widget.onChanged,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 全屏「编辑参数值」对话框：JSON 实时校验 + 格式化按钮 + 智能代码编辑。
/// 供模型页 / 供应商面板 / 助手页面 / ASR / OCR 共用（此前每个页面
/// 各有一份近似副本，且输入时行号与校验均不刷新）。
Future<void> showJsonValueEditorDialog(
  BuildContext context, {
  required String initialValue,
  required String hintText,
  required String type,
  required ValueChanged<String> onSave,
}) {
  final editingController = TextEditingController(text: initialValue);
  String? liveError;

  void validateLive() {
    if (type == 'json') {
      final trimmed = editingController.text.trim();
      if (trimmed.isNotEmpty) {
        try {
          jsonDecode(trimmed);
          liveError = null;
        } catch (e) {
          // 用与 jsonDecode 相同的（去首尾空白）源文本计算行列，
          // 否则前导空白会把错误位置整体偏移。
          liveError = formatJsonError(
            trimmed,
            e,
            strings: AppLocalizations.of(context)!,
          );
        }
      } else {
        liveError = null;
      }
    } else {
      liveError = null;
    }
  }

  validateLive();

  void formatPretty() {
    final text = editingController.text.trim();
    if (text.isEmpty) return;
    try {
      final pretty = const JsonEncoder.withIndent('  ')
          .convert(jsonDecode(text));
      editingController.text = pretty;
      editingController.selection = TextSelection.collapsed(
        offset: pretty.length,
      );
      liveError = null;
    } catch (_) {
      // 无效 JSON 不格式化，由错误栏提示。
    }
  }

  return showDialog<void>(
    context: context,
    builder: (ctx) => _TextEditingControllerOwner(
      controller: editingController,
      child: StatefulBuilder(
        builder: (ctx, setDlgState) => Dialog(
          insetPadding: const EdgeInsets.all(8),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // 标题栏
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final headerScale =
                        MediaQuery.textScalerOf(ctx).scale(18) / 18;
                    final compactHeader =
                        constraints.maxWidth < 260 * headerScale;
                    return Row(
                      children: [
                        Icon(
                          type == 'json' ? Icons.data_object : Icons.edit_note,
                          size: 20,
                          color: type == 'json' ? Colors.amber.shade700 : null,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: ConstrainedText(
                            AppLocalizations.of(ctx)!.codeEditorTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (type == 'json') ...[
                          Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade100,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'JSON',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.amber.shade900,
                              ),
                            ),
                          ),
                          SizedBox(width: compactHeader ? 4 : 8),
                          if (compactHeader)
                            IconButton(
                              icon: const Icon(
                                Icons.format_align_left,
                                size: 16,
                              ),
                              tooltip: AppLocalizations.of(ctx)!
                                  .codeEditorFormat,
                              visualDensity: VisualDensity.compact,
                              onPressed:
                                  (liveError == null &&
                                      editingController.text.trim().isNotEmpty)
                                  ? () => setDlgState(formatPretty)
                                  : null,
                            )
                          else
                            Flexible(
                              child: TextButton.icon(
                                icon: const Icon(
                                  Icons.format_align_left,
                                  size: 16,
                                ),
                                label: ConstrainedText(
                                  AppLocalizations.of(ctx)!.codeEditorFormat,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                onPressed:
                                    (liveError == null &&
                                        editingController.text
                                            .trim()
                                            .isNotEmpty)
                                    ? () => setDlgState(formatPretty)
                                    : null,
                              ),
                            ),
                        ],
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            Navigator.pop(ctx);
                          },
                          tooltip: AppLocalizations.of(ctx)!.codeEditorCancel,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                // 代码编辑区与详细错误信息共享可滚动高度；底部状态和
                // 操作始终保留在对话框可视区域内。
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            color: Theme.of(ctx)
                                .colorScheme
                                .surfaceContainerHigh,
                            border: Border.all(
                              color: Theme.of(ctx).colorScheme.outlineVariant,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: CodeEditorField(
                            controller: editingController,
                            hintText: hintText,
                            autofocus: true,
                            onChanged: (_) => setDlgState(validateLive),
                          ),
                        ),
                      ),
                      if (liveError != null)
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(top: 8),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Theme.of(ctx).colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Theme.of(ctx).colorScheme.error
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.error_outline,
                                    size: 16,
                                    color: Theme.of(ctx)
                                        .colorScheme
                                        .onErrorContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      liveError!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(ctx)
                                            .colorScheme
                                            .onErrorContainer,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // 操作状态独立占一行，避免窄宽度时挤压按钮或横向溢出。
                if (liveError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        AppLocalizations.of(ctx)!.codeEditorInvalidJson,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                // 操作按钮
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final cancelButton = TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                      },
                      child: ConstrainedText(
                        AppLocalizations.of(ctx)!.codeEditorCancel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                    final confirmButton = FilledButton.icon(
                      icon: const Icon(Icons.check, size: 18),
                      label: ConstrainedText(
                        AppLocalizations.of(ctx)!.codeEditorConfirm,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: liveError != null
                          ? null
                          : () {
                              final text = editingController.text;
                              Navigator.pop(ctx);
                              onSave(text);
                            },
                    );
                    if (constraints.maxWidth < 360) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [cancelButton, confirmButton],
                      );
                    }
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [cancelButton, confirmButton],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _TextEditingControllerOwner extends StatefulWidget {
  const _TextEditingControllerOwner({
    required this.controller,
    required this.child,
  });

  final TextEditingController controller;
  final Widget child;

  @override
  State<_TextEditingControllerOwner> createState() =>
      _TextEditingControllerOwnerState();
}

class _TextEditingControllerOwnerState
    extends State<_TextEditingControllerOwner> {
  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 参数名嵌套路径预览：`provider.only` 自动分行展示为
/// `provider` / `└ only`，提示请求时会展开为嵌套 JSON。
/// 仅对合法点号名显示（非法名由输入框错误提示负责）。
class ParamNamePathPreview extends StatelessWidget {
  const ParamNamePathPreview({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final trimmedName = name.trim();
    final segments = isValidParamName(trimmedName)
        ? trimmedName.split('.')
        : const <String>[];
    if (segments.length < 2) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppLocalizations.of(context)!.codeEditorParamPath,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          for (int i = 0; i < segments.length; i++)
            Padding(
              padding: EdgeInsets.only(left: i * 12.0),
              child: Text(
                '${i == 0 ? '' : '└ '}${segments[i]}',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
