import 'package:flutter/material.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

/// Renders ChatMarkdown tables with their row fills clipped to the table's
/// actual rounded bounds, while keeping the package's cell parser and scroll
/// affordances.
class ChatMarkdownTable extends StatefulWidget {
  const ChatMarkdownTable({
    super.key,
    required this.rows,
    required this.source,
    required this.config,
    required this.style,
  });

  final List<CustomTableRow> rows;
  final MdTable source;
  final GptMarkdownConfig config;
  final TableStyle style;

  @override
  State<ChatMarkdownTable> createState() => _ChatMarkdownTableState();
}

class _ChatMarkdownTableState extends State<ChatMarkdownTable> {
  static const _desktopScrollbarHeight = 8.0;
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _cell(BuildContext context, List<MdNode> source) {
    final config = widget.config.copyWith(scope: MarkdownScope.tableCell);
    final spans = PlusparseRenderer.renderDocument(
      context,
      MdDocument(children: [MdParagraph(children: source)]),
      config,
      inlineOnly: true,
    );
    return config.getRich(
      TextSpan(children: spans, style: config.style?.copyWith()),
      ambientScaling: config.blocksRenderDirectly,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = widget.style;
    final sourceRows = [widget.source.header, ...widget.source.rows];
    final columnCount = widget.rows.fold<int>(
      0,
      (count, row) => count > row.fields.length ? count : row.fields.length,
    );
    final radius = style.borderRadius;
    final table = Table(
      textDirection: widget.config.textDirection,
      defaultColumnWidth: style.columnWidth ?? const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder.all(
        width: style.borderWidth ?? 1,
        color: style.borderColor ?? colors.onSurface,
        borderRadius:
            radius == null ? BorderRadius.zero : BorderRadius.all(radius),
      ),
      children: [
        for (final (rowIndex, row) in widget.rows.indexed)
          TableRow(
            decoration: row.isHeader
                ? BoxDecoration(
                    color: style.headerBackground ??
                        colors.surfaceContainerHighest,
                  )
                : style.rowStripeColor != null && rowIndex.isEven
                    ? BoxDecoration(color: style.rowStripeColor)
                    : null,
            children: List<Widget>.generate(columnCount, (columnIndex) {
              if (columnIndex >= row.fields.length ||
                  rowIndex >= sourceRows.length ||
                  columnIndex >= sourceRows[rowIndex].cells.length) {
                return const SizedBox();
              }
              final field = row.fields[columnIndex];
              final cell = sourceRows[rowIndex].cells[columnIndex];
              if (cell.content.isEmpty) return const SizedBox();
              Widget content = Padding(
                padding: style.cellPadding ??
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: _cell(context, cell.content),
              );
              if (row.isHeader && style.headerTextStyle != null) {
                content = DefaultTextStyle.merge(
                  style: style.headerTextStyle!,
                  child: content,
                );
              }
              return switch (field.alignment) {
                TextAlign.center => Center(child: content),
                TextAlign.right => Align(
                    alignment: Alignment.centerRight,
                    child: content,
                  ),
                _ => content,
              };
            }),
          ),
      ],
    );
    final boundedTable = radius == null
        ? table
        : ClipRRect(borderRadius: BorderRadius.all(radius), child: table);
    if (style.overflow == TableOverflow.wrap) return boundedTable;

    final scrollView = SingleChildScrollView(
      controller: _scrollController,
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.hardEdge,
      child: boundedTable,
    );
    return switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia =>
        scrollView,
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows =>
        ScrollbarTheme(
          data: ScrollbarThemeData(
            crossAxisMargin: 0,
            mainAxisMargin: 0,
            thickness: const WidgetStatePropertyAll<double>(
              _desktopScrollbarHeight,
            ),
          ),
          child: Scrollbar(
            controller: _scrollController,
            child: SingleChildScrollView(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.hardEdge,
              child: Padding(
                padding: const EdgeInsets.only(bottom: _desktopScrollbarHeight),
                child: boundedTable,
              ),
            ),
          ),
        ),
    };
  }
}
