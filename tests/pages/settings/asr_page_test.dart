import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';

import 'package:stroom/pages/asr_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/tts_state_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/file_manifest.dart';

import '../../fake_file_picker.dart';

// ============================================================================
// Helper: Build test app with optional provider overrides
// ============================================================================

Widget _buildTestApp({List<ProviderEntry>? entries}) {
  // ignore: prefer_const_constructors
  final overrides = [
    audioRecordsProvider.overrideWith((ref) => AudioRecordsNotifier()),
  ];
  if (entries != null) {
    final notifier = ProviderEntriesNotifier();
    notifier.state = ProviderEntriesState(entries: entries);
    overrides.add(providerEntriesProvider.overrideWith((ref) => notifier));
  }

  return ProviderScope(
    overrides: overrides,
    child: const MaterialApp(
      locale: Locale('zh', 'CN'),
      supportedLocales: AppLocalizations.supportedLocales,
      home: AsrPage(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ),
  );
}

const _emptyStateCaptureKey = ValueKey('asr-empty-state-capture');

Widget _buildEmptyStateLayoutTestApp({
  required Locale locale,
  required double textScale,
}) {
  return RepaintBoundary(
    key: _emptyStateCaptureKey,
    child: ProviderScope(
      overrides: [
        audioRecordsProvider.overrideWith((ref) => AudioRecordsNotifier()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.light(useMaterial3: true),
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const AsrPage(),
      ),
    ),
  );
}

const _modelSelectorCaptureKey = ValueKey('asr-model-selector-capture');

Widget _buildModelSelectorLayoutTestApp({
  required List<ProviderEntry> entries,
  required Locale locale,
  required double textScale,
  ThemeMode themeMode = ThemeMode.light,
  double? inheritedLetterSpacing,
}) {
  final notifier = ProviderEntriesNotifier()
    ..state = ProviderEntriesState(entries: entries);
  final lightTheme = ThemeData.light(useMaterial3: true);
  final configuredLightTheme = inheritedLetterSpacing == null
      ? lightTheme
      : lightTheme.copyWith(
          textTheme: lightTheme.textTheme.copyWith(
            bodyMedium: lightTheme.textTheme.bodyMedium?.copyWith(
              letterSpacing: inheritedLetterSpacing,
            ),
          ),
        );
  return RepaintBoundary(
    key: _modelSelectorCaptureKey,
    child: ProviderScope(
      overrides: [
        audioRecordsProvider.overrideWith((ref) => AudioRecordsNotifier()),
        providerEntriesProvider.overrideWith((ref) => notifier),
      ],
      child: MaterialApp(
        theme: configuredLightTheme,
        darkTheme: ThemeData.dark(useMaterial3: true),
        themeMode: themeMode,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const AsrPage(),
      ),
    ),
  );
}

class _AudioInputFilePicker extends FilePickerPlatform {
  _AudioInputFilePicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    return [FakePlatformFile(name: 'malformed.wav', bytes: bytes)];
  }
}

Uint8List _truncatedWaveBytes() => Uint8List.fromList([
      0x52, 0x49, 0x46, 0x46, // RIFF
      100, 0, 0, 0, // Declared container extends beyond the selected data.
      0x57, 0x41, 0x56, 0x45, // WAVE
    ]);

// ============================================================================
// Helper: Create a sample ASR provider entry with models
// ============================================================================

ProviderEntry _createAsrEntry({bool withModels = true}) {
  return ProviderEntry(
    id: 'test_asr',
    type: 'asr',
    name: '音频转写供应商',
    configs: [
      ProviderConfigItem(
        providerName: 'OpenAI',
        host: 'https://api.openai.com/v1/audio/transcriptions',
        key: 'test-key',
        models: withModels
            ? [
                ModelConfig(name: 'Whisper-1', modelId: 'whisper-1'),
                ModelConfig(name: 'Whisper-2', modelId: 'whisper-2'),
              ]
            : [],
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('German empty state scrolls when scaled content is taller', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildEmptyStateLayoutTestApp(
        locale: const Locale('de', 'DE'),
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();

    final scrollView = find.byType(SingleChildScrollView);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: scrollView, matching: find.byType(Scrollable)).first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    expect(find.text('Keine Audiodateien ausgewählt'), findsOneWidget);
    expect(
      find.text('Unterstützt gängige Audioformate wie WAV, MP3, M4A und OGG'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final guidanceFinder = find.text(
      'Unterstützt gängige Audioformate wie WAV, MP3, M4A und OGG',
    );
    await Scrollable.ensureVisible(
      tester.element(guidanceFinder),
      alignment: 0,
      duration: Duration.zero,
    );
    await tester.pumpAndSettle();
    final guidance = tester.getRect(guidanceFinder);
    final viewport = tester.getRect(scrollView);
    expect(guidance.top, greaterThanOrEqualTo(viewport.top));
    expect(guidance.top, lessThan(viewport.bottom));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byKey(_emptyStateCaptureKey),
      matchesGoldenFile(
        '../../../docs/images/ui-guidelines/asr-empty-state/asr-empty-state-de-DE-320x560-scale2-light.png',
      ),
    );
  });

  testWidgets('fitting German empty state remains centered', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _buildEmptyStateLayoutTestApp(
        locale: const Locale('de', 'DE'),
        textScale: 1,
      ),
    );
    await tester.pumpAndSettle();

    final scrollView = find.byType(SingleChildScrollView);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: scrollView, matching: find.byType(Scrollable)).first,
    );
    expect(scrollable.position.maxScrollExtent, 0);

    final icon = tester.getRect(find.byIcon(Icons.multitrack_audio_outlined));
    final supportingText = tester.getRect(
      find.text('Unterstützt gängige Audioformate wie WAV, MP3, M4A und OGG'),
    );
    final viewport = tester.getRect(scrollView);
    expect(
      (icon.top + supportingText.bottom) / 2,
      closeTo(viewport.center.dy, 1),
    );
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byKey(_emptyStateCaptureKey),
      matchesGoldenFile(
        '../../../docs/images/ui-guidelines/asr-empty-state/asr-empty-state-de-DE-430x932-scale1-light.png',
      ),
    );
  });

  setUpAll(() async {
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    if (flutterRoot == null) return;
    final fontDirectory = '$flutterRoot/bin/cache/artifacts/material_fonts';
    for (final (family, fileName) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      final bytes = File('$fontDirectory/$fileName').readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(ByteData.sublistView(bytes))))
          .load();
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  test('reordering applies the dragged order to the task input list', () {
    final audios = ['first.wav', 'second.wav', 'third.wav'];
    reorderAsrAudioItems(audios, 0, 2);
    expect(audios, ['second.wav', 'third.wav', 'first.wav']);
    reorderAsrAudioItems(audios, 2, 0);
    expect(audios, ['first.wav', 'second.wav', 'third.wav']);
  });

  testWidgets(
      'ASR gear opens task compression choices and clear is disabled when empty',
      (tester) async {
    await tester.pumpWidget(_buildTestApp());
    await tester.pumpAndSettle();

    final gear = find.byTooltip('本次压缩设置');
    expect(gear, findsOneWidget);
    final trash = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.delete_outline));
    expect(trash.onPressed, isNull);

    await tester.tap(gear);
    await tester.pumpAndSettle();
    expect(find.text('跟随供应商'), findsOneWidget);
    expect(find.text('无（原样发送）'), findsOneWidget);
    expect(find.textContaining('FLAC'), findsWidgets);
    expect(find.textContaining('ADPCM'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('clear audio asks for confirmation and only clears after confirm',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioRecordsProvider.overrideWith((ref) => AudioRecordsNotifier()),
        ],
        child: const MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: AsrPage(retryData: {
            'audios': [
              {'url': 'https://example.test/first.wav'},
            ],
          }),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('first.wav'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(find.text('清空已选音频？'), findsOneWidget);
    expect(find.textContaining('原始音频仍会保留'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.textContaining('first.wav'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('first.wav'), findsNothing);
  });

  testWidgets('reordering the audio list updates displayed task order',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioRecordsProvider.overrideWith((ref) => AudioRecordsNotifier()),
        ],
        child: const MaterialApp(
          locale: Locale('zh', 'CN'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: AsrPage(retryData: {
            'audios': [
              {'url': 'https://example.test/first.wav'},
              {'url': 'https://example.test/second.wav'},
              {'url': 'https://example.test/third.wav'},
            ],
          }),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1. https://example.test/first.wav'),
        findsOneWidget);
    expect(find.textContaining('2. https://example.test/second.wav'),
        findsOneWidget);
    expect(find.textContaining('3. https://example.test/third.wav'),
        findsOneWidget);

    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderItem!(0, 2);
    await tester.pumpAndSettle();
    expect(find.textContaining('1. https://example.test/second.wav'),
        findsOneWidget);
    expect(find.textContaining('2. https://example.test/third.wav'),
        findsOneWidget);
    expect(find.textContaining('3. https://example.test/first.wav'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('AsrPage - model selector', () {
    testWidgets(
      'keeps the model selector visible with a long Portuguese label at large text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _buildModelSelectorLayoutTestApp(
            entries: [_createAsrEntry()],
            locale: const Locale('pt', 'BR'),
            textScale: 2.5,
          ),
        );
        await tester.pumpAndSettle();

        final label = find.text('Modelo de reconhecimento');
        final dropdown = find.byType(DropdownButton<int>);
        expect(label, findsOneWidget);
        expect(find.text('Whisper-1 | OpenAI'), findsWidgets);
        expect(
          tester.getRect(dropdown).top,
          greaterThan(tester.getRect(label).bottom),
        );
        expect(tester.getRect(dropdown).width, greaterThanOrEqualTo(104));
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(_modelSelectorCaptureKey),
          matchesGoldenFile(
            '../../../docs/ui-constrained-text-qa/asr-page-model-selector/asr-model-selector-pt-BR-320x1200-scale2_5-light.png',
          ),
        );

        await tester.pumpWidget(
          _buildModelSelectorLayoutTestApp(
            entries: [_createAsrEntry()],
            locale: const Locale('pt', 'BR'),
            textScale: 2.5,
            themeMode: ThemeMode.dark,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Modelo de reconhecimento'), findsOneWidget);
        expect(find.text('Whisper-1 | OpenAI'), findsWidgets);
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(_modelSelectorCaptureKey),
          matchesGoldenFile(
            '../../../docs/ui-constrained-text-qa/asr-page-model-selector/asr-model-selector-pt-BR-320x1200-scale2_5-dark.png',
          ),
        );
      },
    );

    testWidgets('keeps the original single row when the selector fits', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(640, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildModelSelectorLayoutTestApp(
          entries: [_createAsrEntry()],
          locale: const Locale('pt', 'BR'),
          textScale: 1,
        ),
      );
      await tester.pumpAndSettle();

      final label = find.text('Modelo de reconhecimento');
      final dropdown = find.byType(DropdownButton<int>);
      expect(label, findsOneWidget);
      expect(dropdown, findsOneWidget);
      expect(
        tester.getRect(label).center.dy,
        closeTo(tester.getRect(dropdown).center.dy, 1),
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(_modelSelectorCaptureKey),
        matchesGoldenFile(
          '../../../docs/ui-constrained-text-qa/asr-page-model-selector/asr-model-selector-pt-BR-640x800-scale1-light.png',
        ),
      );
    });

    testWidgets('reserves dropdown space for inherited label letter spacing', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(385, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildModelSelectorLayoutTestApp(
          entries: [_createAsrEntry()],
          locale: const Locale('pt', 'BR'),
          textScale: 1,
          inheritedLetterSpacing: 3,
        ),
      );
      await tester.pumpAndSettle();

      final label = find.text('Modelo de reconhecimento');
      final dropdown = find.byType(DropdownButton<int>);
      expect(
        tester.getRect(dropdown).top,
        greaterThan(tester.getRect(label).bottom),
      );
      expect(tester.getRect(dropdown).width, greaterThanOrEqualTo(104));
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows model selector when ASR provider has models', (
      tester,
    ) async {
      final entry = _createAsrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show the model selector with "ModelName | ProviderName" format
      expect(find.text('Whisper-1 | OpenAI'), findsWidgets);
    });

    testWidgets('model selector shows all models when tapped', (tester) async {
      final entry = _createAsrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Tap the model selector dropdown
      await tester.tap(find.text('Whisper-1 | OpenAI').last);
      await tester.pumpAndSettle();

      // Should show all models in dropdown with provider name
      expect(find.text('Whisper-2 | OpenAI'), findsWidgets);
    });

    testWidgets('model selector falls back to modelId when name is empty', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_asr',
        type: 'asr',
        name: '音频转写供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'TestAI',
            host: 'https://api.test.ai',
            key: 'test-key',
            models: [ModelConfig(name: '', modelId: 'test-asr-model')],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show modelId | ProviderName when name is empty
      expect(find.text('test-asr-model | TestAI'), findsWidgets);
    });

    testWidgets('model selector still works when provider name is empty', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_asr',
        type: 'asr',
        name: '音频转写供应商',
        configs: [
          ProviderConfigItem(
            providerName: '',
            host: 'https://api.test.ai',
            key: 'test-key',
            models: [ModelConfig(name: 'TestModel', modelId: 'test-model-v1')],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show just the model name when no provider name
      expect(find.text('TestModel'), findsWidgets);
    });
  });

  group('AsrPage - save-to folder selector', () {
    testWidgets('save-to shows root directory by default', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // By default save-to shows root directory
      expect(find.text('根目录'), findsOneWidget);
    });
  });

  group('AsrPage - audio source selection', () {
    testWidgets('tapping "录音选择" opens bottom sheet with ChoiceCards', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();

      // Should show bottom sheet title (matching OCR panel style)
      expect(find.text('选择音频来源'), findsOneWidget);

      // Should show source options as ChoiceCards
      expect(find.text('应用内录音'), findsOneWidget);
      expect(find.text('系统音频文件'), findsOneWidget);
    });

    testWidgets('tapping "音频文件" opens bottom sheet with ChoiceCards', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('音频文件'));
      await tester.pumpAndSettle();

      // Should show bottom sheet title
      expect(find.text('选择音频来源'), findsOneWidget);

      // Should show source options as ChoiceCards
      expect(find.text('应用内录音'), findsOneWidget);
      expect(find.text('系统音频文件'), findsOneWidget);
    });

    testWidgets('audio source bottom sheet shows ChoiceCard icons', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();

      // ChoiceCards should have icons (matching OCR design)
      expect(find.byIcon(Icons.library_music_outlined), findsOneWidget);
      // audio_file_outlined appears in the bar button AND in the ChoiceCard
      expect(find.byIcon(Icons.audio_file_outlined), findsNWidgets(2));
    });
  });

  group('AsrPage - unified in-app audio picker', () {
    testWidgets(
      'tapping "应用内录音" opens unified media picker with correct title',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // Open the bottom sheet
        await tester.tap(find.text('录音选择'));
        await tester.pumpAndSettle();

        // Tap "应用内录音" ChoiceCard
        await tester.tap(find.text('应用内录音'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Should open the unified media picker with the correct title
        expect(find.text('选择应用内录音'), findsOneWidget);
      },
    );

    testWidgets('unified media picker shows empty state when no recordings', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Open the bottom sheet
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();

      // Tap "应用内录音" ChoiceCard
      await tester.tap(find.text('应用内录音'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show empty state since no audio records are loaded
      expect(find.text('暂无录音'), findsOneWidget);
    });

    testWidgets(
      'unified media picker shows close button and can be dismissed',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // Open the bottom sheet
        await tester.tap(find.text('录音选择'));
        await tester.pumpAndSettle();

        // Tap "应用内录音" ChoiceCard
        await tester.tap(find.text('应用内录音'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Dialog should be visible
        expect(find.text('选择应用内录音'), findsOneWidget);

        // Tap close button
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();

        // Dialog should be dismissed
        expect(find.text('选择应用内录音'), findsNothing);
      },
    );
  });

  group('AsrPage - unified order and colors', () {
    testWidgets('audio source sheet shows app-internal FIRST, system SECOND', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Open the bottom sheet
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();

      // Both options should be present
      expect(find.text('应用内录音'), findsOneWidget);
      expect(find.text('系统音频文件'), findsOneWidget);

      // '应用内录音' should appear above '系统音频文件' in the sheet
      final appInternalBox =
          tester.renderObject(find.text('应用内录音')) as RenderBox;
      final systemBox = tester.renderObject(find.text('系统音频文件')) as RenderBox;
      expect(
        appInternalBox.localToGlobal(Offset.zero).dy,
        lessThan(systemBox.localToGlobal(Offset.zero).dy),
      );
    });
  });

  group('AsrPage - multi-select in-app audio picker', () {
    testWidgets('in-app audio picker has multiSelect enabled', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Add a test audio record so the picker shows file items
      await FileManifest.addRecord(
        AudioRecord(
          name: '测试录音',
          hash: 'test_hash',
          format: 'wav',
          createdAt: DateTime.now(),
          size: 1024,
        ),
      );

      // Open the bottom sheet
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();

      // Tap "应用内录音" ChoiceCard to open the unified media picker
      await tester.tap(find.text('应用内录音'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Should show checkboxes for multi-select
      expect(find.byType(Checkbox), findsWidgets);

      // Should show confirm button for multi-select
      expect(find.byKey(const Key('media_picker_confirm_btn')), findsOneWidget);
    });

    testWidgets('in-app audio picker shows preview bar for multi-select', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Add a test audio record and its file so the picker shows file items
      // and selection can succeed (readFile needs the file to exist)
      await FileManifest.addRecord(
        AudioRecord(
          name: '测试录音',
          hash: 'test_hash_2',
          format: 'wav',
          createdAt: DateTime.now(),
          size: 1024,
        ),
      );
      await FileManifest.writeFile(
        'test_hash_2.wav',
        Uint8List.fromList([1, 2, 3]),
      );

      // Open the bottom sheet
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();

      // Tap "应用内录音" ChoiceCard to open the unified media picker
      await tester.tap(find.text('应用内录音'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap the checkbox to select the item, which triggers read and shows preview bar
      final checkboxes = find.byType(Checkbox);
      if (checkboxes.evaluate().isNotEmpty) {
        await tester.tap(checkboxes.first);
      } else {
        await tester.tap(find.text('测试录音'));
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Preview bar should be present (only shown in multi-select mode when items selected)
      expect(find.byKey(const Key('media_picker_preview_bar')), findsOneWidget);

      // Confirm button should be present
      expect(find.byKey(const Key('media_picker_confirm_btn')), findsOneWidget);
    });

    testWidgets('reports unsupported RIFF recordings without an async error', (
      tester,
    ) async {
      const hash = 'unsupported_avi_recording';
      final aviBytes = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, // RIFF
        4, 0, 0, 0,
        0x41, 0x56, 0x49, 0x20, // AVI
      ]);
      await FileManifest.addRecord(
        AudioRecord(
          name: '不支持的录音',
          hash: hash,
          format: 'wav',
          createdAt: DateTime.now(),
          size: aviBytes.length,
        ),
      );
      await FileManifest.writeFile('$hash.wav', aviBytes);

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用内录音'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('media_picker_confirm_btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('选择音频文件失败'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rejects malformed WAVE recordings during in-app selection', (
      tester,
    ) async {
      const hash = 'malformed_wave_recording';
      final wavBytes = _truncatedWaveBytes();
      await FileManifest.addRecord(
        AudioRecord(
          name: '损坏的录音',
          hash: hash,
          format: 'wav',
          createdAt: DateTime.now(),
          size: wavBytes.length,
        ),
      );
      await FileManifest.writeFile('$hash.wav', wavBytes);

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用内录音'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('损坏的录音').first);
      await tester.pumpAndSettle();
      final confirmButton = find.byKey(const Key('media_picker_confirm_btn'));
      await tester.ensureVisible(confirmButton);
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      expect(find.textContaining('选择音频文件失败'), findsOneWidget);
      expect(find.text('损坏的录音'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('rejects malformed WAVE files during system-picker selection', (
      tester,
    ) async {
      final originalPicker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _AudioInputFilePicker(
        _truncatedWaveBytes(),
      );
      addTearDown(() => FilePickerPlatform.instance = originalPicker);

      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('录音选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('系统音频文件'));
      await tester.pumpAndSettle();

      expect(find.textContaining('选择音频文件失败'), findsOneWidget);
      expect(find.text('malformed.wav'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // ====================================================================
  // NEW TESTS: Multiple configs within a single ASR entry
  // ====================================================================

  group('AsrPage - multiple configs', () {
    testWidgets(
      'shows models from valid config when first config has no host/key',
      (tester) async {
        final entry = ProviderEntry(
          id: 'test_asr',
          type: 'asr',
          name: '音频转写供应商',
          configs: [
            ProviderConfigItem(
              providerName: 'Empty',
              host: '',
              key: '',
              models: [
                ModelConfig(name: 'Empty-Model', modelId: 'empty-model'),
              ],
            ),
            ProviderConfigItem(
              providerName: 'Valid',
              host: 'https://api.valid.com/v1/audio/transcriptions',
              key: 'valid-key-123',
              models: [
                ModelConfig(name: 'Valid-Model', modelId: 'valid-model'),
              ],
            ),
          ],
        );
        await tester.pumpWidget(_buildTestApp(entries: [entry]));
        await tester.pumpAndSettle();

        // Should show the valid config's model, not the empty one
        // (falls through first config with no host/key to the valid one)
        expect(find.text('Valid-Model | Valid'), findsWidgets);
      },
    );

    testWidgets('shows models from ALL valid configs (not just first)', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_asr',
        type: 'asr',
        name: '音频转写供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'First',
            host: 'https://api.first.com/v1/audio/transcriptions',
            key: 'first-key',
            models: [ModelConfig(name: 'First-Model', modelId: 'first-model')],
          ),
          ProviderConfigItem(
            providerName: 'Second',
            host: 'https://api.second.com/v1/audio/transcriptions',
            key: 'second-key',
            models: [
              ModelConfig(name: 'Second-Model', modelId: 'second-model'),
              ModelConfig(name: 'Second-Model-2', modelId: 'second-model-2'),
            ],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // First model is selected by default (visible in collapsed dropdown)
      expect(find.text('First-Model | First'), findsOneWidget);

      // Tap the dropdown to open it and see all items
      await tester.tap(find.text('First-Model | First'));
      await tester.pumpAndSettle();

      // Should show models from ALL valid configs in the dropdown
      expect(find.text('Second-Model | Second'), findsWidgets);
      expect(find.text('Second-Model-2 | Second'), findsWidgets);
    });

    testWidgets('shows configure prompt when no config has valid host/key', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_asr',
        type: 'asr',
        name: '音频转写供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'Empty',
            host: '',
            key: '',
            models: [ModelConfig(name: 'Empty-Model', modelId: 'empty-model')],
          ),
          ProviderConfigItem(
            providerName: 'Also Empty',
            host: '',
            key: '',
            models: [ModelConfig(name: 'Also-Empty', modelId: 'also-empty')],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show configure prompt instead of hiding
      expect(find.text('识别模型'), findsOneWidget);
      expect(find.textContaining('配置'), findsWidgets);
    });

    testWidgets('shows configure prompt when no ASR models exist', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_asr',
        type: 'asr',
        name: '音频转写供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'Empty',
            host: '',
            key: '',
            models: [],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show configure prompt
      expect(find.text('识别模型'), findsOneWidget);
      expect(find.textContaining('配置'), findsWidgets);
    });

    testWidgets('shows configure prompt when no ASR entry exists', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      // Should show configure prompt
      expect(find.text('识别模型'), findsOneWidget);
      expect(find.textContaining('配置'), findsWidgets);
    });
  });
}
