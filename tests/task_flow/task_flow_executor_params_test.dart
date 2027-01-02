import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:stroom/models/assistant.dart';
import 'package:stroom/models/chat_message.dart';
import 'package:stroom/models/tool_call.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/conversation_provider.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/chat_stream_manager.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/task_flow/models/block_type_definition.dart';
import 'package:stroom/task_flow/models/task_flow_definition.dart';
import 'package:stroom/task_flow/models/task_flow_exception.dart';
import 'package:stroom/task_flow/models/task_flow_execution.dart';
import 'package:stroom/task_flow/providers/task_flow_execution_provider.dart';
import 'package:stroom/task_flow/services/block_executors/chat_executor.dart';
import 'package:stroom/task_flow/services/block_executors/shared_helpers.dart';
import 'package:stroom/task_flow/services/block_executors/asr_executor.dart';
import 'package:stroom/pages/unified_task_list/task_flow_card.dart';
import 'package:stroom/task_flow/services/task_flow_execution_service.dart';
import 'package:stroom/utils/file_manifest.dart';
import 'package:stroom/utils/text_manifest.dart';

class _FakeChatStreamManager extends ChatStreamManager {
  _FakeChatStreamManager(this.onStart, {this.onCancel, this.captureHistory});

  final Future<StreamResult> Function() onStart;
  void Function()? onCancel;
  List<ChatMessage>? captureHistory;

  @override
  Future<StreamResult> startStreaming({
    required String text,
    required String convId,
    required List<ChatMessage> history,
    List<ChatMessage>? requestHistoryOverride,
    String? selectedAccountId,
    Set<String>? authorizedSkillIds,
    List<String> manualSkillIds = const [],
    Map<String, String> manualSkillNames = const {},
    String skillPrompt = '',
    List<ChatMessage>? historyOnSuccess,
    bool replaceHistoryOnError = false,
    List<ToolDefinition> tools = const [],
    bool reasoning = false,
    String reasoningEffort = 'medium',
    Map<String, String> reasoningParamValues = const {},
    String? streamingMsgId,
    Assistant? assistant,
    Map<String, String>? customParamValues,
    ProviderEntriesState? entriesStateOverride,
    bool userInitiated = false,
  }) {
    captureHistory = history;
    return onStart();
  }

  @override
  void cancel([String? convId]) {
    onCancel?.call();
  }
}

void main() {
  group('asIntParam', () {
    test('returns an int value as-is', () {
      expect(asIntParam({'k': 3}, 'k', 0), 3);
    });

    test('coerces a double value by truncation', () {
      expect(asIntParam({'k': 3.9}, 'k', 0), 3);
    });

    test('parses a numeric string value', () {
      expect(asIntParam({'k': '2'}, 'k', 0), 2);
    });

    test('falls back when the value is missing or unparseable', () {
      expect(asIntParam({}, 'k', 7), 7);
      expect(asIntParam({'k': 'abc'}, 'k', 7), 7);
    });
  });

  group('asStringParam', () {
    test('returns a string value as-is', () {
      expect(asStringParam({'k': 'v'}, 'k', 'd'), 'v');
    });

    test('stringifies numeric values (TTS speed regression)', () {
      expect(asStringParam({'k': 1.5}, 'k', '1.0'), '1.5');
      expect(asStringParam({'k': 2}, 'k', '1.0'), '2');
    });

    test('falls back when the value is missing', () {
      expect(asStringParam({}, 'k', 'd'), 'd');
    });
  });

  group('subTaskTypeFor', () {
    test('chat maps to background so the flow card links the real task', () {
      expect(subTaskTypeFor(BlockType.chat), 'background');
    });

    test('catcatch and tts map to their dedicated card types', () {
      expect(subTaskTypeFor(BlockType.catcatch), 'catcatch');
      expect(subTaskTypeFor(BlockType.tts), 'synthesis');
    });

    test('asr/ocr/audioSeparation/custom map to background', () {
      expect(subTaskTypeFor(BlockType.asr), 'background');
      expect(subTaskTypeFor(BlockType.ocr), 'background');
      expect(subTaskTypeFor(BlockType.audioSeparation), 'background');
      expect(subTaskTypeFor(BlockType.custom), 'background');
    });
  });

  group('asrOutputTitleFromRecords', () {
    final records = [
      AudioRecord(
        name: '我想听一段新闻',
        hash: 'd41d8cd98f00b204e9800998ecf8427e',
        format: 'mp3',
        createdAt: DateTime.now(),
        size: 10,
      ),
    ];

    test(
        'input matching an in-app audio record uses the record name '
        '(TTS product → source text), not the hash filename', () {
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3',
          records,
        ),
        '语音识别_我想听一段新闻',
      );
    });

    test(
        'ASR payload name retains a matching record name without explicit metadata',
        () {
      expect(
        asrInputFileNameFromRecords(
          '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3',
          records,
        ),
        '我想听一段新闻',
      );
    });

    test('ASR record lookup returns null when no unique record matches', () {
      expect(
        asrInputFileNameFromRecords(
          '/storage/audio/0123456789abcdef0123456789abcdef.mp3',
          records,
        ),
        isNull,
      );
    });

    test('ASR payload name preserves the record display name verbatim', () {
      final padded = [
        AudioRecord(
          name: '  Morning  ',
          hash: 'd41d8cd98f00b204e9800998ecf8427e',
          format: 'mp3',
          createdAt: DateTime.now(),
          size: 10,
        ),
      ];
      expect(
        asrInputFileNameFromRecords(
          '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3',
          padded,
        ),
        '  Morning  ',
      );
    });

    test('unknown input falls back to its own basename', () {
      expect(
        asrOutputTitleFromRecords('/storage/audio/my_voice.mp3', records),
        '语音识别_my_voice',
      );
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3',
          const [],
        ),
        '语音识别_音频',
      );
    });

    test('distinct matching names fall back regardless of record order', () {
      final ambiguousRecords = [
        AudioRecord(
          name: 'First source',
          hash: 'd41d8cd98f00b204e9800998ecf8427e',
          format: 'mp3',
          createdAt: DateTime(2024),
          size: 10,
        ),
        AudioRecord(
          name: 'Second source',
          hash: 'd41d8cd98f00b204e9800998ecf8427e',
          format: 'mp3',
          createdAt: DateTime(2024),
          size: 10,
        ),
      ];
      const input = '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3';
      const fallback = '语音识别_音频';

      final forward = asrOutputTitleFromRecords(input, ambiguousRecords);
      final reverse = asrOutputTitleFromRecords(
        input,
        ambiguousRecords.reversed.toList(),
      );

      expect(forward, fallback);
      expect(reverse, fallback);
      expect(forward, isNot(contains('First source')));
      expect(forward, isNot(contains('Second source')));
    });

    test('same-name aliases preserve their shared display title', () {
      final aliases = [
        AudioRecord(
          name: ' Shared source ',
          hash: 'd41d8cd98f00b204e9800998ecf8427e',
          format: 'mp3',
          createdAt: DateTime(2024),
          size: 10,
        ),
        AudioRecord(
          name: ' Shared source ',
          hash: 'd41d8cd98f00b204e9800998ecf8427e',
          format: 'mp3',
          createdAt: DateTime(2024),
          size: 10,
        ),
      ];

      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3',
          aliases,
        ),
        '语音识别_ Shared source ',
      );
    });

    test('record with an empty name falls back to a safe localized label', () {
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/d41d8cd98f00b204e9800998ecf8427e.mp3',
          [
            AudioRecord(
              name: '   ',
              hash: 'd41d8cd98f00b204e9800998ecf8427e',
              format: 'mp3',
              createdAt: DateTime.now(),
              size: 10,
            ),
          ],
        ),
        '语音识别_音频',
      );
    });

    test('hash fallback uses caller locale and preserves real names', () {
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/0123456789abcdef0123456789abcdef.mp3',
          const [],
          fallbackName: 'Audio',
        ),
        '语音识别_Audio',
      );
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/0123456789abcdef0123456789abcdef.mp3',
          const [],
          inputFileName: '0123456789abcdef0123456789abcdef.wav',
          fallbackName: 'Audio',
        ),
        '语音识别_0123456789abcdef0123456789abcdef',
      );
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/safe-name.mp3',
          const [],
          inputFileName: 'Artist/Album: Live.mp4',
        ),
        '语音识别_Artist/Album: Live',
      );
      expect(
        asrOutputTitleFromRecords(
          '/storage/audio/safe-name.mp3',
          const [],
          inputFileName: '.mp3',
          fallbackName: 'Audio',
        ),
        '语音识别_.mp3',
      );
      expect(
        asrOutputTitleFromRecords('/storage/audio/我的_录音.mp3', const []),
        '语音识别_我的_录音',
      );
    });
  });

  group('flow-generated output names', () {
    test('catCatch output hides only its exact generated task prefix', () {
      expect(
        catCatchOutputFileName(
          '/private/flow/8f67_task_123_我的_视频.mp4',
          temporaryTaskId: '8f67_task_123',
        ),
        '我的_视频.mp4',
      );
      expect(
        catCatchOutputFileName(
          '/private/flow/8f67_task_123_mix_cut.mp4',
          temporaryTaskId: '8f67_task_123',
          originalFileName: 'mix:cut.mp4',
        ),
        'mix:cut.mp4',
      );
      expect(
        catCatchOutputFileName(
          '/private/flow/8f67_task_123_Artist_Album_Live.mp4',
          temporaryTaskId: '8f67_task_123',
          originalFileName: 'Artist/Album: Live.mp4',
        ),
        'Artist/Album: Live.mp4',
      );
      expect(
        catCatchOutputFileName('/storage/safe.mp4',
            originalFileName: '  Lecture 2025  .mp4'),
        '  Lecture 2025  .mp4',
      );
      expect(
        catCatchOutputFileName('/downloads/12345_clip.mp4',
            temporaryTaskId: '8f67_task_123'),
        '12345_clip.mp4',
      );
    });

    test('readable names keep user IDs and hide hash-only paths', () {
      expect(
        readableFlowInputName('/private/flow/a1b2c3.mp3',
            fileName: '我的_音频 01.mp3', fallbackName: 'Audio'),
        '我的_音频 01',
      );
      expect(
        readableFlowInputName(
            '/private/flow/0123456789abcdef0123456789abcdef.mp3',
            fallbackName: 'Audio'),
        'Audio',
      );
      expect(
        readableFlowInputName(
            '/private/flow/0123456789abcdef0123456789abcdef.pcm',
            fallbackName: 'Audio'),
        'Audio',
      );
      expect(
        readableFlowInputName(
          '/private/flow/0123456789abcdef0123456789abcdef.mp3',
          fileName: '0123456789abcdef0123456789abcdef.wav',
          fallbackName: 'Audio',
        ),
        '0123456789abcdef0123456789abcdef',
      );
      expect(
        readableFlowInputFileName(
          '/private/flow/12345678-1234-1234-1234-123456789abc_My clip.mp4',
          fallbackName: 'File',
        ),
        'My clip.mp4',
      );
      expect(
        readableFlowInputFileName(
          '/private/flow/0123456789abcdef0123456789abcdef.mp3',
          fallbackName: 'File',
        ),
        'File',
      );
      expect(
        readableFlowInputName(
          '/private/flow/123456789012345678901234567890123456_recording.mp3',
          fallbackName: 'Audio',
        ),
        '123456789012345678901234567890123456_recording',
      );
      expect(
        readableFlowInputName(
          '/private/flow/12345678-1234-1234-1234-123456789abc_name.mp3',
          fallbackName: 'Audio',
        ),
        'name',
      );
      expect(
        readableFlowInputName(
          '/private/flow/12345678-1234-1234-1234-123456789abc_.mp3',
          fallbackName: 'Audio',
        ),
        'Audio',
      );
      expect(
        readableFlowInputName(
          '/private/flow/safe-name.mp3',
          fileName: 'Artist/Album: Live.mp4',
          fallbackName: 'Audio',
        ),
        'Artist/Album: Live',
      );
      expect(
        readableFlowInputName('/private/flow/clip_2025.mp3',
            fallbackName: 'Audio'),
        'clip_2025',
      );
      expect(
        flowOutputFileName(
          'Artist/Album: Live.mp4',
          '/private/safe-path.mp4',
          '/tmp/generated.mp3',
          fallbackName: 'Audio',
        ),
        'Artist/Album: Live.mp3',
      );
      expect(
        flowOutputFileName(
          null,
          '/downloads/Concert 2025.mp4',
          '/tmp/generated.wav',
          fallbackName: 'Audio',
        ),
        'Concert 2025.wav',
      );
      expect(
        flowOutputFileName(
          null,
          '/private/flow/12345678-1234-1234-1234-123456789abc_name.mp3',
          '/tmp/generated.wav',
          fallbackName: 'Audio',
        ),
        'name.wav',
      );
      expect(fileNameStem('Artist.v1/Album'), 'Artist.v1/Album');
      expect(fileNameStem('Artist.v1/Album.mp4'), 'Artist.v1/Album');
      expect(fileNameStem('notes.rst'), 'notes');
      expect(fileNameStem('clip.flv'), 'clip');
      expect(fileNameStem('clip.ev1'), 'clip');
      expect(fileNameStem('clip.hlv'), 'clip');
      expect(fileNameStem('clip.m4s'), 'clip');
      expect(fileNameStem('recording.pcm'), 'recording');
      expect(fileNameStem('release.2025'), 'release.2025');
      expect(truncateFlowName(List.filled(19, 'a').join() + '😀x', 20),
          List.filled(19, 'a').join() + '😀');
      expect(fileNameStem('.mp3'), '.mp3');
      expect(
        flowOutputFileNameFromStem('Artist/Album: Live', '/tmp/speech.wav',
            fallbackName: 'Text'),
        'Artist/Album: Live.wav',
      );
      expect(
        flowOutputFileNameFromStem('Plan.pdf', '/tmp/speech.wav',
            fallbackName: 'Text'),
        'Plan.pdf.wav',
      );
      expect(
        flowOutputFileNameFromStem('  Meeting  ', '/tmp/speech.wav',
            fallbackName: 'Text'),
        '  Meeting  .wav',
      );
      expect(
        flowOutputFileNameFromStem('', '/tmp/speech.wav', fallbackName: 'Text'),
        'Text.wav',
      );
    });

    test('legacy task paths use safe labels instead of UUIDs and hashes', () {
      expect(
        flowReferenceDisplayName(
          '/private/flow/12345678-1234-1234-1234-123456789abc_My__file.mp4',
          0,
          fallback: 'Unknown file',
        ),
        'My__file.mp4',
      );
      expect(
        flowReferenceDisplayName(
          '/downloads/0123456789abcdef0123456789abcdef.2025',
          0,
          fallback: 'Unknown file',
        ),
        '0123456789abcdef0123456789abcdef.2025',
      );
      expect(
        flowReferenceDisplayName(
          '/private/flow/0123456789abcdef0123456789abcdef.mp3',
          1,
          fallback: 'Unknown file',
        ),
        'Unknown file',
      );
      expect(
        flowReferenceDisplayName(
          '0123456789abcdef0123456789abcdef',
          1,
          fallback: 'Unknown file',
        ),
        'Unknown file',
      );
      expect(
        flowReferenceDisplayName('bare-legacy-reference', 2,
            fallback: 'Unknown file'),
        '#3',
      );
      expect(
        flowReferenceDisplayName(
          '/private/flow/123456789012345678901234567890123456_recording.mp3',
          0,
          fallback: 'Unknown file',
        ),
        '123456789012345678901234567890123456_recording.mp3',
      );
      expect(
        flowReferenceDisplayName('/private/flow/.env', 0,
            fallback: 'Unknown file'),
        '.env',
      );
      expect(
        flowReferenceDisplayName('/downloads/clip_2025.mp4', 0),
        'clip_2025.mp4',
      );
    });
  });

  group('resolveChatAssistant', () {
    final userAssistants = [
      Assistant(id: 'u1', name: '翻译助手', prompt: '你是翻译'),
    ];

    test('empty id → null (use the currently selected assistant)', () {
      expect(resolveChatAssistant('', userAssistants), isNull);
    });

    test(
        'built-in prompt ids are NOT resolvable — blocks only allow '
        'user-defined assistants (legacy config fails loud)', () {
      expect(resolveChatAssistant('builtin:prompt_0', userAssistants), isNull);
      expect(
        resolveChatAssistant('builtin:prompt_999', userAssistants),
        isNull,
      );
      expect(
        resolveChatAssistant('builtin:prompt_abc', userAssistants),
        isNull,
      );
    });

    test('user-defined assistant id resolves; deleted id → null', () {
      final a = resolveChatAssistant('u1', userAssistants);
      expect(a, isNotNull);
      expect(a!.name, '翻译助手');
      expect(resolveChatAssistant('deleted-id', userAssistants), isNull);
    });
  });

  group('chatOutputTitle', () {
    test('plain text input → 助手回复_<first 20 chars>', () async {
      expect(
        await chatOutputTitle('请帮我总结这份会议记录'),
        '助手回复_请帮我总结这份会议记录',
      );
      expect(
        await chatOutputTitle(List.filled(19, 'a').join() + '😀x'),
        '助手回复_${List.filled(19, 'a').join()}😀',
      );
      expect(
        await chatOutputTitle('一二三四五六七八九十一二三四五六七八九十更多内容'),
        '助手回复_一二三四五六七八九十一二三四五六七八九十',
      );
    });

    test('empty input falls back to 对话', () async {
      expect(await chatOutputTitle('   '), '助手回复_对话');
    });

    test('non-existent path input is treated as plain text', () async {
      expect(
        await chatOutputTitle(r'C:\no\such\file_abc.mp3'),
        r'助手回复_C:\no\such\file_abc.',
      );
    });

    test('explicit slash names and localized labels are preserved', () async {
      expect(
        await chatOutputTitle(
          '/private/safe-path.mp3',
          fileName: 'Artist/Album: Live.mp4',
          isFileInput: true,
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Text',
        ),
        'Assistant Chat_Artist/Album: Live',
      );
      expect(
        await chatOutputTitle(
          '/private/notes.rst',
          fileName: 'notes.rst',
          isFileInput: true,
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Text',
        ),
        'Assistant Chat_notes',
      );
      expect(
        await chatOutputTitle(
          'recognized transcript',
          fileName: 'meeting.mp3',
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Text',
        ),
        'Assistant Chat_meeting',
      );
      expect(
        await chatOutputTitle(
          'transcript text',
          fileName: 'Plan.pdf',
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Text',
          preserveFileName: true,
        ),
        'Assistant Chat_Plan.pdf',
      );
      expect(
        await chatOutputTitle(
          '   ',
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Text',
        ),
        'Assistant Chat_Text',
      );
      expect(
        await chatOutputTitle(
          '/private/flow/0123456789abcdef0123456789abcdef.mp3',
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Audio',
          isFileInput: true,
        ),
        'Assistant Chat_Audio',
      );
      expect(
        await chatOutputTitle(
          '/private/flow/Meeting 2025.mp3',
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Audio',
          isFileInput: true,
        ),
        'Assistant Chat_Meeting 2025',
      );
      expect(
        await chatOutputTitle(
          'task_flow_temporary/0123456789abcdef/file.wav',
          titlePrefix: 'Assistant Chat',
          fallbackName: 'Text',
          isTemporaryArtifact: true,
        ),
        'Assistant Chat_Text',
      );
    });
  });

  group('executeChatBlock', () {
    late TaskFlowExecutionNotifier execNotifier;
    late BackgroundTaskNotifier bgNotifier;
    late FlowSubTask flowSubTask;
    late String execId;
    late ProviderContainer container;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ManifestDatabase.enableTestMode();
      container = ProviderContainer();
      addTearDown(container.dispose);
      execNotifier = TaskFlowExecutionNotifier();
      bgNotifier = BackgroundTaskNotifier();
      execId = execNotifier.addExecution(flowId: 'f1', flowName: '测试流');
      flowSubTask = FlowSubTask(
        blockTypeKey: 'chat',
        blockLabel: '助手对话',
        subTaskId: 'pending_chat_0',
        subTaskType: 'background',
        status: TaskStatus.waiting,
      );
      execNotifier.addSubTask(execId, flowSubTask);
    });

    ConversationsNotifier conversationsNotifier() =>
        container.read(conversationsProvider.notifier);

    test(
        'sends the previous block output VERBATIM as a role:user message '
        'and persists the exchange as a real conversation (no text file)',
        () async {
      final fakeManager = _FakeChatStreamManager(
        () async => StreamResult(
          history: [
            ChatMessage(role: 'user', content: '上一步传递的内容'),
            ChatMessage(role: 'assistant', content: '好的，已处理'),
          ],
          assistantMessage: ChatMessage(
            role: 'assistant',
            content: '好的，已处理',
          ),
          fullReply: '好的，已处理',
        ),
      );

      final reply = await executeChatBlock(
        block: TaskFlowBlock(typeKey: BlockType.chat),
        def: BlockTypeDefinition.chat,
        input: '上一步传递的内容',
        execId: execId,
        execNotifier: execNotifier,
        flowSubTask: flowSubTask,
        bgNotifier: bgNotifier,
        chatManager: fakeManager,
        conversationsNotifier: conversationsNotifier(),
      );

      expect(reply, '好的，已处理');
      // The previous step's content goes out as a user message — the
      // model must receive it, not just the assistant's own system prompt.
      expect(fakeManager.captureHistory, isNotNull);
      expect(fakeManager.captureHistory!.length, 1);
      expect(fakeManager.captureHistory!.single.role, 'user');
      expect(fakeManager.captureHistory!.single.content, '上一步传递的内容');
      // The exchange lives in a REAL conversation keyed by the flow convId
      // — viewable and continuable from the topic-selection page.
      final convs = container.read(conversationsProvider);
      expect(convs, hasLength(1));
      final conv = convs.single;
      expect(conv.id, 'flow_${execId}_${flowSubTask.id}');
      expect(conv.messages, hasLength(2));
      expect(conv.messages[0].role, 'user');
      expect(conv.messages[0].content, '上一步传递的内容');
      expect(conv.messages[1].role, 'assistant');
      expect(conv.messages[1].content, '好的，已处理');
      // The flow conversation is created quietly: a background flow must
      // not hijack the chat tab's active conversation.
      expect(container.read(activeConversationIdProvider), isNull);
      // No text record is written to the gallery anymore.
      expect(await TextManifest.loadRecords(), isEmpty);
      // The background task keeps 助手回复_<short name> and completes
      // without an "open file" target.
      expect(bgNotifier.state[0].title, '助手回复_上一步传递的内容');
      expect(bgNotifier.state[0].status, TaskStatus.completed);
      expect(bgNotifier.state[0].downloadedFilePath, isNull);
    });

    test('a configured block assistant is bound to the saved conversation',
        () async {
      final fakeManager = _FakeChatStreamManager(
        () async => StreamResult(
          history: [
            ChatMessage(role: 'user', content: '输入'),
            ChatMessage(role: 'assistant', content: '好的'),
          ],
          assistantMessage: ChatMessage(role: 'assistant', content: '好的'),
          fullReply: '好的',
        ),
      );

      await executeChatBlock(
        block: TaskFlowBlock(typeKey: BlockType.chat),
        def: BlockTypeDefinition.chat,
        input: '输入',
        execId: execId,
        execNotifier: execNotifier,
        flowSubTask: flowSubTask,
        bgNotifier: bgNotifier,
        chatManager: fakeManager,
        conversationsNotifier: conversationsNotifier(),
        assistant: Assistant(id: 'u1', name: '翻译助手', prompt: '你是翻译'),
      );

      expect(container.read(conversationsProvider).single.assistantId, 'u1');
    });

    test(
        'fails the sub-task and bg task when the stream is cancelled '
        'instead of succeeding with a partial reply, and removes the '
        'stub conversation', () async {
      final fakeManager = _FakeChatStreamManager(
        () async => const StreamResult(
          history: [],
          fullReply: '部分回复',
          cancelled: true,
        ),
      );

      await expectLater(
        executeChatBlock(
          block: TaskFlowBlock(typeKey: BlockType.chat),
          def: BlockTypeDefinition.chat,
          input: '输入',
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          chatManager: fakeManager,
          conversationsNotifier: conversationsNotifier(),
        ),
        throwsA(isA<BlockExecutionException>()),
      );

      // A failed block must not leave an orphan stub conversation.
      expect(container.read(conversationsProvider), isEmpty);
      expect(bgNotifier.state[0].status, TaskStatus.failed);
      expect(execNotifier.state[0].subTasks[0].status, TaskStatus.failed);
      // The executor records the failed step; the flow service finalizes the run.
      expect(execNotifier.state[0].status, FlowExecutionStatus.running);
      expect(execNotifier.state[0].subTasks[0].outcome, FlowStepOutcome.failed);
    });

    test('times out and cancels the stream instead of hanging forever',
        () async {
      final completer = Completer<StreamResult>();
      var cancelled = false;
      final fakeManager = _FakeChatStreamManager(
        () => completer.future,
        onCancel: () => cancelled = true,
      );

      await expectLater(
        executeChatBlock(
          block: TaskFlowBlock(typeKey: BlockType.chat),
          def: BlockTypeDefinition.chat,
          input: '输入',
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          chatManager: fakeManager,
          conversationsNotifier: conversationsNotifier(),
          maxWait: const Duration(milliseconds: 50),
        ),
        throwsA(isA<BlockExecutionException>()),
      );

      expect(cancelled, isTrue);
      expect(container.read(conversationsProvider), isEmpty);
      expect(bgNotifier.state[0].status, TaskStatus.failed);
      expect(execNotifier.state[0].subTasks[0].status, TaskStatus.failed);
    });

    test(
        'fails the sub-task when the stream ends with an error reply '
        '(error text must not become flow output), and removes the '
        'stub conversation', () async {
      final fakeManager = _FakeChatStreamManager(
        () async => StreamResult(
          history: const [],
          assistantMessage: ChatMessage(
            role: 'assistant',
            content: '网络连接失败，请重试',
            isError: true,
            rawRequest: const {'url': 'https://api.example.com/v1/chat'},
            rawResponse: const {'statusCode': 500, 'error': 'server error'},
          ),
          fullReply: '网络连接失败，请重试',
        ),
      );

      await expectLater(
        executeChatBlock(
          block: TaskFlowBlock(typeKey: BlockType.chat),
          def: BlockTypeDefinition.chat,
          input: '输入',
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          chatManager: fakeManager,
          conversationsNotifier: conversationsNotifier(),
        ),
        throwsA(isA<BlockExecutionException>()),
      );

      expect(container.read(conversationsProvider), isEmpty);
      expect(bgNotifier.state[0].status, TaskStatus.failed);
      expect(execNotifier.state[0].subTasks[0].status, TaskStatus.failed);
      // The executor records the failed step; the flow service finalizes the run.
      expect(execNotifier.state[0].status, FlowExecutionStatus.running);
      expect(execNotifier.state[0].subTasks[0].outcome, FlowStepOutcome.failed);
      // The failed background task carries the message's raw
      // request/response so the task list shows the same
      // "查看错误详情" dialog as the chat page.
      expect(
        bgNotifier.state[0].rawRequest,
        const {'url': 'https://api.example.com/v1/chat'},
      );
      expect(
        bgNotifier.state[0].rawResponse,
        const {'statusCode': 500, 'error': 'server error'},
      );
    });

    test(
        'fails and removes the stub conversation when the assistant '
        'returns no content', () async {
      final fakeManager = _FakeChatStreamManager(
        () async => StreamResult(
          history: [
            ChatMessage(role: 'user', content: '输入'),
          ],
          fullReply: '',
        ),
      );

      await expectLater(
        executeChatBlock(
          block: TaskFlowBlock(typeKey: BlockType.chat),
          def: BlockTypeDefinition.chat,
          input: '输入',
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          chatManager: fakeManager,
          conversationsNotifier: conversationsNotifier(),
        ),
        throwsA(isA<BlockExecutionException>()),
      );

      expect(container.read(conversationsProvider), isEmpty);
      expect(bgNotifier.state[0].status, TaskStatus.failed);
      expect(execNotifier.state[0].subTasks[0].status, TaskStatus.failed);
      // The executor records the failed step; the flow service finalizes the run.
      expect(execNotifier.state[0].status, FlowExecutionStatus.running);
      expect(execNotifier.state[0].subTasks[0].outcome, FlowStepOutcome.failed);
    });

    test(
        'a flow deleted mid-stream leaves no orphan conversation even '
        'when the stream finished successfully', () async {
      final fakeManager = _FakeChatStreamManager(
        () async => StreamResult(
          history: [
            ChatMessage(role: 'user', content: '输入'),
            ChatMessage(role: 'assistant', content: '好的'),
          ],
          assistantMessage: ChatMessage(role: 'assistant', content: '好的'),
          fullReply: '好的',
        ),
      );

      // The flow execution is removed while the stream is in flight (flow
      // card delete / 清除所有) — the reply must NOT be saved.
      execNotifier.removeExecution(execId);

      await expectLater(
        executeChatBlock(
          block: TaskFlowBlock(typeKey: BlockType.chat),
          def: BlockTypeDefinition.chat,
          input: '输入',
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          chatManager: fakeManager,
          conversationsNotifier: conversationsNotifier(),
        ),
        throwsA(isA<BlockExecutionException>()),
      );

      expect(container.read(conversationsProvider), isEmpty);
    });

    test(
        'a synchronously-throwing stream fails the block and removes '
        'the stub conversation', () async {
      final fakeManager = _FakeChatStreamManager(
        () => throw Exception('stream crashed'),
      );

      await expectLater(
        executeChatBlock(
          block: TaskFlowBlock(typeKey: BlockType.chat),
          def: BlockTypeDefinition.chat,
          input: '输入',
          execId: execId,
          execNotifier: execNotifier,
          flowSubTask: flowSubTask,
          bgNotifier: bgNotifier,
          chatManager: fakeManager,
          conversationsNotifier: conversationsNotifier(),
        ),
        throwsA(isA<BlockExecutionException>()),
      );

      expect(container.read(conversationsProvider), isEmpty);
      expect(bgNotifier.state[0].status, TaskStatus.failed);
      expect(execNotifier.state[0].subTasks[0].status, TaskStatus.failed);
      // The executor records the failed step; the flow service finalizes the run.
      expect(execNotifier.state[0].status, FlowExecutionStatus.running);
      expect(execNotifier.state[0].subTasks[0].outcome, FlowStepOutcome.failed);
    });
  });
}
