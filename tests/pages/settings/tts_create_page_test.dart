import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:stroom/l10n/app_localizations.dart';

import 'package:stroom/pages/tts_create_page.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider.dart';
import 'package:stroom/providers/tts_state_provider.dart';
import 'package:stroom/services/manifest_database.dart';
import '../../support/directory_fixtures.dart';
import 'package:stroom/services/directory_mode.dart';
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
  bool isOverwrite = false,
  String? replaceRecordId,
  String? replaceVersion,
  String? initialFolder,
  String synthesisFormat = 'wav',
  Locale locale = const Locale('zh', 'CN'),
  ThemeData? theme,
  TextScaler? textScaler,
}) {
  // ignore: prefer_const_constructors
  final overrides = [
    taskListProvider.overrideWith((ref) {
      final notifier = TaskListNotifier(ref);
      // ignore: invalid_use_of_visible_for_testing_member
      notifier.debugSynthesize = (_, _, _) async => Uint8List(0);
      return notifier;
    }),
  ];
  overrides.add(synthesisConfigProvider.overrideWith((ref) {
    final notifier = SynthesisConfigNotifier();
    notifier.state = SynthesisConfig(format: synthesisFormat);
    return notifier;
  }));
  if (entries != null) {
    final notifier = ProviderEntriesNotifier();
    notifier.state = ProviderEntriesState(entries: entries);
    overrides.add(providerEntriesProvider.overrideWith((ref) => notifier));
  }

  final home = retry != null
      ? TTSCreatePage(retryTask: retry)
      : TTSCreatePage(
          originalTitle: originalTitle,
          isOverwrite: isOverwrite,
          replaceRecordId: replaceRecordId,
          replaceVersion: replaceVersion,
          initialFolder: initialFolder,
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
  List<CustomParam> firstModelCustomParams = const [],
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
                  customParams: firstModelCustomParams,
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
  useTestDirectories(widgets: true);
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

  group('TTSCreatePage - retry overwrite intent', () {
    testWidgets('retry keeps matching overwrite target and submission version',
        (
      tester,
    ) async {
      final retry = _retryTask(folder: 'recordings').copyWith(
        replaceRecordId: 'recordings/任务.wav',
        replaceVersion: 'audio|source',
      );
      await tester.pumpWidget(_buildTestApp(
        entries: [_createTtsEntry(withModels: true)],
        retry: retry,
      ));
      await tester.pumpAndSettle();

      expect(find.text('重新生成后将覆盖原音频文件。'), findsOneWidget);
      await tester.tap(find.text('生成录音'));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TTSCreatePage)),
      );
      final task = container.read(taskListProvider).single;
      expect(task.replaceRecordId, retry.replaceRecordId);
      expect(task.replaceVersion, retry.replaceVersion);
    });

    testWidgets('overwrite preview shows the exact replacement target', (
      tester,
    ) async {
      final retry = _retryTask(folder: 'recordings').copyWith(
        replaceRecordId: 'recordings/existing-name.wav',
        replaceVersion: 'audio|source',
      );
      await tester.pumpWidget(_buildTestApp(
        entries: [_createTtsEntry(withModels: true)],
        retry: retry,
      ));
      await tester.pumpAndSettle();

      expect(find.text('将保存为: recordings/existing-name.wav'), findsOneWidget);
    });

    testWidgets('overwrite preview follows a folder move', (tester) async {
      DirectoryMode.enabled = true;
      DirectoryMode.unified = true;
      addTearDown(() {
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
      });
      final retry = _retryTask(folder: 'old').copyWith(
        replaceRecordId: 'old/existing-name.wav',
        replaceVersion: 'audio|source',
      );
      await tester.pumpWidget(_buildTestApp(
        entries: [_createTtsEntry(withModels: true)],
        retry: retry,
      ));
      await tester.pumpAndSettle();
      expect(find.text('将保存为: old/existing-name.wav'), findsOneWidget);

      await DirectoryMode.change('tts_audio', 'old', 'new', () async {});
      await tester.pumpAndSettle();

      expect(find.text('将保存为: new/existing-name.wav'), findsOneWidget);
    });

    testWidgets('retry changing title removes overwrite warning and target', (
      tester,
    ) async {
      final retry = _retryTask().copyWith(
        replaceRecordId: '任务.wav',
        replaceVersion: 'audio|source',
      );
      await tester.pumpWidget(_buildTestApp(
        entries: [_createTtsEntry(withModels: true)],
        retry: retry,
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '新的录音');
      await tester.pump();

      expect(find.text('重新生成后将覆盖原音频文件。'), findsNothing);
      expect(find.textContaining('新的录音.wav'), findsNWidgets(2));
      await tester.tap(find.text('生成录音'));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TTSCreatePage)),
      );
      expect(container.read(taskListProvider).single.replaceRecordId, isNull);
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

    testWidgets('empty Save As target uses a localized fallback filename', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(
        entries: [],
        originalTitle: 'Original speech',
        isOverwrite: true,
        replaceRecordId: 'Original speech.wav',
        replaceVersion: 'audio|source',
        locale: const Locale('en'),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '');
      await tester.pump();

      expect(
        find.text('Save as: Root folder/Untitled recording.wav'),
        findsOneWidget,
      );
    });

    testWidgets('editing an overwrite title switches to Save As', (
      tester,
    ) async {
      final entry = _createTtsEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(
        entries: [entry],
        originalTitle: 'Original speech',
        isOverwrite: true,
        replaceRecordId: 'Original speech.wav',
        replaceVersion: 'audio|source',
        initialFolder: 'recordings',
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'Replacement text');
      await tester.enterText(find.byType(TextField).at(0), 'Edited title');
      await tester.pump();

      expect(find.text('将保存为: recordings/Edited title.wav'), findsNWidgets(2));

      await tester.tap(find.text('生成录音'));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TTSCreatePage)),
      );
      final task = container.read(taskListProvider).single;
      expect(task.title, 'Edited title');
      expect(task.folder, 'recordings');
      expect(task.replaceRecordId, isNull);
      expect(task.replaceVersion, isNull);
    });

    testWidgets('changed output format switches overwrite to Save As', (
      tester,
    ) async {
      final entry = _createTtsEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(
        entries: [entry],
        originalTitle: 'Original speech',
        isOverwrite: true,
        replaceRecordId: 'Original speech.wav',
        replaceVersion: 'audio|source',
        initialFolder: 'recordings',
        synthesisFormat: 'mp3',
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), 'Replacement text');
      await tester.pump();

      expect(
          find.text('将保存为: recordings/Original speech.mp3'), findsNWidgets(2));

      await tester.tap(find.text('生成录音'));
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(TTSCreatePage)),
      );
      final task = container.read(taskListProvider).single;
      expect(task.replaceRecordId, isNull);
      expect(task.replaceVersion, isNull);
    });

    testWidgets('editing custom output format refreshes the Save As preview', (
      tester,
    ) async {
      final entry = _createTtsEntry(
        withModels: true,
        firstModelCustomParams: [
          CustomParam(paramName: 'response_format', defaultValue: 'wav'),
        ],
      );
      await tester.pumpWidget(_buildTestApp(
        entries: [entry],
        originalTitle: 'Original speech',
        isOverwrite: true,
        replaceRecordId: 'Original speech.wav',
        replaceVersion: 'audio|source',
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'mp3');
      await tester.pump();

      expect(find.text('将保存为: 根目录/Original speech.mp3'), findsNWidgets(2));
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
    testWidgets('save-as edit reverted while output is queued stays save-as',
        (tester) async {
      final outputStarted = Completer<void>();
      final releaseOutput = Completer<void>();
      final pendingOutput = DirectoryMode.output(() async {
        outputStarted.complete();
        await releaseOutput.future;
      });
      await outputStarted.future;

      final container = ProviderContainer(
        overrides: [
          taskListProvider.overrideWith((ref) {
            final notifier = TaskListNotifier(ref);
            // ignore: invalid_use_of_visible_for_testing_member
            notifier.debugSynthesize = (_, _, _) async => Uint8List(0);
            return notifier;
          }),
          providerEntriesProvider.overrideWith((ref) {
            final notifier = ProviderEntriesNotifier()
              ..state = ProviderEntriesState(
                entries: [_createTtsEntry(withModels: true)],
              );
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
            home: TTSCreatePage(
              originalTitle: 'Original speech',
              isOverwrite: true,
              replaceRecordId: 'Original speech.wav',
              replaceVersion: 'audio|source',
              initialFolder: 'recordings',
            ),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.enterText(find.byType(TextField).at(0), 'Save as');
      await tester.tap(find.text('生成录音'));
      await tester.pump();

      await tester.enterText(find.byType(TextField).at(0), 'Original speech');
      await tester.pump();

      releaseOutput.complete();
      await pendingOutput;
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }

      expect(container.read(taskListProvider), hasLength(1));
      expect(container.read(taskListProvider).single.replaceRecordId, isNull);
    });

    Future<void> submit(WidgetTester tester,
        {bool moving = false,
        bool deleting = false,
        bool saveAs = false,
        bool duringSave = false}) async {
      DirectoryMode.enabled = moving;
      DirectoryMode.unified = moving;
      addTearDown(() {
        DirectoryMode.enabled = false;
        DirectoryMode.unified = false;
      });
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
            theme: duringSave ? ThemeData.dark() : null,
            supportedLocales: AppLocalizations.supportedLocales,
            home: TTSCreatePage(
                originalTitle: moving ? 'audio' : null,
                replaceVersion: moving ? 'audio|source' : null,
                initialFolder: moving ? 'old' : null,
                replaceRecordId: moving ? 'old/audio.wav' : null),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.pump();

      if (saveAs) await tester.enterText(find.byType(TextField).first, 'Copy');
      await tester.tap(find.text('生成录音'));
      await tester.pump();
      await store.writeStarted.future;

      await tester.tap(find.text('TTS-1 | OpenAI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TTS-2 | OpenAI').last);
      await tester.pump();

      final release = Completer<void>();
      final move = moving
          ? DirectoryMode.change(
              'tts_audio', 'old', deleting ? null : 'new', () => release.future)
          : null;
      if (duringSave) {
        release.complete();
        await move;
      }
      store.releaseWrite.complete();
      if (moving && !duringSave) {
        await tester.pump();
        expect(container.read(taskListProvider), isEmpty);
        release.complete();
        await move;
      }
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }

      if (deleting && !saveAs) {
        expect(container.read(taskListProvider), isEmpty);
        final page = find.byType(TTSCreatePage);
        expect(page, findsOneWidget);
        final l10n = AppLocalizations.of(tester.element(page))!;
        expect(find.text(l10n.taskFlowUiSelectedFilesUnavailable(1)),
            findsOneWidget);
        expect(find.text(l10n.ttsAddedToTasks), findsNothing);
        expect(
            tester
                .widget<FilledButton>(find.ancestor(
                    of: find.byIcon(Icons.audio_file),
                    matching: find.bySubtype<FilledButton>()))
                .onPressed,
            isNotNull);
        return;
      }
      expect(container.read(taskListProvider), hasLength(1));
      if (moving) {
        final saved = container.read(taskListProvider).single;
        expect(saved.replaceVersion, saveAs ? isNull : 'audio|source');
        if (saveAs) expect(saved.title, 'Copy');
        expect(saved.folder, deleting ? '' : 'new');
        expect(saved.replaceRecordId, deleting ? isNull : 'new/audio.wav');
        expect(
            SynthesisTask.fromMap(saved.toMap()).folder, deleting ? '' : 'new');
      }
      expect(
          container.read(taskListProvider).single.modelConfig.modelId, 'tts-1');
    }

    testWidgets('uses the selected model from when settings save begins',
        (tester) => submit(tester));
    testWidgets('TTS submission tracks a destination move during settings save',
        (tester) => submit(tester, moving: true));
    testWidgets('queued save as survives deletion of the original folder',
        (tester) => submit(tester, moving: true, deleting: true, saveAs: true));
    testWidgets(
        'overwrite aborts on deletion during settings save',
        (tester) =>
            submit(tester, moving: true, deleting: true, duringSave: true));
    testWidgets('queued overwrite aborts on deletion of the original folder',
        (tester) => submit(tester, moving: true, deleting: true));
  });

  group('TTSCreatePage - clear action', () {
    testWidgets('清空 action appears with text and clears both fields', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      expect(find.text('清空'), findsNothing);

      await tester.enterText(find.byType(TextField).at(1), '你好世界');
      await tester.pump();
      expect(find.text('清空'), findsOneWidget);

      await tester.tap(find.text('清空'));
      await tester.pump();

      expect(find.text('清空'), findsNothing);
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
      await tester.tap(find.text('清空'));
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
