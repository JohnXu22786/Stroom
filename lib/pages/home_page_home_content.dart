part of 'home_page.dart';

/// The centered dot and localized label shown in one home status item.
class HomeStatusLabel extends StatelessWidget {
  const HomeStatusLabel({
    super.key,
    required this.label,
    required this.dotColor,
  });

  final String label;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Center(
      child: IntrinsicWidth(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: ConstrainedText(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                softWrap: true,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aggregated task counts for the home status card.
///
/// Watches all three task providers plus flow executions and computes the
/// counts in one place: flow sub-tasks are excluded (they render inside
/// their flow card in the unified list) and each flow execution counts
/// once by its own status. All state is read fresh inside the provider
/// body — no closure-capture staleness. The result is a value-comparable
/// record, so the home page only rebuilds when a count actually changes,
/// not on every intermediate step update (e.g. updateStep running →
/// running on a different step index), keeping the GUI responsive during
/// CPU-bound extraction pipelines.
final homeStatusCountsProvider =
    Provider<({int inProgress, int completed, int failed})>((ref) {
  final bgTasks = ref.watch(backgroundTasksProvider);
  final catcatchTasks = ref.watch(catcatchTasksProvider);
  final synthesisTasks = ref.watch(taskListProvider);
  final flowExecutions = ref.watch(taskFlowExecutionsProvider);

  final flowSubTaskIds = <String>{
    for (final e in flowExecutions)
      for (final st in e.subTasks) st.subTaskId,
  };

  int inProgress = 0, completed = 0, failed = 0;

  void addStatus(String statusName) {
    if (statusName == 'running' ||
        statusName == 'paused' ||
        statusName == 'waiting') {
      inProgress++;
    } else if (statusName == 'completed') {
      completed++;
    } else if (statusName == 'failed') {
      failed++;
    }
  }

  void addTaskIfStandalone(String id, String statusName) {
    if (flowSubTaskIds.contains(id)) return;
    addStatus(statusName);
  }

  for (final t in bgTasks) {
    addTaskIfStandalone(t.id, t.status.name);
  }
  for (final t in catcatchTasks) {
    addTaskIfStandalone(t.id, t.status.name);
  }
  for (final t in synthesisTasks) {
    addTaskIfStandalone(t.id, t.status.name);
  }
  // Each flow execution is exactly one card in the unified task list —
  // count it once, matching what the user sees there.
  for (final e in flowExecutions) {
    addStatus(e.status.name);
  }

  return (inProgress: inProgress, completed: completed, failed: failed);
});

extension _HomePageHomeContentExt on _HomePageState {
  Widget _buildHomeContent() {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 680;
    final compact = wide && size.height < 500;
    final columns = switch (size.width) { < 320 => 2, < 360 => 3, _ => 4 };
    final theme = Theme.of(context);
    final counts = ref.watch(homeStatusCountsProvider);
    final flows = _buildTaskFlowCard(context, showShortcuts: wide && !compact);
    final gap = wide && !compact ? 24.0 : 12.0;
    final inset = wide && !compact
        ? 40.0
        : size.width < 360
            ? 12.0
            : 16.0;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(inset),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(textDirection: TextDirection.ltr, children: [
                  Icon(Icons.auto_awesome, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                      child: ConstrainedText('Stroom',
                          maxLines: 1,
                          style: theme.textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.bold))),
                  const SizedBox(width: 8),
                  _buildToolsViewToggle(),
                ]),
                SizedBox(height: gap),
                LayoutBuilder(builder: (context, constraints) {
                  // The navigation rail can grow substantially at large text scales.
                  final split = wide && constraints.maxWidth >= 480;
                  final available = constraints.maxWidth - gap;
                  final taskWidth =
                      split ? available * 10 / 17 : constraints.maxWidth;
                  final tasks = _buildStatusCard(context, counts.inProgress,
                      counts.completed, counts.failed,
                      compact: compact, width: taskWidth);
                  if (!split) {
                    return Column(
                        children: [tasks, SizedBox(height: gap), flows]);
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: taskWidth, child: tasks),
                        SizedBox(width: gap),
                        Expanded(child: flows)
                      ],
                    ),
                  );
                }),
                SizedBox(height: gap),
                ConstrainedText(AppLocalizations.of(context)!.homeAllTools,
                    maxLines: 2,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                LayoutBuilder(builder: (context, constraints) {
                  return _buildTools(columns,
                      wide: wide,
                      compact: compact,
                      cellWidth: constraints.maxWidth / columns);
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolsViewToggle() {
    final strings = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final icons = [Icons.grid_view_rounded, Icons.format_list_bulleted_rounded];
    final labels = [strings.homeToolsGridView, strings.homeToolsListView];
    return Material(
      color: theme.colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
            textDirection: TextDirection.ltr,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var index = 0; index < 2; index++)
                Semantics(
                  button: true,
                  selected: _toolsListView == (index == 1),
                  label: labels[index],
                  child: Tooltip(
                    message: labels[index],
                    child: InkWell(
                      key: ValueKey(index == 0
                          ? 'home-tools-grid-view'
                          : 'home-tools-list-view'),
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => _setToolsListView(index == 1),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: _toolsListView == (index == 1)
                              ? theme.colorScheme.onSurface
                                  .withValues(alpha: 0.11)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Icon(icons[index],
                            size: 20,
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ),
            ]),
      ),
    );
  }

  // Keep a single scrollable so drags starting on tools scroll the whole page.
  Widget _buildTools(int columns,
      {required bool wide, required bool compact, required double cellWidth}) {
    final strings = AppLocalizations.of(context)!;
    final tools = [
      (
        Icons.text_snippet,
        strings.homeOcrTitle,
        strings.homeOcrDescription,
        Colors.teal,
        const OcrPage()
      ),
      (
        Icons.multitrack_audio,
        strings.homeAsrTitle,
        strings.homeAsrDescription,
        Colors.deepPurple,
        const AsrPage()
      ),
      (
        Icons.language,
        strings.homeWebDownloadTitle,
        strings.homeWebDownloadDescription,
        Colors.purple,
        const CatCatchPage()
      ),
      (
        Icons.music_note,
        strings.homeAudioSeparationTitle,
        strings.homeAudioSeparationDescription,
        Colors.indigo,
        const AudioSeparationPage()
      ),
      (
        Icons.record_voice_over,
        strings.homeTtsTitle,
        strings.homeTtsDescription,
        Colors.cyan,
        const TTSCreatePage()
      ),
      (
        Icons.account_tree,
        strings.homeChartsTitle,
        strings.homeChartsDescription,
        Colors.orange,
        const MermaidChartPage()
      ),
      (
        Icons.functions,
        strings.homeMathTitle,
        strings.homeMathDescription,
        Colors.blue,
        const MathDrawingPage()
      ),
      (
        Icons.auto_stories,
        strings.homeAnkiTitle,
        strings.homeAnkiDescription,
        Colors.blueGrey,
        const AnkiDroidPage()
      ),
    ];
    final theme = Theme.of(context);
    final surface = theme.brightness == Brightness.dark
        ? theme.colorScheme.surfaceContainer
        : theme.colorScheme.surfaceContainerLowest;
    final radius = BorderRadius.circular(16);
    if (_toolsListView) {
      return Material(
        color: surface,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            children: [
              for (var index = 0; index < tools.length; index++) ...[
                if (index > 0)
                  Divider(
                    height: 1,
                    indent: 48,
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.55),
                  ),
                _buildToolListRow(tools[index], wide: wide),
              ],
            ],
          ),
        ),
      );
    }
    // Reserve at least three scaled ems beside the icon. If the rail
    // leaves less room, stack the contents without changing the columns.
    final em = MediaQuery.textScalerOf(context)
        .scale(theme.textTheme.labelLarge!.fontSize!);
    const horizontalInsets = 2 * (6 + 8) + 36 + 8;
    final inline = compact && cellWidth >= horizontalInsets + 3 * em;
    Widget tile(int index) {
      final (icon, label, _, accent, page) = tools[index];
      final color = theme.brightness == Brightness.dark
          ? accent.shade200
          : accent.shade800;
      final plate = Container(
        width: compact ? 36 : 52,
        height: compact ? 36 : 52,
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(compact ? 8 : 12)),
        child: Icon(icon, color: color, size: compact ? 20 : 24),
      );
      final title = ConstrainedText(label,
          maxLines: 2,
          softWrap: true,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelLarge
              ?.copyWith(color: theme.colorScheme.onSurface));
      final button = InkWell(
        borderRadius: radius,
        onTap: () =>
            Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
        child: Container(
          constraints: BoxConstraints(
              minHeight: compact
                  ? 76
                  : wide
                      ? 160
                      : 116),
          padding: EdgeInsets.symmetric(
              horizontal: wide ? 8 : 2,
              vertical: compact
                  ? 8
                  : wide
                      ? 32
                      : 12),
          child: inline
              ? Row(children: [
                  plate,
                  const SizedBox(width: 8),
                  Expanded(child: title)
                ])
              : Column(children: [plate, const SizedBox(height: 10), title]),
        ),
      );
      return wide
          ? Padding(
              padding: const EdgeInsets.all(6),
              child:
                  Material(color: surface, borderRadius: radius, child: button))
          : button;
    }

    final grid = Column(
      children: [
        for (var start = 0; start < tools.length; start += columns)
          IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                for (var i = start; i < start + columns; i++)
                  Expanded(
                      child:
                          i < tools.length ? tile(i) : const SizedBox.shrink()),
              ])),
      ],
    );
    if (wide) return grid;
    return Material(
        color: surface,
        borderRadius: radius,
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8), child: grid));
  }

  Widget _buildToolListRow(
      (IconData, String, String, MaterialColor, Widget) tool,
      {required bool wide}) {
    final (icon, label, description, accent, page) = tool;
    final theme = Theme.of(context);
    final color =
        theme.brightness == Brightness.dark ? accent.shade200 : accent.shade800;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () =>
          Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: wide ? 9 : 8, horizontal: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label,
                    softWrap: true,
                    style: theme.textTheme.labelLarge
                        ?.copyWith(color: theme.colorScheme.onSurface)),
                const SizedBox(height: 1),
                Text(description,
                    softWrap: true,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildTaskFlowCard(BuildContext context,
      {required bool showShortcuts}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final flows = ref.watch(taskFlowListProvider);
    final shortcuts =
        flows.where((flow) => flow.name.trim().isNotEmpty).take(2);
    final header = InkWell(
      onTap: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => const TaskFlowListPage())),
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Icon(Icons.account_tree, size: 22, color: cs.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                ConstrainedText(
                  AppLocalizations.of(context)!.homeTaskFlowTitle,
                  maxLines: 2,
                  style: theme.textTheme.titleMedium?.copyWith(
                      color: cs.onSurface, fontWeight: FontWeight.bold),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ConstrainedText('${flows.length}',
                      maxLines: 1,
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: cs.onSurfaceVariant)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right, color: cs.onSurfaceVariant, size: 20),
        ]),
      ),
    );
    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: !showShortcuts || shortcuts.isEmpty
          ? header
          : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              header,
              for (final flow in shortcuts) ...[
                Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: cs.outlineVariant.withValues(alpha: 0.55)),
                InkWell(
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => TaskFlowBuilderPage(
                              flowId: flow.id, startInRunMode: true))),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      child: Row(children: [
                        Expanded(
                            child: ConstrainedText(flow.name,
                                maxLines: 1,
                                style: theme.textTheme.bodyMedium
                                    ?.copyWith(color: cs.onSurfaceVariant))),
                        Icon(Icons.play_arrow,
                            size: 20, color: cs.onSurfaceVariant),
                      ])),
                ),
              ],
            ]),
    );
  }

  /// 构建扁平圆角框状态卡片
  Widget _buildStatusCard(BuildContext context, int inProgressCount,
      int completedCount, int failedCount,
      {required bool compact, required double width}) {
    final cs = Theme.of(context).colorScheme;

    Widget statusItem({
      required int count,
      required String label,
      required Color dotColor,
      required int tabIndex,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => UnifiedTaskListPage(initialTab: tabIndex),
              ),
            );
          },
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 4 : 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ConstrainedText(
                    '$count',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: compact ? 22 : 30,
                      fontWeight: FontWeight.bold,
                      color: cs.onSurface,
                      height: 1.1,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: HomeStatusLabel(label: label, dotColor: dotColor)),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, compact ? 6 : 12, 8, 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: Row(
                children: [
                  Expanded(
                      child: ConstrainedText(
                    AppLocalizations.of(context)!.homeRecentTasks,
                    maxLines: 1,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  )),
                  // Let the action use its natural width, reserving at least
                  // 48 dp for the heading after the card and header insets.
                  ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth:
                            (width - 20 - 48).clamp(0.0, double.infinity)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  const UnifiedTaskListPage(initialTab: 0))),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 6),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(
                              child: ConstrainedText.home(
                            text: AppLocalizations.of(context)!.homeViewAll,
                            textAlign: TextAlign.end,
                            marqueeTextAlign: TextAlign.end,
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(color: cs.primary),
                          )),
                          Icon(Icons.chevron_right,
                              size: 18, color: cs.primary),
                        ]),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            IntrinsicHeight(
                child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                statusItem(
                  count: inProgressCount,
                  label: AppLocalizations.of(context)!.statusInProgress,
                  dotColor: const Color(0xFFFF9800), // orange
                  tabIndex: 1,
                ),
                const VerticalDivider(width: 1, indent: 8, endIndent: 8),
                statusItem(
                  count: completedCount,
                  label: AppLocalizations.of(context)!.statusCompleted,
                  dotColor: const Color(0xFF4CAF50), // green
                  tabIndex: 2,
                ),
                const VerticalDivider(width: 1, indent: 8, endIndent: 8),
                statusItem(
                  count: failedCount,
                  label: AppLocalizations.of(context)!.statusFailed,
                  dotColor: const Color(0xFFF44336), // red
                  tabIndex: 3,
                ),
              ],
            )),
          ],
        ),
      ),
    );
  }
}
