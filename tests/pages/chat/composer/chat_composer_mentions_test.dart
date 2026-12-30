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
          onSend: (text, attachments) async {},
          onSendWithReferences: (text, attachments, skills, tools) async =>
              true,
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

  testWidgets('keyboard selection creates removable chips and keeps text', (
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
      findsOneWidget,
    );
    expect(find.text('Writing Polish'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, 'Translate ');

    await tester.enterText(input, 'Translate @read');
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.tap(find.text('read_file'));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('tool-reference-read_file')),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(input).controller!.text, 'Translate ');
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
}
