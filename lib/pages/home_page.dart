import 'dart:convert';
import 'package:stroom/feedback/stroom_feedback.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart';

import '../l10n/app_localizations.dart';
import '../widgets/island_feedback.dart';
import '../widgets/notification_ball_avoidance.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_shared.dart';

import '../main.dart' as main_lib;
import 'assistant_selection_page.dart';
import 'files_page_shared.dart';
import 'topic_selection_page.dart';
import 'catcatch_page.dart';
import 'unified_task_list_page.dart';
import 'unified_task_list/media_preview_sheet.dart';
import '../catcatch/providers/catcatch_provider.dart';
import '../catcatch/models/catcatch_task.dart' as catcatch_task;
import '../catcatch/models/media_resource.dart';
import '../providers/task_provider.dart';
import '../providers/background_task_provider.dart';
import 'chat_page.dart';
import 'home_navigation_modal_scope.dart';
import 'files_page.dart';
import 'settings_page.dart';
import 'ocr_page.dart';
import 'asr_page.dart';
import 'audio_separation_page.dart';
import 'tts_create_page.dart';
import 'mermaid_chart_page.dart';

import 'package:visual_math/visual_math.dart';

import 'anki_page.dart';

import '../task_flow/pages/task_flow_builder_page.dart';
import '../task_flow/pages/task_flow_list_page.dart';
import '../task_flow/providers/task_flow_provider.dart';
import '../task_flow/providers/task_flow_execution_provider.dart';
import '../task_flow/services/task_flow_execution_service.dart';

import '../widgets/constrained_text.dart';

part 'home_page_navigation.dart';
part 'home_page_home_content.dart';
part 'home_page_media_dialog.dart';

/// 页面枚举，定义应用中的主要页面（不含加号按钮）
enum AppPage { home, chat, files, settings }

/// 当前选中页面的状态提供器
final selectedPageProvider = StateProvider<AppPage>((ref) => AppPage.home);

/// 主页，采用基于屏幕长宽比的响应式布局：
/// - 较宽（横向，width > height）：左侧导航栏
/// - 较高（竖向，height > width）：底部导航栏
/// 导航逻辑：切换页面时保留状态，再次点击同一项回到该页面的首页。
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _chatNavigatorKey = GlobalKey<NavigatorState>();
  final _chatRouteObserver = ConversationRouteObserver();
  final _navigationModalController = HomeNavigationModalController();
  bool _chatOpened = false;
  final _openMediaSelectionDialogs = <String>{};
  final _dismissedMediaSelectionDialogs = <String>{};
  static const _toolsListPreferenceKey = 'home_tools_list_view';
  bool _toolsListView = false;
  int _toolsViewRevision = 0;
  Future<void> _toolsViewSave = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _restoreToolsView();
    // 备份由 Application._runPostStartupTasks 在启动后自动触发。
    // 生命周期取消备份由 Application.didChangeAppLifecycleState 统一处理。
  }

  Future<void> _restoreToolsView() async {
    final revision = _toolsViewRevision;
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getBool(_toolsListPreferenceKey) ?? false;
      if (!mounted || revision != _toolsViewRevision) return;
      setState(() => _toolsListView = saved);
    } catch (_) {
      // Keep the default grid when local preferences are unavailable.
    }
  }

  void _setToolsListView(bool listView) {
    _toolsViewRevision++;
    if (_toolsListView != listView) {
      setState(() => _toolsListView = listView);
    }
    final revision = _toolsViewRevision;
    _toolsViewSave = _toolsViewSave.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        if (revision == _toolsViewRevision) {
          await preferences.setBool(_toolsListPreferenceKey, listView);
        }
      } catch (_) {
        // The in-memory selection remains usable when persistence fails.
      }
    });
  }

  /// Resets the chat tab's nested navigator to its root route
  /// ([ChatPage]) — triggered by double-tapping the chat tab.
  void _resetChatNavigator() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatNavigatorKey.currentState != null) {
        // A phone drawer adds local history to the root route itself.
        _chatNavigatorKey.currentState!.popUntil(
            (route) => route.isFirst && !route.willHandlePopInternally);
      }
    });
  }

  /// 根据屏幕长宽比决定导航栏位置：
  /// 屏幕较高（竖向，height > width）时用底部导航栏；
  /// 否则（较宽或正方形）用左侧导航栏。
  ///
  /// Uses [MediaQuery.sizeOf] (NOT `MediaQuery.of`): the whole-data
  /// dependency would rebuild HomePage on EVERY change of the MediaQuery
  /// data — including the soft-keyboard viewInsets animation, which runs
  /// above the Scaffold's viewInsets-stripping wrapper and changes every
  /// frame the keyboard opens/closes. That per-frame cascade rebuilt the
  /// Scaffold shell, both nav bars and the offstage page content during
  /// the keyboard animation, contributing to the dropped frames.
  /// `sizeOf` depends only on the size aspect, so keyboard insets no
  /// longer trigger it.
  bool _isPortrait(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.height > size.width;
  }

  @override
  void dispose() {
    _navigationModalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 在启动时消费 catcatchStartupProvider，触发 restoreUnfinishedTasks
    ref.watch(main_lib.catcatchStartupProvider);

    final isPortrait = _isPortrait(context);
    final selectedPage = ref.watch(selectedPageProvider);
    // Mount the retained shell on first use. Initializing ChatPage on Home
    // would create a conversation and start its services before opening Chat.
    _chatOpened |= selectedPage == AppPage.chat;

    ref.listen(catcatchTasksProvider, (prev, next) {
      if (!mounted) return;
      for (final task in next) {
        final awaitingSelection = task.steps.any(
          (step) => step.type.name == 'userSelecting' && step.running,
        );
        if (task.selectedMedia != null ||
            !awaitingSelection ||
            task.status.name != 'running') {
          _openMediaSelectionDialogs.remove(task.id);
          _dismissedMediaSelectionDialogs.remove(task.id);
        }
        final flowManaged =
            task.metadata[catcatch_task.CatCatchTask.flowManagedSelectionKey] ==
                'true';
        final flowCandidates = task
            .metadata[catcatch_task.CatCatchTask.flowSelectionCandidatesKey];
        if (task.status.name == 'running' &&
            (!flowManaged || flowCandidates != null) &&
            awaitingSelection &&
            task.detectedMedia.isNotEmpty &&
            task.selectedMedia == null &&
            !_dismissedMediaSelectionDialogs.contains(task.id) &&
            _openMediaSelectionDialogs.add(task.id)) {
          if (flowManaged) {
            _showFlowMediaSelectionDialog(context, task);
          } else {
            _showMediaSelectionDialog(context, task);
          }
          break;
        }
      }
    });

    return HomeNavigationModalScope(
      controller: _navigationModalController,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          // 返回键处理 — 层次导航（非历史导航）：
          // 1. 如果当前在聊天页且嵌套导航器有历史路由，先弹出嵌套路由（上一级页面）
          final currentPage = ref.read(selectedPageProvider);
          if (currentPage == AppPage.chat &&
              _chatNavigatorKey.currentState != null) {
            _chatNavigatorKey.currentState!.maybePop().then((popped) {
              if (!popped && mounted) {
                // 嵌套导航器已在根路由 → 跳转到主页
                ref.read(selectedPageProvider.notifier).state = AppPage.home;
              }
            });
            return;
          }
          // 2. 如果在文件页面，读取共享的文件夹状态：
          //    - 如果非空（在子文件夹中），通过信号通知文件管理器导航到父文件夹，
          //      然后不跳转到主页。
          //    - 如果为空（在根目录），跳转到主页。
          if (currentPage == AppPage.files) {
            final currentFolder = ref.read(filesPageCurrentFolderProvider);
            if (currentFolder.isNotEmpty) {
              // 在子文件夹中 → 发送导航到父文件夹的信号
              ref.read(filesPageNavigateToParentSignalProvider.notifier).state =
                  ref.read(filesPageNavigateToParentSignalProvider) + 1;
              return;
            }
          }
          // 3. 如果在非主页标签页（对话根路由、文件、设置），跳转到主页（上一级页面）
          if (currentPage != AppPage.home) {
            ref.read(selectedPageProvider.notifier).state = AppPage.home;
            return;
          }
          // 4. 如果在主页，不做任何操作，不退出应用
        },
        child: Scaffold(
          extendBody: isPortrait,
          body: Row(
            children: [
              // 较宽（横向）的屏幕显示左侧导航栏
              if (!isPortrait) _buildNavigationRail(context),
              // 页面内容区域，使用 IndexedStack 保持各页面状态（嵌套导航器
              // 路由栈、滚动位置等），切换页面不放弃状态。ChatStreamManager
              // 独立于页面生命周期运行，因此页面常驻不影响后台流式响应。
              Expanded(
                child: IndexedStack(
                  index: selectedPage.index,
                  children: AppPage.values.map((page) {
                    if (page == AppPage.chat && !_chatOpened) {
                      return const SizedBox.shrink();
                    }
                    final content = _buildPageContent(page);
                    if (page != AppPage.chat) return content;
                    return RootRouteVisibility(
                      child: ChatTabVisibility(
                        isVisible: selectedPage == AppPage.chat,
                        child: content,
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
          bottomNavigationBar: isPortrait
              ? NotificationAvoidanceObstacle(
                  child: _buildBottomNavigationBar(context),
                )
              : null,
        ),
      ),
    );
  }
}
