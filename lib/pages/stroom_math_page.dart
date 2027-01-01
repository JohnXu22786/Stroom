import 'package:flutter/material.dart';
import 'package:visual_math/visual_math.dart';

import '../l10n/app_localizations.dart';
import '../widgets/constrained_text.dart';

/// Stroom's app shell for the shared math workspace.
class StroomMathPage extends StatefulWidget {
  const StroomMathPage({super.key});

  @override
  State<StroomMathPage> createState() => _StroomMathPageState();
}

class _StroomMathPageState extends State<StroomMathPage> {
  final _controller = MathDrawingController();
  final _editorKey = GlobalKey<MathDrawingPageState>();

  MathWorkspaceLabels _workspaceLabels(AppLocalizations strings) {
    final isChinese = strings.localeName.startsWith('zh');
    return MathWorkspaceLabels(
      pageTitle: strings.homeMathTitle,
      addFormula: isChinese ? '添加公式' : 'Add formula',
      view2D: '2D',
      view3D: '3D',
      removeFormulaTitle: strings.delete,
      confirmRemoveFormula:
          isChinese ? '确定要删除"公式 {index}"吗？' : 'Delete formula {index}?',
      selectColorTitle: isChinese ? '选择颜色' : 'Select color',
      cancel: strings.cancel,
      removeFormula: strings.delete,
      removeFormulaTooltip: isChinese ? '删除公式' : 'Delete formula',
      hideFormula: isChinese ? '隐藏公式' : 'Hide formula',
      showFormula: isChinese ? '显示公式' : 'Show formula',
      plotFormula: isChinese ? '绘制' : 'Plot',
      fit2DCanvas: isChinese ? '缩放至适合' : 'Fit to view',
      zoomIn: isChinese ? '放大' : 'Zoom in',
      zoomOut: isChinese ? '缩小' : 'Zoom out',
      formulaLabel: isChinese ? '公式 {index}' : 'Formula {index}',
      formulaColorLabel: isChinese ? '公式颜色 {index}' : 'Formula color {index}',
      translate: (sourceText) => switch (sourceText) {
        '取消' => strings.cancel,
        '删除' => strings.delete,
        '重试公式编辑器' => isChinese ? sourceText : 'Retry formula editor',
        _ => sourceText,
      },
      fallbackToEnglish: !isChinese,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final labels = _workspaceLabels(strings);
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        title: ConstrainedText(strings.homeMathTitle, maxLines: 1),
        actions: [
          IconButton(
            tooltip: strings.add,
            icon: const Icon(Icons.add),
            onPressed: () => _editorKey.currentState?.addAndFocusFormula(),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: MathDrawingPage(
          key: _editorKey,
          controller: _controller,
          options: MathWorkspaceOptions(
            persistence: const MathWorkspacePersistence(enabled: false),
            showScaffold: false,
            presentation: MathWorkspacePresentation(
              reserveFormulaRow: true,
              labels: labels,
              errorBuilder: (context, message) {
                const chineseLoadFailure = '公式编辑器加载失败，可切换到源码继续编辑。';
                final isLoadFailure = message == chineseLoadFailure;
                final isEnglishFallback = labels.fallbackToEnglish;
                final tooltipMessage = isLoadFailure && isEnglishFallback
                    ? 'Math editor failed to load. Switch to source mode to continue.'
                    : message;
                final displayMessage = isLoadFailure
                    ? isEnglishFallback
                        ? 'Math editor failed to load.'
                        : '公式编辑器加载失败。'
                    : isEnglishFallback && message == '暂不支持此语法，请切换源码'
                        ? 'This syntax is not supported. Switch to source mode.'
                        : message;
                return Tooltip(
                  message: tooltipMessage,
                  child: ConstrainedText(displayMessage, maxLines: 1),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
