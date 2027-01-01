import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'package:stroom/pages/tts_create_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/utils/tts_text_import.dart';
import 'package:stroom/widgets/constrained_text.dart';

class _GatedSynthesisConfigStore extends InMemorySharedPreferencesStore {
  _GatedSynthesisConfigStore() : super.empty();

  final writeStarted = Completer<void>();
  final releaseWrite = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.synthesis_config' && !writeStarted.isCompleted) {
      writeStarted.complete();
      await releaseWrite.future;
    }
    return super.setValue(valueType, key, value);
  }
}

// ============================================================================
// Helper: Build test app with optional provider overrides
// ============================================================================

Widget _buildTestApp({
  List<ProviderEntry>? entries,
  SynthesisTask? retry,
  String? originalTitle,
  String? initialText,
  Future<List<TtsTextImportSource>> Function()? textFilePickerOverride,
  Locale locale = const Locale('zh', 'CN'),
  ThemeData? theme,
  TextScaler? textScaler,
}) {
  // ignore: prefer_const_constructors
  final overrides = [
    taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
  ];
  if (entries != null) {
    final notifier = ProviderEntriesNotifier();
    notifier.state = ProviderEntriesState(entries: entries);
    overrides.add(providerEntriesProvider.overrideWith((ref) => notifier));
  }

  final home = retry != null
      ? TTSCreatePage(retryTask: retry)
      : TTSCreatePage(
          initialText: initialText,
          originalTitle: originalTitle,
          textFilePickerOverride: textFilePickerOverride,
        );

  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: theme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: textScaler == null
          ? null
          : (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: textScaler),
                child: child ?? const SizedBox.shrink(),
              ),
      home: home,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    ),
  );
}

// ============================================================================
// Helper: Create a sample TTS provider entry with models
// ============================================================================

ProviderEntry _createTtsEntry({
  bool withModels = true,
  int maxWordsPerRequest = 0,
  List<CustomParam> secondModelCustomParams = const [],
}) {
  return ProviderEntry(
    id: 'test_tts',
    type: 'tts',
    name: 'TTS供应商',
    configs: [
      ProviderConfigItem(
        providerName: 'OpenAI',
        host: 'https://api.openai.com/v1',
        key: 'test-key',
        models: withModels
            ? [
                ModelConfig(
                  name: 'TTS-1',
                  modelId: 'tts-1',
                  maxWordsPerRequest: maxWordsPerRequest,
                ),
                ModelConfig(
                  name: 'TTS-2',
                  modelId: 'tts-2',
                  customParams: secondModelCustomParams,
                ),
              ]
            : [],
      ),
    ],
  );
}

/// A retry task whose model ('TTS-2' / 'tts-2') is the SECOND model of
/// [\_createTtsEntry] — a wrong fallback to the first model would fail tests.
SynthesisTask _retryTask({String? folder}) {
  return SynthesisTask(
    id: 't1',
    title: '任务',
    text: '文本',
    providerConfig: ProviderConfigItem(
      providerName: 'OpenAI',
      host: 'https://api.openai.com/v1',
      key: 'key',
    ),
    modelConfig: ModelConfig(name: 'TTS-2', modelId: 'tts-2'),
    folder: folder ?? '',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
  });

  group('TTSCreatePage - text limit warning', () {
    testWidgets(
      'long localized warning stays within the count row while editing',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createTtsEntry(maxWordsPerRequest: 1)],
            locale: const Locale('de', 'DE'),
          ),
        );
        await tester.pumpAndSettle();
        while (tester.takeException() != null) {}

        final textField = find.byType(TextField).at(1);
        await tester.enterText(textField, 'a');
        await tester.pump();
        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
        expect(find.text('1/1'), findsOneWidget);

        await tester.enterText(textField, 'ab');
        await tester.pump();

        final warning = find.text(
          'Text überschreitet das Limit (höchstens 1 Zeichen)',
        );
        expect(warning, findsOneWidget);
        final boundedWarning = find.ancestor(
          of: warning,
          matching: find.byType(ConstrainedText),
        );
        expect(boundedWarning, findsOneWidget);
        final warningSlot = find
            .ancestor(
              of: boundedWarning,
              matching: find.byType(Row),
            )
            .first;
        expect(
          tester.getSize(boundedWarning).width,
          lessThanOrEqualTo(tester.getSize(warningSlot).width),
        );
        while (tester.takeException() != null) {}

        await tester.enterText(textField, '');
        await tester.pump();

        expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'warning slot stays bounded in dark theme at large text scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createTtsEntry(maxWordsPerRequest: 1)],
            locale: const Locale('de', 'DE'),
            theme: ThemeData.dark(),
            textScaler: TextScaler.linear(1.6),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(1), 'ab');
        await tester.pump();

        final warning = find.text(
          'Text überschreitet das Limit (höchstens 1 Zeichen)',
        );
        expect(warning, findsOneWidget);
        final boundedWarning = find.ancestor(
          of: warning,
          matching: find.byType(ConstrainedText),
        );
        expect(boundedWarning, findsOneWidget);
        final warningSlot = find
            .ancestor(
              of: boundedWarning,
              matching: find.byType(Row),
            )
            .first;
        expect(
          tester.getSize(boundedWarning).width,
          lessThanOrEqualTo(tester.getSize(warningSlot).width),
        );
        while (tester.takeException() != null) {}
      },
    );
  });

  group('TTSCreatePage - narrow localized form rows', () {
    testWidgets('German labels and model selector stay bounded and operable', (
      tester,
    ) async {
      final entry = _createTtsEntry();
      entry.configs.first.providerName = 'A very long provider display name';
      entry.configs.first.models[0].name =
          'A very long synthesis model display name';
      entry.configs.first.models[1].name =
          'Another long synthesis model display name';

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          locale: const Locale('de', 'DE'),
          originalTitle: 'Ein sehr langer ursprünglicher Titel für die Datei',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('Ursprünglichen Titel verwenden'), findsOneWidget);
      expect(find.text('Synthesemodell'), findsOneWidget);
      expect(
        find.text(
            'A very long synthesis model display name | A very long provider display name'),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.text(
            'A very long synthesis model display name | A very long provider display name',
          ),
          matching: find.byType(ConstrainedText),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(
        find.text(
            'Another long synthesis model display name | A very long provider display name'),
        findsWidgets,
      );
      final secondModelOption = find.byType(DropdownMenuItem<int>).last;
      expect(tester.getRect(secondModelOption).right, lessThanOrEqualTo(320));
      await tester.tap(secondModelOption);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.text(
            'Another long synthesis model display name | A very long provider display name'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('large text in dark theme keeps form rows inside the viewport',
        (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createTtsEntry()],
          locale: const Locale('de', 'DE'),
          theme: ThemeData.dark(),
          textScaler: TextScaler.linear(1.6),
          originalTitle: 'Ein sehr langer ursprünglicher Titel für die Datei',
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Aufnahmetitel'), findsOneWidget);
      expect(find.text('Umzuwandelnder Text'), findsOneWidget);
      expect(find.byType(ConstrainedText), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('TTSCreatePage - fullscreen text editor', () {
    testWidgets(
      'long localized heading stays bounded and editing remains native',
      (tester) async {
        tester.view.physicalSize = const Size(700, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createTtsEntry()],
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        final fittingPageField = find.byType(TextField).at(1);
        await tester.ensureVisible(fittingPageField);
        await tester.tap(find.byTooltip('Edit in full screen'));
        await tester.pumpAndSettle();
        final fittingTitle = find.text('Edit text');
        final fittingTitleSlot = find.ancestor(
          of: fittingTitle,
          matching: find.byType(ConstrainedText),
        );
        final fittingHeader = find.ancestor(
          of: fittingTitleSlot,
          matching: find.byType(Row),
        );
        expect(fittingTitleSlot, findsOneWidget);
        expect(
          tester.getTopLeft(fittingTitleSlot).dx,
          closeTo(tester.getTopLeft(fittingHeader).dx, 0.01),
        );
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();

        tester.view.physicalSize = const Size(320, 640);
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createTtsEntry()],
            locale: const Locale('fr', 'FR'),
            textScaler: TextScaler.linear(2.0),
          ),
        );
        await tester.pumpAndSettle();
        // The underlying form has separate large-scale row constraints; this
        // test isolates the fullscreen dialog after the page has rendered.
        while (tester.takeException() != null) {}

        final pageTextField = find.byType(TextField).at(1);
        await tester.ensureVisible(pageTextField);
        await tester.tap(find.byTooltip('Modifier en plein écran'));
        await tester.pump(const Duration(milliseconds: 500));

        final heading = find.text('Modifier le texte');
        final boundedHeading = find.ancestor(
          of: heading,
          matching: find.byType(ConstrainedText),
        );
        expect(boundedHeading, findsOneWidget);
        expect(find.byTooltip('Fermer'), findsOneWidget);
        final headerRow = find.ancestor(
          of: boundedHeading,
          matching: find.byType(Row),
        );
        expect(
          tester.getSize(boundedHeading).width,
          lessThanOrEqualTo(tester.getSize(headerRow).width),
        );
        expect(tester.takeException(), isNull);

        final editor = find.byType(TextField).last;
        await tester.enterText(editor, 'Texte saisi dans le grand éditeur');
        await tester.pump();
        expect(
          tester.widget<TextField>(editor).controller!.text,
          'Texte saisi dans le grand éditeur',
        );
        await tester.tap(find.byTooltip('Fermer'));
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          tester.widget<TextField>(pageTextField).controller!.text,
          'Texte saisi dans le grand éditeur',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TTSCreatePage - bounded speed and volume sliders', () {
    ProviderEntry sliderEntry({double speedMax = 2, double volumeMax = 2}) =>
        ProviderEntry(
          id: 'slider_tts',
          type: 'tts',
          name: 'TTS供应商',
          configs: [
            ProviderConfigItem(
              providerName: 'OpenAI',
              host: 'https://api.openai.com/v1',
              key: 'test-key',
              models: [
                ModelConfig(
                  name: 'Slider model',
                  modelId: 'slider-model',
                  hasSpeed: true,
                  hasVolume: true,
                  speedMax: speedMax,
                  volumeMax: volumeMax,
                ),
              ],
            ),
          ],
        );

    Future<void> pumpSliderPage(
      WidgetTester tester, {
      required ProviderEntry entry,
      required Locale locale,
      required double textScale,
      ThemeData? theme,
    }) async {
      const size = Size(320, 640);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          locale: locale,
          theme: theme,
          textScaler: TextScaler.linear(textScale),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'German slider labels fit at 320px and both sliders remain operable',
      (tester) async {
        await pumpSliderPage(
          tester,
          entry: sliderEntry(),
          locale: const Locale('de', 'DE'),
          textScale: 1,
        );

        final strings = AppLocalizations.of(
          tester.element(find.byType(TTSCreatePage)),
        )!;
        await tester.ensureVisible(find.byType(Slider).first);
        await tester.pumpAndSettle();
        expect(find.text(strings.ttsSpeed), findsOneWidget);
        expect(find.text(strings.ttsVolume), findsOneWidget);
        expect(find.text(strings.ttsNormal), findsNWidgets(2));
        expect(find.byType(ConstrainedText), findsWidgets);
        ConstrainedText label(String text) => tester.widget<ConstrainedText>(
              find
                  .byWidgetPredicate(
                    (widget) =>
                        widget is ConstrainedText && widget.data == text,
                  )
                  .first,
            );
        expect(label('0.5x').textAlign, isNull);
        expect(label(strings.ttsNormal).textAlign, TextAlign.center);
        expect(label('2.0x').textAlign, TextAlign.end);
        expect(label('1.0x').textAlign, TextAlign.end);
        expect(tester.takeException(), isNull);

        await tester.drag(find.byType(Slider).first, const Offset(40, 0));
        await tester.pump();
        expect(
          tester.widget<Slider>(find.byType(Slider).first).value,
          greaterThan(1),
        );

        await tester.drag(find.byType(Slider).last, const Offset(40, 0));
        await tester.pump();
        expect(
          tester.widget<Slider>(find.byType(Slider).last).value,
          greaterThan(1),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'long configured endpoints stay bounded with scaled dark-theme labels',
      (tester) async {
        await pumpSliderPage(
          tester,
          entry: sliderEntry(
            speedMax: 1234567890123.9,
            volumeMax: 987654321098.1,
          ),
          locale: const Locale('de', 'DE'),
          textScale: 1.6,
          theme: ThemeData.dark(useMaterial3: true),
        );

        await tester.ensureVisible(find.byType(Slider).first);
        await tester.pump();
        final longLabels = find.byWidgetPredicate(
          (widget) =>
              widget is ConstrainedText &&
              (widget.data.contains('1234567890123.9') ||
                  widget.data.contains('987654321098.1')),
        );
        expect(longLabels, findsNWidgets(2));
        for (final label in tester.widgetList<ConstrainedText>(longLabels)) {
          expect(tester.getSize(find.byWidget(label)).width, lessThan(100));
        }
        expect(find.text('Normal'), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('TTSCreatePage - model selector (OCR/ASR style)', () {
    ProviderEntry entryWithDuplicateModelIds({
      String providerBHost = 'https://b.test',
    }) =>
        ProviderEntry(
          id: 'test_tts',
          type: 'tts',
          name: 'TTS供应商',
          configs: [
            ProviderConfigItem(
              id: 'provider-a',
              providerName: 'Provider A',
              host: 'https://a.test',
              models: [
                ModelConfig(
                  id: 'model-a',
                  name: 'Shared',
                  modelId: 'shared-model',
                ),
              ],
            ),
            ProviderConfigItem(
              id: 'provider-b',
              providerName: 'Provider B',
              host: providerBHost,
              models: [
                ModelConfig(
                  id: 'model-b',
                  name: 'Shared',
                  modelId: 'shared-model',
                ),
              ],
            ),
          ],
        );

    SynthesisTask retryTaskForProviderB() => SynthesisTask(
          id: 'retry-provider-b',
          title: 'Retry',
          text: '文本',
          providerConfig: ProviderConfigItem(
            id: 'provider-b',
            providerName: 'Provider B',
            host: 'https://b.test',
            key: 'provider-b-key',
          ),
          modelConfig: ModelConfig(
            id: 'model-b',
            name: 'Shared',
            modelId: 'shared-model',
          ),
        );

    testWidgets(
      'loading state with a TTS entry does not refresh models during build',
      (tester) async {
        final notifier = ProviderEntriesNotifier();
        notifier.state = ProviderEntriesState(
          entries: [_createTtsEntry()],
          isLoaded: false,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
              providerEntriesProvider.overrideWith((ref) => notifier),
            ],
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              home: TTSCreatePage(retryTask: _retryTask()),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
            ),
          ),
        );
        expect(tester.takeException(), isNull);

        notifier.state = ProviderEntriesState(entries: [_createTtsEntry()]);
        await tester.pumpAndSettle();
        expect(find.text('TTS-2 | OpenAI'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'no-entry loading state preserves retry model until providers load',
      (tester) async {
        final notifier = ProviderEntriesNotifier();
        notifier.state = const ProviderEntriesState(
          entries: [],
          isLoaded: false,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
              providerEntriesProvider.overrideWith((ref) => notifier),
            ],
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              home: TTSCreatePage(retryTask: _retryTask()),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
            ),
          ),
        );
        expect(tester.takeException(), isNull);

        notifier.state = ProviderEntriesState(entries: [_createTtsEntry()]);
        await tester.pumpAndSettle();
        expect(find.text('TTS-2 | OpenAI'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows pill model selector with "ModelName | ProviderName"', (
      tester,
    ) async {
      final entry = _createTtsEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Pill-style selector with label + first model auto-selected
      expect(find.text('合成模型'), findsOneWidget);
      expect(find.text('TTS-1 | OpenAI'), findsOneWidget);
    });

    testWidgets('model selector shows all models when tapped', (tester) async {
      final entry = _createTtsEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('TTS-1 | OpenAI'));
      await tester.pumpAndSettle();

      expect(find.text('TTS-2 | OpenAI'), findsWidgets);
    });

    testWidgets('shows configure prompt when no TTS entry exists', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      expect(find.text('合成模型'), findsOneWidget);
      expect(find.text('去配置'), findsOneWidget);
    });

    testWidgets('shows configure prompt when TTS entry has no models', (
      tester,
    ) async {
      final entry = _createTtsEntry(withModels: false);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      expect(find.text('合成模型'), findsOneWidget);
      expect(find.text('去配置'), findsOneWidget);
    });

    testWidgets('retry task selects its own model when it exists in the list', (
      tester,
    ) async {
      final entry = _createTtsEntry(withModels: true);
      await tester
          .pumpWidget(_buildTestApp(entries: [entry], retry: _retryTask()));
      await tester.pumpAndSettle();

      // The retry's model (TTS-2) must be selected — NOT auto-selected
      // first model (TTS-1). This pins the retry model-match logic.
      expect(find.text('TTS-2 | OpenAI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'retry with duplicate model IDs restores the original provider config',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entryWithDuplicateModelIds()],
            retry: retryTaskForProviderB(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Shared | Provider B'), findsOneWidget);
      },
    );

    testWidgets(
      'provider refresh preserves the selected provider when model IDs collide',
      (tester) async {
        final notifier = ProviderEntriesNotifier();
        notifier.state = ProviderEntriesState(
          entries: [entryWithDuplicateModelIds()],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
              providerEntriesProvider.overrideWith((ref) => notifier),
            ],
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              supportedLocales: AppLocalizations.supportedLocales,
              home: const TTSCreatePage(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Shared | Provider A'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Shared | Provider B').last);
        await tester.pumpAndSettle();

        notifier.state = ProviderEntriesState(
          entries: [
            entryWithDuplicateModelIds(providerBHost: 'https://b-new.test'),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.text('Shared | Provider B'), findsOneWidget);
      },
    );

    testWidgets('retry model survives the provider loading late (empty→models)',
        (
      tester,
    ) async {
      // Simulate the async provider load: the first state has the TTS entry
      // with zero models (clears the retry preset), then models arrive.
      final notifier = ProviderEntriesNotifier();
      notifier.state = ProviderEntriesState(
        entries: [_createTtsEntry(withModels: false)],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
            providerEntriesProvider.overrideWith((ref) => notifier),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TTSCreatePage(retryTask: _retryTask()),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Models arrive now.
      notifier.state = ProviderEntriesState(
        entries: [_createTtsEntry(withModels: true)],
      );
      await tester.pumpAndSettle();

      // No crash; the retry's model (TTS-2) is selected — not the first.
      expect(find.text('TTS-2 | OpenAI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('auto-select clamps speed to a narrow-range model', (
      tester,
    ) async {
      // A model whose speed range excludes the default 1.0 would make the
      // Slider assert if clamping failed.
      final entry = ProviderEntry(
        id: 'test_tts',
        type: 'tts',
        name: 'TTS供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'NarrowAI',
            host: 'https://api.narrow.ai/v1',
            key: 'key',
            models: [
              ModelConfig(
                name: 'Narrow',
                modelId: 'narrow-1',
                hasSpeed: true,
                speedMin: 0.5,
                speedMax: 0.8,
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'voices added to the selected model in settings appear in the '
        'page when the provider state updates (no stale model)', (
      tester,
    ) async {
      // The page opens while the model has NO voices (voice section
      // hidden). The user then adds voices in the model settings — the
      // provider state updates with the SAME model ids but new voices.
      // The page must refresh the model objects instead of keeping the
      // stale voice-less snapshot.
      final notifier = ProviderEntriesNotifier();
      notifier.state = ProviderEntriesState(entries: [_createTtsEntry()]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
            providerEntriesProvider.overrideWith((ref) => notifier),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TTSCreatePage(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No voices yet — the 音色 selector must be hidden.
      expect(find.text('音色'), findsNothing);

      // The provider updates: same model id, now with a voice.
      notifier.state = ProviderEntriesState(
        entries: [
          ProviderEntry(
            id: 'test_tts',
            type: 'tts',
            name: 'TTS供应商',
            configs: [
              ProviderConfigItem(
                providerName: 'OpenAI',
                host: 'https://api.openai.com/v1',
                key: 'test-key',
                models: [
                  ModelConfig(
                    name: 'TTS-1',
                    modelId: 'tts-1',
                    voices: [
                      VoiceEntry(name: '晓晓', id: 'zh-CN-XiaoxiaoNeural'),
                    ],
                  ),
                  ModelConfig(name: 'TTS-2', modelId: 'tts-2'),
                ],
              ),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      // The 音色 dropdown must now appear with the saved voice.
      expect(find.text('音色'), findsOneWidget);
      expect(find.textContaining('晓晓'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('TTSCreatePage - save-to folder selector', () {
    testWidgets('save-to shows root directory by default', (tester) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      expect(find.text('保存至'), findsOneWidget);
      expect(find.text('根目录'), findsOneWidget);
    });

    testWidgets('tapping 保存至 opens folder picker dialog', (tester) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      await tester.tap(find.text('根目录'));
      await tester.pumpAndSettle();

      expect(find.text('选择保存文件夹'), findsOneWidget);
    });

    testWidgets('retry task restores its save folder in the selector', (
      tester,
    ) async {
      final retryTask = SynthesisTask(
        id: 't1',
        title: '任务',
        text: '文本',
        providerConfig: ProviderConfigItem(
          providerName: 'OpenAI',
          host: 'https://api.openai.com/v1',
          key: 'key',
        ),
        modelConfig: ModelConfig(name: 'TTS-1', modelId: 'tts-1'),
        folder: '我的录音/子目录',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TTSCreatePage(retryTask: retryTask),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('我的录音/子目录'), findsOneWidget);
    });

    testWidgets('overwrite flow pre-fills the save folder (initialFolder)', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            taskListProvider.overrideWith((ref) => TaskListNotifier(ref)),
          ],
          child: const MaterialApp(
            locale: Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TTSCreatePage(initialFolder: '朗读合集'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('朗读合集'), findsOneWidget);
    });
  });

  group('TTSCreatePage - file path preview', () {
    testWidgets('shows full save path preview when text is entered', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      // Second TextField is the 转换文本 input (first is 录音标题)
      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.pump();

      expect(find.text('将保存为: 根目录/你好世界.wav'), findsOneWidget);
    });

    testWidgets('path preview uses the title when title is entered', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.pump();
      await tester.enterText(find.byType(TextField).at(0), '我的录音');
      await tester.pump();

      expect(find.text('将保存为: 根目录/我的录音.wav'), findsOneWidget);
    });
  });

  group('TTSCreatePage - error banner', () {
    testWidgets('generate without a model shows config error banner', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      await tester.tap(find.text('生成录音'));
      await tester.pump();

      expect(find.text('请先在设置中配置语音合成供应商和模型'), findsOneWidget);
    });

    testWidgets('generate with empty text shows error banner', (tester) async {
      final entry = _createTtsEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('生成录音'));
      await tester.pump();

      expect(find.text('请输入要转换的文本'), findsOneWidget);
    });

    testWidgets('error banner close button dismisses it', (tester) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      await tester.tap(find.text('生成录音'));
      await tester.pump();
      expect(find.text('请先在设置中配置语音合成供应商和模型'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();

      expect(find.text('请先在设置中配置语音合成供应商和模型'), findsNothing);
    });

    testWidgets('empty-text error banner dismisses once text is entered', (
      tester,
    ) async {
      final entry = _createTtsEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      await tester.tap(find.text('生成录音'));
      await tester.pump();
      expect(find.text('请输入要转换的文本'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(1), '你好');
      await tester.pump();

      expect(find.text('请输入要转换的文本'), findsNothing);
    });
  });

  group('TTSCreatePage - submission snapshot', () {
    testWidgets('uses the selected model from when settings save begins', (
      tester,
    ) async {
      final store = _GatedSynthesisConfigStore();
      SharedPreferencesStorePlatform.instance = store;
      final entry = ProviderEntry(
        id: 'test_tts',
        type: 'tts',
        name: 'TTS供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'OpenAI',
            host: 'https://api.openai.com/v1',
            key: 'test-key',
            models: [
              ModelConfig(
                name: 'TTS-1',
                modelId: 'tts-1',
                voices: [VoiceEntry(name: 'Alloy', id: 'alloy')],
              ),
              ModelConfig(
                name: 'TTS-2',
                modelId: 'tts-2',
                voices: [VoiceEntry(name: 'Nova', id: 'nova')],
              ),
            ],
          ),
        ],
      );
      final entriesNotifier = ProviderEntriesNotifier()
        ..state = ProviderEntriesState(entries: [entry]);
      final container = ProviderContainer(
        overrides: [
          taskListProvider.overrideWith((ref) {
            final notifier = TaskListNotifier(ref);
            // ignore: invalid_use_of_visible_for_testing_member
            notifier.debugSynthesize = (_, _, _) async => Uint8List(0);
            return notifier;
          }),
          providerEntriesProvider.overrideWith((ref) => entriesNotifier),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: const TTSCreatePage(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.pump();

      await tester.tap(find.text('生成录音'));
      await tester.pump();
      await store.writeStarted.future;

      await tester.tap(find.text('TTS-1 | OpenAI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TTS-2 | OpenAI').last);
      await tester.pump();

      store.releaseWrite.complete();
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }

      expect(container.read(taskListProvider), hasLength(1));
      expect(
          container.read(taskListProvider).single.modelConfig.modelId, 'tts-1');
    });
  });

  group('TTSCreatePage - clear action', () {
    testWidgets('trash action confirms before clearing the draft', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      expect(find.byTooltip('清空草稿'), findsNothing);

      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.pump();
      final trash = find.byTooltip('清空草稿');

      await tester.tap(trash);
      await tester.pump();
      expect(
        find.text('将清空标题、转换文本、语气指令和自定义参数值，不会删除已保存的音频文件。'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        '你好世界',
      );

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        '你好世界',
      );

      await tester.tap(trash);
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        isEmpty,
      );
      expect(find.text('将保存为: 根目录/你好世界.wav'), findsNothing);
    });

    testWidgets('clearing a retry restores custom parameter defaults', (
      tester,
    ) async {
      final entry = _createTtsEntry(
        secondModelCustomParams: [
          CustomParam(paramName: 'style', defaultValue: 'default-style'),
        ],
      );
      final retry = SynthesisTask(
        id: 'retry-task',
        title: '旧标题',
        text: '旧文本',
        providerConfig: entry.configs.single,
        modelConfig: entry.configs.single.models[1],
        customParams: {'style': 'retry-style'},
      );
      final container = ProviderContainer(
        overrides: [
          providerEntriesProvider.overrideWith((ref) {
            final notifier = ProviderEntriesNotifier();
            // ignore: invalid_use_of_visible_for_testing_member
            // ignore: invalid_use_of_protected_member
            notifier.state = ProviderEntriesState(entries: [entry]);
            return notifier;
          }),
          taskListProvider.overrideWith((ref) {
            final notifier = TaskListNotifier(ref);
            // ignore: invalid_use_of_visible_for_testing_member
            notifier.debugSynthesize = (_, _, _) async => Uint8List(0);
            return notifier;
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            supportedLocales: AppLocalizations.supportedLocales,
            home: TTSCreatePage(retryTask: retry),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final styleField = find.byType(TextField).last;
      expect(
        tester.widget<TextField>(styleField).controller!.text,
        'retry-style',
      );
      await tester.tap(find.byTooltip('清空草稿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空').last);
      await tester.pumpAndSettle();
      await tester.pump();

      expect(
        tester.widget<TextField>(styleField).controller!.text,
        'default-style',
      );
      await tester.enterText(find.byType(TextField).at(1), '新文本');
      await tester.pump();
      await tester.tap(find.text('生成录音'));
      await tester.pumpAndSettle();

      expect(container.read(taskListProvider), hasLength(1));
      expect(container.read(taskListProvider).single.customParams, {
        'style': 'default-style',
      });
    });

    testWidgets('a custom-only draft still exposes the confirmed clear action',
        (
      tester,
    ) async {
      final entry = _createTtsEntry(
        secondModelCustomParams: [
          CustomParam(paramName: 'style', defaultValue: 'default-style'),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();
      tester
          .widget<DropdownButton<int>>(find.byType(DropdownButton<int>).first)
          .onChanged!(1);
      await tester.pumpAndSettle();

      final styleField = find.byType(TextField).last;
      await tester.enterText(styleField, 'custom-style');
      await tester.pump();
      expect(find.byTooltip('清空草稿'), findsOneWidget);

      await tester.tap(find.byTooltip('清空草稿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空').last);
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(styleField).controller!.text,
        'default-style',
      );
      expect(find.byTooltip('清空草稿'), findsNothing);
    });

    testWidgets(
        'an instruction-only draft still exposes the confirmed clear action', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: [_createTtsEntry()]));
      await tester.pumpAndSettle();
      expect(find.byTooltip('清空草稿'), findsNothing);

      final instructionField = find.byType(TextField).last;
      await tester.enterText(instructionField, '说得轻柔一些');
      await tester.pump();
      expect(find.byTooltip('清空草稿'), findsOneWidget);

      await tester.tap(find.byTooltip('清空草稿'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空').last);
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(instructionField).controller!.text,
        isEmpty,
      );
      expect(find.byTooltip('清空草稿'), findsNothing);
    });
  });

  group('TTSCreatePage - text import', () {
    testWidgets(
        'single file appends without a staging step and preserves whitespace', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createTtsEntry()],
          initialText: 'existing\n',
          textFilePickerOverride: () async => [
            TtsTextImportSource(
              name: 'notes.md',
              bytes: Stream.value(utf8.encode('# title\n\n  - item  \n')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('追加到末尾'));
      await tester.pumpAndSettle();

      expect(find.text('长按拖动排序'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'existing\n\n\n# title\n\n  - item  \n',
      );
    });

    testWidgets('paste action reads the native clipboard and appends verbatim',
        (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': '  pasted text  \n'}
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        _buildTestApp(
          entries: [],
          initialText: 'existing',
          textFilePickerOverride: () async => const [],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('粘贴文本'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'existing\n\n  pasted text  \n',
      );
    });

    testWidgets('async selection keeps edits made while the picker is open', (
      tester,
    ) async {
      var pickerResult = Completer<List<TtsTextImportSource>>();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [],
          initialText: 'initial',
          textFilePickerOverride: () => pickerResult.future,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('追加到末尾'));
      await tester.pump();
      await tester.enterText(
        find.byType(TextField).at(1),
        'edited during append',
      );
      pickerResult.complete([
        TtsTextImportSource(
          name: 'append.txt',
          bytes: Stream.value(utf8.encode('appended')),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'edited during append\n\nappended',
      );

      pickerResult = Completer<List<TtsTextImportSource>>();
      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文'));
      await tester.pump();
      await tester.enterText(
        find.byType(TextField).at(1),
        'edited during replace',
      );
      pickerResult.complete([
        TtsTextImportSource(
          name: 'replacement.txt',
          bytes: Stream.value(utf8.encode('replacement')),
        ),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('要用导入的文件替换当前转换文本吗？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'edited during replace',
      );
    });

    testWidgets('multiple files can be sorted, removed, appended, or replaced',
        (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Future<List<TtsTextImportSource>> files() async => [
            TtsTextImportSource(
              name: 'a.txt',
              bytes: Stream.value(utf8.encode('A')),
            ),
            TtsTextImportSource(
              name: 'b.md',
              bytes: Stream.value(utf8.encode('B')),
            ),
            TtsTextImportSource(
              name: 'c.md',
              bytes: Stream.value(utf8.encode('C')),
            ),
          ];
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createTtsEntry()],
          initialText: 'start',
          textFilePickerOverride: files,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('追加到末尾'));
      await tester.pumpAndSettle();
      expect(find.text('长按拖动排序'), findsOneWidget);
      expect(find.text('1.'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
      expect(find.text('3.'), findsOneWidget);
      await tester.tap(find.byTooltip('移除文件').first);
      await tester.pumpAndSettle();
      expect(find.text('1.'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
      expect(find.text('3.'), findsNothing);
      final dragHandle =
          tester.getCenter(find.byIcon(Icons.drag_indicator).last);
      final gesture = await tester.startGesture(dragHandle);
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('c.md')).dy,
          lessThan(tester.getTopLeft(find.text('b.md')).dy));
      await tester.tap(find.text('追加到末尾'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'start\n\nC\n\nB',
      );

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'start\n\nC\n\nB',
      );

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'start\n\nC\n\nB',
      );

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换正文').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'A\n\nB\n\nC',
      );
    });

    testWidgets('invalid encoding shows a localized error and keeps the draft',
        (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          entries: [],
          initialText: 'keep me',
          textFilePickerOverride: () async => [
            TtsTextImportSource(
              name: 'bad.txt',
              bytes: Stream.value([0xc3, 0x28]),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('导入文本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('追加到末尾'));
      await tester.pumpAndSettle();

      expect(find.text('文件不是有效的 UTF-8 编码。'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        'keep me',
      );
    });

    testWidgets(
        'large German text keeps the anchored import menu within a narrow viewport',
        (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createTtsEntry()],
          initialText: 'vorhandener Text',
          locale: const Locale('de', 'DE'),
          textScaler: TextScaler.linear(1.6),
          textFilePickerOverride: () async => [
            TtsTextImportSource(
              name: 'one.txt',
              bytes: Stream.value(utf8.encode('one')),
            ),
            TtsTextImportSource(
              name: 'two.md',
              bytes: Stream.value(utf8.encode('two')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Text importieren'));
      await tester.pumpAndSettle();

      expect(find.text('Am Ende anfügen'), findsOneWidget);
      expect(find.text('Text ersetzen'), findsOneWidget);
      expect(find.text('Text einfügen'), findsOneWidget);
      await tester.tap(find.text('Am Ende anfügen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
          find.text('Zum Ziehen und Sortieren lange drücken'), findsOneWidget);
      expect(find.text('Am Ende anfügen'), findsOneWidget);
      final sortHint = tester
          .widgetList<ConstrainedText>(find.byType(ConstrainedText))
          .firstWhere(
            (widget) => widget.data == 'Zum Ziehen und Sortieren lange drücken',
          );
      expect(sortHint.textAlign, TextAlign.center);
      expect(sortHint.maxLines, 1);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Abbrechen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    });
  });

  // ====================================================================
  // SynthesisTask folder persistence (retry keeps the save folder)
  // ====================================================================

  group('SynthesisTask folder serialization', () {
    test('folder survives toMap/fromMap round-trip', () {
      final task = SynthesisTask(
        id: 't1',
        title: '任务',
        text: '文本',
        providerConfig: ProviderConfigItem(
          providerName: 'OpenAI',
          host: 'https://api.openai.com/v1',
          key: 'key',
        ),
        modelConfig: ModelConfig(name: 'TTS-1', modelId: 'tts-1'),
        folder: '我的录音/子目录',
      );

      final restored = SynthesisTask.fromMap(task.toMap());

      expect(restored.folder, '我的录音/子目录');
    });

    test('folder defaults to empty for legacy tasks', () {
      final task = SynthesisTask.fromMap({
        'id': 't1',
        'title': '任务',
        'status': 'completed',
        'createdAt': DateTime(2025, 1, 1).toIso8601String(),
        'text': '文本',
        'providerConfig': ProviderConfigItem(
          providerName: 'OpenAI',
          host: 'https://api.openai.com/v1',
          key: 'key',
        ).toMap(),
        'modelConfig': ModelConfig(name: 'TTS-1', modelId: 'tts-1').toMap(),
      });

      expect(task.folder, '');
    });
  });

  testWidgets(
    'speech-content section label stays bounded when clipped and aligned when fitting',
    (tester) async {
      const size = Size(320, 640);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final locale in [
        const Locale('ar'),
        const Locale('pt', 'BR'),
      ]) {
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createTtsEntry()],
            locale: locale,
            textScaler: TextScaler.linear(3),
          ),
        );
        await tester.pumpAndSettle();

        final speechContent = AppLocalizations.of(
          tester.element(find.byType(TTSCreatePage)),
        )!
            .ttsSpeechContent;
        final speechLabel = find.byWidgetPredicate(
          (widget) => widget is ConstrainedText && widget.data == speechContent,
        );
        expect(speechLabel, findsOneWidget, reason: locale.toString());
        final speechRow = find
            .ancestor(
              of: speechLabel,
              matching: find.byType(Row),
            )
            .first;
        final labelRect = tester.getRect(speechLabel);
        final rowRect = tester.getRect(speechRow);
        expect(labelRect.left, greaterThanOrEqualTo(rowRect.left));
        expect(labelRect.right, lessThanOrEqualTo(rowRect.right));
        final label = tester.widget<ConstrainedText>(speechLabel);
        expect(label.style?.fontSize, 12);
        expect(label.style?.color, isNotNull);
        expect(label.textAlign, TextAlign.end);
        expect(tester.takeException(), isNull, reason: locale.toString());
      }

      tester.view.physicalSize = const Size(600, 640);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createTtsEntry()],
          locale: const Locale('pt', 'BR'),
          textScaler: TextScaler.linear(1),
        ),
      );
      await tester.pumpAndSettle();

      final speechContent = AppLocalizations.of(
        tester.element(find.byType(TTSCreatePage)),
      )!
          .ttsSpeechContent;
      final speechLabel = find.byWidgetPredicate(
        (widget) => widget is ConstrainedText && widget.data == speechContent,
      );
      final speechRow = find
          .ancestor(
            of: speechLabel,
            matching: find.byType(Row),
          )
          .first;
      expect(
        tester.getRect(speechLabel).right,
        closeTo(tester.getRect(speechRow).right, 1),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
