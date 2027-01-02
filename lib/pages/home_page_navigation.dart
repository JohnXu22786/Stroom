part of 'home_page.dart';

/// Both navigation layouts share the same destination icon state.
class _HomeDestinationIcon extends StatelessWidget {
  const _HomeDestinationIcon({
    required this.page,
    required this.selected,
    this.compact = false,
  });

  final AppPage page;
  final bool selected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    const duration = Duration(milliseconds: 200);
    final iconFamily = page == AppPage.home ? 'mingcute' : 'phosphor';
    final icon = SvgPicture.asset(
      'assets/icons/$iconFamily/${page.name}_${selected ? 'fill' : 'regular'}.svg',
      key: ValueKey(selected),
      width: 24,
      height: 24,
      colorFilter: ColorFilter.mode(
        selected ? colors.onSurface : colors.onSurfaceVariant,
        BlendMode.srcIn,
      ),
      excludeFromSemantics: true,
    );
    return AnimatedContainer(
      duration: reduceMotion ? Duration.zero : duration,
      width: compact ? 62 : 66,
      height: compact ? 38 : 40,
      decoration: BoxDecoration(
        color: selected ? colors.surfaceContainerHighest : Colors.transparent,
        borderRadius: BorderRadius.circular(compact ? 19 : 20),
      ),
      child: Center(
        child: reduceMotion
            ? icon
            : AnimatedSwitcher(duration: duration, child: icon),
      ),
    );
  }
}

/// Icon-only bottom navigation with regular and filled destination designs.
class _HomeBottomNavigationBar extends StatelessWidget {
  const _HomeBottomNavigationBar({
    required this.blocker,
    required this.selectedIndex,
    required this.labels,
    required this.onDestinationSelected,
  });

  final ValueListenable<HomeNavigationTapBlocker?> blocker;
  final int selectedIndex;
  final List<String> labels;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ValueListenableBuilder<HomeNavigationTapBlocker?>(
      valueListenable: blocker,
      builder: (context, activeBlocker, child) => Stack(
        fit: StackFit.passthrough,
        children: [
          ExcludeFocus(
            excluding: activeBlocker != null,
            child: ExcludeSemantics(
              excluding: activeBlocker != null,
              child: child!,
            ),
          ),
          if (activeBlocker != null)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragEnd: activeBlocker.onSwipeDismiss == null
                    ? null
                    : (_) => activeBlocker.onSwipeDismiss!(),
                child: ModalBarrier(
                  key: const ValueKey('home-navigation-blocker'),
                  color: activeBlocker.scrimColor,
                  dismissible: true,
                  onDismiss: activeBlocker.onDismiss,
                  semanticsLabel: activeBlocker.label,
                ),
              ),
            ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = _homeBottomNavigationMaxWidth(
              constraints.maxWidth,
            );
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Center(
                heightFactor: 1,
                child: SizedBox(
                  width: maxWidth,
                  height: 56,
                  child: Material(
                    color: colors.brightness == Brightness.light
                        ? colors.surfaceContainerLowest
                        : colors.surfaceContainerHigh,
                    elevation: 3,
                    shadowColor: colors.shadow.withValues(alpha: .09),
                    surfaceTintColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                      side: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: .36),
                        width: .5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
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
                                  containedInkWell: false,
                                  highlightShape: BoxShape.circle,
                                  highlightColor: Colors.transparent,
                                  radius: 36,
                                  onTap: () => onDestinationSelected(index),
                                  child: Center(
                                    child: _HomeDestinationIcon(
                                      page: AppPage.values[index],
                                      selected: selectedIndex == index,
                                      compact: true,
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
              ),
            );
          },
        ),
      ),
    );
  }
}

double _homeBottomNavigationMaxWidth(double availableWidth) {
  const stops = <(double, double)>[
    (360, 288),
    (430, 320),
    (600, 344),
    (800, 400),
    (1024, 448),
    (1280, 480),
  ];
  if (availableWidth <= stops.first.$1) return stops.first.$2;
  for (var index = 1; index < stops.length; index++) {
    final (width, maxWidth) = stops[index];
    if (availableWidth <= width) {
      final (previousWidth, previousMaxWidth) = stops[index - 1];
      final progress =
          (availableWidth - previousWidth) / (width - previousWidth);
      return previousMaxWidth + (maxWidth - previousMaxWidth) * progress;
    }
  }
  return stops.last.$2;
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
              page: page,
              selected: page == selectedPage,
            ),
            label: _buildNavigationLabel(page),
          ),
      ],
    );
  }

  Widget _buildBottomNavigationBar(BuildContext context) {
    return _HomeBottomNavigationBar(
      blocker: _navigationModalController.active,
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
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width / 3,
        ),
        child: ConstrainedText(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// Open the retained chat shell directly. Management screens are secondary
  /// routes, so tab reset returns to the conversation without another ChatPage.
  Widget _buildChatOrAssistantPage() {
    return Navigator(
      key: _chatNavigatorKey,
      // ChatPage observes this retained navigator's routes so pushing a full
      // page over it starts temporary retention. Popup routes are ignored by
      // the observer and do not count as leaving the conversation. This must
      // be distinct from rootRouteObserver, which belongs to MaterialApp.
      observers: [_chatRouteObserver],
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
              builder: (_) => ConversationRouteObserverScope(
                observer: _chatRouteObserver,
                child: const ChatPage(ensureTopic: true),
              ),
              settings: settings,
            );
          default:
            return MaterialPageRoute(
              builder: (_) => ConversationRouteObserverScope(
                observer: _chatRouteObserver,
                child: const ChatPage(ensureTopic: true),
              ),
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
        // The portrait shell extends behind its floating navigation bar.
        return const SafeArea(
          top: false,
          left: false,
          right: false,
          child: SettingsPage(),
        );
    }
  }
}
