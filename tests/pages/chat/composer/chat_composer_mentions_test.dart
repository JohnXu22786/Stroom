import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';

const _captureKey = ValueKey('refs-refine-capture');
var _fontsLoaded = false;

Future<void> _loadRealFonts(WidgetTester tester) async {
  if (_fontsLoaded) return;
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null) return;
  await tester.runAsync(() async {
    final directory = '$flutterRoot/bin/cache/artifacts/material_fonts';
    for (final (family, fileName) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      final bytes = await File('$directory/$fileName').readAsBytes();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  _fontsLoaded = true;
}

const _skills = [
  {
    'id': 'skill-translate',
    'name': 'Chinese Translation',
    'description': 'Translate English to Chinese',
    'body': 'Translate with care.',
    'revision': 1,
  },
  {
    'id': 'skill-polish',
    'name': 'Writing Polish',
    'description': 'Improve the tone and clarity',
    'body': 'Polish writing.',
    'revision': 1,
  },
];

Widget _composerApp({
  required Brightness brightness,
  List<String> skillIds = const ['skill-translate', 'skill-polish'],
  List<ToolDefinition> tools = const [
    ToolDefinition(
      name: 'read_file',
      description: 'Read a file from disk',
      parameters: {'type': 'object'},
    ),
    ToolDefinition(
      name: 'search_files',
      description: 'Search files by name',
      parameters: {'type': 'object'},
    ),
  ],
  String initialText = '',
  List<InlineMessageReference> initialDraftInlineReferences = const [],
  String? editingMessageId,
  String? editingMessageText,
  List<String> editingReferencedSkillIds = const [],
  Map<String, String> editingReferencedSkillNames = const {},
  List<InlineMessageReference> editingInlineReferences = const [],
}) => ProviderScope(
  overrides: [
    streamingConversationsProvider.overrideWith((ref) => const {}),
    conversationsProvider.overrideWith((ref) => ConversationsNotifier(ref)),
    activeConversationIdProvider.overrideWith(
      (ref) => 'refs-test-conversation',
    ),
    providerEntriesProvider.overrideWith((ref) => ProviderEntriesNotifier()),
  ],
  child: MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF6AA8E8),
        brightness: brightness,
      ),
    ),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) =>
        RepaintBoundary(key: _captureKey, child: child!),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: ChatComposerWidget(
          conversationId: 'refs-test-conversation',
          assistantId: 'assistant-test',
          skillIds: skillIds,
          initialDraftText: initialText,
          initialDraftInlineReferences: initialDraftInlineReferences,
          editingMessageId: editingMessageId,
          editingMessageText: editingMessageText,
          editingReferencedSkillIds: editingReferencedSkillIds,
          editingReferencedSkillNames: editingReferencedSkillNames,
          editingInlineReferences: editingInlineReferences,
          onSend: (text, attachments) async {},
          onSendWithReferences: (
            text,
            attachments,
            skills,
            tools,
            references,
          ) async => true,
          onStop: () {},
          onEnabledToolsChanged: (_) {},
          modelNames: const ['model-a'],
          selectedModelIndex: 0,
          onModelSelected: (_) {},
          mcpTools: tools,
        ),
      ),
    ),
  ),
);

Future<void> _captureIfRequested(WidgetTester tester, String fileName) async {
  final directory = Platform.environment['MESSAGE_REFS_SCREENSHOT_DIR'];
  if (directory == null || directory.isEmpty) return;
  await tester.runAsync(() async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('The screenshot could not be encoded.');
      final file = File('$directory/$fileName');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        flush: true,
      );
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'local_skill_library_v1': jsonEncode({'version': 1, 'skills': _skills}),
    });
  });

  test('mention matching uses the caret and ignores email or literal @', () {
    expect(composerMentionAt('please @trans', 13), (
      query: 'trans',
      start: 7,
      end: 13,
    ));
    expect(composerMentionAt('mail me a@b.com', 15), isNull);
    expect(composerMentionAt('use @ as text', 13), isNull);
    expect(composerMentionAt('你好@tool', 7), (query: 'tool', start: 2, end: 7));
    expect(composerMentionAt('before @tool after', 10), (
      query: 'to',
      start: 7,
      end: 10,
    ));
  });

  testWidgets('typing @ opens a filtered, anchored reference list', (
    tester,
  ) async {
    await _loadRealFonts(tester);
    tester.view.physicalSize = const Size(900, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(_composerApp(brightness: brightness));
      final input = find.byType(TextField).first;
      await tester.tap(input);
      await tester.enterText(input, 'Translate @');
      await tester.pump();
      await tester.pumpAndSettle();

      final panel = find.byKey(const ValueKey('chat-reference-panel'));
      expect(panel, findsOneWidget);
      expect(find.text('Chinese Translation'), findsOneWidget);
      expect(find.text('Writing Polish'), findsOneWidget);
      expect(find.text('read_file'), findsOneWidget);
      expect(find.text('search_files'), findsOneWidget);
      final panelRect = tester.getRect(panel);
      final composerRect = tester.getRect(
        find.byKey(const ValueKey('chat-composer-surface')),
      );
      expect(panelRect.bottom, lessThanOrEqualTo(composerRect.top - 7));
      await _captureIfRequested(tester, 'mentions-${brightness.name}-panel.png');

      await tester.enterText(input, 'Translate @search');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('search_files'), findsOneWidget);
      expect(find.text('read_file'), findsNothing);
      expect(find.text('Chinese Translation'), findsNothing);
    }
  });

  testWidgets('reference list stays within a 360dp mobile viewport', (
    tester,
  ) async {
    await _loadRealFonts(tester);
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_composerApp(brightness: Brightness.light));
    final input = find.byType(TextField).first;
    await tester.tap(input);
    await tester.enterText(input, '@');
    await tester.pump();
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('chat-reference-panel'));
    expect(panel, findsOneWidget);
    expect(find.text('MCP'), findsWidgets);
    final panelRect = tester.getRect(panel);
    expect(panelRect.left, greaterThanOrEqualTo(0));
    expect(panelRect.right, lessThanOrEqualTo(360));
    expect(tester.takeException(), isNull);
    await _captureIfRequested(tester, 'mentions-mobile-360.png');
  });

  testWidgets('keyboard selection inserts inline references and keeps text', (
    tester,
  ) async {
    await _loadRealFonts(tester);
    tester.view.physicalSize = const Size(900, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _composerApp(brightness: Brightness.dark, initialText: 'Translate @'),
    );
    final input = find.byType(TextField).first;
    await tester.tap(input);
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('skill-reference-skill-polish')),
      findsNothing,
    );
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Translate \uFFFC',
    );

    await tester.enterText(input, 'Translate @read');
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.text('read_file'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('tool-reference-read_file')),
      findsNothing,
    );
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Translate \uFFFC',
    );
    await _captureIfRequested(tester, 'mentions-dark-selected.png');

    await tester.enterText(input, 'user@example.com');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-reference-panel')), findsNothing);
    await tester.enterText(input, 'Say @ as text');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-reference-panel')), findsNothing);

    await tester.enterText(input, '@');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-reference-panel')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-reference-panel')), findsNothing);
    expect(tester.widget<TextField>(input).controller!.text, '@');
  });
  testWidgets('only the selected same-name occurrence is styled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _composerApp(brightness: Brightness.light, initialText: 'Translate @'),
    );
    final input = find.byType(TextField).first;
    await tester.tap(input);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(input);
    final controller = field.controller!;
    final appended = '${controller.text} and @Writing Polish';
    await tester.enterText(input, appended);
    await tester.pump();
    final span = controller.buildTextSpan(
      context: tester.element(input),
      style: field.style,
      withComposing: true,
    );
    final children = span.children!;
    expect(children, hasLength(3));
    expect(children[1], isA<WidgetSpan>());
    expect(children[2], isA<TextSpan>());

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, 'Translate \uFFFC');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, appended);

    controller.selection = const TextSelection.collapsed(offset: 10);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(controller.text, 'Translate  and @Writing Polish');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(controller.text, appended);
    final restoredSpan = controller.buildTextSpan(
      context: tester.element(input),
      style: field.style,
      withComposing: true,
    );
    expect(restoredSpan.children![1], isA<WidgetSpan>());
  });
  testWidgets(
    'deleting one occurrence keeps another occurrence selected for send',
    (tester) async {
      const text = '@Writing Polish and @Writing Polish';
      await tester.pumpWidget(
        _composerApp(
          brightness: Brightness.light,
          initialText: text,
          initialDraftInlineReferences: const [
            InlineMessageReference(
              id: 'skill-polish',
              name: 'Writing Polish',
              skill: true,
              start: 0,
              end: 15,
            ),
            InlineMessageReference(
              id: 'skill-polish',
              name: 'Writing Polish',
              skill: true,
              start: 20,
              end: 35,
            ),
          ],
        ),
      );
      final input = find.byType(TextField).first;
      final controller = tester.widget<TextField>(input).controller!;
      await tester.tap(input);
      controller.selection = const TextSelection.collapsed(offset: 0);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(controller.text, ' and \uFFFC');
      final span = controller.buildTextSpan(
        context: tester.element(input),
        style: tester.widget<TextField>(input).style,
        withComposing: true,
      );
      expect(span.children!.whereType<WidgetSpan>(), hasLength(1));
    },
  );

  testWidgets(
    'fullscreen edits keep reference identity after earlier text moves',
    (tester) async {
      await tester.pumpWidget(
        _composerApp(
          brightness: Brightness.light,
          initialText: '@Writing Polish',
          initialDraftInlineReferences: const [
            InlineMessageReference(
              id: 'skill-polish',
              name: 'Writing Polish',
              skill: true,
              start: 0,
              end: 15,
            ),
          ],
        ),
      );
      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pumpAndSettle();
      final dialogInput = find.byType(TextField).last;
      await tester.enterText(dialogInput, 'Notes: @Writing Polish');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      final input = find.byType(TextField).first;
      final field = tester.widget<TextField>(input);
      expect(field.controller!.text, 'Notes: \uFFFC');
      final span = field.controller!.buildTextSpan(
        context: tester.element(input),
        style: field.style,
        withComposing: true,
      );
      expect(span.children!.whereType<WidgetSpan>(), hasLength(1));
    },
  );

  testWidgets(
    'editing a saved reference restores its identity and inline span',
    (tester) async {
      const editedText = 'Translate @Writing Polish';
      const start = 10;
      const end = 25;
      await tester.pumpWidget(
        _composerApp(
          brightness: Brightness.light,
          editingMessageId: 'message-to-edit',
          editingMessageText: editedText,
          editingReferencedSkillIds: const ['skill-polish'],
          editingReferencedSkillNames: const {'skill-polish': 'Writing Polish'},
          editingInlineReferences: const [
            InlineMessageReference(
              id: 'skill-polish',
              name: 'Writing Polish',
              skill: true,
              start: start,
              end: end,
            ),
          ],
        ),
      );
      await tester.pump();
      final input = find.byType(TextField).first;
      final field = tester.widget<TextField>(input);
      final span = field.controller!.buildTextSpan(
        context: tester.element(input),
        style: field.style,
        withComposing: true,
      );
      expect(field.controller!.text, 'Translate \uFFFC');
      expect(span.children!.last, isA<WidgetSpan>());
    },
  );
}
