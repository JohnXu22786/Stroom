part of 'mermaid_chart_page.dart';

class _ChartPicker extends StatefulWidget {
  const _ChartPicker(this.recent, this.choose);
  final List<String> recent;
  final ValueChanged<String?> choose;
  @override
  State<_ChartPicker> createState() => _ChartPickerState();
}

class _ChartPickerState extends State<_ChartPicker> {
  static const categories = {
    'All': <String>[],
    'Logic': ['flowchart', 'stateDiagram', 'block', 'railroad'],
    'Data': [
      'pie',
      'xychart',
      'radar',
      'sankey',
      'quadrant',
      'treemap',
      'venn',
      'packet'
    ],
    'Software': [
      'sequenceDiagram',
      'classDiagram',
      'erDiagram',
      'gitGraph',
      'architecture',
      'c4',
      'requirement',
      'eventModeling'
    ],
    'Planning': ['gantt', 'journey', 'timeline', 'kanban'],
    'Analysis': ['mindmap', 'ishikawa', 'cynefin', 'wardley'],
  };
  String filter = 'All', query = '';
  bool list = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final strings = AppLocalizations.of(context)!;
    String l(String key) => chartLabel(strings, key);
    final catalog = chartCatalog(strings);
    final results = catalog.keys.where((id) {
      final category = categories[filter]!;
      if (category.isNotEmpty && !category.contains(id)) return false;
      final description = MermaidTemplates.getAllTypes(strings)
              .where((t) => t.id == id)
              .firstOrNull
              ?.description ??
          '';
      return '$id ${catalog[id]} $description'.toLowerCase().contains(query);
    }).toList();
    final recent = widget.recent.where(catalog.containsKey);
    Widget miniature(String id) {
      final diagram = MermaidDiagram(
          source: chartTemplate(id, strings),
          theme: diagramTheme(theme, id),
          errorBuilder: (_, e) => const Icon(Icons.analytics_outlined));
      return ExcludeSemantics(
          child: IgnorePointer(
              child: FittedBox(
                  fit: BoxFit.contain,
                  child:
                      id == 'ishikawa' ? spacedFishbone(diagram) : diagram)));
    }

    final w = MediaQuery.sizeOf(context).width;
    final scaled = MediaQuery.textScalerOf(context).scale(14);
    final columns = (w / math.max(155.0, scaled * 7)).floor().clamp(1, 8);
    return Scaffold(
        appBar: AppBar(
            scrolledUnderElevation: 0,
            title: ConstrainedText(l('New chart'), maxLines: 1),
            actions: [
              TextButton.icon(
                  onPressed: () => widget.choose(null),
                  icon: const Icon(Icons.code),
                  label: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: w * .3),
                      child: ConstrainedText(l('Paste code'), maxLines: 1)))
            ]),
        body: SafeArea(
            top: false,
            child: Padding(
                padding: EdgeInsets.symmetric(horizontal: w >= 700 ? 28 : 16),
                child: CustomScrollView(slivers: [
                  SliverToBoxAdapter(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        const SizedBox(height: 8),
                        TextField(
                            onChanged: (text) => setState(
                                () => query = text.toLowerCase().trim()),
                            decoration: InputDecoration(
                                filled: true,
                                fillColor: cs.surfaceContainerHigh,
                                prefixIcon: const Icon(Icons.search),
                                hint: ConstrainedText(l('Search charts'),
                                    maxLines: 1),
                                border: const OutlineInputBorder(
                                    borderSide: BorderSide.none,
                                    borderRadius: BorderRadius.all(
                                        Radius.circular(32))))),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: [
                              for (final name in categories.keys)
                                Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        end: 8),
                                    child: FilterChip(
                                        label: Text(l(name)),
                                        selected: filter == name,
                                        onSelected: (_) =>
                                            setState(() => filter = name)))
                            ])),
                        if (recent.isNotEmpty &&
                            query.isEmpty &&
                            filter == 'All') ...[
                          const SizedBox(height: 12),
                          Text(l('Recent'), style: theme.textTheme.titleMedium),
                          SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(children: [
                                for (final id in recent)
                                  TextButton.icon(
                                      onPressed: () => widget.choose(id),
                                      icon: SizedBox(
                                          width: 36,
                                          height: 32,
                                          child: miniature(id)),
                                      label: Text(catalog[id]!))
                              ]))
                        ],
                        Row(children: [
                          Flexible(
                              child: ConstrainedText(
                                  l(filter == 'All' ? 'All charts' : filter),
                                  maxLines: 1,
                                  style: theme.textTheme.titleMedium)),
                          const SizedBox(width: 8),
                          Text(results.length.toString()),
                          const Spacer(),
                          IconButton(
                              tooltip: list
                                  ? strings.fileManagerThumbnailView
                                  : strings.fileManagerListView,
                              onPressed: () => setState(() => list = !list),
                              icon: Icon(list
                                  ? Icons.grid_view
                                  : Icons.view_list_outlined))
                        ]),
                        if (results.isEmpty)
                          Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(l('No matches'),
                                  textAlign: TextAlign.center))
                      ])),
                  SliverPadding(
                      padding: const EdgeInsets.only(bottom: 16),
                      sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: list ? 1 : columns,
                                  mainAxisExtent:
                                      (list ? 60 : 120) + scaled * 2,
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 12),
                          itemCount: results.length,
                          itemBuilder: (context, index) {
                            final id = results[index];
                            final name = ConstrainedText(catalog[id]!,
                                maxLines: 1, style: theme.textTheme.labelLarge);
                            return Material(
                                color: cs.surfaceContainerLow,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    side: BorderSide(color: cs.outlineVariant)),
                                child: InkWell(
                                    key: ValueKey('chart-$id'),
                                    onTap: () => widget.choose(id),
                                    child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: list
                                            ? Row(children: [
                                                SizedBox(
                                                    width: 80,
                                                    height: 60,
                                                    child: miniature(id)),
                                                const SizedBox(width: 16),
                                                Expanded(child: name),
                                                const Icon(Icons.chevron_right)
                                              ])
                                            : Column(children: [
                                                Expanded(
                                                    child: SizedBox.expand(
                                                        child: miniature(id))),
                                                const SizedBox(height: 8),
                                                name
                                              ]))));
                          }))
                ]))));
  }
}
