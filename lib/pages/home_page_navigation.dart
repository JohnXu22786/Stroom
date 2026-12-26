part of 'home_page.dart';

/// Both navigation layouts use the same Phosphor assets and selection state.
class _HomeDestinationIcon extends StatelessWidget {
  const _HomeDestinationIcon({required this.page, required this.selected});

  final AppPage page;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const duration = Duration(milliseconds: 200);
    final icon = SvgPicture.asset(
      'assets/icons/phosphor/${page.name}_${selected ? 'fill' : 'regular'}.svg',
      key: ValueKey(selected),
      width: 24,
      height: 24,
      colorFilter: ColorFilter.mode(
          selected ? colors.onSurface : colors.onSurfaceVariant,
          BlendMode.srcIn),
      excludeFromSemantics: true,
    );
    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : duration,
      width: 66,
      height: 40,
      decoration: BoxDecoration(
        color: selected ? colors.surfaceContainerHighest : Colors.transparent,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Center(
        child: reduceMotion
            ? icon
            : AnimatedSwitcher(duration: duration, child: icon),
      ),
    );
  }
}

/// Icon-only bottom navigation using the Phosphor regular and fill designs.
class _HomeBottomNavigationBar extends StatelessWidget {
  const _HomeBottomNavigationBar({
    required this.selectedIndex,
    required this.labels,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final List<String> labels;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      child: SafeArea(
        child: SizedBox(
          height: 88,
          child: Semantics(
            key: const ValueKey('home-bottom-navigation'),
            role: SemanticsRole.tabBar,
            explicitChildNodes: true,
            container: true,
            child: Row(
              children: [
                for (var index = 0; index < labels.length; index++)
                  Expanded(
                    child: Semantics(
                      role: SemanticsRole.tab,
                      label: labels[index],
                      selected: selectedIndex == index,
                      button: true,
                      onTap: () => onDestinationSelected(index),
                      excludeSemantics: true,
                      child: InkResponse(
                        containedInkWell: true,
                        radius: 36,
                        onTap: () => onDestinationSelected(index),
                        child: Center(
                          child: _HomeDestinationIcon(
                              page: AppPage.values[index],
                              selected: selectedIndex == index),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension _HomePageNavigationExt on _HomePageState {
  /// 获取页面对应的标题
  String _getPageTitle(AppPage page) {
    switch (page) {
      case AppPage.home:
        return AppLocalizations.of(context)!.navHome;
      case AppPage.chat:
        return AppLocalizations.of(context)!.navChat;
      case AppPage.files:
        return AppLocalizations.of(context)!.navFiles;
      case AppPage.settings:
        return AppLocalizations.of(context)!.navSettings;
    }
  }

  /// Resets any open folder in the Files tabs to the Files page root.
  void _resetFilesFolders() {
    ref.read(filesPageCurrentFolderProvider.notifier).state = '';
    for (var tabIndex = 0; tabIndex < 4; tabIndex++) {
      ref.read(fileTabFolderResetSignalProvider(tabIndex).notifier).state++;
    }
  }

  void _selectDestination(int index) {
    final page = AppPage.values[index];
    if (page == ref.read(selectedPageProvider)) {
      if (page == AppPage.chat) {
        _resetChatNavigator();
      } else if (page == AppPage.files) {
        _resetFilesFolders();
      }
      return;
    }
    ref.read(selectedPageProvider.notifier).state = page;
    if (page == AppPage.files) {
      ref.read(filesRefreshSignalProvider.notifier).state++;
    }
  }

  Widget _buildNavigationRail(BuildContext context) {
    final selectedPage = ref.watch(selectedPageProvider);
    final colors = Theme.of(context).colorScheme;
    return NavigationRail(
      groupAlignment: 0,
      scrollable: true,
      useIndicator: false,
      backgroundColor: colors.surface,
      selectedLabelTextStyle: Theme.of(context)
          .textTheme
          .labelMedium
          ?.copyWith(color: colors.onSurface),
      unselectedLabelTextStyle: Theme.of(context)
          .textTheme
          .labelMedium
          ?.copyWith(color: colors.onSurfaceVariant),
      selectedIndex: selectedPage.index,
      onDestinationSelected: _selectDestination,
      labelType: NavigationRailLabelType.all,
      destinations: [
        for (final page in AppPage.values)
          NavigationRailDestination(
            icon: _HomeDestinationIcon(
                page: page, selected: page == selectedPage),
            label: _buildNavigationLabel(page),
          ),
      ],
    );
  }

  Widget _buildBottomNavigationBar(BuildContext context) {
    return _HomeBottomNavigationBar(
      selectedIndex: ref.watch(selectedPageProvider).index,
      labels: AppPage.values.map(_getPageTitle).toList(),
      onDestinationSelected: _selectDestination,
    );
  }

  Widget _buildNavigationLabel(AppPage page) {
    final title = _getPageTitle(page);
    return Semantics(
      label: title,
      excludeSemantics: true,
      // The rail gets unbounded width from the shell Row. Keep scaled
      // translations from squeezing the active page out of the viewport.
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width / 3),
        child: ConstrainedText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// 聊天标签页内容：嵌套导航器，以助手选择页为根路由。
  /// 用户流程：选择助手 → 选择话题 → 聊天页面。
  /// 切换其他标签页时该嵌套导航器及其中间路由栈保持不变（状态保留）；
  /// 再次点击对话标签（双击）时由 [_HomePageState._resetChatNavigator]
  /// 重置到根路由（助手选择页）。
  Widget _buildChatOrAssistantPage() {
    return Navigator(
      key: _chatNavigatorKey,
      initialRoute: '/assistant-selection',
      // Flutter 默认的 defaultGenerateInitialRoutes 会把带多段路径的
      // initialRoute 拆成祖先路由：'/' + '/assistant-selection'。而下面
      // onGenerateRoute 的 default 分支会把 '/' 也渲染成
      // AssistantSelectionPage，导致根路由之下还压着一个"幽灵"助手选择页。
      // 此时在助手选择页按返回键/双击对话标签会先弹掉顶层页面（带返回
      // 动画）却仍停在助手选择页（弹到了幽灵页），看起来返回无效；只有
      // 再按一次才会真正回到主页。这里只生成真正的根路由，保持路由栈为
      // 单根，返回/双击行为恢复预期。
      onGenerateInitialRoutes: (navigator, initialRoute) {
        // onGenerateRoute 的 switch 含 default 分支，对任意名称（含 null）
        // 都返回非空路由，因此这里不会返回 null。
        final route = navigator.widget.onGenerateRoute!(
          RouteSettings(name: initialRoute),
        );
        return [route!];
      },
      onGenerateRoute: (settings) {
        switch (settings.name) {
          case '/assistant-selection':
            return MaterialPageRoute(
              builder: (_) => const AssistantSelectionPage(),
              settings: settings,
            );
          case '/topic-selection':
            return MaterialPageRoute(
              builder: (_) => const TopicSelectionPage(),
              settings: settings,
            );
          case '/chat':
            return MaterialPageRoute(
              // Keep this const: whenever HomePage rebuilds (tab switch,
              // rotation, window resize, ...) this route builder re-runs
              // (Navigator.didUpdateWidget → changedExternalState → page
              // cache cleared). The const lets the framework's identical-
              // instance fast path skip rebuilding the whole chat page —
              // which would otherwise re-parse every visible markdown
              // message, a heavy cost on every rebuild. (HomePage itself
              // no longer rebuilds per keyboard frame — see home_page.dart
              // _isPortrait.)
              builder: (_) => const ChatPage(),
              settings: settings,
            );
          default:
            return MaterialPageRoute(
              builder: (_) => const AssistantSelectionPage(),
              settings: settings,
            );
        }
      },
    );
  }

  /// 构建页面内容
  Widget _buildPageContent(AppPage page) {
    switch (page) {
      case AppPage.home:
        return TickerMode(
          enabled: ref.read(selectedPageProvider) == AppPage.home &&
              TickerMode.of(context),
          child: _buildHomeContent(),
        );
      case AppPage.chat:
        return _buildChatOrAssistantPage();
      case AppPage.files:
        return const FilesPage();
      case AppPage.settings:
        return const SettingsPage();
    }
  }
}
