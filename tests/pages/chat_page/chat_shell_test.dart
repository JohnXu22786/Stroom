import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:stroom/pages/chat/widgets/message_action_row.dart'
    show MessageActionRow, UserMessageMenu;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' show Chat;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/message_block.dart';
import 'package:stroom/models/tool_call.dart' show ToolCallData, ToolCallStatus;
import 'package:stroom/pages/chat/widgets/turn_process.dart';
import 'package:stroom/pages/chat/render/chat_markdown.dart';
import 'package:stroom/pages/chat/render/source_atom.dart';
import 'package:stroom/pages/message_search_page.dart';
import 'package:stroom/pages/assistant_selection_page.dart'
    show ChatTabVisibility;
import 'package:stroom/pages/chat_page.dart';
import 'package:stroom/pages/chat/composer/chat_composer_widget.dart';
import 'package:stroom/pages/chat/chat_types.dart';
import 'package:stroom/providers/assistant_provider.dart';
import 'package:stroom/providers/chat_manager_provider.dart';
import 'package:stroom/providers/chat_stream_provider.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/services/chat_stream_manager.dart';
import 'package:stroom/utils/provider_model_identity.dart';
import 'package:stroom/services/attachment_storage.dart';
import 'package:stroom/widgets/constrained_text.dart';
import 'package:stroom/widgets/code_block_source_widget.dart';

const title = 'Planning an extended field research visit to the mountains';
Widget shell({
  Brightness brightness = Brightness.light,
  bool fresh = false,
  bool pushed = false,
  bool ensureTopic = false,
  bool disableAnimations = false,
  bool duplicateModel = false,
  bool customGroups = false,
  List<Assistant>? assistants,
  List<ChatMessage> initialMessages = const [],
  ChatStreamManager? streamManager,
  String? legacyReply,
  Future<void>? replay,
  Locale locale = const Locale('en'),
}) =>
    ProviderScope(
      overrides: [
        if (legacyReply != null)
          streamingFullReplyProvider('current')
              .overrideWith((ref) => legacyReply),
        if (streamManager != null)
          chatStreamManagerProvider.overrideWithValue(streamManager),
        if (replay != null)
          conversationsInitialLoadProvider.overrideWith((ref) => replay),
        conversationsProvider.overrideWith(
          (ref) => ConversationsNotifier(ref)
            ..state = fresh || replay != null
                ? []
                : [
                    Conversation(
                      id: 'old',
                      assistantId: 'a',
                      title: 'Old notes',
                      messages: [],
                    ),
                    Conversation(
                      id: 'current',
                      assistantId: 'a',
                      title: title,
                      messages: initialMessages,
                    ),
                  ],
        ),
        activeConversationIdProvider.overrideWith(
          (ref) => fresh ? null : 'current',
        ),
        assistantProvider.overrideWith(
          (ref) => AssistantsNotifier()
            ..state = assistants ??
                [
                  Assistant(
                    id: 'a',
                    name: 'Research',
                    prompt: 'Research',
                    emoji: '📚',
                  ),
                  Assistant(
                      id: 'b', name: 'Writing', prompt: 'Write', emoji: '✍️'),
                ],
        ),
        providerEntriesProvider.overrideWith(
          (ref) => ProviderEntriesNotifier()
            ..state = ProviderEntriesState(
              entries: [
                ProviderEntry(
                  id: 'llm',
                  type: 'llm',
                  name: 'Models',
                  configs: [
                    for (final provider in ['OpenAI', 'DeepSeek'])
                      ProviderConfigItem(
                        id: provider,
                        providerName: provider,
                        host: 'https://example.invalid',
                        key: 'fixture',
                        models: [
                          for (final name in provider == 'OpenAI'
                              ? ['GPT-5', 'GPT-5 mini']
                              : ['DeepSeek R1'])
                            ModelConfig(
                              name: name,
                              modelId: name,
                              customParams: [
                                if (customGroups)
                                  CustomParam(
                                    paramName: 'temperature',
                                    options: ['0.2', '0.5', '0.8'],
                                  ),
                              ],
                              reasoningParams: [
                                if (customGroups)
                                  ReasoningParam(
                                    paramName: 'budget_tokens',
                                    options: ['1024', '4096', '8192'],
                                  ),
                                ReasoningParam(
                                  paramName: 'effort',
                                  isEffortParam: true,
                                  options: ['low', 'medium', 'high'],
                                ),
                              ],
                            ),
                          if (duplicateModel && provider == 'OpenAI')
                            ModelConfig(name: 'Custom GPT', modelId: 'GPT-5'),
                        ],
                      ),
                  ],
                ),
              ],
            ),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: brightness,
          colorSchemeSeed: Colors.blue,
          fontFamilyFallback: const ['NotoColorEmoji'],
        ),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        initialRoute: pushed ? '/chat' : null,
        routes: {'/chat': (_) => const Scaffold(body: ChatPage())},
        home: pushed
            ? const Scaffold()
            : Scaffold(body: ChatPage(ensureTopic: fresh || ensureTopic)),
      ),
    );

class _LiveOutlineStreamManager extends ChatStreamManager {
  _LiveOutlineStreamManager() : super(null);

  static final _message = ChatMessage(
    id: 'live-outline-reply',
    role: 'assistant',
    content: 'Stale heading',
    blocks: [TextBlock(text: 'Stale heading')],
  );

  @override
  bool isStreamingFor(String convId) => convId == 'current';

  @override
  String? streamingMsgIdFor(String convId) =>
      convId == 'current' ? _message.id : null;

  @override
  String fullReplyFor(String convId) => convId == 'current'
      ? '# Current heading\n\n```text\nunclosed fence\n\n# Current heading'
      : '';

  @override
  List<String> publishedTextChunksFor(String convId) => convId == 'current'
      ? const [
          '# Current heading\n\n```text\nunclosed fence',
          '# Current heading',
        ]
      : const [];

  @override
  List<ChatMessage> historyFor(String convId) =>
      convId == 'current' ? [_message] : const [];

  @override
  List<String> reasoningSectionsFor(String convId) => const [];

  @override
  List<String> textChunksFor(String convId) => convId == 'current'
      ? const [
          '# Current heading\n\n```text\nunclosed fence',
          '# Current heading',
        ]
      : const [];

  @override
  List<ToolCallData> toolCallsFor(String convId) => convId == 'current'
      ? const [
          ToolCallData(
            id: 'live-outline-lookup',
            name: 'search',
            arguments: {},
            status: ToolCallStatus.completed,
            result: 'done',
          ),
        ]
      : const [];

  @override
  List<int> toolCallRoundStartsFor(String convId) =>
      convId == 'current' ? const [0] : const [];

  @override
  bool hasFirstTokenFor(String convId) => true;

  @override
  String reasoningBufferFor(String convId) => '';

  @override
  void activateConversation(String convId) {}
}

class _LegacyOutlineStreamManager extends _LiveOutlineStreamManager {
  @override
  String fullReplyFor(String convId) => '';
  @override
  List<String> publishedTextChunksFor(String convId) => const [];
  @override
  List<String> textChunksFor(String convId) => const [];
  @override
  List<ToolCallData> toolCallsFor(String convId) => const [];
  @override
  List<int> toolCallRoundStartsFor(String convId) => const [];
}

Finder _floatingPanelSurface() => find
    .descendant(of: find.byType(Dialog), matching: find.byType(Material))
    .first;

Rect _composerSurfaceRect(WidgetTester tester) {
  final surface = find.byKey(const ValueKey('chat-composer-surface'));
  final decoration =
      find.descendant(of: surface, matching: find.byType(DecoratedBox)).first;
  return tester.getRect(decoration);
}

void configureEffort(WidgetTester tester, {String value = 'low'}) {
  final scope = ProviderScope.containerOf(
    tester.element(find.byType(ChatPage)),
  );
  scope.read(reasoningEffortEnabledProvider.notifier).state = true;
  scope.read(reasoningParamValuesProvider.notifier).state = {'effort': value};
}

Future<void> revealComposerToolbar(WidgetTester tester) async {
  final modelChip = find.byKey(const ValueKey('chat-model'));
  if (modelChip.evaluate().isNotEmpty) {
    await tester.pump(const Duration(milliseconds: 250));
    return;
  }
  final input = find
      .descendant(
        of: find.byKey(const ValueKey('chat-composer-surface')),
        matching: find.byType(TextField),
      )
      .first;
  await tester.tap(input);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('pushed chat keeps title centered and returns via More', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [320.0, 390.0, 1180.0]) {
      await tester.binding.setSurfaceSize(Size(width, 800));
      await tester.pumpWidget(shell(pushed: true));
      await tester.pumpAndSettle();
      final heading = find.byKey(const ValueKey('chat-title'));
      expect(find.byIcon(Icons.arrow_back), findsNothing);
      expect(tester.getSize(heading).width, greaterThanOrEqualTo(44));
      final pane = find.byKey(const ValueKey('chat-pane'));
      expect(
        tester.getCenter(heading).dx,
        closeTo(tester.getCenter(pane).dx, 1),
      );
      await tester.tap(heading);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      Navigator.of(tester.element(find.byType(AlertDialog))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byKey(const ValueKey('chat-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsNothing);
  });

  testWidgets('chat header stays centered at phone width without overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();

    final pane = tester.getRect(find.byKey(const ValueKey('chat-pane')));
    final header = tester.getRect(find.byKey(const ValueKey('chat-title')));
    expect(header.center.dx, closeTo(pane.center.dx, 1));
    expect(find.byKey(const ValueKey('chat-jump')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-temporary-toggle')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('the keyboard dismiss button clears the last user message', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(387, 516));
    addTearDown(() {
      tester.view.resetViewInsets();
      tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(
      shell(
        initialMessages: [
          for (var i = 0; i < 12; i++)
            ChatMessage(id: 'u$i', role: 'user', content: 'Message $i'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField).last);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    await tester.pumpAndSettle();
    final down = find.byIcon(Icons.arrow_downward);
    if (down.evaluate().isNotEmpty) {
      await tester.tap(down);
      await tester.pumpAndSettle();
    }

    final message = find.text('Message 11', findRichText: true).first;
    final dismiss = find.byIcon(Icons.keyboard_hide);
    expect(
      tester.getBottomLeft(message).dy,
      lessThan(tester.getTopLeft(dismiss).dy),
    );
  });

  testWidgets('composer retains floating clearance in short viewports', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(387, 516));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(id: 'last', role: 'assistant', content: 'Last message'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final surfaceRect = _composerSurfaceRect(tester);
    final pageRect = tester.getRect(
      find.byKey(const ValueKey('chat-page-layout')),
    );
    final messageRect = tester.getRect(find.text('Last message'));
    expect(surfaceRect.left - pageRect.left, closeTo(12, 1));
    expect(pageRect.right - surfaceRect.right, closeTo(12, 1));
    expect(pageRect.bottom - surfaceRect.bottom, greaterThanOrEqualTo(8));
    expect(messageRect.bottom, lessThanOrEqualTo(surfaceRect.top));
    expect(find.text('Last message'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chat canvas stays continuous behind a populated transcript', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(387, 516));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final brightness in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        shell(
          brightness: brightness,
          initialMessages: [
            ChatMessage(id: 'last', role: 'assistant', content: 'Last message'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      final scheme =
          Theme.of(tester.element(find.byType(ChatPage))).colorScheme;
      final expectedCanvas = brightness == Brightness.light
          ? Color.alphaBlend(
              scheme.onSurface.withValues(alpha: .025),
              scheme.surfaceContainerLowest,
            )
          : scheme.surface;
      expect(
        tester.widget<Chat>(find.byType(Chat)).backgroundColor,
        expectedCanvas,
        reason: 'the populated transcript should paint the shared canvas',
      );
      expect(find.text('Last message'), findsOneWidget);
    }
  });

  testWidgets(
    'composer keeps an 8 dp gap above the keyboard and after resize',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(() {
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.binding.setSurfaceSize(null);
      });
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(id: 'last', role: 'assistant', content: 'Last message'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      var surfaceRect = _composerSurfaceRect(tester);
      var pageRect = tester.getRect(
        find.byKey(const ValueKey('chat-page-layout')),
      );
      expect(pageRect.bottom - surfaceRect.bottom, greaterThanOrEqualTo(8));
      expect(surfaceRect.left - pageRect.left, greaterThanOrEqualTo(8));
      expect(pageRect.right - surfaceRect.right, greaterThanOrEqualTo(8));
      expect(tester.takeException(), isNull);

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.binding.setSurfaceSize(const Size(387, 516));
      await tester.pumpAndSettle();
      surfaceRect = _composerSurfaceRect(tester);
      pageRect = tester.getRect(find.byKey(const ValueKey('chat-page-layout')));
      expect(pageRect.bottom - surfaceRect.bottom, greaterThanOrEqualTo(8));
      expect(surfaceRect.left - pageRect.left, closeTo(12, 1));
      expect(pageRect.right - surfaceRect.right, closeTo(12, 1));
      expect(find.text('Last message'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'assistant switch restores last open topic, creating only for an empty assistant',
    (tester) async {
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      final rail = find.byKey(const ValueKey('rail-b'));
      final press = await tester.startGesture(tester.getCenter(rail));
      // Preserve the delayed first frame: the hold timer can expire before
      // the OverlayEntry gets its first mounted frame.
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const ValueKey('assistant-hold-label-opacity')),
            )
            .opacity,
        1,
      );
      expect(find.text('Writing'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Writing')).dy,
        closeTo(tester.getCenter(rail).dy, 8),
      );
      await press.up();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const ValueKey('assistant-hold-label-opacity')),
            )
            .opacity,
        1,
      );
      await tester.tapAt(tester.getCenter(rail));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('assistant-hold-label-opacity')),
        findsNothing,
      );
      expect(scope.read(activeConversationIdProvider), 'current');
      expect(scope.read(conversationsProvider), hasLength(2));
      final first = find.byKey(const ValueKey('rail-a'));
      final firstPress = await tester.startGesture(tester.getCenter(first));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(find.text('Research').last).dy,
        closeTo(tester.getCenter(first).dy, 8),
      );
      await firstPress.up();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Opacity>(
              find.byKey(const ValueKey('assistant-hold-label-opacity')),
            )
            .opacity,
        1,
      );
      await tester.tapAt(tester.getCenter(first));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('assistant-hold-label-opacity')),
        findsNothing,
      );
      expect(scope.read(activeConversationIdProvider), 'current');
      expect(scope.read(conversationsProvider), hasLength(2));
      await tester.tap(rail);
      await tester.pumpAndSettle();
      final added = scope.read(activeConversationIdProvider);
      expect(
        scope
            .read(conversationsProvider)
            .singleWhere((c) => c.id == added)
            .assistantId,
        'b',
      );
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.text('Research'));
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), 'current');
      expect(scope.read(conversationsProvider), hasLength(3));
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left));
      await tester.pumpAndSettle();
      expect(rail, findsNothing);
      expect(find.text('Assistants'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(rail, findsNothing);
      expect(find.text('Old notes'), findsNothing);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(rail, findsOneWidget);
      expect(find.text('Old notes'), findsOneWidget);
      expect(scope.read(activeConversationIdProvider), 'current');
      await tester.tap(rail);
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), added);
      expect(find.text('Old notes'), findsNothing);
    },
  );
  for (final expired in [false, true]) {
    testWidgets(
      'background history is not opened when the saved topic is ${expired ? "gone" : "absent"}',
      (tester) async {
        if (expired) {
          SharedPreferences.setMockInitialValues({'chat_last_topic_b': 'gone'});
        }
        await tester.pumpWidget(shell());
        await tester.pumpAndSettle();
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        scope.read(conversationsProvider.notifier).createConversation(
              id: 'background',
              assistantId: 'b',
              activate: false,
            );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
        await tester.pumpAndSettle();
        expect(find.text('No conversations yet'), findsNothing);
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('rail-b')));
        await tester.pumpAndSettle();
        final selected = scope.read(activeConversationIdProvider);
        expect(selected, isNot('background'));
        expect(
          scope
              .read(conversationsProvider)
              .singleWhere((c) => c.id == selected)
              .assistantId,
          'b',
        );
        expect(
          scope.read(conversationsProvider).any((c) => c.id == 'background'),
          isTrue,
        );
      },
    );
  }

  testWidgets('expanding a wrapped summary leaves the composer reachable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final topics = scope.read(conversationsProvider.notifier);
    final summary = List.filled(20, '字' * 50).join('\n');
    topics.state.last.contextSummary = summary;
    topics.state = [...topics.state];
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.compress));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(summary), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-add')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byIcon(Icons.compress));
    await tester.pumpAndSettle();
    expect(find.text(summary), findsNothing);
  });

  for (final width in [768.0, 1200.0]) {
    testWidgets('wide toolbar toggles both panes together at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final topics = find.byIcon(Icons.menu);
      final rail = find.byKey(const ValueKey('rail-a'));
      final pane = find.byKey(const ValueKey('chat-pane'));
      final initialWidth = tester.getSize(pane).width;
      expect(find.byIcon(CupertinoIcons.person_crop_circle), findsNothing);
      for (final close in [topics, find.byTooltip('Close')]) {
        expect(rail, findsOneWidget);
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(rail, findsNothing);
        expect(find.text('Old notes'), findsNothing);
        expect(tester.getSize(pane).width, width);
        await tester.tap(topics);
        await tester.pumpAndSettle();
        expect(rail, findsOneWidget);
        expect(find.text('Old notes'), findsOneWidget);
        expect(tester.getSize(pane).width, initialWidth);
      }
      final temporary = find.byKey(const ValueKey('chat-temporary-toggle'));
      expect(tester.widget<IconButton>(temporary).isSelected, isFalse);
      await tester.tap(temporary);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(temporary).isSelected, isTrue);
      await tester.tap(temporary);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(temporary).isSelected, isFalse);
    });
  }

  testWidgets('whitespace thoughts do not create a completed group', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'history',
            role: 'assistant',
            content: 'answer',
            reasoningSections: const [' \n', 'real thought'],
            textSections: const ['', 'answer'],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TurnProcess), findsNothing);
    expect(find.text('real thought'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('block-only history keeps its thought and one trailing answer', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'history',
            role: 'assistant',
            content: 'introanswer',
            blocks: const [
              ReasoningBlock(text: '**First step**', isComplete: true),
              TextBlock(text: 'intro'),
              ToolCallBlock(
                id: 'lookup',
                name: 'search',
                status: ToolCallStatus.completed,
              ),
              TextBlock(text: 'answer'),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ChatMarkdown>(find.byType(ChatMarkdown)).data,
      'answer',
    );
    await tester.tap(find.byType(TurnProcess));
    await tester.pumpAndSettle();
    expect(find.text('First step'), findsOneWidget);
    expect(
      tester
          .widgetList<ChatMarkdown>(find.byType(ChatMarkdown))
          .map((m) => m.data),
      ['intro', 'answer'],
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
  for (final (content, expected) in [
    ('', 'answer'),
    ('answer', 'answer'),
    ('introanswer!', 'answer!'),
  ]) {
    testWidgets(
      'restored reply selects all text blocks with content "$content"',
      (tester) async {
        await tester.pumpWidget(
          shell(
            initialMessages: [
              ChatMessage(
                id: 'restored',
                role: 'assistant',
                content: content,
                blocks: const [
                  TextBlock(text: 'intro'),
                  ToolCallBlock(
                    id: 'lookup',
                    name: 'search',
                    status: ToolCallStatus.completed,
                  ),
                  TextBlock(text: 'answer'),
                ],
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(TurnProcess));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(MessageActionRow),
            matching: find.byIcon(Icons.more_horiz),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.save_outlined), findsOneWidget);
        await tester.tap(find.text('Select text'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is ChatMarkdown &&
                  w.selectable &&
                  w.data == 'intro\n\n$expected',
            ),
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets('revealing a long process keeps its header in view when pinned', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          for (var i = 0; i < 12; i++)
            ChatMessage(
              id: 'q$i',
              role: 'user',
              content: 'Earlier question $i',
            ),
          ChatMessage(
            id: 'final',
            role: 'assistant',
            content: 'answer',
            blocks: [
              TextBlock(text: 'intermediate ' * 500),
              const ToolCallBlock(
                id: 'a',
                name: 'lookup',
                status: ToolCallStatus.completed,
              ),
              const TextBlock(text: 'answer'),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final header = find.byType(TurnProcess);
    final position = Scrollable.of(tester.element(header)).position;
    expect(position.maxScrollExtent, greaterThan(0));
    position.jumpTo(position.maxScrollExtent - 10);
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(header).dy;
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header).dy, closeTo(y, 2));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
  testWidgets('rail shortcut opens the assistant market', (tester) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.storefront));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
  });
  testWidgets(
    'assistant search filter stays visible after returning to names',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey(true));
      await tester.enterText(field, 'Writ');
      await tester.pumpAndSettle();
      final names = find.byKey(
        const PageStorageKey<String>('chat-sidebar-assistant-names'),
      );
      expect(
        find.descendant(of: names, matching: find.text('Research')),
        findsNothing,
      );
      expect(find.text('Writing'), findsWidgets);

      await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('Old notes'), findsOneWidget);
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(find.text('Writ'), findsOneWidget);
      expect(
        find.descendant(of: names, matching: find.text('Research')),
        findsNothing,
      );
    },
  );

  testWidgets('the send arrow points up in RTL too', (tester) async {
    await tester.pumpWidget(shell(locale: const Locale('ar')));
    await tester.pumpAndSettle();
    final send = find.byIcon(Icons.arrow_upward_rounded);
    expect(Directionality.of(tester.element(send)), TextDirection.rtl);
    expect(tester.widget<Icon>(send).icon!.matchTextDirection, isFalse);
  });

  testWidgets(
    'compact assistant names back returns to topics before drawer closes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(Drawer), findsOneWidget);
      expect(find.text('Old notes'), findsOneWidget);
    },
  );

  testWidgets('compact assistant names outside tap returns to topics first', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    final scrim = find.byKey(const ValueKey('chat-sidebar-scrim'));
    expect(scrim, findsOneWidget);

    await tester.tapAt(tester.getCenter(scrim));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat-sidebar-scrim')), findsNothing);
    expect(find.text('Old notes'), findsOneWidget);
    expect(find.byType(Drawer), findsOneWidget);
  });

  testWidgets('drawer swipe still closes while the names scrim is active', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();

    await tester.dragFrom(const Offset(360, 300), const Offset(-300, 0));
    await tester.pumpAndSettle();

    expect(find.byType(Drawer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'assistant row actions do not select and canceled delete is safe',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.tune), findsNothing);
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text('Writing'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: row, matching: find.byIcon(Icons.more_vert)),
      );
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), 'current');
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(scope.read(assistantProvider), hasLength(2));
      expect(scope.read(activeConversationIdProvider), 'current');
    },
  );

  testWidgets('official assistant row actions allow delete', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        assistants: [
          Assistant(
            id: 'a',
            name: 'Official Research',
            prompt: 'Research',
            official: true,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    final names = find.byKey(
      const PageStorageKey<String>('chat-sidebar-assistant-names'),
    );
    expect(
      find.descendant(of: names, matching: find.text('Official Research')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(of: names, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete assistant'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.text('Official Research'), findsNothing);
  });

  for (final offset in [0.0, 16.0]) {
    testWidgets('compact assistant editor saves at center + $offset', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(shell(locale: const Locale('zh')));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text('Writing'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: row, matching: find.byIcon(Icons.more_vert)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('编辑').last);
      await tester.pumpAndSettle();

      final name = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == 'Writing',
      );
      await tester.enterText(name, 'Edited writing');
      await tester.pumpAndSettle();
      final saveRect = tester.getRect(find.text('保存').last);
      await tester.tapAt(saveRect.center + Offset(offset, 0));
      await tester.pumpAndSettle();

      expect(scope.read(assistantProvider).last.name, 'Edited writing');
      expect(find.byKey(const ValueKey('chat-sidebar-scrim')), findsOneWidget);
      expect(scope.read(activeConversationIdProvider), 'current');
      await tester.tap(find.byKey(const ValueKey('chat-sidebar-scrim')));
      await tester.pumpAndSettle();
      expect(find.text('Old notes'), findsOneWidget);
      expect(find.byType(Drawer), findsOneWidget);
    });
  }

  testWidgets(
    'topics keep their scroll position after visiting assistant names',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      scope.read(conversationsProvider.notifier).state = [
        ...scope.read(conversationsProvider),
        for (var i = 0; i < 80; i++)
          Conversation(
            id: 'sidebar-topic-$i',
            assistantId: 'a',
            title: 'Sidebar topic $i',
            messages: [],
          ),
      ];
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      final topicList = find.byType(ListView).last;
      final list = tester.state<ScrollableState>(
        find.descendant(of: topicList, matching: find.byType(Scrollable)).first,
      );
      list.position.jumpTo(800);
      await tester.pumpAndSettle();
      final topicOffset = list.position.pixels;
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();

      final restoredTopicList = find.byType(ListView).last;
      final restoredList = tester.state<ScrollableState>(
        find
            .descendant(
              of: restoredTopicList,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(restoredList.position.pixels, topicOffset);
    },
  );

  testWidgets(
    'assistant names row actions fit a narrow dark large-text drawer',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await tester.pumpWidget(shell(brightness: Brightness.dark));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Writing'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('both assistant name buttons announce the same expansion state', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    expect(find.byTooltip('Assistant names'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    bool expanded(Finder icon) => tester
        .widgetList<Semantics>(
          find.ancestor(of: icon, matching: find.byType(Semantics)),
        )
        .any((s) => s.properties.expanded == true);
    expect(expanded(find.byIcon(CupertinoIcons.sidebar_left)), isFalse);
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    expect(expanded(find.byIcon(Icons.arrow_back_rounded)), isTrue);
  });

  testWidgets('long title stays still, reveals full text on hover and tap', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(brightness: Brightness.dark));
    await tester.pumpAndSettle();
    final label = find.text(title);
    final center = tester.getCenter(label);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getCenter(label), center);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(center);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byTooltip(title), findsOneWidget);
    expect(label, findsNWidgets(2));
    await mouse.moveTo(const Offset(5, 600));
    await tester.pumpAndSettle();
    await mouse.removePointer();
    await tester.tap(find.byKey(const ValueKey('chat-title')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byType(Dialog), matching: label),
      findsOneWidget,
    );
    expect(find.text('Current conversation'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.textContaining('Research'),
      ),
      findsOneWidget,
    );
  });
  testWidgets(
    'provider browsing, search and persisted star order leave selection untouched',
    (tester) async {
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final picker = find.byKey(const ValueKey('chat-model'));
      await revealComposerToolbar(tester);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('All providers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DeepSeek'));
      await tester.pumpAndSettle();
      expect(find.text('DeepSeek R1'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.star_border_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('model-search')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(ConstrainedInputHint),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).last, 'mini');
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.star_border_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.arrow_back).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorderItem!(0, 1);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: picker, matching: find.text('GPT-5')),
        findsOneWidget,
      );
      await revealComposerToolbar(tester);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('GPT-5 mini')).dy,
        lessThan(tester.getTopLeft(find.text('DeepSeek R1')).dy),
      );
    },
  );

  testWidgets('chat selection and provider rows use rounded ink shapes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(id: 'u1', role: 'user', content: 'A question'),
          ChatMessage(
            id: 'a1',
            role: 'assistant',
            content: '# First response\n\nA paragraph with a formula \$x^2\$.',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final titleInk = tester.widget<InkWell>(
      find.byKey(const ValueKey('chat-title')),
    );
    expect(titleInk.borderRadius, BorderRadius.circular(12));

    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pumpAndSettle();
    final paragraphRow = find.byKey(const ValueKey('chat-jump-block-0'));
    final paragraphMaterial = tester.widget<Material>(
      find.descendant(of: paragraphRow, matching: find.byType(Material)),
    );
    expect(paragraphMaterial.borderRadius, BorderRadius.circular(10));
    final paragraphInk = tester.widget<InkWell>(
      find.descendant(of: paragraphRow, matching: find.byType(InkWell)),
    );
    expect(paragraphInk.borderRadius, BorderRadius.circular(10));

    await tester.tapAt(const Offset(790, 990));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpMessages));
    await tester.pumpAndSettle();
    final message = tester.widget<ListTile>(
      find.byType(ListTile).hitTestable().first,
    );
    expect(message.selectedTileColor, isNotNull);
    expect(message.shape, isA<RoundedRectangleBorder>());
    expect(
      (message.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(12),
    );

    await tester.tapAt(const Offset(790, 990));
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(strings.chatAllProviders));
    await tester.pumpAndSettle();
    final provider = tester.widget<ListTile>(
      find.ancestor(of: find.text('DeepSeek'), matching: find.byType(ListTile)),
    );
    expect(provider.shape, isA<RoundedRectangleBorder>());
    expect(
      (provider.shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(12),
    );
  });

  testWidgets(
    'separate model configurations sharing an API ID can be starred and selected',
    (tester) async {
      await tester.pumpWidget(shell(duplicateModel: true));
      await tester.pumpAndSettle();
      final picker = find.byKey(const ValueKey('chat-model'));
      await revealComposerToolbar(tester);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('GPT-5')),
        findsOneWidget,
      );
      final custom = find.ancestor(
        of: find.text('Custom GPT'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
          of: custom,
          matching: find.byIcon(Icons.star_border_rounded),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Favorites'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text('GPT-5')),
        findsNothing,
      );
      await tester.tap(find.text('Custom GPT'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: picker, matching: find.text('Custom GPT')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets(
    'the composer waits for the journal to restore a topic, assistant and draft',
    (tester) async {
      final replay = Completer<void>();
      await tester.pumpWidget(shell(ensureTopic: true, replay: replay.future));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      expect(scope.read(activeConversationIdProvider), 'current');
      expect(find.byKey(const ValueKey('chat-model')), findsNothing);
      scope.read(conversationsProvider.notifier).state = [
        Conversation(
          id: 'current',
          assistantId: 'b',
          title: 'Restored',
          messages: [],
          draftText: 'journal draft',
        ),
      ];
      replay.complete();
      await tester.pumpAndSettle();
      expect(find.text('journal draft'), findsOneWidget);
      expect(scope.read(conversationsProvider).single.assistantId, 'b');
      expect(find.textContaining('Writing'), findsWidgets);
      scope.read(conversationsProvider.notifier).state = [];
      scope.read(activeConversationIdProvider.notifier).state = null;
      await tester.pumpAndSettle();
      expect(scope.read(conversationsProvider).single.assistantId, 'b');
    },
  );

  testWidgets('a tap outside nested settings dismisses the whole panel', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom parameters'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('first draft survives a switch even in a short viewport', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final initial = scope.read(conversationsProvider).single;
    expect(initial.assistantId, 'a');
    await tester.enterText(find.byType(TextField).last, 'first draft');
    await tester.binding.setSurfaceSize(const Size(390, 160));
    await tester.pumpAndSettle();
    expect(find.text('first draft'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New conversation').last);
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider).first.assistantId, 'a');
    expect(
      scope
          .read(conversationsProvider)
          .singleWhere((c) => c.id == initial.id)
          .draftText,
      'first draft',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('picker keeps saved model order and configured provider tabs', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'model_order': [
        'DeepSeek R1 | DeepSeek',
        'GPT-5 mini | OpenAI',
        'GPT-5 | OpenAI',
      ],
      'model_order_identities': [
        providerModelIdentity('DeepSeek', 'DeepSeek R1'),
        providerModelIdentity('OpenAI', 'GPT-5 mini'),
        providerModelIdentity('OpenAI', 'GPT-5'),
      ],
    });
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('OpenAI')).dx,
      lessThan(tester.getTopLeft(find.text('DeepSeek')).dx),
    );
    await tester.tap(find.text('OpenAI'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5 mini')).dy,
      lessThan(tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5')).dy),
    );
  });

  testWidgets(
    'returning to Chat refreshes configured order without changing selection',
    (tester) async {
      final child = shell();
      Widget tab(bool visible) =>
          ChatTabVisibility(isVisible: visible, child: child);
      await tester.pumpWidget(tab(true));
      await tester.pumpAndSettle();
      await revealComposerToolbar(tester);
      final picker = find.byKey(const ValueKey('chat-model'));
      expect(
        find.descendant(of: picker, matching: find.text('GPT-5')),
        findsOneWidget,
      );
      await tester.pumpWidget(tab(false));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('model_order_identities', [
        providerModelIdentity('OpenAI', 'GPT-5 mini'),
        providerModelIdentity('OpenAI', 'GPT-5'),
      ]);
      await tester.pumpWidget(tab(true));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: picker, matching: find.text('GPT-5')),
        findsOneWidget,
      );
      await revealComposerToolbar(tester);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5 mini')).dy,
        lessThan(tester.getTopLeft(find.widgetWithText(ListTile, 'GPT-5')).dy),
      );
    },
  );

  Future<void> openCurrentSearch(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('chat-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search messages'));
    await tester.pumpAndSettle();
  }

  testWidgets('switching to an empty topic clears search results', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    await scope.read(conversationsProvider.notifier).updateMessages('current', [
      ChatMessage(
        id: 'msg',
        role: 'user',
        content: 'needle',
        createdAt: DateTime(2025),
      ),
    ]);
    await tester.pumpAndSettle();
    await openCurrentSearch(tester);
    await tester.enterText(find.byType(TextField).first, 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    await tester.tap(find.text('Old notes'));
    await tester.pumpAndSettle();
    expect(scope.read(activeConversationIdProvider), 'old');
    expect(find.text('1/1'), findsNothing);
  });

  testWidgets('topic actions open current search on the selected topic', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'needle',
            role: 'user',
            content: 'needle',
            createdAt: DateTime(2025),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    await openCurrentSearch(tester);
    final searchField = find.byType(TextField).first;
    await tester.enterText(searchField, 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();

    final topic = find.text('Old notes');
    Focus.of(tester.element(topic)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.text('Manage topics'), findsOneWidget);
    await tester.tap(find.text('Search messages'));
    await tester.pumpAndSettle();

    expect(scope.read(activeConversationIdProvider), 'old');
    expect(find.byTooltip('Close search'), findsOneWidget);
    expect(find.byType(TextField).first, findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      isEmpty,
    );
    expect(find.text('1/1'), findsNothing);
  });

  testWidgets('resizing the viewport dismisses the previous composer anchor', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final chip = find.byKey(const ValueKey('chat-model'));
    await revealComposerToolbar(tester);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.binding.setSurfaceSize(const Size(1200, 740));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await revealComposerToolbar(tester);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.getCenter(find.text('GPT-5 mini')).dx, greaterThan(340));
  });

  testWidgets('short model picker scrolls to a selectable row', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    final chip = find.byKey(const ValueKey('chat-model'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    final mini = find.text('GPT-5 mini');
    await tester.ensureVisible(mini);
    await tester.pumpAndSettle();
    await tester.tap(mini);
    await tester.pumpAndSettle();
    expect(find.descendant(of: chip, matching: mini), findsOneWidget);
  });

  testWidgets(
    'covered chat waits for history and never rebinds an orphaned transcript',
    (tester) async {
      await tester.pumpWidget(shell(fresh: true));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(ChatPage));
      final scope = ProviderScope.containerOf(context);
      final original = scope.read(activeConversationIdProvider);
      final nav = Navigator.of(context);
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      scope.read(assistantProvider.notifier).deleteAssistant('a');
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), original);
      nav.pop();
      await tester.pumpAndSettle();
      final next = scope.read(activeConversationIdProvider);
      expect(next, isNot(original));
      expect(scope.read(conversationsProvider).first.assistantId, 'b');
      expect(scope.read(conversationsProvider).last.assistantId, 'a');
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await tester.pumpAndSettle();
      scope.read(conversationsProvider.notifier).state = [];
      scope.read(activeConversationIdProvider.notifier).state = null;
      await tester.pumpAndSettle();
      expect(scope.read(conversationsProvider), isEmpty);
      nav.pop();
      await tester.pumpAndSettle();
      expect(scope.read(conversationsProvider).single.assistantId, 'b');
    },
  );

  testWidgets('a hidden chat waits without animation after topic expiry', (
    tester,
  ) async {
    final child = shell(ensureTopic: true);
    Widget tab(bool visible) =>
        ChatTabVisibility(isVisible: visible, child: child);
    await tester.pumpWidget(tab(true));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    await tester.pumpWidget(tab(false));
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(scope.read(conversationsProvider), isEmpty);
    await tester.pumpWidget(tab(true));
    await tester.pumpAndSettle();
    expect(scope.read(conversationsProvider), hasLength(1));
  });

  testWidgets('effort follows the composer when a pending file arrives', (
    tester,
  ) async {
    final save = Completer<String>();
    AttachmentStorage.saveFileOverrideForTesting = (_, __) => save.future;
    addTearDown(AttachmentStorage.resetOverridesForTesting);
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    configureEffort(tester);
    await tester.pumpAndSettle();
    final composer = find.byType(ChatComposerWidget);
    final state = tester.state<ChatComposerWidgetState>(composer);
    final initialTop = tester.getRect(composer).top;
    final attachment = state.addPendingAttachmentForTesting(
      'note.txt',
      Uint8List.fromList([1]),
      scheduleDraftSave: false,
    );
    await tester.pump();
    expect(tester.getRect(composer).top, lessThan(initialTop));
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pump(const Duration(milliseconds: 300));
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final topWhileSaving = tester.getRect(composer).top;
    expect(find.byType(Dialog), findsOneWidget);
    final panelBottomWhileSaving =
        tester.getRect(_floatingPanelSurface()).bottom;
    expect(panelBottomWhileSaving, closeTo(topWhileSaving, 1));
    save.complete('attachments/note.txt');
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await attachment;
    await tester.pumpAndSettle();
    expect(tester.getRect(composer).top, closeTo(topWhileSaving, 1));
    expect(
      tester.getRect(_floatingPanelSurface()).bottom,
      closeTo(tester.getRect(composer).top, 1),
    );
  });

  testWidgets(
    'reply footnote shows recorded usage only and opens response details',
    (tester) async {
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(
              id: 'b',
              role: 'assistant',
              content: 'No stats',
              rawResponse: const {
                'durationMs': -3,
                'data': {
                  'usage': {'cost': -5, 'total_tokens': 'invalid'},
                },
              },
            ),
            ChatMessage(
              id: 'a',
              role: 'assistant',
              content: 'Recorded',
              rawResponse: const {
                'durationMs': 23000,
                'data': {
                  'usage': {'cost': 0.03, 'total_tokens': 460},
                },
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('tokens'), findsOneWidget);
      final stats = find.text(r'23 sec · $0.03 · 460 tokens');
      await tester.tap(stats);
      await tester.pumpAndSettle();
      expect(find.text('Data details'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('response families and rounds keep their own recorded metrics', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'b',
            role: 'assistant',
            content: 'tool round answer',
            textSections: const ['tool round ', 'answer'],
            rawResponse: const {
              'data': {
                'usage': {'cost': 1, 'total_tokens': 900},
              },
            },
          ),
          ChatMessage(
            id: 'a',
            role: 'assistant',
            content: '**Recorded**',
            rawResponse: const {
              'data': {
                'response': {
                  'usage': {
                    'total_cost': '0.12',
                    'input_tokens': 400,
                    'output_tokens': 90,
                  },
                },
              },
            },
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 steps'), findsOneWidget);
    expect(find.textContaining('900 tokens'), findsNothing);
    expect(find.text(r'$0.12 · 490 tokens'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(MessageActionRow).last,
        matching: find.byIcon(Icons.more_horiz),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Recorded'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('only replies with a preceding prompt can retry', (tester) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'orphan',
            role: 'assistant',
            content: 'Missing prompt',
          ),
          ChatMessage(id: 'user', role: 'user', content: 'Current prompt'),
          ChatMessage(id: 'answer', role: 'assistant', content: 'Actual reply'),
          ChatMessage(
            id: 'unpaired',
            role: 'assistant',
            content: 'No longer paired',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byType(MessageActionRow);
    expect(
      find.descendant(of: row.at(1), matching: find.byIcon(Icons.refresh)),
      findsOneWidget,
    );
    for (final target in [row.first, row.last]) {
      expect(
        find.descendant(of: target, matching: find.byIcon(Icons.refresh)),
        findsNothing,
      );
      await tester.tap(
        find.descendant(of: target, matching: find.byIcon(Icons.more_horiz)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Select text'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  for (final role in ['user', 'assistant']) {
    testWidgets('long press selects $role text and overflow keeps commands', (
      tester,
    ) async {
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(id: 'text', role: role, content: 'choose'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.longPress(find.text('choose', findRichText: true).first);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.text('Copy').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(role == 'user' ? UserMessageMenu : MessageActionRow),
          matching: find.byIcon(Icons.more_horiz),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }
  testWidgets('assistant overflow opens stored response and gated JSON', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'a',
            role: 'assistant',
            content: 'result',
            rawResponse: const {
              'statusCode': 200,
              'data': {'detail': 'result'},
            },
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final more = find.descendant(
      of: find.byType(MessageActionRow),
      matching: find.byIcon(Icons.more_horiz),
    );
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Select text'), findsOneWidget);
    expect(find.text('View response data'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Inspect JSON'), findsNothing);
    await tester.tap(find.text('View response data'));
    await tester.pumpAndSettle();
    expect(find.text('Data details'), findsOneWidget);
    expect(find.text('Response Body'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const ValueKey('chat-title')));
    await tester.pumpAndSettle();
    expect(find.text('DEV'), findsNothing);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inspect JSON'));
    await tester.pumpAndSettle();
    expect(find.text('JSON inspection'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Inspect JSON'), findsNothing);
    expect(more, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('sent messages expose a keyboard and secondary-click menu', (
    tester,
  ) async {
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'u',
            role: 'user',
            content: 'Context actions',
            createdAt: DateTime(2026, 1, 5, 12, 30),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final target = find.byType(UserMessageMenu);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);
    expect(find.text('2026-01-05 12:30'), findsNothing);
    await tester.tap(
      target,
      buttons: kSecondaryMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('2026-01-05 12:30'), findsOneWidget);
    expect(find.byIcon(Icons.copy_outlined), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.copy_outlined), findsNothing);
    final anchor = find.byKey(const ValueKey('message-actions-focus'));
    Focus.of(tester.element(anchor)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete_outline), findsNothing);
    expect(target, findsOneWidget);
  });

  testWidgets('short editor leaves a scrollable effort slider', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'user',
            role: 'user',
            content: 'Edit me',
            createdAt: DateTime(2026),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(UserMessageMenu).first,
        matching: find.byIcon(Icons.more_horiz),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(390, 160));
    await tester.pumpAndSettle();
    configureEffort(tester);
    await tester.pumpAndSettle();
    final effort = find.byKey(const ValueKey('chat-reasoning-chip'));
    await tester.ensureVisible(effort);
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(effort);
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    final scroll = find
        .ancestor(of: slider, matching: find.byType(SingleChildScrollView))
        .first;
    expect(tester.getSize(scroll).height, greaterThanOrEqualTo(40));
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(slider));
    await tester.pumpAndSettle();
    expect(find.text('medium'), findsWidgets);
  });

  testWidgets('model search stays usable when the keyboard opens', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('model-search')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = FakeViewPadding(
      bottom: 640 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    await tester.enterText(field, 'mini');
    await tester.pumpAndSettle();
    final result = find.text('GPT-5 mini');
    await tester.ensureVisible(result);
    await tester.pumpAndSettle();
    await tester.tap(result);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(result, findsOneWidget);
  });

  testWidgets('reasoning and general parameters stay in their own panels', (
    tester,
  ) async {
    await tester.pumpWidget(shell(customGroups: true));
    await tester.pumpAndSettle();
    configureEffort(tester);
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pumpAndSettle();
    expect(find.text('budget_tokens'), findsOneWidget);
    expect(find.text('4096'), findsNothing);
    final reasoning = tester.getRect(find.text('budget_tokens'));
    expect(
      tester.getRect(find.text('Reasoning settings')).bottom,
      lessThanOrEqualTo(reasoning.top),
    );
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom parameters'));
    await tester.pumpAndSettle();
    final general = tester.getRect(find.text('temperature'));
    expect(find.text('budget_tokens'), findsNothing);
    expect(
      tester.getRect(find.text('General')).bottom,
      lessThanOrEqualTo(general.top),
    );
    expect(
      tester.getSemantics(find.byType(Switch).first).getSemanticsData().label,
      contains('temperature'),
    );
    bool selected(String option) => tester
        .widgetList<Semantics>(
          find.ancestor(
            of: find.text(option),
            matching: find.byType(Semantics),
          ),
        )
        .any((s) => s.properties.selected == true);
    expect(selected('0.2'), isTrue);
    await tester.tap(find.text('0.5'));
    await tester.pumpAndSettle();
    expect(selected('0.2'), isFalse);
    expect(selected('0.5'), isTrue);
  });

  testWidgets('disabled reasoning keeps saved choices visible but read only', (
    tester,
  ) async {
    await tester.pumpWidget(shell(customGroups: true));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    scope.read(reasoningEnabledProvider.notifier).state = false;
    scope.read(reasoningEffortEnabledProvider.notifier).state = true;
    scope.read(reasoningParamValuesProvider.notifier).state = {
      'budget_tokens': '4096',
      'effort': 'low',
    };
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pumpAndSettle();
    expect(find.text('4096'), findsOneWidget);
    final retained = tester.widget<Switch>(find.byType(Switch).first);
    expect(retained.value, isFalse);
    final retainedBudget = tester.widget<Switch>(find.byType(Switch).last);
    expect(retainedBudget.value, isTrue);
    expect(retainedBudget.onChanged, isNull);
    final value = find.text('4096');
    expect(
      tester
          .widget<InkWell>(
            find.ancestor(of: value, matching: find.byType(InkWell)).first,
          )
          .onTap,
      isNull,
    );
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom parameters'));
    await tester.pumpAndSettle();
    expect(find.text('temperature'), findsOneWidget);
    expect(
      tester.widget<Switch>(find.byType(Switch).first).onChanged,
      isNotNull,
    );
  });

  testWidgets('short empty parameters panel supports Back and Close', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 160));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    Future<void> activate(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await activate(find.byKey(const ValueKey('chat-add')));
    await activate(find.text('Custom parameters'));
    // General parameters stay available even when the model configures no
    // extra custom parameters.
    expect(find.text('temperature'), findsOneWidget);
    expect(find.textContaining('No custom parameters'), findsNothing);
    await activate(find.byIcon(Icons.arrow_back));
    expect(find.text('Attachments and settings'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await activate(find.byKey(const ValueKey('chat-add')));
    await activate(find.byIcon(Icons.close));
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets(
    'an expired global result never applies its query to the source topic',
    (tester) async {
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      await openCurrentSearch(tester);
      await tester.tap(find.text('All conversations'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(MessageSearchPage)))
          .pop({'conversationId': 'expired', 'query': 'missing query'});
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), 'current');
      expect(find.text('missing query'), findsNothing);
    },
  );

  testWidgets(
    'global search opens deleted assistant history without a composer',
    (tester) async {
      await tester.pumpWidget(shell(ensureTopic: true));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      scope.read(conversationsProvider.notifier).state = [
        ...scope.read(conversationsProvider),
        Conversation(
          id: 'archive',
          assistantId: 'deleted',
          title: 'Archived topic',
          messages: [
            ChatMessage(
              id: 'saved',
              role: 'user',
              content: 'archive text',
              createdAt: DateTime(2025),
            ),
          ],
        ),
      ];
      await openCurrentSearch(tester);
      await tester.tap(find.text('All conversations'));
      await tester.pumpAndSettle();
      final search = find.byType(MessageSearchPage);
      await tester.enterText(
        find.descendant(of: search, matching: find.byType(TextField)),
        'archive',
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: search, matching: find.text('Archived topic')),
      );
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), 'archive');
      expect(find.text('Assistant unavailable'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-model')), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(UserMessageMenu),
          matching: find.byIcon(Icons.more_horiz),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      await tester.tap(find.text('Select text'));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == 'archive text',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-a')));
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), 'current');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('expired fullscreen draft remains available to copy', (
    tester,
  ) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final composerInput = find
        .descendant(
          of: find.byType(ChatComposerWidget),
          matching: find.byType(TextField),
        )
        .first;
    await tester.ensureVisible(composerInput);
    await tester.showKeyboard(composerInput);
    await tester.pump();
    await revealComposerToolbar(tester);
    final fullscreenButton = find.ancestor(
      of: find.byIcon(Icons.fullscreen),
      matching: find.byType(IconButton),
    );
    tester.widget<IconButton>(fullscreenButton).onPressed!();
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(TextField),
      ),
      'still editing',
    );
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
    expect(find.text('Copy'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('still editing'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('still editing'), findsNothing);
    expect(scope.read(conversationsProvider).single.messages, isEmpty);
  });

  testWidgets('model sorting closes when its topic expires', (tester) async {
    await tester.pumpWidget(shell(fresh: true));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-model')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.sort));
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableListView), findsOneWidget);
    scope.read(conversationsProvider.notifier).state = [];
    scope.read(activeConversationIdProvider.notifier).state = null;
    await tester.pumpAndSettle();
    expect(find.byType(ReorderableListView), findsNothing);
    expect(find.byKey(const ValueKey('chat-model')), findsNothing);
  });

  testWidgets('clearing the active topic dismisses its floating settings', (
    tester,
  ) async {
    for (final openSlider in [true, false]) {
      await tester.pumpWidget(shell(fresh: true));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      scope.read(reasoningEffortEnabledProvider.notifier).state = true;
      scope.read(reasoningParamValuesProvider.notifier).state = {
        'effort': 'low',
      };
      await tester.pumpAndSettle();
      await revealComposerToolbar(tester);

      if (openSlider) {
        await revealComposerToolbar(tester);
        await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
      } else {
        await tester.tap(find.byKey(const ValueKey('chat-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Custom parameters'));
      }
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      scope.read(conversationsProvider.notifier).state = [];
      scope.read(activeConversationIdProvider.notifier).state = null;
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(find.byKey(const ValueKey('chat-model')), findsNothing);
    }
  });

  testWidgets(
    'opening an unbound transcript associates it with one assistant',
    (tester) async {
      await tester.pumpWidget(shell(fresh: true));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      scope.read(conversationsProvider.notifier).state = [
        ...scope.read(conversationsProvider),
        Conversation(id: 'task-flow', title: 'Task flow', messages: []),
      ];
      await tester.pumpAndSettle();
      await tester.tap(find.text('Task flow'));
      await tester.pumpAndSettle();
      expect(scope.read(conversationsProvider).last.assistantId, 'a');
      await tester.tap(find.byKey(const ValueKey('rail-b')));
      await tester.pumpAndSettle();
      expect(find.text('Task flow'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('rail-a')));
      await tester.pumpAndSettle();
      expect(scope.read(activeConversationIdProvider), 'task-flow');
    },
  );

  testWidgets('rotating while creating an assistant keeps the form usable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create assistant'));
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(const Size(900, 680));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
          .first,
      'New helper',
    );
    final strings = AppLocalizations.of(tester.element(find.byType(Dialog)))!;
    await tester.tap(find.text(strings.mermaidSaveButton));
    await tester.pumpAndSettle();
    expect(
      scope.read(assistantProvider).any((a) => a.name == 'New helper'),
      isTrue,
    );
  });
  for (final height in [300.0, 160.0]) {
    testWidgets(
      'multiline draft with attachment leaves effort reachable at $height',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(390, height));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(shell(fresh: true));
        await tester.pumpAndSettle();
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(ChatPage)),
        );
        configureEffort(tester);
        scope.read(conversationsProvider.notifier).state = [
          ...scope.read(conversationsProvider),
          Conversation(
            id: 'draft',
            assistantId: 'a',
            title: 'Attached',
            messages: [],
            draftText: 'one\ntwo\nthree\nfour',
            draftAttachments: [
              Attachment(
                id: 'file',
                fileName: 'note.txt',
                mimeType: 'text/plain',
                fileType: 'document',
                hash: 'hash-file',
                storagePath: 'attachments/file.txt',
                fileSize: 1024,
                conversationId: 'draft',
              ),
            ],
          ),
        ];
        scope.read(conversationsProvider.notifier).selectConversation('draft');
        await tester.pumpAndSettle();
        expect(find.text('one\ntwo\nthree\nfour'), findsOneWidget);
        expect(find.text('note.txt'), findsOneWidget);
        final send = find.byIcon(Icons.arrow_upward_rounded);
        await tester.ensureVisible(send);
        await tester.pumpAndSettle();
        expect(send.hitTestable(), findsOneWidget);
        await revealComposerToolbar(tester);
        await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
        await tester.pumpAndSettle();
        final panel = _floatingPanelSurface();
        if (height == 160) {
          final viewport = find.byKey(
            const ValueKey('chat-page-composer-scroll'),
          );
          expect(
            tester.getRect(panel).bottom,
            closeTo(tester.getRect(viewport).top, 1),
          );
          final slider = find.byType(Slider);
          await tester.ensureVisible(slider);
          await tester.pumpAndSettle();
          await tester.tapAt(tester.getCenter(slider));
          await tester.pumpAndSettle();
          expect(find.text('medium'), findsWidgets);
          expect(scope.read(reasoningParamValuesProvider)['effort'], 'medium');
          return;
        }
        expect(tester.getRect(panel).bottom, closeTo(150, 1));
        final slider = find.byType(Slider);
        await tester.ensureVisible(slider);
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getCenter(slider));
        await tester.pumpAndSettle();
        expect(find.text('medium'), findsWidgets);
        expect(scope.read(reasoningParamValuesProvider)['effort'], 'medium');
        await tester.binding.setSurfaceSize(const Size(390, 680));
        await tester.pumpAndSettle();
        tester.view.viewInsets = FakeViewPadding(
          bottom: 240 * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        expect(tester.getRect(panel).bottom, closeTo(220, 1));
      },
    );
  }
  for (final width in [390.0, 1200.0]) {
    testWidgets('effort panel aligns above the composer at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      if (width < 600) {
        tester.view.viewInsets = FakeViewPadding(
          bottom: 240 * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.resetViewInsets);
      }
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      configureEffort(tester);
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      final chip = find.byKey(const ValueKey('chat-model'));
      final field = find.byType(TextField).last;
      final top = tester.getRect(field).top;
      await revealComposerToolbar(tester);
      await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      final bounds = tester.getRect(slider);
      final semanticsParent =
          find.ancestor(of: slider, matching: find.byType(Semantics)).first;
      final semantics = tester.getSemantics(semanticsParent).getSemanticsData();
      expect(semantics.label, 'Reasoning effort');
      expect(semantics.value, 'low');
      final route = ModalRoute.of(tester.element(slider))!;
      expect(route.barrierColor, isNot(Colors.transparent));
      final panel = tester.getRect(_floatingPanelSurface());
      expect(
        panel.top,
        greaterThan(
          tester.getRect(find.byKey(const ValueKey('chat-title'))).bottom,
        ),
      );
      expect(panel.bottom, lessThanOrEqualTo(top));
      expect(panel.contains(bounds.center), isTrue);
      expect(
        panel.center.dx,
        closeTo(tester.getRect(find.byType(ChatComposerWidget)).center.dx, 1),
      );
      if (width > 600) {
        expect(
          panel.left,
          greaterThan(
            tester.getRect(find.byKey(const ValueKey('rail-a'))).right,
          ),
        );
        expect(panel.width, closeTo(460, 1));
      } else {
        expect(panel.width, lessThanOrEqualTo(width - 28));
      }
      final sliderNode = tester.getSemantics(slider);
      SemanticsNode? increaseNode;
      void findIncreaseNode(SemanticsNode node) {
        if (node.getSemanticsData().increasedValue == 'medium') {
          increaseNode = node;
          return;
        }
        node.visitChildren((child) {
          findIncreaseNode(child);
          return increaseNode == null;
        });
      }

      final semanticsHandle = tester.ensureSemantics();
      findIncreaseNode(sliderNode);
      expect(increaseNode, isNotNull);
      increaseNode!.owner!.performAction(
        increaseNode!.id,
        ui.SemanticsAction.increase,
      );
      await tester.pumpAndSettle();
      expect(find.text('medium'), findsWidgets);
      expect(scope.read(reasoningParamValuesProvider)['effort'], 'medium');
      expect(tester.widget<Slider>(slider).value, 1);
      semanticsHandle.dispose();
      await tester.tapAt(bounds.center);
      await tester.pumpAndSettle();
      expect(scope.read(reasoningParamValuesProvider)['effort'], 'medium');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(slider, findsNothing);
      expect(chip, findsOneWidget);
      expect(find.byKey(const ValueKey('chat-reasoning-chip')), findsOneWidget);
    });
  }

  for (final width in [320.0, 390.0]) {
    testWidgets('seven effort dots select both endpoints at $width', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(shell());
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      configureEffort(tester);
      final entries = scope.read(providerEntriesProvider).entries;
      entries.first.configs.first.models.first.reasoningParams.first.options = [
        'low',
        'a',
        'b',
        'c',
        'd',
        'e',
        'max',
      ];
      scope.read(providerEntriesProvider.notifier).state = ProviderEntriesState(
        entries: [...entries],
      );
      await tester.pumpAndSettle();
      await revealComposerToolbar(tester);
      await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      final rect = tester.getRect(slider);
      final theme = SliderTheme.of(tester.element(slider));
      expect(tester.widget<Slider>(slider).padding, EdgeInsets.zero);
      final inset = theme.trackHeight! / 2;
      await tester.tapAt(rect.centerRight - Offset(inset, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(slider).value, 6);
      await tester.tapAt(rect.centerLeft + Offset(inset, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(slider).value, 0);
      final tick = theme.tickMarkShape!.getPreferredSize(
        sliderTheme: theme,
        isEnabled: true,
      );
      expect(
        (rect.width - 2 * inset) / 6,
        greaterThanOrEqualTo(3 * tick.width),
      );
    });
  }

  testWidgets('provider changes dismiss a retained effort slider', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    configureEffort(tester);
    await tester.pumpAndSettle();
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final entries = scope.read(providerEntriesProvider).entries;
    entries.first.configs.first.models.first.reasoningParams.first.options = [
      'new',
      'values',
    ];
    scope.read(providerEntriesProvider.notifier).state = ProviderEntriesState(
      entries: [...entries],
    );
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await revealComposerToolbar(tester);
    await tester.tap(find.byKey(const ValueKey('chat-reasoning-chip')));
    await tester.pumpAndSettle();
    expect(find.text('new'), findsWidgets);
  });

  testWidgets('sidebar query survives scrolling the field out of the cache', (
    tester,
  ) async {
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    scope.read(conversationsProvider.notifier).state = [
      ...scope.read(conversationsProvider),
      for (var i = 0; i < 80; i++)
        Conversation(
          id: 'topic-$i',
          assistantId: 'a',
          title: 'Matching $i',
          messages: [],
        ),
    ];
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey(false));
    await tester.enterText(field, 'Matching');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final list = tester.state<ScrollableState>(
      find.ancestor(of: field, matching: find.byType(Scrollable)).first,
    );
    list.position.jumpTo(1800);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    list.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Matching'), findsOneWidget);
    expect(find.text('Old notes'), findsNothing);
  });

  testWidgets(
    'French topic sections have standalone date and pinned headings',
    (tester) async {
      await tester.pumpWidget(shell(locale: const Locale('fr')));
      await tester.pumpAndSettle();
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(ChatPage)),
      );
      scope.read(conversationsProvider.notifier).state = [
        Conversation(
          id: 'pinned',
          assistantId: 'a',
          title: 'Pinned',
          isPinned: true,
          messages: [],
        ),
        ...scope.read(conversationsProvider),
        Conversation(
          id: 'yesterday',
          assistantId: 'a',
          title: 'Previous',
          updatedAt: DateUtils.addDaysToDate(DateTime.now(), -1),
          messages: [],
        ),
      ];
      await tester.pumpAndSettle();
      expect(find.text('Épinglés'), findsOneWidget);
      expect(find.text('Aujourd’hui'), findsOneWidget);
      expect(find.text('Hier'), findsOneWidget);
    },
  );

  testWidgets('assistant search keeps focus when keyboard reduces height', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey(true));
    expect(
      find.descendant(of: field, matching: find.byType(ConstrainedInputHint)),
      findsOneWidget,
    );
    await tester.enterText(field, 'Writ');
    await tester.binding.setSurfaceSize(const Size(390, 295));
    await tester.pumpAndSettle();
    expect(find.text('Writ'), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .focusNode
          .hasFocus,
      isTrue,
    );
    expect(find.text('Writing'), findsOneWidget);
  });
  testWidgets('assistant row edit saves through the chat sidebar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );
    final selectedBefore = scope.read(selectedAssistantIdProvider);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit').last);
    await tester.pumpAndSettle();

    final nameField = find.byWidgetPredicate(
      (widget) => widget is TextField && widget.controller?.text == 'Writing',
    );
    expect(nameField, findsOneWidget);
    await tester.enterText(nameField, 'Writing edited');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    expect(
      scope.read(assistantProvider).singleWhere((a) => a.id == 'b').name,
      'Writing edited',
    );
    expect(scope.read(selectedAssistantIdProvider), selectedBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('assistant deletion can cancel or confirm for active assistant', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell());
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(ChatPage)),
    );

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.sidebar_left).first);
    await tester.pumpAndSettle();

    Future<void> chooseActiveDelete() async {
      final drawer = find.byType(Drawer);
      await tester.tap(
        find
            .descendant(of: drawer, matching: find.byTooltip('More actions'))
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();
    }

    await chooseActiveDelete();
    expect(find.text('Delete assistant'), findsOneWidget);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(scope.read(assistantProvider).any((a) => a.id == 'a'), isTrue);
    expect(scope.read(activeConversationIdProvider), 'current');

    await chooseActiveDelete();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(scope.read(assistantProvider).any((a) => a.id == 'a'), isFalse);
    expect(find.byType(ChatPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large French general parameters scroll at 4x', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(locale: const Locale('fr')));
    await tester.pumpAndSettle();
    final labels = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.byKey(const ValueKey('chat-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(labels.chatCustomParameters));
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final scrollable = Scrollable.of(tester.element(find.text('temperature')));
    final position = scrollable.position;
    expect(position.maxScrollExtent, greaterThan(0));
    // The rows build lazily and earlier rows scroll out of the tree, so keep
    // the panel's scrollable element rather than re-finding it through text.
    await tester.scrollUntilVisible(
      find.text('seed'),
      200,
      scrollable: find.byElementPredicate(
        (element) => element == scrollable.context,
      ),
    );
    await tester.pumpAndSettle();
    final last = find.text('seed');
    expect(last, findsOneWidget);
    expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(640));
  });

  testWidgets(
    'jump panel opens from the narrow chat header and navigates to a message',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(id: 'u1', role: 'user', content: 'First question'),
            ChatMessage(
              id: 'a1',
              role: 'assistant',
              content:
                  '# First response\n\n${List.generate(28, (i) => 'Filler paragraph $i with enough content to make the reply taller than the phone viewport.').join('\n\n')}',
            ),
            ChatMessage(id: 'u2', role: 'user', content: 'Target question'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-jump')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(ChatPage)),
      )!;
      expect(find.text(strings.chatJumpTitle), findsOneWidget);
      await tester.tap(find.text(strings.chatJumpParagraphs));
      await tester.pumpAndSettle();
      expect(find.text('First response').last, findsOneWidget);
      final firstHeading = find.text('First response').first;
      final headingTopBefore = tester.getTopLeft(firstHeading).dy;
      await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
      await tester.pumpAndSettle();
      final headingTopAfter = tester.getTopLeft(find.text('First response')).dy;
      expect(headingTopAfter, greaterThan(headingTopBefore + 100));
      expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(strings.chatJumpMessages));
      await tester.pumpAndSettle();
      expect(find.byTooltip(strings.chatJumpMessages), findsAtLeastNWidgets(1));
      expect(find.byTooltip(strings.chatJumpNext), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('chat-jump-panel')),
          matching: find.textContaining('# First response'),
        ),
        findsNothing,
      );
      final targetRow = find.byKey(const ValueKey('chat-jump-message-u2'));
      await tester.ensureVisible(targetRow);
      await tester.pumpAndSettle();
      await tester.tap(targetRow);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(strings.chatJumpTitle), findsNothing);
      expect(find.byKey(const ValueKey('chat-more')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'outline headings retain text block boundaries around tool calls',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(
              id: 'segmented-reply',
              role: 'assistant',
              content:
                  'intro prose\n\n# Intro heading\n\nintro follow-up prose\n\nanswer prose\n\n# Answer heading\n\nanswer follow-up prose',
              blocks: const [
                TextBlock(
                  text:
                      'intro prose\n\n# Intro heading\n\nintro follow-up prose',
                ),
                ToolCallBlock(
                  id: 'lookup',
                  name: 'search',
                  status: ToolCallStatus.completed,
                ),
                TextBlock(
                  text:
                      'answer prose\n\n# Answer heading\n\nanswer follow-up prose',
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(ChatPage)),
      )!;
      await tester.tap(find.text(strings.chatJumpParagraphs));
      await tester.pumpAndSettle();
      final panel = find.byKey(
        const ValueKey('chat-jump-headings-segmented-reply'),
      );
      expect(
        find.descendant(
          of: panel,
          matching: find.textContaining('intro prose'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Intro heading')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Answer heading')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: panel,
          matching: find.text('intro follow-up prose'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: panel, matching: find.text('answer prose')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: panel,
          matching: find.text('answer follow-up prose'),
        ),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-jump-block-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-jump-block-2')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('streaming code block keeps its state as source grows', (
    tester,
  ) async {
    Widget markdown(String source) => MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ReadingSelectionArea(
              child: ChatMarkdown(data: source, streaming: true),
            ),
          ),
        );
    await tester.pumpWidget(markdown('```dart\nfinal answer = 4;'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final codeState = tester.state(find.byType(CodeBlockSourceView));
    await tester.pumpWidget(
      markdown('```dart\nfinal answer = 42;\nprint(answer);'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      identical(codeState, tester.state(find.byType(CodeBlockSourceView))),
      isTrue,
    );
  });

  testWidgets('pending TeX code source is tagged as a display formula', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: ReadingSelectionArea(
            child: ChatMarkdown(data: '```tex\nx + 1', streaming: true),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final source = tester.widget<SourceAtom>(find.byType(SourceAtom));
    expect(source.isDisplayFormula, isTrue);
    expect(source.codeSource, 'x + 1');
  });

  testWidgets('jump panel follows the drawer breakpoint on resize', (
    tester,
  ) async {
    final width = ValueNotifier<double>(640);
    addTearDown(width.dispose);
    await tester.pumpWidget(
      Center(
        child: ValueListenableBuilder<double>(
          valueListenable: width,
          builder: (_, value, child) => SizedBox(width: value, child: child),
          child: shell(
            initialMessages: [
              ChatMessage(id: 'u1', role: 'user', content: 'A message'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final size in [639.0, 640.0]) {
      width.value = size;
      await tester.pumpAndSettle();
      final menu = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.menu),
      );
      expect(menu.isSelected, size < 640 ? null : true);
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pumpAndSettle();
      final panel = find.byType(size < 640 ? BottomSheet : Dialog);
      expect(panel, findsOneWidget);
      Navigator.of(tester.element(panel)).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'Jump keeps the split and the start action stable across rapid selections',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        shell(
          initialMessages: [
            for (final id in ['a', 'b'])
              ChatMessage(
                id: id,
                role: 'assistant',
                content: List.generate(
                  14,
                  (i) => '## Heading $id $i',
                ).join('\n\n'),
              ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pumpAndSettle();
      final divider = find.byKey(const ValueKey('chat-jump-pane-resize'));
      final start = find.byKey(const ValueKey('chat-jump-message-start'));
      final before = tester.getCenter(divider).dy;
      await tester.drag(divider, const Offset(0, 85));
      await tester.pumpAndSettle();
      final after = tester.getCenter(divider).dy;
      expect(after, greaterThan(before + 40));
      for (final id in ['a', 'b', 'a']) {
        await tester.tap(find.byKey(ValueKey('chat-jump-outline-$id')));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(tester.getCenter(divider).dy, closeTo(after, 1));
      final pinned = tester.getCenter(start);
      await tester.drag(
        find.byKey(const ValueKey('chat-jump-headings-a')),
        const Offset(0, -180),
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(start), pinned);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('wide jump panel stays in a bounded floating dialog', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(id: 'u1', role: 'user', content: 'A message'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('chat-jump-panel'))).width,
      lessThanOrEqualTo(600),
    );
    final panelLists = tester
        .widgetList<ListView>(
          find.descendant(
            of: find.byKey(const ValueKey('chat-jump-panel')),
            matching: find.byType(ListView),
          ),
        )
        .toList();
    expect(panelLists, hasLength(2));
    expect(panelLists.every((list) => list.primary == false), isTrue);
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byTooltip('Close'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final empty in [true, false]) {
    testWidgets('search opens from More with empty=$empty', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        shell(pushed: true, fresh: empty, brightness: Brightness.dark),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Search messages'), findsNothing);
      final temporary = find.byKey(const ValueKey('chat-temporary-toggle'));
      expect(tester.widget<IconButton>(temporary).onPressed == null, empty);
      await openCurrentSearch(tester);
      expect(find.byTooltip('Close search'), findsOneWidget);
    });
  }

  testWidgets(
    'narrow wide viewport keeps sheet margins and attachment summaries',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(620, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(
              id: 'u1',
              role: 'user',
              content: '',
              attachments: [
                Attachment(
                  fileName: 'field photo.jpg',
                  mimeType: 'image/jpeg',
                  fileType: 'image',
                  hash: 'hash',
                  storagePath: '/tmp/photo.jpg',
                  fileSize: 5,
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pumpAndSettle();
      expect(find.textContaining('field photo.jpg'), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('jump panel loads older history before navigating to it', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          for (var i = 0; i < 24; i++)
            ChatMessage(
              id: 'u$i',
              role: 'user',
              content: i == 0 ? 'Older target' : 'Question $i',
            ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('chat-jump-panel'))).height,
      lessThanOrEqualTo(608),
    );
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.byIcon(Icons.more_horiz),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpFirst));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ListTile &&
            widget.selected &&
            widget.key == const ValueKey('chat-jump-message-u0'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final width in [390.0, 1100.0]) {
    testWidgets('lazy Jump fades to the exact heading at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        shell(
          initialMessages: [
            ChatMessage(
              id: 'old',
              role: 'assistant',
              content:
                  '## First section\n\nA paragraph before the target.\n\n## Destination\n\nDetails.',
            ),
            for (var i = 0; i < 24; i++)
              ChatMessage(id: 'q$i', role: 'user', content: 'Question $i'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      Finder by(String id) => find.byKey(ValueKey(id));
      final panel = by('chat-jump-panel');
      await tester.tap(by('chat-jump'));
      await tester.pumpAndSettle();
      if (width < 600) {
        await tester.tap(
          find.descendant(of: panel, matching: find.byIcon(Icons.more_horiz)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('First message'));
      } else {
        await tester.tap(find.byIcon(Icons.first_page));
      }
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: panel, matching: find.text('Destination')),
        findsOneWidget,
      );
      await tester.tap(by('chat-jump-block-1'));
      final cover = by('chat-jump-seek-viewport-freeze');
      await tester.pump();
      expect(cover, findsOneWidget);
      var faded = false;
      for (int i = 0; i < 25; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (cover.evaluate().isEmpty) break;
        final fade = find.descendant(
          of: cover,
          matching: find.byType(FadeTransition),
        );
        if (fade.evaluate().isNotEmpty) {
          final opacity =
              tester.widget<FadeTransition>(fade.first).opacity.value;
          if (opacity > 0 && opacity < 1) faded = true;
        }
      }
      expect(faded, isTrue);
      expect(cover, findsNothing);
      final heading = tester.getRect(
        find.descendant(
          of: find.byType(Scaffold).first,
          matching: find.text('Destination'),
        ),
      );
      expect(heading.top, closeTo(68, 3));
      expect(
        tester.getRect(by('chat-jump-target-highlight')).overlaps(heading),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('outline jumps to a heading in the selected message', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'outline-navigation',
            role: 'assistant',
            content:
                'Opening prose\n\nTarget heading\n\n${List.generate(10, (i) => "Filler paragraph $i keeps the heading far from its duplicate.").join("\n\n")}\n\n# First heading\n\n## Target heading\n\nTarget section body',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 5000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final target = find.byKey(const ValueKey('chat-jump-block-1'));
    expect(target, findsOneWidget);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final targetHeading = tester.getRect(find.text('Target heading').last);
    final jumpHighlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(jumpHighlight.overlaps(targetHeading), isTrue);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('chat-jump-block-1')))
          .hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('outline highlights the heading at the reading position', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'reading-position-reply',
            role: 'assistant',
            content:
                '# First reading section\n\n${List.filled(24, 'Earlier paragraph text.').join('\n\n')}\n\n| Reading section heading | Value |\n| --- | --- |\n| Reading section heading | 1 |\n\n## Reading section heading\n\n${List.filled(24, 'Later paragraph text.').join('\n\n')}\n\n### Final reading section',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Reading section heading').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final selectedHeading = tester.widgetList<Semantics>(
      find.ancestor(
        of: find.text('Reading section heading'),
        matching: find.byType(Semantics),
      ),
    );
    expect(
      selectedHeading.any((semantics) => semantics.properties.selected == true),
      isTrue,
    );
  });

  testWidgets('reading position preserves a literal leading hash in a title', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'literal-hash-reading-position-reply',
            role: 'assistant',
            content:
                '# Earlier section\n\n${List.filled(24, 'Earlier paragraph text.').join('\n\n')}\n\n# ## Literal title\n\n${List.filled(24, 'Later paragraph text.').join('\n\n')}',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('## Literal title').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('chat-jump-block-1')))
          .hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );
  });

  testWidgets('reading-position selection skips same-text prose', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'same-text-prose-heading-reply',
            role: 'assistant',
            content: 'Repeated\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Repeated').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('chat-jump-block-0')))
          .hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );
  });

  testWidgets('message row jump derives a heading selection on reopen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'message-row-jump-reply',
            role: 'assistant',
            content: '# First heading\n\n## Second heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey('chat-jump-panel')),
            matching: find.byTooltip(strings.chatJumpMessages),
          )
          .last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpFirst));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final selected = tester
        .widgetList<Semantics>(
          find.descendant(
            of: find.byKey(const ValueKey('chat-jump-panel')),
            matching: find.byType(Semantics),
          ),
        )
        .any((semantics) => semantics.properties.selected == true);
    expect(selected, isTrue);
  });

  testWidgets('role filter selection is retained when jump panel reopens', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'filter-user',
            role: 'user',
            content: 'User question',
          ),
          ChatMessage(
            id: 'filter-assistant',
            role: 'assistant',
            content: '# Assistant heading\n\nAssistant response',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    final jump = find.byKey(const ValueKey('chat-jump'));
    await tester.tap(jump);
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final firstHeading = find.descendant(
      of: find.byKey(const ValueKey('chat-jump-panel')),
      matching: find.text('Assistant heading'),
    );
    await tester.tap(firstHeading);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);

    await tester.tap(jump);
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpAll).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpUser).last);
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    final selectedRows = tester
        .widgetList<ListTile>(
          find.descendant(of: panel, matching: find.byType(ListTile)),
        )
        .where((tile) => tile.selected)
        .toList();
    expect(selectedRows, hasLength(1));
    final userRow = find.ancestor(
      of: find.text('User question'),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(userRow).selected, isTrue);

    await tester.tapAt(const Offset(12, 12));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    await tester.tap(jump);
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(strings.chatJumpNoHeadings), findsOneWidget);
  });

  testWidgets('short jump sheet keeps all message controls reachable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      shell(
        initialMessages: [
          for (var i = 0; i < 16; i++)
            ChatMessage(
              id: 'message-$i',
              role: i.isEven ? 'user' : 'assistant',
              content: 'Message $i',
            ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final panelConstraints = tester.widgetList<ConstrainedBox>(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.byType(ConstrainedBox),
      ),
    );
    expect(
      panelConstraints.map((constraints) => constraints.constraints.maxHeight),
      contains(256.0),
    );
    final dividerSemantics = tester
        .getSemantics(find.byKey(const ValueKey('chat-jump-pane-resize')))
        .getSemanticsData();
    expect(dividerSemantics.hasFlag(ui.SemanticsFlag.isSlider), isTrue);
    expect(dividerSemantics.hasAction(ui.SemanticsAction.increase), isTrue);
    expect(dividerSemantics.hasAction(ui.SemanticsAction.decrease), isTrue);
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    expect(find.byTooltip(strings.chatJumpFirst), findsNothing);
    expect(find.byTooltip(strings.chatJumpPrevious), findsOneWidget);
    expect(find.byTooltip(strings.chatJumpNext), findsOneWidget);
    expect(find.byTooltip(strings.chatJumpLast), findsNothing);
    await tester.tap(find.byTooltip(strings.chatJumpMessages).last);
    await tester.pumpAndSettle();
    expect(find.text(strings.chatJumpFirst), findsOneWidget);
    expect(find.text(strings.chatJumpLast), findsOneWidget);
    expect(find.text(strings.chatJumpAll), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('message arrows select rows without leaving the jump panel', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(id: 'arrow-u1', role: 'user', content: 'First'),
          ChatMessage(id: 'arrow-a1', role: 'assistant', content: 'Second'),
          ChatMessage(id: 'arrow-u2', role: 'user', content: 'Third'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.byTooltip(strings.chatJumpPrevious));
    await tester.pumpAndSettle();
    expect(find.text(strings.chatJumpTitle), findsOneWidget);
    final selectedTile = find.byWidgetPredicate(
      (widget) => widget is ListTile && widget.selected,
    );
    expect(selectedTile, findsOneWidget);
    expect(
      find.descendant(of: selectedTile, matching: find.text('Second')),
      findsOneWidget,
    );
  });

  testWidgets('tall jump sheet respects the 640 dp height cap', (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(id: 'tall-sheet-message', role: 'user', content: 'A'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final constraints = tester.widgetList<ConstrainedBox>(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.byType(ConstrainedBox),
      ),
    );
    expect(
      constraints.map((box) => box.constraints.maxHeight),
      contains(640.0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('indented setext candidate is not listed as a heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'indented-setext-reply',
            role: 'assistant',
            content: 'Indented heading candidate\n    --',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsNothing);
    expect(
      find.descendant(
        of: panel,
        matching: find.text(strings.chatJumpNoHeadings),
      ),
      findsOneWidget,
    );
  });

  testWidgets('table delimiters do not become setext headings', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'table-only-reply',
            role: 'assistant',
            content: 'Name | Value\n--- | ---\nItem | 1\n---',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsNothing);
    expect(
      find.descendant(
        of: panel,
        matching: find.text(strings.chatJumpNoHeadings),
      ),
      findsOneWidget,
    );
  });

  testWidgets('setext scan does not cross a list boundary', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'list-setext-reply',
            role: 'assistant',
            content: 'Title\n- list item\n===',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Title'), findsNothing);
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsNothing);
    expect(find.text(strings.chatJumpNoHeadings), findsOneWidget);
  });

  testWidgets('list item setext headings keep their container', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'nested-setext-reply',
            role: 'assistant',
            content: '- Nested section\n  ---',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Nested section'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('blockquote list setext headings keep their indentation', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'blockquote-list-setext-reply',
            role: 'assistant',
            content: '> - Nested section\n>   ---',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Nested section'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('nested list headings are not treated as indented code', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'nested-list-atx-reply',
            role: 'assistant',
            content: '- Parent\n  - Child\n    ## Child heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Child heading'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('nested list setext headings are not treated as indented code', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'nested-list-setext-reply',
            role: 'assistant',
            content: '- Parent\n  - Child\n    ---',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Child'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('thematic break before Setext heading is not heading text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'thematic-before-setext-reply',
            role: 'assistant',
            content: '---\nReal heading\n===',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Real heading')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('--- Real heading')),
      findsNothing,
    );
  });

  testWidgets('setext scan does not cross blockquote boundaries', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'blockquote-setext-reply',
            role: 'assistant',
            content: 'Intro\n> quoted text\n---',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsNothing);
    expect(find.text(strings.chatJumpNoHeadings), findsOneWidget);
  });

  testWidgets('setext scan stops at thematic breaks', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'thematic-setext-reply',
            role: 'assistant',
            content: 'Intro\n* * *\nReal heading\n===',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Real heading')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Intro')),
      findsNothing,
    );
  });

  testWidgets('outline lists only headings from the selected message', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'selected-assistant',
            role: 'assistant',
            content:
                'Question body\n\n# Top heading\n## H2 heading\n### H3 heading\n#### H4 heading\n##### H5 heading\n###### H6 heading\n\nSetext title\n=========\n\nLong Setext title\ncontinued line\n===\n\nHidden user prose\n\n```md\n# Fake code heading\n    ```\n## Fake still fenced heading\n\t```\n```\n\n## After code blocks',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final firstHeading = find.byKey(const ValueKey('chat-jump-block-0'));
    final secondHeading = find.byKey(const ValueKey('chat-jump-block-1'));
    final headingList = find.byKey(
      const ValueKey('chat-jump-headings-selected-assistant'),
    );
    for (var i = 0; i < 16 && firstHeading.evaluate().isEmpty; i++) {
      await tester.drag(headingList, const Offset(0, 240));
      await tester.pumpAndSettle();
    }
    expect(firstHeading, findsOneWidget);
    expect(secondHeading, findsOneWidget);
    final firstHeadingText = find.descendant(
      of: firstHeading,
      matching: find.text('Top heading'),
    );
    final secondHeadingText = find.descendant(
      of: secondHeading,
      matching: find.text('H2 heading'),
    );
    expect(
      tester.getTopLeft(secondHeadingText).dx -
          tester.getTopLeft(firstHeadingText).dx,
      closeTo(16, 0.5),
    );
    final lastHeading = find.byKey(const ValueKey('chat-jump-block-8'));
    for (var i = 0; i < 16 && lastHeading.evaluate().isEmpty; i++) {
      await tester.drag(headingList, const Offset(0, -240));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('chat-jump-block-8')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-9')), findsNothing);
    expect(
      find.descendant(
        of: headingList,
        matching: find.textContaining('Hidden user prose'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(of: headingList, matching: find.byIcon(Icons.code)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: headingList,
        matching: find.byType(DropdownButton<String>),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('plain user text shows no heading state', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'user-markdown-looking-text',
            role: 'user',
            content: 'Question body\n\n# Section\n## Subsection',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(strings.chatJumpNoHeadings), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsNothing);
  });

  testWidgets('root indented code is absent from outline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'root-indented-code-heading-reply',
            role: 'assistant',
            content: '    ## Fake\n\n## Real',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Real')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Fake')),
      findsNothing,
    );
  });

  testWidgets('nested list heading remains in outline', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'nested-list-heading-reply',
            role: 'assistant',
            content: '- Parent\n  - Child\n    - ## Nested heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Nested heading')),
      findsOneWidget,
    );
  });

  testWidgets('heading with footnote can be jumped to', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'footnote-heading-reply',
            role: 'assistant',
            content: '# Result[^note]\n\n[^note]: Footnote text',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
  });

  testWidgets('outline skips indented code and keeps following headings', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'indented-code-outline-reply',
            role: 'assistant',
            content:
                '# Visible heading\n\n    # Fake indented heading\n\n## Following heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Visible heading')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Following heading')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Fake indented heading')),
      findsNothing,
    );
  });

  testWidgets('indented code duplicate does not mask a real heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'duplicate-indented-code-reply',
            role: 'assistant',
            content: '# Repeated\n\n    ## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
  });

  testWidgets('indented code duplicate does not mask a Setext heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'setext-code-duplicate-reply',
            role: 'assistant',
            content: 'Child\n---\n\n    ## Child',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
  });

  testWidgets('nested Setext heading is not replaced by indented code', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'nested-setext-code-duplicate-reply',
            role: 'assistant',
            content: '- Parent\n  - Child\n    ---\n\n        ## Child',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final childHeading = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(childHeading, findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    await tester.tap(childHeading);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
  });

  testWidgets('inline heading punctuation remains in outline label', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'punctuation-heading-reply',
            role: 'assistant',
            content: '# `snake_case`',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('snake_case'), findsOneWidget);
  });

  testWidgets('list text consumes duplicate heading occurrences', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'list-heading-duplicate-reply',
            role: 'assistant',
            content: '- Repeated\n\n## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
  });

  testWidgets('list-indented code does not steal a same-named heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'same-text-list-indented-code-reply',
            role: 'assistant',
            content: '- Parent\n\n      Repeated\n\n  ## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  for (final separator in [' ', '\t']) {
    testWidgets(
      'mixed indentation keeps a nested heading after a ${separator == " " ? "space" : "tab"} list marker',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          shell(
            initialMessages: [
              ChatMessage(
                id: 'tab-list-heading-reply',
                role: 'assistant',
                content: '-${separator}Parent\n\n  \t## Repeated',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('chat-jump')));
        await tester.pumpAndSettle();
        final strings = AppLocalizations.of(
          tester.element(find.byType(ChatPage)),
        )!;
        await tester.tap(find.text(strings.chatJumpParagraphs));
        await tester.pump(const Duration(milliseconds: 250));
        final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
        expect(headingRow, findsOneWidget);
        await tester.tap(headingRow);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
        final heading = tester.getRect(find.text('Repeated'));
        final highlight = tester.getRect(
          find.byKey(const ValueKey('chat-jump-target-highlight')),
        );
        expect(highlight.overlaps(heading), isTrue);
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  testWidgets('top-level indented code duplicate does not hide heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'top-level-code-heading-duplicate-reply',
            role: 'assistant',
            content: '    # Repeated\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('indented code body does not steal a same-named heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'same-text-indented-code-reply',
            role: 'assistant',
            content: '    Repeated\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('tab-indented code body does not steal a same-named heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'same-text-tab-indented-code-reply',
            role: 'assistant',
            content: '\tRepeated\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('indented code does not subtract a prior same-text paragraph', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'same-text-prose-and-code-reply',
            role: 'assistant',
            content: 'Repeated\n\n    Repeated\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final prose = tester.getRect(find.text('Repeated').first);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    expect(highlight.overlaps(prose), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('indented code does not shift duplicate heading destinations', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'same-heading-with-indented-code-duplicate-reply',
            role: 'assistant',
            content: '# Same\n\n    Same\n\n# Same',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    final secondHeadingRow = find.byKey(const ValueKey('chat-jump-block-1'));
    expect(secondHeadingRow, findsOneWidget);
    await tester.tap(secondHeadingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final firstHeading = tester.getRect(find.text('Same').first);
    final heading = tester.getRect(find.text('Same').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    expect(highlight.overlaps(firstHeading), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('search navigation clears retained outline message selection', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final longTail = List.filled(
      24,
      'Long searchable message tail.',
    ).join('\n\n');
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'short-outline-selection',
            role: 'assistant',
            content: '# Chosen short message',
          ),
          ChatMessage(
            id: 'search-navigation-target',
            role: 'assistant',
            content: '# Search target\n\nneedle\n\n$longTail',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final initialPanel = find.byKey(const ValueKey('chat-jump-panel'));
    await tester.tap(
      find.descendant(
        of: initialPanel,
        matching: find.byKey(
          const ValueKey('chat-jump-outline-short-outline-selection'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(initialPanel, findsOneWidget);
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(initialPanel, findsNothing);

    await openCurrentSearch(tester);
    await tester.enterText(find.byType(TextField).first, 'needle');
    await tester.pumpAndSettle();
    expect(find.text('1/1'), findsOneWidget);
    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    expect(
      find.descendant(of: panel, matching: find.text(strings.chatJumpMessages)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: panel,
        matching: find.text(strings.chatJumpParagraphs),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: panel,
        matching: find.byKey(const ValueKey('chat-jump-message-start')),
      ),
      findsOneWidget,
    );
    final selectedTarget = find.ancestor(
      of: find.descendant(
        of: panel,
        matching: find.textContaining('Search target'),
      ),
      matching: find.byType(ListTile),
    );
    final oldSelection = find.ancestor(
      of: find.descendant(
        of: panel,
        matching: find.textContaining('Chosen short message'),
      ),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(selectedTarget).selected, isTrue);
    expect(tester.widget<ListTile>(oldSelection).selected, isFalse);
  });

  testWidgets('footnote text does not steal a later heading destination', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'footnote-same-text-as-heading-reply',
            role: 'assistant',
            content: 'Reference[^note].\n\n[^note]: Same\n\n# Same',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final footnote = tester.getRect(find.text('Same').first);
    final heading = tester.getRect(find.text('Same').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    expect(highlight.overlaps(footnote), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('indented code heading preserves a trailing hash in its text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'csharp-indented-code-heading-reply',
            role: 'assistant',
            content: '    # C#\n\n# C#',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('C#'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('raw HTML heading text cannot unmask an indented code heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'raw-html-indented-code-heading-reply',
            role: 'assistant',
            content: '<h2>\n## Same\n</h2>\n\n    ## Same\n\n## Same',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
  });

  testWidgets('adjacent text blocks share heading text when rendered', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'split-rendered-heading-reply',
            role: 'assistant',
            content: '# Partial title',
            blocks: const [
              TextBlock(text: '# Part'),
              TextBlock(text: 'ial title'),
            ],
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey('chat-jump-headings-split-rendered-heading-reply'),
        ),
        matching: find.text('Partial title'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Partial title').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('citation tags in headings keep a navigable text placeholder', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'citation-heading-reply',
            role: 'assistant',
            content: '# Citation heading [1]',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(
      find.textContaining('Citation heading').last,
    );
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('inline code heading text is not parsed a second time', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'inline-link-code-heading-reply',
            role: 'assistant',
            content: '# Inline literal `[label](https://example.com)`',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Inline literal [label](https://example.com)'),
      ),
      findsOneWidget,
    );
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(
      find
          .text(
            'Inline literal [label](https://example.com)',
            findRichText: true,
          )
          .last,
    );
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('thematic break preserves a same-named Setext heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'thematic-break-setext-code-duplicate-reply',
            role: 'assistant',
            content: '---\nRepeated\n===\n\n    # Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('nested-list heading survives a same-named code duplicate', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'nested-list-code-heading-duplicate-reply',
            role: 'assistant',
            content: '    ## Repeated\n\n- Parent\n  - Child\n    ## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('outline excludes raw HTML heading elements', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'raw-html-heading-reply',
            role: 'assistant',
            content: '<h2><em>Repeated</em></h2>\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Repeated')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('raw HTML heading text does not add or steal outline entries', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'raw-html-markdown-heading-reply',
            role: 'assistant',
            content:
                '<h2>\n## Literal title\n</h2>\n\n# Literal title\n\n# ## Literal title\n\n# Real heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('## Literal title')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Literal title')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Real heading')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-jump-block-3')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    var heading = tester.getRect(find.text('Literal title').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));

    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    heading = tester.getRect(find.text('## Literal title').last);
    final duplicateHighlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(duplicateHighlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('inline raw HTML heading text does not steal a later heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'inline-raw-html-heading-reply',
            role: 'assistant',
            content: '<span><h2>Repeated</h2></span>\n\n## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Repeated')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final repeated = find.text('Repeated', findRichText: true);
    expect(repeated, findsNWidgets(2));
    final rawHtmlHeading = tester.getRect(repeated.first);
    final markdownHeading = tester.getRect(repeated.last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(markdownHeading), isTrue);
    expect(highlight.overlaps(rawHtmlHeading), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'legacy streaming outline ignores the trailing cursor when jumping',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        shell(
          streamManager: _LegacyOutlineStreamManager(),
          legacyReply: '# Legacy heading',
        ),
      );
      // The streaming cursor animates continuously.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const ValueKey('chat-jump')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final strings = AppLocalizations.of(
        tester.element(find.byType(ChatPage)),
      )!;
      await tester.tap(find.text(strings.chatJumpParagraphs));
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.descendant(
          of: find.byKey(
            const ValueKey('chat-jump-headings-live-outline-reply'),
          ),
          matching: find.text('Legacy heading'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
      final highlight = find.byKey(
        const ValueKey('chat-jump-target-highlight'),
      );
      for (int i = 0; i < 30 && highlight.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 32));
      }
      expect(highlight, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('live outline refresh replaces stale history text blocks', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(shell(streamManager: _LiveOutlineStreamManager()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));

    final panel = find.byKey(
      const ValueKey('chat-jump-headings-live-outline-reply'),
    );
    expect(
      find.descendant(of: panel, matching: find.text('Current heading')),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: panel, matching: find.text('Stale heading')),
      findsNothing,
    );
    final headingRow = find.byKey(const ValueKey('chat-jump-block-1'));
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Current heading').last);
    final firstHeading = tester.getRect(find.text('Current heading').first);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    expect(highlight.overlaps(firstHeading), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('outline includes Markdown headings inside HTML wrappers', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'markdown-heading-inside-html-wrapper-reply',
            role: 'assistant',
            content: '<div>\n## Inside\n</div>',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    expect(headingRow, findsOneWidget);
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Inside'));
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('quoted nested indented code heading is excluded', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-list-indented-code-reply',
            role: 'assistant',
            content:
                '> - Parent\n>   - Child\n>\n>         ## Fake indented code\n\n## Real heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Fake indented code'),
      ),
      findsNothing,
    );
  });

  testWidgets('quoted fenced code duplicate does not hide real heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-fenced-code-duplicate-reply',
            role: 'assistant',
            content: '> ```\n>\n>     ## Repeated\n> ```\n> ## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);
  });

  testWidgets('code text does not shift heading target occurrences', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final spacer = List.generate(
      14,
      (index) => 'Spacer paragraph $index',
    ).join('\n\n');
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'code-heading-duplicate-reply',
            role: 'assistant',
            content:
                '```text\nRepeated\n```\n\n$spacer\n\n# Repeated\n\n$spacer\n\n## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final firstHeading = find.byKey(const ValueKey('chat-jump-block-0'));
    await tester.tap(firstHeading);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final repeatedText = find.text('Repeated');
    expect(repeatedText, findsNWidgets(3));
    expect(
      tester.getTopLeft(repeatedText.at(0)).dy,
      lessThan(tester.getTopLeft(repeatedText.at(1)).dy - 100),
    );
    expect(
      tester.getTopLeft(repeatedText.at(1)).dy,
      inInclusiveRange(-100, 80),
    );
    expect(tester.getTopLeft(repeatedText.at(2)).dy, greaterThan(100));
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('chat-jump-block-0')))
          .hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );
  });

  testWidgets('code-only duplicate does not block heading jump', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'code-only-heading-duplicate-reply',
            role: 'assistant',
            content: '```text\nRepeated\n```\n\n# Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
  });

  testWidgets('inline math heading can be jumped to', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'inline-math-heading-reply',
            role: 'assistant',
            content: r'# Value $x$',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Value x'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('chat-jump-block-0')))
          .hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );
  });

  testWidgets('inline image heading can be jumped to', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'inline-image-heading-reply',
            role: 'assistant',
            content: r'# Before ![cat](https://example.invalid/cat.png) after',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Before cat after'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('chat-jump-block-0')))
          .hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );
  });

  testWidgets('quoted Setext duplicate keeps code and heading occurrences', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-setext-duplicate-reply',
            role: 'assistant',
            content: '> Same\n> ---\n\n    ## Same\n\n## Same',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-2')), findsNothing);
  });

  testWidgets('quoted Setext heading omitted by renderer is not listed', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const quotedSource =
        '> Repeated\n> * * *\n> Repeated\n> ===\n\n    Repeated\n\n# Repeated';
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-thematic-setext-code-duplicate-reply',
            role: 'assistant',
            content: quotedSource,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final prose = tester.getRect(find.text('Repeated').first);
    final heading = tester.getRect(find.text('Repeated').last);
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    expect(highlight.overlaps(prose), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('quoted Setext heading is a jump target', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-setext-target-reply',
            role: 'assistant',
            content: '> * * *\n\n> Quoted title\n> ===',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('chat-jump-block-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-jump-panel')), findsNothing);
    final heading = tester.getRect(find.text('Quoted title'));
    final highlight = tester.getRect(
      find.byKey(const ValueKey('chat-jump-target-highlight')),
    );
    expect(highlight.overlaps(heading), isTrue);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('quoted ATX duplicate keeps code heading occurrences', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-atx-duplicate-reply',
            role: 'assistant',
            content: '> ## Same\n\n    ## Same\n\n## Same',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-2')), findsNothing);
  });

  testWidgets('thematic break does not shift Setext code occurrences', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'thematic-setext-code-reply',
            role: 'assistant',
            content: 'Intro\n* * *\nReal heading\n===\n\n    # Real heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Real heading')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Intro')),
      findsNothing,
    );
  });

  testWidgets('heading after list paragraph keeps list container context', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'list-paragraph-heading-reply',
            role: 'assistant',
            content: '- Parent\n  Child paragraph\n  ## Nested heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Nested heading'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('list heading after blank line keeps nested heading context', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'list-blank-heading-reply',
            role: 'assistant',
            content: '- Parent\n\n    ## Nested heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-jump-panel')),
        matching: find.text('Nested heading'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('quoted indented code heading is excluded', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'quoted-indented-code-heading-reply',
            role: 'assistant',
            content: '> Quote\n\n>     ## Fake quoted code\n\n## Real heading',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(
      find.descendant(of: panel, matching: find.text('Fake quoted code')),
      findsNothing,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Real heading')),
      findsOneWidget,
    );
  });

  testWidgets('indented heading continuation does not mask a later heading', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'paragraph-indented-heading-reply',
            role: 'assistant',
            content: '# Parent\n\nParagraph\n    ## Repeated\n\n## Repeated',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.text(strings.chatJumpParagraphs));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('chat-jump-block-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-jump-block-2')), findsNothing);
  });

  testWidgets('outline selection belongs only to its message', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'first-outline-message',
            role: 'assistant',
            content: '# Shared heading\n\nFirst message body',
          ),
          ChatMessage(
            id: 'second-outline-message',
            role: 'assistant',
            content: '# Shared heading\n\nSecond message body',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    expect(
      find.descendant(of: panel, matching: find.text(strings.chatJumpMessages)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: panel,
        matching: find.text(strings.chatJumpParagraphs),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: panel,
        matching: find.byKey(const ValueKey('chat-jump-message-start')),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('chat-jump-outline-first-outline-message')),
    );
    await tester.pumpAndSettle();
    var headingRow = find.byKey(const ValueKey('chat-jump-block-0'));
    await tester.tap(headingRow);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(panel, findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(headingRow).hasFlag(ui.SemanticsFlag.isSelected),
      isTrue,
    );

    await tester.tap(
      find.byKey(const ValueKey('chat-jump-outline-second-outline-message')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: panel, matching: find.text('Shared heading')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopened outline keeps an explicitly selected short message', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      shell(
        initialMessages: [
          ChatMessage(
            id: 'long-earlier-reply',
            role: 'assistant',
            content:
                '# Earlier Kyoto heading\n\n${List.generate(12, (i) => "Long reply paragraph $i with enough content to occupy the viewport.").join("\n\n")}',
          ),
          ChatMessage(
            id: 'short-last-reply',
            role: 'assistant',
            content: '好的，明天见。',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    final strings = AppLocalizations.of(tester.element(find.byType(ChatPage)))!;
    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('chat-jump-panel'));
    expect(find.byKey(const ValueKey('chat-jump-pane-resize')), findsOneWidget);
    final shortReply = find.byKey(
      const ValueKey('chat-jump-message-short-last-reply'),
    );
    await tester.ensureVisible(shortReply);
    await tester.pumpAndSettle();
    await tester.tap(shortReply);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-jump')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: panel,
        matching: find.text(strings.chatJumpNoHeadings),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('Earlier Kyoto heading')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
