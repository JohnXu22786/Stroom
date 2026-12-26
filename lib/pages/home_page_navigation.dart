part of 'home_page.dart';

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

  static const _iconNames = ['home', 'chat', 'files', 'settings'];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 200);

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
                          child: AnimatedContainer(
                            duration: duration,
                            width: 66,
                            height: 40,
                            decoration: BoxDecoration(
                              color: selectedIndex == index
                                  ? colors.surfaceContainerHighest
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Center(
                              child: AnimatedSwitcher(
                                duration: duration,
                                child: SvgPicture.asset(
                                  'assets/icons/phosphor/${_iconNames[index]}_${selectedIndex == index ? 'fill' : 'regular'}.svg',
                                  key: ValueKey('$index-$selectedIndex'),
                                  width: 24,
                                  height: 24,
                                  colorFilter: ColorFilter.mode(
                                    selectedIndex == index
                                        ? colors.onSurface
                                        : colors.onSurfaceVariant,
                                    BlendMode.srcIn,
                                  ),
                                  semanticsLabel: labels[index],
                                ),
                              ),
                            ),
                          ),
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
  /// 获取页面对应的图标
  IconData _getPageIcon(AppPage page) {
    switch (page) {
      case AppPage.home:
        return Icons.home;
      case AppPage.chat:
        return Icons.chat_bubble_outline;
      case AppPage.files:
        return Icons.folder_outlined;
      case AppPage.settings:
        return Icons.settings;
    }
  }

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

  /// 构建侧边栏导航（用于较宽的横向屏幕）
  Widget _buildNavigationRail(BuildContext context) {
    final selectedPage = ref.watch(selectedPageProvider);

    return NavigationRail(
      groupAlignment: 0.0,
      selectedIndex: selectedPage.index,
      onDestinationSelected: (index) {
        final newPage = AppPage.values[index];
        final currentPage = ref.read(selectedPageProvider);
        if (newPage == currentPage) {
          // Double-tap on same page → go to page's home/main state
          if (newPage == AppPage.chat) {
            _resetChatNavigator();
          } else if (newPage == AppPage.files) {
            _resetFilesFolders();
          }
        } else {
          // Different page → switch, preserving state
          ref.read(selectedPageProvider.notifier).state = newPage;
          // Auto-refresh when entering files page
          if (newPage == AppPage.files) {
            ref.read(filesRefreshSignalProvider.notifier).state++;
          }
        }
      },
      labelType: NavigationRailLabelType.all,
      destinations: [
        NavigationRailDestination(
          icon: Icon(_getPageIcon(AppPage.home)),
          selectedIcon: Icon(
            _getPageIcon(AppPage.home),
            color: Theme.of(context).colorScheme.primary,
          ),
          label: _buildNavigationLabel(AppPage.home),
        ),
        NavigationRailDestination(
          icon: Icon(_getPageIcon(AppPage.chat)),
          selectedIcon: Icon(
            _getPageIcon(AppPage.chat),
            color: Theme.of(context).colorScheme.primary,
          ),
          label: _buildNavigationLabel(AppPage.chat),
        ),
        NavigationRailDestination(
          icon: Icon(_getPageIcon(AppPage.files)),
          selectedIcon: Icon(
            _getPageIcon(AppPage.files),
            color: Theme.of(context).colorScheme.primary,
          ),
          label: _buildNavigationLabel(AppPage.files),
        ),
        NavigationRailDestination(
          icon: Icon(_getPageIcon(AppPage.settings)),
          selectedIcon: Icon(
            _getPageIcon(AppPage.settings),
            color: Theme.of(context).colorScheme.primary,
          ),
          label: _buildNavigationLabel(AppPage.settings),
        ),
      ],
    );
  }

  /// 构建底部导航栏（用于较高的竖向屏幕）
  Widget _buildBottomNavigationBar(BuildContext context) {
    final selectedPage = ref.watch(selectedPageProvider);

    return _HomeBottomNavigationBar(
      selectedIndex: selectedPage.index,
      labels: AppPage.values.map(_getPageTitle).toList(),
      onDestinationSelected: (index) {
        final newPage = AppPage.values[index];
        final currentPage = ref.read(selectedPageProvider);
        if (newPage == currentPage) {
          // Double-tap on same page → go to page's home/main state
          if (newPage == AppPage.chat) {
            _resetChatNavigator();
          } else if (newPage == AppPage.files) {
            _resetFilesFolders();
          }
        } else {
          // Different page → switch, preserving state
          ref.read(selectedPageProvider.notifier).state = newPage;
          // Auto-refresh when entering files page
          if (newPage == AppPage.files) {
            ref.read(filesRefreshSignalProvider.notifier).state++;
          }
        }
      },
    );
  }

  Widget _buildNavigationLabel(AppPage page) {
    final title = _getPageTitle(page);
    return Semantics(
      label: title,
      excludeSemantics: true,
      child: ConstrainedText(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
      ),
    );
  }

  /// Open the retained chat shell directly. Management screens are secondary
  /// routes, so tab reset returns to the conversation without another ChatPage.
  Widget _buildChatOrAssistantPage() {
    return Navigator(
      key: _chatNavigatorKey,
      initialRoute: '/chat',
      // Generate exactly one root, avoiding Flutter's implicit '/' ancestor.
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
              builder: (_) => const ChatPage(ensureTopic: true),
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
