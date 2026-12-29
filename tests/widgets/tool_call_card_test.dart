// Widget tests for ToolCallCard's collapsible display behavior:
//   - running / pending: collapsed until opened, stays open on completion
//   - completed / error: collapsed to a single line (tool name only),
//     tap toggles expand / collapse
//   - error: tool name rendered in red
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/tool_call.dart' show ToolCallData, ToolCallStatus;
import 'package:stroom/services/context_manager.dart'
    show kCompactedToolResultPlaceholder;
import 'package:stroom/widgets/llm/tool_call_card.dart';

ToolCallData _tc({
  String id = 'tc-1',
  required String name,
  required ToolCallStatus status,
  Map<String, dynamic> arguments = const {'query': '天气'},
  String? result = '搜索结果',
}) =>
    ToolCallData(
      id: id,
      name: name,
      arguments: arguments,
      status: status,
      result: result,
    );

Widget _wrap(ToolCallData data) => MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: ToolCallCard(data: data),
      ),
    );

void main() {
  testWidgets('successful skill rows never expand private instructions',
      (tester) async {
    await tester.pumpWidget(_wrap(const ToolCallData(
      id: '1',
      name: 'load_skill',
      arguments: {'id': 'private'},
      loadedSkillId: 'private',
      loadedSkillName: 'Review',
      status: ToolCallStatus.completed,
      result: 'secret instructions',
    )));
    await tester.pumpAndSettle();
    expect(find.text('已加载技能 · Review'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    expect(find.byIcon(Icons.expand_more), findsNothing);
  });
  group('ToolCallCard - collapsible display', () {
    testWidgets('multiline tool preview keeps all command lines',
        (tester) async {
      await tester.pumpWidget(_wrap(_tc(
          name: 'bash',
          status: ToolCallStatus.completed,
          arguments: {'command': 'cd app\nflutter test'})));
      await tester.tap(find.text('cd app flutter test'));
      await tester.pumpAndSettle();
      expect(find.text('command: cd app\nflutter test'), findsOneWidget);
    });

    testWidgets('short running tool arguments align with the title',
        (tester) async {
      await tester.pumpWidget(
        _wrap(_tc(
            name: 'web_search', status: ToolCallStatus.running, result: null)),
      );
      await tester.tap(find.text('搜索'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.getTopLeft(find.text('query: 天气')).dx,
          closeTo(tester.getTopLeft(find.text('搜索')).dx, 2));
    });

    for (final status in [ToolCallStatus.running, ToolCallStatus.pending]) {
      testWidgets(
          '$status is collapsed, expandable and preserves an explicit open',
          (tester) async {
        await tester.pumpWidget(_wrap(_tc(
            name: 'web_search',
            status: status,
            arguments: {'count': 10, 'query': '天气'})));
        expect(find.text('天气'), findsOneWidget);
        expect(find.byIcon(Icons.search), findsOneWidget);
        expect(find.text('搜索结果'), findsNothing);
        expect(find.byIcon(Icons.expand_more), findsOneWidget);
        expect(find.byType(CircularProgressIndicator),
            status == ToolCallStatus.running ? findsOneWidget : findsNothing);
        await tester.tap(find.text('搜索'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('搜索结果'), findsOneWidget);
        await tester.pumpWidget(
            _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)));
        await tester.pumpAndSettle();
        expect(find.text('query: 天气'), findsOneWidget);
        await tester.tap(find.text('搜索'));
        await tester.pumpAndSettle();
        expect(find.text('query: 天气'), findsNothing);
      });
    }
    testWidgets('pending task updates summarize the item in progress',
        (tester) async {
      await tester.pumpWidget(_wrap(
          _tc(name: 'todowrite', status: ToolCallStatus.pending, arguments: {
        'todos': [
          {'content': 'old', 'status': 'completed'},
          {'content': 'current', 'status': 'in_progress'}
        ]
      })));
      expect(find.text('current'), findsOneWidget);
      expect(find.byIcon(Icons.checklist), findsOneWidget);
    });

    testWidgets('completed 状态默认收起为一行：名称可见，参数与结果隐藏', (tester) async {
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );

      expect(find.text('搜索'), findsOneWidget);
      expect(find.text('query: 天气'), findsNothing, reason: '调用完成后应自动收起参数');
      expect(find.text('搜索结果'), findsNothing, reason: '调用完成后应自动收起结果');
      expect(find.byIcon(Icons.expand_more), findsOneWidget,
          reason: '收起状态应显示可展开箭头');
    });

    testWidgets('点击已完成卡片可展开/收起切换', (tester) async {
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );

      // Initially collapsed.
      expect(find.text('query: 天气'), findsNothing);
      expect(find.byIcon(Icons.expand_more), findsOneWidget,
          reason: '收起状态应显示向下箭头');

      // Tap → expanded.
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      expect(find.text('query: 天气'), findsOneWidget, reason: '点击收起卡片应展开并显示参数');
      expect(find.text('搜索结果'), findsOneWidget);
      expect(find.byIcon(Icons.expand_less), findsOneWidget,
          reason: '展开状态箭头应翻转为向上');

      // Tap again → collapsed.
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      expect(find.text('query: 天气'), findsNothing, reason: '再次点击应重新收起');
      expect(find.byIcon(Icons.expand_more), findsOneWidget,
          reason: '收起后箭头应恢复为向下');
    });

    testWidgets('展开后点击参数行右侧的空白区域同样可收起', (tester) async {
      // Regression: GestureDetector 需 HitTestBehavior.opaque，否则点击
      // 参数（窄文本）与结果容器之间的空白处会命中测试穿透、无法切换。
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );
      await tester.tap(find.byType(ToolCallCard));
      await tester.pumpAndSettle();
      expect(find.text('query: 天气'), findsOneWidget, reason: '先展开');

      // 参数行（窄文本）右侧是空白区：取其水平中点、参数行垂直中点，
      // 该点不在任何子组件渲染盒内，仅靠 opaque 才能命中卡片。
      final cardRect = tester.getRect(find.byType(ToolCallCard));
      final argsRect = tester.getRect(find.text('query: 天气'));
      final blankPoint = Offset(
        (argsRect.right + cardRect.right) / 2,
        argsRect.center.dy,
      );
      await tester.tapAt(blankPoint);
      await tester.pumpAndSettle();

      expect(find.text('query: 天气'), findsNothing, reason: '点击参数行右侧空白处应触发收起');
    });

    testWidgets('点击卡片左缘内边距环带同样可切换', (tester) async {
      // Regression: GestureDetector 若包在内边距之内，卡片外圈 10px
      // 环带（视觉上属于卡片）点击无效。
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );
      final cardRect = tester.getRect(find.byType(ToolCallCard));
      await tester.tapAt(Offset(cardRect.left + 3, cardRect.center.dy));
      await tester.pump();
      expect(find.text('query: 天气'), findsOneWidget, reason: '点击内边距环带应能展开');
    });

    testWidgets('error 状态名称红色（展开/收起一致），再点一次收回起', (tester) async {
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.error)),
      );

      final errorColor =
          Theme.of(tester.element(find.byType(ToolCallCard))).colorScheme.error;

      expect(
          tester.widget<Icon>(find.byIcon(Icons.error_outline)).semanticLabel,
          '失败');
      // Collapsed: name uses the theme error color, details hidden.
      final collapsedName = tester.widget<Text>(find.text('搜索'));
      expect(collapsedName.style?.color, errorColor,
          reason: '失败的调用收起后工具名称应为红色');
      expect(find.text('query: 天气'), findsNothing);

      // Expand: name keeps the theme error color.
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      final expandedName = tester.widget<Text>(find.text('搜索'));
      expect(expandedName.style?.color, errorColor,
          reason: '失败调用展开后工具名称仍应为主题错误色');

      // Tap again → collapsed (same as completed 卡片).
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      expect(find.text('query: 天气'), findsNothing, reason: '失败调用再点一次应收起');
    });

    testWidgets('completed 名称非红色（对照组）', (tester) async {
      await tester.pumpWidget(
        _wrap(_tc(name: 'read_file', status: ToolCallStatus.completed)),
      );

      final okName = tester.widget<Text>(find.text('读取'));
      expect(okName.style?.color, isNot(Colors.red), reason: '成功的调用名称不应为红色');
    });

    testWidgets('compactedAt 非空时收起态显示"已压缩"徽标，展开显示占位符', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ToolCallCard(
              data: ToolCallData(
                id: 'tc-1',
                name: 'web_search',
                arguments: const {},
                status: ToolCallStatus.completed,
                result: '很长的结果内容',
                compactedAt: DateTime(2025, 1, 1),
              ),
            ),
          ),
        ),
      );

      // 收起态：徽标可见，占位符隐藏。
      expect(find.text('已压缩'), findsOneWidget, reason: '收起态应显示"已压缩"徽标');
      expect(find.text(kCompactedToolResultPlaceholder), findsNothing);

      // 展开态：徽标保留，结果渲染为占位符。
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      expect(find.text('已压缩'), findsOneWidget, reason: '展开后徽标仍应可见');
      expect(find.text(kCompactedToolResultPlaceholder), findsOneWidget,
          reason: '展开后结果应渲染压缩占位符');
      expect(find.text('很长的结果内容'), findsNothing,
          reason: 'compacted 后不应再渲染原始结果');
    });

    testWidgets('运行中→完成的状态转换自动收起', (tester) async {
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.running)),
      );
      expect(find.text('query: 天气'), findsNothing);

      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );
      await tester.pump();

      expect(find.text('query: 天气'), findsNothing, reason: '状态转为完成后应自动收起为一行');
      expect(find.text('搜索'), findsOneWidget);
    });

    testWidgets('同 id 完成(已展开)→重新进行中→再次完成时自动收起', (tester) async {
      // Regression: didUpdateWidget 需在状态退回进行中时重置展开状态，
      // 否则同一 id 重跑时第二次完成后会残留旧的展开状态、无法自动收起。
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      expect(find.text('query: 天气'), findsOneWidget, reason: '先展开已完成卡片');

      // 同一 id 重新进入进行中（同 id 重跑）：必须重置展开状态。
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.running)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('query: 天气'), findsNothing, reason: '重新运行默认收起');

      // 再次完成：应自动收起，而不是残留展开状态。
      await tester.pumpWidget(
        _wrap(_tc(name: 'web_search', status: ToolCallStatus.completed)),
      );
      await tester.pump();
      expect(find.text('query: 天气'), findsNothing, reason: '同 id 第二次完成后也应自动收起');
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
    });

    testWidgets('running tool can be closed again before completion',
        (tester) async {
      await tester.pumpWidget(
          _wrap(_tc(name: 'web_search', status: ToolCallStatus.running)));
      for (final opening in [true, false]) {
        await tester.tap(find.text('搜索'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('query: 天气'), opening ? findsOneWidget : findsNothing);
      }
    });

    testWidgets('同一位置替换为新工具调用（不同 id）时重置展开状态', (tester) async {
      // didUpdateWidget 的 id 重置分支：列表原地替换时，新工具的
      // 展开状态不应沿用到新工具上。
      await tester.pumpWidget(
        _wrap(_tc(
            id: 'tc-1', name: 'web_search', status: ToolCallStatus.completed)),
      );
      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      expect(find.text('query: 天气'), findsOneWidget, reason: '先展开旧工具');

      await tester.pumpWidget(
        _wrap(_tc(
            id: 'tc-2', name: 'read_file', status: ToolCallStatus.completed)),
      );
      await tester.pump();

      expect(find.text('query: 天气'), findsNothing, reason: '换新工具调用后应重置为收起状态');
      expect(find.byIcon(Icons.expand_more), findsOneWidget);
    });

    testWidgets('收起与展开状态卡片宽度一致（无水平跳动）', (tester) async {
      // Regression: 收起态若收缩为内容宽，切换时卡片宽度会跳动。
      // Align 提供松约束，width: double.infinity 才能让卡片撑满。
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: ToolCallCard(
                data: _tc(name: 'web_search', status: ToolCallStatus.completed),
              ),
            ),
          ),
        ),
      );
      final collapsedWidth = tester.getRect(find.byType(ToolCallCard)).width;

      await tester.tap(find.byType(ToolCallCard));
      await tester.pump();
      final expandedWidth = tester.getRect(find.byType(ToolCallCard)).width;

      expect(collapsedWidth, expandedWidth, reason: '收起/展开切换时卡片宽度不应跳动');
    });

    testWidgets('长工具名收起时不换行、不溢出（省略号）', (tester) async {
      // Regression: 收起为一行后长名称（如 MCP 工具）在窄屏会撑破
      // 卡片（RenderFlex overflow）或换行成两行。
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const longName = 'mcp__notion__search_pages_tool';
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: ToolCallCard(
                  data: _tc(name: longName, status: ToolCallStatus.completed),
                ),
              ),
            ),
          ),
        ),
      );
      // 布局若溢出会抛出 RenderFlex overflow，测试框架自动判失败。
      await tester.pump();
      final name = tester.widget<Text>(find.text(longName));
      expect(name.maxLines, 1);
      expect(name.overflow, TextOverflow.ellipsis);
    });
  });
}
