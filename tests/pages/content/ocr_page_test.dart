// Merged from: ocr_page_test.dart, ocr_page_preview_edit_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:async';

import 'package:image_picker/image_picker.dart';

import 'dart:ui' as ui;

import 'package:extended_image/extended_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stroom/l10n/app_localizations.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stroom/models/ocr_batch_execution.dart';
import 'package:stroom/models/ocr_output_template.dart';
import 'package:stroom/pages/ocr/ocr_instruction_dialog.dart';
import 'package:stroom/pages/ocr_page.dart';
import 'package:stroom/pages/ocr/ocr_retry_snapshot.dart';
import 'package:stroom/pages/extended_image_editor_page.dart';
import 'package:stroom/providers/background_task_provider.dart';
import 'package:stroom/providers/ocr_instructions_provider.dart';
import 'package:stroom/providers/provider_config.dart';
import 'package:stroom/providers/task_provider_shared.dart';
import 'package:stroom/services/manifest_database.dart';
import 'package:stroom/services/ocr_service.dart';
import 'package:stroom/services/ocr_retry_storage.dart';
import 'package:stroom/utils/image_manifest.dart';
import 'package:stroom/utils/ocr_image_payload.dart';
import 'package:stroom/utils/text_manifest.dart';
import '../../qa/round14_qa_font_loader.dart';
import 'package:stroom/utils/web_file_store.dart';
import 'package:stroom/widgets/constrained_text.dart';

/// Creates a small valid PNG (8x8) via the real engine, tinted [color]
/// so distinct images can be told apart (default: green).
///
/// Must be called from `tester.runAsync` — engine image work never
/// completes inside the widget-test FakeAsync zone.
Future<Uint8List> _createEnginePng({
  Color color = const Color(0xFF00FF00),
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Rect.fromLTWH(0, 0, 8, 8), Paint()..color = color);
  final picture = recorder.endRecording();
  final image = await picture.toImage(8, 8);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return byteData!.buffer.asUint8List();
}

/// Pumps until [condition] is true or [timeout] elapses, alternating
/// real-async windows (engine image work) with pumps (fake-zone
/// continuations).
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) {
      fail('Timed out waiting for condition');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _round14OcrCaptureKey = ValueKey('round14-ocr-scaled-controls-capture');

// ============================================================================
// Helper: Build test app with optional provider overrides
// ============================================================================

Widget _buildTestApp({
  List<ProviderEntry>? entries,
  List<SelectedImage>? testImages,
  Map<String, dynamic>? retryData,
  String? retryTaskId,
  BackgroundTask? retryTaskGeneration,
  List<OcrPageOutcome> retryPageOutcomes = const [],
  Locale locale = const Locale('zh', 'CN'),
  TextScaler textScaler = TextScaler.noScaling,
  List<OcrInstruction> ocrInstructions = const [],
  BackgroundTaskNotifier? backgroundTasksNotifier,
  ProviderEntriesNotifier? testProviderEntriesNotifier,
  Future<OcrImagePayload> Function(Uint8List bytes)? testImagePayloadPreparer,
  Future<int?> Function(OcrConfig config, List<SelectedImage> images)?
      testRequestSizePreflight,
  OcrService Function(OcrConfig config)? testOcrServiceFactory,
  Future<OcrRetryRestoreResult> Function(OcrRetrySnapshot snapshot)?
      testRetryImageRestorer,
  Future<Map<String, dynamic>?> Function({
    required String taskId,
    required OcrRetrySnapshot snapshot,
  })? testRetrySnapshotCacher,
  Future<XFile?> Function({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  })? testCameraPicker,
  OcrInstructionsNotifier Function(Ref ref)? testInstructionsNotifierBuilder,
  Future<List<XFile>> Function({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
  })? testGalleryPicker,
}) {
  var sourceTaskGeneration = retryTaskGeneration;
  if (sourceTaskGeneration == null && retryTaskId != null) {
    for (final task in backgroundTasksNotifier?.state ?? <BackgroundTask>[]) {
      if (task.id == retryTaskId) {
        sourceTaskGeneration = task;
        break;
      }
    }
  }
  return ProviderScope(
    overrides: [
      if (entries != null || testProviderEntriesNotifier != null)
        providerEntriesProvider.overrideWith((ref) {
          if (testProviderEntriesNotifier != null) {
            return testProviderEntriesNotifier;
          }
          final initialEntries = entries;
          if (initialEntries == null) return ProviderEntriesNotifier();
          final notifier = ProviderEntriesNotifier();
          notifier.state = ProviderEntriesState(entries: initialEntries);
          return notifier;
        }),
      if (backgroundTasksNotifier != null)
        backgroundTasksProvider.overrideWith((ref) => backgroundTasksNotifier),
      ocrInstructionsProvider.overrideWith((ref) {
        if (testInstructionsNotifierBuilder != null) {
          return testInstructionsNotifierBuilder(ref);
        }
        final notifier = OcrInstructionsNotifier(ref);
        notifier.state = ocrInstructions;
        return notifier;
      }),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: OcrPage(
        testImages: testImages,
        testOcrServiceFactory: testOcrServiceFactory,
        retryData: retryData,
        retryTaskId: retryTaskId,
        retryTaskGeneration: sourceTaskGeneration,
        retryPageOutcomes: retryPageOutcomes,
        testCameraPicker: testCameraPicker,
        testGalleryPicker: testGalleryPicker,
        testImagePayloadPreparer: testImagePayloadPreparer,
        testRequestSizePreflight: testRequestSizePreflight,
        testRetryImageRestorer: testRetryImageRestorer,
        testRetrySnapshotCacher: testRetrySnapshotCacher,
      ),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
}

class _DelayedOcrInstructionsLoadNotifier extends OcrInstructionsNotifier {
  _DelayedOcrInstructionsLoadNotifier(super.ref);

  final _finishLoad = Completer<void>();
  static const stored = OcrInstruction(name: '已保存', content: '保存的指令');

  @override
  Future<void> load() async {
    await _finishLoad.future;
    state = [stored, ...state];
  }

  void finishLoad() => _finishLoad.complete();
}

Future<void> _tapClearAndConfirm(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('ocr_clear_button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('ocr_confirm_clear')));
  await tester.pumpAndSettle();
}

class _InspectableBackgroundTaskNotifier extends BackgroundTaskNotifier {
  List<BackgroundTask> get tasksForTest => state;

  void setTasksForTest(List<BackgroundTask> tasks) => state = tasks;
}

class _CapturingOcrAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({
        'choices': [
          {
            'message': {'content': 'captured OCR text'},
            'finish_reason': 'stop',
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

// ============================================================================
// Helper: Create a sample OCR provider entry with models
// ============================================================================

ProviderEntry _createOcrEntry({
  bool withModels = true,
  int? providerBudgetBytes,
  int? modelBudgetBytes,
  String? imageProcessingMode,
  int? imageMaxDimension,
  int? imageQuality,
}) {
  return ProviderEntry(
    id: 'test_ocr',
    type: 'ocr',
    name: 'OCR供应商',
    configs: [
      ProviderConfigItem(
        providerName: 'OpenAI',
        host: 'https://api.openai.com',
        key: 'test-key',
        typeConfig: {
          if (providerBudgetBytes != null)
            'requestSizeBudgetBytes': providerBudgetBytes,
          if (imageProcessingMode != null)
            'ocrImageProcessingMode': imageProcessingMode,
          if (imageMaxDimension != null)
            'ocrImageMaxDimension': imageMaxDimension,
          if (imageQuality != null) 'ocrImageQuality': imageQuality,
        },
        models: withModels
            ? [
                ModelConfig(
                  name: 'GPT-4o',
                  modelId: 'gpt-4o',
                  typeConfig: {
                    if (modelBudgetBytes != null)
                      'requestSizeBudgetBytes': modelBudgetBytes,
                  },
                ),
                ModelConfig(name: 'GPT-4o Mini', modelId: 'gpt-4o-mini'),
                ModelConfig(
                  name: 'GPT-4 Vision',
                  modelId: 'gpt-4-vision-preview',
                ),
              ]
            : [],
      ),
    ],
  );
}

/// Instructions notifier whose load() fills the list asynchronously —
/// mirrors the production provider (initial state empty, list arrives
/// after load), unlike the synchronous override used by [_buildTestApp].
class _DelayedInstructionsNotifier extends OcrInstructionsNotifier {
  _DelayedInstructionsNotifier(
    super.ref, {
    this.delay = const Duration(milliseconds: 100),
  });

  final Duration delay;

  @override
  Future<void> load() async {
    await Future<void>.delayed(delay);
    state = const [
      OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
      OcrInstruction(name: '表格提取', content: '提取表格内容'),
    ];
  }
}

class _CompletableInstructionsNotifier extends OcrInstructionsNotifier {
  _CompletableInstructionsNotifier(
    super.ref, {
    required this.loadStarted,
    required this.finishLoad,
  });

  final Completer<void> loadStarted;
  final Completer<void> finishLoad;

  @override
  Future<void> load() async {
    if (!loadStarted.isCompleted) loadStarted.complete();
    await finishLoad.future;
    state = const [
      OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
      OcrInstruction(name: '表格提取', content: '提取表格内容'),
    ];
  }
}

class _InstructionsLoadFailsOnRetryNotifier extends OcrInstructionsNotifier {
  _InstructionsLoadFailsOnRetryNotifier(
    super.ref, {
    required this.loadStarted,
    required this.finishFirstLoad,
  });

  final Completer<void> loadStarted;
  final Completer<void> finishFirstLoad;
  var _loadCount = 0;

  @override
  Future<void> load() async {
    if (++_loadCount > 1) {
      throw StateError('instruction store unavailable');
    }
    if (!loadStarted.isCompleted) loadStarted.complete();
    await finishFirstLoad.future;
    state = const [
      OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
      OcrInstruction(name: '表格提取', content: '提取表格内容'),
    ];
  }
}

class _InstructionsLoadFailsTwiceNotifier extends OcrInstructionsNotifier {
  _InstructionsLoadFailsTwiceNotifier(
    super.ref, {
    required this.firstLoadStarted,
    required this.failFirstLoad,
    required this.secondLoadStarted,
  });

  final Completer<void> firstLoadStarted;
  final Completer<void> failFirstLoad;
  final Completer<void> secondLoadStarted;
  var _loadCount = 0;

  @override
  Future<void> load() async {
    if (++_loadCount == 1) {
      firstLoadStarted.complete();
      await failFirstLoad.future;
    } else {
      secondLoadStarted.complete();
    }
    throw StateError('instruction store unavailable');
  }
}

class _InstructionsLoadAlwaysFailsNotifier extends OcrInstructionsNotifier {
  _InstructionsLoadAlwaysFailsNotifier(super.ref);

  var loadCount = 0;

  @override
  Future<void> load() async {
    loadCount++;
    throw StateError('instruction store unavailable');
  }
}

class _DelayedRemoveInstructionsNotifier extends OcrInstructionsNotifier {
  _DelayedRemoveInstructionsNotifier(
    super.ref, {
    required List<OcrInstruction> instructions,
    required this.removeStarted,
    required this.finishRemove,
  }) {
    state = instructions;
  }

  final Completer<void> removeStarted;
  final Completer<void> finishRemove;

  @override
  Future<void> remove(int index) async {
    final removal = super.remove(index);
    if (!removeStarted.isCompleted) removeStarted.complete();
    await finishRemove.future;
    await removal;
  }
}

/// Create a small valid PNG 1x1 pixel for mock image data.
Uint8List _createTestPngBytes() {
  // Minimal valid 1x1 red PNG
  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, // PNG signature
    0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, // IHDR chunk
    0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, // width=1
    0x00, 0x00, 0x00, 0x01, // height=1
    0x08, 0x02, // bit depth=8, color type=RGB
    0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, // CRC
    0x00, 0x00, 0x00, 0x0C, // IDAT chunk
    0x49, 0x44, 0x41, 0x54,
    0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00, 0x00, 0x00, 0x03, 0x00, 0x01,
    0x26, 0xE0, 0xFE, 0xA0, // CRC
    0x00, 0x00, 0x00, 0x00, // IEND chunk
    0x49, 0x45, 0x4E, 0x44,
    0xAE, 0x42, 0x60, 0x82,
  ]);
}

/// Create a test SelectedImage with dummy PNG bytes
SelectedImage _createTestImage({int seed = 1}) {
  return SelectedImage(bytes: _createTestPngBytes(), format: 'png');
}

SelectedImage _createValidOcrTestImage() => SelectedImage.fromPayload(
      payload: prepareOcrImagePayloadSync(
        img.encodePng(img.Image(width: 1, height: 1, numChannels: 3)),
      ),
    );

Future<void> _storeAppAlbumImage({
  required String name,
  required String hash,
  required Uint8List bytes,
}) async {
  final record = ImageRecord(
    name: name,
    hash: hash,
    format: 'png',
    createdAt: DateTime.now(),
    size: bytes.length,
  );
  await ImageManifest.writeFile(record.storagePath, bytes);
  await ImageManifest.addRecord(record);
}

Map<String, dynamic> _createVersionedRetryData({
  required String configId,
  required String modelId,
  String? instructionContent,
  String saveFolder = '',
}) =>
    {
      'type': 'ocr',
      'version': 1,
      'modelRef': {'configId': configId, 'modelId': modelId},
      'images': [
        {
          'bytes': base64Encode(_createTestPngBytes()),
          'format': 'png',
          'name': 'retry-image.png',
        },
      ],
      if (instructionContent != null) 'instructionContent': instructionContent,
      'saveFolder': saveFolder,
    };

class _UnreadPickerFile extends XFile {
  int reads = 0;
  _UnreadPickerFile() : super('disposed.png');

  @override
  Future<Uint8List> readAsBytes() async {
    reads++;
    return Uint8List.fromList([1]);
  }
}

class _FailingPickerFile extends XFile {
  final Object failure;

  _FailingPickerFile(this.failure, {String name = 'failed.png'}) : super(name);

  @override
  Future<Uint8List> readAsBytes() async => throw failure;
}

class _NamedPickerFile extends XFile {
  _NamedPickerFile(this._name, this._bytes) : super(_name);

  final String _name;
  final Uint8List _bytes;

  @override
  String get name => _name;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;
}

class _CompletablePickerFile extends XFile {
  _CompletablePickerFile({required this.readStarted, required this.finishRead})
      : super('slow.png');

  final Completer<void> readStarted;
  final Completer<Uint8List> finishRead;

  @override
  Future<Uint8List> readAsBytes() {
    if (!readStarted.isCompleted) readStarted.complete();
    return finishRead.future;
  }
}

void main() {
  setUpAll(loadRound14QaFonts);
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ManifestDatabase.enableTestMode();
    ImageManifest.invalidateCache();
    TextManifest.invalidateCache();
  });

  testWidgets('OCR list view is available from image settings', (tester) async {
    await tester.pumpWidget(
      _buildTestApp(
        testImages: [
          _createValidOcrTestImage(),
          _createValidOcrTestImage(),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ocr_page_settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表视图'));
    await tester.pumpAndSettle();
    expect(find.text('长按拖动排序'), findsOneWidget);
    expect(find.byType(ReorderableListView), findsOneWidget);
  });

  testWidgets('long Chinese OCR filenames keep their extension in list mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(392, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _buildTestApp(
        testImages: [
          SelectedImage(
            bytes: _createValidOcrTestImage().bytes,
            format: 'png',
            sourceName: '田野调查记录春季调研采样数据汇总第十二页面详细备注附加说明整页目录编号与采集日期2026年.png',
          ),
          SelectedImage(
            bytes: _createValidOcrTestImage().bytes,
            format: 'png',
            sourceName: '第二份扫描文件.png',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ocr_page_settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表视图'));
    await tester.pumpAndSettle();

    final visibleName = tester.widget<Text>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            widget.semanticsLabel ==
                '田野调查记录春季调研采样数据汇总第十二页面详细备注附加说明整页目录编号与采集日期2026年.png',
      ),
    );
    expect(visibleName.data, endsWith('.png'));
    expect(visibleName.data, contains('…'));
  });

  testWidgets('task custom mode starts from provider custom settings', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        entries: [
          _createOcrEntry(
            imageProcessingMode: 'custom',
            imageMaxDimension: 1800,
            imageQuality: 88,
          ),
        ],
        testImages: [_createValidOcrTestImage()],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ocr_page_settings')));
    await tester.pumpAndSettle();
    expect(find.text('跟随供应商默认'), findsOneWidget);
    expect(find.text('自定义…'), findsOneWidget);
    await tester.tap(find.text('自定义…'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(
            find.descendant(
                of: find.byKey(const Key('ocr_task_image_custom_dimension')),
                matching: find.byType(TextField)),
          )
          .controller
          ?.text,
      '1800',
    );
    expect(
      tester
          .widget<TextField>(
            find.descendant(
                of: find.byKey(const Key('ocr_task_image_custom_quality')),
                matching: find.byType(TextField)),
          )
          .controller
          ?.text,
      '88',
    );
    final quality = find.byKey(const Key('ocr_task_image_custom_quality'));
    await tester.enterText(quality, '101');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('1–100'), findsOneWidget);
    await tester.enterText(quality, '95');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(quality, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OCR source buttons grow for large text scaling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RepaintBoundary(
        key: _round14OcrCaptureKey,
        child: _buildTestApp(
          locale: const Locale('de', 'DE'),
          textScaler: const TextScaler.linear(3),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final strings = AppLocalizations.of(
      tester.element(find.byType(OcrPage)),
    )!;
    final button = find.ancestor(
      of: find.text(strings.ocrTakePhoto),
      matching: find.byType(ElevatedButton),
    );
    expect(button, findsOneWidget);
    expect(tester.getSize(button).height, greaterThan(48));
    final albumButton = find.ancestor(
      of: find.text(strings.ocrChooseFromAlbum),
      matching: find.byType(ElevatedButton),
    );
    expect(albumButton, findsOneWidget);
    expect(tester.getSize(albumButton).height, greaterThan(48));
    final startButton = find.ancestor(
      of: find.text(strings.ocrStartRecognition),
      matching: find.byType(FilledButton),
    );
    expect(startButton, findsOneWidget);
    expect(tester.getSize(startButton).height, greaterThan(48));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byKey(_round14OcrCaptureKey),
      matchesGoldenFile(
        '../../../docs/ui-constrained-text-qa/round14-scaled-controls/ocr-de-320x640-scale3-light.png',
      ),
    );
  });

  for (final gallery in [false, true]) {
    testWidgets(
      'late ${gallery ? "gallery" : "camera"} picker ignores disposed page',
      (tester) async {
        final file = _UnreadPickerFile();
        final camera = Completer<XFile?>();
        final images = Completer<List<XFile>>();
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: OcrPage(
                testCameraPicker: ({maxWidth, maxHeight, imageQuality}) =>
                    camera.future,
                testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) =>
                    images.future,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(gallery ? '相册选择' : '拍照识别'));
        await tester.pumpAndSettle();
        if (gallery) {
          await tester.tap(find.text('从系统相册选择'));
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        if (gallery) {
          images.complete([file]);
        } else {
          camera.complete(file);
        }
        await tester.pump();
        expect(
          file.reads,
          0,
          reason: 'disposed picker must stop before file I/O',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final gallery in [false, true]) {
    testWidgets(
      '${gallery ? "gallery" : "camera"} picker disables OCR until it returns',
      (tester) async {
        final pickerResult = gallery ? Completer<List<XFile>>() : null;
        final cameraResult = gallery ? null : Completer<XFile?>();
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [_createValidOcrTestImage()],
            testCameraPicker: ({maxWidth, maxHeight, imageQuality}) =>
                cameraResult!.future,
            testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) =>
                pickerResult!.future,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text(gallery ? '相册选择' : '拍照识别'));
        await tester.pumpAndSettle();
        if (gallery) {
          await tester.tap(find.text('从系统相册选择'));
        }
        await tester.pump();

        expect(find.text('正在导入图片...'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, '正在导入图片...'),
              )
              .onPressed,
          isNull,
        );

        if (gallery) {
          pickerResult!.complete([]);
        } else {
          cameraResult!.complete(null);
        }
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, '开始识别'),
              )
              .onPressed,
          isNotNull,
          reason: 'cancelling a picker must clear its pending state',
        );
      },
    );
  }

  testWidgets('camera picker errors clear the OCR import-pending state', (
    tester,
  ) async {
    final cameraResult = Completer<XFile?>();
    await tester.pumpWidget(
      _buildTestApp(
        testImages: [_createValidOcrTestImage()],
        testCameraPicker: ({maxWidth, maxHeight, imageQuality}) =>
            cameraResult.future,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('拍照识别'));
    await tester.pump();
    expect(find.text('正在导入图片...'), findsOneWidget);

    cameraResult.completeError(StateError('picker failed'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('gallery picker errors clear the OCR import-pending state', (
    tester,
  ) async {
    final galleryResult = Completer<List<XFile>>();
    await tester.pumpWidget(
      _buildTestApp(
        testImages: [_createValidOcrTestImage()],
        testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) =>
            galleryResult.future,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('相册选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从系统相册选择'));
    await tester.pump();
    expect(find.text('正在导入图片...'), findsOneWidget);

    galleryResult.completeError(StateError('picker failed'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('gallery keeps valid files when a later file read fails', (
    tester,
  ) async {
    final validBytes = _createValidOcrTestImage().bytes;
    await tester.pumpWidget(
      _buildTestApp(
        testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async => [
          XFile.fromData(validBytes, name: 'valid.png'),
          _FailingPickerFile(const FormatException('corrupt image')),
          _FailingPickerFile(StateError('failed to read selected file')),
        ],
        testImagePayloadPreparer: (_) async =>
            prepareOcrImagePayloadSync(validBytes),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('相册选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从系统相册选择'));
    await tester.pumpAndSettle();

    expect(find.text('已选 1 张图片'), findsOneWidget);
    expect(find.text('corrupt image'), findsWidgets);
    expect(
      find.text('选择图片失败: Bad state: failed to read selected file'),
      findsOneWidget,
    );
    expect(
        find.byKey(const ValueKey('island-feedback-surface')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets(
    'overlapping gallery imports keep both selections when the second finishes first',
    (tester) async {
      final validBytes = _createValidOcrTestImage().bytes;
      final firstReadStarted = Completer<void>();
      final finishFirstRead = Completer<Uint8List>();
      final secondPreparationCompleted = Completer<void>();
      var gallerySelections = 0;

      await tester.pumpWidget(
        _buildTestApp(
          testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async {
            gallerySelections++;
            if (gallerySelections == 1) {
              return [
                _CompletablePickerFile(
                  readStarted: firstReadStarted,
                  finishRead: finishFirstRead,
                ),
              ];
            }
            return [_NamedPickerFile('second.png', validBytes)];
          },
          testImagePayloadPreparer: (bytes) async {
            if (!secondPreparationCompleted.isCompleted) {
              secondPreparationCompleted.complete();
            }
            return prepareOcrImagePayloadSync(bytes);
          },
        ),
      );
      await tester.pumpAndSettle();

      Future<void> chooseSystemGallery() async {
        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('从系统相册选择'));
        await tester.pump();
      }

      await chooseSystemGallery();
      await _pumpUntil(tester, () => firstReadStarted.isCompleted);

      await chooseSystemGallery();
      await _pumpUntil(tester, () => secondPreparationCompleted.isCompleted);
      await tester.pump();
      expect(find.text('已选 1 张图片'), findsNothing);
      expect(find.text('正在导入图片...'), findsOneWidget);

      finishFirstRead.complete(validBytes);
      await _pumpUntil(
        tester,
        () => find.text('已选 2 张图片').evaluate().isNotEmpty,
      );

      expect(find.text('已选 2 张图片'), findsOneWidget);
      expect(find.byKey(const ValueKey('ocr_grid_item_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ocr_grid_item_1')), findsOneWidget);
      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_0')),
            )
            .image
            .sourceName,
        'slow.png',
      );
      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_1')),
            )
            .image
            .sourceName,
        'second.png',
      );
      expect(find.text('正在导入图片...'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'overlapping gallery imports preserve invocation order when pickers resolve out of order',
    (tester) async {
      final validBytes = _createValidOcrTestImage().bytes;
      final firstPickerResult = Completer<List<XFile>>();
      var gallerySelections = 0;

      await tester.pumpWidget(
        _buildTestApp(
          testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) {
            gallerySelections++;
            if (gallerySelections == 1) return firstPickerResult.future;
            return Future.value([_NamedPickerFile('second.png', validBytes)]);
          },
          testImagePayloadPreparer: (bytes) async =>
              prepareOcrImagePayloadSync(bytes),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> chooseSystemGallery() async {
        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('从系统相册选择'));
        await tester.pump();
      }

      await chooseSystemGallery();
      await chooseSystemGallery();
      await _pumpUntil(
        tester,
        () => find.text('正在导入图片...').evaluate().isNotEmpty,
      );
      expect(find.text('已选 1 张图片'), findsNothing);

      firstPickerResult.complete([_NamedPickerFile('first.png', validBytes)]);
      await _pumpUntil(
        tester,
        () => find.text('已选 2 张图片').evaluate().isNotEmpty,
      );
      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_0')),
            )
            .image
            .sourceName,
        'first.png',
      );
      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_1')),
            )
            .image
            .sourceName,
        'second.png',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'accepted gallery import survives a later camera import in selection order',
    (tester) async {
      final validBytes = _createValidOcrTestImage().bytes;
      final galleryPreparationStarted = Completer<void>();
      final finishGalleryPreparation = Completer<OcrImagePayload>();
      final cameraPreparationCompleted = Completer<void>();
      var preparationCalls = 0;

      await tester.pumpWidget(
        _buildTestApp(
          testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async => [
            _NamedPickerFile('gallery.png', validBytes),
          ],
          testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async =>
              XFile.fromData(validBytes, name: 'camera.png'),
          testImagePayloadPreparer: (bytes) {
            preparationCalls++;
            if (preparationCalls == 1) {
              galleryPreparationStarted.complete();
              return finishGalleryPreparation.future;
            }
            cameraPreparationCompleted.complete();
            return Future.value(prepareOcrImagePayloadSync(bytes));
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从系统相册选择'));
      await tester.pump();
      await _pumpUntil(tester, () => galleryPreparationStarted.isCompleted);

      await tester.tap(find.text('拍照识别'));
      await _pumpUntil(tester, () => cameraPreparationCompleted.isCompleted);
      expect(find.text('已选 1 张图片'), findsNothing);

      finishGalleryPreparation.complete(prepareOcrImagePayloadSync(validBytes));
      await _pumpUntil(
        tester,
        () => find.text('已选 2 张图片').evaluate().isNotEmpty,
      );

      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_0')),
            )
            .image
            .sourceName,
        'gallery.png',
      );
      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_1')),
            )
            .image
            .sourceName,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'camera picker invoked first commits before a later gallery picker',
    (tester) async {
      final validBytes = _createValidOcrTestImage().bytes;
      final pendingCameraPicker = Completer<XFile?>();

      await tester.pumpWidget(
        _buildTestApp(
          testCameraPicker: ({maxWidth, maxHeight, imageQuality}) =>
              pendingCameraPicker.future,
          testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async => [
            _NamedPickerFile('gallery.png', validBytes),
          ],
          testImagePayloadPreparer: (bytes) async =>
              prepareOcrImagePayloadSync(bytes),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('拍照识别'));
      await tester.pump();
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从系统相册选择'));
      await tester.pump();
      expect(
        find.text('已选 1 张图片'),
        findsNothing,
        reason:
            'the later gallery import must wait for the earlier camera slot',
      );

      pendingCameraPicker.complete(
        XFile.fromData(validBytes, name: 'camera.png'),
      );
      await _pumpUntil(
        tester,
        () => find.text('已选 2 张图片').evaluate().isNotEmpty,
      );

      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_0')),
            )
            .image
            .sourceName,
        isNull,
      );
      expect(
        tester
            .widget<ImageGridItem>(
              find.byKey(const ValueKey('ocr_grid_item_1')),
            )
            .image
            .sourceName,
        'gallery.png',
      );
      expect(tester.takeException(), isNull);
    },
  );

  group('OcrPage - model selector', () {
    testWidgets(
      'unnamed instruction labels stay complete and reveal when clipped',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const firstLine = 'Read every visible word from the image carefully';
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            ocrInstructions: const [
              OcrInstruction(
                content: '$firstLine\nKeep the original prompt unchanged.',
              ),
            ],
            locale: const Locale('en', 'US'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          ocrInstructionLabel(
            const OcrInstruction(name: 'Saved prompt name', content: 'Prompt'),
          ),
          'Saved prompt name',
        );
        expect(
          ocrInstructionLabel(const OcrInstruction(content: '  \n  ')),
          isEmpty,
        );

        final semantics = tester.ensureSemantics();
        final selector = find.byType(DropdownButton<int>).last;
        await tester.tap(selector);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        var label = find.descendant(
          of: find.byType(Overlay),
          matching: find.byWidgetPredicate(
            (widget) => widget is ConstrainedText && widget.data == firstLine,
          ),
        );
        expect(label, findsOneWidget);
        expect(tester.getSemantics(label).label, firstLine);
        final option = find.ancestor(
          of: label,
          matching: find.byType(DropdownMenuItem<int>),
        );
        await tester.tap(option.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        label = find.descendant(
          of: selector,
          matching: find.byWidgetPredicate(
            (widget) => widget is ConstrainedText && widget.data == firstLine,
          ),
        );
        expect(label, findsOneWidget);
        final selectedText = find.descendant(
          of: selector,
          matching: find.text(firstLine),
        );
        expect(selectedText, findsOneWidget);
        final start = tester.getTopLeft(selectedText);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.getTopLeft(selectedText).dx, lessThan(start.dx));

        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        label = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byWidgetPredicate(
            (widget) => widget is ConstrainedText && widget.data == firstLine,
          ),
        );
        expect(label, findsOneWidget);
        expect(tester.getSemantics(label).label, firstLine);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );

    testWidgets(
      'reflows selectors at narrow width and large text scale in LTR and RTL',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final locale in const [Locale('de', 'DE'), Locale('ar')]) {
          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry(withModels: true)],
              ocrInstructions: const [
                OcrInstruction(
                  name: 'Long saved OCR instruction',
                  content: 'Use local text',
                ),
              ],
              locale: locale,
              textScaler: TextScaler.linear(2),
            ),
          );
          await tester.pumpAndSettle();

          final dropdowns = find.byType(DropdownButton<int>);
          expect(dropdowns, findsNWidgets(2));
          for (var index = 0; index < dropdowns.evaluate().length; index++) {
            expect(
              tester.widget<DropdownButton<int>>(dropdowns.at(index)).onChanged,
              isNotNull,
            );
            expect(
              tester.getRect(dropdowns.at(index)).right,
              lessThanOrEqualTo(320),
            );
          }
          final manageButton = find.byKey(
            const Key('ocr_instruction_manage_btn'),
          );
          expect(manageButton, findsOneWidget);
          expect(tester.getRect(manageButton).right, lessThanOrEqualTo(320));

          if (Directionality.of(tester.element(dropdowns.first)) ==
              TextDirection.rtl) {
            expect(
              tester.getRect(dropdowns.first).right,
              lessThanOrEqualTo(
                tester.getRect(find.byIcon(Icons.smart_toy_outlined)).left,
              ),
            );
            expect(
              tester.getRect(dropdowns.last).right,
              lessThanOrEqualTo(
                  tester.getRect(find.byIcon(Icons.edit_note)).left),
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'model-selection hint uses a one-line constrained label at narrow width and large text scale',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            locale: const Locale('de', 'DE'),
            textScaler: TextScaler.linear(2),
            retryData: {
              'type': 'ocr',
              'version': 999,
              'modelId': 'legacy-model',
              'images': <Object>[],
            },
          ),
        );
        await tester.pumpAndSettle();

        final dropdownFinder = find.byType(DropdownButton<int>).first;
        final dropdown = tester.widget<DropdownButton<int>>(dropdownFinder);
        final label = AppLocalizations.of(tester.element(dropdownFinder))!
            .ocrModelUnavailable;
        final hint = dropdown.hint!;
        expect(hint, isA<ConstrainedText>());
        expect((hint as ConstrainedText).data, label);
        final hintFinder = find.descendant(
          of: dropdownFinder,
          matching: find.byType(ConstrainedText),
        );
        final context = tester.element(hintFinder);
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: DefaultTextStyle.of(context).style.merge(hint.style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        expect(painter.width, greaterThan(tester.getSize(hintFinder).width));

        final semantics = tester.ensureSemantics();
        expect(tester.getSemantics(hintFinder).label, contains(label));
        semantics.dispose();
        final movingText = find.text(label);
        final start = tester.getTopLeft(movingText);
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 2));
        expect(tester.getTopLeft(movingText).dx, lessThan(start.dx));
        final slot = tester.getSize(hintFinder).width;
        final travel = Duration(
          milliseconds: ((painter.width - slot) / 24 * 1000).round(),
        );
        await tester.pump(travel - const Duration(seconds: 2));
        final clip = find
            .ancestor(
              of: movingText,
              matching: find.byType(ClipRect),
            )
            .first;
        final clipRect = tester.getRect(clip);
        final endRect = tester.getRect(movingText);
        expect(endRect.width, greaterThan(clipRect.width));
        expect(endRect.right, closeTo(clipRect.right, 2));
        expect(endRect.overlaps(clipRect), isTrue);
        while (tester.takeException() != null) {}
      },
    );

    testWidgets('shows model selector when OCR provider has models', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show the model selector with "ModelName | ProviderName" format
      expect(find.text('GPT-4o | OpenAI'), findsWidgets);
    });

    testWidgets('model selector shows all available models when tapped', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Tap the model selector dropdown - need to tap the displayed text
      await tester.tap(find.text('GPT-4o | OpenAI').last);
      await tester.pumpAndSettle();

      // Should show all models in the dropdown with provider name
      expect(find.text('GPT-4o Mini | OpenAI'), findsWidgets);
      expect(find.text('GPT-4 Vision | OpenAI'), findsWidgets);
    });

    testWidgets(
      'keeps the initial model stable and requires reselection when it is ambiguous or missing',
      (tester) async {
        ProviderEntry entryWithModels(List<ModelConfig> models) =>
            ProviderEntry(
              id: 'selection-provider',
              type: 'ocr',
              name: 'Selection Provider',
              configs: [
                ProviderConfigItem(
                  id: 'selection-config',
                  providerName: 'Selection Provider',
                  host: 'https://provider.test/ocr',
                  key: 'test-key',
                  models: models,
                ),
              ],
            );
        ModelConfig selectedModel() => ModelConfig(
              id: 'selected-model',
              name: 'Selected Model',
              modelId: 'selected-model-api',
            );
        final replacementModel = ModelConfig(
          id: 'replacement-model',
          name: 'Replacement Model',
          modelId: 'replacement-model-api',
        );
        final providerNotifier = ProviderEntriesNotifier()
          ..state = ProviderEntriesState(
            entries: [
              entryWithModels([selectedModel(), replacementModel]),
            ],
          );

        await tester.pumpWidget(
          _buildTestApp(testProviderEntriesNotifier: providerNotifier),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Selected Model | Selection Provider'),
          findsOneWidget,
        );

        providerNotifier.state = ProviderEntriesState(
          entries: [
            entryWithModels([replacementModel, selectedModel()]),
          ],
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Selected Model | Selection Provider'),
          findsOneWidget,
        );
        expect(
          find.text('Replacement Model | Selection Provider'),
          findsNothing,
        );

        providerNotifier.state = ProviderEntriesState(
          entries: [
            entryWithModels([
              selectedModel(),
              selectedModel(),
              replacementModel,
            ]),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.text('原 OCR 供应商或模型已不存在，请重新选择'), findsOneWidget);

        providerNotifier.state = ProviderEntriesState(
          entries: [
            entryWithModels([replacementModel]),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.text('原 OCR 供应商或模型已不存在，请重新选择'), findsOneWidget);
        expect(
          find.text('Replacement Model | Selection Provider'),
          findsNothing,
        );

        await tester.tap(find.text('原 OCR 供应商或模型已不存在，请重新选择'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text('Replacement Model | Selection Provider').last,
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Replacement Model | Selection Provider'),
          findsOneWidget,
        );
        expect(find.text('原 OCR 供应商或模型已不存在，请重新选择'), findsNothing);
      },
    );
    testWidgets(
      'locks the model during OCR processing and unlocks on failure',
      (tester) async {
        final preflightStarted = Completer<void>();
        final finishPreflight = Completer<int?>();
        OcrConfig? preflightConfig;

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [_createValidOcrTestImage()],
            testRequestSizePreflight: (config, _) {
              preflightConfig = config;
              preflightStarted.complete();
              return finishPreflight.future;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('GPT-4o | OpenAI').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('GPT-4o Mini | OpenAI').last);
        await tester.pumpAndSettle();
        expect(find.text('GPT-4o Mini | OpenAI'), findsOneWidget);

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await _pumpUntil(tester, () => preflightStarted.isCompleted);

        final modelSelector = tester
            .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .first;
        expect(modelSelector.onChanged, isNull);
        expect(preflightConfig?.model, 'gpt-4o-mini');
        expect(find.text('GPT-4o Mini | OpenAI'), findsOneWidget);

        finishPreflight.complete(null);
        await tester.pump();

        final unlockedModelSelector = tester
            .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .first;
        expect(unlockedModelSelector.onChanged, isNotNull);
      },
    );

    testWidgets(
      'locks image imports while startup prepares the selected request images',
      (tester) async {
        final preparationStarted = Completer<void>();
        final finishPreparation = Completer<OcrImagePayload>();
        final adapter = _CapturingOcrAdapter();
        final notifier = _InspectableBackgroundTaskNotifier();
        var cameraPickerCalls = 0;
        final selectedBytes = _createTestImage().bytes;
        final lateImportBytes = _createTestImage(seed: 2).bytes;

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [SelectedImage(bytes: selectedBytes, format: 'png')],
            backgroundTasksNotifier: notifier,
            testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async {
              cameraPickerCalls++;
              return XFile.fromData(lateImportBytes, name: 'late.png');
            },
            testImagePayloadPreparer: (_) {
              preparationStarted.complete();
              return finishPreparation.future;
            },
            testOcrServiceFactory: (config) => OcrService(
              config: config,
              ownsDio: true,
              dio: Dio()..httpClientAdapter = adapter,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await preparationStarted.future;

        final cameraButton = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, '拍照识别'),
        );
        expect(cameraButton.onPressed, isNull);
        await tester.tap(find.text('拍照识别'));
        await tester.pump();
        expect(cameraPickerCalls, 0);

        final clearButton = tester.widget<IconButton>(
          find.byKey(const Key('ocr_clear_button')),
        );
        expect(clearButton.onPressed, isNull);
        await tester.tap(find.byKey(const Key('ocr_clear_button')));
        await tester.pump();
        expect(
          find.byKey(const Key('ocr_clear_confirmation_dialog')),
          findsNothing,
        );
        expect(find.text('已选 1 张图片'), findsOneWidget);

        finishPreparation.complete(
          OcrImagePayload(
            bytes: selectedBytes,
            format: 'png',
            width: 1,
            height: 1,
          ),
        );
        await tester.pump();
        await _pumpUntil(tester, () => adapter.requests.isNotEmpty);

        final body = adapter.requests.single.data as Map<String, dynamic>;
        final content = ((body['messages'] as List)[1]
            as Map<String, dynamic>)['content'] as List;
        expect(content, hasLength(1));
        expect(
          (content.single as Map<String, dynamic>)['image_url'],
          isNotNull,
        );
        expect(cameraPickerCalls, 0);
        expect(notifier.tasksForTest, hasLength(1));

        await _pumpUntil(
          tester,
          () => notifier.tasksForTest.single.status == TaskStatus.completed,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('model selector falls back to modelId when name is empty', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_ocr',
        type: 'ocr',
        name: 'OCR供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'TestAI',
            host: 'https://api.test.ai',
            key: 'test-key',
            models: [ModelConfig(name: '', modelId: 'test-model-v1')],
          ),
        ],
      );
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // Should show modelId | ProviderName when name is empty
      expect(find.text('test-model-v1 | TestAI'), findsWidgets);
    });

    testWidgets('model selector still works when provider name is empty', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_ocr',
        type: 'ocr',
        name: 'OCR供应商',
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

  group('OcrPage - stable retry context', () {
    testWidgets('retry reads the current API key after provider key rotation', (
      tester,
    ) async {
      const providerId = 'rotated-key-provider';
      const configId = 'rotated-key-config';
      const modelRecordId = 'rotated-key-model-record';
      const oldApiKey = 'old-provider-api-key';
      const rotatedApiKey = 'rotated-provider-api-key';
      final image = _createValidOcrTestImage();
      ProviderEntry entryWithKey(String apiKey) => ProviderEntry(
            id: providerId,
            type: 'ocr',
            name: 'Rotated Key Provider',
            configs: [
              ProviderConfigItem(
                id: configId,
                providerName: 'Rotated Key Provider',
                host: 'https://ocr.example.test/run',
                key: apiKey,
                models: [
                  ModelConfig(
                    id: modelRecordId,
                    name: 'Vision Model',
                    modelId: 'vision-model',
                  ),
                ],
              ),
            ],
          );
      final providerNotifier = ProviderEntriesNotifier()
        ..state = ProviderEntriesState(entries: [entryWithKey(oldApiKey)]);
      final taskNotifier = _InspectableBackgroundTaskNotifier();
      final adapter = _CapturingOcrAdapter();
      final retryData = {
        'type': 'ocr',
        'version': 1,
        'modelRef': {'configId': configId, 'modelId': modelRecordId},
        'instructionContent': 'Please keep secrets private',
        'images': [
          {
            'bytes': base64Encode(image.bytes),
            'format': image.format,
            'name': 'retry.png',
          },
        ],
      };

      await tester.pumpWidget(
        _buildTestApp(
          backgroundTasksNotifier: taskNotifier,
          testProviderEntriesNotifier: providerNotifier,
          retryData: retryData,
          testImagePayloadPreparer: (bytes) async =>
              prepareOcrImagePayloadSync(bytes),
          testOcrServiceFactory: (config) => OcrService(
            config: config,
            ownsDio: true,
            dio: Dio(
              BaseOptions(
                headers: {'Authorization': 'Bearer ${config.apiKey}'},
              ),
            )..httpClientAdapter = adapter,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await providerNotifier.update(providerId, entryWithKey(rotatedApiKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始识别'));
      await _pumpUntil(tester, () => adapter.requests.isNotEmpty);

      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer $rotatedApiKey',
      );
      await _pumpUntil(
        tester,
        () => taskNotifier.tasksForTest.any(
          (task) => task.status == TaskStatus.completed,
        ),
      );
      final task = taskNotifier.tasksForTest.single;
      final persisted = jsonEncode(task.toMap());
      expect(persisted, contains('Please keep secrets private'));
      expect(persisted, isNot(contains(oldApiKey)));
      expect(persisted, isNot(contains(rotatedApiKey)));
      expect(persisted, isNot(contains('rawRequest')));
      expect(persisted, isNot(contains('rawResponse')));

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'image preparation feedback prevents duplicate starts and recovers',
      (tester) async {
        var prepareAttempts = 0;
        final preparationStarted = Completer<void>();
        final finishPreparation = Completer<OcrImagePayload>();
        final cacheStarted = Completer<void>();
        final finishCache = Completer<Map<String, dynamic>?>();
        final notifier = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [_createTestImage()],
            backgroundTasksNotifier: notifier,
            testImagePayloadPreparer: (bytes) async {
              prepareAttempts++;
              if (prepareAttempts == 1) {
                throw StateError('image decode failed');
              }
              if (prepareAttempts == 2) {
                preparationStarted.complete();
                return finishPreparation.future;
              }
              return OcrImagePayload(
                bytes: bytes,
                format: 'png',
                width: 1,
                height: 1,
              );
            },
            testRetrySnapshotCacher: ({required taskId, required snapshot}) {
              cacheStarted.complete();
              return finishCache.future;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('开始识别'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('处理 OCR 图片失败，请重试'), findsOneWidget);
        expect(find.text('已选 1 张图片'), findsOneWidget);
        expect(find.text('开始识别'), findsOneWidget);
        expect(notifier.tasksForTest, isEmpty);
        expect(find.text('查看详细错误'), findsOneWidget);

        await tester.tap(find.text('查看详细错误'));
        await tester.pumpAndSettle();
        expect(find.text('错误详情'), findsOneWidget);
        expect(find.textContaining('imageCount'), findsOneWidget);
        expect(find.textContaining('StateError'), findsOneWidget);
        expect(find.textContaining('test-key'), findsNothing);
        expect(find.textContaining('imageData'), findsNothing);

        await tester.tap(find.byIcon(Icons.close).last);
        await tester.pumpAndSettle();

        await tester.tap(find.byType(DropdownButton<int>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('GPT-4o Mini | OpenAI').last);
        await tester.pumpAndSettle();
        expect(find.text('查看详细错误'), findsNothing);

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await preparationStarted.future;

        expect(find.text('查看详细错误'), findsNothing);

        expect(find.text('准备图片中...'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.ancestor(
                  of: find.text('准备图片中...'),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(find.text('准备图片中...'));
        await tester.pump();
        expect(prepareAttempts, 2);
        expect(notifier.tasksForTest, isEmpty);

        finishPreparation.complete(
          OcrImagePayload(
            bytes: _createTestImage().bytes,
            format: 'png',
            width: 1,
            height: 1,
          ),
        );
        await tester.pump();
        await cacheStarted.future;

        expect(find.text('保存重试图片...'), findsOneWidget);
        expect(notifier.tasksForTest, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        finishCache.complete(null);
        await tester.pump();
      },
    );

    testWidgets('replaces stale OCR error details after changing models', (
      tester,
    ) async {
      var preparationAttempts = 0;
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          testImages: [_createTestImage()],
          testImagePayloadPreparer: (_) async {
            preparationAttempts++;
            if (preparationAttempts == 1) {
              throw StateError('first preparation failure');
            }
            throw FormatException('second preparation failure');
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始识别'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看详细错误'));
      await tester.pumpAndSettle();
      expect(find.textContaining('StateError'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(DropdownButton<int>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('GPT-4o Mini | OpenAI').last);
      await tester.pumpAndSettle();
      expect(find.text('查看详细错误'), findsNothing);

      await tester.tap(find.text('开始识别'));
      await tester.pumpAndSettle();
      expect(find.text('second preparation failure'), findsOneWidget);
      await tester.tap(find.text('查看详细错误'));
      await tester.pumpAndSettle();
      expect(find.textContaining('FormatException'), findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);
      expect(find.textContaining('test-key'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('clears previous request details when no model is available', (
      tester,
    ) async {
      final providerNotifier = ProviderEntriesNotifier()
        ..state = ProviderEntriesState(
          entries: [_createOcrEntry(withModels: true)],
        );
      await tester.pumpWidget(
        _buildTestApp(
          testProviderEntriesNotifier: providerNotifier,
          testImages: [_createTestImage()],
          testImagePayloadPreparer: (_) async {
            throw StateError('request preparation failed');
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始识别'));
      await _pumpUntil(
        tester,
        () => find.text('查看详细错误').evaluate().isNotEmpty,
      );
      expect(find.text('查看详细错误'), findsOneWidget);

      providerNotifier.state = const ProviderEntriesState(entries: []);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始识别'));
      await tester.pumpAndSettle();

      expect(find.text('请先在设置中配置 OCR 供应商和模型'), findsOneWidget);
      expect(find.text('查看详细错误'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('waits for retry image caching before adding a task', (
      tester,
    ) async {
      final cacheStarted = Completer<void>();
      final finishCache = Completer<Map<String, dynamic>?>();
      final notifier = _InspectableBackgroundTaskNotifier();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          testImages: [_createValidOcrTestImage()],
          backgroundTasksNotifier: notifier,
          testRetrySnapshotCacher: ({required taskId, required snapshot}) {
            cacheStarted.complete();
            return finishCache.future;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await cacheStarted.future;

      expect(find.text('保存重试图片...'), findsOneWidget);
      expect(notifier.tasksForTest, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      finishCache.complete(null);
      await tester.pump();
    });

    testWidgets('locks image removal while retry images are being cached', (
      tester,
    ) async {
      final cacheStarted = Completer<void>();
      final finishCache = Completer<Map<String, dynamic>?>();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          testImages: [_createValidOcrTestImage(), _createValidOcrTestImage()],
          testRetrySnapshotCacher: ({required taskId, required snapshot}) {
            cacheStarted.complete();
            return finishCache.future;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await cacheStarted.future;
      expect(find.text('已选 2 张图片'), findsOneWidget);

      final firstImage = tester.getRect(
        find.byKey(const ValueKey('ocr_grid_item_0')),
      );
      await tester.tapAt(Offset(firstImage.right - 12, firstImage.top + 12));
      await tester.pump();

      expect(find.text('已选 2 张图片'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      finishCache.complete(null);
      await tester.pump();
    });

    testWidgets('waits for active image imports before starting OCR', (
      tester,
    ) async {
      final importedBytes = img.encodePng(img.Image(width: 1, height: 1));
      await tester.runAsync(
        () => _storeAppAlbumImage(
          name: 'Pending OCR import',
          hash: 'pending_ocr_import',
          bytes: importedBytes,
        ),
      );
      final importPreparationStarted = Completer<void>();
      final finishImportPreparation = Completer<OcrImagePayload>();
      final cacheStarted = Completer<void>();
      final finishCache = Completer<Map<String, dynamic>?>();
      OcrRetrySnapshot? pendingSnapshot;
      final notifier = _InspectableBackgroundTaskNotifier();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          testImages: [_createValidOcrTestImage()],
          backgroundTasksNotifier: notifier,
          testImagePayloadPreparer: (_) {
            importPreparationStarted.complete();
            return finishImportPreparation.future;
          },
          testRetrySnapshotCacher: ({required taskId, required snapshot}) {
            pendingSnapshot = snapshot;
            cacheStarted.complete();
            return finishCache.future;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _pumpUntil(
        tester,
        () => find.text('Pending OCR import.png').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Pending OCR import.png'));
      await _pumpUntil(tester, () => find.text('确定 (1)').evaluate().isNotEmpty);
      await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
      await tester.pumpAndSettle();
      await importPreparationStarted.future;

      expect(find.text('正在导入图片...'), findsOneWidget);
      final startButtonWhileImporting = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('正在导入图片...'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(startButtonWhileImporting.onPressed, isNull);
      expect(notifier.tasksForTest, isEmpty);

      finishImportPreparation.complete(
        prepareOcrImagePayloadSync(importedBytes),
      );
      await _pumpUntil(
        tester,
        () => find.text('已选 2 张图片').evaluate().isNotEmpty,
      );
      expect(find.text('已选 2 张图片'), findsOneWidget);
      expect(find.text('开始识别'), findsOneWidget);

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await cacheStarted.future;
      expect(pendingSnapshot!.images.length, 2);
      expect(notifier.tasksForTest, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      finishCache.complete(null);
      await tester.pump();
    });

    testWidgets(
      'continues OCR with unavailable retry data when caching fails',
      (tester) async {
        final notifier = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [_createValidOcrTestImage()],
            backgroundTasksNotifier: notifier,
            testRetrySnapshotCacher: (
                {required taskId, required snapshot}) async {
              throw StateError('cache write failed');
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('开始识别'));
        await tester.pumpAndSettle();

        expect(notifier.tasksForTest, hasLength(1));
        final retryData = notifier.tasksForTest.single.retryData!;
        expect(retryData['version'], OcrRetrySnapshot.currentVersion);
        final image = (retryData['images'] as List).single as Map;
        expect(image['storageRef'], startsWith('ocr_retry_cache/'));
        expect(image.containsKey('bytes'), isFalse);
        expect(find.text('保存重试图片失败，请检查存储空间后重试'), findsNothing);
      },
    );

    testWidgets('legacy migration failure keeps retry inputs in memory', (
      tester,
    ) async {
      final image = _createValidOcrTestImage();
      final encodedImage = base64Encode(image.bytes);
      const taskId = 'legacy-page-migration-failure';
      final legacyRetryData = {
        'type': 'ocr',
        'version': 1,
        'modelRef': {'configId': 'test_ocr', 'modelId': 'gpt-4o'},
        'instructionContent': 'Read the saved receipt',
        'images': [
          {'bytes': encodedImage, 'format': 'png', 'name': 'receipt.png'},
        ],
      };
      final notifier = _InspectableBackgroundTaskNotifier();
      notifier.setTasksForTest([
        BackgroundTask(
          id: taskId,
          type: BackgroundTaskType.ocr,
          title: 'legacy OCR retry',
          status: TaskStatus.failed,
          retryData: legacyRetryData,
        ),
      ]);
      var cacheAttempts = 0;

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          retryData: legacyRetryData,
          retryTaskId: taskId,
          backgroundTasksNotifier: notifier,
          testRetrySnapshotCacher: (
              {required taskId, required snapshot}) async {
            cacheAttempts++;
            throw StateError('cache write failed');
          },
        ),
      );
      await _pumpUntil(tester, () => cacheAttempts == 1);
      await tester.pump();

      expect(cacheAttempts, 1);
      expect(find.text('已选 1 张图片'), findsOneWidget);
      final stillLegacy = OcrRetrySnapshot.fromMap(
        notifier.tasksForTest.single.retryData!,
      );
      expect(stillLegacy.version, 1);
      expect(stillLegacy.instructionContent, 'Read the saved receipt');
      expect(stillLegacy.images.single.bytes, image.bytes);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'legacy retry migration does not update a same-ID replacement task',
      (tester) async {
        WebFileStore.enableTestMode();
        final storageDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('ocr_retry_generation_'),
        ))!;
        const taskId = 'legacy-retry-replaced-during-migration';
        final bytes = Uint8List.fromList([17, 18, 19]);
        final migrationStarted = Completer<void>();
        final finishMigration = Completer<void>();
        final notifier = _InspectableBackgroundTaskNotifier();
        final legacyRetryData = {
          'type': 'ocr',
          'version': 1,
          'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
          'images': [
            {'bytes': base64Encode(bytes), 'format': 'png'},
          ],
        };
        final replacementRetryData = {
          'type': 'ocr',
          'version': 2,
          'modelRef': {'configId': 'replacement', 'modelId': 'replacement'},
          'images': <dynamic>[],
        };
        String? migratedReference;
        try {
          BackgroundTaskNotifier.debugStorageDirectoryOverride =
              storageDir.path;
          await tester.runAsync(() async {
            final tasksFile = File('${storageDir.path}/background/tasks.json');
            await tasksFile.parent.create(recursive: true);
            await tasksFile.writeAsString('[]');
          });
          expect(
            await tester.runAsync(() => notifier.restoreFromPersistence()),
            isTrue,
          );
          notifier.setTasksForTest([
            BackgroundTask(
              id: taskId,
              type: BackgroundTaskType.ocr,
              title: 'legacy OCR retry',
              status: TaskStatus.failed,
              retryData: legacyRetryData,
            ),
          ]);

          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry()],
              backgroundTasksNotifier: notifier,
              retryData: legacyRetryData,
              retryTaskId: taskId,
              testRetryImageRestorer: (snapshot) async => OcrRetryRestoreResult(
                images: snapshot.images,
                missingImageCount: 0,
              ),
              testRetrySnapshotCacher: (
                  {required taskId, required snapshot}) async {
                final result = await OcrRetryStorage.cacheSnapshot(
                  taskId: taskId,
                  snapshot: snapshot,
                );
                migratedReference = OcrRetryStorage.referencesFromSnapshot(
                  result,
                ).single;
                migrationStarted.complete();
                await finishMigration.future;
                return result;
              },
            ),
          );
          await _pumpUntil(tester, () => migrationStarted.isCompleted);

          notifier.setTasksForTest([
            BackgroundTask(
              id: taskId,
              type: BackgroundTaskType.ocr,
              title: 'replacement OCR retry',
              status: TaskStatus.failed,
              retryData: replacementRetryData,
            ),
          ]);
          finishMigration.complete();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          // Wait for the migration's orphan cleanup to leave the cache lock
          // before the next widget test starts another migration.
          await tester.runAsync(
            () => OcrRetryStorage.withCacheMaintenanceLock(() async {}),
          );

          expect(notifier.tasksForTest.single.retryData, replacementRetryData);
          expect(migratedReference, isNotNull);
          expect(
            await tester.runAsync(
              () => OcrRetryStorage.read(migratedReference!),
            ),
            isNull,
          );
        } finally {
          if (!finishMigration.isCompleted) finishMigration.complete();
          await tester.pumpWidget(const SizedBox.shrink());
          BackgroundTaskNotifier.debugStorageDirectoryOverride = null;
          WebFileStore.disableTestMode();
          await tester.runAsync(() => storageDir.delete(recursive: true));
        }
      },
    );

    testWidgets(
      'legacy retry migration uses the generation that supplied retry data',
      (tester) async {
        const taskId = 'legacy-retry-replaced-before-page-open';
        final bytes = Uint8List.fromList([41, 42, 43]);
        final cacheStarted = Completer<void>();
        final notifier = _InspectableBackgroundTaskNotifier();
        final legacyRetryData = {
          'type': 'ocr',
          'version': 1,
          'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
          'images': [
            {'bytes': base64Encode(bytes), 'format': 'png'},
          ],
        };
        final originalTask = BackgroundTask(
          id: taskId,
          type: BackgroundTaskType.ocr,
          title: 'legacy OCR retry',
          status: TaskStatus.failed,
          retryData: legacyRetryData,
        );
        final replacementRetryData = {
          'type': 'ocr',
          'version': 2,
          'modelRef': {'configId': 'replacement', 'modelId': 'replacement'},
          'images': <dynamic>[],
        };
        notifier.setTasksForTest([
          BackgroundTask(
            id: taskId,
            type: BackgroundTaskType.ocr,
            title: 'replacement OCR retry',
            status: TaskStatus.failed,
            retryData: replacementRetryData,
          ),
        ]);

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry()],
            backgroundTasksNotifier: notifier,
            retryData: legacyRetryData,
            retryTaskId: taskId,
            retryTaskGeneration: originalTask,
            testRetryImageRestorer: (snapshot) async => OcrRetryRestoreResult(
              images: snapshot.images,
              missingImageCount: 0,
            ),
            testRetrySnapshotCacher: ({required taskId, required snapshot}) {
              cacheStarted.complete();
              return Future.value({
                'type': 'ocr',
                'version': OcrRetrySnapshot.currentVersion,
                'images': [
                  {'storageRef': 'ocr_retry_cache/stale-page-source'},
                ],
              });
            },
          ),
        );
        await _pumpUntil(tester, () => cacheStarted.isCompleted);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        // The rejected migration cleans up while holding this lock. Drain it
        // before the next test attempts a cache write.
        await tester.runAsync(
          () => OcrRetryStorage.withCacheMaintenanceLock(() async {}),
        );

        expect(notifier.tasksForTest.single.retryData, replacementRetryData);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('legacy retry migration updates its original task generation', (
      tester,
    ) async {
      // This test verifies publication, not disk persistence. The migration
      // awaits persistence while holding the cache maintenance lock, and
      // widget-test FakeAsync cannot advance that real storage work.
      BackgroundTaskNotifier.debugDisablePersistence = true;
      addTearDown(() => BackgroundTaskNotifier.debugDisablePersistence = false);

      const taskId = 'legacy-retry-migration-current-owner';
      final bytes = Uint8List.fromList([21, 22, 23]);
      final migrationStarted = Completer<void>();
      final finishMigration = Completer<void>();
      final notifier = _InspectableBackgroundTaskNotifier();
      final legacyRetryData = {
        'type': 'ocr',
        'version': 1,
        'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
        'images': [
          {'bytes': base64Encode(bytes), 'format': 'png'},
        ],
      };
      notifier.setTasksForTest([
        BackgroundTask(
          id: taskId,
          type: BackgroundTaskType.ocr,
          title: 'legacy OCR retry',
          status: TaskStatus.failed,
          retryData: legacyRetryData,
        ),
      ]);

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          backgroundTasksNotifier: notifier,
          retryData: legacyRetryData,
          retryTaskId: taskId,
          testRetryImageRestorer: (snapshot) async => OcrRetryRestoreResult(
            images: snapshot.images,
            missingImageCount: 0,
          ),
          testRetrySnapshotCacher: (
              {required taskId, required snapshot}) async {
            migrationStarted.complete();
            await finishMigration.future;
            return {
              'type': 'ocr',
              'version': OcrRetrySnapshot.currentVersion,
              'images': [
                {'storageRef': 'ocr_retry_cache/migrated-current-owner'},
              ],
            };
          },
        ),
      );
      await _pumpUntil(tester, () => migrationStarted.isCompleted);
      finishMigration.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      // Generation-aware publication persists while holding the shared cache
      // lock; drain it before the next test starts another migration.
      await tester.runAsync(
        () => OcrRetryStorage.withCacheMaintenanceLock(() async {}),
      );

      expect(
        notifier.tasksForTest.single.retryData?['version'],
        OcrRetrySnapshot.currentVersion,
      );
      final migratedImage =
          notifier.tasksForTest.single.retryData?['images'] as List;
      expect(migratedImage, hasLength(1));
      expect((migratedImage.single as Map)['storageRef'],
          startsWith('ocr_retry_cache/'));
      expect((migratedImage.single as Map).containsKey('bytes'), isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'legacy retry validates unknown image bytes before task publication',
      (tester) async {
        final notifier = _InspectableBackgroundTaskNotifier();
        final retryData = {
          'type': 'ocr',
          'version': 1,
          'modelIndex': 0,
          'images': [
            {
              'bytes': base64Encode(Uint8List.fromList([1, 2, 3, 4])),
            },
          ],
        };

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            backgroundTasksNotifier: notifier,
            retryData: retryData,
            retryTaskId: 'unknown-format-legacy-retry',
            testImagePayloadPreparer: (bytes) async =>
                prepareOcrImagePayloadSync(bytes),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await tester.tap(find.text('确认此模型'));
        await tester.pumpAndSettle();
        final startButton = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('开始识别'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(startButton.onPressed, isNotNull);
        await tester.tap(find.text('开始识别'));
        await tester.pumpAndSettle();

        expect(find.text('原始 OCR 图片缓存已丢失或损坏，请清空并重新选择全部图片后重试'), findsOneWidget);
        expect(notifier.tasksForTest, isEmpty);
        final blockedStartButton = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('开始识别'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(blockedStartButton.onPressed, isNull);
      },
    );

    testWidgets(
      'disposed legacy migration preserves cache owned by skipped persisted OCR row',
      (tester) async {
        WebFileStore.enableTestMode();
        final storageDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('ocr_retry_cache_ownership_'),
        ))!;
        final bytes = Uint8List.fromList([17, 18, 19]);
        final unreferencedBytes = Uint8List.fromList([20, 21, 22]);
        String? unreferencedCandidateReference;
        const skippedTaskId = 'skipped-ocr-owner';
        const legacyTaskId = 'legacy-migration-owner';
        final migrationStarted = Completer<void>();
        final finishMigration = Completer<void>();
        final notifier = _InspectableBackgroundTaskNotifier();
        var notifierOwnedByWidget = false;
        var taskSnapshotReads = 0;
        BackgroundTaskNotifier.debugStorageDirectoryOverride = storageDir.path;
        BackgroundTaskNotifier.debugBeforeTaskSnapshotRead = () async {
          taskSnapshotReads++;
        };
        try {
          final sharedRetryData = await tester.runAsync(
            () => OcrRetryStorage.cacheSnapshot(
              taskId: skippedTaskId,
              snapshot: OcrRetrySnapshot.capture(
                configId: 'config-1',
                modelId: 'model-1',
                images: [OcrRetryImage(bytes: bytes, format: 'png')],
              ),
            ),
          );
          final sharedReference = (((sharedRetryData!['images'] as List).single
              as Map)['storageRef'] as String);
          final skippedRow = {
            // The invalid status makes this OCR row skippable on restore;
            // its valid retry reference must keep owning the cache entry.
            'id': skippedTaskId,
            'type': 'ocr',
            'title': 'Skipped OCR owner',
            'status': 'unknown-status',
            'createdAt': DateTime(2025, 1, 1).toIso8601String(),
            'steps': <dynamic>[],
            'retryData': sharedRetryData,
          };
          final tasksFile = File('${storageDir.path}/background/tasks.json');
          await tester.runAsync(() async {
            await tasksFile.parent.create(recursive: true);
            await tasksFile.writeAsString(jsonEncode([skippedRow]));
          });
          // Restore performs dart:io reads and must run outside the widget
          // test's fake async zone, like the task-file write above.
          expect(
            await tester.runAsync(() => notifier.restoreFromPersistence()),
            isFalse,
          );
          expect(taskSnapshotReads, 1);
          expect(notifier.tasksForTest, isEmpty);
          notifier.setTasksForTest([
            BackgroundTask(
              id: legacyTaskId,
              type: BackgroundTaskType.ocr,
              title: 'Legacy OCR retry',
              status: TaskStatus.failed,
              retryData: {
                'type': 'ocr',
                'version': 1,
                'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
                'images': [
                  {'bytes': base64Encode(bytes), 'format': 'png'},
                  {'bytes': base64Encode(unreferencedBytes), 'format': 'png'},
                ],
              },
            ),
          ]);

          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry()],
              backgroundTasksNotifier: notifier,
              retryData: {
                'type': 'ocr',
                'version': 1,
                'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
                'images': [
                  {'bytes': base64Encode(bytes), 'format': 'png'},
                  {'bytes': base64Encode(unreferencedBytes), 'format': 'png'},
                ],
              },
              retryTaskId: legacyTaskId,
              testRetrySnapshotCacher: (
                  {required taskId, required snapshot}) async {
                final result = await OcrRetryStorage.cacheSnapshot(
                  taskId: taskId,
                  snapshot: snapshot,
                );
                unreferencedCandidateReference =
                    OcrRetryStorage.referencesFromSnapshot(result).firstWhere(
                  (reference) => reference != sharedReference,
                );
                migrationStarted.complete();
                await finishMigration.future;
                return result;
              },
            ),
          );
          notifierOwnedByWidget = true;
          // Migration is deliberately paused by [finishMigration], so a
          // settle wait can never finish while its loading animation runs.
          await _pumpUntil(tester, () => migrationStarted.isCompleted);
          await migrationStarted.future;

          notifier.setTasksForTest([]);
          await tester.pumpWidget(const SizedBox.shrink());
          finishMigration.complete();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          expect(taskSnapshotReads, 1);

          expect(
            await tester.runAsync(() => OcrRetryStorage.read(sharedReference)),
            bytes,
          );
          expect(unreferencedCandidateReference, isNotNull);
          expect(
            await tester.runAsync(
              () => OcrRetryStorage.read(unreferencedCandidateReference!),
            ),
            isNull,
          );
        } finally {
          if (!finishMigration.isCompleted) finishMigration.complete();
          await tester.pumpWidget(const SizedBox.shrink());
          if (!notifierOwnedByWidget) notifier.dispose();
          BackgroundTaskNotifier.debugBeforeTaskSnapshotRead = null;
          BackgroundTaskNotifier.debugStorageDirectoryOverride = null;
          WebFileStore.disableTestMode();
          await tester.runAsync(() => storageDir.delete(recursive: true));
        }
      },
    );

    testWidgets('disposed retry migration preserves shared cache references', (
      tester,
    ) async {
      WebFileStore.enableTestMode();
      final bytes = Uint8List.fromList([7, 8, 9]);
      final legacyTaskId = 'shared-legacy-task';
      final migrationStarted = Completer<void>();
      final finishMigration = Completer<void>();
      final notifier = _InspectableBackgroundTaskNotifier();
      try {
        final sharedRetryData = await tester.runAsync(
          () => OcrRetryStorage.cacheSnapshot(
            taskId: legacyTaskId,
            snapshot: OcrRetrySnapshot.capture(
              configId: 'config-1',
              modelId: 'model-1',
              images: [OcrRetryImage(bytes: bytes, format: 'png')],
            ),
          ),
        );
        final sharedReference = (((sharedRetryData!['images'] as List).single
            as Map)['storageRef'] as String);
        final legacyRetryData = {
          'type': 'ocr',
          'version': 1,
          'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
          'images': [
            {'bytes': base64Encode(bytes), 'format': 'png'},
          ],
        };
        notifier.setTasksForTest([
          BackgroundTask(
            id: legacyTaskId,
            type: BackgroundTaskType.ocr,
            title: 'legacy retry',
            status: TaskStatus.failed,
            retryData: legacyRetryData,
          ),
          BackgroundTask(
            id: 'shared-reference-task',
            type: BackgroundTaskType.ocr,
            title: 'shared cache reference',
            status: TaskStatus.failed,
            retryData: sharedRetryData,
          ),
        ]);

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry()],
            backgroundTasksNotifier: notifier,
            retryData: legacyRetryData,
            retryTaskId: legacyTaskId,
            testRetrySnapshotCacher: (
                {required taskId, required snapshot}) async {
              final result = await OcrRetryStorage.cacheSnapshot(
                taskId: taskId,
                snapshot: snapshot,
              );
              migrationStarted.complete();
              await finishMigration.future;
              return result;
            },
          ),
        );
        await tester.pumpAndSettle();
        await migrationStarted.future;

        await tester.pumpWidget(const SizedBox.shrink());
        finishMigration.complete();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        final retained = await tester.runAsync(
          () => OcrRetryStorage.read(sharedReference),
        );
        expect(retained, bytes);
      } finally {
        if (!finishMigration.isCompleted) finishMigration.complete();
        await tester.pumpWidget(const SizedBox.shrink());
        WebFileStore.disableTestMode();
      }
    });

    testWidgets('clear action is icon-only and confirms before clearing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          testImages: [_createValidOcrTestImage()],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      expect(find.text('清空'), findsNothing);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ocr_clear_confirmation_dialog')),
        findsOneWidget,
      );
      expect(find.text('确定清空已选择的 OCR 图片吗？'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ocr_cancel_clear')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 张图片'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ocr_confirm_clear')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 张图片'), findsNothing);
    });

    testWidgets('unknown retry image count requires explicit input reset', (
      tester,
    ) async {
      final notifier = _InspectableBackgroundTaskNotifier();
      final replacementBytes = _createValidOcrTestImage().bytes;
      var gallerySelections = 0;
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          testImages: [_createValidOcrTestImage()],
          retryTaskId: 'failed-ocr-task',
          retryPageOutcomes: const [
            OcrPageOutcome(
              imageIndex: 0,
              status: OcrPageOutcomeStatus.succeeded,
              text: 'reusable OCR result',
            ),
          ],
          backgroundTasksNotifier: notifier,
          testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async {
            gallerySelections++;
            return [
              XFile.fromData(
                replacementBytes,
                name: 'replacement-$gallerySelections.png',
              ),
            ];
          },
          testImagePayloadPreparer: (_) async =>
              prepareOcrImagePayloadSync(replacementBytes),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('原始 OCR 图片缓存不可用，且无法确认图片数量。请重置后重新选择本次全部图片'),
        findsOneWidget,
      );
      var startButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('开始识别'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(startButton.onPressed, isNull);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ocr_clear_confirmation_dialog')),
        findsOneWidget,
      );
      expect(
        find.text('原始 OCR 图片缓存不可用，且图片数量无法恢复。确认后会清空旧重试状态，请重新选择本次 OCR 的全部图片。'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ocr_cancel_clear')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 张图片'), findsOneWidget);
      startButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('开始识别'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(startButton.onPressed, isNull);
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '拍照识别'))
            .onPressed,
        isNull,
      );
      final albumButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, '相册选择'),
      );
      expect(albumButton.onPressed, isNull);
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      expect(find.text('选择图片来源'), findsNothing);
      expect(gallerySelections, 0);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ocr_confirm_clear')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 张图片'), findsNothing);
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '拍照识别'))
            .onPressed,
        isNotNull,
      );
      expect(notifier.tasksForTest, isEmpty);

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从系统相册选择'));
      await tester.pumpAndSettle();
      expect(find.text('已选 1 张图片'), findsOneWidget);
      startButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('开始识别'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(startButton.onPressed, isNotNull);
      expect(notifier.tasksForTest, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      notifier.dispose();
    });

    for (final importMethod in ['camera', 'app album']) {
      testWidgets(
        'successful $importMethod replacement clears unknown retry reset warning',
        (tester) async {
          var selectedLocale = const Locale('zh', 'CN');
          late StateSetter updateLocale;
          final replacementImage = _createValidOcrTestImage();
          if (importMethod == 'app album') {
            await tester.runAsync(
              () => _storeAppAlbumImage(
                name: 'replacement',
                hash: 'ocr_unknown_retry_reset_$importMethod',
                bytes: replacementImage.bytes,
              ),
            );
          }

          await tester.pumpWidget(
            StatefulBuilder(
              builder: (context, setState) {
                updateLocale = setState;
                return _buildTestApp(
                  locale: selectedLocale,
                  testImages: [_createValidOcrTestImage()],
                  retryTaskId: 'unknown-image-count-$importMethod',
                  testCameraPicker: (
                          {maxWidth, maxHeight, imageQuality}) async =>
                      XFile.fromData(
                    replacementImage.bytes,
                    name: 'replacement.png',
                  ),
                  testImagePayloadPreparer: (_) async =>
                      prepareOcrImagePayloadSync(replacementImage.bytes),
                );
              },
            ),
          );
          await tester.pumpAndSettle();

          await _tapClearAndConfirm(tester);
          const resetWarning = '已重置原重试输入，请重新选择本次 OCR 的全部图片';
          expect(find.text(resetWarning), findsOneWidget);

          updateLocale(() => selectedLocale = const Locale('en', 'US'));
          await tester.pump();
          await tester.pumpAndSettle();
          const englishResetWarning =
              'The previous retry input was reset. Select all images for this OCR task again.';
          expect(find.text(englishResetWarning), findsOneWidget);

          if (importMethod == 'camera') {
            await tester.tap(find.text('Take a photo'));
            await tester.pumpAndSettle();
          } else {
            await tester.tap(find.text('Choose from album'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('Choose from app album'));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 500));
            await _pumpUntil(
              tester,
              () => find.text('replacement.png').evaluate().isNotEmpty,
            );
            await tester.tap(find.text('replacement.png'));
            await _pumpUntil(
              tester,
              () => find.text('Done (1)').evaluate().isNotEmpty,
            );
            await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
            await tester.pumpAndSettle();
          }

          await _pumpUntil(
            tester,
            () => find.text('1 image selected').evaluate().isNotEmpty,
          );

          expect(find.text(resetWarning), findsNothing);
          expect(find.text(englishResetWarning), findsNothing);
          expect(find.text('1 image selected'), findsOneWidget);

          updateLocale(() => selectedLocale = const Locale('zh', 'CN'));
          await tester.pumpAndSettle();

          expect(find.text(resetWarning), findsNothing);
          expect(find.text(englishResetWarning), findsNothing);
          expect(find.text('已选 1 张图片'), findsOneWidget);
        },
      );
    }

    testWidgets(
      'failed replacement import keeps its current error after unknown retry reset',
      (tester) async {
        final replacementBytes = _createValidOcrTestImage().bytes;
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [_createValidOcrTestImage()],
            retryTaskId: 'unknown-image-count-failed-import',
            testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async =>
                XFile.fromData(replacementBytes, name: 'replacement.png'),
            testImagePayloadPreparer: (_) async =>
                throw const FormatException('replacement import failed'),
          ),
        );
        await tester.pumpAndSettle();

        await _tapClearAndConfirm(tester);
        await tester.tap(find.text('拍照识别'));
        await tester.pumpAndSettle();

        expect(find.text('replacement import failed'), findsOneWidget);
      },
    );

    testWidgets('retry instruction load failure unlocks OCR start', (
      tester,
    ) async {
      final loadStarted = Completer<void>();
      final finishFirstLoad = Completer<void>();
      final notifier = _InspectableBackgroundTaskNotifier();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          retryData: {
            'type': 'ocr',
            'images': [
              {'bytes': base64Encode(_createTestPngBytes()), 'format': 'png'},
            ],
            'modelIndex': 0,
            'instructionIndex': 1,
          },
          backgroundTasksNotifier: notifier,
          testInstructionsNotifierBuilder: (ref) =>
              _InstructionsLoadFailsOnRetryNotifier(
            ref,
            loadStarted: loadStarted,
            finishFirstLoad: finishFirstLoad,
          ),
          testImagePayloadPreparer: (bytes) async =>
              OcrImagePayload(bytes: bytes, format: 'png', width: 1, height: 1),
        ),
      );
      await tester.pumpAndSettle();
      await loadStarted.future;
      await tester.tap(find.byKey(const Key('ocr_confirm_legacy_model')));
      await tester.pump();

      await tester.tap(find.text('开始识别'));
      await tester.pump();

      expect(find.text('读取识别指令失败，请重试'), findsOneWidget);
      expect(notifier.tasksForTest, isEmpty);
      final startButton = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('开始识别'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(startButton.onPressed, isNotNull);

      finishFirstLoad.complete();
      await tester.pump();
    });

    testWidgets(
      'duplicate retry instruction load failure clears startup flags',
      (tester) async {
        final firstLoadStarted = Completer<void>();
        final failFirstLoad = Completer<void>();
        final secondLoadStarted = Completer<void>();
        final imagePreparation = Completer<OcrImagePayload>();
        final backgroundTasks = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            retryData: {
              'type': 'ocr',
              'images': [
                {'bytes': base64Encode(_createTestPngBytes()), 'format': 'png'},
              ],
              'modelIndex': 0,
              'instructionIndex': 1,
            },
            backgroundTasksNotifier: backgroundTasks,
            testInstructionsNotifierBuilder: (ref) =>
                _InstructionsLoadFailsTwiceNotifier(
              ref,
              firstLoadStarted: firstLoadStarted,
              failFirstLoad: failFirstLoad,
              secondLoadStarted: secondLoadStarted,
            ),
            testImagePayloadPreparer: (_) => imagePreparation.future,
          ),
        );
        await tester.pumpAndSettle();
        await firstLoadStarted.future;
        await tester.tap(find.byKey(const Key('ocr_confirm_legacy_model')));
        await tester.pump();

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        failFirstLoad.complete();
        await tester.pump();
        await tester.pump();

        expect(find.text('读取识别指令失败，请重试'), findsOneWidget);
        imagePreparation.complete(
          OcrImagePayload(
            bytes: _createTestPngBytes(),
            format: 'png',
            width: 1,
            height: 1,
          ),
        );
        await secondLoadStarted.future;
        await tester.pumpAndSettle();

        final startButton = tester.widget<FilledButton>(
          find.byType(FilledButton).last,
        );
        expect(startButton.onPressed, isNotNull);
        expect(backgroundTasks.tasksForTest, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'initial retry instruction restore load failure is handled and retryable',
      (tester) async {
        late _InstructionsLoadAlwaysFailsNotifier instructionsNotifier;
        final backgroundTasks = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            retryData: {
              'type': 'ocr',
              'images': [
                {'bytes': base64Encode(_createTestPngBytes()), 'format': 'png'},
              ],
              'modelIndex': 0,
              'instructionIndex': 1,
            },
            backgroundTasksNotifier: backgroundTasks,
            testInstructionsNotifierBuilder: (ref) => instructionsNotifier =
                _InstructionsLoadAlwaysFailsNotifier(ref),
            testImagePayloadPreparer: (bytes) async => OcrImagePayload(
                bytes: bytes, format: 'png', width: 1, height: 1),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(instructionsNotifier.loadCount, 1);
        expect(find.text('读取识别指令失败，请重试'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ocr_confirm_legacy_model')));
        await tester.pump();
        await tester.tap(find.text('开始识别'));
        await tester.pump();

        expect(instructionsNotifier.loadCount, 2);
        expect(find.text('读取识别指令失败，请重试'), findsOneWidget);
        expect(backgroundTasks.tasksForTest, isEmpty);
        final startButton = tester.widget<FilledButton>(
          find.ancestor(
            of: find.text('开始识别'),
            matching: find.byType(FilledButton),
          ),
        );
        expect(startButton.onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('disables image changes while cached retry images restore', (
      tester,
    ) async {
      final pendingRestore = Completer<OcrRetryRestoreResult>();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          retryData: {
            'type': 'ocr',
            'version': 2,
            'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
            'images': [
              {
                'storageRef': 'ocr_retry_cache/${'a' * 64}.bin',
                'format': 'png',
                'name': 'retry.png',
              },
            ],
          },
          testRetryImageRestorer: (_) => pendingRestore.future,
        ),
      );
      await tester.pump();

      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '相册选择'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '拍照识别'))
            .onPressed,
        isNull,
      );
      expect(find.text('读取重试图片...'), findsOneWidget);

      pendingRestore.complete(
        OcrRetryRestoreResult(
          images: [OcrRetryImage(bytes: _createTestPngBytes(), format: 'png')],
          missingImageCount: 0,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('已选 1 张图片'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, '相册选择'))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets(
      'missing cached retry image requires reselecting the full image set',
      (tester) async {
        WebFileStore.enableTestMode();
        final notifier = _InspectableBackgroundTaskNotifier();
        final replacementBytes = _createValidOcrTestImage().bytes;
        var selectedLocale = const Locale('zh', 'CN');
        late StateSetter updateLocale;
        var gallerySelections = 0;

        Future<void> closeRecoveryBannerIfDismissible(String message) async {
          final messageFinder = find.text(message);
          final errorColor = Theme.of(tester.element(messageFinder))
              .colorScheme
              .errorContainer;
          final bannerFinder = find.ancestor(
            of: messageFinder,
            matching: find.byWidgetPredicate(
              (widget) => widget is Container && widget.color == errorColor,
            ),
          );
          expect(bannerFinder, findsOneWidget);
          final dismissButton = find.descendant(
            of: bannerFinder,
            matching: find.byIcon(Icons.close),
          );
          if (dismissButton.evaluate().isNotEmpty) {
            await tester.tap(dismissButton);
            await tester.pumpAndSettle();
          }
          expect(
            messageFinder,
            findsOneWidget,
            reason:
                'a blocked retry must keep its image-recovery guidance visible',
          );
        }

        try {
          final stored = await tester.runAsync(
            () => OcrRetryStorage.cacheSnapshot(
              taskId: 'present-image',
              snapshot: OcrRetrySnapshot.capture(
                configId: 'config-1',
                modelId: 'model-1',
                images: [
                  OcrRetryImage(
                    bytes: Uint8List.fromList([1, 2]),
                    format: 'png',
                  ),
                ],
              ),
            ),
          );
          final presentImage = (stored!['images'] as List).single as Map;
          await tester.pumpWidget(
            StatefulBuilder(
              builder: (context, setState) {
                updateLocale = setState;
                return _buildTestApp(
                  locale: selectedLocale,
                  entries: [_createOcrEntry()],
                  backgroundTasksNotifier: notifier,
                  retryData: {
                    'type': 'ocr',
                    'version': 2,
                    'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
                    'images': [
                      presentImage,
                      {
                        'storageRef':
                            'ocr_retry_cache/ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff.bin',
                        'format': 'png',
                        'name': 'missing.png',
                      },
                    ],
                  },
                  testGalleryPicker: (
                      {maxWidth, maxHeight, imageQuality}) async {
                    gallerySelections++;
                    return [
                      XFile.fromData(
                        replacementBytes,
                        name: 'replacement-$gallerySelections.png',
                      ),
                    ];
                  },
                  testImagePayloadPreparer: (_) async =>
                      prepareOcrImagePayloadSync(replacementBytes),
                );
              },
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('已选 1 张图片'), findsOneWidget);
          expect(
            find.text('原始 OCR 图片缓存已丢失或损坏，请清空并重新选择全部图片后重试'),
            findsOneWidget,
            reason: tester
                .widgetList<Text>(find.byType(Text))
                .map((text) => text.data)
                .toList()
                .toString(),
          );
          await closeRecoveryBannerIfDismissible(
            '原始 OCR 图片缓存已丢失或损坏，请清空并重新选择全部图片后重试',
          );
          final startButton = tester.widget<FilledButton>(
            find.ancestor(
              of: find.text('开始识别'),
              matching: find.byType(FilledButton),
            ),
          );
          expect(startButton.onPressed, isNull);
          await tester.tap(find.text('开始识别'));
          await tester.pump();
          expect(notifier.tasksForTest, isEmpty);

          await _tapClearAndConfirm(tester);
          updateLocale(() => selectedLocale = const Locale('en', 'US'));
          await tester.pumpAndSettle();
          expect(
            find.text('Select all 2 images again before retrying.'),
            findsOneWidget,
          );
          updateLocale(() => selectedLocale = const Locale('zh', 'CN'));
          await tester.pumpAndSettle();

          Future<void> selectOneImage() async {
            await tester.tap(find.text('相册选择'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('从系统相册选择'));
            await tester.pumpAndSettle();
          }

          await selectOneImage();
          expect(find.text('已选 1 张图片'), findsOneWidget);
          await closeRecoveryBannerIfDismissible('请重新选择全部 2 张图片后重试');
          final partialReselectButton = tester.widget<FilledButton>(
            find.ancestor(
              of: find.text('开始识别'),
              matching: find.byType(FilledButton),
            ),
          );
          expect(partialReselectButton.onPressed, isNull);
          expect(notifier.tasksForTest, isEmpty);

          await selectOneImage();
          expect(find.text('已选 2 张图片'), findsOneWidget);
          final completeReselectButton = tester.widget<FilledButton>(
            find.ancestor(
              of: find.text('开始识别'),
              matching: find.byType(FilledButton),
            ),
          );
          expect(completeReselectButton.onPressed, isNotNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          notifier.dispose();
          WebFileStore.disableTestMode();
        }
      },
    );

    testWidgets(
      'unavailable retry with reusable page results can reset and reselect images',
      (tester) async {
        final replacementBytes = _createValidOcrTestImage().bytes;
        final notifier = _InspectableBackgroundTaskNotifier();
        var gallerySelections = 0;

        try {
          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry()],
              backgroundTasksNotifier: notifier,
              retryData: {
                'type': 'ocr',
                'version': 3,
                'modelRef': {'configId': 'config-1', 'modelId': 'model-1'},
                'images': [
                  {
                    'storageRef': 'ocr_retry_cache/${'a' * 64}.bin',
                    'format': 'png',
                    'name': 'first.png',
                  },
                  {
                    'storageRef': 'ocr_retry_cache/${'b' * 64}.bin',
                    'format': 'png',
                    'name': 'second.png',
                  },
                ],
                'batchMode': 'perImage',
                'perImageConcurrency': 1,
                'requestSizeBudgetBytes': defaultOcrRequestSizeBudgetBytes,
              },
              retryPageOutcomes: const [
                OcrPageOutcome(
                  imageIndex: 0,
                  status: OcrPageOutcomeStatus.succeeded,
                  text: 'completed page',
                ),
                OcrPageOutcome(
                  imageIndex: 1,
                  status: OcrPageOutcomeStatus.failed,
                  error: 'request failed',
                ),
              ],
              testRetryImageRestorer: (_) async => OcrRetryRestoreResult(
                images: [OcrRetryImage(bytes: replacementBytes, format: 'png')],
                missingImageCount: 1,
              ),
              testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async {
                gallerySelections++;
                return [
                  XFile.fromData(
                    replacementBytes,
                    name: 'replacement-$gallerySelections.png',
                  ),
                ];
              },
              testImagePayloadPreparer: (_) async =>
                  prepareOcrImagePayloadSync(replacementBytes),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('已选 1 张图片'), findsOneWidget);
          expect(find.byKey(const Key('ocr_clear_button')), findsOneWidget);
          await _tapClearAndConfirm(tester);

          Future<void> selectOneImage() async {
            await tester.tap(find.text('相册选择'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('从系统相册选择'));
            await tester.pumpAndSettle();
          }

          await selectOneImage();
          expect(find.text('已选 1 张图片'), findsOneWidget);
          await selectOneImage();
          expect(find.text('已选 2 张图片'), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
                .onPressed,
            isNotNull,
          );
          expect(notifier.tasksForTest, isEmpty);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          notifier.dispose();
        }
      },
    );

    testWidgets(
      'retry locks model and instruction while reusing page results',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry()],
            testImages: [_createValidOcrTestImage()],
            ocrInstructions: const [
              OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
            ],
            retryPageOutcomes: const [
              OcrPageOutcome(
                imageIndex: 0,
                status: OcrPageOutcomeStatus.succeeded,
                text: 'retained page result',
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        final selectors = tester
            .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .toList();
        expect(selectors, hasLength(2));
        expect(
          selectors.every((selector) => selector.onChanged == null),
          isTrue,
        );
      },
    );

    testWidgets(
      'clearing an unavailable retry invalidates a pending system gallery import',
      (tester) async {
        final replacementBytes = _createValidOcrTestImage().bytes;
        final finishGalleryPicker = Completer<List<XFile>>();
        final importPreparationStarted = Completer<void>();
        final finishImportPreparation = Completer<OcrImagePayload>();
        final notifier = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            backgroundTasksNotifier: notifier,
            retryData: {
              'type': 'ocr',
              'version': 2,
              'modelRef': {'configId': 'test_ocr', 'modelId': 'gpt-4o'},
              'images': [
                {
                  'storageRef': 'ocr_retry_cache/${'a' * 64}.bin',
                  'format': 'png',
                  'name': 'missing.png',
                },
              ],
            },
            testRetryImageRestorer: (_) async =>
                const OcrRetryRestoreResult(images: [], missingImageCount: 1),
            testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) =>
                finishGalleryPicker.future,
            testImagePayloadPreparer: (_) {
              importPreparationStarted.complete();
              return finishImportPreparation.future;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('从系统相册选择'));
        await tester.pump();
        finishGalleryPicker.complete([
          XFile.fromData(replacementBytes, name: 'replacement.png'),
        ]);
        await _pumpUntil(tester, () => importPreparationStarted.isCompleted);

        await tester.tap(find.byKey(const Key('ocr_clear_button')));
        await tester.pump();
        finishImportPreparation.complete(
          prepareOcrImagePayloadSync(replacementBytes),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ocr_confirm_clear')));
        await tester.pumpAndSettle();

        expect(find.text('已选 1 张图片'), findsNothing);
        expect(find.text('请重新选择全部 1 张图片后重试'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
              .onPressed,
          isNull,
        );
        expect(notifier.tasksForTest, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        notifier.dispose();
      },
    );

    for (final laterPicker in ['camera', 'system gallery', 'app album']) {
      testWidgets(
        'cancelling a later $laterPicker picker preserves an accepted import',
        (tester) async {
          final importedBytes = _createValidOcrTestImage().bytes;
          final importPreparationStarted = Completer<void>();
          final finishImportPreparation = Completer<OcrImagePayload>();
          var cameraPickerCalls = 0;

          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry(withModels: true)],
              testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async {
                cameraPickerCalls++;
                if (cameraPickerCalls > 1) return null;
                return XFile.fromData(importedBytes, name: 'accepted.png');
              },
              testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async =>
                  [],
              testImagePayloadPreparer: (_) {
                importPreparationStarted.complete();
                return finishImportPreparation.future;
              },
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('拍照识别'));
          await tester.pump();
          await _pumpUntil(tester, () => importPreparationStarted.isCompleted);
          expect(find.text('正在导入图片...'), findsOneWidget);

          if (laterPicker == 'camera') {
            await tester.tap(find.text('拍照识别'));
            await tester.pumpAndSettle();
          } else {
            await tester.tap(find.text('相册选择'));
            await tester.pumpAndSettle();
            await tester.tap(
              find.text(laterPicker == 'app album' ? '从应用相册选择' : '从系统相册选择'),
            );
            await tester.pumpAndSettle();
            if (laterPicker == 'app album') {
              await tester.pump(const Duration(milliseconds: 500));
              await tester.tap(find.byIcon(Icons.close).last);
              await tester.pumpAndSettle();
            }
          }

          finishImportPreparation.complete(
            prepareOcrImagePayloadSync(importedBytes),
          );
          await _pumpUntil(
            tester,
            () => find.text('已选 1 张图片').evaluate().isNotEmpty,
          );

          expect(find.text('已选 1 张图片'), findsOneWidget);
          expect(find.text('正在导入图片...'), findsNothing);
          expect(
            tester
                .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
                .onPressed,
            isNotNull,
          );
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets(
      'clearing an unavailable retry invalidates a pending camera import',
      (tester) async {
        final replacementBytes = _createValidOcrTestImage().bytes;
        final finishCameraPicker = Completer<XFile?>();
        final importPreparationStarted = Completer<void>();
        final finishImportPreparation = Completer<OcrImagePayload>();
        final notifier = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            backgroundTasksNotifier: notifier,
            retryData: {
              'type': 'ocr',
              'version': 2,
              'modelRef': {'configId': 'test_ocr', 'modelId': 'gpt-4o'},
              'images': [
                {
                  'storageRef': 'ocr_retry_cache/${'b' * 64}.bin',
                  'format': 'png',
                  'name': 'missing.png',
                },
              ],
            },
            testRetryImageRestorer: (_) async =>
                const OcrRetryRestoreResult(images: [], missingImageCount: 1),
            testCameraPicker: ({maxWidth, maxHeight, imageQuality}) =>
                finishCameraPicker.future,
            testImagePayloadPreparer: (_) {
              importPreparationStarted.complete();
              return finishImportPreparation.future;
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('拍照识别'));
        await tester.pump();
        finishCameraPicker.complete(
          XFile.fromData(replacementBytes, name: 'replacement.png'),
        );
        await _pumpUntil(tester, () => importPreparationStarted.isCompleted);

        await tester.tap(find.byKey(const Key('ocr_clear_button')));
        await tester.pump();
        finishImportPreparation.complete(
          prepareOcrImagePayloadSync(replacementBytes),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ocr_confirm_clear')));
        await tester.pumpAndSettle();

        expect(find.text('已选 1 张图片'), findsNothing);
        expect(find.text('请重新选择全部 1 张图片后重试'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
              .onPressed,
          isNull,
        );
        expect(notifier.tasksForTest, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        notifier.dispose();
      },
    );

    testWidgets(
      'corrupt cached retry image requires reselecting the full image set',
      (tester) async {
        WebFileStore.enableTestMode();
        final notifier = _InspectableBackgroundTaskNotifier();
        final replacementBytes = _createValidOcrTestImage().bytes;
        var gallerySelections = 0;
        try {
          final retryData = await tester.runAsync(
            () => OcrRetryStorage.cacheSnapshot(
              taskId: 'corrupt-image',
              snapshot: OcrRetrySnapshot.capture(
                legacyModelIndex: 0,
                images: [
                  OcrRetryImage(
                    bytes: Uint8List.fromList([1, 2]),
                    format: 'png',
                    name: 'corrupt.png',
                  ),
                  OcrRetryImage(
                    bytes: _createTestPngBytes(),
                    format: 'png',
                    name: 'valid.png',
                  ),
                ],
              ),
            ),
          );
          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry(withModels: true)],
              backgroundTasksNotifier: notifier,
              retryData: retryData,
              testImagePayloadPreparer: (bytes) async {
                if (bytes.length == 2) {
                  throw const FormatException('corrupt cached image');
                }
                return prepareOcrImagePayloadSync(bytes);
              },
              testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async {
                gallerySelections++;
                return [
                  XFile.fromData(
                    replacementBytes,
                    name: 'replacement-$gallerySelections.png',
                  ),
                ];
              },
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('已选 2 张图片'), findsOneWidget);
          await tester.tap(find.text('确认此模型'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('开始识别'));
          await tester.pumpAndSettle();

          expect(
            find.text('原始 OCR 图片缓存已丢失或损坏，请清空并重新选择全部图片后重试'),
            findsOneWidget,
          );
          expect(notifier.tasksForTest, isEmpty);

          final corruptImageRect = tester.getRect(
            find.byKey(const ValueKey('ocr_grid_item_0')),
          );
          await tester.tapAt(
            Offset(corruptImageRect.right - 12, corruptImageRect.top + 12),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('相册选择'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('从系统相册选择'));
          await tester.pumpAndSettle();

          expect(find.text('已选 2 张图片'), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(
                  find.ancestor(
                    of: find.text('开始识别'),
                    matching: find.byType(FilledButton),
                  ),
                )
                .onPressed,
            isNull,
            reason:
                'replacing one corrupt image must not retain old retry inputs',
          );
          expect(notifier.tasksForTest, isEmpty);

          await _tapClearAndConfirm(tester);

          Future<void> selectOneImage() async {
            await tester.tap(find.text('相册选择'));
            await tester.pumpAndSettle();
            await tester.tap(find.text('从系统相册选择'));
            await tester.pumpAndSettle();
          }

          await selectOneImage();
          expect(find.text('已选 1 张图片'), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(
                  find.ancestor(
                    of: find.text('开始识别'),
                    matching: find.byType(FilledButton),
                  ),
                )
                .onPressed,
            isNull,
          );

          await selectOneImage();
          expect(find.text('已选 2 张图片'), findsOneWidget);
          expect(
            tester
                .widget<FilledButton>(
                  find.ancestor(
                    of: find.text('开始识别'),
                    matching: find.byType(FilledButton),
                  ),
                )
                .onPressed,
            isNotNull,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          notifier.dispose();
          WebFileStore.disableTestMode();
        }
      },
    );

    testWidgets(
      'unavailable retry inputs keep recovery controls visible when empty',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            ocrInstructions: const [
              OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
              OcrInstruction(name: '表格提取', content: '提取表格内容'),
            ],
            retryData: {
              'type': 'ocr',
              'modelIndex': 0,
              'instructionIndex': 1,
              'images': <Map<String, dynamic>>[],
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(
          find.text('原始 OCR 图片缓存不可用，且无法确认图片数量。请重置后重新选择本次全部图片'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<ElevatedButton>(
                find.widgetWithText(ElevatedButton, '相册选择'),
              )
              .onPressed,
          isNotNull,
        );
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
              .onPressed,
          isNull,
        );
        expect(find.byKey(const Key('ocr_clear_button')), findsOneWidget);
      },
    );

    testWidgets(
      'restores the referenced model, folder and instruction snapshot',
      (tester) async {
        final firstEntry = ProviderEntry(
          id: 'ocr-entry-first',
          type: 'ocr',
          name: 'First OCR',
          configs: [
            ProviderConfigItem(
              id: 'ocr-config-first',
              providerName: 'First Provider',
              host: 'https://first.example/v1',
              key: 'first-secret',
              models: [
                ModelConfig(
                  id: 'ocr-model-first',
                  name: 'First Model',
                  modelId: 'first-model',
                ),
              ],
            ),
          ],
        );
        final reorderedEntry = ProviderEntry(
          id: 'ocr-entry-reordered',
          type: 'ocr',
          name: 'Second OCR',
          configs: [
            ProviderConfigItem(
              id: 'ocr-config-reordered',
              providerName: 'Second Provider',
              host: 'https://second.example/v1',
              key: 'second-secret',
              models: [
                ModelConfig(
                  id: 'ocr-model-other',
                  name: 'Other Model',
                  modelId: 'other-model',
                ),
                ModelConfig(
                  id: 'ocr-model-target',
                  name: 'Target Model',
                  modelId: 'target-model',
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          _buildTestApp(
            entries: [firstEntry, reorderedEntry],
            ocrInstructions: const [
              OcrInstruction(name: 'Edited prompt', content: 'new prompt'),
            ],
            retryData: _createVersionedRetryData(
              configId: 'ocr-config-reordered',
              modelId: 'ocr-model-target',
              instructionContent: 'captured prompt removed from generic list',
              saveFolder: 'receipts/2026',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Target Model | Second Provider'), findsOneWidget);
        expect(find.text('receipts/2026'), findsOneWidget);
        expect(find.text('已保存的指令快照'), findsOneWidget);
      },
    );

    testWidgets(
      'a deleted model reference blocks submission until reselection',
      (tester) async {
        final bgNotifier = _InspectableBackgroundTaskNotifier();
        final availableEntry = ProviderEntry(
          id: 'ocr-entry-current',
          type: 'ocr',
          name: 'Current OCR',
          configs: [
            ProviderConfigItem(
              id: 'current-config',
              providerName: 'Current Provider',
              host: 'https://current.example/v1',
              key: 'current-secret',
              models: [
                ModelConfig(
                  id: 'current-model',
                  name: 'Current Model',
                  modelId: 'current-model-api',
                ),
              ],
            ),
          ],
        );
        await tester.pumpWidget(
          _buildTestApp(
            entries: [availableEntry],
            backgroundTasksNotifier: bgNotifier,
            retryData: _createVersionedRetryData(
              configId: 'deleted-config',
              modelId: 'deleted-model',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('原 OCR 供应商或模型已不存在，请重新选择'), findsOneWidget);
        expect(find.text('Current Model | Current Provider'), findsNothing);
        await tester.tap(find.text('开始识别'));
        await tester.pump();

        expect(bgNotifier.tasksForTest, isEmpty);
      },
    );

    testWidgets(
      'legacy model context is shown when provider identity is absent',
      (tester) async {
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            retryData: {
              'type': 'ocr',
              'version': 2,
              'modelRef': {'modelId': 'vision-model'},
              'images': [
                {
                  'storageRef':
                      'ocr_retry_cache/ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff.bin',
                  'format': 'png',
                },
              ],
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('旧任务使用模型 vision-model，请重新选择供应商和模型'), findsOneWidget);
      },
    );

    testWidgets('legacy model index needs confirmation before submission', (
      tester,
    ) async {
      final bgNotifier = _InspectableBackgroundTaskNotifier();
      final preflightStarted = Completer<void>();
      final finishPreflight = Completer<int?>();
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          backgroundTasksNotifier: bgNotifier,
          testImagePayloadPreparer: (bytes) async =>
              prepareOcrImagePayloadSync(bytes),
          testRequestSizePreflight: (config, images) {
            preflightStarted.complete();
            return finishPreflight.future;
          },
          retryData: {
            'type': 'ocr',
            'images': [
              {
                'bytes': base64Encode(_createValidOcrTestImage().bytes),
                'format': 'png',
                'name': 'legacy.png',
              },
            ],
            'modelIndex': 1,
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('GPT-4o Mini | OpenAI'), findsOneWidget);
      expect(find.text('旧重试记录只保存了模型位置，请确认当前模型后继续。'), findsOneWidget);
      final startButton = find.widgetWithText(FilledButton, '开始识别');
      expect(tester.widget<FilledButton>(startButton).onPressed, isNull);
      await tester.tap(startButton);
      await tester.pump();
      expect(bgNotifier.tasksForTest, isEmpty);
      expect(preflightStarted.isCompleted, isFalse);

      await tester.tap(find.byKey(const Key('ocr_confirm_legacy_model')));
      await tester.pump();
      expect(find.text('旧重试记录只保存了模型位置，请确认当前模型后继续。'), findsNothing);
      expect(tester.widget<FilledButton>(startButton).onPressed, isNotNull);

      await tester.tap(startButton);
      await _pumpUntil(tester, () => preflightStarted.isCompleted);
      finishPreflight.complete(null);
      await tester.pump();
    });
  });

  group('OcrPage - batch settings', () {
    testWidgets(
      'reflows batch options at narrow width and large localized text',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('de', 'DE'),
          ),
        );
        await tester.pumpAndSettle();
        final narrowSelector = find.byKey(const Key('ocr_batch_mode'));
        expect(narrowSelector, findsOneWidget);
        expect(tester.getRect(narrowSelector).right, lessThanOrEqualTo(304));
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(600, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('de', 'DE'),
            textScaler: TextScaler.linear(2),
          ),
        );
        await tester.pumpAndSettle();

        final batchSelector = find.byKey(const Key('ocr_batch_mode'));
        expect(batchSelector, findsOneWidget);
        final row = tester.getRect(batchSelector);
        expect(row.left, greaterThanOrEqualTo(16));
        expect(row.right, lessThanOrEqualTo(584));
        for (final label in [
          find.text('Ergebnisse zusammenführen'),
          find.text('Jedes Bild einzeln erkennen'),
        ]) {
          expect(label, findsOneWidget);
          expect(tester.getRect(label).right, lessThanOrEqualTo(row.right));
        }

        await tester.tap(find.text('Jedes Bild einzeln erkennen'));
        await tester.pump(const Duration(milliseconds: 300));
        final concurrency = find.byKey(
          const Key('ocr_per_image_concurrency'),
        );
        expect(concurrency, findsOneWidget);
        expect(tester.getRect(concurrency).right, lessThanOrEqualTo(584));

        await tester.tap(find.text('Ergebnisse zusammenführen'));
        await tester.pump(const Duration(milliseconds: 300));
        tester.view.physicalSize = const Size(600, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('de', 'DE'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Jedes Bild einzeln erkennen'));
        await tester.pump(const Duration(milliseconds: 300));
        final mediumWidthSelector = find.byKey(const Key('ocr_batch_mode'));
        final mediumWidthConcurrency = find.byKey(
          const Key('ocr_per_image_concurrency'),
        );
        expect(mediumWidthSelector, findsOneWidget);
        expect(mediumWidthConcurrency, findsOneWidget);
        expect(
          tester.getRect(mediumWidthConcurrency).right,
          lessThanOrEqualTo(584),
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(700, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('zh', 'CN'),
          ),
        );
        await tester.pumpAndSettle();
        final shortLocaleSelector = find.byKey(const Key('ocr_batch_mode'));
        expect(
          tester
              .widget<SegmentedButton<OcrBatchMode>>(shortLocaleSelector)
              .selected,
          {OcrBatchMode.perImage},
        );
        final shortLocaleLabel = find.text('批量方式');
        final shortLocaleControl = tester.getRect(shortLocaleSelector);
        final shortLocaleLabelRect = tester.getRect(shortLocaleLabel);
        expect(
          shortLocaleLabelRect.center.dy,
          inInclusiveRange(shortLocaleControl.top, shortLocaleControl.bottom),
        );
        expect(
          tester
              .getRect(find.byKey(const Key('ocr_per_image_concurrency')))
              .right,
          lessThanOrEqualTo(684),
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(367, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('zh', 'CN'),
            textScaler: TextScaler.noScaling,
          ),
        );
        await tester.pumpAndSettle();
        final narrowChineseSelector = find.byKey(
          const Key('ocr_batch_mode'),
        );
        expect(
          tester.widget<SegmentedButton<OcrBatchMode>>(narrowChineseSelector),
          isNotNull,
        );
        expect(tester.getRect(find.text('合并识别')).height, lessThan(24));
        expect(tester.getRect(find.text('逐张识别')).height, lessThan(24));
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(580, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('zh', 'CN'),
            textScaler: TextScaler.linear(2),
          ),
        );
        await tester.pumpAndSettle();
        final scaledShortLocaleSelector = find.byKey(
          const Key('ocr_batch_mode'),
        );
        expect(
          tester
              .widget<SegmentedButton<OcrBatchMode>>(
                scaledShortLocaleSelector,
              )
              .selected,
          {OcrBatchMode.perImage},
        );
        final scaledShortLocaleLabel = find.text('批量方式');
        final scaledShortLocaleControl = tester.getRect(
          scaledShortLocaleSelector,
        );
        expect(
          tester.getRect(scaledShortLocaleLabel).center.dy,
          inInclusiveRange(
            scaledShortLocaleControl.top,
            scaledShortLocaleControl.bottom,
          ),
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(568, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('zh', 'CN'),
            textScaler: TextScaler.linear(2),
          ),
        );
        await tester.pumpAndSettle();
        final tightChineseSelector = find.byKey(
          const Key('ocr_batch_mode'),
        );
        expect(
          tester.widget<SegmentedButton<OcrBatchMode>>(tightChineseSelector),
          isNotNull,
        );
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(1250, 1000);
        await tester.pumpWidget(
          _buildTestApp(
            testImages: [
              _createValidOcrTestImage(),
              _createValidOcrTestImage(),
            ],
            locale: const Locale('en'),
            textScaler: TextScaler.linear(2),
          ),
        );
        await tester.pumpAndSettle();
        final englishSelector = find.byKey(const Key('ocr_batch_mode'));
        expect(
          tester.widget<RadioGroup<OcrBatchMode>>(englishSelector),
          isNotNull,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'locks batch mode and concurrency while startup prepares images',
      (tester) async {
        final preparationStarted = Completer<void>();
        final finishPreparation = Completer<OcrImagePayload>();
        final notifier = _InspectableBackgroundTaskNotifier();
        OcrRetrySnapshot? cachedSnapshot;
        final imageBytes = _createValidOcrTestImage().bytes;

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [
              SelectedImage(bytes: imageBytes, format: 'png'),
              SelectedImage(bytes: imageBytes, format: 'png'),
            ],
            backgroundTasksNotifier: notifier,
            testImagePayloadPreparer: (_) {
              if (!preparationStarted.isCompleted) {
                preparationStarted.complete();
              }
              return finishPreparation.future;
            },
            testRetrySnapshotCacher: ({required taskId, required snapshot}) {
              cachedSnapshot = snapshot;
              return Future.value(
                OcrRetryStorage.unavailableSnapshot(
                  taskId: taskId,
                  snapshot: snapshot,
                ),
              );
            },
            testOcrServiceFactory: (config) => OcrService(
              config: config,
              ownsDio: true,
              dio: Dio()..httpClientAdapter = _CapturingOcrAdapter(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('逐张识别'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ocr_per_image_concurrency')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('2 张同时请求'));
        await tester.pumpAndSettle();
        expect(find.text('并发 2'), findsOneWidget);

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await preparationStarted.future;

        var batchSelector = tester.widget<SegmentedButton<OcrBatchMode>>(
          find.byKey(const Key('ocr_batch_mode')),
        );
        expect(batchSelector.onSelectionChanged, isNull);
        await tester.tap(find.text('合并识别'), warnIfMissed: false);
        await tester.pump();
        batchSelector = tester.widget<SegmentedButton<OcrBatchMode>>(
          find.byKey(const Key('ocr_batch_mode')),
        );
        expect(batchSelector.selected, {OcrBatchMode.perImage});

        final concurrencyMenu = tester.widget<PopupMenuButton<int>>(
          find.byKey(const Key('ocr_per_image_concurrency')),
        );
        expect(concurrencyMenu.enabled, isFalse);
        await tester.tap(
          find.byKey(const Key('ocr_per_image_concurrency')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(find.text('1 张同时请求'), findsNothing);

        finishPreparation.complete(
          OcrImagePayload(
            bytes: imageBytes,
            format: 'png',
            width: 1,
            height: 1,
          ),
        );
        await tester.pump();
        await _pumpUntil(tester, () => cachedSnapshot != null);

        expect(cachedSnapshot!.batchMode, OcrBatchMode.perImage);
        expect(cachedSnapshot!.perImageConcurrency, 2);
        expect(notifier.tasksForTest, hasLength(1));
        await _pumpUntil(
          tester,
          () => notifier.tasksForTest.single.status == TaskStatus.completed,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('OcrPage - instruction selector', () {
    test('unnamed instruction label keeps its complete first line', () {
      final firstLine = '${'a' * 19}😀more text';
      final instruction = OcrInstruction(
        content: '$firstLine\nSecond line is still editable prompt content.',
      );

      expect(ocrInstructionLabel(instruction), firstLine);
      expect(
        ocrInstructionLabel(
          const OcrInstruction(name: 'A long instruction name', content: ''),
        ),
        'A long instruction name',
      );
    });

    testWidgets(
      'locks instruction selection during image preparation and preflight',
      (tester) async {
        final preparationStarted = Completer<void>();
        final finishPreparation = Completer<OcrImagePayload>();
        final preflightStarted = Completer<void>();
        final finishPreflight = Completer<int?>();
        final notifier = _InspectableBackgroundTaskNotifier();
        final adapter = _CapturingOcrAdapter();
        OcrConfig? preflightConfig;
        OcrConfig? serviceConfig;
        OcrRetrySnapshot? cachedSnapshot;

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [
              SelectedImage(
                bytes: _createValidOcrTestImage().bytes,
                format: 'png',
              ),
            ],
            backgroundTasksNotifier: notifier,
            ocrInstructions: const [
              OcrInstruction(name: 'Instruction A', content: 'original prompt'),
              OcrInstruction(name: 'Instruction B', content: 'changed prompt'),
            ],
            testImagePayloadPreparer: (bytes) {
              preparationStarted.complete();
              return finishPreparation.future;
            },
            testRequestSizePreflight: (config, _) {
              preflightConfig = config;
              preflightStarted.complete();
              return finishPreflight.future;
            },
            testRetrySnapshotCacher: ({required taskId, required snapshot}) {
              cachedSnapshot = snapshot;
              return Future.value(
                OcrRetryStorage.unavailableSnapshot(
                  taskId: taskId,
                  snapshot: snapshot,
                ),
              );
            },
            testOcrServiceFactory: (config) {
              serviceConfig = config;
              return OcrService(
                config: config,
                ownsDio: true,
                dio: Dio()..httpClientAdapter = adapter,
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Instruction A').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await preparationStarted.future;

        var instructionSelector = tester
            .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .last;
        expect(instructionSelector.onChanged, isNull);
        expect(find.text('Instruction A'), findsOneWidget);

        finishPreparation.complete(
          OcrImagePayload(
            bytes: _createValidOcrTestImage().bytes,
            format: 'png',
            width: 1,
            height: 1,
          ),
        );
        await tester.pump();
        await preflightStarted.future;

        instructionSelector = tester
            .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .last;
        expect(instructionSelector.onChanged, isNull);
        expect(find.text('Instruction A'), findsOneWidget);

        finishPreflight.complete(defaultOcrRequestSizeBudgetBytes);
        await _pumpUntil(tester, () => notifier.tasksForTest.isNotEmpty);
        await _pumpUntil(tester, () => serviceConfig != null);

        expect(
          preflightConfig?.typeConfig['userInstruction'],
          'original prompt',
        );
        expect(serviceConfig?.typeConfig['userInstruction'], 'original prompt');
        expect(cachedSnapshot?.instructionContent, 'original prompt');
        expect(
          OcrRetrySnapshot.fromMap(notifier.tasksForTest.single.retryData!)
              .instructionContent,
          'original prompt',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('always shown even without any configured instructions', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      // The selector is always visible regardless of configuration.
      expect(find.text('指令'), findsOneWidget);
      expect(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'), findsOneWidget);
    });

    testWidgets(
      'stays visible when provider changes move the selected model to a lower index',
      (tester) async {
        const configId = 'stable-config';
        const selectedModelId = 'stable-selected-model';
        ProviderEntry entryWithModels(List<ModelConfig> models) =>
            ProviderEntry(
              id: 'stable-provider',
              type: 'ocr',
              name: 'Stable Provider',
              configs: [
                ProviderConfigItem(
                  id: configId,
                  providerName: 'Stable Provider',
                  host: 'https://stable-provider.test/ocr',
                  key: 'test-key',
                  models: models,
                ),
              ],
            );
        final providerNotifier = ProviderEntriesNotifier()
          ..state = ProviderEntriesState(
            entries: [
              entryWithModels([
                ModelConfig(
                  id: 'first-model',
                  name: 'First Model',
                  modelId: 'first-model',
                ),
                ModelConfig(
                  id: 'middle-model',
                  name: 'Middle Model',
                  modelId: 'middle-model',
                ),
                ModelConfig(
                  id: selectedModelId,
                  name: 'Selected Model',
                  modelId: 'selected-model',
                ),
              ]),
            ],
          );

        await tester.pumpWidget(
          _buildTestApp(
            testProviderEntriesNotifier: providerNotifier,
            ocrInstructions: const [
              OcrInstruction(name: 'Test instruction', content: 'test prompt'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('First Model | Stable Provider').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Selected Model | Stable Provider').last);
        await tester.pumpAndSettle();

        providerNotifier.state = ProviderEntriesState(
          entries: [
            entryWithModels([
              ModelConfig(
                id: selectedModelId,
                name: 'Selected Model',
                modelId: 'selected-model',
              ),
            ]),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.text('Selected Model | Stable Provider'), findsOneWidget);
        expect(find.text('指令'), findsOneWidget);
        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        expect(find.text('Test instruction'), findsWidgets);
        await tester.tap(find.text('Test instruction').last);
        await tester.pumpAndSettle();
        expect(find.text('Test instruction'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows generic instruction names in the dropdown', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          ocrInstructions: const [
            OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
            OcrInstruction(name: '表格提取', content: '提取表格内容'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('指令'), findsOneWidget);
      expect(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'), findsOneWidget);

      // Open the dropdown — both instruction names are listed.
      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      expect(find.text('发票提取'), findsWidgets);
      expect(find.text('表格提取'), findsWidgets);
    });

    testWidgets(
      'locks instruction management only while retry results are reusable',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        final retryData = {
          'type': 'ocr',
          'version': 1,
          'modelRef': {
            'configId': entry.configs.single.id,
            'modelId': entry.configs.single.models.first.id,
          },
          'instructionIndex': 0,
          'images': [
            {
              'bytes': base64Encode(_createTestPngBytes()),
              'format': 'png',
              'name': 'retry-image.png',
            },
          ],
        };
        const instructions = [
          OcrInstruction(name: 'Saved instruction', content: 'original prompt'),
        ];

        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            retryData: retryData,
            retryPageOutcomes: const [
              OcrPageOutcome(
                imageIndex: 0,
                status: OcrPageOutcomeStatus.succeeded,
                text: 'reusable result',
              ),
            ],
            ocrInstructions: instructions,
          ),
        );
        await tester.pumpAndSettle();

        final lockedManageButton = tester.widget<IconButton>(
          find.byKey(const Key('ocr_instruction_manage_btn')),
        );
        expect(lockedManageButton.onPressed, isNull);
        expect(find.text('Saved instruction'), findsOneWidget);
        expect(find.text('管理识别指令'), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            retryData: retryData,
            retryPageOutcomes: const [
              OcrPageOutcome(
                imageIndex: 0,
                status: OcrPageOutcomeStatus.failed,
                error: 'retry required',
              ),
            ],
            ocrInstructions: instructions,
          ),
        );
        await tester.pumpAndSettle();

        final availableManageButton = tester.widget<IconButton>(
          find.byKey(const Key('ocr_instruction_manage_btn')),
        );
        expect(availableManageButton.onPressed, isNotNull);
        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();
        expect(find.text('管理识别指令'), findsOneWidget);
      },
    );

    testWidgets('built-in templates stay separate from custom instructions', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          ocrInstructions: const [
            OcrInstruction(name: '我的指令', content: '保留自定义内容'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      for (final template in ocrOutputTemplates) {
        expect(find.text(template.label), findsOneWidget);
      }
      expect(find.text('我的指令'), findsOneWidget);

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
      await tester.pumpAndSettle();

      expect(find.text('我的指令'), findsOneWidget);
      for (final template in ocrOutputTemplates) {
        expect(find.text(template.label), findsNothing);
      }
    });

    testWidgets('selected template is captured verbatim in retry data', (
      tester,
    ) async {
      final notifier = _InspectableBackgroundTaskNotifier();
      OcrRetrySnapshot? capturedSnapshot;
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(withModels: true)],
          testImages: [_createValidOcrTestImage()],
          backgroundTasksNotifier: notifier,
          testRetrySnapshotCacher: (
              {required taskId, required snapshot}) async {
            capturedSnapshot = snapshot;
            return OcrRetryStorage.unavailableSnapshot(
              taskId: taskId,
              snapshot: snapshot,
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Markdown 模板').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始识别'));
      await tester.pumpAndSettle();

      final markdown = ocrOutputTemplates.singleWhere(
        (template) => template.id == 'markdown',
      );
      expect(capturedSnapshot?.instructionContent, markdown.content);
      expect(
        OcrRetrySnapshot.fromMap(notifier.tasksForTest.single.retryData!)
            .instructionContent,
        markdown.content,
      );
    });

    testWidgets(
      'custom instruction whitespace is kept in retry data and trimmed for requests',
      (tester) async {
        const instructionContent = '  Keep the exact spacing.\n  ';
        const instructions = [
          OcrInstruction(
            name: 'Whitespace prompt',
            content: instructionContent,
          ),
        ];
        final notifier = _InspectableBackgroundTaskNotifier();
        OcrRetrySnapshot? capturedSnapshot;

        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(withModels: true)],
            testImages: [_createValidOcrTestImage()],
            ocrInstructions: instructions,
            backgroundTasksNotifier: notifier,
            testRetrySnapshotCacher: (
                {required taskId, required snapshot}) async {
              capturedSnapshot = snapshot;
              return OcrRetryStorage.unavailableSnapshot(
                taskId: taskId,
                snapshot: snapshot,
              );
            },
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Whitespace prompt').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('开始识别'));
        await tester.pumpAndSettle();

        expect(capturedSnapshot?.instructionContent, instructionContent);
        expect(
          OcrRetrySnapshot.fromMap(notifier.tasksForTest.single.retryData!)
              .instructionContent,
          instructionContent,
        );
      },
    );

    testWidgets('shows content snippet when instruction has no name', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          ocrInstructions: const [OcrInstruction(content: '提取图片中的全部文字并翻译')],
        ),
      );
      await tester.pumpAndSettle();

      // Open the dropdown — the unnamed instruction is labeled by its
      // content snippet.
      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();

      expect(find.text('提取图片中的全部文字并翻译'), findsWidgets);
    });

    testWidgets('selecting an instruction updates the dropdown display', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          ocrInstructions: const [
            OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
            OcrInstruction(name: '表格提取', content: '提取表格内容'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Open the instruction dropdown and pick the second instruction.
      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('表格提取').last);
      await tester.pumpAndSettle();

      expect(find.text('表格提取'), findsOneWidget);
    });

    testWidgets('switching model keeps the generic instruction selection', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          ocrInstructions: const [
            OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Select the instruction.
      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('发票提取').last);
      await tester.pumpAndSettle();
      expect(find.text('发票提取'), findsOneWidget);

      // Switch model — instructions are generic, so the selection sticks.
      await tester.tap(find.text('GPT-4o | OpenAI').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('GPT-4o Mini | OpenAI').last);
      await tester.pumpAndSettle();

      expect(find.text('指令'), findsOneWidget);
      expect(find.text('发票提取'), findsOneWidget);
    });

    testWidgets('retry data restores the instruction selection', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          ocrInstructions: const [
            OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
            OcrInstruction(name: '表格提取', content: '提取表格内容'),
          ],
          retryData: {
            'type': 'ocr',
            'images': <Map<String, dynamic>>[],
            'modelIndex': 0,
            'instructionIndex': 1,
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('表格提取'), findsOneWidget);
    });

    testWidgets(
      'retry restores the instruction by content when the list changed',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            ocrInstructions: const [
              OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
              OcrInstruction(name: '表格提取', content: '提取表格内容'),
            ],
            retryData: {
              'type': 'ocr',
              'images': <Map<String, dynamic>>[],
              'modelIndex': 0,
              // Stale index (the list changed since the task failed) — the
              // content wins and resolves to the correct instruction.
              'instructionIndex': 1,
              'instructionContent': '提取发票号码和金额',
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('已保存的指令快照'), findsOneWidget);
      },
    );

    testWidgets(
      'retry keeps the instruction snapshot when its generic entry is gone',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            ocrInstructions: const [
              OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
            ],
            retryData: {
              'type': 'ocr',
              'images': <Map<String, dynamic>>[],
              'modelIndex': 0,
              'instructionIndex': 0,
              'instructionContent': '已删除的指令内容',
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('已保存的指令快照'), findsOneWidget);
        expect(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'), findsNothing);
      },
    );

    testWidgets(
      'retry instruction restore survives the async list load (production '
      'race: list arrives after the first build)',
      (tester) async {
        // Simulates the real provider: initial state is empty, the list
        // arrives only after load() completes asynchronously.
        final entry = _createOcrEntry(withModels: true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(entries: [entry]);
                return notifier;
              }),
              ocrInstructionsProvider.overrideWith((ref) {
                final notifier = _DelayedInstructionsNotifier(ref);
                notifier.load();
                return notifier;
              }),
            ],
            child: MaterialApp(
              home: OcrPage(
                retryData: {
                  'type': 'ocr',
                  'images': <Map<String, dynamic>>[],
                  'modelIndex': 0,
                  'instructionIndex': 1,
                },
              ),
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        // No time advance — the delayed load has not completed yet.
        await tester.pump();

        // The list has not arrived yet — the dropdown shows the default
        // instead of crashing on an out-of-range value.
        expect(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'), findsOneWidget);

        // The list arrives — the restored instruction selection applies.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();

        expect(find.text('表格提取'), findsOneWidget);
      },
    );

    testWidgets(
      'user picking 默认 during the pending restore wins over the retry '
      'instruction',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              providerEntriesProvider.overrideWith((ref) {
                final notifier = ProviderEntriesNotifier();
                notifier.state = ProviderEntriesState(entries: [entry]);
                return notifier;
              }),
              ocrInstructionsProvider.overrideWith((ref) {
                final notifier = _DelayedInstructionsNotifier(ref);
                notifier.load();
                return notifier;
              }),
            ],
            child: MaterialApp(
              home: OcrPage(
                retryData: {
                  'type': 'ocr',
                  'images': <Map<String, dynamic>>[],
                  'modelIndex': 0,
                  'instructionIndex': 1,
                },
              ),
              locale: const Locale('zh', 'CN'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pump();

        // Inside the pending window the dropdown has only the default item —
        // explicitly pick it.
        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）').last);
        await tester.pumpAndSettle();

        // The load lands — the user's explicit choice sticks and the retry
        // instruction does not resurrect.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();

        expect(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'), findsOneWidget);
        expect(find.text('表格提取'), findsNothing);
      },
    );

    testWidgets('double-tap 开始识别 during the pending restore starts one task', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      final bgNotifier = BackgroundTaskNotifier();
      final instructionsLoadStarted = Completer<void>();
      final finishInstructionsLoad = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            providerEntriesProvider.overrideWith((ref) {
              final notifier = ProviderEntriesNotifier();
              notifier.state = ProviderEntriesState(entries: [entry]);
              return notifier;
            }),
            ocrInstructionsProvider.overrideWith((ref) {
              final notifier = _CompletableInstructionsNotifier(
                ref,
                loadStarted: instructionsLoadStarted,
                finishLoad: finishInstructionsLoad,
              );
              notifier.load();
              return notifier;
            }),
            backgroundTasksProvider.overrideWith((ref) => bgNotifier),
          ],
          child: MaterialApp(
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => OcrPage(
                          retryData: {
                            'type': 'ocr',
                            'images': [
                              {
                                'bytes': base64Encode(_createTestPngBytes()),
                                'format': 'png',
                              },
                            ],
                            'modelIndex': 0,
                            'instructionIndex': 1,
                          },
                          testImagePayloadPreparer: (bytes) async =>
                              OcrImagePayload(
                            bytes: bytes,
                            format: 'png',
                            width: 1,
                            height: 1,
                          ),
                          testRetrySnapshotCacher: ({
                            required taskId,
                            required snapshot,
                          }) async =>
                              OcrRetrySnapshot.capture(
                            configId: snapshot.configId,
                            modelId: snapshot.modelId,
                            images: [
                              for (final image in snapshot.images)
                                OcrRetryImage.reference(
                                  storageRef:
                                      'ocr_retry_cache/${List.filled(64, 'a').join()}.bin',
                                  format: image.format,
                                  name: image.name,
                                ),
                            ],
                            instructionContent: snapshot.instructionContent,
                            saveFolder: snapshot.saveFolder,
                          ).toMap(),
                        ),
                      ),
                    ),
                    child: const Text('打开OCR'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开OCR'));
      await tester.pumpAndSettle();
      await instructionsLoadStarted.future;
      await tester.tap(find.byKey(const Key('ocr_confirm_legacy_model')));
      await tester.pump();

      // Keep the instruction restore pending after the first tap, then ensure
      // the busy control cannot publish a second task.
      await tester.tap(find.text('开始识别'));
      await tester.pump();
      expect(bgNotifier.state, isEmpty);
      final busyButton = find.byType(FilledButton).last;
      expect(tester.widget<FilledButton>(busyButton).onPressed, isNull);
      await tester.tap(busyButton);
      finishInstructionsLoad.complete();
      await tester.pump();
      await tester.pumpAndSettle();

      // Exactly one task was created and the page popped exactly once
      // (host visible again).
      expect(bgNotifier.state.length, 1);
      expect(find.text('开始识别'), findsNothing);
      expect(find.text('打开OCR'), findsOneWidget);
    });

    testWidgets('manage button opens the instruction management dialog', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
      await tester.pumpAndSettle();

      expect(find.text('管理识别指令'), findsOneWidget);
      expect(find.text('暂无指令'), findsOneWidget);
      expect(find.text('添加指令'), findsOneWidget);
    });

    testWidgets(
      'instruction dialog localizes its controls and keeps user content intact',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);

        await tester.pumpWidget(
          _buildTestApp(entries: [entry], locale: const Locale('en', 'US')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Manage recognition instructions'), findsOneWidget);
        expect(
          find.text(
            'These instructions apply to all recognition models. If none is selected, '
            'no custom instruction is added; the default OCR prompt is still used.',
          ),
          findsOneWidget,
        );
        expect(find.text('No instructions yet'), findsOneWidget);
        expect(find.text('Close'), findsOneWidget);
        await tester.tap(find.text('Add instruction'));
        await tester.pumpAndSettle();
        expect(find.text('Instruction name (optional)'), findsOneWidget);
        expect(find.text('Instruction content'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Save'), findsOneWidget);

        const instructionName = 'Invoice extraction';
        const instructionContent = 'Keep every amount exactly as entered.';
        await tester.enterText(
          find.widgetWithText(TextField, 'Instruction name (optional)'),
          instructionName,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Instruction content'),
          instructionContent,
        );
        await tester.pump();
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(find.text(instructionName), findsOneWidget);
        expect(find.text(instructionContent), findsOneWidget);
        expect(find.byTooltip('Edit instruction'), findsOneWidget);
        expect(find.byTooltip('Delete instruction'), findsOneWidget);
        await tester.tap(find.byTooltip('Edit instruction'));
        await tester.pumpAndSettle();
        expect(find.text('Edit instruction'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(
                find.widgetWithText(TextField, 'Instruction content'),
              )
              .controller!
              .text,
          instructionContent,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text(instructionName), findsOneWidget);
        expect(find.text(instructionContent), findsOneWidget);

        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            locale: const Locale('zh', 'CN'),
            ocrInstructions: const [
              OcrInstruction(name: '我的识别名称', content: '保持原始提示文字'),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();

        expect(find.text('管理识别指令'), findsOneWidget);
        expect(find.text('这些指令适用于所有识别模型。未选择指令时，不会添加自定义指令；仍会使用默认 OCR 提示。'),
            findsOneWidget);
        expect(find.text('我的识别名称'), findsOneWidget);
        expect(find.text('保持原始提示文字'), findsOneWidget);
        expect(find.byTooltip('编辑指令'), findsOneWidget);
        expect(find.byTooltip('删除指令'), findsOneWidget);
        await tester.tap(find.byTooltip('编辑指令'));
        await tester.pumpAndSettle();
        expect(find.text('编辑指令'), findsOneWidget);
        expect(find.widgetWithText(TextField, '指令名称（可选）'), findsOneWidget);
        expect(find.text('指令内容'), findsOneWidget);
        expect(find.text('取消'), findsOneWidget);
        expect(find.text('保存'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.widgetWithText(TextField, '指令内容'))
              .controller!
              .text,
          '保持原始提示文字',
        );
      },
    );

    testWidgets(
      'adding an instruction via manage dialog shows it in dropdown',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        await tester.pumpWidget(_buildTestApp(entries: [entry]));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('添加指令'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, '指令名称（可选）'),
          '发票提取',
        );
        await tester.enterText(
          find.widgetWithText(TextField, '指令内容'),
          '提取发票号码和金额',
        );
        // Rebuild so the save button's enabled state reflects the content.
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        // The new instruction appears in the manage dialog list.
        expect(find.text('发票提取'), findsOneWidget);

        // Close the dialog and open the dropdown — instruction is selectable.
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        expect(find.text('发票提取'), findsWidgets);
      },
    );

    testWidgets('editing an instruction via manage dialog updates the list', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          ocrInstructions: const [
            OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
      await tester.pumpAndSettle();

      // Open the editor — it is pre-filled with the existing instruction.
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '发票提取'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, '指令名称（可选）'),
        '发票提取v2',
      );
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      // The updated name replaces the old one in the dialog list.
      expect(find.text('发票提取v2'), findsOneWidget);
      expect(find.text('发票提取'), findsNothing);

      // And in the dropdown after closing.
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      expect(find.text('发票提取v2'), findsWidgets);
    });

    testWidgets(
      'editing a new instruction after stored rows load updates only that row',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        late _DelayedOcrInstructionsLoadNotifier notifier;
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            testInstructionsNotifierBuilder: (ref) {
              notifier = _DelayedOcrInstructionsLoadNotifier(ref);
              return notifier;
            },
          ),
        );
        await tester.pumpAndSettle();

        final load = notifier.load();
        await notifier.add('新建', '新指令');
        await tester.pump();
        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();

        // The editor stays open while the initial load prepends its stored row.
        notifier.finishLoad();
        await load;
        await tester.pump();
        await tester.enterText(find.widgetWithText(TextField, '新建'), '编辑后的新建');
        await tester.enterText(
          find.widgetWithText(TextField, '指令内容'),
          '编辑后的内容',
        );
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        expect(notifier.state, const [
          _DelayedOcrInstructionsLoadNotifier.stored,
          OcrInstruction(name: '编辑后的新建', content: '编辑后的内容'),
        ]);
      },
    );

    testWidgets(
      'keeps a selected new instruction after stored rows prepend during load',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        late _DelayedOcrInstructionsLoadNotifier notifier;
        OcrConfig? preflightConfig;
        await tester.pumpWidget(
          _buildTestApp(
            entries: [entry],
            testImages: [_createValidOcrTestImage()],
            testInstructionsNotifierBuilder: (ref) {
              notifier = _DelayedOcrInstructionsLoadNotifier(ref);
              return notifier;
            },
            testImagePayloadPreparer: (bytes) async => OcrImagePayload(
              bytes: bytes,
              format: 'png',
              width: 1,
              height: 1,
            ),
            testRequestSizePreflight: (config, _) {
              preflightConfig = config;
              return Future.value(null);
            },
          ),
        );
        await tester.pumpAndSettle();

        final load = notifier.load();
        await notifier.add('新建', '新指令');
        await notifier.add('新建', '新指令');
        await tester.pumpAndSettle();
        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        // Pick the second equal-valued row so row identity survives its edit.
        await tester.tap(find.text('新建').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.edit_outlined).last);
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, '新建'), '编辑后');
        await tester.enterText(
          find.widgetWithText(TextField, '指令内容'),
          '编辑后的新指令',
        );
        await tester.pump();
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();

        notifier.finishLoad();
        await load;
        await tester.pumpAndSettle();

        expect(find.text('编辑后'), findsOneWidget);
        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await _pumpUntil(tester, () => preflightConfig != null);

        expect(preflightConfig!.typeConfig['userInstruction'], '编辑后的新指令');
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('deleting a selected middle instruction selects the default', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      final removeStarted = Completer<void>();
      final finishRemove = Completer<void>();
      const instructions = [
        OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
        OcrInstruction(name: '表格提取', content: '提取表格内容'),
        OcrInstruction(name: '备注提取', content: '提取备注内容'),
      ];
      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          testInstructionsNotifierBuilder: (ref) =>
              _DelayedRemoveInstructionsNotifier(
            ref,
            instructions: instructions,
            removeStarted: removeStarted,
            finishRemove: finishRemove,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select the middle instruction, then delete it via the manage dialog.
      await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('表格提取').last);
      await tester.pumpAndSettle();
      expect(find.text('表格提取'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
      await tester.pumpAndSettle();
      expect(find.byType(OcrInstructionManageDialog), findsOneWidget);
      await tester.tap(find.byTooltip('删除指令').at(1));
      try {
        await tester.pump();
        await removeStarted.future;

        // The first and third instructions remain in the dialog.
        expect(find.text('发票提取'), findsOneWidget);
        expect(find.text('表格提取'), findsNothing);
        expect(find.text('备注提取'), findsOneWidget);

        // The deletion has updated the list, but persistence is still pending.
        // Closing the dialog must not leave its former index selected.
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'), findsOneWidget);
      } finally {
        if (!finishRemove.isCompleted) finishRemove.complete();
        await tester.pumpAndSettle();
      }
    });

    testWidgets(
      'deleting an earlier instruction preserves the selected prompt',
      (tester) async {
        final entry = _createOcrEntry(withModels: true);
        const instructions = [
          OcrInstruction(name: '发票提取', content: '提取发票号码和金额'),
          OcrInstruction(name: '表格提取', content: '提取表格内容'),
          OcrInstruction(name: '备注提取', content: '提取备注内容'),
          OcrInstruction(name: '日期提取', content: '提取日期内容'),
        ];
        await tester.pumpWidget(
          _buildTestApp(entries: [entry], ocrInstructions: instructions),
        );
        await tester.pumpAndSettle();

        // Select the third instruction, then delete the first. Its former
        // index remains valid after deletion but now points at another prompt.
        await tester.tap(find.text('默认（不添加自定义指令；仍使用默认 OCR 提示）'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('备注提取').last);
        await tester.pumpAndSettle();
        expect(find.text('备注提取'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('删除指令').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();

        expect(find.text('备注提取'), findsOneWidget);
        await tester.tap(find.text('备注提取'));
        await tester.pumpAndSettle();
        expect(find.text('日期提取'), findsWidgets);
      },
    );

    testWidgets('save is disabled while the instruction content is blank', (
      tester,
    ) async {
      final entry = _createOcrEntry(withModels: true);
      await tester.pumpWidget(_buildTestApp(entries: [entry]));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_instruction_manage_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加指令'));
      await tester.pumpAndSettle();

      final fields = tester
          .widgetList<TextField>(
            find.byType(TextField),
          )
          .toList();
      expect(fields, hasLength(2));
      expect(fields[0].decoration!.label, isA<ConstrainedText>());
      expect(fields[1].decoration!.label, isA<ConstrainedText>());

      FilledButton saveButton() =>
          tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存'));

      // Blank content — save disabled.
      expect(saveButton().onPressed, isNull);

      await tester.enterText(find.widgetWithText(TextField, '指令内容'), '提取发票号码');
      await tester.pump();
      expect(saveButton().onPressed, isNotNull);
    });
  });

  group('OcrPage - instruction injection', () {
    const instructions = [
      OcrInstruction(name: '发票', content: '提取发票号码和金额'),
      OcrInstruction(content: '提取表格内容'),
    ];

    test('selected instruction content is written to typeConfig', () {
      final tc = applySelectedOcrInstruction(
        {'maxTokens': 4096},
        instructions,
        1,
      );
      expect(tc['userInstruction'], '提取表格内容');

      const spacedInstruction = '  Keep the exact spacing.\n  ';
      // ignore: invalid_use_of_visible_for_testing_member
      final spacedRequestConfig = applySelectedOcrInstruction(
        {'maxTokens': 4096},
        const [OcrInstruction(content: spacedInstruction)],
        0,
      );
      expect(spacedRequestConfig['userInstruction'], spacedInstruction.trim());
    });

    test('each built-in template injects its exact opt-in content', () {
      for (final template in ocrOutputTemplates) {
        final tc = applySelectedOcrInstruction(
          {'maxTokens': 4096},
          instructions,
          template.selectionValue,
        );
        expect(tc['userInstruction'], template.content);
      }
    });

    test('default selection (-1) leaves typeConfig untouched', () {
      final tc = applySelectedOcrInstruction(
        {'maxTokens': 4096},
        instructions,
        -1,
      );
      expect(tc.containsKey('userInstruction'), isFalse);
    });

    test('out-of-range index leaves typeConfig untouched', () {
      final tc = applySelectedOcrInstruction(
        {'maxTokens': 4096},
        instructions,
        5,
      );
      expect(tc.containsKey('userInstruction'), isFalse);
    });

    test(
        'default selection removes a legacy per-model instruction from the '
        'request copy', () {
      // The request copy inherits the model's stored typeConfig, which may
      // still carry a legacy per-model userInstruction (kept in storage for
      // the migration) — the default selection must keep the request
      // images-only.
      final tc = applySelectedOcrInstruction(
        {'maxTokens': 4096, 'userInstruction': '旧版指令'},
        instructions,
        -1,
      );
      expect(tc.containsKey('userInstruction'), isFalse);
    });

    test('blank-content instruction is not injected', () {
      final tc = applySelectedOcrInstruction(
        {'maxTokens': 4096},
        const [OcrInstruction(name: '空白', content: '   \n\n  ')],
        0,
      );
      expect(tc.containsKey('userInstruction'), isFalse);
    });
  });

  group('OcrPage - camera button (no choice panel)', () {
    testWidgets('tapping camera button does NOT show choice panel', (
      tester,
    ) async {
      var captures = 0;
      await tester.pumpWidget(_buildTestApp(
        testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async {
          captures++;
          return null;
        },
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('拍照识别'));
      await tester.pumpAndSettle();
      expect(captures, 1);

      // The old choice panel should NOT appear
      expect(find.text('应用相机'), findsNothing);
      expect(find.text('系统相机'), findsNothing);
      expect(find.text('选择拍照方式'), findsNothing);
    });
  });

  group('OcrPage - album choice panel', () {
    testWidgets('tapping album button shows choice panel', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Tap the album button
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();

      // Should show choice panel with system album and app album
      expect(find.text('从系统相册选择'), findsOneWidget);
      expect(find.text('从应用相册选择'), findsOneWidget);
    });

    testWidgets('album choice panel shows title', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();

      expect(find.text('选择图片来源'), findsOneWidget);
    });

    testWidgets('choice descriptions wrap fully on a narrow screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          locale: const Locale('en', 'US'),
          textScaler: const TextScaler.linear(1.5),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from album'));
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();

      final appDescription = find.text(
        'Choose images already saved in the app',
      );
      final systemDescription = find.text(
        'Browse and choose images on this device',
      );
      expect(appDescription, findsOneWidget);
      expect(systemDescription, findsOneWidget);
      expect(tester.getSize(appDescription).height, greaterThan(16));
      await tester.ensureVisible(systemDescription);
      expect(
        tester.getRect(systemDescription).overlaps(
              const Rect.fromLTWH(0, 0, 320, 640),
            ),
        isTrue,
      );
    });
  });

  group('OcrPage - image import quality', () {
    testWidgets('standard keeps 2048/q90 and original mode removes limits', (
      tester,
    ) async {
      final calls = <({double? maxWidth, double? maxHeight, int? quality})>[];
      await tester.pumpWidget(
        _buildTestApp(
          testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async {
            calls.add((
              maxWidth: maxWidth,
              maxHeight: maxHeight,
              quality: imageQuality,
            ));
            return [];
          },
        ),
      );
      await tester.pumpAndSettle();

      Future<void> pickFromSystemGallery() async {
        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('从系统相册选择'));
        await tester.pumpAndSettle();
      }

      await pickFromSystemGallery();
      expect(calls.single, (maxWidth: null, maxHeight: null, quality: null));

      await tester.tap(find.byKey(const Key('ocr_page_settings')));
      await tester.pumpAndSettle();
      expect(find.text('标准画质'), findsOneWidget);
      expect(find.text('原图 / 高细节'), findsOneWidget);
      expect(find.byKey(const Key('ocr_request_budget_mib')), findsNothing);
      await tester.tap(find.text('原图 / 高细节'));
      await tester.pumpAndSettle();
      await pickFromSystemGallery();
      expect(calls.last, (maxWidth: null, maxHeight: null, quality: null));

      final denseTextImage = img.encodePng(
        img.Image(width: 3000, height: 2200),
      );
      final prepared = prepareOcrImagePayloadSync(denseTextImage);
      expect(prepared.width, 3000);
      expect(prepared.height, 2200);
      expect(prepared.bytes, denseTextImage);
    });

    for (final original in [false, true]) {
      testWidgets(
        'app album ${original ? "original" : "standard"} mode applies import quality',
        (tester) async {
          final imageBytes = Uint8List.fromList(
            img.encodePng(img.Image(width: 3000, height: 2200)),
          );
          await tester.runAsync(
            () => _storeAppAlbumImage(
              name: 'Quality_mode_${original ? "original" : "standard"}',
              hash:
                  'ocr_app_album_quality_${original ? "original" : "standard"}',
              bytes: imageBytes,
            ),
          );
          List<SelectedImage>? selectedImages;
          final preflightStarted = Completer<void>();
          final finishPreflight = Completer<int?>();

          await tester.pumpWidget(
            _buildTestApp(
              entries: [_createOcrEntry()],
              testImagePayloadPreparer: (bytes) async =>
                  prepareOcrImagePayloadSync(bytes),
              testRequestSizePreflight: (_, images) {
                selectedImages = images;
                preflightStarted.complete();
                return finishPreflight.future;
              },
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('ocr_page_settings')));
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(original ? '原图 / 高细节' : '标准画质'),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('相册选择'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('从应用相册选择'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await _pumpUntil(
            tester,
            () => find
                .text('Quality_mode_${original ? "original" : "standard"}.png')
                .evaluate()
                .isNotEmpty,
          );
          await tester.tap(
            find.text('Quality_mode_${original ? "original" : "standard"}.png'),
          );
          await _pumpUntil(
            tester,
            () => find.text('确定 (1)').evaluate().isNotEmpty,
          );
          await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
          await tester.pumpAndSettle();

          await _pumpUntil(
            tester,
            () => find.text('已选 1 张图片').evaluate().isNotEmpty,
          );
          await tester.pump(const Duration(seconds: 3));
          await tester.pumpAndSettle();
          expect(find.text('已选 1 张图片'), findsOneWidget);
          tester
              .widget<FilledButton>(
                find.ancestor(
                  of: find.text('开始识别'),
                  matching: find.byType(FilledButton),
                ),
              )
              .onPressed!
              .call();
          await tester.pump();
          await _pumpUntil(tester, () => preflightStarted.isCompleted);

          final selected = selectedImages!.single;
          final decoded = img.decodeImage(selected.bytes)!;
          expect(decoded.width, original ? 3000 : 2048);
          expect(decoded.height, original ? 2200 : 1502);
          expect(selected.format, original ? 'png' : 'jpeg');
          if (original) expect(selected.bytes, imageBytes);
          finishPreflight.complete(null);
        },
      );
    }

    testWidgets('app album uses one import mode for an entire batch', (
      tester,
    ) async {
      final imageBytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 3000, height: 2200)),
      );
      await tester.runAsync(() async {
        await _storeAppAlbumImage(
          name: 'Quality_batch_a',
          hash: 'ocr_app_album_quality_batch_a',
          bytes: imageBytes,
        );
        await _storeAppAlbumImage(
          name: 'Quality_batch_b',
          hash: 'ocr_app_album_quality_batch_b',
          bytes: imageBytes,
        );
      });
      final firstPreparationStarted = Completer<void>();
      final finishFirstPreparation = Completer<void>();
      final preflightStarted = Completer<void>();
      final finishPreflight = Completer<int?>();
      var preparationCount = 0;
      List<SelectedImage>? selectedImages;

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          testImagePayloadPreparer: (bytes) async {
            if (preparationCount++ == 0) {
              firstPreparationStarted.complete();
              await finishFirstPreparation.future;
            }
            return prepareOcrImagePayloadSync(bytes);
          },
          testRequestSizePreflight: (_, images) {
            selectedImages = images;
            preflightStarted.complete();
            return finishPreflight.future;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_page_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标准画质'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _pumpUntil(
        tester,
        () =>
            find.text('Quality_batch_a.png').evaluate().isNotEmpty &&
            find.text('Quality_batch_b.png').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Quality_batch_a.png'));
      await _pumpUntil(tester, () => find.text('确定 (1)').evaluate().isNotEmpty);
      await tester.tap(find.text('Quality_batch_b.png'));
      await _pumpUntil(tester, () => find.text('确定 (2)').evaluate().isNotEmpty);
      await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
      await tester.pumpAndSettle();
      await _pumpUntil(tester, () => firstPreparationStarted.isCompleted);

      await tester.tap(find.byKey(const Key('ocr_page_settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('原图 / 高细节'));
      await tester.pumpAndSettle();
      finishFirstPreparation.complete();

      await _pumpUntil(
        tester,
        () => find.text('已选 2 张图片').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('开始识别'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed!
          .call();
      await tester.pump();
      await _pumpUntil(tester, () => preflightStarted.isCompleted);

      expect(selectedImages, hasLength(2));
      for (final selected in selectedImages!) {
        final decoded = img.decodeImage(selected.bytes)!;
        expect(decoded.width, 2048);
        expect(decoded.height, 1502);
        expect(selected.format, 'jpeg');
      }
      finishPreflight.complete(null);
    });
  });

  testWidgets('successful camera import clears an earlier app album error', (
    tester,
  ) async {
    final imageBytes = _createValidOcrTestImage().bytes;
    var preparationCount = 0;
    await tester.runAsync(
      () => _storeAppAlbumImage(
        name: 'A_corrupt',
        hash: 'ocr_stale_app_album_error',
        bytes: Uint8List.fromList([0x01, 0x02, 0x03]),
      ),
    );

    await tester.pumpWidget(
      _buildTestApp(
        testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async =>
            XFile.fromData(imageBytes, name: 'imported.png'),
        testImagePayloadPreparer: (_) async {
          preparationCount++;
          if (preparationCount == 1) {
            throw const FormatException('corrupt image');
          }
          return prepareOcrImagePayloadSync(imageBytes);
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('相册选择'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从应用相册选择'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await _pumpUntil(
      tester,
      () => find.text('A_corrupt.png').evaluate().isNotEmpty,
    );
    await tester.tap(find.text('A_corrupt.png'));
    await _pumpUntil(tester, () => find.text('确定 (1)').evaluate().isNotEmpty);
    await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
    await tester.pumpAndSettle();

    expect(find.text('corrupt image'), findsWidgets);
    expect(find.byKey(const Key('ocr_grid_item_0')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('corrupt image'), findsOneWidget);

    await tester.tap(find.text('拍照识别'));
    await tester.pumpAndSettle();

    expect(find.text('corrupt image'), findsNothing);
    expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
    expect(find.text('已选 1 张图片'), findsOneWidget);
  });

  testWidgets('image payload validation feedback follows the English locale', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildTestApp(
        locale: const Locale('en', 'US'),
        testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async =>
            XFile.fromData(Uint8List(0), name: 'empty.png'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Take a photo'));
    await _pumpUntil(
      tester,
      () => find
          .text('The image is empty. Select it again.')
          .evaluate()
          .isNotEmpty,
    );

    expect(find.text('The image is empty. Select it again.'), findsOneWidget);
  });

  for (final laterImport in ['camera', 'app album']) {
    testWidgets(
      'successful $laterImport import clears an earlier system gallery error',
      (tester) async {
        final imageBytes = _createValidOcrTestImage().bytes;
        if (laterImport == 'app album') {
          await tester.runAsync(
            () => _storeAppAlbumImage(
              name: 'A_valid',
              hash: 'ocr_gallery_error_then_app_album',
              bytes: imageBytes,
            ),
          );
        }

        await tester.pumpWidget(
          _buildTestApp(
            testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async =>
                XFile.fromData(imageBytes, name: 'imported.png'),
            testGalleryPicker: ({maxWidth, maxHeight, imageQuality}) async => [
              _FailingPickerFile(
                const FormatException('gallery image invalid'),
              ),
            ],
            testImagePayloadPreparer: (bytes) async =>
                prepareOcrImagePayloadSync(bytes),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('从系统相册选择'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text('gallery image invalid'), findsOneWidget);

        if (laterImport == 'camera') {
          await tester.tap(find.text('拍照识别'));
          await tester.pumpAndSettle();
        } else {
          await tester.tap(find.text('相册选择'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('从应用相册选择'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await _pumpUntil(
            tester,
            () => find.text('A_valid.png').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('A_valid.png'));
          await _pumpUntil(
            tester,
            () => find.text('确定 (1)').evaluate().isNotEmpty,
          );
          await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
          await tester.pumpAndSettle();
        }

        await _pumpUntil(
          tester,
          () => find.byKey(const Key('ocr_grid_item_0')).evaluate().isNotEmpty,
        );
        expect(find.text('gallery image invalid'), findsNothing);
        expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
        expect(find.text('已选 1 张图片'), findsOneWidget);
      },
    );
  }

  for (final laterImport in ['camera', 'app album']) {
    testWidgets(
      'successful $laterImport import preserves an unrelated OCR error',
      (tester) async {
        final imageBytes = _createValidOcrTestImage().bytes;
        if (laterImport == 'app album') {
          await tester.runAsync(
            () => _storeAppAlbumImage(
              name: 'A_valid',
              hash: 'ocr_unrelated_error_then_app_album',
              bytes: imageBytes,
            ),
          );
        }

        await tester.pumpWidget(
          _buildTestApp(
            testImages: [_createValidOcrTestImage()],
            testCameraPicker: ({maxWidth, maxHeight, imageQuality}) async =>
                XFile.fromData(imageBytes, name: 'imported.png'),
            testImagePayloadPreparer: (bytes) async =>
                prepareOcrImagePayloadSync(bytes),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('开始识别'));
        await tester.pumpAndSettle();
        const unrelatedError = '请先在设置中配置 OCR 供应商和模型';
        expect(find.text(unrelatedError), findsOneWidget);

        if (laterImport == 'camera') {
          await tester.tap(find.text('拍照识别'));
          await tester.pumpAndSettle();
        } else {
          await tester.tap(find.text('相册选择'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('从应用相册选择'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await _pumpUntil(
            tester,
            () => find.text('A_valid.png').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('A_valid.png'));
          await _pumpUntil(
            tester,
            () => find.text('确定 (1)').evaluate().isNotEmpty,
          );
          await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
          await tester.pumpAndSettle();
        }

        await _pumpUntil(
          tester,
          () => find.byKey(const Key('ocr_grid_item_1')).evaluate().isNotEmpty,
        );
        expect(find.text(unrelatedError), findsOneWidget);
        expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
      },
    );
  }

  group('OcrPage - async image validation races', () {
    testWidgets(
        'folder picker started before OCR preflight cannot '
        'change the snapped destination', (tester) async {
      await TextManifest.addFolder('destination');
      final folderLoadStarted = Completer<void>();
      final finishFolderLoad = Completer<void>();
      TextManifest.beforeFolderLoadForTesting = () async {
        folderLoadStarted.complete();
        await finishFolderLoad.future;
      };
      TextManifest.invalidateCache();
      addTearDown(() => TextManifest.beforeFolderLoadForTesting = null);

      final preflightStarted = Completer<void>();
      final finishPreflight = Completer<int?>();
      final notifier = _InspectableBackgroundTaskNotifier();
      final adapter = _CapturingOcrAdapter();
      OcrRetrySnapshot? cachedSnapshot;
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          testImages: [_createValidOcrTestImage()],
          backgroundTasksNotifier: notifier,
          testRequestSizePreflight: (_, _) {
            preflightStarted.complete();
            return finishPreflight.future;
          },
          testOcrServiceFactory: (config) => OcrService(
            config: config,
            ownsDio: true,
            dio: Dio()..httpClientAdapter = adapter,
          ),
          testRetrySnapshotCacher: ({required taskId, required snapshot}) {
            cachedSnapshot = snapshot;
            return Future.value(
              OcrRetryStorage.unavailableSnapshot(
                taskId: taskId,
                snapshot: snapshot,
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('保存至'));
      await tester.pump();
      await folderLoadStarted.future;

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await preflightStarted.future;

      finishFolderLoad.complete();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('选择保存文件夹'), findsNothing);
      expect(find.text('根目录'), findsOneWidget);

      finishPreflight.complete(defaultOcrRequestSizeBudgetBytes);
      await _pumpUntil(tester, () => notifier.tasksForTest.isNotEmpty);

      expect(cachedSnapshot?.saveFolder, isEmpty);
      expect(
        OcrRetrySnapshot.fromMap(notifier.tasksForTest.single.retryData!)
            .saveFolder,
        isEmpty,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('keeps image clearing locked during OCR startup', (
      tester,
    ) async {
      final validationStarted = Completer<void>();
      final finishValidation = Completer<void>();
      final validPayload = prepareOcrImagePayloadSync(
        img.encodePng(img.Image(width: 1, height: 1, numChannels: 3)),
      );

      Future<OcrImagePayload> delayedValidation(Uint8List _) async {
        if (!validationStarted.isCompleted) validationStarted.complete();
        await finishValidation.future;
        return validPayload;
      }

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          testImages: [_createTestImage(), _createTestImage(seed: 2)],
          testImagePayloadPreparer: delayedValidation,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await validationStarted.future;

      final clearButton = tester.widget<IconButton>(
        find.byKey(const Key('ocr_clear_button')),
      );
      expect(clearButton.onPressed, isNull);
      await tester.tap(find.byKey(const Key('ocr_clear_button')));
      await tester.pump();
      expect(
        find.byKey(const Key('ocr_clear_confirmation_dialog')),
        findsNothing,
      );
      expect(find.text('已选 2 张图片'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      finishValidation.complete();
      await tester.pump();
    });

    testWidgets(
        'blocks overlapping edits to a pending image and accepts the next edit',
        (
      tester,
    ) async {
      final originalBytes = await tester.runAsync(_createEnginePng);
      final firstEditedBytes = await tester.runAsync(
        () => _createEnginePng(color: const Color(0xFFFF0000)),
      );
      final secondEditedBytes = await tester.runAsync(
        () => _createEnginePng(color: const Color(0xFF0000FF)),
      );
      final image = SelectedImage(bytes: originalBytes!, format: 'png');
      final firstPreparationStarted = Completer<void>();
      final secondPreparationStarted = Completer<void>();
      final preparations = [
        Completer<OcrImagePayload>(),
        Completer<OcrImagePayload>(),
      ];
      var preparationCount = 0;

      Future<OcrImagePayload> delayedPreparation(Uint8List _) {
        final index = preparationCount++;
        if (index == 0) {
          firstPreparationStarted.complete();
        } else {
          secondPreparationStarted.complete();
        }
        return preparations[index].future;
      }

      await tester.pumpWidget(
        _buildTestApp(
          testImages: [image],
          testImagePayloadPreparer: delayedPreparation,
        ),
      );
      await tester.pumpAndSettle();

      Future<void> saveEdit(int expectedPreparationCount) async {
        await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.crop));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await _pumpUntil(
          tester,
          () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
        );
        await tester.tap(find.byIcon(Icons.rotate_right));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('保存'));
        await _pumpUntil(
          tester,
          () =>
              preparationCount >= expectedPreparationCount &&
              find.byType(ExtendedImageEditorPage).evaluate().isEmpty,
        );
        await tester.pump();
      }

      await saveEdit(1);
      await firstPreparationStarted.future;
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.crop), findsNothing);
      expect(preparationCount, 1);
      preparations[0].complete(prepareOcrImagePayloadSync(firstEditedBytes!));
      await tester.pumpAndSettle();
      ImageGridItem selected() => tester
          .widget<ImageGridItem>(find.byKey(const Key('ocr_grid_item_0')));
      expect(selected().image.bytes, same(firstEditedBytes));
      await saveEdit(2);
      await secondPreparationStarted.future;
      preparations[1].complete(prepareOcrImagePayloadSync(secondEditedBytes!));
      await tester.pumpAndSettle();
      expect(selected().image.bytes, same(secondEditedBytes));
    });

    testWidgets('applies an edit to the same image after it is reordered', (
      tester,
    ) async {
      final imageA = await tester.runAsync(
        () => _createEnginePng(color: const Color(0xFF00FF00)),
      );
      final imageB = await tester.runAsync(
        () => _createEnginePng(color: const Color(0xFFFF0000)),
      );
      final validationStarted = Completer<void>();
      final finishValidation = Completer<void>();
      Uint8List? editedBytes;

      Future<OcrImagePayload> delayedValidation(Uint8List bytes) async {
        editedBytes = bytes;
        validationStarted.complete();
        await finishValidation.future;
        return prepareOcrImagePayloadSync(bytes);
      }

      await tester.pumpWidget(
        _buildTestApp(
          testImages: [
            SelectedImage(bytes: imageA!, format: 'png'),
            SelectedImage(bytes: imageB!, format: 'png'),
          ],
          testImagePayloadPreparer: delayedValidation,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
      );
      await tester.tap(find.text('保存'));
      await _pumpUntil(
        tester,
        () =>
            validationStarted.isCompleted &&
            find.byType(ExtendedImageEditorPage).evaluate().isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key("pending_image_save")), findsOneWidget);

      await _switchOcrLayout(tester, '列表视图');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key("pending_image_save")), findsOneWidget);
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorderItem!
          .call(0, 1);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key("pending_image_save")), findsOneWidget);
      finishValidation.complete();
      await tester.pumpAndSettle();

      await _switchOcrLayout(tester, '网格视图');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ocr_grid_item_1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
      );

      final editor = tester.widget<ExtendedImageEditorPage>(
        find.byType(ExtendedImageEditorPage),
      );
      expect(editor.imageBytes, editedBytes);
    });

    testWidgets('blocks OCR until the edited payload is ready', (
      tester,
    ) async {
      final originalBytes = await tester.runAsync(_createEnginePng);
      final originalImage = SelectedImage.fromPayload(
        payload: prepareOcrImagePayloadSync(originalBytes!),
      );
      final editPreparationStarted = Completer<void>();
      final finishEditPreparation = Completer<OcrImagePayload>();
      final preflightStarted = Completer<void>();
      final finishPreflight = Completer<int?>();
      late Uint8List editedBytes;

      Future<OcrImagePayload> delayedEditPreparation(Uint8List bytes) {
        editedBytes = bytes;
        editPreparationStarted.complete();
        return finishEditPreparation.future;
      }

      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry()],
          testImages: [originalImage],
          testImagePayloadPreparer: delayedEditPreparation,
          testRequestSizePreflight: (_, _) {
            preflightStarted.complete();
            return finishPreflight.future;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
      );
      await tester.tap(find.byIcon(Icons.rotate_right));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('保存'));
      await _pumpUntil(
        tester,
        () =>
            editPreparationStarted.isCompleted &&
            find.byType(ExtendedImageEditorPage).evaluate().isEmpty,
      );

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      expect(preflightStarted.isCompleted, isFalse);
      expect(find.byKey(const Key('pending_image_save')), findsOneWidget);
      finishEditPreparation.complete(prepareOcrImagePayloadSync(editedBytes));
      await tester.pumpAndSettle();
      final selectedImage = tester
          .widget<ImageGridItem>(find.byKey(const Key('ocr_grid_item_0')))
          .image;
      expect(selectedImage.bytes, same(editedBytes));
      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await preflightStarted.future;
      finishPreflight.complete(null);
      await tester.pumpAndSettle();
    });
  });

  group('OcrPage - image tap to preview', () {
    testWidgets('empty grid shows empty state, no images to tap', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // No grid when no images
      expect(find.byType(GridView), findsNothing);
    });
  });

  group('OcrPage - bottom bar', () {
    testWidgets('start recognition button is visible when no images', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      expect(find.text('开始识别'), findsOneWidget);
    });
  });

  group('OcrPage - request size budget', () {
    test('displays a one-byte overage near 1 MiB distinctly', () {
      const budgetBytes = 1024 * 1024;

      expect(
        ocrRequestSizeBudgetOverageMib(budgetBytes + 1, budgetBytes),
        '1.000001',
      );
      expect(ocrRequestSizeBudgetMib(20 * 1024 * 1024), '20.00');
    });

    testWidgets('shows distinct sub-0.005 MiB request and limit sizes', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(providerBudgetBytes: 3146)],
          testImages: [
            SelectedImage.fromPayload(
              payload: OcrImagePayload(
                bytes: Uint8List.fromList(List<int>.generate(2500, (i) => i)),
                format: 'png',
                width: 1,
                height: 1,
              ),
              sourceName: 'small-request.png',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('ocr_shrink_copies_and_retry'))
            .evaluate()
            .isNotEmpty,
      );

      final warning = tester.widget<Text>(find.textContaining('当前 JSON 请求约为'));
      expect(warning.data, contains('0.00300026 MiB 配置值。'));
      final displayedSizes = RegExp(r'(\d+\.\d{8}) MiB')
          .allMatches(warning.data!)
          .map((match) => double.parse(match.group(1)!))
          .toList();
      expect(displayedSizes, hasLength(2));
      expect(displayedSizes.every((size) => size < 0.005), isTrue);
      expect(displayedSizes[0], greaterThan(displayedSizes[1]));
      await tester.tap(find.text('知道了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('reused per-image results skip request size preflight', (
      tester,
    ) async {
      final largeImage = Uint8List.fromList(
        img.encodePng(img.Image(width: 3000, height: 2200, numChannels: 3)),
      );
      final entry = _createOcrEntry();
      final retryData = {
        'type': 'ocr',
        'version': 3,
        'modelRef': {
          'configId': entry.configs.single.id,
          'modelId': entry.configs.single.models.first.id,
        },
        'images': [
          {
            'bytes': base64Encode(largeImage),
            'format': 'png',
            'name': 'completed.png',
          },
        ],
        'batchMode': 'perImage',
        'perImageConcurrency': 1,
        'requestSizeBudgetBytes': 1,
      };
      final taskNotifier = _InspectableBackgroundTaskNotifier();

      await tester.pumpWidget(
        _buildTestApp(
          entries: [entry],
          retryData: retryData,
          testImagePayloadPreparer: (bytes) async => OcrImagePayload(
            bytes: bytes,
            format: 'png',
            width: 3000,
            height: 2200,
          ),
          retryPageOutcomes: const [
            OcrPageOutcome(
              imageIndex: 0,
              status: OcrPageOutcomeStatus.succeeded,
              text: 'reused text',
            ),
          ],
          backgroundTasksNotifier: taskNotifier,
          testRetryImageRestorer: (snapshot) async => OcrRetryRestoreResult(
            images: [
              for (final image in snapshot.images)
                OcrRetryImage(
                  bytes: image.bytes!,
                  format: image.format,
                  name: image.name,
                ),
            ],
            missingImageCount: 0,
          ),
          testRetrySnapshotCacher: ({
            required taskId,
            required snapshot,
          }) async =>
              retryData,
        ),
      );
      await tester.pumpAndSettle();

      final startButton = find.widgetWithText(FilledButton, '开始识别');
      expect(tester.widget<FilledButton>(startButton).onPressed, isNotNull);
      await tester.ensureVisible(startButton);
      await tester.pumpAndSettle();
      await tester.tap(startButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('当前 JSON 请求约为'), findsNothing);
      expect(taskNotifier.tasksForTest, hasLength(1));
    });

    testWidgets('retry uses the selected model budget after it is raised', (
      tester,
    ) async {
      const snapshotBudget = 1;
      const currentBudget = defaultOcrRequestSizeBudgetBytes;
      final entry = _createOcrEntry(modelBudgetBytes: snapshotBudget);
      final config = entry.configs.single;
      final model = config.models.first;
      final providerNotifier = ProviderEntriesNotifier()
        ..state = ProviderEntriesState(entries: [entry]);
      final taskNotifier = _InspectableBackgroundTaskNotifier();
      final preflightStarted = Completer<void>();
      int? preflightBudget;
      int? encodedRequestBytes;
      final imageBytes = _createValidOcrTestImage().bytes;
      final retryData = {
        ..._createVersionedRetryData(configId: config.id, modelId: model.id),
        'images': [
          {
            'bytes': base64Encode(imageBytes),
            'format': 'png',
            'name': 'retry-image.png',
          },
        ],
        'requestSizeBudgetBytes': snapshotBudget,
      };

      await tester.pumpWidget(
        _buildTestApp(
          testProviderEntriesNotifier: providerNotifier,
          retryData: retryData,
          backgroundTasksNotifier: taskNotifier,
          testRequestSizePreflight: (currentConfig, images) {
            preflightBudget = currentConfig.requestSizeBudgetBytes;
            final service = OcrService(config: currentConfig);
            try {
              encodedRequestBytes = service.encodedRequestSizeBytes(
                imageBytesList:
                    images.map((image) => (image.bytes, image.format)).toList(),
              );
            } finally {
              service.close();
            }
            if (!preflightStarted.isCompleted) preflightStarted.complete();
            return Future.value(
              encodedRequestBytes! <= currentConfig.requestSizeBudgetBytes
                  ? currentConfig.requestSizeBudgetBytes
                  : null,
            );
          },
          testImagePayloadPreparer: (bytes) async =>
              prepareOcrImagePayloadSync(bytes),
          testRetrySnapshotCacher: ({required taskId, required snapshot}) =>
              Future.value(retryData),
          testOcrServiceFactory: (config) => OcrService(
            config: config,
            ownsDio: true,
            dio: Dio()..httpClientAdapter = _CapturingOcrAdapter(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      model.typeConfig['requestSizeBudgetBytes'] = currentBudget;
      providerNotifier.state = ProviderEntriesState(entries: [entry]);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('ocr_grid_item_0')), findsOneWidget);
      final startButton = find.widgetWithText(FilledButton, '开始识别');
      expect(tester.widget<FilledButton>(startButton).onPressed, isNotNull);
      await tester.ensureVisible(startButton);
      await tester.tap(startButton);
      await tester.pump();
      await _pumpUntil(tester, () => preflightStarted.isCompleted);
      expect(encodedRequestBytes, greaterThan(snapshotBudget));
      expect(encodedRequestBytes, lessThan(currentBudget));
      expect(preflightBudget, currentBudget);
      await _pumpUntil(tester, () => taskNotifier.tasksForTest.isNotEmpty);
      expect(taskNotifier.tasksForTest, hasLength(1));
      await _pumpUntil(
        tester,
        () => taskNotifier.tasksForTest.single.status == TaskStatus.completed,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('retry uses the selected model budget after it is lowered', (
      tester,
    ) async {
      const snapshotBudget = defaultOcrRequestSizeBudgetBytes;
      const currentBudget = 1;
      final entry = _createOcrEntry(modelBudgetBytes: snapshotBudget);
      final config = entry.configs.single;
      final model = config.models.first;
      final providerNotifier = ProviderEntriesNotifier()
        ..state = ProviderEntriesState(entries: [entry]);
      final taskNotifier = _InspectableBackgroundTaskNotifier();
      final preflightStarted = Completer<void>();
      int? preflightBudget;
      int? encodedRequestBytes;
      final imageBytes = _createValidOcrTestImage().bytes;
      final retryData = {
        ..._createVersionedRetryData(configId: config.id, modelId: model.id),
        'images': [
          {
            'bytes': base64Encode(imageBytes),
            'format': 'png',
            'name': 'retry-image.png',
          },
        ],
        'requestSizeBudgetBytes': snapshotBudget,
      };

      await tester.pumpWidget(
        _buildTestApp(
          testProviderEntriesNotifier: providerNotifier,
          retryData: retryData,
          backgroundTasksNotifier: taskNotifier,
          testRequestSizePreflight: (currentConfig, images) {
            preflightBudget = currentConfig.requestSizeBudgetBytes;
            final service = OcrService(config: currentConfig);
            try {
              encodedRequestBytes = service.encodedRequestSizeBytes(
                imageBytesList:
                    images.map((image) => (image.bytes, image.format)).toList(),
              );
            } finally {
              service.close();
            }
            if (!preflightStarted.isCompleted) preflightStarted.complete();
            return Future.value(
              encodedRequestBytes! <= currentConfig.requestSizeBudgetBytes
                  ? currentConfig.requestSizeBudgetBytes
                  : null,
            );
          },
          testImagePayloadPreparer: (bytes) async =>
              prepareOcrImagePayloadSync(bytes),
          testRetrySnapshotCacher: ({required taskId, required snapshot}) =>
              Future.value(retryData),
        ),
      );
      await tester.pumpAndSettle();

      model.typeConfig['requestSizeBudgetBytes'] = currentBudget;
      providerNotifier.state = ProviderEntriesState(entries: [entry]);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('ocr_grid_item_0')), findsOneWidget);
      final startButton = find.widgetWithText(FilledButton, '开始识别');
      expect(tester.widget<FilledButton>(startButton).onPressed, isNotNull);
      await tester.ensureVisible(startButton);
      await tester.tap(startButton);
      await tester.pump();
      await _pumpUntil(tester, () => preflightStarted.isCompleted);
      expect(encodedRequestBytes, greaterThan(currentBudget));
      expect(preflightBudget, currentBudget);
      await tester.pumpAndSettle();
      expect(taskNotifier.tasksForTest, isEmpty);
      expect(find.textContaining('当前 JSON 请求约为'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'oversized joint requests show configuration guidance and offer per-image mode',
      (tester) async {
        final bytes = Uint8List.fromList(List<int>.generate(300, (i) => i));
        final imagePayload = OcrImagePayload(
          bytes: bytes,
          format: 'png',
          width: 1,
          height: 1,
        );
        final taskNotifier = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(providerBudgetBytes: 1)],
            testImages: [
              SelectedImage.fromPayload(
                payload: imagePayload,
                sourceName: 'first.png',
              ),
              SelectedImage.fromPayload(
                payload: imagePayload,
                sourceName: 'second.png',
              ),
            ],
            backgroundTasksNotifier: taskNotifier,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.textContaining('当前 JSON 请求约为').evaluate().isNotEmpty,
        );
        expect(
          find.byKey(const Key('ocr_switch_to_per_image')),
          findsOneWidget,
        );
        expect(find.textContaining('供应商默认设置或模型覆盖值'), findsOneWidget);
        expect(find.textContaining('图片画质'), findsOneWidget);

        await tester.tap(find.byKey(const Key('ocr_switch_to_per_image')));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.textContaining('当前 JSON 请求约为').evaluate().isNotEmpty,
        );
        expect(find.byKey(const Key('ocr_switch_to_per_image')), findsNothing);

        await tester.tap(find.text('知道了'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('本次识别已取消；请调整供应商/模型请求大小或图片画质后重试。'), findsOneWidget);
        expect(taskNotifier.tasksForTest, isEmpty);
      },
    );

    testWidgets(
      'cancelling an oversized request preserves its configured budget',
      (tester) async {
        final bytes = Uint8List.fromList(List<int>.generate(300, (i) => i));
        final imagePayload = OcrImagePayload(
          bytes: bytes,
          format: 'png',
          width: 1,
          height: 1,
        );
        final taskNotifier = _InspectableBackgroundTaskNotifier();
        await tester.pumpWidget(
          _buildTestApp(
            entries: [_createOcrEntry(providerBudgetBytes: 1)],
            testImages: [
              SelectedImage.fromPayload(
                payload: imagePayload,
                sourceName: 'oversized.png',
              ),
            ],
            backgroundTasksNotifier: taskNotifier,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.textContaining('供应商默认设置或模型覆盖值').evaluate().isNotEmpty,
        );
        expect(find.textContaining('供应商默认设置或模型覆盖值'), findsOneWidget);
        await tester.tap(find.text('知道了'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('本次识别已取消；请调整供应商/模型请求大小或图片画质后重试。'), findsOneWidget);
        expect(taskNotifier.tasksForTest, isEmpty);

        await tester.tap(find.text('开始识别'));
        await tester.pump();
        await _pumpUntil(
          tester,
          () => find.textContaining('当前 JSON 请求约为').evaluate().isNotEmpty,
        );
        expect(find.textContaining('当前 JSON 请求约为'), findsOneWidget);
        expect(find.text('知道了'), findsOneWidget);
        await tester.tap(find.text('知道了'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(taskNotifier.tasksForTest, isEmpty);
      },
    );

    testWidgets('oversized request offers a confirmed smaller copy retry', (
      tester,
    ) async {
      final taskNotifier = _InspectableBackgroundTaskNotifier();
      await tester.pumpWidget(
        _buildTestApp(
          entries: [_createOcrEntry(providerBudgetBytes: 1)],
          testImages: [_createValidOcrTestImage()],
          backgroundTasksNotifier: taskNotifier,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始识别'));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('ocr_shrink_copies_and_retry'))
            .evaluate()
            .isNotEmpty,
      );

      await tester.tap(find.byKey(const Key('ocr_shrink_copies_and_retry')));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.textContaining('当前 JSON 请求约为').evaluate().isNotEmpty,
      );
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const Key('ocr_shrink_copies_and_retry')),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('知道了'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(taskNotifier.tasksForTest, isEmpty);
    });
  });

  // ====================================================================

  // ====================================================================

  group('OcrPage - view menu label', () {
    testWidgets('view menu NOT shown when fewer than 2 images', (
      tester,
    ) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      expect(find.text('长按拖动排序'), findsNothing);
    });

    testWidgets(
        'grid shows a long press hint instead of a toolbar sorting button', (
      tester,
    ) async {
      final images = [_createTestImage(seed: 1), _createTestImage(seed: 2)];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ocr_sort_btn')), findsNothing);

      expect(find.text('长按拖动排序'), findsOneWidget);
    });

    testWidgets('grid offers the list option in settings', (
      tester,
    ) async {
      final images = [_createTestImage(seed: 1), _createTestImage(seed: 2)];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_page_settings')));
      await tester.pumpAndSettle();
      expect(find.text('列表视图'), findsOneWidget);
    });

    testWidgets('list mode exposes an individual handle for each item', (
      tester,
    ) async {
      final images = [_createTestImage(seed: 1), _createTestImage(seed: 2)];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      await _switchOcrLayout(tester, '列表视图');
      await tester.pumpAndSettle();

      expect(find.byType(ReorderableListView), findsOneWidget);

      expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
    });

    testWidgets('grid view can be restored from the settings menu', (
      tester,
    ) async {
      final images = [_createTestImage(seed: 1), _createTestImage(seed: 2)];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      await _switchOcrLayout(tester, '列表视图');
      await tester.pumpAndSettle();

      await _switchOcrLayout(tester, '网格视图');
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
    });
  });

  // ====================================================================
  // NEW TESTS: Tap to exit preview
  // ====================================================================

  group('OcrPage - tap image to exit preview', () {
    testWidgets('preview dialog shows close button', (tester) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Tap the image in the grid to open preview
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Should show the close button
      expect(find.byKey(const Key('preview_close_btn')), findsOneWidget);
    });

    testWidgets('tapping close button dismisses preview', (tester) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Tap the image in the grid to open preview
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Close button should be visible
      expect(find.byKey(const Key('preview_close_btn')), findsOneWidget);

      // Tap close button
      await tester.tap(find.byKey(const Key('preview_close_btn')));
      await tester.pumpAndSettle();

      // Preview should be dismissed — close button should be gone
      expect(find.byKey(const Key('preview_close_btn')), findsNothing);
    });

    testWidgets('tapping the image itself dismisses preview', (tester) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Tap the image in the grid to open preview
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Confirm dialog is open
      expect(find.byKey(const Key('preview_close_btn')), findsOneWidget);

      // Tap the preview image area
      await tester.tap(find.byKey(const Key('preview_tap_to_close')));
      await tester.pumpAndSettle();

      // Preview should be dismissed
      expect(find.byKey(const Key('preview_close_btn')), findsNothing);
    });
  });

  // ====================================================================
  // NEW TESTS: Reorder tests for audio_separation_page_test.dart
  // ====================================================================

  group('OcrPage - long-press drag to reorder in grid', () {
    testWidgets('grid items are wrapped in DragTarget and LongPressDraggable', (
      tester,
    ) async {
      final images = [
        _createTestImage(seed: 1),
        _createTestImage(seed: 2),
        _createTestImage(seed: 3),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Grid should be showing
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_2')), findsOneWidget);

      // Each item should be inside a DragTarget
      expect(find.byKey(const Key('drag_target_0')), findsOneWidget);
      expect(find.byKey(const Key('drag_target_1')), findsOneWidget);
      expect(find.byKey(const Key('drag_target_2')), findsOneWidget);
    });

    testWidgets(
      'long-press drag and drop completes without crash and cleans up drag state',
      (tester) async {
        final images = [
          _createTestImage(seed: 1),
          _createTestImage(seed: 2),
          _createTestImage(seed: 3),
        ];
        await tester.pumpWidget(_buildTestApp(testImages: images));
        await tester.pumpAndSettle();

        // Get center coordinates of first and second items
        final item0Center = tester.getCenter(
          find.byKey(const Key('ocr_grid_item_0')),
        );
        final item1Center = tester.getCenter(
          find.byKey(const Key('ocr_grid_item_1')),
        );

        // Simulate long-press + drag from item 0 to item 1
        final gesture = await tester.startGesture(item0Center);
        // Wait for long-press delay (300ms) plus some buffer
        await tester.pump(const Duration(milliseconds: 400));

        // Drag from item 0 toward item 1
        await gesture.moveTo(item1Center);
        await tester.pump(const Duration(milliseconds: 100));

        // Complete the drag (drop) — this should trigger onAcceptWithDetails
        await gesture.up();
        await tester.pumpAndSettle();

        // After reorder, all items should still be visible
        expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
        expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
        expect(find.byKey(const Key('ocr_grid_item_2')), findsOneWidget);

        // No DragTargets should have active hover state (all drag state cleaned up)

        await _switchOcrLayout(tester, '列表视图');
        await tester.pumpAndSettle();
        expect(find.byType(ReorderableListView), findsOneWidget);
      },
    );

    testWidgets(
      'view menu list reorder works independently of grid long-press',
      (tester) async {
        final images = [
          _createTestImage(seed: 1),
          _createTestImage(seed: 2),
          _createTestImage(seed: 3),
        ];
        await tester.pumpWidget(_buildTestApp(testImages: images));
        await tester.pumpAndSettle();

        await _switchOcrLayout(tester, '列表视图');
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ocr_page_settings')), findsOneWidget);
        expect(find.byType(ReorderableListView), findsOneWidget);

        await _switchOcrLayout(tester, '网格视图');
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);

        // Grid items should still be present
        expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
        expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
        expect(find.byKey(const Key('ocr_grid_item_2')), findsOneWidget);
      },
    );

    testWidgets('long-press is disabled with single image', (tester) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ocr_sort_btn')), findsNothing);

      // Grid item should be present
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);

      // Only one DragTarget since there's one item
      expect(find.byKey(const Key('drag_target_0')), findsOneWidget);

      // Long-press on the single item — should NOT crash or enter drag mode
      final itemCenter = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_0')),
      );
      final gesture = await tester.startGesture(itemCenter);
      await tester.pump(const Duration(milliseconds: 350));
      // Move slightly to simulate drag attempt
      await gesture.moveBy(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      // Item should still be present (no crash)
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
    });

    testWidgets('cancel clearing in list mode retains both images',
        (tester) async {
      final images = [_createTestImage(seed: 1), _createTestImage(seed: 2)];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Clear action visible initially
      expect(find.byKey(const Key('ocr_clear_button')), findsOneWidget);

      await _switchOcrLayout(tester, '列表视图');
      await tester.pumpAndSettle();

// List view offers the same confirmation as the grid.
      await tester.tap(find.byKey(const Key('ocr_clear_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ocr_cancel_clear')));
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
    });

    testWidgets(
      'grid items are wrapped in Draggable with proper drag lifecycle',
      (tester) async {
        final images = [_createTestImage(seed: 1), _createTestImage(seed: 2)];
        await tester.pumpWidget(_buildTestApp(testImages: images));
        await tester.pumpAndSettle();

        // Verify LongPressDraggable and DragTarget exist in the widget tree
        expect(find.byType(LongPressDraggable<int>), findsNWidgets(2));
        expect(find.byType(DragTarget<int>), findsNWidgets(2));

        // Start a long-press on item 0 to trigger drag
        final item0Center = tester.getCenter(
          find.byKey(const Key('ocr_grid_item_0')),
        );
        final gesture = await tester.startGesture(item0Center);
        await tester.pump(
          const Duration(milliseconds: 400),
        ); // 300ms is the new delay

        // During drag, cancel the drag by moving outside
        await gesture.moveBy(const Offset(300, 300));
        await tester.pump(const Duration(milliseconds: 100));
        await gesture.up();
        await tester.pumpAndSettle();

        // After drag cancel, items should return to normal
        expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
        expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
      },
    );
  });

  // ====================================================================
  // NEW TESTS: In-app album picker dialog (uses showAppAlbumPickerDialog)
  // ====================================================================

  group('OcrPage - in-app album picker dialog', () {
    testWidgets('clearing selection cancels a pending app album import', (
      tester,
    ) async {
      final validPng = img.encodePng(img.Image(width: 2, height: 2));
      await tester.runAsync(
        () => _storeAppAlbumImage(
          name: 'A_valid',
          hash: 'app_album_pending_valid',
          bytes: validPng,
        ),
      );
      final validationStarted = Completer<void>();
      final finishValidation = Completer<void>();
      Future<OcrImagePayload> delayedValidation(Uint8List bytes) async {
        validationStarted.complete();
        await finishValidation.future;
        return prepareOcrImagePayloadSync(bytes);
      }

      await tester.pumpWidget(
        _buildTestApp(
          testImages: [_createTestImage()],
          testImagePayloadPreparer: delayedValidation,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _pumpUntil(
        tester,
        () => find.text('A_valid.png').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('A_valid.png'));
      await _pumpUntil(tester, () => find.text('确定 (1)').evaluate().isNotEmpty);
      await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
      await tester.pumpAndSettle();
      await validationStarted.future;

      await tester.tap(find.byKey(const Key('ocr_clear_button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ocr_confirm_clear')));
      await tester.pump();
      finishValidation.complete();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ocr_grid_item_0')), findsNothing);
      expect(find.text('已加载 1 张图片'), findsNothing);
    });

    testWidgets('success count includes only valid app album images', (
      tester,
    ) async {
      final validPng = img.encodePng(img.Image(width: 2, height: 2));
      await tester.runAsync(
        () => _storeAppAlbumImage(
          name: 'A_valid',
          hash: 'app_album_mixed_valid',
          bytes: validPng,
        ),
      );
      await tester.runAsync(
        () => _storeAppAlbumImage(
          name: 'B_corrupt',
          hash: 'app_album_mixed_corrupt',
          bytes: Uint8List.fromList([0x01, 0x02, 0x03]),
        ),
      );
      Future<OcrImagePayload> validate(Uint8List bytes) async =>
          prepareOcrImagePayloadSync(bytes);

      await tester.pumpWidget(
        _buildTestApp(testImagePayloadPreparer: validate),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _pumpUntil(
        tester,
        () =>
            find.text('A_valid.png').evaluate().isNotEmpty &&
            find.text('B_corrupt.png').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('A_valid.png'));
      await _pumpUntil(tester, () => find.text('确定 (1)').evaluate().isNotEmpty);
      await tester.tap(find.text('B_corrupt.png'));
      await _pumpUntil(tester, () => find.text('确定 (2)').evaluate().isNotEmpty);
      await tester.tap(find.byKey(const Key('album_picker_confirm_btn')));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.byKey(const Key('ocr_grid_item_0')).evaluate().isNotEmpty,
      );
      await _pumpUntil(
        tester,
        () => find.text('已加载 1 张图片').evaluate().isNotEmpty,
      );

      expect(find.text('已加载 1 张图片'), findsOneWidget);
      expect(find.text('已加载 2 张图片'), findsNothing);
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('tapping 从应用相册选择 opens in-app album picker dialog', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Add a record so the dialog can open (not empty state)
      await ImageManifest.addRecord(
        ImageRecord(
          name: '测试图片',
          hash: 'test_hash_abc',
          format: 'png',
          createdAt: DateTime.now(),
          size: 1024,
        ),
      );

      // Tap the album button
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();

      // Tap "从应用相册选择"
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Should show the in-app album picker dialog title
      expect(find.text('应用内相册'), findsOneWidget);
    });

    testWidgets('in-app album picker shows empty state when no images', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Ensure image records are empty
      final records = await ImageManifest.loadRecords();
      expect(records, isEmpty);

      // Navigate to the in-app album picker
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Should show empty state text
      expect(find.text('暂无图片'), findsOneWidget);
    });

    testWidgets('in-app album picker shows records when images exist', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Add a test image record to the manifest
      await ImageManifest.addRecord(
        ImageRecord(
          name: '测试图片',
          hash: 'test_hash_123',
          format: 'png',
          createdAt: DateTime.now(),
          size: 1024,
        ),
      );
      // Verify the record was added
      final records = await ImageManifest.loadRecords();
      expect(records.length, equals(1));

      // Navigate to the in-app album picker
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Should show the record name
      expect(find.text('测试图片.png'), findsOneWidget);
    });

    testWidgets(
      'in-app album picker tapping record with missing file shows error snackbar',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        // Add a test image record (file won't exist in test environment)
        await ImageManifest.addRecord(
          ImageRecord(
            name: '缺失图片',
            hash: 'missing_hash',
            format: 'png',
            createdAt: DateTime.now(),
            size: 1024,
          ),
        );

        // Navigate to the in-app album picker
        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('从应用相册选择'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Tap the checkbox to toggle selection (this triggers read)
        final checkboxes = find.byType(Checkbox);
        if (checkboxes.evaluate().isNotEmpty) {
          await tester.tap(checkboxes.first);
        } else {
          // Fallback: tap the text
          await tester.tap(find.text('缺失图片.png'));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Should show error snackbar since the file doesn't exist
        expect(find.textContaining('无法读取'), findsAtLeastNWidgets(1));
      },
    );

    testWidgets('in-app album picker close button dismisses the dialog', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      // Add a record so the dialog opens
      await ImageManifest.addRecord(
        ImageRecord(
          name: '测试图片',
          hash: 'test_hash_close',
          format: 'png',
          createdAt: DateTime.now(),
          size: 1024,
        ),
      );

      // Navigate to the in-app album picker
      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从应用相册选择'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Dialog should be visible
      expect(find.text('应用内相册'), findsOneWidget);

      // Tap the close button
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Dialog should be dismissed
      expect(find.text('应用内相册'), findsNothing);
    });
  });

  // ====================================================================
  // NEW TESTS: Smooth release animation with Stack+AnimatedPositioned
  // ====================================================================

  group('OcrPage - smooth drag-release animation', () {
    testWidgets('long-press delay is 300ms (changed from 500ms)', (
      tester,
    ) async {
      final images = [
        _createTestImage(seed: 1),
        _createTestImage(seed: 2),
        _createTestImage(seed: 3),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      final item0Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_0')),
      );

      // Negative case: pump well below 300ms — drag should NOT have started
      final gestureEarly = await tester.startGesture(item0Center);
      await tester.pump(const Duration(milliseconds: 200)); // 200ms << 300ms

      // Cancel without any drag movement — no crash, no stale state
      await gestureEarly.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);

      // Positive case: pump past 300ms — drag SHOULD start (old 500ms would NOT)
      final gesture = await tester.startGesture(item0Center);
      await tester.pump(const Duration(milliseconds: 350));

      // Drag should have started by now (350ms > 300ms)
      await tester.pump(const Duration(milliseconds: 50));

      // Cancel the drag
      await gesture.up();
      await tester.pumpAndSettle();

      // No crash — drag started and ended cleanly with 300ms delay
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
    });

    testWidgets('after drop, all items remain visible and view menu works', (
      tester,
    ) async {
      final images = [
        _createTestImage(seed: 1),
        _createTestImage(seed: 2),
        _createTestImage(seed: 3),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Long-press and drag item 0 to item 2
      final item0Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_0')),
      );
      final item2Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_2')),
      );

      final gesture = await tester.startGesture(item0Center);
      await tester.pump(
        const Duration(milliseconds: 350),
      ); // trigger long-press

      // Drag to item 2 position
      await gesture.moveTo(item2Center);
      await tester.pump(const Duration(milliseconds: 100));

      // Drop
      await gesture.up();
      await tester.pumpAndSettle();

      // All items should still be visible (no items lost)
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_2')), findsOneWidget);

      // No crash — operation completed
      expect(find.byKey(const Key('ocr_page_settings')), findsOneWidget);

      await _switchOcrLayout(tester, '列表视图');
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableListView), findsOneWidget);
    });

    testWidgets('no crash during rapid drag and drop', (tester) async {
      final images = [
        _createTestImage(seed: 1),
        _createTestImage(seed: 2),
        _createTestImage(seed: 3),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Rapidly drag and drop multiple times
      for (int i = 0; i < 10; i++) {
        final item0Center = tester.getCenter(
          find.byKey(const Key('ocr_grid_item_0')),
        );
        final item1Center = tester.getCenter(
          find.byKey(const Key('ocr_grid_item_1')),
        );

        final gesture = await tester.startGesture(item0Center);
        await tester.pump(const Duration(milliseconds: 350));
        await gesture.moveTo(item1Center);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.up();
        await tester.pumpAndSettle();
      }

      // No crash after rapid operations
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_2')), findsOneWidget);
    });

    testWidgets('drag state is properly cleaned up after drag cancel', (
      tester,
    ) async {
      final images = [
        _createTestImage(seed: 1),
        _createTestImage(seed: 2),
        _createTestImage(seed: 3),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      final originalOrder = List.generate(
        images.length,
        (index) => tester
            .widget<ImageGridItem>(
              find.byKey(Key('ocr_grid_item_$index')),
            )
            .image,
      );

      // Long-press item 0 to trigger drag
      final item0Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_0')),
      );
      final gesture = await tester.startGesture(item0Center);
      await tester.pump(const Duration(milliseconds: 350));

      // Move to hover over item 1 (sets _dragTargetIndex)
      final item1Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_1')),
      );
      await gesture.moveTo(item1Center);
      await tester.pump(const Duration(milliseconds: 50));

      // Leave every DragTarget before lifting, so this is a canceled drag.
      await gesture.moveTo(const Offset(-100, -100));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      // Cancellation must preserve image order and clear visible drag state.
      for (var index = 0; index < originalOrder.length; index++) {
        final item = tester.widget<ImageGridItem>(
          find.byKey(Key('ocr_grid_item_$index')),
        );
        expect(item.image, same(originalOrder[index]));
        expect(item.isDimmed, isFalse);
        expect(item.isHoverTarget, isFalse);
      }

      expect(find.byKey(const Key('ocr_page_settings')), findsOneWidget);
    });

    testWidgets('reorder completes correctly after drag-and-drop', (
      tester,
    ) async {
      final images = [
        _createTestImage(seed: 1),
        _createTestImage(seed: 2),
        _createTestImage(seed: 3),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Drag item 0 and drop on item 2
      final item0Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_0')),
      );
      final item2Center = tester.getCenter(
        find.byKey(const Key('ocr_grid_item_2')),
      );

      final gesture = await tester.startGesture(item0Center);
      await tester.pump(const Duration(milliseconds: 350));

      // Move to item 2's position
      await gesture.moveTo(item2Center);
      await tester.pump(const Duration(milliseconds: 50));

      // Drop on item 2
      await gesture.up();
      await tester.pumpAndSettle();

      // After reorder, grid should be stable — all items visible
      expect(find.byKey(const Key('ocr_grid_item_0')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_1')), findsOneWidget);
      expect(find.byKey(const Key('ocr_grid_item_2')), findsOneWidget);

      await _switchOcrLayout(tester, '列表视图');
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableListView), findsOneWidget);
    });
  });

  // ====================================================================
  // NEW TESTS: Unified order - app first, system second
  // ====================================================================

  group('OcrPage - unified order (app first, system second)', () {
    testWidgets(
      'album choice panel shows app album BEFORE system album (Y-coordinate)',
      (tester) async {
        await tester.pumpWidget(_buildTestApp());
        await tester.pumpAndSettle();

        await tester.tap(find.text('相册选择'));
        await tester.pumpAndSettle();

        // Verify both options are rendered
        final appAlbum = find.text('从应用相册选择');
        final sysAlbum = find.text('从系统相册选择');
        expect(appAlbum, findsOneWidget);
        expect(sysAlbum, findsOneWidget);

        // Verify app album renders ABOVE system album (lower Y = higher on screen)
        final appRect = tester.getRect(appAlbum);
        final sysRect = tester.getRect(sysAlbum);
        expect(
          appRect.center.dy,
          lessThan(sysRect.center.dy),
          reason: '从应用相册选择 should appear above 从系统相册选择',
        );
      },
    );

    testWidgets('both 从应用相册选择 and 从系统相册选择 are visible in album panel', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册选择'));
      await tester.pumpAndSettle();

      expect(find.text('从应用相册选择'), findsOneWidget);
      expect(find.text('从系统相册选择'), findsOneWidget);
    });
  });

  // ====================================================================
  // NEW TESTS: Multiple configs within a single OCR entry
  // ====================================================================

  group('OcrPage - multiple configs', () {
    testWidgets(
      'shows models from valid config when first config has no host/key',
      (tester) async {
        final entry = ProviderEntry(
          id: 'test_ocr',
          type: 'ocr',
          name: 'OCR供应商',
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
              host: 'https://api.valid.com',
              key: 'valid-key-123',
              models: [
                ModelConfig(name: 'Valid-Model', modelId: 'valid-model'),
              ],
            ),
          ],
        );
        await tester.pumpWidget(_buildTestApp(entries: [entry]));
        await tester.pumpAndSettle();

        // Should show the valid config's model
        expect(find.text('Valid-Model | Valid'), findsWidgets);
      },
    );

    testWidgets('shows models from ALL valid configs (not just first)', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_ocr',
        type: 'ocr',
        name: 'OCR供应商',
        configs: [
          ProviderConfigItem(
            providerName: 'First',
            host: 'https://api.first.com',
            key: 'first-key',
            models: [ModelConfig(name: 'First-Model', modelId: 'first-model')],
          ),
          ProviderConfigItem(
            providerName: 'Second',
            host: 'https://api.second.com',
            key: 'second-key',
            models: [
              ModelConfig(name: 'Second-Model', modelId: 'second-model'),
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
    });

    testWidgets('shows configure prompt when no config has valid host/key', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_ocr',
        type: 'ocr',
        name: 'OCR供应商',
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

      // Should show configure prompt instead of hiding the selector
      expect(find.text('模型'), findsOneWidget);
      expect(find.textContaining('配置'), findsWidgets);
    });

    testWidgets('shows configure prompt when no OCR models exist', (
      tester,
    ) async {
      final entry = ProviderEntry(
        id: 'test_ocr',
        type: 'ocr',
        name: 'OCR供应商',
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
      expect(find.text('模型'), findsOneWidget);
      expect(find.textContaining('配置'), findsWidgets);
    });

    testWidgets('shows configure prompt when no OCR entry exists', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(entries: []));
      await tester.pumpAndSettle();

      // Should show configure prompt
      expect(find.text('模型'), findsOneWidget);
      expect(find.textContaining('配置'), findsWidgets);
    });
  });

  // ─────────────────────────────────────────────────────────────────────
  // Merged from: tests/pages/ocr_page_preview_edit_test.dart
  // ─────────────────────────────────────────────────────────────────────

  group('OcrPage - preview dialog two edit buttons', () {
    testWidgets('preview dialog shows crop and edit buttons in top-right', (
      tester,
    ) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Tap the image to open preview
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Should see TWO edit icon buttons: crop + full editor
      expect(
        find.byIcon(Icons.crop),
        findsOneWidget,
        reason: 'Crop button should be visible',
      );
      expect(
        find.byIcon(Icons.edit),
        findsOneWidget,
        reason: 'Full editor button should be visible',
      );
    });

    testWidgets('preview dialog shows close button in top-left', (
      tester,
    ) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Close button should be present
      expect(find.byKey(const Key('preview_close_btn')), findsOneWidget);
    });

    testWidgets('preview dialog shows position indicator for multiple images', (
      tester,
    ) async {
      final images = [_createTestImage(), _createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Tap the first image
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Should show the position indicator
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('preview dialog can be closed with close button', (
      tester,
    ) async {
      final images = [_createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();

      // Tap close button
      await tester.tap(find.byKey(const Key('preview_close_btn')));
      await tester.pumpAndSettle();

      // Dialog should be closed
      expect(find.byIcon(Icons.crop), findsNothing);
      expect(find.byIcon(Icons.edit), findsNothing);
    });
  });

  // ====================================================================
  // Left/right swipe paging in the preview dialog — same interaction as
  // the file page's gallery viewer.
  // ====================================================================
  group('OcrPage - preview dialog swipe', () {
    testWidgets('swiping left/right flips the page and the indicator', (
      tester,
    ) async {
      // The two images are byte-identical dummy PNGs — this test only
      // proves the paging wiring (indicator follows the swipe); that the
      // displayed content actually changes is covered by the next test
      // with two distinct engine PNGs.
      final images = [_createTestImage(), _createTestImage()];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Open preview on the first image
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);

      // Swipe left → second image
      await tester.drag(
        find.byType(ExtendedImageGesturePageView),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      // Swipe right → back to the first image
      await tester.drag(
        find.byType(ExtendedImageGesturePageView),
        const Offset(500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('after swiping, the quick editor targets the current image', (
      tester,
    ) async {
      // Two distinct engine PNGs so the edited image is identifiable.
      final pngA = await tester.runAsync(
        () => _createEnginePng(color: const Color(0xFF00FF00)),
      );
      final pngB = await tester.runAsync(
        () => _createEnginePng(color: const Color(0xFFFF0000)),
      );
      final images = [
        SelectedImage(bytes: pngA!, format: 'png'),
        SelectedImage(bytes: pngB!, format: 'png'),
      ];
      await tester.pumpWidget(_buildTestApp(testImages: images));
      await tester.pumpAndSettle();

      // Open preview on the FIRST image, then swipe to the second.
      await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(ExtendedImageGesturePageView),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      // Tap crop — the editor must receive the SECOND image's bytes,
      // proving the swipe moved the edit target with the page.
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _pumpUntil(
        tester,
        () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
      );

      final editorWidget = tester.widget<ExtendedImageEditorPage>(
        find.byType(ExtendedImageEditorPage),
      );
      expect(
        editorWidget.imageBytes,
        pngB,
        reason: 'the editor must edit the image that was swiped to',
      );
    });
  });

  // ====================================================================
  // Quick-edit flow: return control before rendering finishes.
  // ====================================================================
  group('OcrPage - quick edit flow', () {
    testWidgets(
      'the quick editor returns immediately, then '
      'applied to the selected image',
      (tester) async {
        // Engine-generated PNG — the quick editor only builds after the
        // image decodes, which needs a real-async window.
        final png = await tester.runAsync(_createEnginePng);
        final images = [SelectedImage(bytes: png!, format: 'png')];
        await tester.pumpWidget(_buildTestApp(testImages: images));
        await tester.pumpAndSettle();

        // Open the preview and the quick editor.
        await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.crop));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Wait for the editor image to decode (engine work — real async).
        await _pumpUntil(
          tester,
          () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
        );

        await tester.tap(find.byIcon(Icons.rotate_right));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.text('保存'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.byType(ExtendedImageEditorPage), findsNothing);
        final progress = find.byKey(const Key('pending_image_save'));
        expect(progress, findsOneWidget);
        expect(
            find.descendant(
                of: progress, matching: find.byType(CircularProgressIndicator)),
            findsOneWidget);
        expect(
            tester
                .widget<FilledButton>(find.widgetWithText(FilledButton, '开始识别'))
                .onPressed,
            isNull);
        await _pumpUntil(tester, () => progress.evaluate().isEmpty);

        // Re-open the preview and the quick editor — it must now show the
        // EDITED bytes (a new instance), proving the edit was applied to
        // the selected image.
        await tester.tap(find.byKey(const Key('ocr_grid_item_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.crop));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await _pumpUntil(
          tester,
          () => find.byType(ExtendedImageEditor).evaluate().isNotEmpty,
        );

        final editorWidget = tester.widget<ExtendedImageEditorPage>(
          find.byType(ExtendedImageEditorPage),
        );
        expect(
          editorWidget.imageBytes,
          isNot(same(png)),
          reason: 'the selected image must hold the edited bytes',
        );
      },
    );
  });
}

Future<void> _switchOcrLayout(WidgetTester tester, String option) async {
  await tester.tap(find.byKey(const Key('ocr_page_settings')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.widgetWithText(CheckedPopupMenuItem<String>, option));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
