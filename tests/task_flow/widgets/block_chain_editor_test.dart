import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/l10n/app_localizations_en.dart';
import 'package:stroom/l10n/app_localizations_es.dart';
import 'package:stroom/l10n/app_localizations_zh.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/io_type.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/widgets/block_chain_editor.dart';
import 'package:stroom/task_flow/widgets/flow_block_card.dart';
import 'package:stroom/task_flow/utils/task_flow_localization.dart';

void main() {
  test('built-in block type labels follow the selected locale', () {
    expect(
      localizedBlockTypeName(BlockType.chat, AppLocalizationsEn()),
      'Assistant Chat',
    );
    expect(
      localizedBlockTypeName(BlockType.chat, AppLocalizationsZh()),
      '助手对话',
    );
  });

  test('Spanish OCR block labels use the standard OCR name', () {
    expect(localizedBlockTypeName(BlockType.ocr, AppLocalizationsEs()), 'OCR');
    expect(
      localizedBlockTypeName(BlockType.ocr, AppLocalizationsEsEs()),
      'OCR',
    );
  });

  testWidgets('middle block has an accessible menu and deletion action',
      (tester) async {
    int? removed;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: BlockChainEditor(
            blocks: [
              TaskFlowBlock(typeKey: BlockType.chat),
              TaskFlowBlock(typeKey: BlockType.chat),
              TaskFlowBlock(typeKey: BlockType.chat),
            ],
            inputType: IOType.text,
            onInputTypeChanged: (_) {},
            onAddBlock: (_) {},
            onEditBlock: (_) {},
            onDeleteBlock: (index) => removed = index,
            onReplaceBlock: (_, __) {},
          ),
        ),
      ),
    ));
    await tester.tap(find.byTooltip('步骤 2 操作'));
    await tester.pumpAndSettle();
    expect(find.text(AppLocalizationsZh().taskFlowUiMoveUp), findsOneWidget);
    expect(
      find.text(AppLocalizationsZh().taskFlowUiMoveUpDisabled),
      findsNothing,
    );
    await tester.tap(find.text('删除功能块'));
    await tester.pumpAndSettle();
    expect(removed, 1);
  });

  testWidgets('insertion choices check both neighboring steps', (tester) async {
    int? position;
    BlockType? inserted;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: BlockChainEditor(
            blocks: [
              TaskFlowBlock(typeKey: BlockType.asr),
              TaskFlowBlock(typeKey: BlockType.tts),
            ],
            inputType: IOType.audio,
            onInputTypeChanged: (_) {},
            onAddBlock: (_) {},
            onEditBlock: (_) {},
            onDeleteBlock: (_) {},
            onReplaceBlock: (_, __) {},
            onInsertBlock: (index, type) {
              position = index;
              inserted = type;
            },
          ),
        ),
      ),
    ));
    await tester.ensureVisible(find.byKey(const ValueKey('insert-block-1')));
    expect(
      tester.getSize(find.byKey(const ValueKey('insert-block-1'))),
      const Size(48, 48),
    );
    await tester.tap(find.byKey(const ValueKey('insert-block-1')));
    await tester.pumpAndSettle();
    final sheet = find.byType(DraggableScrollableSheet);
    expect(find.descendant(of: sheet, matching: find.text('助手对话')),
        findsOneWidget);
    expect(
        find.descendant(of: sheet, matching: find.text('语音合成')), findsNothing);
    expect(find.descendant(of: sheet, matching: find.text('下载网页资源')),
        findsNothing);
    expect(
      find.descendant(of: sheet, matching: find.textContaining('下一步需要: 文本')),
      findsOneWidget,
    );
    await tester.tap(find.text('助手对话'));
    await tester.pumpAndSettle();
    expect(position, 1);
    expect(inserted, BlockType.chat);
  });

  testWidgets('insertion explains when no type can connect both neighbors',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: BlockChainEditor(
            blocks: [
              TaskFlowBlock(typeKey: BlockType.tts),
              TaskFlowBlock(typeKey: BlockType.asr),
            ],
            inputType: IOType.text,
            onInputTypeChanged: (_) {},
            onAddBlock: (_) {},
            onEditBlock: (_) {},
            onDeleteBlock: (_) {},
            onReplaceBlock: (_, __) {},
            onInsertBlock: (_, __) {},
          ),
        ),
      ),
    ));
    final insertion = tester.widget<IconButton>(
      find.byKey(const ValueKey('insert-block-1')),
    );
    expect(insertion.onPressed, isNull);
    expect(
      insertion.tooltip,
      AppLocalizationsZh().taskFlowUiIncompatibleAdjacentBlocks,
    );
    expect(find.byTooltip('没有同时兼容相邻步骤的功能块，请先调整相邻步骤'), findsOneWidget);
  });

  testWidgets('temporary output control stays in the list above the add bar',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('pt', 'BR'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.6),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: BlockChainEditor(
            blocks: [
              TaskFlowBlock(typeKey: BlockType.audioSeparation),
              TaskFlowBlock(typeKey: BlockType.asr),
            ],
            inputType: IOType.video,
            onInputTypeChanged: (_) {},
            onAddBlock: (_) {},
            onEditBlock: (_) {},
            onDeleteBlock: (_) {},
            onReplaceBlock: (_, __) {},
            onTemporaryOutputsChanged: (_) {},
          ),
        ),
      ),
    ));

    await tester.scrollUntilVisible(
      find.text('Arquivos intermediários temporários'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
    final bottomBar = find.byType(SafeArea);
    expect(
      find.descendant(of: bottomBar, matching: find.byType(Checkbox)),
      findsNothing,
    );
    final checkbox = tester.getRect(find.byType(Checkbox));
    final lastStep = tester.getRect(find.byType(FlowBlockCard).last);
    final addButton = tester.getRect(find.byType(FilledButton));
    expect(checkbox.top, greaterThan(lastStep.bottom));
    expect(addButton.left, closeTo(16, 1));
    expect(addButton.right, closeTo(304, 1));
    expect(addButton.top, greaterThan(checkbox.bottom));
  });
}
