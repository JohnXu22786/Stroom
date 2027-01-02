part of 'mermaid_chart_page.dart';

typedef _Action = ({String title, IconData icon, VoidCallback run});

class _VisualCanvas extends StatefulWidget {
  const _VisualCanvas(
      {required this.source,
      required this.locked,
      required this.change,
      required this.check,
      required this.undo,
      required this.redo,
      required this.code});
  final String source;
  final bool Function() locked;
  final ValueChanged<String> change, check;
  final VoidCallback? undo, redo;
  final VoidCallback code;
  @override
  State<_VisualCanvas> createState() => _VisualCanvasState();
}

class _VisualCanvasState extends State<_VisualCanvas> {
  late ChartDocument doc;
  FlowDocument? flow;
  bool _weekly = false;
  String? selectedNode;
  int? selectedEdge;
  AppLocalizations get strings => AppLocalizations.of(context)!;
  String l(String key) => chartLabel(strings, key);
  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_VisualCanvas old) {
    super.didUpdateWidget(old);
    if (old.source != widget.source) _read();
  }

  void _read() {
    doc = ChartDocument(widget.source);
    flow = doc.type == 'flowchart' ? FlowDocument(widget.source) : null;
  }

  void _apply(String source) {
    if (widget.locked()) return;
    widget.check(source);
    if (flow == null
        ? !ChartDocument(source).supportsVisual
        : !FlowDocument(source).editable) throw const FormatException();
    widget.change(source);
  }

  Future<T?> _sheet<T>(Widget child, {bool form = false}) {
    if (widget.locked()) return Future.value();
    return showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: modalBottomSheetWidthConstraints(context),
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (ctx) {
          final media = MediaQuery.of(ctx);
          return Padding(
              padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
              child: SafeArea(
                  top: false,
                  child: ConstrainedBox(
                      constraints: BoxConstraints(
                          maxHeight: math.min(
                              640,
                              math.max(
                                  0,
                                  (media.size.height -
                                          media.viewInsets.bottom) *
                                      .8))),
                      child: form
                          ? LayoutBuilder(
                              builder: (context, bounds) =>
                                  SingleChildScrollView(
                                      padding: const EdgeInsets.all(16),
                                      child: ConstrainedBox(
                                          constraints: BoxConstraints(
                                              maxHeight: math.max(
                                                  180, bounds.maxHeight - 32)),
                                          child: child)))
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: child))));
        });
  }

  Future<void> _list(List<_Action> actions) async {
    final result =
        await _sheet<_Action>(Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
            child: ConstrainedText(l('Edit items'),
                maxLines: 1, style: Theme.of(context).textTheme.titleMedium)),
        const CloseButton()
      ]),
      for (final a in actions)
        ListTile(
            leading: Icon(a.icon),
            title: ConstrainedText(a.title, maxLines: 1),
            onTap: () => Navigator.pop(context, a))
    ]));
    if (mounted) result?.run();
  }

  Future<void> _form(String title, Map<String, String> defaults,
      String Function(List<String>) save,
      {bool protected = false,
      String? readOnlyField,
      String Function(String)? nodeColor,
      String? node,
      int? edge,
      String Function()? delete,
      Map<String, Map<String, String>> options = const {},
      Map<String, Color> swatches = const {},
      List<_Action> more = const []}) async {
    if (node != null || edge != null) {
      setState(() {
        selectedNode = node;
        selectedEdge = edge;
      });
    }
    final endpoint = edge == null ? null : flow!.edges[edge];
    final selection = endpoint == null
        ? node
        : '${endpoint.from} → ${endpoint.to} · ${edge! + 1}';
    final values = Map.of(defaults);
    final fieldKeys = {for (final key in values.keys) key: GlobalKey()};
    int dateRevision = 0;
    String? invalid;
    String? error;
    final result =
        await _sheet<_Action>(StatefulBuilder(builder: (ctx, update) {
      void submit(String Function() build, [_Action? next]) {
        try {
          if (next == null ||
              values.keys.any((k) => values[k] != defaults[k])) {
            _apply(build());
          }
          Navigator.pop(ctx, next);
        } catch (failure) {
          final changed =
              values.keys.where((key) => values[key] != defaults[key]);
          final key = failure is ChartFieldException
              ? failure.field
              : changed.length == 1
                  ? changed.first
                  : null;
          update(() {
            invalid = fieldKeys.containsKey(key) && !options.containsKey(key)
                ? key
                : null;
            final id =
                failure is ChartFieldException ? failure.conflictingId : null;
            error = invalid != null
                ? null
                : id == null
                    ? l('Check fields')
                    : '${l("Rename task ID")} · $id';
          });
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final field = fieldKeys[invalid]?.currentContext;
            if (field != null) Scrollable.ensureVisible(field, alignment: .5);
          });
        }
      }

      return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
                child: Container(
                    height: 4,
                    width: 32,
                    decoration: BoxDecoration(
                        color: Theme.of(ctx).colorScheme.outline,
                        borderRadius: BorderRadius.circular(8)))),
            Row(children: [
              Expanded(
                  child: ConstrainedText(
                      selection == null ? l(title) : '${l(title)} · $selection',
                      maxLines: 1,
                      style: Theme.of(ctx).textTheme.titleMedium)),
              if (protected)
                Tooltip(
                    message: l('Protected item'),
                    child: const Icon(Icons.lock_outline)),
              if (delete != null)
                IconButton(
                    tooltip: strings.delete,
                    icon: const Icon(Icons.delete_outline),
                    color: Theme.of(ctx).colorScheme.error,
                    onPressed: () => submit(delete)),
              const CloseButton(),
              ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(ctx).width * .26),
                  child: TextButton(
                      onPressed: () =>
                          submit(() => save(values.values.toList())),
                      child: ConstrainedText(strings.ocrReorderDone,
                          maxLines: 1))),
            ]),
            if (error != null)
              Semantics(
                  liveRegion: true,
                  child: ConstrainedText(error!,
                      maxLines: 2,
                      style:
                          TextStyle(color: Theme.of(ctx).colorScheme.error))),
            Flexible(
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                  for (final key in values.keys)
                    Padding(
                        key: fieldKeys[key],
                        padding: const EdgeInsets.only(top: 12),
                        child: options.containsKey(key)
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                    Text(l(key),
                                        style:
                                            Theme.of(ctx).textTheme.labelLarge),
                                    Wrap(spacing: 8, children: [
                                      for (final opt in options[key]!.entries)
                                        ChoiceChip(
                                            avatar: key == 'Color' &&
                                                    swatches[opt.key] != null
                                                ? CircleAvatar(
                                                    backgroundColor:
                                                        swatches[opt.key])
                                                : null,
                                            label: ConstrainedText(opt.value,
                                                maxLines: 1),
                                            selected: values[key] == opt.key,
                                            onSelected: (_) => update(() {
                                                  values[key] = opt.key;
                                                  if (key == 'Node' &&
                                                      nodeColor != null)
                                                    values['Color'] =
                                                        nodeColor(opt.key);
                                                }))
                                    ])
                                  ])
                            : TextFormField(
                                key: ValueKey(key == 'Start' || key == 'Date'
                                    ? '$key-$dateRevision'
                                    : key),
                                initialValue: values[key],
                                readOnly: key == readOnlyField,
                                textInputAction: key == values.keys.last
                                    ? TextInputAction.done
                                    : TextInputAction.next,
                                onFieldSubmitted: key == values.keys.last
                                    ? (_) => submit(
                                        () => save(values.values.toList()))
                                    : null,
                                onChanged: (v) => values[key] = v.trim(),
                                decoration: InputDecoration(
                                    helperText: key == readOnlyField
                                        ? l('Referenced value')
                                        : null,
                                    helperMaxLines: 3,
                                    errorMaxLines: 3,
                                    errorText: invalid == key
                                        ? '${l(key)} · ${l("Check fields")}'
                                        : null,
                                    suffixIcon: doc.type == 'gantt' &&
                                            (key == 'Start' || key == 'Date')
                                        ? IconButton(
                                            tooltip: l('Date'),
                                            icon: const Icon(
                                                Icons.calendar_month),
                                            onPressed: () async {
                                              final found =
                                                  ChartDocument.ganttDate(
                                                      values[key]!);
                                              final date = await showDatePicker(
                                                  context: ctx,
                                                  initialDate: found != null &&
                                                          found.year >= 1900 &&
                                                          found.year <= 2200
                                                      ? found
                                                      : DateTime.now(),
                                                  firstDate: DateTime(1900),
                                                  lastDate:
                                                      DateTime(2200, 12, 31));
                                              if (date != null && ctx.mounted)
                                                update(() {
                                                  dateRevision++;
                                                  invalid = null;
                                                  values[key] = date
                                                      .toIso8601String()
                                                      .split('T')
                                                      .first;
                                                });
                                            })
                                        : null,
                                    label: ConstrainedText(l(key), maxLines: 1),
                                    border: const OutlineInputBorder()))),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final a in more)
                      TextButton.icon(
                          onPressed: () =>
                              submit(() => save(values.values.toList()), a),
                          icon: Icon(a.icon),
                          label: ConstrainedText(a.title, maxLines: 1))
                  ])
                ]))),
          ]);
    }), form: true);
    if (mounted && selection != null)
      setState(() {
        selectedNode = null;
        selectedEdge = null;
      });
    if (mounted && result != null) {
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) result.run();
    }
  }

  Map<String, String> get _names => {
        for (final entry in flow!.nodes.entries)
          entry.key: '${entry.value.label} · ${entry.key}'
      };
  void _node({String? id, String? from, String kind = 'step'}) {
    final f = flow!;
    final n = f.nodes[id];
    _form(
        n == null
            ? (kind == 'decision' ? 'Add decision' : 'Add step')
            : 'Edit node',
        {'Node name': n?.label ?? '', 'Node type': n?.kind ?? kind},
        (v) => id == null
            ? f.add(v[0], v[1], from: from)
            : f.rename(id, v[0], v[1]),
        node: id,
        delete: id == null ? null : () => f.removeNode(id),
        options: {
          'Node type': {
            'step': l('Step'),
            'decision': l('Decision'),
            'start': l('Start'),
            'end': l('End')
          }
        },
        more: _nodeActions(id));
  }

  List<_Action> _nodeActions(String? id) => id == null
      ? []
      : [
          (
            title: l('Add branch'),
            icon: Icons.call_split,
            run: () => _node(from: id)
          ),
          (
            title: l('Connect'),
            icon: Icons.arrow_forward,
            run: () => _connect(id)
          ),
          (
            title: l('Style'),
            icon: Icons.palette_outlined,
            run: () => _style(id)
          )
        ];

  void _connect([String? from]) {
    final f = flow!;
    final targets = _names;
    _form(
        'Connect',
        {
          'From': from ?? targets.keys.first,
          'To': targets.keys.last,
          'Label': ''
        },
        (v) => f.connect(v[0], v[1], v[2]),
        options: {'From': targets, 'To': targets});
  }

  void _edge(int index) {
    final f = flow!;
    if (index < 0 || index >= f.edges.length) return;
    _form('Edge', {'Label': f.edges[index].label},
        (v) => f.edgeLabel(index, v[0]),
        edge: index, delete: () => f.removeEdge(index));
  }

  void _style([String? id]) {
    final f = flow!;
    final cs = Theme.of(context).colorScheme;
    String hex(Color color) =>
        '#${color.toARGB32().toRadixString(16).substring(2)}';
    final colors = {
      '1': (cs.primaryContainer, cs.onPrimaryContainer),
      '2': (cs.tertiaryContainer, cs.onTertiaryContainer),
      '3': (cs.errorContainer, cs.onErrorContainer),
      '4': (cs.secondaryContainer, cs.onSecondaryContainer)
    };
    String savedColor(String node) {
      final line = f.styles[node];
      if (line == null) return '1';
      for (final pair in colors.entries) {
        final spec = 'fill:${hex(pair.value.$1)},color:${hex(pair.value.$2)}';
        if (f.lines[line].trim().toLowerCase().endsWith(spec)) return pair.key;
      }
      return '';
    }

    final initial = id ?? f.nodes.keys.first;
    _form('Style', {'Node': initial, 'Color': savedColor(initial)}, (v) {
      if (v[1].isEmpty ||
          f.styles.containsKey(v.first) && savedColor(v.first) == v[1])
        return f.code;
      final pair = colors[v[1]]!;
      return f.color(v[0], hex(pair.$1), hex(pair.$2));
    }, nodeColor: savedColor, swatches: {
      for (final item in colors.entries) item.key: item.value.$1
    }, options: {
      'Node': _names,
      'Color': {for (final i in colors.keys) i: '${l("Color")} $i'}
    });
  }

  void _entry(ChartRule rule, [ChartEntry? entry]) {
    final values = entry == null
        ? Map.of(rule.defaults)
        : Map<String, String>.fromIterables(rule.defaults.keys, entry.values);
    final endpoints = doc.participants;
    if (entry == null && endpoints.isNotEmpty && values.containsKey('From')) {
      final pair = endpoints.keys.take(2);
      final reply = rule.label == 'Reply';
      values['From'] = reply ? pair.last : pair.first;
      values['To'] = reply ? pair.first : pair.last;
    }
    final locked = entry != null && !doc.canDelete(entry);
    final chooseColumn =
        doc.type == 'kanban' && entry == null && doc.columns.isNotEmpty;
    _form(
        entry == null ? rule.label : 'Edit',
        {...values, if (chooseColumn) 'Group': doc.columns.keys.last},
        (v) => doc.apply(rule, v.take(values.length).toList(),
            entry: entry, column: chooseColumn ? v.last : null),
        protected: locked,
        readOnlyField: entry == null ? null : doc.readOnlyField(entry),
        delete: entry == null || locked ? null : () => doc.delete(entry),
        more: entry != null && (doc.type == 'mindmap' || doc.type == 'ishikawa')
            ? [
                for (final child in [true, if (doc.canAddSibling(entry)) false])
                  (
                    title: l(child ? 'Child' : 'Sibling'),
                    icon: child ? Icons.subdirectory_arrow_right : Icons.add,
                    run: () => _form(child ? 'Child' : 'Sibling', {'Name': ''},
                        (v) => doc.relative(entry, v[0], child: child))
                  )
              ]
            : [],
        options: {
          if (endpoints.isNotEmpty)
            for (final key in ['From', 'To']) key: endpoints,
          if (doc.type == 'block' && rule.label == 'Connect') ...{
            'From': {for (final id in doc.blockSources) id: id},
            'To': {for (final id in doc.blockIds) id: id},
          },
          if (rule.label == 'Connection')
            for (final key in ['From service', 'To service'])
              key: {for (final id in architectureIds(doc.code)) id: id},
          if (chooseColumn) 'Group': {for (final c in doc.columns.keys) c: c},
          if (values.containsKey('Owner'))
            'Owner': {
              for (final owner in doc.blocks.keys)
                if (entry == null || values['Owner'] == owner) owner: owner
            },
          if (values.containsKey('Kind'))
            'Kind': {'line': l('Line'), 'bar': l('Bar')},
          for (final side in ['From side', 'To side'])
            if (values.containsKey(side))
              side: const {'L': '←', 'T': '↑', 'R': '→', 'B': '↓'},
          if (doc.type == 'eventModeling' && values.containsKey('Type'))
            'Type': {
              'ui': 'UI',
              'cmd': l('Command'),
              'evt': l('Event'),
              'pcr': l('Processor'),
              'rmo': l('Read model')
            },
        });
  }

  void _try(String source) {
    try {
      _apply(source);
    } catch (_) {
      StroomFeedback.show(context,
          content: Text(l('Check fields')), kind: IslandFeedbackKind.warning);
    }
  }

  void _togglePieData() => _try(doc.togglePieData());

  List<_Action> _actions() {
    final f = flow;
    if (f != null)
      return [
        (
          title: l('Add step'),
          icon: Icons.add_box_outlined,
          run: () => _node()
        ),
        (
          title: l('Add decision'),
          icon: Icons.call_split,
          run: () => _node(kind: 'decision')
        ),
        if (f.nodes.isNotEmpty) ...[
          (
            title: l('Connect'),
            icon: Icons.trending_flat,
            run: () => _connect()
          ),
          (
            title: l('Style'),
            icon: Icons.format_color_fill_outlined,
            run: () => _style()
          ),
        ]
      ];
    return [
      for (final r in doc.rules.where((r) => r.add))
        (
          title: l(r.label),
          icon: switch (r.label) {
            'Section' => Icons.create_new_folder_outlined,
            'Task' => Icons.add_task,
            'Milestone' => Icons.flag_outlined,
            _ => Icons.add_chart
          },
          run: () => _entry(r)
        ),
      if (doc.type == 'gantt' &&
          doc.entries.any((e) => ['Task', 'Milestone'].contains(e.rule.label)))
        (
          title: l('Date'),
          icon: Icons.calendar_month,
          run: () => _list([
                for (final e in doc.entries
                    .where((e) => ['Task', 'Milestone'].contains(e.rule.label)))
                  (
                    title: e.values.join(' · '),
                    icon: Icons.calendar_month,
                    run: () => _entry(e.rule, e)
                  )
              ])
        ),
      if (doc.type == 'pie') ...[
        if (doc.canSortPie)
          (
            title: l('Sort'),
            icon: Icons.sort,
            run: () {
              final data =
                  doc.entries.where((e) => e.rule.label == 'Add data').toList();
              final sorted = [...data]..sort((a, b) =>
                  double.parse(b.values.last)
                      .compareTo(double.parse(a.values.last)));
              final old = doc.code.split('\n');
              final lines = [...old];
              for (int i = 0; i < data.length; i++) {
                lines[data[i].index] = old[sorted[i].index];
              }
              _try(lines.join('\n'));
            }
          ),
        (
          title: l(doc.pieDataShown ? 'Hide values' : 'Show values'),
          icon: Icons.percent,
          run: _togglePieData
        ),
        (
          title: l('Color'),
          icon: Icons.palette_outlined,
          run: () {
            const palettes = ['default', 'forest', 'neutral', 'dark'];
            _form('Color', {'Color': doc.currentPieOption('theme', palettes)},
                (v) => doc.pieOption('theme', v.first),
                options: {
                  'Color': {for (final name in palettes) name: l(name)}
                },
                swatches: {
                  for (final name in palettes)
                    name: Color(core.MermaidTheme.named(name).pie.first.value)
                });
          }
        )
      ]
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final f = flow;
    final editable = f?.editable ?? doc.supportsVisual;
    final actions = _actions();
    const positions = ['right', 'left', 'top', 'bottom'];
    final pie = editable && doc.type == 'pie';
    final calendar = editable && doc.schedule.isNotEmpty;
    final palette = pie
        ? core.Mermaid(
                measurer: const FlutterTextMeasurer(),
                theme: MaterialMermaidTheme.fromTheme(theme))
            .themeFor(doc.code)
            .pie
        : null;
    final entries = !editable
        ? <_Action>[]
        : <_Action>[
            if (f != null) ...[
              for (final n in f.nodes.entries)
                (
                  title: '${n.value.label} · ${n.key}',
                  icon: Icons.account_tree_outlined,
                  run: () => _node(id: n.key)
                ),
              for (final pair in f.edges.indexed)
                (
                  title: '${pair.$2.from} → ${pair.$2.to}  ${pair.$2.label}',
                  icon: Icons.arrow_forward,
                  run: () => _edge(pair.$1)
                )
            ] else
              for (final e in doc.entries)
                (
                  title: doc.type == 'sequenceDiagram' && e.values.length == 3
                      ? [
                          ...e.values
                              .take(2)
                              .map((id) => doc.participants[id] ?? id),
                          e.values.last
                        ].join(' · ')
                      : e.values.join(' · '),
                  icon: Icons.edit_outlined,
                  run: () => _entry(e.rule, e)
                )
          ];
    return LayoutBuilder(builder: (context, bounds) {
      final small = bounds.maxHeight < 280;
      final scale = MediaQuery.textScalerOf(context).scale(14);
      return Column(children: [
        Row(children: [
          if (editable && f != null)
            Flexible(child: _flowDirection(context, f, _try)),
          if (pie)
            Flexible(
                child: TextButton.icon(
                    icon: const Icon(Icons.legend_toggle),
                    label: ConstrainedText(l('Legend'), maxLines: 1),
                    onPressed: () => _form(
                        'Legend',
                        {
                          'Legend':
                              doc.currentPieOption('legendPosition', positions)
                        },
                        (v) => doc.pieOption('legendPosition', v.first),
                        options: {
                          'Legend': {for (final p in positions) p: l(p)}
                        })))
          else if (calendar)
            Flexible(
                child: TextButton.icon(
              icon: Icon(_weekly
                  ? Icons.view_timeline_outlined
                  : Icons.calendar_view_week),
              label: ConstrainedText(
                  _weekly
                      ? EditorMode.preview.label(strings)
                      : strings.appLogDays(7),
                  maxLines: 1),
              onPressed: () => setState(() => _weekly = !_weekly),
            ))
          else if (editable && f == null)
            Flexible(
                child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: ConstrainedText(chartCatalog(strings)[doc.type]!,
                        maxLines: 1, style: theme.textTheme.titleSmall))),
          if (f != null) const Spacer(),
          if (editable && entries.isNotEmpty && f == null)
            Expanded(
                child: TextButton.icon(
                    onPressed: () => _list(entries),
                    icon: const Icon(Icons.edit_outlined),
                    label: ConstrainedText(l("Edit items"), maxLines: 1)))
          else if (editable && entries.isNotEmpty)
            IconButton(
                onPressed: () => _list(entries),
                tooltip: l('Edit items'),
                icon: const Icon(Icons.list_alt)),
          IconButton(
              tooltip: l('Undo'),
              onPressed: widget.undo,
              icon: const Icon(Icons.undo)),
          IconButton(
              tooltip: l('Redo'),
              onPressed: widget.redo,
              icon: const Icon(Icons.redo)),
        ]),
        Expanded(
            child: calendar && _weekly
                ? _ScheduleCalendar(
                    items: doc.schedule, edit: (e) => _entry(e.rule, e))
                : MermaidCanvas(
                    source: widget.source,
                    editor: true,
                    selectedNode: selectedNode,
                    selectedEdge: selectedEdge,
                    showZoomControls: !small,
                    onNodeTap: !editable || f == null
                        ? null
                        : (id, _) {
                            if (f.nodes.containsKey(id)) {
                              _node(id: id);
                            }
                          },
                    onEdgeTap: !editable || f == null
                        ? null
                        : (a, b, i) {
                            if (i < 0 || i >= f.edges.length) return;
                            final edge = f.edges[i];
                            if (edge.from == a && edge.to == b) _edge(i);
                          })),
        if (f == null && entries.isNotEmpty && !small && !(calendar && _weekly))
          SizedBox(
              height: math.min(bounds.maxHeight * .28, 220.0),
              child: ListView.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, i) => ListTile(
                      leading: palette != null &&
                              doc.entries[i].rule.label == 'Add data'
                          ? Icon(Icons.circle,
                              color: Color(palette[doc.sliceIndex(
                                          doc.entries[i].values.first) %
                                      palette.length]
                                  .value))
                          : null,
                      onTap: entries[i].run,
                      title: ConstrainedText(entries[i].title, maxLines: 1),
                      trailing: const Icon(Icons.chevron_right)))),
        if (!editable)
          TextButton(
              onPressed: widget.code,
              child: ConstrainedText(l('Code only'), maxLines: 1))
        else
          Material(
              color: cs.surfaceContainer,
              child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (final a in actions)
                      SizedBox(
                          width: math.max(math.max(86, scale * 5),
                              bounds.maxWidth / actions.length),
                          child: Semantics(
                              button: true,
                              toggled: a.run == _togglePieData
                                  ? doc.pieDataShown
                                  : null,
                              child: InkWell(
                                  onTap: a.run,
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 12),
                                      child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(a.icon, color: cs.primary),
                                            const SizedBox(height: 5),
                                            ConstrainedText(a.title,
                                                maxLines: 1,
                                                style:
                                                    theme.textTheme.labelMedium)
                                          ])))))
                  ])))
      ]);
    });
  }
}

Widget _flowDirection(
    BuildContext context, FlowDocument f, ValueChanged<String> apply,
    {bool compact = false}) {
  final theme = Theme.of(context);
  final cs = theme.colorScheme;
  String l(String key) => chartLabel(AppLocalizations.of(context)!, key);
  const directions = {
    'TD': 'Top to bottom',
    'LR': 'Left to right',
    'BT': 'Bottom to top',
    'RL': 'Right to left'
  };
  final current = f.layout == 'TB' ? 'TD' : f.layout;
  return PopupMenuButton<String>(
      tooltip: l('Direction'),
      onSelected: (v) => apply(f.direction(v)),
      itemBuilder: (_) => [
            for (final d in directions.entries)
              PopupMenuItem(
                  value: d.key,
                  child: Semantics(
                      selected: d.key == current,
                      child: Row(children: [
                        Expanded(
                            child: ConstrainedText(l(d.value), maxLines: 1)),
                        if (d.key == current)
                          Icon(Icons.check, size: 18, color: cs.primary)
                      ])))
          ],
      child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Semantics(
                value: compact ? l(directions[current]!) : null,
                child: Icon(
                    switch (f.layout) {
                      'LR' => Icons.east,
                      'RL' => Icons.west,
                      'BT' => Icons.north,
                      _ => Icons.south
                    },
                    color: cs.primary)),
            if (!compact) const SizedBox(width: 6),
            if (!compact)
              Flexible(
                  child: ConstrainedText(
                      l(directions[f.layout] ?? 'Top to bottom'),
                      maxLines: 1,
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: cs.primary)))
          ])));
}

class _ScheduleCalendar extends StatefulWidget {
  const _ScheduleCalendar({required this.items, required this.edit});
  final List<ScheduleItem> items;
  final ValueChanged<ChartEntry> edit;

  @override
  State<_ScheduleCalendar> createState() => _ScheduleCalendarState();
}

class _ScheduleCalendarState extends State<_ScheduleCalendar> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final dates = MaterialLocalizations.of(context);
    final strings = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    int monthOf(DateTime d) => d.year * 12 + d.month - 1;
    final first = widget.items.map((t) => monthOf(t.start)).reduce(math.min);
    final last = widget.items
        .map((t) => monthOf(t.end.isAfter(t.start)
            ? t.end.subtract(const Duration(days: 1))
            : t.start))
        .reduce(math.max);
    final current = (_selected ?? first).clamp(first, last);
    final start = DateTime.utc(current ~/ 12, current % 12 + 1);
    final end = DateTime.utc(start.year, start.month + 1);
    final days = end.difference(start).inDays;
    final visible = widget.items.where((t) =>
        t.start.isBefore(end) && (t.end.isAfter(start) || t.start == start));
    Widget row(Widget label, Widget chart) => Row(children: [
          Expanded(flex: 2, child: label),
          Expanded(flex: 5, child: chart)
        ]);
    return ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          Row(children: [
            IconButton(
                tooltip: dates.previousMonthTooltip,
                icon: const Icon(Icons.chevron_left),
                onPressed: current > first
                    ? () => setState(() => _selected = current - 1)
                    : null),
            Expanded(
                child: ConstrainedText(dates.formatMonthYear(start),
                    textAlign: TextAlign.center, maxLines: 1)),
            IconButton(
                tooltip: dates.nextMonthTooltip,
                icon: const Icon(Icons.chevron_right),
                onPressed: current < last
                    ? () => setState(() => _selected = current + 1)
                    : null),
          ]),
          row(
              ConstrainedText(chartLabel(strings, 'Task'), maxLines: 1),
              Row(children: [
                for (int day = 1; day <= days; day += 7)
                  Expanded(
                      flex: math.min(7, days - day + 1),
                      child: ConstrainedText(dates.formatDecimal(day),
                          maxLines: 1))
              ])),
          const Divider(),
          if (visible.isEmpty)
            Center(
                child: Icon(Icons.event_busy,
                    semanticLabel: '${chartLabel(strings, 'Task')} · 0')),
          for (final item in visible)
            Builder(builder: (context) {
              final offset =
                  item.start.difference(start).inDays.clamp(0, days - 1);
              final finish =
                  item.end.difference(start).inDays.clamp(offset + 1, days);
              final length = item.end.difference(item.start).inDays;
              final label = length == 0
                  ? chartLabel(strings, 'Milestone')
                  : strings.appLogDays(length);
              final color =
                  item.entry.index.isEven ? scheme.primary : scheme.tertiary;
              final text = item.entry.index.isEven
                  ? scheme.onPrimary
                  : scheme.onTertiary;
              return Tooltip(
                  message:
                      '${item.entry.values.first} · ${dates.formatMediumDate(item.start)} · $label',
                  child: InkWell(
                      onTap: () => widget.edit(item.entry),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: row(
                              ConstrainedText(item.entry.values.first,
                                  maxLines: 2),
                              Row(children: [
                                if (offset > 0) Spacer(flex: offset),
                                Expanded(
                                    flex: finish - offset,
                                    child: Container(
                                        constraints:
                                            const BoxConstraints(minHeight: 32),
                                        decoration: BoxDecoration(
                                            color: color,
                                            borderRadius:
                                                BorderRadius.circular(6)),
                                        alignment: Alignment.center,
                                        child: length == 0
                                            ? Icon(Icons.flag,
                                                size: 12, color: text)
                                            : ConstrainedText(label,
                                                maxLines: 1,
                                                style:
                                                    TextStyle(color: text)))),
                                if (finish < days) Spacer(flex: days - finish)
                              ])))));
            })
        ]);
  }
}
